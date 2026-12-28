extends Button
## Квадратная иконка-кнопка нижнего HUD: «Колония» (силуэт построек) и «Склад»
## (ящик). Рисуется кодом в стиле кнопок-иконок карты/настроек. Без длинной подписи,
## назначение — в tooltip (тултип также озвучивает действие).

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var glyph: String = "colony"
var tip: String = ""
## Этап В: видимая текстовая подпись рядом с иконкой («Колония», «Склад»).
var label_text: String = ""


func setup(p_glyph: String, p_tip: String, p_label: String = "") -> void:
	glyph = p_glyph
	tip = p_tip
	label_text = p_label
	tooltip_text = p_tip
	focus_mode = Control.FOCUS_NONE
	text = ""
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var min_w: float = 34.0
	if label_text != "":
		var f: Font = ThemeDB.fallback_font
		min_w = 32.0 + f.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 10.0
	custom_minimum_size = Vector2(min_w, 34)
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
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#1a1510") if hovered else Color(0.063, 0.051, 0.039, 0.94)
	sb.border_color = Color("#c8a35a") if hovered else Color(1, 1, 1, 0.07)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, r)
	var col: Color = HudFx.C_MINT.lerp(Color("#e6d2ac"), 0.35) if hovered else Color("#d8ccb4")
	var cx: float = (18.0 if label_text != "" else size.x * 0.5)
	var cy: float = size.y * 0.5
	if glyph == "colony":
		# Силуэт поселения: три домика/башни с крышами и флажок.
		draw_colored_polygon(PackedVector2Array([Vector2(cx - 13, cy + 2), Vector2(cx - 7, cy - 5), Vector2(cx - 1, cy + 2)]), col)
		draw_rect(Rect2(cx - 11.0, cy + 2.0, 8.0, 9.0), col)
		draw_rect(Rect2(cx - 8.4, cy + 5.0, 2.6, 3.6), Color("#1a1510"))
		draw_colored_polygon(PackedVector2Array([Vector2(cx - 2, cy - 1), Vector2(cx + 4, cy - 8), Vector2(cx + 10, cy - 1)]), col)
		draw_rect(Rect2(cx + 0.2, cy - 1.0, 7.6, 12.0), col)
		draw_rect(Rect2(cx + 2.6, cy + 4.0, 2.8, 4.2), Color("#1a1510"))
		draw_line(Vector2(cx + 4, cy - 8), Vector2(cx + 4, cy - 11), col, 1.6, true)
		draw_colored_polygon(PackedVector2Array([Vector2(cx + 4, cy - 11), Vector2(cx + 9, cy - 9.4), Vector2(cx + 4, cy - 8)]), col)
		draw_line(Vector2(cx - 13, cy + 12), Vector2(cx + 13, cy + 12), Color(col, 0.45), 1.6, true)
	elif glyph == "storage":
		# Ящик: крышка, обручи, замок.
		var body: Color = Color("#e2bd86") if not hovered else Color("#f5d6a2")
		draw_rect(Rect2(cx - 11.0, cy - 8.0, 22.0, 17.0), body)
		draw_rect(Rect2(cx - 12.0, cy - 10.0, 24.0, 4.6), body.lightened(0.16))
		draw_line(Vector2(cx - 11.0, cy - 1.5), Vector2(cx + 11.0, cy - 1.5), Color("#7b5a35"), 1.8, true)
		draw_line(Vector2(cx - 6.0, cy - 9.5), Vector2(cx - 6.0, cy + 8.6), Color("#7b5a35"), 2.0, true)
		draw_line(Vector2(cx + 6.0, cy - 9.5), Vector2(cx + 6.0, cy + 8.6), Color("#7b5a35"), 2.0, true)
		draw_rect(Rect2(cx - 2.6, cy + 0.6, 5.2, 5.2), Color("#5d4429"))
		draw_circle(Vector2(cx, cy + 0.4), 2.2, Color("#f6e3b4"))
		draw_arc(Vector2(cx, cy - 0.8), 2.2, PI, TAU, 8, Color("#f6e3b4"), 1.5, true)
	if label_text != "":
		var fnt: Font = get_theme_font("font", "Label") if is_inside_tree() else ThemeDB.fallback_font
		if fnt == null:
			fnt = ThemeDB.fallback_font
		draw_string(fnt, Vector2(31.0, size.y * 0.5 + 4.2), label_text,
			HORIZONTAL_ALIGNMENT_LEFT, size.x - 35.0, 12, col)
