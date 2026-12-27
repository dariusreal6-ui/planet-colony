extends Control
## Маленький цветной кружок статуса колониста (как в расписании): работа/сон/отдых/
## свободно/еда/идёт. Рисуется кодом; используется в слотах карточки здания.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var color: Color = Color("#9fafab")


func _ready() -> void:
	custom_minimum_size = Vector2(11, 11)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func set_color(c: Color) -> void:
	if c == color:
		return
	color = c
	queue_redraw()


func _draw() -> void:
	var c: Vector2 = size * 0.5
	draw_circle(c + Vector2(0.0, 0.8), 5.6, Color(0.01, 0.03, 0.045, 0.85))
	draw_circle(c, 4.8, color)
	draw_arc(c, 4.8, 0.0, TAU, 18, Color(1, 1, 1, 0.38), 1.0, true)


static func color_for_order(kind: String) -> Color:
	match kind:
		"sleep":
			return Color("#6f86d6")
		"rest":
			return Color("#d7b46a")
		"eat":
			return Color("#ffcf6b")
		"", "hold":
			return Color("#9fafab")
		"move", "travel", "attack_move", "attack", "hunt", "forage", "patrol":
			return Color("#7fb5ff")
		"build", "produce", "mine", "haul", "carry", "forage_haul", "hunt_haul", "gather", "odd_job", "teach":
			return HudFx.C_MINT
	return Color("#9fafab")
