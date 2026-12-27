extends Control
## Полоса-градиент для «Радости»: слева красный (#b8432f) → оранжевый (#e69a3a)
## → зелёный (#8a9a5c) по всей ширине; заполнение показывает процент (слева направо).
## Рисуется кодом, без фона/картинок. value в [0, 1]; 100% = счастлив.

const STOPS: Array[Color] = [Color("#b8432f"), Color("#e69a3a"), Color("#8a9a5c")]

var value: float = 0.5:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()
## Цвета градиента по всей ширине: здоровье (зелёный), голод (коричневый),
## радость (красный → оранжевый → зелёный). По умолчанию — радость.
var stops: Array = [Color("#b8432f"), Color("#e69a3a"), Color("#8a9a5c")]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _color_at(t: float) -> Color:
	var palette: Array = stops if stops.size() >= 2 else STOPS
	var x: float = clampf(t, 0.0, 1.0) * 2.0
	if palette.size() == 2:
		return (palette[0] as Color).lerp(palette[1] as Color, clampf(t, 0.0, 1.0))
	if x <= 1.0:
		return (palette[0] as Color).lerp(palette[1] as Color, x)
	return (palette[1] as Color).lerp(palette[2] as Color, x - 1.0)


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 2.0 or h <= 1.0:
		return
	# Тёмная подложка-трек со скруглением.
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = Color("#0b0907")
	track.border_color = Color(1.0, 1.0, 1.0, 0.08)
	track.set_border_width_all(1)
	track.set_corner_radius_all(5)
	draw_style_box(track, Rect2(0.0, 0.0, w, h))
	# Заполнение: вертикальные срезы градиента до value * w.
	var fill_w: float = clampf(value, 0.0, 1.0) * (w - 2.0)
	if fill_w > 1.0:
		var inset: float = 1.5
		var inner_h: float = h - inset * 2.0
		var slices: int = maxi(2, int(ceil(fill_w / 2.0)))
		for i: int in range(slices):
			var x0: float = 1.0 + fill_w * float(i) / float(slices)
			var x1: float = 1.0 + fill_w * float(i + 1) / float(slices)
			var t: float = clampf((x0 + x1) * 0.5 / maxf(w - 2.0, 1.0), 0.0, 1.0)
			draw_rect(Rect2(x0, inset, (x1 - x0) + 0.6, inner_h), _color_at(t))
		# Объём: светлый блик сверху, мягкая тень снизу (bevel-эффект).
		if fill_w > 10.0:
			draw_line(Vector2(4.0, inset + 0.7), Vector2(1.0 + fill_w - 4.0, inset + 0.7), Color(1.0, 1.0, 1.0, 0.34), 1.2)
			draw_line(Vector2(4.0, h - inset - 1.2), Vector2(1.0 + fill_w - 4.0, h - inset - 1.2), Color(0.0, 0.0, 0.0, 0.28), 1.4)
	# Тонкая рамка поверх, чтобы края оставались аккуратными.
	var frame: StyleBoxFlat = StyleBoxFlat.new()
	frame.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	frame.border_color = Color(1.0, 1.0, 1.0, 0.1)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(5)
	draw_style_box(frame, Rect2(0.0, 0.0, w, h))
