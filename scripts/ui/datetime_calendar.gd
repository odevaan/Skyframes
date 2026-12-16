class_name DateTimeCalendar
extends VBoxContainer

## Interactive UTC Date & Time Calendar Picker for the Horizon container.
## Lets the user select any arbitrary year/month/day/hour/minute (or scrub time of day)
## so the celestial dome, local horizon, Earth day/night terminator, and Moon phase all update live.

signal datetime_selected(unix_time: float)

const MONTH_NAMES := [
	"January", "February", "March", "April", "May", "June",
	"July", "August", "September", "October", "November", "December",
]
const DAY_HEADERS := ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

var year_sb: SpinBox
var hour_sb: SpinBox
var min_sb: SpinBox

var _month_lbl: Label
var _day_grid: GridContainer
var _day_buttons: Array[Button] = []
var _time_slider: HSlider

var _cur_year: int = 2026
var _cur_month: int = 11
var _cur_day: int = 24
var _cur_hour: int = 21
var _cur_min: int = 0
var _suppress: bool = false

var _st_day_norm: StyleBoxFlat
var _st_day_sel: StyleBoxFlat


func _ready() -> void:
	add_theme_constant_override("separation", 5)
	_build_styles()
	_build_ui()
	set_from_unix_time(float(Time.get_unix_time_from_system()))


func _build_styles() -> void:
	_st_day_norm = StyleBoxFlat.new()
	_st_day_norm.bg_color = Color(0.068, 0.118, 0.21, 0.92)
	_st_day_norm.border_color = Color(0.24, 0.42, 0.64, 0.72)
	_st_day_norm.border_width_top = 1
	_st_day_norm.border_width_left = 1
	_st_day_norm.border_width_right = 1
	_st_day_norm.border_width_bottom = 2
	_st_day_norm.set_corner_radius_all(6)
	_st_day_norm.set_content_margin_all(2)

	_st_day_sel = StyleBoxFlat.new()
	_st_day_sel.bg_color = Color(0.16, 0.48, 0.78, 1.0)
	_st_day_sel.border_color = Color(0.52, 0.96, 1.0, 1.0)
	_st_day_sel.border_width_top = 2
	_st_day_sel.border_width_left = 1
	_st_day_sel.border_width_right = 1
	_st_day_sel.border_width_bottom = 3
	_st_day_sel.set_corner_radius_all(6)
	_st_day_sel.set_content_margin_all(2)
	_st_day_sel.shadow_color = Color(0.32, 0.88, 1.0, 0.42)
	_st_day_sel.shadow_size = 7


