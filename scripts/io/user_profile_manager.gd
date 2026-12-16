class_name UserProfileManager
extends RefCounted

## Manages local User Profiles for Skyframes / Beholder VR.
## Each user profile has its own strictly isolated directory under user://users/<user_id>/:
##   - avatar.png              (User profile picture: custom uploaded photo or generated celestial emblem)
##   - settings.json           (Language, color scheme, font, modules, audio, display, integration settings)
##   - credentials.json        (Isolated per-user 3rd-party API keys, Google Drive auth/sync info, tokens)
##   - skymap_tiles/           (Private per-user HEALPix photographic sky map & manifest.json)
##   - canvas_mosaics.json     (Private per-user saved sky canvas mosaic layers)
##   - observer_locations.json (Private per-user observation sites & active observatory)
##   - optics_presets.json     (Private per-user optical train equipment presets)
##   - exports/                (Private per-user Skyframes & N.I.N.A. exports)

const USERS_ROOT := "user://users"
const REGISTRY_PATH := "user://users/registry.json"
const SCHEMA_VERSION := 1

const AVATAR_PRESETS := [
	{ "id": "beholder_emblem", "label": "Beholder", "bg1": Color(0.12, 0.20, 0.36), "bg2": Color(0.04, 0.07, 0.14), "ring": Color(0.86, 0.70, 0.36) },
	{ "id": "nebula_cyan", "label": "Nebula", "bg1": Color(0.08, 0.32, 0.54), "bg2": Color(0.03, 0.08, 0.18), "ring": Color(0.32, 0.88, 1.0) },
	{ "id": "beholder_brass", "label": "Brass", "bg1": Color(0.36, 0.27, 0.12), "bg2": Color(0.09, 0.08, 0.14), "ring": Color(0.95, 0.78, 0.38) },
	{ "id": "aurora_emerald", "label": "Aurora", "bg1": Color(0.06, 0.34, 0.28), "bg2": Color(0.03, 0.09, 0.12), "ring": Color(0.28, 0.96, 0.65) },
	{ "id": "mars_crimson", "label": "Crimson", "bg1": Color(0.42, 0.10, 0.12), "bg2": Color(0.10, 0.03, 0.04), "ring": Color(1.0, 0.42, 0.34) },
	{ "id": "lunar_silver", "label": "Lunar", "bg1": Color(0.26, 0.30, 0.38), "bg2": Color(0.08, 0.09, 0.13), "ring": Color(0.86, 0.90, 0.96) },
]

var users: Array[Dictionary] = []
var active_user_id: String = ""
var last_active_user_id: String = ""


func load_registry() -> void:
	users.clear()
	last_active_user_id = ""
	if not FileAccess.file_exists(REGISTRY_PATH):
		return
	var txt := FileAccess.get_file_as_string(REGISTRY_PATH)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d := parsed as Dictionary
	last_active_user_id = str(d.get("last_active_user_id", ""))
	for item in d.get("users", []):
		if typeof(item) == TYPE_DICTIONARY:
			var u := item as Dictionary
			users.append({
				"id": str(u.get("id", "")),
				"name": str(u.get("name", "Observer")),
				"avatar_preset": str(u.get("avatar_preset", "nebula_cyan")),
				"has_custom_avatar": bool(u.get("has_custom_avatar", false)),
				"created_utc": str(u.get("created_utc", "")),
				"last_used_utc": str(u.get("last_used_utc", "")),
			})


