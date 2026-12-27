extends Control
## Кодовая иконка ресурса (еда-окорок, золото-монета, колонист-человечек, дерево,
## доски, железо, металлы, уголь, ягоды, мясо, шкуры, кожа, слитки, инструменты).
## Используется в панели ресурсов HUD и окне «Склад». Без внешних картинок.
##
## Статический draw_icon(ci, rid, center, size) можно вызывать из _draw любого Control;
## сам этот Control рисует иконку по полю rid.

const C_CREAM: Color = Color("#f0d9a8")
const C_BROWN: Color = Color("#b98556")
const C_DARK: Color = Color("#3a2a1e")

var rid: String = "food"
var icon_size: float = 22.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func setup(p_rid: String, p_size: float = 22.0) -> void:
	rid = p_rid
	icon_size = p_size
	queue_redraw()


func _draw() -> void:
	draw_icon(self, rid, size * 0.5, minf(icon_size, minf(size.x, size.y)))


static func draw_icon(ci: CanvasItem, id: String, c: Vector2, s: float) -> void:
	# c — центр, s — примерный размер иконки (диаметр/сторона).
	var k: float = s / 24.0
	match id:
		"food":
			# Окорок: мясо с бликом и косточка.
			ci.draw_line(c + Vector2(-11, 8) * k, c + Vector2(-4, 2) * k, C_CREAM, 3.0 * k, true)
			ci.draw_circle(c + Vector2(-12, 9) * k, 2.6 * k, C_CREAM)
			ci.draw_circle(c + Vector2(-10, 6) * k, 1.9 * k, C_CREAM)
			ci.draw_circle(c + Vector2(2, -1) * k, 8.6 * k, Color("#b85a42"))
			ci.draw_circle(c + Vector2(3, -2) * k, 6.6 * k, Color("#e58b6b"))
			ci.draw_circle(c + Vector2(5, -4) * k, 2.6 * k, Color("#e6c2a0"))
			ci.draw_arc(c + Vector2(2, -1) * k, 8.6 * k, -2.4, -0.7, 10, Color("#8f4736"), 1.3 * k, true)
		"gold", "coins", "coin":
			ci.draw_circle(c + Vector2(0.8, 1.2) * k, 9.4 * k, Color("#6e4f18"))
			ci.draw_circle(c, 9.2 * k, Color("#d9a43c"))
			ci.draw_circle(c, 6.8 * k, Color("#e3c37a"))
			ci.draw_arc(c, 6.8 * k, 0.0, TAU, 20, Color("#b98a2c"), 1.2 * k, true)
			# Ромб-чеканка.
			var d: PackedVector2Array = PackedVector2Array([c + Vector2(0, -4.2) * k, c + Vector2(4.2, 0) * k, c + Vector2(0, 4.2) * k, c + Vector2(-4.2, 0) * k])
			ci.draw_colored_polygon(d, Color("#f0e3bf"))
			ci.draw_circle(c + Vector2(-3.2, -3.6) * k, 1.4 * k, Color(1, 1, 1, 0.7))
		"colonists", "colonist", "person":
			ci.draw_circle(c + Vector2(0, 0.6) * k, 10.2 * k, Color(0.12, 0.095, 0.07, 0.8))
			ci.draw_circle(c + Vector2(0, -4.8) * k, 4.2 * k, Color("#cdbf9f"))
			ci.draw_arc(c + Vector2(0, -5.6) * k, 4.2 * k, PI, TAU, 10, Color("#efe6d1"), 1.4 * k, true)
			ci.draw_rect(Rect2(c + Vector2(-8.4, 1.2) * k, Vector2(16.8, 8.8) * k), Color("#cdbf9f"), true)
			ci.draw_circle(c + Vector2(-8.4, 1.8) * k, 4.4 * k, Color("#cdbf9f"))
			ci.draw_circle(c + Vector2(8.4, 1.8) * k, 4.4 * k, Color("#cdbf9f"))
			ci.draw_rect(Rect2(c + Vector2(-8.4, 5.4) * k, Vector2(16.8, 4.6) * k), Color("#c8a35a"), true)
		"wood":
			ci.draw_rect(Rect2(c + Vector2(-10, -6) * k, Vector2(18, 12) * k), Color("#9b6b43"), true)
			ci.draw_circle(c + Vector2(-10, 0) * k, 6.0 * k, Color("#c99864"))
			ci.draw_arc(c + Vector2(-10, 0) * k, 3.8 * k, 0, TAU, 14, Color("#8a5c37"), 1.1 * k, true)
			ci.draw_arc(c + Vector2(-10, 0) * k, 1.6 * k, 0, TAU, 10, Color("#8a5c37"), 1.0 * k, true)
			ci.draw_line(c + Vector2(-2, -3.4) * k, c + Vector2(7, -3.4) * k, Color("#c99864"), 1.2 * k, true)
		"planks":
			ci.draw_line(c + Vector2(-10, 6) * k, c + Vector2(7, -7) * k, Color("#d8b483"), 5.0 * k, true)
			ci.draw_line(c + Vector2(-6, 9) * k, c + Vector2(11, -4) * k, Color("#b98e5e"), 5.0 * k, true)
			ci.draw_line(c + Vector2(-9, 5.4) * k, c + Vector2(7, -7.6) * k, Color("#e6d2ac"), 1.1 * k, true)
		"iron":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, 5) * k, c + Vector2(-6, -5) * k, c + Vector2(2, -9) * k, c + Vector2(9, -3) * k, c + Vector2(10, 6) * k, c + Vector2(2, 9) * k]), Color("#8796a3"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -5) * k, c + Vector2(2, -9) * k, c + Vector2(4, 0) * k, c + Vector2(-2, 3) * k]), Color("#b7c5d0"))
			ci.draw_line(c + Vector2(2, 0) * k, c + Vector2(9, -3) * k, Color("#5f6d78"), 1.2 * k, true)
		"iron_ingot", "metal", "metals":
			if id == "metal":
				ci.draw_circle(c, 8.2 * k, Color("#9aa9b6"))
				ci.draw_circle(c, 3.2 * k, Color("#3a4752"))
				for a: int in range(8):
					var ang: float = TAU * float(a) / 8.0
					ci.draw_line(c + Vector2(cos(ang), sin(ang)) * 6.2 * k, c + Vector2(cos(ang), sin(ang)) * 9.2 * k, Color("#9aa9b6"), 2.6 * k, true)
			else:
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-10, 5) * k, c + Vector2(-6, -5) * k, c + Vector2(6, -5) * k, c + Vector2(10, 5) * k]), Color("#aab8c4"))
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -5) * k, c + Vector2(6, -5) * k, c + Vector2(4, -1) * k, c + Vector2(-4, -1) * k]), Color("#dce6ee"))
				ci.draw_line(c + Vector2(-10, 5) * k, c + Vector2(10, 5) * k, Color("#5e6b76"), 1.4 * k, true)
		"coal":
			ci.draw_circle(c + Vector2(-4, 1) * k, 6.0 * k, Color("#2b3037"))
			ci.draw_circle(c + Vector2(4, 3) * k, 5.2 * k, Color("#3a414a"))
			ci.draw_circle(c + Vector2(2, -4) * k, 4.6 * k, Color("#242930"))
			ci.draw_circle(c + Vector2(-5, -2) * k, 1.5 * k, Color("#65707c"))
			ci.draw_circle(c + Vector2(4, 0) * k, 1.2 * k, Color("#56616d"))
		"berries":
			ci.draw_circle(c + Vector2(-4, 2) * k, 4.8 * k, Color("#6e4b3f"))
			ci.draw_circle(c + Vector2(4, 2) * k, 4.8 * k, Color("#8f5a4a"))
			ci.draw_circle(c + Vector2(0, -3) * k, 4.8 * k, Color("#9a5a4a"))
			ci.draw_circle(c + Vector2(-5, 0) * k, 1.4 * k, Color("#d8b8a0"))
			ci.draw_line(c + Vector2(0, -8) * k, c + Vector2(5, -10) * k, Color("#8a9a5c"), 2.0 * k, true)
			ci.draw_circle(c + Vector2(6, -10) * k, 2.4 * k, Color("#8a9a5c"))
		"meat":
			ci.draw_circle(c + Vector2(1, -1) * k, 8.2 * k, Color("#b54f43"))
			ci.draw_circle(c + Vector2(2, -2) * k, 6.0 * k, Color("#c96a55"))
			ci.draw_circle(c + Vector2(-6, 4) * k, 3.0 * k, C_CREAM)
			ci.draw_line(c + Vector2(-8, 6) * k, c + Vector2(-11, 9) * k, C_CREAM, 2.6 * k, true)
		"hides":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -6) * k, c + Vector2(-2, -9) * k, c + Vector2(0, -5) * k, c + Vector2(2, -9) * k, c + Vector2(9, -6) * k, c + Vector2(7, 4) * k, c + Vector2(9, 8) * k, c + Vector2(0, 6) * k, c + Vector2(-9, 8) * k, c + Vector2(-7, 3) * k]), Color("#b48a5c"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -4) * k, c + Vector2(4, -5) * k, c + Vector2(4, 3) * k, c + Vector2(-4, 4) * k]), Color("#d8b184"))
		"leather":
			ci.draw_rect(Rect2(c + Vector2(-9, -6) * k, Vector2(18, 12) * k), Color("#8a5a3d"), true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -6) * k, c + Vector2(4, -6) * k, c + Vector2(9, 0) * k, c + Vector2(4, 6) * k, c + Vector2(-9, 6) * k]), Color("#a56d49"))
			ci.draw_line(c + Vector2(-6, -3) * k, c + Vector2(3, -3) * k, Color("#d6a679"), 1.2 * k, true)
			ci.draw_arc(c + Vector2(3, 0) * k, 3.2 * k, -1.3, 1.3, 8, Color("#5e3a25"), 1.2 * k, true)
		"research":
			# Колба (совместимость; в HUD очки исследований не показываем).
			ci.draw_line(c + Vector2(-3, -10) * k, c + Vector2(-3, -3) * k, Color("#b6a98d"), 3.0 * k, true)
			ci.draw_circle(c + Vector2(0, 3) * k, 7.4 * k, Color("#b6a98d"))
			ci.draw_circle(c + Vector2(0, 4) * k, 5.2 * k, Color("#c8a35a"))
		_:
			# Универсальный ящик/свёрток для прочих предметов.
			ci.draw_rect(Rect2(c + Vector2(-8.5, -7.5) * k, Vector2(17, 15) * k), Color("#8f6a48"), true)
			ci.draw_rect(Rect2(c + Vector2(-8.5, -7.5) * k, Vector2(17, 3.6) * k), Color("#b98d62"), true)
			ci.draw_line(c + Vector2(-8.5, -7.5) * k, c + Vector2(8.5, 7.5) * k, Color("#5e4430"), 1.8 * k, true)
			ci.draw_line(c + Vector2(8.5, -7.5) * k, c + Vector2(-8.5, 7.5) * k, Color("#5e4430"), 1.8 * k, true)
