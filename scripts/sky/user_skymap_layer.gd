class_name UserSkymapLayer
extends Node3D

## Manages the custom user-built photographic sky map layer stored as a sparse
## Equal-Area HEALPix tile pyramid (TILE_SIZE = 412, MAX_ORDER = 8 -> 2.00 arcsec/px max).
##
## Features:
## - Imports ASTAP-solved photos (PNG/JPG/TIFF/FITS) and bakes them on GPU into HEALPix tiles
## - Strictly equal-area pixels from equator to poles (zero polar pinching)
## - Automatically enforces 2.0 arcsec/px resolution ceiling
## - Generates parent overview tiles (order - 1 down to 0) for instant full-sky + zoomed LOD
## - Persists tiles in user://skymap_tiles/

signal import_progress(message: String)
signal import_finished(ok: bool, summary: String)

const TILES_ROOT := "user://skymap_tiles"
const MANIFEST_PATH := "user://skymap_tiles/manifest.json"
const SPHERE_RADIUS := 95.5

var tiles_root: String = TILES_ROOT
var manifest_path: String = MANIFEST_PATH
var layer_visible: bool = true
var layer_opacity: float = 0.88

var _manifest: Dictionary = {
	"projection": "HEALPix Equal-Area",
	"tile_size": Healpix.TILE_SIZE,
	"max_order": Healpix.MAX_ORDER,
	"max_resolution_arcsec": Healpix.MAX_RESOLUTION_ARCSEC,
	"photos": [],
	"tiles": {}, # "order_face_tx_ty" -> { order, face, tx, ty, path }
}

var _tile_nodes: Dictionary = {} # key -> MeshInstance3D
var _bake_viewport: SubViewport
var _bake_rect: ColorRect
var _bake_mat: ShaderMaterial


func _ready() -> void:
	_setup_gpu_baker()
	_load_manifest()
	_rebuild_visible_tiles()


func unload_tiles() -> void:
	## Clears in-memory GPU tile meshes without touching disk (used before user login).
	for k in _tile_nodes.keys():
		(_tile_nodes[k] as Node).queue_free()
	_tile_nodes.clear()
	_manifest = {
		"projection": "HEALPix Equal-Area",
		"tile_size": Healpix.TILE_SIZE,
		"max_order": Healpix.MAX_ORDER,
		"max_resolution_arcsec": Healpix.MAX_RESOLUTION_ARCSEC,
		"photos": [],
		"tiles": {},
	}


func set_storage_root(new_tiles_root: String) -> void:
	## Switches the active private HEALPix sky map directory (per local User Profile).
	## Unloads the previous user's tiles immediately so users can ONLY see their own sky maps!
	tiles_root = new_tiles_root if new_tiles_root != "" else TILES_ROOT
	manifest_path = tiles_root.path_join("manifest.json")
	unload_tiles()
	_load_manifest()
	_rebuild_visible_tiles()


func _setup_gpu_baker() -> void:
	_bake_viewport = SubViewport.new()
	_bake_viewport.name = "HealpixBakerViewport"
	_bake_viewport.size = Vector2i(Healpix.TILE_SIZE, Healpix.TILE_SIZE)
	_bake_viewport.transparent_bg = true
	_bake_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_bake_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(_bake_viewport)

	_bake_mat = ShaderMaterial.new()
	_bake_mat.shader = load("res://shaders/healpix_bake.gdshader")

	_bake_rect = ColorRect.new()
	_bake_rect.size = Vector2(Healpix.TILE_SIZE, Healpix.TILE_SIZE)
	_bake_rect.material = _bake_mat
	_bake_viewport.add_child(_bake_rect)


func set_layer_visible(v: bool) -> void:
	layer_visible = v
	visible = v


func set_layer_opacity(alpha: float) -> void:
	layer_opacity = clampf(alpha, 0.0, 1.0)
	for node in _tile_nodes.values():
		var mat := (node as MeshInstance3D).material_override as StandardMaterial3D
		if mat != null:
			mat.albedo_color = Color(1.0, 1.0, 1.0, layer_opacity)


func get_imported_photos() -> Array:
	return _manifest.get("photos", [])


func get_tile_count() -> int:
	return (_manifest.get("tiles", {}) as Dictionary).size()


func clear_all_tiles() -> void:
	for k in _tile_nodes.keys():
		(_tile_nodes[k] as Node).queue_free()
	_tile_nodes.clear()
	_manifest["photos"] = []
	_manifest["tiles"] = {}
	_save_manifest()


