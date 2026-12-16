class_name MosaicSerializer
extends RefCounted

## Handles:
## 1. Skyframes native .json mosaic export & import
## 2. N.I.N.A. 3.x Advanced Sequencer .json export & import (Accepted Feature #4)
## 3. Multi-mosaic canvas layers persistence (Accepted Feature #9)

const CANVAS_LAYERS_PATH := "user://canvas_mosaics.json"
const USER_EXPORTS_DIR := "user://exports"

static var active_canvas_layers_path: String = CANVAS_LAYERS_PATH
static var active_exports_dir: String = USER_EXPORTS_DIR


static func set_user_paths(layers_path: String, exports_dir: String = "") -> void:
	active_canvas_layers_path = layers_path if layers_path != "" else CANVAS_LAYERS_PATH
	active_exports_dir = exports_dir if exports_dir != "" else USER_EXPORTS_DIR


static func ensure_export_dirs() -> Array[String]:
	var dirs: Array[String] = []
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(active_exports_dir))
	dirs.append(ProjectSettings.globalize_path(active_exports_dir))

	var docs_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if docs_dir != "":
		var sky_docs := docs_dir.path_join("Skyframes")
		var err := DirAccess.make_dir_recursive_absolute(sky_docs)
		if err == OK:
			dirs.append(sky_docs)
	return dirs


static func sanitize_filename(raw_name: String) -> String:
	var s := raw_name.strip_edges()
	if s == "":
		s = "mosaic"
	var out := ""
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch in ["_", "-"]:
			out += ch
		elif ch == " ":
			out += "_"
	return out if out != "" else "mosaic"


static func build_skyframes_json_dict(plan: Dictionary) -> Dictionary:
	var panels_out: Array[Dictionary] = []
	for p in plan.get("panels", []):
		if not bool(p.get("enabled", true)):
			continue
		panels_out.append({
			"index": int(p.get("index", 0)),
			"id": str(p.get("id", "")),
			"label": str(p.get("label", "")),
			"row": int(p.get("row", 0)),
			"col": int(p.get("col", 0)),
			"center_ra_deg": float(p.get("ra_deg", 0.0)),
			"center_dec_deg": float(p.get("dec_deg", 0.0)),
			"center_ra_hms": str(p.get("ra_hms", "")),
			"center_dec_dms": str(p.get("dec_dms", "")),
			"position_angle_deg": float(p.get("pa_deg", 0.0)),
			"fov_x_deg": float(p.get("fov_x_deg", 0.0)),
			"fov_y_deg": float(p.get("fov_y_deg", 0.0)),
			"overlap_x_pct": float(p.get("overlap_x_pct", 0.0)),
			"overlap_y_pct": float(p.get("overlap_y_pct", 0.0)),
			"overlap_x_px": float(p.get("overlap_x_px", 0.0)),
			"overlap_y_px": float(p.get("overlap_y_px", 0.0)),
			"custom_override": bool(p.get("custom_override", false)),
		})

	return {
		"format": "skyframes_mosaic_v1",
		"exported_utc": Time.get_datetime_string_from_system(true, true),
		"epoch": "J2000",
		"name": str(plan.get("name", "Mosaic Plan")),
		"center_ra_deg": float(plan.get("center_ra_deg", 0.0)),
		"center_dec_deg": float(plan.get("center_dec_deg", 0.0)),
		"center_ra_hms": AstroMath.format_ra_hms(float(plan.get("center_ra_deg", 0.0))),
		"center_dec_dms": AstroMath.format_dec_dms(float(plan.get("center_dec_deg", 0.0))),
		"position_angle_deg": float(plan.get("pa_deg", 0.0)),
		"projection": str(plan.get("projection_name", "Gnomonic")),
		"projection_id": int(plan.get("projection", 0)),
		"sizing_mode": str(plan.get("sizing_name", "")),
		"grid_cols": int(plan.get("cols", 0)),
		"grid_rows": int(plan.get("rows", 0)),
		"desired_area_deg": {
			"width": float(plan.get("desired_width_deg", 0.0)),
			"height": float(plan.get("desired_height_deg", 0.0)),
		},
		"overlap": {
			"unit": str(plan.get("overlap_unit", "percent")),
			"actual_x_pct": float(plan.get("actual_overlap_x_pct", 0.0)),
			"actual_y_pct": float(plan.get("actual_overlap_y_pct", 0.0)),
			"actual_x_px": float(plan.get("actual_overlap_x_px", 0.0)),
			"actual_y_px": float(plan.get("actual_overlap_y_px", 0.0)),
			"min_pct": float(plan.get("min_overlap_pct", 10.0)),
			"max_pct": float(plan.get("max_overlap_pct", 30.0)),
			"min_px": float(plan.get("min_overlap_px", 500.0)),
			"max_px": float(plan.get("max_overlap_px", 1500.0)),
		},
		"optics": plan.get("optics", {}),
		"panel_count": panels_out.size(),
		"panels": panels_out,
	}


