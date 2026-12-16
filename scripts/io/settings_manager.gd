class_name SettingsManager
extends RefCounted

## Centralized persistent user configuration manager (saved to user://settings.json).
## Covers language, color scheme, typography, optional modules, audio feedback,
## displayed sky objects, and 3rd-party API/cloud connections.

const SETTINGS_PATH := "user://settings.json"
const DEFAULT_CREDENTIALS_PATH := "user://credentials.json"
const SCHEMA_VERSION := 1
const CREDENTIAL_KEYS := [
	"astrometry_api_key",
	"nina_api_token",
	"google_drive_account",
	"google_drive_token",
]

## Curated color palettes for both 2D frosted glass UI cards and 3D VR PBR orbs/grab lines
const COLOR_SCHEMES := {
	"deep_space": {
		"id": "deep_space",
		"panel_bg": Color(0.025, 0.052, 0.105, 0.92),
		"panel_border": Color(0.28, 0.72, 0.96, 0.88),
		"footer_bg": Color(0.024, 0.048, 0.098, 0.92),
		"accent": Color(0.32, 0.84, 1.0, 1.0),
		"section_hdr": Color(0.95, 0.78, 0.36, 1.0),
		"text_main": Color(0.90, 0.95, 1.0, 1.0),
		"input_bg": Color(0.06, 0.10, 0.17, 0.96),
		"input_border": Color(0.26, 0.50, 0.74, 0.80),
		"btn_bg": Color(0.09, 0.16, 0.27, 0.95),
		"btn_hover": Color(0.14, 0.27, 0.44, 0.98),
		"orb_base": Color(0.08, 0.30, 0.68, 0.94),
		"orb_active": Color(0.20, 0.76, 1.0, 0.98),
		"orb_rim": Color(0.38, 0.88, 1.0, 1.0),
	},
	"night_vision": {
		"id": "night_vision",
		"panel_bg": Color(0.065, 0.012, 0.015, 0.94),
		"panel_border": Color(0.84, 0.18, 0.18, 0.90),
		"footer_bg": Color(0.055, 0.010, 0.014, 0.94),
		"accent": Color(1.0, 0.34, 0.28, 1.0),
		"section_hdr": Color(1.0, 0.44, 0.32, 1.0),
		"text_main": Color(1.0, 0.72, 0.68, 1.0),
		"input_bg": Color(0.11, 0.022, 0.025, 0.96),
		"input_border": Color(0.62, 0.16, 0.16, 0.85),
		"btn_bg": Color(0.18, 0.035, 0.04, 0.95),
		"btn_hover": Color(0.32, 0.065, 0.07, 0.98),
		"orb_base": Color(0.42, 0.05, 0.06, 0.95),
		"orb_active": Color(0.92, 0.18, 0.16, 0.98),
		"orb_rim": Color(1.0, 0.36, 0.26, 1.0),
	},
	"beholder_brass": {
		"id": "beholder_brass",
		"panel_bg": Color(0.042, 0.055, 0.105, 0.94),
		"panel_border": Color(0.82, 0.66, 0.34, 0.92),
		"footer_bg": Color(0.038, 0.048, 0.095, 0.94),
		"accent": Color(0.95, 0.78, 0.40, 1.0),
		"section_hdr": Color(0.98, 0.82, 0.44, 1.0),
		"text_main": Color(0.96, 0.92, 0.82, 1.0),
		"input_bg": Color(0.07, 0.085, 0.15, 0.96),
		"input_border": Color(0.62, 0.50, 0.26, 0.85),
		"btn_bg": Color(0.12, 0.13, 0.22, 0.95),
		"btn_hover": Color(0.24, 0.22, 0.32, 0.98),
		"orb_base": Color(0.16, 0.22, 0.44, 0.95),
		"orb_active": Color(0.82, 0.64, 0.28, 0.98),
		"orb_rim": Color(1.0, 0.86, 0.48, 1.0),
	},
	"obsidian_mono": {
		"id": "obsidian_mono",
		"panel_bg": Color(0.055, 0.060, 0.072, 0.93),
		"panel_border": Color(0.62, 0.68, 0.76, 0.85),
		"footer_bg": Color(0.048, 0.052, 0.064, 0.93),
		"accent": Color(0.85, 0.90, 0.96, 1.0),
		"section_hdr": Color(0.84, 0.88, 0.94, 1.0),
		"text_main": Color(0.92, 0.94, 0.96, 1.0),
		"input_bg": Color(0.095, 0.102, 0.118, 0.96),
		"input_border": Color(0.45, 0.50, 0.56, 0.80),
		"btn_bg": Color(0.14, 0.15, 0.18, 0.95),
		"btn_hover": Color(0.24, 0.26, 0.30, 0.98),
		"orb_base": Color(0.18, 0.21, 0.26, 0.95),
		"orb_active": Color(0.56, 0.64, 0.74, 0.98),
		"orb_rim": Color(0.86, 0.92, 0.98, 1.0),
	},
}