func _build_ui() -> void:
	# Month / Year navigation header
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 4)

	var prev_y := Button.new(); prev_y.text = "«"; prev_y.custom_minimum_size = Vector2(30, 26)
	prev_y.pressed.connect(func(): _shift_month(-12))
	var prev_m := Button.new(); prev_m.text = "‹"; prev_m.custom_minimum_size = Vector2(30, 26)
	prev_m.pressed.connect(func(): _shift_month(-1))

	_month_lbl = Label.new()
	_month_lbl.text = "November 2026"
	_month_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_month_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_month_lbl.add_theme_font_size_override("font_size", 14)
	_month_lbl.add_theme_color_override("font_color", Color(0.65, 0.94, 1.0))

	var next_m := Button.new(); next_m.text = "›"; next_m.custom_minimum_size = Vector2(30, 26)
	next_m.pressed.connect(func(): _shift_month(1))
	var next_y := Button.new(); next_y.text = "»"; next_y.custom_minimum_size = Vector2(30, 26)
	next_y.pressed.connect(func(): _shift_month(12))
	var today_b := Button.new(); today_b.text = "Now"; today_b.custom_minimum_size = Vector2(46, 26)
	today_b.pressed.connect(func():
		var now_u := float(Time.get_unix_time_from_system())
		set_from_unix_time(now_u)
		datetime_selected.emit(now_u)
	)

	nav.add_child(prev_y); nav.add_child(prev_m); nav.add_child(_month_lbl)
	nav.add_child(next_m); nav.add_child(next_y); nav.add_child(today_b)
	add_child(nav)

	# 7-column calendar grid (headers + up to 42 day cells)
	_day_grid = GridContainer.new()
	_day_grid.columns = 7
	_day_grid.add_theme_constant_override("h_separation", 3)
	_day_grid.add_theme_constant_override("v_separation", 3)
	for dh in DAY_HEADERS:
		var hl := Label.new()
		hl.text = dh
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hl.add_theme_font_size_override("font_size", 11)
		hl.add_theme_color_override("font_color", Color(0.92, 0.78, 0.38))
		_day_grid.add_child(hl)

	for i in range(42):
		var b := Button.new()
		b.custom_minimum_size = Vector2(32, 25)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		var cell_idx := i
		b.pressed.connect(func(): _on_day_cell_clicked(cell_idx))
		_day_grid.add_child(b)
		_day_buttons.append(b)
	add_child(_day_grid)

	# Direct arbitrary Year + UTC Hour:Min SpinBoxes (wraps smoothly at enlarged font scales)
	var t_row := HFlowContainer.new()
	t_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_row.add_theme_constant_override("h_separation", 6)
	t_row.add_theme_constant_override("v_separation", 4)

	var y_lbl := Label.new(); y_lbl.text = "Yr:"; y_lbl.add_theme_font_size_override("font_size", 12)
	year_sb = SpinBox.new()
	year_sb.min_value = 1900; year_sb.max_value = 2100; year_sb.step = 1; year_sb.value = _cur_year
	year_sb.custom_minimum_size = Vector2(76, 0)
	year_sb.value_changed.connect(func(v: float):
		if not _suppress:
			_cur_year = int(v)
			_cur_day = mini(_cur_day, _days_in_month(_cur_year, _cur_month))
			_refresh_calendar_grid()
			_emit_current()
	)

	var h_lbl := Label.new(); h_lbl.text = "UTC H:"; h_lbl.add_theme_font_size_override("font_size", 12)
	hour_sb = SpinBox.new()
	hour_sb.min_value = 0; hour_sb.max_value = 23; hour_sb.step = 1; hour_sb.value = _cur_hour
	hour_sb.custom_minimum_size = Vector2(62, 0)
	hour_sb.value_changed.connect(func(v: float):
		if not _suppress:
			_cur_hour = int(v)
			_sync_slider_from_hm()
			_emit_current()
	)

	var m_lbl := Label.new(); m_lbl.text = "M:"; m_lbl.add_theme_font_size_override("font_size", 12)
	min_sb = SpinBox.new()
	min_sb.min_value = 0; min_sb.max_value = 59; min_sb.step = 1; min_sb.value = _cur_min
	min_sb.custom_minimum_size = Vector2(62, 0)
	min_sb.value_changed.connect(func(v: float):
		if not _suppress:
			_cur_min = int(v)
			_sync_slider_from_hm()
			_emit_current()
	)

	t_row.add_child(y_lbl); t_row.add_child(year_sb)
	t_row.add_child(h_lbl); t_row.add_child(hour_sb)
	t_row.add_child(m_lbl); t_row.add_child(min_sb)
	add_child(t_row)

	# Smooth 24-hour UTC time-of-day scrub slider
	var sl_row := HBoxContainer.new()
	var sl_lbl := Label.new(); sl_lbl.text = "Time Scrub:"; sl_lbl.add_theme_font_size_override("font_size", 12)
	_time_slider = HSlider.new()
	_time_slider.min_value = 0; _time_slider.max_value = 1439; _time_slider.step = 5
	_time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_time_slider.value_changed.connect(func(v: float):
		if not _suppress:
			var total_m := int(v)
			_cur_hour = total_m / 60
			_cur_min = total_m % 60
			_suppress = true
			hour_sb.value = _cur_hour
			min_sb.value = _cur_min
			_suppress = false
			_emit_current()
	)
	sl_row.add_child(sl_lbl)
	sl_row.add_child(_time_slider)
	add_child(sl_row)