func import_solved_photo(image_path: String, wcs: Dictionary) -> void:
	## Bakes an ASTAP-solved photo into the sparse HEALPix equal-area tile pyramid.
	var img := AstapSolver.load_astro_image(image_path)
	if img == null:
		import_finished.emit(false, "Could not decode image: " + image_path)
		return

	var orig_w := img.get_width()
	var orig_h := img.get_height()
	var wcs_local := wcs.duplicate(true)
	wcs_local["width"] = orig_w
	wcs_local["height"] = orig_h

	# Enforce maximum 2.0 arcsec/pixel resolution ceiling by pre-downsampling ultra-high-res photos
	var scale_arcsec := float(wcs_local.get("pixel_scale_arcsec", 3.0))
	if scale_arcsec > 0.01 and scale_arcsec < Healpix.MAX_RESOLUTION_ARCSEC:
		var ratio := scale_arcsec / Healpix.MAX_RESOLUTION_ARCSEC
		var new_w := maxi(64, int(round(float(orig_w) * ratio)))
		var new_h := maxi(64, int(round(float(orig_h) * ratio)))
		var sx := float(new_w) / float(orig_w)
		var sy := float(new_h) / float(orig_h)
		img.resize(new_w, new_h, Image.INTERPOLATE_LANCZOS)
		wcs_local["crpix1"] = (float(wcs_local["crpix1"]) - 0.5) * sx + 0.5
		wcs_local["crpix2"] = (float(wcs_local["crpix2"]) - 0.5) * sy + 0.5
		wcs_local["cd1_1"] = float(wcs_local["cd1_1"]) / sx
		wcs_local["cd2_1"] = float(wcs_local["cd2_1"]) / sx
		wcs_local["cd1_2"] = float(wcs_local["cd1_2"]) / sy
		wcs_local["cd2_2"] = float(wcs_local["cd2_2"]) / sy
		wcs_local["det"] = float(wcs_local["cd1_1"]) * float(wcs_local["cd2_2"]) - float(wcs_local["cd1_2"]) * float(wcs_local["cd2_1"])
		wcs_local["width"] = new_w
		wcs_local["height"] = new_h
		wcs_local["pixel_scale_arcsec"] = Healpix.MAX_RESOLUTION_ARCSEC
		scale_arcsec = Healpix.MAX_RESOLUTION_ARCSEC

	var target_order := Healpix.choose_order_for_scale(scale_arcsec)
	var touched_tiles := _find_touched_tiles(wcs_local, target_order)
	if touched_tiles.is_empty():
		import_finished.emit(false, "WCS footprint did not map to any HEALPix tiles.")
		return

	import_progress.emit("Baking %d equal-area HEALPix tiles (Order %d, %.2f\"/px)..." % [
		touched_tiles.size(),
		target_order,
		Healpix.pixel_scale_arcsec_for_order(target_order),
	])

	var src_tex := ImageTexture.create_from_image(img)
	var b := AstroMath.local_sky_basis(float(wcs_local["crval1"]), float(wcs_local["crval2"]), 0.0)
	var det := float(wcs_local["det"])
	var inv_cd := Vector4(
		float(wcs_local["cd2_2"]) / det,
		-float(wcs_local["cd1_2"]) / det,
		-float(wcs_local["cd2_1"]) / det,
		float(wcs_local["cd1_1"]) / det
	)

	_bake_mat.set_shader_parameter("source_photo", src_tex)
	_bake_mat.set_shader_parameter("wcs_forward", b["forward"])
	_bake_mat.set_shader_parameter("wcs_east", b["east"])
	_bake_mat.set_shader_parameter("wcs_north", b["north"])
	_bake_mat.set_shader_parameter("wcs_crpix", Vector2(float(wcs_local["crpix1"]), float(wcs_local["crpix2"])))
	_bake_mat.set_shader_parameter("wcs_inv_cd", inv_cd)
	_bake_mat.set_shader_parameter("img_size", Vector2(float(wcs_local["width"]), float(wcs_local["height"])))
	_bake_mat.set_shader_parameter("y_origin_bottom", bool(wcs_local.get("y_origin_bottom", true)))
	_bake_mat.set_shader_parameter("feather_px", clampf(minf(float(wcs_local["width"]), float(wcs_local["height"])) * 0.015, 4.0, 24.0))

	var n_tiles := float(1 << target_order)
	var baked_keys: Array[String] = []

	for td in touched_tiles:
		var face: int = int(td["face"])
		var tx: int = int(td["tx"])
		var ty: int = int(td["ty"])
		var key := Healpix.tile_key(target_order, face, tx, ty)
		var tile_path := _tile_file_path(target_order, face, tx, ty)

		if FileAccess.file_exists(tile_path):
			var prev_img := Image.new()
			if prev_img.load(tile_path) == OK:
				_bake_mat.set_shader_parameter("has_existing", true)
				_bake_mat.set_shader_parameter("existing_tile", ImageTexture.create_from_image(prev_img))
			else:
				_bake_mat.set_shader_parameter("has_existing", false)
		else:
			_bake_mat.set_shader_parameter("has_existing", false)

		_bake_mat.set_shader_parameter("hp_face", face)
		_bake_mat.set_shader_parameter("hp_u0", float(tx) / n_tiles)
		_bake_mat.set_shader_parameter("hp_u1", float(tx + 1) / n_tiles)
		_bake_mat.set_shader_parameter("hp_v0", float(ty) / n_tiles)
		_bake_mat.set_shader_parameter("hp_v1", float(ty + 1) / n_tiles)

		_bake_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var out_img := _bake_viewport.get_texture().get_image()
		if out_img == null:
			continue

		if not _image_has_visible_pixels(out_img):
			continue

		_save_tile_image(target_order, face, tx, ty, out_img)
		baked_keys.append(key)

	# Propagate parent overview tiles downward to order 0 for fast wide-sky rendering
	_propagate_parent_tiles(touched_tiles, target_order)

	var photos: Array = _manifest.get("photos", [])
	photos.append({
		"file": image_path.get_file(),
		"path": image_path,
		"ra_deg": snapped(float(wcs_local["crval1"]), 0.0001),
		"dec_deg": snapped(float(wcs_local["crval2"]), 0.0001),
		"pa_deg": snapped(float(wcs_local.get("pa_deg", 0.0)), 0.1),
		"pixel_scale_arcsec": snapped(scale_arcsec, 0.01),
		"order": target_order,
		"tile_count": baked_keys.size(),
		"imported_utc": Time.get_datetime_string_from_system(true, true),
	})
	_manifest["photos"] = photos
	_save_manifest()
	_rebuild_visible_tiles()

	var msg := "Imported %s -> RA %s, Dec %s (Order %d, %.2f\"/px, %d equal-area tiles)" % [
		image_path.get_file(),
		AstroMath.format_ra_hms(float(wcs_local["crval1"])),
		AstroMath.format_dec_dms(float(wcs_local["crval2"])),
		target_order,
		Healpix.pixel_scale_arcsec_for_order(target_order),
		baked_keys.size(),
	]
	import_finished.emit(true, msg)