static func export_skyframes_json(plan: Dictionary, custom_path: String = "") -> Dictionary:
	var payload := build_skyframes_json_dict(plan)
	var json_text := JSON.stringify(payload, "  ")
	var saved_paths: Array[String] = []

	if custom_path != "":
		var f := FileAccess.open(custom_path, FileAccess.WRITE)
		if f != null:
			f.store_string(json_text)
			f.close()
			saved_paths.append(custom_path)
		return { "ok": saved_paths.size() > 0, "paths": saved_paths }

	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "_")
	var fname := "%s_%s.skyframes.json" % [sanitize_filename(str(plan.get("name", "mosaic"))), stamp]
	for dir_path in ensure_export_dirs():
		var full := dir_path.path_join(fname)
		var f := FileAccess.open(full, FileAccess.WRITE)
		if f != null:
			f.store_string(json_text)
			f.close()
			saved_paths.append(full)

	return { "ok": saved_paths.size() > 0, "paths": saved_paths }


# --- N.I.N.A. 3.x Advanced Sequencer JSON Export & Import ---

static func get_default_nina_sequences_dir() -> String:
	var docs_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if docs_dir != "":
		var nina_seq := docs_dir.path_join("N.I.N.A.").path_join("Sequences")
		if DirAccess.dir_exists_absolute(nina_seq):
			return nina_seq
		var sky_docs := docs_dir.path_join("Skyframes")
		if DirAccess.dir_exists_absolute(sky_docs):
			return sky_docs
		return docs_dir
	return ProjectSettings.globalize_path(active_exports_dir)


static func build_nina_advanced_sequencer_dict(plan: Dictionary, preset_id: String = "simple") -> Dictionary:
	## Builds a valid N.I.N.A. 3.x Advanced Sequencer JSON from a Skyframes mosaic plan.
	## By default ("simple"), builds a ready-to-run SequentialContainer of DeepSkyObjectContainer panels
	## (Annotation + CenterAndRotate + SmartExposure).
	var tree := NinaSequenceBuilder.build_sequence_from_plan(plan, preset_id)
	return NinaSequenceBuilder.compile_to_nina_dict(tree)


static func export_nina_json(plan: Dictionary, custom_path: String = "", preset_id: String = "simple") -> Dictionary:
	var tree := NinaSequenceBuilder.build_sequence_from_plan(plan, preset_id)
	return export_nina_sequence_tree(tree, str(plan.get("name", "mosaic")), custom_path)


static func export_nina_sequence_tree(tree_root: Dictionary, base_name: String = "mosaic", custom_path: String = "") -> Dictionary:
	var payload := NinaSequenceBuilder.compile_to_nina_dict(tree_root)
	var json_text := JSON.stringify(payload, "  ")
	var saved_paths: Array[String] = []

	if custom_path != "":
		var clean_custom := custom_path
		if not clean_custom.to_lower().ends_with(".json"):
			clean_custom += ".nina.json"
		DirAccess.make_dir_recursive_absolute(clean_custom.get_base_dir())
		var f := FileAccess.open(clean_custom, FileAccess.WRITE)
		if f != null:
			f.store_string(json_text)
			f.close()
			saved_paths.append(clean_custom)
		return { "ok": saved_paths.size() > 0, "paths": saved_paths }

	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "_")
	var fname := "%s_%s.nina.json" % [sanitize_filename(base_name), stamp]
	for dir_path in ensure_export_dirs():
		var full := dir_path.path_join(fname)
		var f := FileAccess.open(full, FileAccess.WRITE)
		if f != null:
			f.store_string(json_text)
			f.close()
			saved_paths.append(full)

	return { "ok": saved_paths.size() > 0, "paths": saved_paths }


