extends Control
## Кодовая иконка ресурса (еда-окорок, золото-монета, колонист-человечек, дерево,
## доски, железо, металлы, уголь, ягоды, мясо, шкуры, кожа, слитки, инструменты).
## Используется в панели ресурсов HUD и окне «Склад». Без внешних картинок.
##
## Статический draw_icon(ci, rid, center, size) можно вызывать из _draw любого Control;
## сам этот Control рисует иконку по полю rid.

const C_CREAM: Color = Color("#d8c7a2")
const C_BROWN: Color = Color("#8a6a45")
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
	# v17: тёмная гравюрная медаль-подложка (железо + латунный ободок), без неона.
	ci.draw_circle(c, 11.4 * k, Color("#14110d"))
	ci.draw_arc(c, 11.1 * k, 0.0, TAU, 28, Color("#6b4a20"), 1.5 * k, true)
	ci.draw_arc(c, 9.8 * k, -2.7, -0.55, 12, Color(Color("#c8a35a"), 0.5), 1.0 * k, true)
	ci.draw_circle(c + Vector2(-4.6, -5.0) * k, 1.2 * k, Color(Color("#8a6a3a"), 0.7))
	match id:
		"food":
			# Окорок: мясо с бликом и косточка.
			ci.draw_line(c + Vector2(-11, 8) * k, c + Vector2(-4, 2) * k, C_CREAM, 3.0 * k, true)
			ci.draw_circle(c + Vector2(-12, 9) * k, 2.6 * k, C_CREAM)
			ci.draw_circle(c + Vector2(-10, 6) * k, 1.9 * k, C_CREAM)
			ci.draw_circle(c + Vector2(2, -1) * k, 8.6 * k, Color("#7e3a2c"))
			ci.draw_circle(c + Vector2(3, -2) * k, 6.6 * k, Color("#a8553c"))
			ci.draw_circle(c + Vector2(5, -4) * k, 2.6 * k, Color("#c9a079"))
			ci.draw_arc(c + Vector2(2, -1) * k, 8.6 * k, -2.4, -0.7, 10, Color("#5e2e24"), 1.3 * k, true)
		"gold", "coins", "coin":
			ci.draw_circle(c + Vector2(0.8, 1.2) * k, 9.4 * k, Color("#6e4f18"))
			ci.draw_circle(c, 9.2 * k, Color("#b08a4a"))
			ci.draw_circle(c, 6.8 * k, Color("#c8a35a"))
			ci.draw_arc(c, 6.8 * k, 0.0, TAU, 20, Color("#8a6a3a"), 1.2 * k, true)
			# Ромб-чеканка.
			var d: PackedVector2Array = PackedVector2Array([c + Vector2(0, -4.2) * k, c + Vector2(4.2, 0) * k, c + Vector2(0, 4.2) * k, c + Vector2(-4.2, 0) * k])
			ci.draw_colored_polygon(d, Color("#d8c7a2"))
			ci.draw_circle(c + Vector2(-3.2, -3.6) * k, 1.4 * k, Color(1, 1, 1, 0.7))
		"colonists", "colonist", "person":
			# v17: фигурка в тёмном капюшоне/плаще, бледное лицо, латунная застёжка.
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9.5, 9.0) * k, c + Vector2(-7.0, 1.0) * k, c + Vector2(-4.6, -5.0) * k, c + Vector2(0, -9.8) * k, c + Vector2(4.6, -5.0) * k, c + Vector2(7.0, 1.0) * k, c + Vector2(9.5, 9.0) * k]), Color("#33261b"))
			ci.draw_circle(c + Vector2(0, -4.5) * k, 4.3 * k, Color("#1c1510"))
			ci.draw_circle(c + Vector2(0, -4.0) * k, 3.1 * k, Color("#c2b08e"))
			ci.draw_arc(c + Vector2(0, -4.8) * k, 4.2 * k, PI * 1.05, PI * 1.95, 10, Color("#8a6a3a"), 1.3 * k, true)
			ci.draw_circle(c + Vector2(-1.2, -4.6) * k, 0.55 * k, Color("#1c1510"))
			ci.draw_circle(c + Vector2(1.2, -4.6) * k, 0.55 * k, Color("#1c1510"))
			ci.draw_line(c + Vector2(-6.2, 7.0) * k, c + Vector2(0, 4.4) * k, Color("#8a6a3a"), 1.5 * k, true)
			ci.draw_line(c + Vector2(6.2, 7.0) * k, c + Vector2(0, 4.4) * k, Color("#8a6a3a"), 1.5 * k, true)
			ci.draw_circle(c + Vector2(0, 5.0) * k, 1.5 * k, Color("#c8a35a"))
		"wood":
			ci.draw_rect(Rect2(c + Vector2(-10, -6) * k, Vector2(18, 12) * k), Color("#6b4a2e"), true)
			ci.draw_circle(c + Vector2(-10, 0) * k, 6.0 * k, Color("#9a7a4f"))
			ci.draw_arc(c + Vector2(-10, 0) * k, 3.8 * k, 0, TAU, 14, Color("#5c3d26"), 1.1 * k, true)
			ci.draw_arc(c + Vector2(-10, 0) * k, 1.6 * k, 0, TAU, 10, Color("#5c3d26"), 1.0 * k, true)
			ci.draw_line(c + Vector2(-2, -3.4) * k, c + Vector2(7, -3.4) * k, Color("#9a7a4f"), 1.2 * k, true)
		"planks":
			ci.draw_line(c + Vector2(-10, 6) * k, c + Vector2(7, -7) * k, Color("#9a7a4f"), 5.0 * k, true)
			ci.draw_line(c + Vector2(-6, 9) * k, c + Vector2(11, -4) * k, Color("#7a5e3c"), 5.0 * k, true)
			ci.draw_line(c + Vector2(-9, 5.4) * k, c + Vector2(7, -7.6) * k, Color("#c8b08a"), 1.1 * k, true)
		"iron":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, 5) * k, c + Vector2(-6, -5) * k, c + Vector2(2, -9) * k, c + Vector2(9, -3) * k, c + Vector2(10, 6) * k, c + Vector2(2, 9) * k]), Color("#6e6a60"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -5) * k, c + Vector2(2, -9) * k, c + Vector2(4, 0) * k, c + Vector2(-2, 3) * k]), Color("#9a9484"))
			ci.draw_line(c + Vector2(2, 0) * k, c + Vector2(9, -3) * k, Color("#3f3a32"), 1.2 * k, true)
		"iron_ingot", "metal", "metals":
			if id == "metal":
				ci.draw_circle(c, 8.2 * k, Color("#7d786e"))
				ci.draw_circle(c, 3.2 * k, Color("#2e2a24"))
				for a: int in range(8):
					var ang: float = TAU * float(a) / 8.0
					ci.draw_line(c + Vector2(cos(ang), sin(ang)) * 6.2 * k, c + Vector2(cos(ang), sin(ang)) * 9.2 * k, Color("#7d786e"), 2.6 * k, true)
			else:
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-10, 5) * k, c + Vector2(-6, -5) * k, c + Vector2(6, -5) * k, c + Vector2(10, 5) * k]), Color("#8f897b"))
				ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-6, -5) * k, c + Vector2(6, -5) * k, c + Vector2(4, -1) * k, c + Vector2(-4, -1) * k]), Color("#c8bfa9"))
				ci.draw_line(c + Vector2(-10, 5) * k, c + Vector2(10, 5) * k, Color("#4a443a"), 1.4 * k, true)
		"coal":
			ci.draw_circle(c + Vector2(-4, 1) * k, 6.0 * k, Color("#1c1a18"))
			ci.draw_circle(c + Vector2(4, 3) * k, 5.2 * k, Color("#2a2724"))
			ci.draw_circle(c + Vector2(2, -4) * k, 4.6 * k, Color("#141312"))
			ci.draw_circle(c + Vector2(-5, -2) * k, 1.5 * k, Color("#5a554c"))
			ci.draw_circle(c + Vector2(4, 0) * k, 1.2 * k, Color("#45413a"))
		"berries":
			ci.draw_circle(c + Vector2(-4, 2) * k, 4.8 * k, Color("#6e4b3f"))
			ci.draw_circle(c + Vector2(4, 2) * k, 4.8 * k, Color("#8f5a4a"))
			ci.draw_circle(c + Vector2(0, -3) * k, 4.8 * k, Color("#9a5a4a"))
			ci.draw_circle(c + Vector2(-5, 0) * k, 1.4 * k, Color("#c9a98a"))
			ci.draw_line(c + Vector2(0, -8) * k, c + Vector2(5, -10) * k, Color("#8a9a5c"), 2.0 * k, true)
			ci.draw_circle(c + Vector2(6, -10) * k, 2.4 * k, Color("#8a9a5c"))
		"meat":
			ci.draw_circle(c + Vector2(1, -1) * k, 8.2 * k, Color("#7e342b"))
			ci.draw_circle(c + Vector2(2, -2) * k, 6.0 * k, Color("#a3523c"))
			ci.draw_circle(c + Vector2(-6, 4) * k, 3.0 * k, C_CREAM)
			ci.draw_line(c + Vector2(-8, 6) * k, c + Vector2(-11, 9) * k, C_CREAM, 2.6 * k, true)
		"hides":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -6) * k, c + Vector2(-2, -9) * k, c + Vector2(0, -5) * k, c + Vector2(2, -9) * k, c + Vector2(9, -6) * k, c + Vector2(7, 4) * k, c + Vector2(9, 8) * k, c + Vector2(0, 6) * k, c + Vector2(-9, 8) * k, c + Vector2(-7, 3) * k]), Color("#8a6a45"))
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -4) * k, c + Vector2(4, -5) * k, c + Vector2(4, 3) * k, c + Vector2(-4, 4) * k]), Color("#b39a6e"))
		"leather":
			ci.draw_rect(Rect2(c + Vector2(-9, -6) * k, Vector2(18, 12) * k), Color("#8a5a3d"), true)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -6) * k, c + Vector2(4, -6) * k, c + Vector2(9, 0) * k, c + Vector2(4, 6) * k, c + Vector2(-9, 6) * k]), Color("#a56d49"))
			ci.draw_line(c + Vector2(-6, -3) * k, c + Vector2(3, -3) * k, Color("#b39a6e"), 1.2 * k, true)
			ci.draw_arc(c + Vector2(3, 0) * k, 3.2 * k, -1.3, 1.3, 8, Color("#5e3a25"), 1.2 * k, true)
		"research":
			# Колба (совместимость; в HUD очки исследований не показываем).
			ci.draw_line(c + Vector2(-3, -10) * k, c + Vector2(-3, -3) * k, Color("#9a8b70"), 3.0 * k, true)
			ci.draw_circle(c + Vector2(0, 3) * k, 7.4 * k, Color("#9a8b70"))
			ci.draw_circle(c + Vector2(0, 4) * k, 5.2 * k, Color("#c8a35a"))
		_:
			# Универсальный ящик/свёрток для прочих предметов.
			ci.draw_rect(Rect2(c + Vector2(-8.5, -7.5) * k, Vector2(17, 15) * k), Color("#8f6a48"), true)
			ci.draw_rect(Rect2(c + Vector2(-8.5, -7.5) * k, Vector2(17, 3.6) * k), Color("#b98d62"), true)
			ci.draw_line(c + Vector2(-8.5, -7.5) * k, c + Vector2(8.5, 7.5) * k, Color("#5e4430"), 1.8 * k, true)
			ci.draw_line(c + Vector2(8.5, -7.5) * k, c + Vector2(-8.5, 7.5) * k, Color("#5e4430"), 1.8 * k, true)