func set_from_unix_time(unix_time: float) -> void:
	var dt := Time.get_datetime_dict_from_unix_time(int(round(unix_time)))
	_cur_year = clampi(int(dt["year"]), 1900, 2100)
	_cur_month = clampi(int(dt["month"]), 1, 12)
	_cur_day = clampi(int(dt["day"]), 1, _days_in_month(_cur_year, _cur_month))
	_cur_hour = clampi(int(dt["hour"]), 0, 23)
	_cur_min = clampi(int(dt["minute"]), 0, 59)
	_suppress = true
	if year_sb != null: year_sb.value = _cur_year
	if hour_sb != null: hour_sb.value = _cur_hour
	if min_sb != null: min_sb.value = _cur_min
	_sync_slider_from_hm()
	_suppress = false
	_refresh_calendar_grid()


func get_selected_unix_time() -> float:
	var dt := {
		"year": _cur_year,
		"month": _cur_month,
		"day": _cur_day,
		"hour": _cur_hour,
		"minute": _cur_min,
		"second": 0,
	}
	return float(Time.get_unix_time_from_datetime_dict(dt))


func _sync_slider_from_hm() -> void:
	if _time_slider != null:
		_time_slider.value = float(_cur_hour * 60 + _cur_min)


func _shift_month(delta_months: int) -> void:
	var total := (_cur_year * 12 + (_cur_month - 1)) + delta_months
	var ny := clampi(total / 12, 1900, 2100)
	var nm := (total % 12) + 1
	if total < 0:
		ny = 1900; nm = 1
	_cur_year = ny
	_cur_month = nm
	_cur_day = mini(_cur_day, _days_in_month(_cur_year, _cur_month))
	_suppress = true
	if year_sb != null: year_sb.value = _cur_year
	_suppress = false
	_refresh_calendar_grid()
	_emit_current()


func _on_day_cell_clicked(cell_idx: int) -> void:
	var b := _day_buttons[cell_idx]
	if b.disabled or not b.text.is_valid_int():
		return
	_cur_day = int(b.text)
	_refresh_calendar_grid()
	_emit_current()


func _emit_current() -> void:
	datetime_selected.emit(get_selected_unix_time())


func _refresh_calendar_grid() -> void:
	if _month_lbl != null:
		_month_lbl.text = "%s %d" % [MONTH_NAMES[_cur_month - 1], _cur_year]
	var first_wd := _weekday_monday_zero(_cur_year, _cur_month, 1)
	var n_days := _days_in_month(_cur_year, _cur_month)
	var needed_rows := int(ceil(float(first_wd + n_days) / 7.0))
	var max_cells := needed_rows * 7

	for i in range(42):
		var b := _day_buttons[i]
		b.visible = (i < max_cells)
		var d_num := i - first_wd + 1
		if d_num >= 1 and d_num <= n_days:
			b.text = str(d_num)
			b.disabled = false
			b.add_theme_stylebox_override("normal", _st_day_sel if d_num == _cur_day else _st_day_norm)
			b.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if d_num == _cur_day else Color(0.84, 0.92, 1.0))
		else:
			b.text = ""
			b.disabled = true
			b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())


static func _days_in_month(y: int, m: int) -> int:
	if m in [1, 3, 5, 7, 8, 10, 12]:
		return 31
	if m in [4, 6, 9, 11]:
		return 30
	var leap := (y % 4 == 0 and y % 100 != 0) or (y % 400 == 0)
	return 29 if leap else 28


static func _weekday_monday_zero(y: int, m: int, d: int) -> int:
	## Sakamoto's algorithm -> 0=Monday .. 6=Sunday (valid across 1900..2100+).
	var t: Array[int] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
	var yy: int = y - (1 if m < 3 else 0)
	var sun_zero: int = (yy + yy / 4 - yy / 100 + yy / 400 + t[m - 1] + d) % 7
	return (sun_zero + 6) % 7
