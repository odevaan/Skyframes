class_name OpticsManager
extends RefCounted

## Manages Optical Train component presets (Cameras, Lenses, Reducers/Extenders)
## with full Save / Edit / Remove persistence in user://optics_presets.json,
## seeded from res://data/presets/optics_presets.json on first run.

const PRESETS_PATH := "res://data/presets/optics_presets.json"
const USER_PRESETS_PATH := "user://optics_presets.json"

var storage_path: String = USER_PRESETS_PATH
var cameras: Array[Dictionary] = []
var lenses: Array[Dictionary] = []
var reducers: Array[Dictionary] = []

var active_camera_id: String = ""
var active_lens_id: String = ""
var active_reducer_id: String = ""


func set_storage_path(p_path: String) -> void:
	storage_path = p_path if p_path != "" else USER_PRESETS_PATH


func load_bundled_defaults() -> void:
	## Loads strictly read-only bundled optical presets (used before user profile login).
	var saved_p := storage_path
	storage_path = PRESETS_PATH
	load_presets()
	storage_path = saved_p


func load_presets() -> void:
	cameras.clear()
	lenses.clear()
	reducers.clear()

	var data = _read_json(storage_path)
	if not _is_valid_presets_dict(data):
		data = _read_json(PRESETS_PATH)

	if typeof(data) == TYPE_DICTIONARY:
		active_camera_id = str(data.get("active_camera_id", data.get("default_camera_id", "")))
		active_lens_id = str(data.get("active_lens_id", data.get("default_lens_id", "")))
		active_reducer_id = str(data.get("active_reducer_id", data.get("default_reducer_id", "")))

		for c in data.get("cameras", []):
			if typeof(c) == TYPE_DICTIONARY:
				var sw := maxf(1.0, float(c.get("sensor_width_mm", 23.5)))
				var sh := maxf(1.0, float(c.get("sensor_height_mm", 15.6)))
				var pp := maxf(0.5, float(c.get("pixel_pitch_um", 3.76)))
				cameras.append({
					"id": str(c.get("id", "cam_%d" % cameras.size())),
					"name": str(c.get("name", "Camera")),
					"sensor_width_mm": sw,
					"sensor_height_mm": sh,
					"pixel_pitch_um": pp,
					"resolution_x": int(c.get("resolution_x", int(round((sw * 1000.0) / pp)))),
					"resolution_y": int(c.get("resolution_y", int(round((sh * 1000.0) / pp)))),
					"notes": str(c.get("notes", "")),
				})

		for l in data.get("lenses", []):
			if typeof(l) == TYPE_DICTIONARY:
				lenses.append({
					"id": str(l.get("id", "lens_%d" % lenses.size())),
					"name": str(l.get("name", "Lens")),
					"focal_length_mm": maxf(4.0, float(l.get("focal_length_mm", 300.0))),
					"f_number": maxf(0.5, float(l.get("f_number", 2.8))),
					"recommended_reducer_id": str(l.get("recommended_reducer_id", "")),
					"notes": str(l.get("notes", "")),
				})

		for r in data.get("reducers", []):
			if typeof(r) == TYPE_DICTIONARY:
				reducers.append({
					"id": str(r.get("id", "red_%d" % reducers.size())),
					"name": str(r.get("name", "Reducer")),
					"factor": clampf(float(r.get("factor", 1.0)), 0.25, 5.0),
					"notes": str(r.get("notes", "")),
				})

	if get_camera_by_id(active_camera_id).is_empty() and not cameras.is_empty():
		active_camera_id = str(cameras[0]["id"])
	if get_lens_by_id(active_lens_id).is_empty() and not lenses.is_empty():
		active_lens_id = str(lenses[0]["id"])
	if get_reducer_by_id(active_reducer_id).is_empty() and not reducers.is_empty():
		active_reducer_id = str(reducers[0]["id"])