func save_registry() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USERS_ROOT))
	var payload := {
		"schema_version": SCHEMA_VERSION,
		"last_active_user_id": last_active_user_id,
		"users": users,
	}
	var f := FileAccess.open(REGISTRY_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return true


func get_user_by_id(uid: String) -> Dictionary:
	for u in users:
		if str(u["id"]) == uid:
			return u
	return {}


func get_active_user() -> Dictionary:
	return get_user_by_id(active_user_id)


func set_active_user(uid: String) -> bool:
	var u := get_user_by_id(uid)
	if u.is_empty():
		return false
	active_user_id = uid
	last_active_user_id = uid
	u["last_used_utc"] = Time.get_datetime_string_from_system(true, true)
	ensure_user_dirs(uid)
	save_registry()
	return true


func create_user(
	display_name: String,
	avatar_preset: String = "nebula_cyan",
	custom_avatar_src_path: String = "",
	import_legacy: bool = false
) -> Dictionary:
	var clean_name := display_name.strip_edges()
	if clean_name == "":
		clean_name = "Observer %d" % (users.size() + 1)
	var slug := _make_slug(clean_name)
	var uid := "%s_%d" % [slug, Time.get_ticks_usec() % 1000000]
	while not get_user_by_id(uid).is_empty():
		uid += "x"

	var now := Time.get_datetime_string_from_system(true, true)
	var entry := {
		"id": uid,
		"name": clean_name,
		"avatar_preset": avatar_preset if avatar_preset != "" else "nebula_cyan",
		"has_custom_avatar": false,
		"created_utc": now,
		"last_used_utc": now,
	}
	users.append(entry)
	ensure_user_dirs(uid)

	if custom_avatar_src_path != "" and set_user_avatar_from_file(uid, custom_avatar_src_path):
		entry["has_custom_avatar"] = true
	else:
		_generate_and_save_preset_avatar(uid, str(entry["avatar_preset"]), clean_name)

	if import_legacy:
		import_legacy_data_to_user(uid)

	save_registry()
	return entry


func update_user(
	uid: String,
	new_name: String,
	avatar_preset: String = "",
	custom_avatar_src_path: String = ""
) -> bool:
	var u := get_user_by_id(uid)
	if u.is_empty():
		return false
	var clean_name := new_name.strip_edges()
	if clean_name != "":
		u["name"] = clean_name
	if custom_avatar_src_path != "" and set_user_avatar_from_file(uid, custom_avatar_src_path):
		u["has_custom_avatar"] = true
	elif avatar_preset != "":
		u["avatar_preset"] = avatar_preset
		u["has_custom_avatar"] = false
		_generate_and_save_preset_avatar(uid, avatar_preset, str(u["name"]))
	elif not bool(u.get("has_custom_avatar", false)):
		_generate_and_save_preset_avatar(uid, str(u.get("avatar_preset", "nebula_cyan")), str(u["name"]))
	save_registry()
	return true


func delete_user(uid: String) -> bool:
	var idx := -1
	for i in range(users.size()):
		if str(users[i]["id"]) == uid:
			idx = i
			break
	if idx < 0:
		return false
	users.remove_at(idx)
	if active_user_id == uid:
		active_user_id = ""
	if last_active_user_id == uid:
		last_active_user_id = str(users[0]["id"]) if not users.is_empty() else ""
	_delete_dir_recursive(ProjectSettings.globalize_path(get_user_dir(uid)))
	save_registry()
	return true


func ensure_user_dirs(uid: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(get_user_dir(uid)))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(get_skymap_dir(uid)))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(get_exports_dir(uid)))


func get_user_dir(uid: String) -> String:
	return USERS_ROOT.path_join(uid)


func get_avatar_path(uid: String) -> String:
	return get_user_dir(uid).path_join("avatar.png")


func get_settings_path(uid: String) -> String:
	return get_user_dir(uid).path_join("settings.json")


func get_credentials_path(uid: String) -> String:
	return get_user_dir(uid).path_join("credentials.json")


func get_skymap_dir(uid: String) -> String:
	return get_user_dir(uid).path_join("skymap_tiles")


func get_canvas_layers_path(uid: String) -> String:
	return get_user_dir(uid).path_join("canvas_mosaics.json")


func get_locations_path(uid: String) -> String:
	return get_user_dir(uid).path_join("observer_locations.json")


func get_optics_path(uid: String) -> String:
	return get_user_dir(uid).path_join("optics_presets.json")


func get_exports_dir(uid: String) -> String:
	return get_user_dir(uid).path_join("exports")


func has_legacy_data() -> bool:
	return (
		FileAccess.file_exists("user://settings.json")
		or FileAccess.file_exists("user://canvas_mosaics.json")
		or FileAccess.file_exists("user://optics_presets.json")
		or FileAccess.file_exists("user://observer_locations.json")
		or FileAccess.file_exists("user://skymap_tiles/manifest.json")
	)


