class_name GlobeDataFetcher
extends Node

## Asynchronous keyless fetcher & disk cache for live Earth Globe layers:
## 1. Live Global Satellite Cloud Cover (clouds.matteason.co.uk -> user://cache/clouds_live.png)
## 2. Live NOAA SWPC OVATION Current Aurora Oval (services.swpc.noaa.gov -> user://cache/aurora_ovation.json)
## 3. Live Point Site Weather & Cloud Cover % (api.open-meteo.com)
##
## Always non-blocking in VR (uses HTTPRequest nodes) with graceful cached / modeled offline fallbacks.

signal clouds_texture_ready(tex: ImageTexture, status_text: String)
signal aurora_texture_ready(tex: ImageTexture, status_text: String)
signal site_weather_ready(lat_deg: float, lon_deg: float, weather: Dictionary)

const CLOUDS_URL := "https://clouds.matteason.co.uk/images/2048x1024/clouds-alpha.png"
const AURORA_URL := "https://services.swpc.noaa.gov/json/ovation_aurora_latest.json"
const WEATHER_URL_FMT := "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,temperature_2m,relative_humidity_2m,wind_speed_10m"

const CACHE_DIR := "user://cache"
const CLOUDS_CACHE_PATH := "user://cache/clouds_live.png"
const AURORA_CACHE_PATH := "user://cache/aurora_ovation.json"

const CLOUDS_TTL_SEC := 10800 # 3 hours
const AURORA_TTL_SEC := 1800  # 30 minutes

var _clouds_http: HTTPRequest
var _aurora_http: HTTPRequest
var _weather_http: HTTPRequest
var _clouds_busy: bool = false
var _aurora_busy: bool = false
var _weather_req_lat: float = 0.0
var _weather_req_lon: float = 0.0
var _weather_cache: Dictionary = {} # "lat_lon_key" -> { ts, data }


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE_DIR))

	_clouds_http = HTTPRequest.new()
	_clouds_http.name = "CloudsHTTP"
	_clouds_http.timeout = 20.0
	_clouds_http.request_completed.connect(_on_clouds_completed)
	add_child(_clouds_http)

	_aurora_http = HTTPRequest.new()
	_aurora_http.name = "AuroraHTTP"
	_aurora_http.timeout = 18.0
	_aurora_http.request_completed.connect(_on_aurora_completed)
	add_child(_aurora_http)

	_weather_http = HTTPRequest.new()
	_weather_http.name = "WeatherHTTP"
	_weather_http.timeout = 12.0
	_weather_http.request_completed.connect(_on_weather_completed)
	add_child(_weather_http)


func request_clouds(force_refresh: bool = false) -> void:
	# Emit cached clouds immediately if available so user sees clouds without waiting
	var cached_p := ProjectSettings.globalize_path(CLOUDS_CACHE_PATH)
	var cache_fresh := false
	if FileAccess.file_exists(cached_p):
		var mtime := FileAccess.get_modified_time(cached_p)
		var age := int(Time.get_unix_time_from_system()) - int(mtime)
		var img := Image.new()
		if img.load(cached_p) == OK and img.get_width() >= 256:
			img.generate_mipmaps()
			var age_min := maxi(0, age / 60)
			clouds_texture_ready.emit(ImageTexture.create_from_image(img), "Clouds: cached (%dm ago)" % age_min)
			if age < CLOUDS_TTL_SEC and not force_refresh:
				cache_fresh = true
	if cache_fresh or _clouds_busy:
		return
	_clouds_busy = true
	var err := _clouds_http.request(CLOUDS_URL, PackedStringArray(["User-Agent: SkyframesVR/1.0"]))
	if err != OK:
		_clouds_busy = false


func _on_clouds_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_clouds_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.size() < 4096:
		return
	var img := Image.new()
	if img.load_png_from_buffer(body) != OK:
		return
	var cached_p := ProjectSettings.globalize_path(CLOUDS_CACHE_PATH)
	var f := FileAccess.open(cached_p, FileAccess.WRITE)
	if f != null:
		f.store_buffer(body)
		f.close()
	img.generate_mipmaps()
	clouds_texture_ready.emit(ImageTexture.create_from_image(img), "Clouds: live satellite updated")


func request_aurora(force_refresh: bool = false) -> void:
	var cached_p := ProjectSettings.globalize_path(AURORA_CACHE_PATH)
	var cache_fresh := false
	if FileAccess.file_exists(cached_p):
		var mtime := FileAccess.get_modified_time(cached_p)
		var age := int(Time.get_unix_time_from_system()) - int(mtime)
		var txt := FileAccess.get_file_as_string(cached_p)
		var tex := _build_aurora_texture_from_json(txt)
		if tex != null:
			aurora_texture_ready.emit(tex, "Aurora: NOAA OVATION (cached %dm ago)" % maxi(0, age / 60))
			if age < AURORA_TTL_SEC and not force_refresh:
				cache_fresh = true
	if cache_fresh or _aurora_busy:
		return
	_aurora_busy = true
	var err := _aurora_http.request(AURORA_URL, PackedStringArray(["User-Agent: SkyframesVR/1.0"]))
	if err != OK:
		_aurora_busy = false


