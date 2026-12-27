extends Button
## Компактная кнопка «Настройки отображения» с векторной иконкой ползунков (кодом).
## Стоит в верхней панели между «Древом» и квадратами времени; открывает поповер.

const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	text = ""
	tooltip_text = "Настройки отображения: подписи жил, шкалы прогресса, HP, дистанция"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(36, 36)
	for key: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	draw.connect(_paint)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	HudFx.wire_button(self)


func _paint() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	var hovered: bool = is_hovered() and not disabled
	var bg: Color = Color("#1a1510") if hovered else Color(1.0, 1.0, 1.0, 0.035)
	var border: Color = HudFx.C_BORDER_HOT if hovered else Color(1.0, 1.0, 1.0, 0.07)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, r)
	var col: Color = HudFx.C_MINT if hovered else Color("#c9bca4")
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	# Три ползунка: линии и круглые бегунки.
	var rows: Array = [[-6.0, -3.0], [0.0, 3.0], [6.0, -1.0]]
	for row: Array in rows:
		var y: float = cy + float(row[0])
		var kx: float = cx + float(row[1])
		draw_line(Vector2(cx - 9.0, y), Vector2(cx - 3.0, y), col, 1.7, true)
		draw_line(Vector2(cx + 3.0, y), Vector2(cx + 9.0, y), col, 1.7, true)
		draw_circle(Vector2(kx, y), 2.5, Color("#14110d"))
		draw_arc(Vector2(kx, y), 2.5, 0.0, TAU, 14, col, 1.8, true)