static func import_mosaic_json(path: String, fallback_optics: OpticsCalculator) -> Dictionary:
	## Imports either a Skyframes .json or a N.I.N.A. Advanced Sequencer .json file.
	if not FileAccess.file_exists(path):
		return { "ok": false, "error": "File not found: " + path }
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return { "ok": false, "error": "Cannot open file: " + path }
	var data = JSON.parse_string(f.get_as_text())
	f.close()

	if typeof(data) != TYPE_DICTIONARY:
		return { "ok": false, "error": "Invalid JSON format." }

	if str(data.get("format", "")).begins_with("skyframes_mosaic"):
		return _import_skyframes_dict(data, fallback_optics)

	# Attempt N.I.N.A. Advanced Sequencer import by recursively scanning for DeepSkyObjectContainer nodes
	var found_targets: Array[Dictionary] = []
	_collect_nina_dso_targets(data, found_targets)
	if found_targets.is_empty():
		return { "ok": false, "error": "Unrecognized JSON: neither Skyframes mosaic nor N.I.N.A. sequence targets found." }

	var fov_x := fallback_optics.fov_x_deg()
	var fov_y := fallback_optics.fov_y_deg()
	var panels: Array[Dictionary] = []
	var sum_vec := Vector3.ZERO
	var idx := 0

	for t in found_targets:
		idx += 1
		var ra_deg := float(t["ra_deg"])
		var dec_deg := float(t["dec_deg"])
		var pa_deg := float(t["pa_deg"])
		sum_vec += AstroMath.ra_dec_to_vec(ra_deg, dec_deg)
		panels.append({
			"index": idx,
			"id": "NINA_%d" % idx,
			"label": str(t["name"]),
			"row": 0,
			"col": idx - 1,
			"ra_deg": snapped(ra_deg, 0.0001),
			"dec_deg": snapped(dec_deg, 0.0001),
			"ra_hms": AstroMath.format_ra_hms(ra_deg),
			"dec_dms": AstroMath.format_dec_dms(dec_deg),
			"pa_deg": snapped(pa_deg, 0.1),
			"fov_x_deg": snapped(fov_x, 0.0001),
			"fov_y_deg": snapped(fov_y, 0.0001),
			"overlap_x_pct": 0.0,
			"overlap_y_pct": 0.0,
			"overlap_x_px": 0.0,
			"overlap_y_px": 0.0,
			"enabled": true,
			"custom_override": true,
		})

	var center_rd := AstroMath.vec_to_ra_dec(sum_vec.normalized() if sum_vec.length_squared() > 1e-8 else Vector3(0, 0, -1))
	return {
		"ok": true,
		"source": "nina",
		"plan": {
			"name": str(data.get("Name", path.get_file().get_basename())),
			"epoch": "J2000",
			"center_ra_deg": center_rd.x,
			"center_dec_deg": center_rd.y,
			"pa_deg": float(panels[0]["pa_deg"]) if panels.size() > 0 else 0.0,
			"projection": MosaicSolver.ProjectionMode.GNOMONIC,
			"projection_name": "Imported (N.I.N.A.)",
			"sizing_mode": MosaicSolver.SizingMode.MANUAL_GRID,
			"sizing_name": "Imported N.I.N.A. Targets",
			"cols": panels.size(),
			"rows": 1,
			"optics": fallback_optics.to_dict(),
			"panel_count": panels.size(),
			"panels": panels,
		},
	}


