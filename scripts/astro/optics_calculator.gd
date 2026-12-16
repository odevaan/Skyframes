class_name OpticsCalculator
extends RefCounted

## Astrophotography optical train model:
## Camera (sensor size mm, pixel pitch um) + Objective Lens (focal length mm, f-number)
## + Reducer/Extender multiplier.

var camera_name: String = "Fujifilm X-T3"
var sensor_width_mm: float = 23.5
var sensor_height_mm: float = 15.6
var pixel_pitch_um: float = 3.76

var lens_name: String = "Canon EF 300mm f/2.8"
var focal_length_mm: float = 300.0
var f_number: float = 2.8

var reducer_name: String = "Viltrox EF-FX2 (0.71x)"
var reducer_factor: float = 0.71


func effective_focal_length_mm() -> float:
	return maxf(1.0, focal_length_mm * maxf(0.1, reducer_factor))


func effective_f_number() -> float:
	return maxf(0.5, f_number * maxf(0.1, reducer_factor))


func aperture_diameter_mm() -> float:
	return focal_length_mm / maxf(0.5, f_number)


func resolution_x() -> int:
	return maxi(64, int(round((sensor_width_mm * 1000.0) / maxf(0.2, pixel_pitch_um))))


func resolution_y() -> int:
	return maxi(64, int(round((sensor_height_mm * 1000.0) / maxf(0.2, pixel_pitch_um))))


func pixel_scale_arcsec() -> float:
	## Exact plate scale at sensor center in arcseconds per pixel.
	var f_eff := effective_focal_length_mm()
	return (206.264806247 * maxf(0.2, pixel_pitch_um)) / f_eff


func fov_x_deg() -> float:
	var f_eff := effective_focal_length_mm()
	return rad_to_deg(2.0 * atan(maxf(0.1, sensor_width_mm) / (2.0 * f_eff)))


func fov_y_deg() -> float:
	var f_eff := effective_focal_length_mm()
	return rad_to_deg(2.0 * atan(maxf(0.1, sensor_height_mm) / (2.0 * f_eff)))


func fov_diag_deg() -> float:
	var diag_mm := sqrt(sensor_width_mm * sensor_width_mm + sensor_height_mm * sensor_height_mm)
	return rad_to_deg(2.0 * atan(diag_mm / (2.0 * effective_focal_length_mm())))


func overlap_pct_to_px_x(pct: float) -> float:
	return clampf(pct, 0.0, 95.0) * 0.01 * float(resolution_x())


func overlap_pct_to_px_y(pct: float) -> float:
	return clampf(pct, 0.0, 95.0) * 0.01 * float(resolution_y())


func overlap_px_to_pct_x(px: float) -> float:
	return clampf((px / float(resolution_x())) * 100.0, 0.0, 95.0)


func overlap_px_to_pct_y(px: float) -> float:
	return clampf((px / float(resolution_y())) * 100.0, 0.0, 95.0)


func to_dict() -> Dictionary:
	return {
		"camera_name": camera_name,
		"sensor_width_mm": sensor_width_mm,
		"sensor_height_mm": sensor_height_mm,
		"pixel_pitch_um": pixel_pitch_um,
		"resolution_x": resolution_x(),
		"resolution_y": resolution_y(),
		"lens_name": lens_name,
		"focal_length_mm": focal_length_mm,
		"f_number": f_number,
		"reducer_name": reducer_name,
		"reducer_factor": reducer_factor,
		"effective_focal_length_mm": snapped(effective_focal_length_mm(), 0.01),
		"effective_f_number": snapped(effective_f_number(), 0.01),
		"aperture_diameter_mm": snapped(aperture_diameter_mm(), 0.1),
		"pixel_scale_arcsec": snapped(pixel_scale_arcsec(), 0.001),
		"fov_x_deg": snapped(fov_x_deg(), 0.0001),
		"fov_y_deg": snapped(fov_y_deg(), 0.0001),
		"fov_diag_deg": snapped(fov_diag_deg(), 0.0001),
	}


func from_dict(d: Dictionary) -> void:
	if d.has("camera_name"):
		camera_name = str(d["camera_name"])
	if d.has("sensor_width_mm"):
		sensor_width_mm = maxf(1.0, float(d["sensor_width_mm"]))
	if d.has("sensor_height_mm"):
		sensor_height_mm = maxf(1.0, float(d["sensor_height_mm"]))
	if d.has("pixel_pitch_um"):
		pixel_pitch_um = maxf(0.2, float(d["pixel_pitch_um"]))
	if d.has("lens_name"):
		lens_name = str(d["lens_name"])
	if d.has("focal_length_mm"):
		focal_length_mm = maxf(1.0, float(d["focal_length_mm"]))
	if d.has("f_number"):
		f_number = maxf(0.5, float(d["f_number"]))
	if d.has("reducer_name"):
		reducer_name = str(d["reducer_name"])
	if d.has("reducer_factor"):
		reducer_factor = maxf(0.1, float(d["reducer_factor"]))


func clone() -> OpticsCalculator:
	var c := OpticsCalculator.new()
	c.from_dict(to_dict())
	return c
