class_name I18n
extends RefCounted

## Lightweight, extensible JSON-backed Localization system for Skyframes / Beholder VR.
## Loads bundled locales from res://data/locales/*.json plus any user-added locales in user://locales/*.json.
## Starts with English ("en") and Finnish ("fi") and supports instant runtime language switching.

const BUNDLED_LOCALE_DIR := "res://data/locales"
const USER_LOCALE_DIR := "user://locales"

static var _initialized: bool = false
static var _current_lang: String = "en"
static var _catalogs: Dictionary = {} # lang_code -> Dictionary of key -> string
static var _meta: Dictionary = {}     # lang_code -> { code, name, native_name }


static func ensure_loaded() -> void:
	if _initialized:
		return
	_initialized = true
	_catalogs.clear()
	_meta.clear()
	# Always load core bundled languages explicitly first (works in both editor & exported PCK!)
	_load_locale_file("res://data/locales/en.json")
	_load_locale_file("res://data/locales/fi.json")
	# Scan bundled and user directories for any extra community/future language packs
	_scan_locale_dir(BUNDLED_LOCALE_DIR)
	_scan_locale_dir(USER_LOCALE_DIR)


static func _scan_locale_dir(dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while fname != "":
		if not d.current_is_dir() and fname.ends_with(".json"):
			_load_locale_file(dir_path.path_join(fname))
		fname = d.get_next()
	d.list_dir_end()


static func _load_locale_file(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var dict := parsed as Dictionary
	var meta_raw = dict.get("_meta", {})
	var code := path.get_file().get_basename().to_lower()
	var eng_name := code.to_upper()
	var nat_name := eng_name
	if typeof(meta_raw) == TYPE_DICTIONARY:
		var m := meta_raw as Dictionary
		if str(m.get("code", "")) != "":
			code = str(m["code"]).to_lower()
		eng_name = str(m.get("name", eng_name))
		nat_name = str(m.get("native_name", eng_name))
	_catalogs[code] = dict
	_meta[code] = { "code": code, "name": eng_name, "native_name": nat_name }


static func get_language() -> String:
	ensure_loaded()
	return _current_lang


static func set_language(lang_code: String) -> bool:
	ensure_loaded()
	var code := lang_code.strip_edges().to_lower()
	if not _catalogs.has(code):
		return false
	_current_lang = code
	return true


static func get_available_languages() -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	# Present English and Finnish first in deterministic order, then any extra languages alphabetically
	var ordered: Array[String] = []
	for pref in ["en", "fi"]:
		if _meta.has(pref):
			ordered.append(pref)
	var rest: Array[String] = []
	for k in _meta.keys():
		var ks := str(k)
		if ks not in ordered:
			rest.append(ks)
	rest.sort()
	ordered.append_array(rest)
	for code in ordered:
		out.append(_meta[code])
	return out


static func t(key: String, fallback: String = "") -> String:
	ensure_loaded()
	var cur: Dictionary = _catalogs.get(_current_lang, {})
	if cur.has(key):
		return str(cur[key])
	var en_cat: Dictionary = _catalogs.get("en", {})
	if en_cat.has(key):
		return str(en_cat[key])
	return fallback if fallback != "" else key


static func tf(key: String, args: Array) -> String:
	return t(key) % args