func import_legacy_data_to_user(uid: String) -> void:
	## Copies legacy single-user root files cleanly into a user's isolated profile directory.
	ensure_user_dirs(uid)
	var file_pairs := [
		["user://settings.json", get_settings_path(uid)],
		["user://canvas_mosaics.json", get_canvas_layers_path(uid)],
		["user://optics_presets.json", get_optics_path(uid)],
		["user://observer_locations.json", get_locations_path(uid)],
	]
	for pair in file_pairs:
		var src := ProjectSettings.globalize_path(str(pair[0]))
		var dst := ProjectSettings.globalize_path(str(pair[1]))
		if FileAccess.file_exists(src) and not FileAccess.file_exists(dst):
			DirAccess.copy_absolute(src, dst)

	var leg_tiles := ProjectSettings.globalize_path("user://skymap_tiles")
	var dst_tiles := ProjectSettings.globalize_path(get_skymap_dir(uid))
	if DirAccess.dir_exists_absolute(leg_tiles):
		_copy_dir_recursive(leg_tiles, dst_tiles)
		# Rewrite absolute tile paths inside copied manifest.json so they point to this user's private skymap_tiles dir!
		var mp := get_skymap_dir(uid).path_join("manifest.json")
		if FileAccess.file_exists(mp):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(mp))
			if typeof(parsed) == TYPE_DICTIONARY:
				var mf := parsed as Dictionary
				var tiles: Dictionary = mf.get("tiles", {})
				for k in tiles.keys():
					var td: Dictionary = tiles[k]
					var old_p := str(td.get("path", "")).replace("\\", "/")
					var leg_norm := leg_tiles.replace("\\", "/")
					var dst_norm := dst_tiles.replace("\\", "/")
					if old_p.begins_with(leg_norm):
						td["path"] = dst_norm + old_p.substr(leg_norm.length())
				var f := FileAccess.open(mp, FileAccess.WRITE)
				if f != null:
					f.store_string(JSON.stringify(mf, "  "))
					f.close()


func set_user_avatar_from_file(uid: String, src_path: String) -> bool:
	var abs_src := ProjectSettings.globalize_path(src_path)
	if not FileAccess.file_exists(abs_src):
		return false
	var img := Image.new()
	if img.load(abs_src) != OK or img.is_empty():
		return false
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	# Center-crop to 1:1 square and smoothly resize to 256x256
	var w := img.get_width()
	var h := img.get_height()
	var side := mini(w, h)
	var x0 := (w - side) / 2
	var y0 := (h - side) / 2
	var sq := img.get_region(Rect2i(x0, y0, side, side))
	sq.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	_apply_circular_mask_and_ring(sq, Color(0.42, 0.86, 1.0, 0.92))
	ensure_user_dirs(uid)
	return sq.save_png(ProjectSettings.globalize_path(get_avatar_path(uid))) == OK


func load_user_avatar_texture(uid: String) -> ImageTexture:
	var ap := ProjectSettings.globalize_path(get_avatar_path(uid))
	if not FileAccess.file_exists(ap):
		var u := get_user_by_id(uid)
		_generate_and_save_preset_avatar(uid, str(u.get("avatar_preset", "nebula_cyan")), str(u.get("name", "U")))
	var img := Image.new()
	if FileAccess.file_exists(ap) and img.load(ap) == OK:
		return ImageTexture.create_from_image(img)
	return build_preset_avatar_texture("nebula_cyan", "U")


func _generate_and_save_preset_avatar(uid: String, preset_id: String, display_name: String) -> void:
	var img := build_preset_avatar_image(preset_id, display_name)
	ensure_user_dirs(uid)
	img.save_png(ProjectSettings.globalize_path(get_avatar_path(uid)))


static func build_preset_avatar_texture(preset_id: String, display_name: String) -> ImageTexture:
	return ImageTexture.create_from_image(build_preset_avatar_image(preset_id, display_name))