func save_presets() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(storage_path.get_base_dir()))
	var payload := {
		"format": "skyframes_optics_v1",
		"active_camera_id": active_camera_id,
		"active_lens_id": active_lens_id,
		"active_reducer_id": active_reducer_id,
		"cameras": cameras,
		"lenses": lenses,
		"reducers": reducers,
	}
	var f := FileAccess.open(storage_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return true


func to_presets_dict() -> Dictionary:
	return {
		"active_camera_id": active_camera_id,
		"active_lens_id": active_lens_id,
		"active_reducer_id": active_reducer_id,
		"cameras": cameras,
		"lenses": lenses,
		"reducers": reducers,
	}


func apply_active_to_optics(optics: OpticsCalculator) -> void:
	var cam := get_camera_by_id(active_camera_id)
	if not cam.is_empty():
		optics.camera_name = str(cam["name"])
		optics.sensor_width_mm = float(cam["sensor_width_mm"])
		optics.sensor_height_mm = float(cam["sensor_height_mm"])
		optics.pixel_pitch_um = float(cam["pixel_pitch_um"])
	var lens := get_lens_by_id(active_lens_id)
	if not lens.is_empty():
		optics.lens_name = str(lens["name"])
		optics.focal_length_mm = float(lens["focal_length_mm"])
		optics.f_number = float(lens["f_number"])
	var red := get_reducer_by_id(active_reducer_id)
	if not red.is_empty():
		optics.reducer_name = str(red["name"])
		optics.reducer_factor = float(red["factor"])


# --- Cameras CRUD ---

func get_camera_by_id(cam_id: String) -> Dictionary:
	for c in cameras:
		if str(c["id"]) == cam_id:
			return c
	return {}


func add_camera(cam_name: String, sensor_w_mm: float, sensor_h_mm: float, pixel_pitch_um: float) -> Dictionary:
	var clean := cam_name.strip_edges()
	if clean == "":
		clean = "Camera (%.1f×%.1fmm)" % [sensor_w_mm, sensor_h_mm]
	var sw := snappedf(clampf(sensor_w_mm, 1.0, 100.0), 0.01)
	var sh := snappedf(clampf(sensor_h_mm, 1.0, 100.0), 0.01)
	var pp := snappedf(clampf(pixel_pitch_um, 0.5, 25.0), 0.01)
	var item := {
		"id": "cam_%d" % Time.get_ticks_usec(),
		"name": clean,
		"sensor_width_mm": sw,
		"sensor_height_mm": sh,
		"pixel_pitch_um": pp,
		"resolution_x": int(round((sw * 1000.0) / pp)),
		"resolution_y": int(round((sh * 1000.0) / pp)),
		"notes": "Custom user camera",
	}
	cameras.append(item)
	active_camera_id = str(item["id"])
	save_presets()
	return item


func update_camera(cam_id: String, new_name: String, sensor_w_mm: float, sensor_h_mm: float, pixel_pitch_um: float) -> bool:
	for i in range(cameras.size()):
		if str(cameras[i]["id"]) == cam_id:
			var clean := new_name.strip_edges()
			if clean != "":
				cameras[i]["name"] = clean
			var sw := snappedf(clampf(sensor_w_mm, 1.0, 100.0), 0.01)
			var sh := snappedf(clampf(sensor_h_mm, 1.0, 100.0), 0.01)
			var pp := snappedf(clampf(pixel_pitch_um, 0.5, 25.0), 0.01)
			cameras[i]["sensor_width_mm"] = sw
			cameras[i]["sensor_height_mm"] = sh
			cameras[i]["pixel_pitch_um"] = pp
			cameras[i]["resolution_x"] = int(round((sw * 1000.0) / pp))
			cameras[i]["resolution_y"] = int(round((sh * 1000.0) / pp))
			active_camera_id = cam_id
			save_presets()
			return true
	return false


func remove_camera(cam_id: String) -> bool:
	if cameras.size() <= 1:
		return false
	for i in range(cameras.size()):
		if str(cameras[i]["id"]) == cam_id:
			cameras.remove_at(i)
			if active_camera_id == cam_id:
				active_camera_id = str(cameras[0]["id"])
			save_presets()
			return true
	return false


# --- Lenses CRUD ---

func get_lens_by_id(lens_id: String) -> Dictionary:
	for l in lenses:
		if str(l["id"]) == lens_id:
			return l
	return {}


func add_lens(lens_name: String, focal_mm: float, f_num: float, recommended_reducer_id: String = "") -> Dictionary:
	var clean := lens_name.strip_edges()
	if clean == "":
		clean = "%.0fmm f/%.1f" % [focal_mm, f_num]
	var item := {
		"id": "lens_%d" % Time.get_ticks_usec(),
		"name": clean,
		"focal_length_mm": snappedf(clampf(focal_mm, 4.0, 5000.0), 0.1),
		"f_number": snappedf(clampf(f_num, 0.5, 32.0), 0.05),
		"recommended_reducer_id": recommended_reducer_id,
		"notes": "Custom user lens/telescope",
	}
	lenses.append(item)
	active_lens_id = str(item["id"])
	save_presets()
	return item


func update_lens(lens_id: String, new_name: String, focal_mm: float, f_num: float, recommended_reducer_id: String = "") -> bool:
	for i in range(lenses.size()):
		if str(lenses[i]["id"]) == lens_id:
			var clean := new_name.strip_edges()
			if clean != "":
				lenses[i]["name"] = clean
			lenses[i]["focal_length_mm"] = snappedf(clampf(focal_mm, 4.0, 5000.0), 0.1)
			lenses[i]["f_number"] = snappedf(clampf(f_num, 0.5, 32.0), 0.05)
			if recommended_reducer_id != "":
				lenses[i]["recommended_reducer_id"] = recommended_reducer_id
			active_lens_id = lens_id
			save_presets()
			return true
	return false


func remove_lens(lens_id: String) -> bool:
	if lenses.size() <= 1:
		return false
	for i in range(lenses.size()):
		if str(lenses[i]["id"]) == lens_id:
			lenses.remove_at(i)
			if active_lens_id == lens_id:
				active_lens_id = str(lenses[0]["id"])
			save_presets()
			return true
	return false


# --- Reducers / Extenders CRUD ---

func get_reducer_by_id(red_id: String) -> Dictionary:
	for r in reducers:
		if str(r["id"]) == red_id:
			return r
	return {}


func add_reducer(red_name: String, factor: float) -> Dictionary:
	var clean := red_name.strip_edges()
	var fac := snappedf(clampf(factor, 0.25, 5.0), 0.01)
	if clean == "":
		clean = "%.2fx %s" % [fac, "Reducer" if fac < 1.0 else "Extender"]
	var item := {
		"id": "red_%d" % Time.get_ticks_usec(),
		"name": clean,
		"factor": fac,
		"notes": "Custom user reducer/extender",
	}
	reducers.append(item)
	active_reducer_id = str(item["id"])
	save_presets()
	return item


func update_reducer(red_id: String, new_name: String, factor: float) -> bool:
	for i in range(reducers.size()):
		if str(reducers[i]["id"]) == red_id:
			var clean := new_name.strip_edges()
			if clean != "":
				reducers[i]["name"] = clean
			reducers[i]["factor"] = snappedf(clampf(factor, 0.25, 5.0), 0.01)
			active_reducer_id = red_id
			save_presets()
			return true
	return false


func remove_reducer(red_id: String) -> bool:
	if reducers.size() <= 1:
		return false
	for i in range(reducers.size()):
		if str(reducers[i]["id"]) == red_id:
			reducers.remove_at(i)
			if active_reducer_id == red_id:
				active_reducer_id = str(reducers[0]["id"])
			save_presets()
			return true
	return false


static func _is_valid_presets_dict(data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var d := data as Dictionary
	return (
		typeof(d.get("cameras", null)) == TYPE_ARRAY and not (d["cameras"] as Array).is_empty()
		and typeof(d.get("lenses", null)) == TYPE_ARRAY and not (d["lenses"] as Array).is_empty()
		and typeof(d.get("reducers", null)) == TYPE_ARRAY and not (d["reducers"] as Array).is_empty()
	)


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	return data