var settings_path: String = SETTINGS_PATH
var credentials_path: String = DEFAULT_CREDENTIALS_PATH
var data: Dictionary = {}


func _init() -> void:
	data = default_settings()


func set_storage_paths(p_settings_path: String, p_credentials_path: String = "") -> void:
	settings_path = p_settings_path if p_settings_path != "" else SETTINGS_PATH
	credentials_path = p_credentials_path if p_credentials_path != "" else settings_path.get_base_dir().path_join("credentials.json")


static func default_settings() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"language": "en",
		"appearance": {
			"color_scheme": "deep_space",
			"font_family": "default", # "default", "serif", "monospace"
			"font_scale": 1.0,
			"ui_opacity": 0.92,
			"hdr_bloom_enabled": true,
		},
		"modules": {
			"catalog": true,
			"layers": true,
			"astap": true,
			"horizon": true,
			"loupe": true,
			"earth_moon_globe": true,
			"live_weather_aurora": true,
			"auto_popup_keyboard": true,
		},
		"audio": {
			"mute_all": false,
			"ui_sounds_enabled": true,
			"ambient_space_enabled": false,
			"master_volume": 0.70,
		},
		"display": {
			"globe_mode": false,
			"star_mag_limit": 7.0,
			"show_constellations": true,
			"show_eq_grid": true,
			"show_dsos": true,
			"show_dso_labels": true,
			"show_panel_coords": true,
		},
		"integrations": {
			"astap_path": "",
			"nina_api_enabled": false,
			"nina_api_url": "http://localhost:1888/v2/api",
			"nina_api_token": "",
			"live_feeds_enabled": true,
			"astrometry_enabled": false,
			"astrometry_url": "https://nova.astrometry.net/api",
			"astrometry_api_key": "",
			"simbad_enabled": false,
			"simbad_url": "https://simbad.cds.unistra.fr/simbad/sim-tap/sync",
			"google_drive_enabled": false,
			"google_drive_account": "",
			"google_drive_folder": "Skyframes_Cloud_Backup",
			"google_drive_token": "",
		},
	}


func load_settings() -> void:
	data = default_settings()
	if FileAccess.file_exists(settings_path):
		var txt := FileAccess.get_file_as_string(settings_path)
		var parsed = JSON.parse_string(txt)
		if typeof(parsed) == TYPE_DICTIONARY:
			_deep_merge(data, parsed as Dictionary)

	# Load isolated per-user 3rd-party credentials/auth info (API keys, Google Drive account/tokens)
	if FileAccess.file_exists(credentials_path):
		var ctxt := FileAccess.get_file_as_string(credentials_path)
		var cparsed = JSON.parse_string(ctxt)
		if typeof(cparsed) == TYPE_DICTIONARY:
			var in_dict: Dictionary = data["integrations"]
			for ck in CREDENTIAL_KEYS:
				if (cparsed as Dictionary).has(ck):
					in_dict[ck] = (cparsed as Dictionary)[ck]

	# Ensure language exists in loaded locales
	if not I18n.set_language(str(data.get("language", "en"))):
		data["language"] = "en"
		I18n.set_language("en")


func save_settings() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(settings_path.get_base_dir()))
	# Split sensitive 3rd-party auth keys into this user's dedicated credentials.json
	var clean_settings := data.duplicate(true)
	var creds := { "schema_version": SCHEMA_VERSION }
	var clean_in: Dictionary = clean_settings.get("integrations", {})
	var raw_in: Dictionary = data.get("integrations", {})
	for ck in CREDENTIAL_KEYS:
		creds[ck] = str(raw_in.get(ck, ""))
		clean_in.erase(ck)

	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(clean_settings, "\t"))
		f.close()

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(credentials_path.get_base_dir()))
	var cf := FileAccess.open(credentials_path, FileAccess.WRITE)
	if cf != null:
		cf.store_string(JSON.stringify(creds, "\t"))
		cf.close()


func reset_to_defaults() -> void:
	data = default_settings()
	I18n.set_language(str(data["language"]))
	save_settings()


func get_scheme_palette() -> Dictionary:
	var ap: Dictionary = data.get("appearance", {})
	var sid := str(ap.get("color_scheme", "deep_space"))
	return COLOR_SCHEMES.get(sid, COLOR_SCHEMES["deep_space"])


func apply_patch(patch: Dictionary) -> void:
	_deep_merge(data, patch)
	if patch.has("language"):
		I18n.set_language(str(data["language"]))
	save_settings()


static func _deep_merge(dst: Dictionary, src: Dictionary) -> void:
	for k in src.keys():
		if dst.has(k) and typeof(dst[k]) == TYPE_DICTIONARY and typeof(src[k]) == TYPE_DICTIONARY:
			_deep_merge(dst[k] as Dictionary, src[k] as Dictionary)
		else:
			dst[k] = src[k]
