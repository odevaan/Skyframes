class_name LocationManager
extends RefCounted

## Manages saved observation locations (famous observatories, dark-sky reserves,
## and custom user locations) with full persistence in user://observer_locations.json.

const PRESETS_PATH := "res://data/presets/observatories.json"
const USER_LOCATIONS_PATH := "user://observer_locations.json"

var storage_path: String = USER_LOCATIONS_PATH
var locations: Array[Dictionary] = []
var active_location_id: String = ""


func set_storage_path(p_path: String) -> void:
	storage_path = p_path if p_path != "" else USER_LOCATIONS_PATH


func load_bundled_defaults() -> void:
	## Loads strictly read-only bundled observatories (used before user profile login).
	var saved_p := storage_path
	storage_path = PRESETS_PATH
	load_locations()
	storage_path = saved_p


func load_locations() -> void:
	locations.clear()
	var preset_data = _read_json(PRESETS_PATH)
	var preset_by_id: Dictionary = {}
	var preset_list: Array[Dictionary] = []
	if typeof(preset_data) == TYPE_DICTIONARY:
		for p in preset_data.get("locations", []):
			if typeof(p) == TYPE_DICTIONARY:
				var norm := _normalize_loc(p, preset_list.size())
				preset_by_id[str(norm["id"])] = norm
				preset_list.append(norm)

	var data = _read_json(storage_path)
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("locations", null)) != TYPE_ARRAY or (data["locations"] as Array).is_empty():
		data = preset_data

	var seen_ids: Dictionary = {}
	if typeof(data) == TYPE_DICTIONARY:
		active_location_id = str(data.get("active_location_id", data.get("default_location_id", "")))
		for item in data.get("locations", []):
			if typeof(item) == TYPE_DICTIONARY:
				var norm := _normalize_loc(item, locations.size())
				var lid := str(norm["id"])
				# Enrich existing user entries with new built-in metadata (Bortle, elevation, description, remote info)
				if preset_by_id.has(lid):
					var pd: Dictionary = preset_by_id[lid]
					for meta_k in ["elevation_m", "bortle", "clear_nights", "description", "remote_hosting", "telescopes", "website"]:
						if not item.has(meta_k) and pd.has(meta_k):
							norm[meta_k] = pd[meta_k]
				locations.append(norm)
				seen_ids[lid] = true

	# Append newly bundled remote observatories if upgrading from v1 user file
	var upgraded := false
	for pd in preset_list:
		var pid := str(pd["id"])
		if not seen_ids.has(pid) and bool(pd.get("remote_hosting", false)):
			locations.append(pd.duplicate(true))
			seen_ids[pid] = true
			upgraded = true
	if upgraded:
		save_locations()

	if active_location_id == "" and not locations.is_empty():
		active_location_id = str(locations[0]["id"])


static func _normalize_loc(item: Dictionary, fallback_idx: int) -> Dictionary:
	return {
		"id": str(item.get("id", "loc_%d" % fallback_idx)),
		"name": str(item.get("name", "Custom Location")),
		"lat_deg": clampf(float(item.get("lat_deg", 0.0)), -90.0, 90.0),
		"lon_deg": clampf(float(item.get("lon_deg", 0.0)), -180.0, 180.0),
		"category": str(item.get("category", "Custom")),
		"elevation_m": int(item.get("elevation_m", 0)),
		"bortle": int(item.get("bortle", 0)),
		"clear_nights": int(item.get("clear_nights", 0)),
		"description": str(item.get("description", "")),
		"remote_hosting": bool(item.get("remote_hosting", str(item.get("category", "")) == "Remote Observatory")),
		"telescopes": str(item.get("telescopes", "")),
		"website": str(item.get("website", "")),
	}


func save_locations() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(storage_path.get_base_dir()))
	var payload := {
		"format": "skyframes_locations_v1",
		"active_location_id": active_location_id,
		"locations": locations,
	}
	var f := FileAccess.open(storage_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return true


func get_location_by_id(loc_id: String) -> Dictionary:
	for loc in locations:
		if str(loc["id"]) == loc_id:
			return loc
	return {}


func add_location(loc_name: String, lat_deg: float, lon_deg: float, category: String = "Custom") -> Dictionary:
	var clean_name := loc_name.strip_edges()
	if clean_name == "":
		clean_name = "Site (%.2f°, %.2f°)" % [lat_deg, lon_deg]
	var loc := {
		"id": "loc_%d" % Time.get_ticks_usec(),
		"name": clean_name,
		"lat_deg": snapped(clampf(lat_deg, -90.0, 90.0), 0.0001),
		"lon_deg": snapped(clampf(lon_deg, -180.0, 180.0), 0.0001),
		"category": category,
	}
	locations.append(loc)
	active_location_id = str(loc["id"])
	save_locations()
	return loc


func update_location(loc_id: String, new_name: String, lat_deg: float, lon_deg: float) -> bool:
	for i in range(locations.size()):
		if str(locations[i]["id"]) == loc_id:
			var clean_name := new_name.strip_edges()
			if clean_name != "":
				locations[i]["name"] = clean_name
			locations[i]["lat_deg"] = snapped(clampf(lat_deg, -90.0, 90.0), 0.0001)
			locations[i]["lon_deg"] = snapped(clampf(lon_deg, -180.0, 180.0), 0.0001)
			save_locations()
			return true
	return false


func remove_location(loc_id: String) -> bool:
	for i in range(locations.size()):
		if str(locations[i]["id"]) == loc_id:
			locations.remove_at(i)
			if active_location_id == loc_id:
				active_location_id = str(locations[0]["id"]) if not locations.is_empty() else ""
			save_locations()
			return true
	return false


func find_nearest(lat_deg: float, lon_deg: float, max_sep_deg: float = 4.0) -> Dictionary:
	var best := {}
	var best_sep := max_sep_deg
	var v_q := _latlon_unit(lat_deg, lon_deg)
	for loc in locations:
		var v_l := _latlon_unit(float(loc["lat_deg"]), float(loc["lon_deg"]))
		var sep := rad_to_deg(atan2(v_q.cross(v_l).length(), clampf(v_q.dot(v_l), -1.0, 1.0)))
		if sep < best_sep:
			best_sep = sep
			best = loc
	return best


static func _latlon_unit(lat_deg: float, lon_deg: float) -> Vector3:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon))


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	return data
