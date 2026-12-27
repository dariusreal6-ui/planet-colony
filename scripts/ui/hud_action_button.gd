extends Button
## Кнопка панели приказов с простой векторной иконкой, нарисованной кодом.
## Спокойный стиль: тёмный графит, мятная подсветка при наведении; для «Строительства»
## — приглушённый тил (заметно, но без золотой коробки). Без картинок-эмодзи.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var title_text: String = ""
var glyph: String = ""
var hotkey: String = ""
var accent: bool = false
var font_px: int = 12
var icon_px: float = 14.0


func setup(p_title: String, p_glyph: String, p_hotkey: String, p_accent: bool = false) -> void:
	title_text = p_title
	glyph = p_glyph
	hotkey = p_hotkey
	accent = p_accent
	tooltip_text = "%s [%s]" % [p_title, p_hotkey] if p_hotkey != "" else p_title


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	text = ""
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for key: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	_resize_to_text()
	draw.connect(_paint)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	HudFx.wire_button(self)


func _resize_to_text() -> void:
	var f: Font = get_theme_font("font", "Label")
	var tw: float = f.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x if f != null else 60.0
	custom_minimum_size = Vector2(ceil(10.0 + icon_px + 5.0 + tw + 10.0), 34.0)


func _paint() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	var down: bool = is_pressed()
	var hovered: bool = is_hovered() and not disabled
	var bg: Color = Color(1.0, 1.0, 1.0, 0.035)
	var border: Color = Color(1.0, 1.0, 1.0, 0.06)
	var fg: Color = HudFx.C_TEXT
	var icol: Color = Color("#c9bca4")
	if accent:
		bg = HudFx.C_TEAL
		border = Color(1.0, 1.0, 1.0, 0.1)
		fg = Color("#f4eedf")
		icol = Color("#f0e7d2")
		if hovered:
			bg = HudFx.C_TEAL_HOT
			border = Color(HudFx.C_MINT, 0.7)
		if down:
			bg = Color("#2b3322")
	else:
		if hovered:
			bg = Color("#1a1510")
			border = HudFx.C_BORDER_HOT
			fg = Color("#f5efdf")
			icol = HudFx.C_MINT
		if down:
			bg = Color("#2a2219")
			border = HudFx.C_MINT_DIM
	if disabled:
		bg = Color(1.0, 1.0, 1.0, 0.02)
		border = Color(1.0, 1.0, 1.0, 0.04)
		fg = Color(HudFx.C_DIM, 0.5)
		icol = Color(HudFx.C_DIM, 0.45)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, r)
	var oy: float = (size.y - icon_px) * 0.5
	_draw_glyph(Vector2(10.0, oy), icol)
	var f: Font = get_theme_font("font", "Label")
	if f != null:
			draw_string(f, Vector2(10.0 + icon_px + 5.0, size.y * 0.5 + 4.2), title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, fg)


func _draw_glyph(o: Vector2, col: Color) -> void:
	var c: float = icon_px * 0.5
	match glyph:
		"move":
			draw_line(o + Vector2(2.5, 12.0), o + Vector2(11.5, 3.0), col, 1.9, true)
			draw_polyline(PackedVector2Array([o + Vector2(5.5, 3.0), o + Vector2(11.5, 3.0), o + Vector2(11.5, 9.0)]), col, 1.9, true)
		"stop":
			draw_rect(Rect2(o + Vector2(3.6, 3.6), Vector2(8.2, 8.2)), col)
		"hold":
			var pts: PackedVector2Array = PackedVector2Array([
				o + Vector2(7.5, 1.8), o + Vector2(12.2, 3.7), o + Vector2(12.2, 7.8),
				o + Vector2(7.5, 13.0), o + Vector2(2.8, 7.8), o + Vector2(2.8, 3.7), o + Vector2(7.5, 1.8),
			])
			draw_polyline(pts, col, 1.7, true)
			draw_line(o + Vector2(5.4, 7.6), o + Vector2(7.0, 9.2), col, 1.6, true)
			draw_line(o + Vector2(7.0, 9.2), o + Vector2(9.9, 5.8), col, 1.6, true)
		"patrol":
			draw_polyline(PackedVector2Array([o + Vector2(2.2, 11.3), o + Vector2(7.5, 4.2), o + Vector2(12.8, 11.3)]), col, 1.7, true)
			draw_circle(o + Vector2(2.2, 11.3), 1.7, col)
			draw_circle(o + Vector2(7.5, 4.2), 1.9, col)
			draw_circle(o + Vector2(12.8, 11.3), 1.7, col)
		"attack":
			draw_arc(o + Vector2(c, c), 4.8, 0.0, TAU, 22, col, 1.6, true)
			draw_circle(o + Vector2(c, c), 1.4, col)
			draw_line(o + Vector2(c, 0.4), o + Vector2(c, 2.4), col, 1.5, true)
			draw_line(o + Vector2(c, icon_px - 2.4), o + Vector2(c, icon_px - 0.4), col, 1.5, true)
			draw_line(o + Vector2(0.4, c), o + Vector2(2.4, c), col, 1.5, true)
			draw_line(o + Vector2(icon_px - 2.4, c), o + Vector2(icon_px - 0.4, c), col, 1.5, true)
		"build":
			draw_polyline(PackedVector2Array([o + Vector2(1.4, 7.4), o + Vector2(7.5, 1.8), o + Vector2(13.6, 7.4)]), col, 1.8, true)
			draw_polyline(PackedVector2Array([o + Vector2(3.4, 7.2), o + Vector2(3.4, 13.2), o + Vector2(11.6, 13.2), o + Vector2(11.6, 7.2)]), col, 1.7, true)
			draw_rect(Rect2(o + Vector2(6.5, 9.4), Vector2(2.1, 3.8)), col)
		"more":
			draw_circle(o + Vector2(3.2, c), 1.45, col)
			draw_circle(o + Vector2(7.5, c), 1.45, col)
			draw_circle(o + Vector2(11.8, c), 1.45, col)
		"tech":
			# Колба: горлышко, расширяющееся тело и жидкость.
			draw_polyline(PackedVector2Array([
				o + Vector2(5.6, 1.8), o + Vector2(5.6, 5.2), o + Vector2(1.9, 12.5),
				o + Vector2(2.4, 13.2), o + Vector2(11.6, 13.2), o + Vector2(12.1, 12.5),
				o + Vector2(8.4, 5.2), o + Vector2(8.4, 1.8),
			]), col, 1.6, true)
			draw_line(o + Vector2(4.9, 1.8), o + Vector2(9.1, 1.8), col, 1.7, true)
			draw_colored_polygon(PackedVector2Array([
				o + Vector2(3.7, 9.0), o + Vector2(10.3, 9.0), o + Vector2(11.5, 12.4),
				o + Vector2(2.5, 12.4),
			]), Color(col, 0.6))
			draw_circle(o + Vector2(6.3, 10.4), 0.9, col)
			draw_circle(o + Vector2(8.2, 11.4), 0.7, col)
