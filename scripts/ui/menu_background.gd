class_name MenuBackground
extends Control
## Фон меню: градиент «космоса», звёзды и планета. Рисуется кодом в _draw().
## Звёзды генерируются детерминированно (DetRng), чтобы фон не «мигал» между кадрами.

const STAR_COUNT: int = 140

var _stars: Array[Vector3] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_generate_stars()


func _generate_stars() -> void:
	var rng: DetRng = DetRng.new(0xC0FFEE)
	_stars.clear()
	for i: int in range(STAR_COUNT):
		_stars.append(Vector3(rng.randf(), rng.randf(), 0.4 + rng.randf() * 1.4))


func _draw() -> void:
	var size_now: Vector2 = size
	if size_now.x <= 0.0 or size_now.y <= 0.0:
		return

	# Вертикальный градиент полосами.
	var bands: int = 32
	for i: int in range(bands):
		var t: float = float(i) / float(bands - 1)
		var c: Color = UiTheme.BG_TOP.lerp(UiTheme.BG_BOTTOM, t)
		draw_rect(Rect2(0.0, size_now.y * float(i) / float(bands), size_now.x, size_now.y / float(bands) + 1.0), c)

	# Звёзды.
	for s: Vector3 in _stars:
		var p: Vector2 = Vector2(s.x * size_now.x, s.y * size_now.y)
		draw_circle(p, s.z, Color(1.0, 1.0, 1.0, 0.35 + 0.35 * s.z))

	# Планета в правом нижнем углу: несколько вложенных кругов дают нехитрую тень.
	var center: Vector2 = Vector2(size_now.x * 0.86, size_now.y * 0.78)
	var radius: float = minf(size_now.x, size_now.y) * 0.34
	draw_circle(center, radius * 1.14, Color(0.35, 0.55, 0.85, 0.07))
	draw_circle(center, radius, Color("#2f5a3d"))
	draw_circle(center + Vector2(-radius * 0.16, -radius * 0.18), radius * 0.82, Color("#3f6f47"))
	draw_circle(center + Vector2(-radius * 0.3, -radius * 0.32), radius * 0.52, Color("#557a4d"))
	# Тёмная сторона планеты.
	draw_circle(center + Vector2(radius * 0.42, radius * 0.38), radius * 0.9, Color(0.02, 0.03, 0.08, 0.55))
