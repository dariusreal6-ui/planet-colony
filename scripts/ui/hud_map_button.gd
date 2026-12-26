extends Button
## Квадратная кнопка-иконка «Карта» (свёрнутая карта с меткой-пином), рисуется кодом.
## Без длинной подписи; тултип «Карта (Tab)». Стиль — как у кнопок-ползунков/колбы.

const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	text = ""
	tooltip_text = "Карта (Tab)"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(38, 38)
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
	var bg: Color = Color("#162d37") if hovered else Color(1.0, 1.0, 1.0, 0.035)
	var border: Color = HudFx.C_BORDER_HOT if hovered else Color(1.0, 1.0, 1.0, 0.07)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, r)
	var col: Color = HudFx.C_MINT if hovered else Color("#c9d8d4")
	var cx: float = size.x * 0.5
	var cy: float = size.y * 0.5
	# Свёрнутая карта: три створки с зигзагом сверху/снизу и линия сгиба.
	var left: PackedVector2Array = PackedVector2Array([
		Vector2(cx - 12.0, cy - 7.5), Vector2(cx - 4.5, cy - 10.5), Vector2(cx - 4.5, cy + 8.5),
		Vector2(cx - 12.0, cy + 11.0),
	])
	var mid: PackedVector2Array = PackedVector2Array([
		Vector2(cx - 4.5, cy - 10.5), Vector2(cx + 4.5, cy - 7.5), Vector2(cx + 4.5, cy + 11.0),
		Vector2(cx - 4.5, cy + 8.5),
	])
	var right: PackedVector2Array = PackedVector2Array([
		Vector2(cx + 4.5, cy - 7.5), Vector2(cx + 12.0, cy - 10.5), Vector2(cx + 12.0, cy + 8.5),
		Vector2(cx + 4.5, cy + 11.0),
	])
	draw_colored_polygon(left, Color(col, 0.10))
	draw_colored_polygon(mid, Color(col, 0.22))
	draw_colored_polygon(right, Color(col, 0.10))
	for poly: PackedVector2Array in [left, mid, right]:
		var closed: PackedVector2Array = poly.duplicate()
		closed.append(poly[0])
		draw_polyline(closed, col, 1.6, true)
	# Метка-пин в центре карты.
	var pin: Vector2 = Vector2(cx + 0.5, cy - 1.0)
	draw_circle(pin, 3.6, Color("#0f2028"))
	draw_arc(pin, 3.6, 0.0, TAU, 18, col, 1.7, true)
	draw_circle(pin, 1.3, col)
	draw_line(pin + Vector2(0.0, 3.3), pin + Vector2(0.0, 6.6), col, 1.7, true)