func _find_touched_tiles(wcs: Dictionary, order: int) -> Array[Dictionary]:
	## Samples the solved photo's full grid densely enough to collect every HEALPix tile it overlaps
	## (including a 1-tile safety margin so diagonal seams & poles are never missed).
	var w := float(wcs["width"])
	var h := float(wcs["height"])
	var tile_arcsec := Healpix.pixel_scale_arcsec_for_order(order) * float(Healpix.TILE_SIZE)
	var fov_x_arcsec := float(wcs.get("fov_x_deg", 1.0)) * 3600.0
	var fov_y_arcsec := float(wcs.get("fov_y_deg", 1.0)) * 3600.0
	var steps_x := clampi(int(ceil(fov_x_arcsec / maxf(10.0, tile_arcsec) * 4.0)) + 4, 8, 64)
	var steps_y := clampi(int(ceil(fov_y_arcsec / maxf(10.0, tile_arcsec) * 4.0)) + 4, 8, 64)

	var n := 1 << order
	var found := {}
	for iy in range(steps_y + 1):
		var py := lerpf(1.0, h, float(iy) / float(steps_y))
		for ix in range(steps_x + 1):
			var px := lerpf(1.0, w, float(ix) / float(steps_x))
			var v := AstapSolver.wcs_pixel_to_vec(wcs, px, py)
			var rd := AstroMath.vec_to_ra_dec(v)
			var td := Healpix.radec_to_tile(rd.x, rd.y, order)
			var f: int = td["face"]
			var tx: int = td["tx"]
			var ty: int = td["ty"]
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var ntx := tx + dx
					var nty := ty + dy
					if ntx >= 0 and ntx < n and nty >= 0 and nty < n:
						var k := Healpix.tile_key(order, f, ntx, nty)
						if not found.has(k):
							found[k] = { "order": order, "face": f, "tx": ntx, "ty": nty }

	var out: Array[Dictionary] = []
	for item in found.values():
		out.append(item)
	return out


