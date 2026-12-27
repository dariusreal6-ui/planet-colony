extends Control
## Простая программная векторная иконка здания для окна строительства:
## домик / росток / молоток / колба / кирка / хижина / печь / игла / котелок в спокойной плитке.
## Без картинок-эмодзи.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var kind: String = "house"
## false — рисовать только саму иконку без плитки-фона (для крупного портрета в карточке здания).
var show_tile: bool = true


func _ready() -> void:
	custom_minimum_size = Vector2(maxf(54.0, custom_minimum_size.x), maxf(54.0, custom_minimum_size.y))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	draw.connect(_paint)
	resized.connect(queue_redraw)


func _paint() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	if show_tile:
		var tile: StyleBoxFlat = StyleBoxFlat.new()
		tile.bg_color = Color(1.0, 1.0, 1.0, 0.035)
		tile.border_color = Color(1.0, 1.0, 1.0, 0.07)
		tile.set_border_width_all(1)
		tile.set_corner_radius_all(12)
		draw_style_box(tile, r)
	var s: float = minf(size.x, size.y)
	var o: Vector2 = (size - Vector2(s, s)) * 0.5
	var k: float = s / 54.0
	var col: Color = Color("#a9e2d5")
	match kind:
		"house":
			_lines(o, k, col, [[Vector2(8, 25), Vector2(27, 8), Vector2(46, 25)], [Vector2(13, 23), Vector2(13, 44), Vector2(41, 44), Vector2(41, 23)]], 2.4)
			draw_rect(Rect2(o + Vector2(24, 32) * k, Vector2(6, 12) * k), col)
			draw_line(o + Vector2(34, 14) * k, o + Vector2(34, 8) * k, col, 2.4, true)
			draw_line(o + Vector2(34, 8) * k, o + Vector2(40, 8) * k, col, 2.4, true)
		"farm":
			col = Color("#93d8a9")
			draw_line(o + Vector2(27, 45) * k, o + Vector2(27, 20) * k, col, 2.4, true)
			_lines(o, k, col, [[Vector2(27, 31), Vector2(17, 29), Vector2(9, 21), Vector2(20, 22), Vector2(27, 28)], [Vector2(27, 25), Vector2(37, 22), Vector2(45, 13), Vector2(34, 15), Vector2(27, 22)]], 2.2)
			draw_line(o + Vector2(12, 45) * k, o + Vector2(42, 45) * k, Color(col, 0.55), 2.0, true)
		"workshop":
			col = Color("#e2d3a8")
			draw_line(o + Vector2(14, 43) * k, o + Vector2(32, 23) * k, col, 3.4, true)
			draw_line(o + Vector2(29, 14) * k, o + Vector2(42, 26) * k, col, 6.0, true)
			draw_line(o + Vector2(26, 11) * k, o + Vector2(31, 16) * k, col, 2.4, true)
			draw_line(o + Vector2(12, 14) * k, o + Vector2(19, 14) * k, Color(col, 0.55), 2.0, true)
			draw_line(o + Vector2(12, 14) * k, o + Vector2(12, 20) * k, Color(col, 0.55), 2.0, true)
		"research_center":
			col = Color("#9fd0e8")
			_lines(o, k, col, [[Vector2(21, 8), Vector2(33, 8)], [Vector2(23, 8), Vector2(23, 21), Vector2(11, 44), Vector2(43, 44), Vector2(31, 21), Vector2(31, 8)]], 2.4)
			draw_line(o + Vector2(17, 35) * k, o + Vector2(37, 35) * k, col, 2.0, true)
			draw_circle(o + Vector2(25, 39) * k, 2.2 * k, col)
			draw_circle(o + Vector2(32, 38) * k, 1.6 * k, col)
			draw_circle(o + Vector2(38, 29) * k, 1.7 * k, Color(col, 0.75))
		"mine":
			col = Color("#d8bf9a")
			_lines(o, k, col, [[Vector2(9, 21), Vector2(17, 12), Vector2(28, 8), Vector2(39, 10), Vector2(46, 17)]], 5.0)
			draw_line(o + Vector2(17, 44) * k, o + Vector2(37, 22) * k, col, 3.2, true)
			draw_circle(o + Vector2(13, 41) * k, 3.0 * k, col)
		"hunter_hut":
			col = Color("#e7c28f")
			# Охотничья хижина: двускатная крыша, сруб, дверь и рога над коньком.
			_lines(o, k, col, [[Vector2(9, 26), Vector2(27, 10), Vector2(45, 26)], [Vector2(14, 25), Vector2(14, 44), Vector2(40, 44), Vector2(40, 25)]], 2.4)
			draw_rect(Rect2(o + Vector2(24, 33) * k, Vector2(7, 11) * k), col)
			_lines(o, k, Color("#f2deb5"), [[Vector2(19, 8), Vector2(25, 11), Vector2(27, 17), Vector2(29, 11), Vector2(35, 8)]], 1.9)
			draw_circle(o + Vector2(27, 15) * k, 1.5 * k, Color("#f2deb5"))
		"smelter":
			col = Color("#f0a35e")
			# Плавильня: печь-домна с трубой, огонь в топке и искры.
			_lines(o, k, col, [[Vector2(31, 14), Vector2(31, 8), Vector2(40, 8), Vector2(40, 22)],
				[Vector2(27, 20), Vector2(22, 28), Vector2(22, 44), Vector2(44, 44), Vector2(44, 28), Vector2(39, 20)]], 2.4)
			draw_line(o + Vector2(27, 20) * k, o + Vector2(39, 20) * k, col, 2.4, true)
			draw_colored_polygon(PackedVector2Array([o + Vector2(33, 27) * k, o + Vector2(38, 34) * k, o + Vector2(37, 39) * k,
				o + Vector2(33, 41) * k, o + Vector2(29, 39) * k, o + Vector2(28, 35) * k, o + Vector2(31, 31) * k]), Color("#f6c453"))
			draw_colored_polygon(PackedVector2Array([o + Vector2(33, 33) * k, o + Vector2(35, 37) * k, o + Vector2(33, 40) * k, o + Vector2(31, 37) * k]), Color("#ffe6a0"))
			draw_circle(o + Vector2(25, 13) * k, 1.5 * k, Color(col, 0.7))
			draw_circle(o + Vector2(46, 11) * k, 1.2 * k, Color(col, 0.55))
		"tailor":
			col = Color("#d9b089")
			# Кожевенная мастерская: шкура, игла с ниткой и стежки.
			draw_colored_polygon(PackedVector2Array([o + Vector2(8, 31) * k, o + Vector2(12, 23) * k, o + Vector2(22, 21) * k,
				o + Vector2(29, 27) * k, o + Vector2(29, 38) * k, o + Vector2(22, 44) * k, o + Vector2(12, 42) * k]), Color("#b97a48"))
			_lines(o, k, Color("#e8c79c"), [[Vector2(13, 30), Vector2(18, 28), Vector2(23, 31)], [Vector2(13, 36), Vector2(18, 34), Vector2(23, 37)]], 1.5)
			draw_line(o + Vector2(27, 41) * k, o + Vector2(45, 12) * k, Color("#f1e4c8"), 2.8, true)
			draw_arc(o + Vector2(43.2, 15.0) * k, 2.0 * k, 0.0, TAU, 12, Color("#f1e4c8"), 1.5, true)
			_lines(o, k, Color("#f1e4c8"), [[Vector2(35, 30), Vector2(32, 36), Vector2(35, 41), Vector2(42, 41)]], 1.5)
		"cookhouse":
			col = Color("#e8d9a8")
			# Поварня: котелок над огнём, крышка и пар.
			_lines(o, k, col, [[Vector2(11, 27), Vector2(14, 39), Vector2(20, 44), Vector2(34, 44), Vector2(40, 39), Vector2(43, 27)]], 2.6)
			draw_line(o + Vector2(9, 27) * k, o + Vector2(45, 27) * k, col, 2.6, true)
			draw_line(o + Vector2(20, 27) * k, o + Vector2(20, 31) * k, Color(col, 0.7), 1.8, true)
			draw_line(o + Vector2(34, 27) * k, o + Vector2(34, 31) * k, Color(col, 0.7), 1.8, true)
			draw_line(o + Vector2(27, 27) * k, o + Vector2(27, 21) * k, col, 2.2, true)
			draw_circle(o + Vector2(27, 20) * k, 2.2 * k, col)
			_lines(o, k, Color("#a9e2d5"), [[Vector2(19, 16), Vector2(17, 12), Vector2(19, 8)], [Vector2(27, 14), Vector2(25, 10), Vector2(27, 6)], [Vector2(35, 16), Vector2(33, 12), Vector2(35, 8)]], 1.6)
			draw_colored_polygon(PackedVector2Array([o + Vector2(27, 46) * k, o + Vector2(31, 49) * k, o + Vector2(27, 50) * k, o + Vector2(23, 49) * k]), Color("#f0a35e"))
		"tavern":
			col = Color("#f2c46d")
			# Таверна: пивная кружка с пеной и ручкой.
			_lines(o, k, col, [[Vector2(15, 22), Vector2(15, 43), Vector2(20, 46), Vector2(35, 46), Vector2(39, 43), Vector2(39, 22)]], 2.6)
			draw_line(o + Vector2(15, 22) * k, o + Vector2(39, 22) * k, col, 2.6, true)
			draw_arc(o + Vector2(41, 32) * k, 7.5 * k, -PI * 0.5, PI * 0.5, 14, col, 2.8, true)
			for bx: float in [17.0, 23.0, 29.0, 35.0]:
				draw_circle(o + Vector2(bx, 19) * k, 4.6 * k, Color("#f7e7c0"))
			draw_circle(o + Vector2(20, 15) * k, 3.2 * k, Color("#f7e7c0"))
			draw_circle(o + Vector2(32, 15) * k, 3.0 * k, Color("#f7e7c0"))
			draw_circle(o + Vector2(26, 31) * k, 1.6 * k, Color(col, 0.6))
			draw_circle(o + Vector2(33, 35) * k, 1.3 * k, Color(col, 0.5))
		"warehouse":
			col = Color("#d9b98b")
			# Склад: амбар с двускатной крышей, воротами и ящиком.
			_lines(o, k, col, [[Vector2(6, 23), Vector2(27, 9), Vector2(48, 23)], [Vector2(10, 23), Vector2(10, 45), Vector2(44, 45), Vector2(44, 23)]], 2.4)
			draw_rect(Rect2(o + Vector2(22, 29) * k, Vector2(10, 16) * k), col)
			draw_line(o + Vector2(15, 32) * k, o + Vector2(39, 32) * k, Color(col, 0.55), 1.8, true)
			draw_line(o + Vector2(15, 39) * k, o + Vector2(39, 39) * k, Color(col, 0.55), 1.8, true)
			draw_rect(Rect2(o + Vector2(34, 37) * k, Vector2(9, 8) * k), Color("#f0d5a8"))
		"town_hall":
			col = Color("#f0d5a8")
			# Ратуша: фронтон, колонны, ступени; золотая точка-шпиль.
			_lines(o, k, col, [[Vector2(8, 22), Vector2(27, 8), Vector2(46, 22)], [Vector2(11, 45), Vector2(11, 24), Vector2(43, 24), Vector2(43, 45)]], 2.4)
			for cx: float in [17.0, 27.0, 37.0]:
				draw_line(o + Vector2(cx, 27) * k, o + Vector2(cx, 43) * k, col, 2.6, true)
			draw_line(o + Vector2(7, 45) * k, o + Vector2(47, 45) * k, col, 2.6, true)
			draw_circle(o + Vector2(27, 17) * k, 2.2 * k, Color("#ffe9b0"))
		"exchange":
			col = Color("#f2c14e")
			# Обменный пункт: монета и две встречные стрелки.
			draw_circle(o + Vector2(17, 27) * k, 9.0 * k, col)
			draw_circle(o + Vector2(17, 27) * k, 6.0 * k, Color(col, 0.35))
			draw_arc(o + Vector2(17, 27) * k, 9.0 * k, 0, TAU, 20, col, 2.0 * k, true)
			_lines(o, k, col, [[Vector2(20, 32), Vector2(39, 32)], [Vector2(34, 26), Vector2(40, 32), Vector2(34, 38)]], 2.4)
			_lines(o, k, Color("#bfe4dd"), [[Vector2(38, 17), Vector2(20, 17)], [Vector2(25, 11), Vector2(19, 17), Vector2(25, 23)]], 2.4)
		_:
			draw_circle(o + Vector2(27, 27) * k, 12.0 * k, col)


func _lines(o: Vector2, k: float, col: Color, paths: Array, width: float) -> void:
	for path: Variant in paths:
		var pts: PackedVector2Array = PackedVector2Array()
		for p: Variant in (path as Array):
			pts.append(o + (p as Vector2) * k)
		draw_polyline(pts, col, width, true)
