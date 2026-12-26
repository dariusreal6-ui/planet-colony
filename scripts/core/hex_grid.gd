class_name HexGrid
extends RefCounted
## Этап 4: гексагональная сетка секторов планеты — аксиальные координаты (q, r).
## Оси: q — «восток-запад», r — «юг». Шесть соседей, расстояние по кубическим
## координатам (cube distance). Геометрия — pointy-top (вершина вверх):
##   x = s * sqrt(3) * (q + r / 2),  y = s * 1.5 * r
## где s — радиус описанной окружности (половина высоты гекса).
## Модуль чистый (RefCounted + статические функции): не читает WorldState.

## Шесть направлений соседей в аксиальных координатах (порядок фиксирован).
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]
## Число сторон гекса и шаг угла между вершинами.
const SIDES: int = 6
const CORNER_DEG_STEP: float = 60.0
## Первый угол (градусы): -30 даёт вершины сверху и снизу (pointy-top).
const CORNER_DEG_START: float = -30.0


## Упаковка секторов в прямоугольную таблицу (columns x rows) -> аксиальные координаты.
## Строки с нечётным номером сдвинуты вправо на полгекса (odd-r offset).
static func offset_to_axial(col: int, row: int) -> Vector2i:
	return Vector2i(col - (row - (row & 1)) / 2, row)


## Обратное преобразование: аксиальные координаты -> (col, row) упаковки.
static func axial_to_offset(hex: Vector2i) -> Vector2i:
	return Vector2i(hex.x + (hex.y - (hex.y & 1)) / 2, hex.y)


## Соседи гекса (6 штук, порядок из DIRECTIONS).
static func neighbors(hex: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d: Vector2i in DIRECTIONS:
		out.append(hex + d)
	return out


## Расстояние между гексами в шагах (кубическое расстояние).
static func distance(a: Vector2i, b: Vector2i) -> int:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	return (absi(dq) + absi(dq + dr) + absi(dr)) / 2


## Сосед ли второй гекс первому.
static func is_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return distance(a, b) == 1


## Центр гекса в пикселях для размера s (радиус описанной окружности).
static func to_pixel(hex: Vector2i, s: float) -> Vector2:
	return Vector2(s * sqrt(3.0) * (float(hex.x) + float(hex.y) * 0.5), s * 1.5 * float(hex.y))


## Ближайший гекс к точке в пикселях (с округлением через кубические координаты).
static func from_pixel(pos: Vector2, s: float) -> Vector2i:
	if s <= 0.0:
		return Vector2i.ZERO
	var qf: float = (sqrt(3.0) / 3.0 * pos.x - pos.y / 3.0) / s
	var rf: float = (2.0 / 3.0 * pos.y) / s
	return _cube_round(qf, rf)


## Округление дробных аксиальных координат до ближайшего гекса.
static func _cube_round(qf: float, rf: float) -> Vector2i:
	var xf: float = qf
	var zf: float = rf
	var yf: float = -xf - zf
	var rx: float = round(xf)
	var ry: float = round(yf)
	var rz: float = round(zf)
	var dx: float = absf(rx - xf)
	var dy: float = absf(ry - yf)
	var dz: float = absf(rz - zf)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(int(rx), int(rz))


## Углы гекса (6 вершин) вокруг центра — для отрисовки.
static func polygon(center: Vector2, s: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(SIDES):
		var ang: float = deg_to_rad(CORNER_DEG_START + CORNER_DEG_STEP * float(i))
		pts.append(center + Vector2(cos(ang), sin(ang)) * s)
	return pts


## Ширина и высота гекса для размера s (pointy-top).
static func hex_size_px(s: float) -> Vector2:
	return Vector2(sqrt(3.0) * s, 2.0 * s)


## Габаритный прямоугольник набора гексов (по центрам) при размере s.
static func bounds(hexes: Array[Vector2i], s: float) -> Rect2:
	if hexes.is_empty():
		return Rect2()
	var first: Vector2 = to_pixel(hexes[0], s)
	var lo: Vector2 = first
	var hi: Vector2 = first
	for h: Vector2i in hexes:
		var p: Vector2 = to_pixel(h, s)
		lo.x = minf(lo.x, p.x)
		lo.y = minf(lo.y, p.y)
		hi.x = maxf(hi.x, p.x)
		hi.y = maxf(hi.y, p.y)
	var half: Vector2 = hex_size_px(s) * 0.5
	return Rect2(lo - half, (hi - lo) + half * 2.0)
