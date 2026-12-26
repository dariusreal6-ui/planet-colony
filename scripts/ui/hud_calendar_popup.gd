extends Control
## Всплывающая вкладка календаря (открывается по кнопке «Календарь» в верхней панели):
## день/неделя, сезон, год, время суток, фаза света, погода. Только чтение состояния.
## Клик вне панели или Esc (через GameScreen) закрывает.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null

var _panel: PanelContainer = null
var _clock_label: Label = null
var _day_label: Label = null
var _season_label: Label = null
var _weather_label: Label = null
var _light_label: Label = null
var _phase_label: Label = null
var _week_pills: Array = []
var _close_btn: Button = null
var _sig: String = ""
var _fade_tween: Tween = null


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build()
	gui_input.connect(_on_root_gui_input)


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 0.0
	_panel.anchor_right = 0.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_panel.offset_left = 24.0
	_panel.offset_right = 24.0
	_panel.offset_top = 86.0
	_panel.offset_bottom = 86.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_panel.grow_vertical = Control.GROW_DIRECTION_END
	_panel.custom_minimum_size = Vector2(344, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.035, 0.065, 0.09, 0.985), Color(0.914, 0.875, 0.776, 0.3), 14, 16, 14, 16))
	add_child(_panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	_panel.add_child(col)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)
	var title: Label = UiTheme.label("КАЛЕНДАРЬ", 14, UiTheme.ACCENT)
	var display_font: Font = UiTheme.display_font()
	if display_font != null:
		title.add_theme_font_override("font", display_font)
	head.add_child(title)
	var head_spacer: Control = Control.new()
	head_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(head_spacer)
	_close_btn = Button.new()
	_close_btn.text = "×"
	_close_btn.tooltip_text = "Закрыть календарь [Esc]"
	_close_btn.custom_minimum_size = Vector2(26, 24)
	HudFx.outline_button(_close_btn, 14)
	HudFx.wire_button(_close_btn)
	_close_btn.pressed.connect(close)
	head.add_child(_close_btn)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	col.add_child(top_row)
	_clock_label = UiTheme.label("", 26, UiTheme.ACCENT)
	if display_font != null:
		_clock_label.add_theme_font_override("font", display_font)
	_clock_label.add_theme_font_size_override("font_size", 20)
	top_row.add_child(_clock_label)
	var top_col: VBoxContainer = VBoxContainer.new()
	top_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_col.add_theme_constant_override("separation", 0)
	top_row.add_child(top_col)
	_day_label = UiTheme.label("", 13, UiTheme.TEXT)
	top_col.add_child(_day_label)
	_season_label = UiTheme.label("", 11, UiTheme.TEXT_DIM)
	top_col.add_child(_season_label)

	var week: HBoxContainer = HBoxContainer.new()
	week.add_theme_constant_override("separation", 4)
	week.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(week)
	for i: int in range(7):
		var pill: PanelContainer = PanelContainer.new()
		pill.custom_minimum_size = Vector2(40, 26)
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var lbl: Label = UiTheme.label("", 11, UiTheme.TEXT_DIM)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill.add_child(lbl)
		week.add_child(pill)
		_week_pills.append({"pill": pill, "label": lbl})

	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.914, 0.875, 0.776, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	var rows: Array = []
	rows.append(["Погода", "_weather_label"])
	rows.append(["Фаза", "_phase_label"])
	rows.append(["Светлое время", "_light_label"])
	for row_def: Array in rows:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		col.add_child(row)
		var key: Label = UiTheme.label(String(row_def[0]), 12, UiTheme.TEXT_DIM)
		key.custom_minimum_size = Vector2(104, 0)
		row.add_child(key)
		var value: Label = UiTheme.label("", 12, UiTheme.TEXT)
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(value)
		if String(row_def[1]) == "_weather_label":
			_weather_label = value
		elif String(row_def[1]) == "_phase_label":
			_phase_label = value
		else:
			_light_label = value

	var foot: Label = UiTheme.label("Время идёт по общему темпу игры — управление справа вверху.", 10, Color(UiTheme.TEXT_DIM, 0.8))
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(foot)


func open() -> void:
	visible = true
	_refresh(true)
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	modulate = Color(1, 1, 1, 0)
	_fade_tween = create_tween()
	_fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(self, "modulate", Color.WHITE, 0.14)


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func refresh() -> void:
	if visible:
		_refresh(false)


func _refresh(force: bool) -> void:
	if session == null or data == null:
		return
	var w: WorldState = session.world
	if w == null:
		return
	var seed_value: int = w.planet.seed_value if w.planet != null else 0
	var cal: Dictionary = GameCalendar.info(data, seed_value, w.tick)
	var sig: String = "%d|%s|%s|%s|%s" % [w.tick, String(cal.get("weekday", "")), String(cal.get("season", "")), String(cal.get("weather", "")), String(GameCalendar.phase_label(cal))]
	if not force and sig == _sig:
		return
	_sig = sig
	_clock_label.text = String(cal.get("clock", ""))
	var days_year: int = GameCalendar.days_per_year(data.calendar_cfg())
	_day_label.text = "День %d из %d · год %d" % [int(cal.get("day_of_year", 1)), days_year, int(cal.get("year", 1))]
	_season_label.text = "%s · %s" % [String(cal.get("season", "")), String(cal.get("weekday", ""))]
	_weather_label.text = String(cal.get("weather", "—"))
	var phase_text: String = GameCalendar.phase_label(cal)
	_phase_label.text = phase_text
	_phase_label.add_theme_color_override("font_color", UiTheme.ACCENT if phase_text != "Ночь" else Color("#9db7e0"))
	var share: float = clampf(float(cal.get("light_share", 0.6)), 0.05, 0.95)
	_light_label.text = "%d%% суток · сейчас %s" % [roundi(share * 100.0), phase_text.to_lower()]
	var cfg: Dictionary = data.calendar_cfg()
	var weekdays: Array = cfg.get("weekdays", GameCalendar.DEFAULT_WEEKDAYS) as Array
	var current: String = String(cal.get("weekday", ""))
	for i: int in range(_week_pills.size()):
		var item: Dictionary = _week_pills[i] as Dictionary
		var pill: PanelContainer = item.get("pill") as PanelContainer
		var lbl: Label = item.get("label") as Label
		var has: bool = i < weekdays.size()
		pill.visible = has
		if not has:
			continue
		var name_text: String = String(weekdays[i])
		lbl.text = name_text
		var is_current: bool = name_text == current
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = UiTheme.ACCENT if is_current else Color(0.0, 0.0, 0.0, 0.22)
		sb.border_color = UiTheme.ACCENT if is_current else Color(0.914, 0.875, 0.776, 0.12)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(7)
		sb.content_margin_left = 4
		sb.content_margin_right = 4
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		pill.add_theme_stylebox_override("panel", sb)
		lbl.add_theme_color_override("font_color", UiTheme.INK if is_current else UiTheme.TEXT_DIM)


func _on_root_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close()
			accept_event()
