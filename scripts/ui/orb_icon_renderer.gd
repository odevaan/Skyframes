class_name OrbIconRenderer
extends RefCounted

## Crisp SVG vector icon renderer for Skyframes floating spatial orbs.
## Rasterizes clean 192x192 mipmapped RGBA textures once via Godot's native ThorVG
## SVG engine and caches them for identical razor-sharp rendering in both
## Desktop 2D (BlueOrbButton) and Quest 3 VR 3D (VrUiPanel).

const CUSTOM_ICON_IDS := ["planner", "layers", "astap", "horizon", "loupe"]

static var _cache: Dictionary = {} # orb_id -> ImageTexture


static func has_custom_icon(orb_id: String) -> bool:
	return orb_id in CUSTOM_ICON_IDS


static func get_icon_texture(orb_id: String) -> ImageTexture:
	if _cache.has(orb_id):
		return _cache[orb_id] as ImageTexture
	var svg := _get_svg_markup(orb_id)
	if svg == "":
		return null
	var img := Image.new()
	var err := img.load_svg_from_string(svg, 3.0) # 64x64 viewBox * 3.0 = 192x192 crisp AA
	if err != OK or img.is_empty():
		return null
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_cache[orb_id] = tex
	return tex


static func _get_svg_markup(orb_id: String) -> String:
	match orb_id:
		"planner":
			return _svg_mosaic_planner()
		"layers":
			return _svg_sky_layers()
		"astap":
			return _svg_astap_map()
		"horizon":
			return _svg_horizon_vr()
		"loupe":
			return _svg_framing_loupe()
	return ""


static func _svg_mosaic_planner() -> String:
	# Crisp 2x2 mosaic frame grid on the left with a small camera icon right next to it
	return """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
	<g transform="translate(1.4, 2.0)" opacity="0.58">
		<rect x="6" y="15" width="13.5" height="13.5" rx="2.4" fill="none" stroke="#030c20" stroke-width="3.2"/>
		<rect x="22" y="15" width="13.5" height="13.5" rx="2.4" fill="none" stroke="#030c20" stroke-width="3.2"/>
		<rect x="6" y="31" width="13.5" height="13.5" rx="2.4" fill="none" stroke="#030c20" stroke-width="3.2"/>
		<rect x="22" y="31" width="13.5" height="13.5" rx="2.4" fill="none" stroke="#030c20" stroke-width="3.2"/>
		<path d="M44,29 L45.8,25.5 L52.2,25.5 L54,29 Z" fill="#030c20"/>
		<rect x="39.5" y="28.5" width="19" height="14.5" rx="3" fill="#030c20"/>
	</g>
	<g>
		<rect x="6" y="15" width="13.5" height="13.5" rx="2.4" fill="#ffffff" fill-opacity="0.22" stroke="#ffffff" stroke-width="2.7"/>
		<rect x="22" y="15" width="13.5" height="13.5" rx="2.4" fill="#ffffff" fill-opacity="0.22" stroke="#ffffff" stroke-width="2.7"/>
		<rect x="6" y="31" width="13.5" height="13.5" rx="2.4" fill="#ffffff" fill-opacity="0.22" stroke="#ffffff" stroke-width="2.7"/>
		<rect x="22" y="31" width="13.5" height="13.5" rx="2.4" fill="#ffffff" fill-opacity="0.22" stroke="#ffffff" stroke-width="2.7"/>
		<path d="M44,29 L45.8,25.5 L52.2,25.5 L54,29 Z" fill="#ffffff"/>
		<rect x="39.5" y="28.5" width="19" height="14.5" rx="3" fill="#ffffff"/>
		<circle cx="49" cy="35.8" r="4.4" fill="#0a1d3a"/>
		<circle cx="49" cy="35.8" r="2.2" fill="#8ce8ff"/>
		<circle cx="55.2" cy="31.5" r="1.1" fill="#0a1d3a"/>
	</g>
</svg>"""


static func _svg_sky_layers() -> String:
	# Classical stylized isometric stack of 3 floating layers
	return """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
	<g transform="translate(1.4, 2.2)" opacity="0.58">
		<polygon points="32,11 55,22.5 32,34 9,22.5" fill="#030c20" stroke="#030c20" stroke-width="3" stroke-linejoin="round"/>
		<polyline points="9,32.5 32,44 55,32.5" fill="none" stroke="#030c20" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"/>
		<polyline points="9,42.5 32,54 55,42.5" fill="none" stroke="#030c20" stroke-width="4.4" stroke-linecap="round" stroke-linejoin="round"/>
	</g>
	<g>
		<polygon points="9,42.5 32,54 55,42.5 32,36" fill="#ffffff" fill-opacity="0.14"/>
		<polygon points="9,32.5 32,44 55,32.5 32,26" fill="#ffffff" fill-opacity="0.22"/>
		<polyline points="9,42.5 32,54 55,42.5" fill="none" stroke="#ffffff" stroke-width="3.8" stroke-linecap="round" stroke-linejoin="round"/>
		<polyline points="9,32.5 32,44 55,32.5" fill="none" stroke="#ffffff" stroke-width="3.8" stroke-linecap="round" stroke-linejoin="round"/>
		<polygon points="32,11 55,22.5 32,34 9,22.5" fill="#ffffff" fill-opacity="0.92" stroke="#ffffff" stroke-width="2.4" stroke-linejoin="round"/>
	</g>
</svg>"""