func _on_aurora_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_aurora_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.size() < 1024:
		return
	var txt := body.get_string_from_utf8()
	var tex := _build_aurora_texture_from_json(txt)
	if tex == null:
		return
	var cached_p := ProjectSettings.globalize_path(AURORA_CACHE_PATH)
	var f := FileAccess.open(cached_p, FileAccess.WRITE)
	if f != null:
		f.store_string(txt)
		f.close()
	aurora_texture_ready.emit(tex, "Aurora: NOAA OVATION live")


func request_site_weather(lat_deg: float, lon_deg: float) -> void:
	var key := "%.1f_%.1f" % [lat_deg, lon_deg]
	var now := Time.get_unix_time_from_system()
	if _weather_cache.has(key):
		var entry: Dictionary = _weather_cache[key]
		if (now - float(entry["ts"])) < 900.0:
			site_weather_ready.emit(lat_deg, lon_deg, entry["data"] as Dictionary)
			return
	_weather_http.cancel_request()
	_weather_req_lat = lat_deg
	_weather_req_lon = lon_deg
	var url := WEATHER_URL_FMT % [lat_deg, lon_deg]
	_weather_http.request(url, PackedStringArray(["User-Agent: SkyframesVR/1.0"]))


func _on_weather_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.size() < 16:
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var cur = (parsed as Dictionary).get("current", {})
	if typeof(cur) != TYPE_DICTIONARY or (cur as Dictionary).is_empty():
		return
	var c: Dictionary = cur
	var w := {
		"cloud_cover": int(round(float(c.get("cloud_cover", 0.0)))),
		"cloud_low": int(round(float(c.get("cloud_cover_low", 0.0)))),
		"cloud_mid": int(round(float(c.get("cloud_cover_mid", 0.0)))),
		"cloud_high": int(round(float(c.get("cloud_cover_high", 0.0)))),
		"temp_c": float(c.get("temperature_2m", 0.0)),
		"humidity": int(round(float(c.get("relative_humidity_2m", 0.0)))),
		"wind_kmh": float(c.get("wind_speed_10m", 0.0)),
	}
	var key := "%.1f_%.1f" % [_weather_req_lat, _weather_req_lon]
	_weather_cache[key] = { "ts": Time.get_unix_time_from_system(), "data": w }
	site_weather_ready.emit(_weather_req_lat, _weather_req_lon, w)


static func _build_aurora_texture_from_json(json_text: String) -> ImageTexture:
	var parsed = JSON.parse_string(json_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return null
	var coords = (parsed as Dictionary).get("coordinates", null)
	if typeof(coords) != TYPE_ARRAY or (coords as Array).size() < 1000:
		return null

	# OVATION grid: lon in [0..359], lat in [-90..+90], value = probability [0..100]
	# Equirectangular UV: u=0 -> -180°, u=0.5 -> 0°, u=1 -> +180°; v=0 -> +90°N, v=1 -> -90°S
	var w := 360
	var h := 181
	var bytes := PackedByteArray()
	bytes.resize(w * h)
	bytes.fill(0)

	for pt in (coords as Array):
		if typeof(pt) != TYPE_ARRAY or (pt as Array).size() < 3:
			continue
		var lon_e := int((pt as Array)[0]) # 0..359 East
		var lat := int((pt as Array)[1])   # -90..+90
		var prob := int((pt as Array)[2])  # 0..100
		if prob <= 1:
			continue
		var lon_signed := lon_e if lon_e <= 180 else (lon_e - 360)
		var x := clampi(lon_signed + 180, 0, w - 1)
		var y := clampi(90 - lat, 0, h - 1)
		# Boost visual contrast nicely so real 10-60% OVATION ovals read vividly on the globe
		var val := clampi(int(round(pow(clampf(float(prob) / 80.0, 0.0, 1.0), 0.72) * 255.0)), 0, 255)
		bytes[y * w + x] = val

	var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, bytes)
	img.resize(720, 360, Image.INTERPOLATE_BILINEAR)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func build_fallback_aurora_texture(kp_index: float = 3.5) -> ImageTexture:
	## Realistic geomagnetic dipole auroral oval texture (North + South) for immediate offline display.
	var w := 360
	var h := 180
	var bytes := PackedByteArray()
	bytes.resize(w * h)

	# North & South geomagnetic dipole poles (IGRF-13)
	var n_pole := EarthGlobePicker.latlon_to_local(80.65, -72.68, 1.0)
	var s_pole := EarthGlobePicker.latlon_to_local(-80.65, 107.32, 1.0)
	var oval_colat_deg := clampf(21.5 + (kp_index - 2.0) * 1.9, 17.0, 32.0)
	var oval_width_deg := 4.8

	for y in range(h):
		var lat := 90.0 - (float(y) + 0.5)
		for x in range(w):
			var lon := -180.0 + (float(x) + 0.5)
			var p := EarthGlobePicker.latlon_to_local(lat, lon, 1.0)
			var dn := rad_to_deg(acos(clampf(p.dot(n_pole), -1.0, 1.0)))
			var ds := rad_to_deg(acos(clampf(p.dot(s_pole), -1.0, 1.0)))
			var d_min := minf(dn, ds)
			var delta := (d_min - oval_colat_deg) / oval_width_deg
			var intensity := exp(-delta * delta * 0.85)
			# Subtle longitudinal ribbon variation
			var wave := 0.78 + 0.22 * sin(deg_to_rad(lon * 3.0 + lat * 2.0))
			bytes[y * w + x] = clampi(int(round(intensity * wave * 225.0)), 0, 255)

	var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