func _propagate_parent_tiles(child_tiles: Array[Dictionary], start_order: int) -> void:
	## Downsamples 2x2 child tiles into parent tiles down to order 0 (creating mipmap pyramid).
	var cur_tiles := child_tiles
	var o := start_order
	var half := Healpix.TILE_SIZE / 2 # 206 px exact

	while o > 0:
		var parents := {}
		for td in cur_tiles:
			var ptx: int = int(td["tx"]) >> 1
			var pty: int = int(td["ty"]) >> 1
			var pf: int = int(td["face"])
			var pk := Healpix.tile_key(o - 1, pf, ptx, pty)
			parents[pk] = { "order": o - 1, "face": pf, "tx": ptx, "ty": pty }

		var next_list: Array[Dictionary] = []
		for p in parents.values():
			var pf: int = p["face"]
			var ptx: int = p["tx"]
			var pty: int = p["ty"]
			var p_img := Image.create(Healpix.TILE_SIZE, Healpix.TILE_SIZE, false, Image.FORMAT_RGBA8)
			p_img.fill(Color(0, 0, 0, 0))

			for qy in range(2):
				for qx in range(2):
					var c_path := _tile_file_path(o, pf, ptx * 2 + qx, pty * 2 + qy)
					if FileAccess.file_exists(c_path):
						var c_img := Image.new()
						if c_img.load(c_path) == OK:
							if c_img.get_format() != Image.FORMAT_RGBA8:
								c_img.convert(Image.FORMAT_RGBA8)
							c_img.resize(half, half, Image.INTERPOLATE_BILINEAR)
							p_img.blit_rect(c_img, Rect2i(0, 0, half, half), Vector2i(qx * half, qy * half))

			_save_tile_image(o - 1, pf, ptx, pty, p_img)
			next_list.append(p)

		cur_tiles = next_list
		o -= 1


func _image_has_visible_pixels(img: Image) -> bool:
	var w := img.get_width()
	var h := img.get_height()
	var step := maxi(1, w / 24)
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			if img.get_pixel(x, y).a > 0.01:
				return true
			x += step
		y += step
	return false


func _tile_file_path(order: int, face: int, tx: int, ty: int) -> String:
	var dir := "%s/order_%d/face_%d" % [tiles_root, order, face]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	return ProjectSettings.globalize_path("%s/tile_%d_%d.png" % [dir, tx, ty])


func _save_tile_image(order: int, face: int, tx: int, ty: int, img: Image) -> void:
	var p := _tile_file_path(order, face, tx, ty)
	img.save_png(p)
	var key := Healpix.tile_key(order, face, tx, ty)
	var tiles: Dictionary = _manifest.get("tiles", {})
	tiles[key] = { "order": order, "face": face, "tx": tx, "ty": ty, "path": p }
	_manifest["tiles"] = tiles


func _rebuild_visible_tiles() -> void:
	## Renders highest-detail leaf HEALPix tiles on the spherical sky dome (no Z-fighting between LODs).
	for k in _tile_nodes.keys():
		(_tile_nodes[k] as Node).queue_free()
	_tile_nodes.clear()

	var tiles: Dictionary = _manifest.get("tiles", {})
	if tiles.is_empty():
		return

	# Determine leaf tiles (tiles that do not have higher-order children) so each sky patch draws cleanly once
	var leaf_tiles: Array[Dictionary] = []
	for k in tiles.keys():
		var td: Dictionary = tiles[k]
		var o := int(td["order"])
		var f := int(td["face"])
		var tx := int(td["tx"])
		var ty := int(td["ty"])
		var has_child := false
		if o < Healpix.MAX_ORDER:
			for qy in range(2):
				for qx in range(2):
					if tiles.has(Healpix.tile_key(o + 1, f, tx * 2 + qx, ty * 2 + qy)):
						has_child = true
						break
				if has_child:
					break
		if not has_child:
			leaf_tiles.append(td)

	for td in leaf_tiles:
		var path := str(td.get("path", ""))
		if not FileAccess.file_exists(path):
			continue
		var img := Image.new()
		if img.load(path) != OK:
			continue
		img.generate_mipmaps()
		var tex := ImageTexture.create_from_image(img)
		var mesh := Healpix.build_tile_sphere_mesh(
			int(td["order"]),
			int(td["face"]),
			int(td["tx"]),
			int(td["ty"]),
			SPHERE_RADIUS,
			6 if int(td["order"]) >= 5 else 10
		)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_texture = tex
		mat.albedo_color = Color(1.0, 1.0, 1.0, layer_opacity)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.render_priority = -5

		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		var key := Healpix.tile_key(int(td["order"]), int(td["face"]), int(td["tx"]), int(td["ty"]))
		mi.name = "HP_" + key
		add_child(mi)
		_tile_nodes[key] = mi

	visible = layer_visible


func _load_manifest() -> void:
	if not FileAccess.file_exists(manifest_path):
		return
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if f == null:
		return
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) == TYPE_DICTIONARY:
		_manifest = data


func _save_manifest() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tiles_root))
	var f := FileAccess.open(manifest_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_manifest, "  "))
	f.close()