static func _svg_astap_map() -> String:
	# Clean celestial circle with a crisp square frame overlaid on it
	return """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
	<g transform="translate(1.4, 2.0)" opacity="0.58">
		<circle cx="32" cy="32" r="21" fill="none" stroke="#030c20" stroke-width="4.2"/>
		<rect x="21" y="21" width="22" height="22" rx="2.4" fill="none" stroke="#030c20" stroke-width="4.2"/>
	</g>
	<g>
		<circle cx="32" cy="32" r="21" fill="#ffffff" fill-opacity="0.12" stroke="#ffffff" stroke-width="3.4"/>
		<rect x="21" y="21" width="22" height="22" rx="2.4" fill="#ffffff" fill-opacity="0.28" stroke="#ffffff" stroke-width="3.4"/>
	</g>
</svg>"""


static func _svg_horizon_vr() -> String:
	# Sleek VR goggles with glass visor reflection resting above a curved horizon arc
	return """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
	<g transform="translate(1.4, 2.2)" opacity="0.58">
		<path d="M18,15.5 C22,11.2 42,11.2 46,15.5" fill="none" stroke="#030c20" stroke-width="3.2" stroke-linecap="round"/>
		<rect x="6.5" y="21.0" width="4.5" height="8.5" rx="1.6" fill="#030c20"/>
		<rect x="53.0" y="21.0" width="4.5" height="8.5" rx="1.6" fill="#030c20"/>
		<path d="M16.5,15.5 H47.5 C50.8,15.5 53,17.8 53,21.0 V29.5 C53,32.8 50.8,35.2 47.5,35.2 H39.0 C37.0,35.2 35.6,34.0 34.6,32.1 L33.5,30.1 C32.8,28.9 31.2,28.9 30.5,30.1 L29.4,32.1 C28.4,34.0 27.0,35.2 25.0,35.2 H16.5 C13.2,35.2 11,32.8 11,29.5 V21.0 C11,17.8 13.2,15.5 16.5,15.5 Z" fill="none" stroke="#030c20" stroke-width="4.2" stroke-linejoin="round"/>
		<path d="M6,50.5 Q32,39.5 58,50.5" fill="none" stroke="#030c20" stroke-width="4.6" stroke-linecap="round"/>
	</g>
	<g>
		<path d="M6,50.5 Q32,39.5 58,50.5 L58,55.2 Q32,46.8 6,55.2 Z" fill="#ffffff" fill-opacity="0.22"/>
		<path d="M13,55.0 Q32,48.6 51,55.0" fill="none" stroke="#ffffff" stroke-width="1.6" stroke-linecap="round" stroke-opacity="0.48"/>
		<path d="M6,50.5 Q32,39.5 58,50.5" fill="none" stroke="#ffffff" stroke-width="3.6" stroke-linecap="round"/>
		<path d="M18,15.5 C22,11.2 42,11.2 46,15.5" fill="none" stroke="#ffffff" stroke-width="2.4" stroke-linecap="round" stroke-opacity="0.78"/>
		<rect x="6.5" y="21.0" width="4.5" height="8.5" rx="1.6" fill="#ffffff" fill-opacity="0.90"/>
		<rect x="53.0" y="21.0" width="4.5" height="8.5" rx="1.6" fill="#ffffff" fill-opacity="0.90"/>
		<path d="M16.5,15.5 H47.5 C50.8,15.5 53,17.8 53,21.0 V29.5 C53,32.8 50.8,35.2 47.5,35.2 H39.0 C37.0,35.2 35.6,34.0 34.6,32.1 L33.5,30.1 C32.8,28.9 31.2,28.9 30.5,30.1 L29.4,32.1 C28.4,34.0 27.0,35.2 25.0,35.2 H16.5 C13.2,35.2 11,32.8 11,29.5 V21.0 C11,17.8 13.2,15.5 16.5,15.5 Z" fill="#ffffff" fill-opacity="0.26" stroke="#ffffff" stroke-width="3.4" stroke-linejoin="round"/>
		<line x1="19.5" y1="29.5" x2="26.5" y2="20.5" stroke="#ffffff" stroke-width="2.8" stroke-linecap="round" stroke-opacity="0.90"/>
		<line x1="26.5" y1="28.5" x2="31.5" y2="22.0" stroke="#ffffff" stroke-width="1.8" stroke-linecap="round" stroke-opacity="0.65"/>
	</g>
</svg>"""


static func _svg_framing_loupe() -> String:
	# Clean modern magnifying glass with subtle lens reflection and diagonal handle
	return """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
	<g transform="translate(1.5, 2.2)" opacity="0.58">
		<circle cx="27" cy="27" r="15.5" fill="none" stroke="#030c20" stroke-width="5.0"/>
		<line x1="38.5" y1="38.5" x2="53.5" y2="53.5" stroke="#030c20" stroke-width="6.6" stroke-linecap="round"/>
	</g>
	<g>
		<circle cx="27" cy="27" r="15.5" fill="#ffffff" fill-opacity="0.16" stroke="#ffffff" stroke-width="4.2"/>
		<path d="M18.2,23.5 A9.8,9.8 0 0,1 25.5,17.8" fill="none" stroke="#ffffff" stroke-width="2.4" stroke-linecap="round" stroke-opacity="0.88"/>
		<line x1="38.5" y1="38.5" x2="53.5" y2="53.5" stroke="#ffffff" stroke-width="5.8" stroke-linecap="round"/>
	</g>
</svg>"""