static func _import_skyframes_dict(data: Dictionary, fallback_optics: OpticsCalculator) -> Dictionary:
	var optics_dict: Dictionary = data.get("optics", fallback_optics.to_dict())
	var fov_x := float(optics_dict.get("fov_x_deg", fallback_optics.fov_x_deg()))
	var fov_y := float(optics_dict.get("fov_y_deg", fallback_optics.fov_y_deg()))
	var panels: Array[Dictionary] = []
	var idx := 0
	for p in data.get("panels", []):
		if typeof(p) != TYPE_DICTIONARY:
			continue
		idx += 1
		var ra := float(p.get("center_ra_deg", p.get("ra_deg", 0.0)))
		var dec := float(p.get("center_dec_deg", p.get("dec_deg", 0.0)))
		var pa := float(p.get("position_angle_deg", p.get("pa_deg", 0.0)))
		panels.append({
			"index": int(p.get("index", idx)),
			"id": str(p.get("id", "P%d" % idx)),
			"label": str(p.get("label", "Panel %d" % idx)),
			"row": int(p.get("row", 0)),
			"col": int(p.get("col", idx - 1)),
			"ra_deg": ra,
			"dec_deg": dec,
			"ra_hms": AstroMath.format_ra_hms(ra),
			"dec_dms": AstroMath.format_dec_dms(dec),
			"pa_deg": pa,
			"fov_x_deg": float(p.get("fov_x_deg", fov_x)),
			"fov_y_deg": float(p.get("fov_y_deg", fov_y)),
			"overlap_x_pct": float(p.get("overlap_x_pct", 0.0)),
			"overlap_y_pct": float(p.get("overlap_y_pct", 0.0)),
			"overlap_x_px": float(p.get("overlap_x_px", 0.0)),
			"overlap_y_px": float(p.get("overlap_y_px", 0.0)),
			"enabled": true,
			"custom_override": bool(p.get("custom_override", false)),
		})
	return {
		"ok": true,
		"source": "skyframes",
		"plan": {
			"name": str(data.get("name", "Imported Mosaic")),
			"epoch": str(data.get("epoch", "J2000")),
			"center_ra_deg": float(data.get("center_ra_deg", 0.0)),
			"center_dec_deg": float(data.get("center_dec_deg", 0.0)),
			"pa_deg": float(data.get("position_angle_deg", 0.0)),
			"projection": int(data.get("projection_id", 0)),
			"projection_name": str(data.get("projection", "Gnomonic")),
			"sizing_mode": MosaicSolver.SizingMode.MANUAL_GRID,
			"sizing_name": str(data.get("sizing_mode", "Imported")),
			"cols": int(data.get("grid_cols", panels.size())),
			"rows": int(data.get("grid_rows", 1)),
			"optics": optics_dict,
			"panel_count": panels.size(),
			"panels": panels,
		},
	}


static func _collect_nina_dso_targets(node: Variant, out_targets: Array[Dictionary]) -> void:
	if typeof(node) == TYPE_DICTIONARY:
		var d: Dictionary = node
		var t_str := str(d.get("$type", ""))
		if t_str.contains("DeepSkyObjectContainer") and d.has("Target") and typeof(d["Target"]) == TYPE_DICTIONARY:
			var tgt: Dictionary = d["Target"]
			var ic: Dictionary = tgt.get("InputCoordinates", {})
			if ic.has("RAHours") or ic.has("DecDegrees"):
				var ra_h := float(ic.get("RAHours", 0.0)) + float(ic.get("RAMinutes", 0.0)) / 60.0 + float(ic.get("RASeconds", 0.0)) / 3600.0
				var raw_dec_d := float(ic.get("DecDegrees", 0.0))
				var neg := bool(ic.get("NegativeDec", raw_dec_d < 0.0))
				var dec_abs := absf(raw_dec_d) + absf(float(ic.get("DecMinutes", 0.0))) / 60.0 + absf(float(ic.get("DecSeconds", 0.0))) / 3600.0
				var dec_deg := -dec_abs if neg else dec_abs
				var pa := float(tgt.get("PositionAngle", tgt.get("Rotation", 0.0)))
				var tname := str(tgt.get("TargetName", d.get("Name", "NINA Target")))
				out_targets.append({
					"name": tname,
					"ra_deg": AstroMath.wrap_deg_360(ra_h * 15.0),
					"dec_deg": clampf(dec_deg, -90.0, 90.0),
					"pa_deg": AstroMath.wrap_deg_360(pa),
				})
		for k in d.keys():
			if k == "Parent":
				continue
			_collect_nina_dso_targets(d[k], out_targets)
	elif typeof(node) == TYPE_ARRAY:
		for item in node:
			_collect_nina_dso_targets(item, out_targets)


# --- Multi-Mosaic Canvas Layer Persistence (Feature #9) ---

static func save_canvas_layers(layers: Array[Dictionary]) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(active_canvas_layers_path.get_base_dir()))
	var payload := {
		"format": "skyframes_canvas_layers_v1",
		"saved_utc": Time.get_datetime_string_from_system(true, true),
		"layers": layers,
	}
	var f := FileAccess.open(active_canvas_layers_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	return true


static func load_canvas_layers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(active_canvas_layers_path):
		return out
	var f := FileAccess.open(active_canvas_layers_path, FileAccess.READ)
	if f == null:
		return out
	var data = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(data) == TYPE_DICTIONARY and typeof(data.get("layers", [])) == TYPE_ARRAY:
		for item in data["layers"]:
			if typeof(item) == TYPE_DICTIONARY:
				out.append(item)
	return out
