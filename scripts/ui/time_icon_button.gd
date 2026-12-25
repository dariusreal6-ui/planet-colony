class_name TimeIconButton
extends Button
## Кнопка с иконкой, нарисованной кодом: глифов ▶ ◀ ⏸ нет в шрифте Godot,
## поэтому треугольники/полоски рисуем сами в _draw().
## kind: "pause" | "play" | "left" | "right"

var kind: String = "pause"


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(38, 32)
	draw.connect(_draw_icon)
	resized.connect(queue_redraw)


func set_kind(new_kind: String) -> void:
	if kind == new_kind:
		return
	kind = new_kind
	queue_redraw()


func _draw_icon() -> void:
	var c: Vector2 = size * 0.5
	var col: Color = UiTheme.TEXT
	if disabled:
		col = Color(UiTheme.TEXT_DIM, 0.45)
	elif is_hovered():
		col = Color.WHITE
	elif button_pressed or is_pressed():
		col = UiTheme.ACCENT

	if kind == "pause":
		draw_rect(Rect2(c.x - 8.0, c.y - 9.0, 6.0, 18.0), col)
		draw_rect(Rect2(c.x + 3.0, c.y - 9.0, 6.0, 18.0), col)
	elif kind == "play":
		draw_colored_polygon(_tri(c + Vector2(-4.0, 0.0), 9.0), col)
	elif kind == "left":
		draw_colored_polygon(_tri(c + Vector2(4.0, 0.0), 8.0, -1.0), col)
	elif kind == "right":
		draw_colored_polygon(_tri(c + Vector2(-4.0, 0.0), 8.0, 1.0), col)


## Треугольник, направленный вправо (dir = 1) или влево (dir = -1).
func _tri(apex: Vector2, half: float, dir: float = 1.0) -> PackedVector2Array:
	return PackedVector2Array([
		apex + Vector2(dir * half, 0.0),
		apex + Vector2(-dir * half, -half),
		apex + Vector2(-dir * half, half),
	])
