class_name CatalogLoader
extends RefCounted

## Loads and merges starter + extensible user astronomical catalogs:
## - HYG stars (res://data/catalogs/stars_starter.json)
## - OpenNGC DSOs (res://data/catalogs/dso_starter.json)
## - IAU Constellation lines (res://data/catalogs/constellations.json)
## - Extra user JSON catalogs dropped into res://data/catalogs/extra/ or user://catalogs/

var stars: Array = []          # Each item: [ra_deg, dec_deg, mag, bv, name, con]
var named_stars: Array = []    # Subset of stars with proper/Bayer names for browser search
var dsos: Array[Dictionary] = []
var constellations: Array[Dictionary] = []
var optics_presets: Dictionary = {}


func load_all() -> void:
	stars.clear()
	named_stars.clear()
	dsos.clear()
	constellations.clear()

	_load_stars_file("res://data/catalogs/stars_starter.json")
	_load_dso_file("res://data/catalogs/dso_starter.json")
	_load_constellations_file("res://data/catalogs/constellations.json")
	_load_optics_presets("res://data/presets/optics_presets.json")

	# Merge any extensible catalogs placed in res://data/catalogs/extra/ or user://catalogs/
	_merge_extra_dir("res://data/catalogs/extra")
	_merge_extra_dir("user://catalogs")

	# Build searchable bright/named star list
	for s in stars:
		if s.size() >= 6 and str(s[4]) != "" and float(s[2]) <= 4.5:
			named_stars.append({
				"id": str(s[4]),
				"catalog_id": str(s[4]),
				"messier": "",
				"name": str(s[4]),
				"common_name": str(s[4]),
				"type": "Star",
				"constellation": str(s[5]),
				"ra_deg": float(s[0]),
				"dec_deg": float(s[1]),
				"maj_ax_arcmin": 1.0,
				"min_ax_arcmin": 1.0,
				"pos_ang_deg": 0.0,
				"mag": float(s[2]),
			})

	# Sort DSOs by brightness/fame (Messier first, then common named, then magnitude)
	dsos.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_m := 0 if str(a.get("messier", "")) != "" else (1 if str(a.get("common_name", "")) != "" else 2)
		var b_m := 0 if str(b.get("messier", "")) != "" else (1 if str(b.get("common_name", "")) != "" else 2)
		if a_m != b_m:
			return a_m < b_m
		return float(a.get("mag", 20.0)) < float(b.get("mag", 20.0))
	)


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var txt := f.get_as_text()
	f.close()
	return JSON.parse_string(txt)


func _load_stars_file(path: String) -> void:
	var data = _read_json(path)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var arr = data.get("stars", [])
	if typeof(arr) == TYPE_ARRAY:
		stars.append_array(arr)


func _load_dso_file(path: String) -> void:
	var data = _read_json(path)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var objs = data.get("objects", [])
	if typeof(objs) != TYPE_ARRAY:
		return
	var existing_ids := {}
	for existing in dsos:
		existing_ids[str(existing.get("id", ""))] = true
	for obj in objs:
		if typeof(obj) == TYPE_DICTIONARY:
			var oid := str(obj.get("id", obj.get("catalog_id", "")))
			if oid != "" and not existing_ids.has(oid):
				existing_ids[oid] = true
				dsos.append(obj)


func _load_constellations_file(path: String) -> void:
	var data = _read_json(path)
	if typeof(data) != TYPE_DICTIONARY:
		return
	var arr = data.get("constellations", [])
	if typeof(arr) == TYPE_ARRAY:
		for c in arr:
			if typeof(c) == TYPE_DICTIONARY:
				constellations.append(c)


func _load_optics_presets(path: String) -> void:
	var data = _read_json(path)
	if typeof(data) == TYPE_DICTIONARY:
		optics_presets = data


func _merge_extra_dir(dir_path: String) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if not d.current_is_dir() and fname.to_lower().ends_with(".json"):
			var full := dir_path.path_join(fname)
			var data = _read_json(full)
			if typeof(data) == TYPE_DICTIONARY:
				var fmt := str(data.get("format", ""))
				if fmt.begins_with("skyframes_stars") or data.has("stars"):
					_load_stars_file(full)
				elif fmt.begins_with("skyframes_dso") or data.has("objects"):
					_load_dso_file(full)
		fname = d.get_next()
	d.list_dir_end()


func search_objects(
	query: String,
	type_filter: String = "All",
	constellation_filter: String = "All",
	max_mag: float = 16.0,
	min_size_arcmin: float = 0.0,
	limit: int = 80
) -> Array[Dictionary]:
	var q := query.strip_edges().to_lower()
	var results: Array[Dictionary] = []
	var pool: Array = []

	if type_filter == "Stars":
		pool = named_stars
	elif type_filter == "All":
		pool = dsos + named_stars
	else:
		pool = dsos

	for obj in pool:
		if typeof(obj) != TYPE_DICTIONARY:
			continue
		var otype := str(obj.get("type", ""))
		if not _matches_type_group(otype, type_filter):
			continue
		if constellation_filter != "All" and str(obj.get("constellation", "")).to_lower() != constellation_filter.to_lower():
			continue
		if float(obj.get("mag", 20.0)) > max_mag:
			continue
		if float(obj.get("maj_ax_arcmin", 0.0)) < min_size_arcmin and otype != "Star":
			continue

		if q != "":
			var hay := (
				str(obj.get("id", "")) + " "
				+ str(obj.get("catalog_id", "")) + " "
				+ str(obj.get("messier", "")) + " "
				+ str(obj.get("name", "")) + " "
				+ str(obj.get("common_name", "")) + " "
				+ str(obj.get("constellation", ""))
			).to_lower()
			if not hay.contains(q):
				continue

		results.append(obj)
		if results.size() >= limit:
			break
	return results


static func _matches_type_group(otype: String, group: String) -> bool:
	match group:
		"All":
			return true
		"Galaxies":
			return otype in ["G", "GPair", "GTrpl", "GGroup"]
		"Nebulae":
			return otype in ["EmN", "RfN", "Neb", "HII", "DrkN", "Cl+N"]
		"Planetary / SNR":
			return otype in ["PN", "SNR"]
		"Clusters":
			return otype in ["OCl", "GCl", "*Ass"]
		"Stars":
			return otype == "Star"
		_:
			return true


func get_constellation_codes() -> PackedStringArray:
	var seen := {}
	var codes := PackedStringArray(["All"])
	for d in dsos:
		var c := str(d.get("constellation", "")).strip_edges()
		if c != "" and not seen.has(c):
			seen[c] = true
	var sorted_keys := seen.keys()
	sorted_keys.sort()
	for k in sorted_keys:
		codes.append(str(k))
	return codes