static func build_preset_avatar_image(preset_id: String, display_name: String) -> Image:
	if preset_id == "beholder_emblem":
		var icon_p := ProjectSettings.globalize_path("res://images/beholder_app_icon.png")
		if FileAccess.file_exists(icon_p):
			var bimg := Image.new()
			if bimg.load(icon_p) == OK:
				if bimg.get_format() != Image.FORMAT_RGBA8:
					bimg.convert(Image.FORMAT_RGBA8)
				bimg.resize(256, 256, Image.INTERPOLATE_LANCZOS)
				_apply_circular_mask_and_ring(bimg, Color(0.88, 0.72, 0.36, 0.96))
				return bimg

	var spec: Dictionary = AVATAR_PRESETS[1]
	for p in AVATAR_PRESETS:
		if str(p["id"]) == preset_id:
			spec = p
			break
	var bg1: Color = spec["bg1"]
	var bg2: Color = spec["bg2"]
	var ring_c: Color = spec["ring"]

	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := float(sz) * 0.5
	var max_r := c - 4.0
	var seed_hash := display_name.hash()

	for y in range(sz):
		for x in range(sz):
			var dx := float(x) + 0.5 - c
			var dy := float(y) + 0.5 - c
			var dist := sqrt(dx * dx + dy * dy)
			if dist > max_r + 1.2:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var edge_a := clampf((max_r + 1.2 - dist) / 1.5, 0.0, 1.0)
			var t := clampf(dist / max_r, 0.0, 1.0)
			var col := bg1.lerp(bg2, pow(t, 0.85))

			# Subtle astronomical reticle rings & crosshair
			var d_ring1 := absf(dist - max_r * 0.72)
			var d_ring2 := absf(dist - max_r * 0.44)
			if d_ring1 < 1.35:
				col = col.lerp(ring_c, 0.32 * (1.0 - d_ring1 / 1.35))
			if d_ring2 < 1.1:
				col = col.lerp(ring_c, 0.22 * (1.0 - d_ring2 / 1.1))
			# Stylized telescope / astrolabe silhouette star in center
			var ang := atan2(dy, dx)
			var star_r := (0.28 + 0.14 * cos(ang * 4.0) + 0.06 * cos(ang * 8.0)) * max_r
			if dist < star_r:
				var glow := clampf(1.0 - dist / maxf(star_r, 1.0), 0.0, 1.0)
				col = col.lerp(ring_c.lightened(0.45), glow * 0.82)

			# Deterministic subtle background stars unique to this user
			var h_val := ((x * 73856093) ^ (y * 19349663) ^ seed_hash) & 0xFFF
			if h_val < 5 and dist > max_r * 0.35 and dist < max_r * 0.90:
				col = col.lerp(Color(1.0, 0.98, 0.90), 0.78)

			# Outer metallic border ring
			if dist > max_r - 5.5:
				var rf := clampf((dist - (max_r - 5.5)) / 2.2, 0.0, 1.0)
				col = col.lerp(ring_c, rf * 0.95)
			col.a = edge_a
			img.set_pixel(x, y, col)

	return img


static func _apply_circular_mask_and_ring(img: Image, ring_col: Color) -> void:
	var sz := img.get_width()
	var c := float(sz) * 0.5
	var max_r := c - 3.0
	for y in range(sz):
		for x in range(sz):
			var dx := float(x) + 0.5 - c
			var dy := float(y) + 0.5 - c
			var dist := sqrt(dx * dx + dy * dy)
			if dist > max_r + 1.2:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif dist > max_r - 4.5:
				var edge_a := clampf((max_r + 1.2 - dist) / 1.5, 0.0, 1.0)
				var px := img.get_pixel(x, y)
				var mix_k := clampf((dist - (max_r - 4.5)) / 2.0, 0.0, 1.0)
				var out_c := px.lerp(ring_col, mix_k * 0.92)
				out_c.a = edge_a
				img.set_pixel(x, y, out_c)


static func _make_slug(raw: String) -> String:
	var s := raw.to_lower().strip_edges()
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "_" or ch == "-":
			out += "_"
	return out.left(20) if out != "" else "user"


static func _copy_dir_recursive(src_abs: String, dst_abs: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst_abs)
	var d := DirAccess.open(src_abs)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var s_p := src_abs.path_join(entry)
			var d_p := dst_abs.path_join(entry)
			if d.current_is_dir():
				_copy_dir_recursive(s_p, d_p)
			else:
				DirAccess.copy_absolute(s_p, d_p)
		entry = d.get_next()
	d.list_dir_end()


static func _delete_dir_recursive(dir_abs: String) -> void:
	var d := DirAccess.open(dir_abs)
	if d == null:
		return
	d.list_dir_begin()
	var entry := d.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var p := dir_abs.path_join(entry)
			if d.current_is_dir():
				_delete_dir_recursive(p)
			else:
				DirAccess.remove_absolute(p)
		entry = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(dir_abs)
