extends PanelContainer
## Компактный поповер «Отображение» (кнопка с ползунками вверху справа):
##  • Названия жил (Label3D ресурсов);
##  • Прогресс стройки/добычи (2D-шкалы над зданиями);
##  • Полоски HP над колонистами (синхронизировано с чекбоксом в карточке);
##  • Дистанция отображения: Близко/Средне/Далеко (порог zoom 15/18/22) — плавное
##    проявление шкал и HP при приближении.
## Только UI: значения хранит GameSettings, применяет GameScreen.

signal setting_changed(key: String, value: Variant)
signal close_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const DISTANCES: Array = [[15.0, "Близко"], [18.0, "Средне"], [22.0, "Далеко"]]

var screen = null
var _checks: Dictionary = {}
var _dist_buttons: Dictionary = {}
var _values: Dictionary = {}


func setup(p_screen) -> void:
	screen = p_screen
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -296.0
	offset_right = -8.0
	offset_top = 84.0
	offset_bottom = 84.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_END
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(288, 0)
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.063, 0.051, 0.039, 0.985), HudFx.C_BORDER_HOT, 13, 12, 10, 14))
	visible = false
	_build()


func _flat_check(label: String, key: String) -> CheckBox:
	var cb: CheckBox = CheckBox.new()
	cb.text = label
	cb.focus_mode = Control.FOCUS_NONE
	cb.add_theme_font_size_override("font_size", 12)
	for sb_name: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var flat: StyleBoxEmpty = StyleBoxEmpty.new()
		flat.content_margin_left = 0
		flat.content_margin_right = 0
		flat.content_margin_top = 0
		flat.content_margin_bottom = 0
		cb.add_theme_stylebox_override(sb_name, flat)
	cb.add_theme_color_override("font_color", HudFx.C_TEXT)
	cb.add_theme_color_override("font_hover_color", HudFx.C_MINT)
	cb.add_theme_color_override("font_pressed_color", HudFx.C_TEXT)
	cb.add_theme_color_override("font_hover_pressed_color", HudFx.C_MINT)
	cb.add_theme_color_override("font_focus_color", HudFx.C_TEXT)
	cb.toggled.connect(func(pressed: bool) -> void: setting_changed.emit(key, pressed))
	_checks[key] = cb
	return cb


func _build() -> void:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	add_child(col)
	var head: HBoxContainer = HBoxContainer.new()
	col.add_child(head)
	var title: Label = UiTheme.label("ОТОБРАЖЕНИЕ", 12, HudFx.C_MINT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn: Button = Button.new()
	close_btn.text = "Закрыть"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(64, 22)
	close_btn.add_theme_font_size_override("font_size", 11)
	HudFx.link_button(close_btn, 11)
	HudFx.wire_button(close_btn)
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	head.add_child(close_btn)

	col.add_child(_flat_check("Названия жил (Железо, Уголь…)", "hud_resource_labels"))
	col.add_child(_flat_check("Прогресс стройки / добычи / производства", "hud_progress_bars"))
	col.add_child(_flat_check("Полоски HP над колонистами", "hud_health_bars"))

	var sep: ColorRect = ColorRect.new()
	sep.color = Color(1.0, 1.0, 1.0, 0.08)
	sep.custom_minimum_size = Vector2(0, 1)
	col.add_child(sep)

	var dist_row: HBoxContainer = HBoxContainer.new()
	dist_row.add_theme_constant_override("separation", 4)
	col.add_child(dist_row)
	var dl: Label = UiTheme.label("Дистанция отображения", 12, HudFx.C_TEXT)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dist_row.add_child(dl)
	for entry: Array in DISTANCES:
		var val: float = float(entry[0])
		var b: Button = Button.new()
		b.text = String(entry[1])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(64, 24)
		b.add_theme_font_size_override("font_size", 11)
		b.tooltip_text = "Порог плавного появления шкал и HP: zoom ≤ %d показываются, дальше скрываются" % int(val)
		HudFx.calm_button(b, 11)
		b.pressed.connect(func() -> void: setting_changed.emit("hud_reveal_zoom", val))
		dist_row.add_child(b)
		_dist_buttons[val] = b
	var hint: Label = UiTheme.label("Шкалы прогресса и HP плавно проявляются при приближении камеры и скрываются на отдалении.", 11, HudFx.C_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(262, 0)
	col.add_child(hint)


## Подтянуть галочки/кнопки из текущих настроек (без сигналов).
func refresh_from_settings() -> void:
	if screen == null:
		return
	for key: Variant in _checks.keys():
		var cb: CheckBox = _checks[key] as CheckBox
		cb.set_pressed_no_signal(bool(screen.call("_hud_setting_value", String(key))))
	for entry: Array in DISTANCES:
		var val: float = float(entry[0])
		var b: Button = _dist_buttons.get(val, null) as Button
		if b != null:
			b.set_pressed_no_signal(absf(float(screen.call("_hud_setting_value", "hud_reveal_zoom")) - val) < 1.5)


func open_popup() -> void:
	refresh_from_settings()
	visible = true


func close_popup() -> void:
	visible = false
