extends Control
## Мини-аватар колониста для карточек мастера и HUD: тёмно-фэнтезийный гравированный
## камео-портрет (арочная рамка из латуни, приглушённая сепия, штриховка тушью).
## Черты детерминированы по Unit.id (пол/возраст, цвет волос/кожи/одежды, роль по
## приоритетам). Лёгкое покачивание/дыхание и моргание раз в ~3–5 секунд.
## Портрет ничего не пишет в мир; API (set_unit, _traits, _process) сохранён.

const SKIN: Array[Color] = [Color("#d8b68f"), Color("#c7a079"), Color("#b08963"), Color("#936c4d"), Color("#71523a")]
const HAIR: Array[Color] = [Color("#2b211b"), Color("#4a3323"), Color("#6b4a2a"), Color("#8f6b3e"), Color("#b9a98a"), Color("#6a6a66")]
const EYES: Array[Color] = [Color("#3e2f22"), Color("#46584a"), Color("#4a5560"), Color("#5a4230")]
const ROLE_CLOTHES: Dictionary = {
	"construction": Color("#4d5838"),
	"research": Color("#414b56"),
	"mining": Color("#6f5332"),
	"plants": Color("#4a5c3c"),
	"crafting": Color("#776035"),
	"cooking": Color("#6b3d33"),
	"medicine": Color("#4d5a56"),
}
const DEFAULT_CLOTHES: Array[Color] = [Color("#463a2d"), Color("#3f4a43"), Color("#50412f"), Color("#403a4a")]

const INK: Color = Color("#120d09")
const BRASS: Color = Color("#c8a35a")
const BRASS_HOT: Color = Color("#e3c37a")
## Масштаб фигуры внутри арочной камеи (78×88): с запасом ~2 px до обода и без
## выхода плеч/волос за нижнюю и верхнюю дугу. Рамка-обод рисуется поверх.
const PORTRAIT_FIT: float = 0.76

var unit: Unit = null
var _time: float = 0.0
var _next_blink: float = 3.4
var _blink_until: float = -1.0
var _redraw_acc: float = 0.0


func _init() -> void:
	# Жёсткая обрезка по прямоугольнику портрета: ни волосы, ни плечи, ни печать
	# не выходят за 78×88 даже при масштабировании в карточках/HUD.
	clip_contents = true
	custom_minimum_size = Vector2(78, 88)


func _ready() -> void:
	custom_minimum_size = Vector2(78, 88)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	resized.connect(queue_redraw)


func set_unit(u: Unit) -> void:
	if unit == u:
		return
	unit = u
	_time = 0.0
	_next_blink = 3.0 + fmod(float((u.id if u != null else 1) * 37) * 0.013, 2.0)
	_blink_until = -1.0
	queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	var needs_redraw: bool = false
	if _time >= _next_blink and _blink_until < 0.0:
		_blink_until = _time + 0.12
		_next_blink = _time + 3.1 + fmod(float((unit.id if unit != null else 1) * 13) * 0.071, 1.9)
		needs_redraw = true
	elif _blink_until > 0.0 and _time >= _blink_until:
		_blink_until = -1.0
		needs_redraw = true
	# Аватар — не 60 fps: 12 кадров/с достаточно для покачивания/дыхания.
	_redraw_acc += delta
	if needs_redraw or _redraw_acc >= 0.083:
		_redraw_acc = 0.0
		queue_redraw()


func _ellipse(c: Vector2, rx: float, ry: float, color: Color, segments: int = 28) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(segments):
		var a: float = TAU * float(i) / float(segments)
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, color)


## Тушь-обводка: чуть большая тёмная фигура под основной заливкой.
func _ink_ellipse(c: Vector2, rx: float, ry: float, grow: float = 1.4) -> void:
	_ellipse(c, rx + grow, ry + grow, INK)


func _arch_points(cx: float, top_y: float, w: float, h: float) -> PackedVector2Array:
	var r: float = w * 0.5
	var pts: PackedVector2Array = PackedVector2Array()
	pts.append(Vector2(cx - r, top_y + h))
	pts.append(Vector2(cx - r, top_y + r))
	for i: int in range(1, 15):
		var ang: float = PI + PI * float(i) / 14.0
		pts.append(Vector2(cx + cos(ang) * r, top_y + r + sin(ang) * r))
	pts.append(Vector2(cx + r, top_y + r))
	pts.append(Vector2(cx + r, top_y + h))
	return pts


## Арочная «камея» позади портрета: тёмное дерево, латунный обод, лучи-гравировка.
func _draw_cameo(empty: bool = false) -> void:
	var pts: PackedVector2Array = _arch_points(39.0, 3.0, 70.0, 82.0)
	draw_colored_polygon(pts, Color("#17110c") if not empty else Color("#14100c"))
	# Тёплый отсвет сверху (как от свечи) — несколько полупрозрачных эллипсов.
	_ellipse(Vector2(39.0, 28.0), 27.0, 22.0, Color(0.45, 0.33, 0.19, 0.13))
	_ellipse(Vector2(39.0, 40.0), 17.0, 20.0, Color(0.62, 0.47, 0.28, 0.08))
	# Гравированные лучи за головой.
	for i: int in range(15):
		var ang: float = -PI + PI * float(i) / 14.0
		var dir: Vector2 = Vector2(cos(ang), sin(ang))
		draw_line(Vector2(39.0, 45.0) + dir * 25.0, Vector2(39.0, 45.0) + dir * 35.0, Color(BRASS, 0.12), 1.0, true)
	# Двойной латунный обод.
	_draw_cameo_rim(pts, 1.0)


## Обод камеи рисуется ПОВЕРХ портрета: даже антиалиасинговая кромка фигуры/волос
## не выходит визуально за золотую рамку. Кронштейн — часть «кадра» аватара.
func _draw_cameo_rim(pts: PackedVector2Array, alpha_mul: float = 1.0) -> void:
	var rim: PackedVector2Array = pts.duplicate()
	rim.append(rim[0])
	draw_polyline(rim, Color(BRASS, 0.86 * alpha_mul), 1.9, true)
	var inner: PackedVector2Array = _arch_points(39.0, 5.0, 66.0, 78.0)
	inner.append(inner[0])
	draw_polyline(inner, Color(BRASS, 0.36 * alpha_mul), 1.0, true)
	# Заклёпки на ободе.
	for p: Vector2 in [Vector2(6.5, 40.0), Vector2(71.5, 40.0), Vector2(39.0, 3.4)]:
		draw_circle(p, 1.8, Color(BRASS_HOT, 0.9 * alpha_mul))
		draw_circle(p + Vector2(-0.5, -0.5), 0.7, Color(1.0, 0.95, 0.8, 0.7 * alpha_mul))


func _traits() -> Dictionary:
	var uid: int = unit.id if unit != null else 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 7919 + 17
	var female: bool = unit != null and unit.gender == "female"
	var age: int = unit.age if unit != null else 25
	var skin: Color = SKIN[rng.randi_range(0, SKIN.size() - 1)]
	var hair: Color = HAIR[rng.randi_range(0, HAIR.size() - 1)]
	if age >= 55:
		hair = Color("#9a9488") if rng.randf() < 0.7 else Color("#74706a")
	elif age > 0 and age <= 19:
		hair = HAIR[rng.randi_range(0, 3)]
	var clothes: Color = DEFAULT_CLOTHES[uid % DEFAULT_CLOTHES.size()]
	var role: String = ""
	var best: int = 0
	if unit != null:
		for wt: Variant in unit.priorities.keys():
			var v: int = int(unit.priorities[wt])
			if v > best:
				best = v
				role = String(wt)
	if ROLE_CLOTHES.has(role):
		clothes = ROLE_CLOTHES[role] as Color
	var eye: Color = EYES[rng.randi_range(0, EYES.size() - 1)]
	return {
		"female": female or uid % 5 == 0, "age": age, "skin": skin, "hair": hair,
		"clothes": clothes, "eye": eye, "glasses": role == "research" and rng.randf() < 0.65,
		"freckles": rng.randf() < 0.35, "smile": rng.randf() < 0.7,
	}


func _draw() -> void:
	var t: Dictionary = _traits()
	if unit == null:
		_draw_cameo(true)
		# Пустой слот: деликатный силуэт в камее — тем же вписанным масштабом,
		# чтобы плечи не выползали за нижнюю дугу рамки.
		draw_set_transform(Vector2(39.0 * (1.0 - PORTRAIT_FIT), -1.0), 0.0, Vector2(PORTRAIT_FIT, PORTRAIT_FIT))
		var dim: Color = Color(0.74, 0.63, 0.44, 0.30)
		_ellipse(Vector2(39, 37), 17, 20, dim)
		_ellipse(Vector2(39, 82), 26, 17, dim)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_draw_cameo_rim(_arch_points(39.0, 3.0, 70.0, 82.0))
		return
	_draw_cameo(false)
	var sway: float = sin(_time * 1.35) * 0.7
	var breath: float = sin(_time * 1.7) * 0.8
	# Рисуем в собственной системе 78×110, но вписываем в клип 78×88 и в арку-камею
	# с запасом: фигура, волосы и плечи не выходят за латунный обод.
	var fit: float = PORTRAIT_FIT
	draw_set_transform(Vector2(39.0 * (1.0 - fit) + sway, -1.0 + breath * 0.3), 0.0, Vector2(fit, fit))
	var skin: Color = t["skin"] as Color
	var hair: Color = t["hair"] as Color
	var clothes: Color = t["clothes"] as Color
	var eye: Color = t["eye"] as Color
	var female: bool = bool(t["female"])
	var cx: float = 39.0
	var ink: Color = INK

	# Задние длинные волосы (если есть) — с тушью.
	if female:
		_ink_ellipse(Vector2(cx, 43), 26.0, 30.0, 1.3)
		_ellipse(Vector2(cx, 43), 26.0, 30.0, hair.darkened(0.14))
		_ellipse(Vector2(cx - 24, 58), 7.0, 16.0, hair.darkened(0.08))
		_ellipse(Vector2(cx + 24, 58), 7.0, 16.0, hair.darkened(0.08))

	# Плечи/одежда + воротник.
	_ink_ellipse(Vector2(cx, 88.0 + breath * 0.6), 31.0, 20.0, 1.4)
	_ellipse(Vector2(cx, 88.0 + breath * 0.6), 31.0, 20.0, clothes)
	_ellipse(Vector2(cx, 82.0), 13.0, 7.0, clothes.lightened(0.08))
	# Воротник «V»: приглушённая ткань + латунная окантовка.
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 13, 72), Vector2(cx, 82), Vector2(cx - 4, 86), Vector2(cx - 16, 77)]), clothes.lightened(0.24))
	draw_colored_polygon(PackedVector2Array([Vector2(cx + 13, 72), Vector2(cx, 82), Vector2(cx + 4, 86), Vector2(cx + 16, 77)]), clothes.lightened(0.24))
	draw_polyline(PackedVector2Array([Vector2(cx - 13, 72), Vector2(cx, 82), Vector2(cx + 13, 72)]), Color(BRASS, 0.72), 1.2, true)
	# Латунная застёжка-пуговица.
	draw_circle(Vector2(cx, 84), 2.7, ink)
	draw_circle(Vector2(cx, 84), 2.0, BRASS)
	draw_circle(Vector2(cx - 0.6, 83.4), 0.7, Color(1.0, 0.94, 0.78, 0.8))

	# Шея.
	draw_rect(Rect2(cx - 9.0, 55.0, 18.0, 19.0), ink)
	draw_rect(Rect2(cx - 7.5, 56.0, 15.0, 18.0), skin.darkened(0.14))
	_ellipse(Vector2(cx, 70.0), 10.0, 4.5, skin.darkened(0.22))
	# Штриховка тени под подбородком.
	for i: int in range(4):
		draw_line(Vector2(cx - 6.0 + float(i) * 3.0, 67.0 + float(i) * 0.8), Vector2(cx - 3.0 + float(i) * 3.0, 70.0 + float(i) * 0.6), Color(ink, 0.35), 1.0, true)

	# Уши.
	_ink_ellipse(Vector2(cx - 22.0, 40.0), 5.2, 7.0, 1.2)
	_ink_ellipse(Vector2(cx + 22.0, 40.0), 5.2, 7.0, 1.2)
	_ellipse(Vector2(cx - 22.0, 40.0), 5.2, 7.0, skin.darkened(0.08))
	_ellipse(Vector2(cx + 22.0, 40.0), 5.2, 7.0, skin.darkened(0.08))
	_ellipse(Vector2(cx - 22.2, 40.5), 2.4, 3.6, skin.darkened(0.24))
	_ellipse(Vector2(cx + 22.2, 40.5), 2.4, 3.6, skin.darkened(0.24))

	# Голова (с тушью и мягкой светотенью).
	_ink_ellipse(Vector2(cx, 38.0), 22.0, 25.0, 1.5)
	_ellipse(Vector2(cx, 38.0), 22.0, 25.0, skin)
	_ellipse(Vector2(cx + 8.0, 48.0), 12.0, 13.0, Color(skin.darkened(0.12), 0.42))
	# Тёплый блик слева (свеча).
	_ellipse(Vector2(cx - 10.0, 32.0), 8.0, 11.0, Color(1.0, 0.9, 0.72, 0.10))
	# Штриховка на теневой щеке.
	for i: int in range(5):
		draw_line(Vector2(cx + 12.0 - float(i) * 1.5, 42.0 + float(i) * 2.4), Vector2(cx + 18.0 - float(i) * 1.5, 46.0 + float(i) * 2.4), Color(ink, 0.22), 0.9, true)
	# Румянец (приглушённый).
	draw_circle(Vector2(cx - 13.0, 47.0), 4.2, Color(0.72, 0.36, 0.28, 0.16))
	draw_circle(Vector2(cx + 13.0, 47.0), 4.2, Color(0.72, 0.36, 0.28, 0.16))

	# Волосы: шапка + чёлка; для длинных — боковые пряди поверх.
	_ink_ellipse(Vector2(cx, 22.0), 23.0, 15.0, 1.4)
	_ellipse(Vector2(cx, 22.0), 23.0, 15.0, hair)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx - 23, 28), Vector2(cx - 17, 14), Vector2(cx - 4, 15), Vector2(cx - 11, 30), Vector2(cx - 17, 33),
	]), hair)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cx + 23, 28), Vector2(cx + 17, 14), Vector2(cx + 4, 15), Vector2(cx + 11, 30), Vector2(cx + 17, 33),
	]), hair)
	if female:
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 23, 28), Vector2(cx - 27, 47), Vector2(cx - 22, 57), Vector2(cx - 18, 44), Vector2(cx - 18, 32),
		]), hair)
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx + 23, 28), Vector2(cx + 27, 47), Vector2(cx + 22, 57), Vector2(cx + 18, 44), Vector2(cx + 18, 32),
		]), hair)
	else:
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 22, 26), Vector2(cx - 21, 33), Vector2(cx - 17, 31), Vector2(cx - 18, 22),
		]), hair.darkened(0.08))
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx + 22, 26), Vector2(cx + 21, 33), Vector2(cx + 17, 31), Vector2(cx + 18, 22),
		]), hair.darkened(0.08))
	# Штрихи-пряди и блик.
	for i: int in range(5):
		draw_line(Vector2(cx - 14.0 + float(i) * 6.5, 12.0 + float(i % 2) * 1.5), Vector2(cx - 17.0 + float(i) * 6.5, 23.0), Color(hair.lightened(0.22), 0.35), 1.0, true)
	draw_arc(Vector2(cx, 21.0), 15.0, PI * 1.12, PI * 1.55, 12, Color(1.0, 0.92, 0.76, 0.20), 2.0, true)

	# Брови — тушью, чуть суровее.
	draw_line(Vector2(cx - 15.0, 28.6), Vector2(cx - 5.5, 27.6), hair.darkened(0.3), 2.5, true)
	draw_line(Vector2(cx + 5.5, 27.6), Vector2(cx + 15.0, 28.6), hair.darkened(0.3), 2.5, true)

	# Глаза: приглушённые белки, радужка, зрачок, блик; при моргании — сомкнутые веки.
	var blinking: bool = _blink_until > 0.0 and _time < _blink_until
	for side: float in [-1.0, 1.0]:
		var ec: Vector2 = Vector2(cx + side * 9.3, 37.4)
		if blinking:
			draw_arc(ec + Vector2(0.0, 1.0), 5.6, PI * 1.08, PI * 1.92, 12, hair.darkened(0.05), 2.0, true)
			continue
		_ellipse(ec, 6.2, 5.4, Color(ink, 0.85), 20)
		_ellipse(ec, 5.4, 4.7, Color("#d9cbb0"))
		_ellipse(ec + Vector2(0.0, -0.5), 4.6, 3.7, Color(0.08, 0.06, 0.04, 0.30), 20)
		draw_circle(ec + Vector2(0.0, 0.3), 3.1, eye)
		draw_circle(ec + Vector2(0.0, 0.3), 1.7, Color("#120e0b"))
		draw_circle(ec + Vector2(-1.1, -1.0), 0.95, Color(1.0, 0.94, 0.82, 0.9))
		# Верхнее веко тушью.
		draw_arc(ec + Vector2(0.0, -0.6), 5.6, PI * 1.05, PI * 1.95, 12, ink, 1.5, true)
		# Тушь под глазом.
		draw_arc(ec + Vector2(0.0, 1.4), 5.0, PI * 0.10, PI * 0.90, 10, Color(ink, 0.35), 1.0, true)

	# Очки (у учёных — иногда): латунная оправа.
	if bool(t["glasses"]):
		var gc: Color = Color("#2a2118")
		var gh: Color = Color(BRASS, 0.75)
		for side2: float in [-1.0, 1.0]:
			draw_arc(Vector2(cx + side2 * 9.3, 37.4), 7.8, 0.0, TAU, 22, gc, 2.1, true)
			draw_arc(Vector2(cx + side2 * 9.3, 37.4), 7.8, 0.0, TAU, 22, gh, 1.0, true)
		draw_line(Vector2(cx - 1.7, 37.2), Vector2(cx + 1.7, 37.2), gh, 1.4, true)
		draw_line(Vector2(cx - 17.0, 36.5), Vector2(cx - 22.5, 34.5), gh, 1.3, true)
		draw_line(Vector2(cx + 17.0, 36.5), Vector2(cx + 22.5, 34.5), gh, 1.3, true)

	# Нос (тень и контур).
	draw_line(Vector2(cx - 1.0, 42.5), Vector2(cx - 2.2, 47.5), skin.darkened(0.34), 1.8, true)
	draw_arc(Vector2(cx, 47.6), 3.0, PI * 0.15, PI * 0.85, 10, skin.darkened(0.4), 1.6, true)
	draw_line(Vector2(cx + 1.4, 43.0), Vector2(cx + 2.0, 46.6), Color(skin.lightened(0.2), 0.4), 1.0, true)

	# Рот: улыбка/нейтральный; приглушённые губы.
	var lip: Color = Color("#8a5348") if female else Color("#704438")
	if bool(t["smile"]):
		draw_arc(Vector2(cx, 53.4), 7.2, PI * 0.17, PI * 0.83, 16, lip, 2.2, true)
		draw_arc(Vector2(cx, 53.6), 5.2, PI * 0.25, PI * 0.75, 12, Color(lip.lightened(0.26), 0.65), 1.1, true)
	else:
		draw_line(Vector2(cx - 6.4, 55.0), Vector2(cx + 6.4, 55.0), lip, 2.2, true)

	# Веснушки.
	if bool(t["freckles"]):
		for i: int in range(5):
			var fx: float = cx - 12.0 + float(i) * 2.4
			draw_circle(Vector2(fx, 45.5 + (0.8 if i % 2 == 0 else 0.0)), 0.8, skin.darkened(0.32))
		for i: int in range(4):
			var fx2: float = cx + 5.5 + float(i) * 2.3
			draw_circle(Vector2(fx2, 45.8 + (0.7 if i % 2 == 0 else 0.0)), 0.8, skin.darkened(0.32))

	# Возраст: лёгкие линии у глаз/лба для старших.
	if int(t["age"]) >= 50:
		draw_line(Vector2(cx - 6, 24.5), Vector2(cx + 5, 24.5), Color(skin.darkened(0.28), 0.5), 1.0, true)
		draw_line(Vector2(cx + 17.5, 40.0), Vector2(cx + 20.0, 42.0), Color(skin.darkened(0.32), 0.6), 1.2, true)
		draw_line(Vector2(cx + 18.0, 44.0), Vector2(cx + 20.2, 45.0), Color(skin.darkened(0.32), 0.45), 1.0, true)
	# Шрам-черта у бывалого (детерминированно у каждого 7-го) — без магии.
	if unit.id % 7 == 3:
		draw_line(Vector2(cx + 13.0, 43.0), Vector2(cx + 16.0, 49.0), Color(0.5, 0.28, 0.22, 0.55), 1.2, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Обод камеи поверх фигуры: рамка всегда целая, волосы/плечи её не перекрывают.
	_draw_cameo_rim(_arch_points(39.0, 3.0, 70.0, 82.0))

	# Восковая печать пола — ВНУТРИ рамки-камеи (не выходит за латунный обод).
	var female_badge: bool = unit.gender == "female" or (unit.gender == "" and unit.id % 2 == 0)
	var bc: Vector2 = Vector2(62.0, 71.5)
	var seal: Color = Color("#7a2a21") if female_badge else Color("#3a3022")
	draw_circle(bc, 9.0, Color(0.04, 0.03, 0.02, 0.95))
	draw_circle(bc, 7.9, seal)
	draw_arc(bc, 7.9, 0.0, TAU, 24, Color(BRASS_HOT, 0.88), 1.4, true)
	draw_arc(bc, 5.4, 0.0, TAU, 20, Color(BRASS, 0.35), 0.9, true)
	var ink_glyph: Color = Color("#f2e4c4")
	if female_badge:
		draw_arc(bc + Vector2(0.0, -1.4), 2.6, 0.0, TAU, 20, ink_glyph, 1.4, true)
		draw_line(bc + Vector2(0.0, 1.2), bc + Vector2(0.0, 4.4), ink_glyph, 1.4, true)
		draw_line(bc + Vector2(-1.9, 3.2), bc + Vector2(1.9, 3.2), ink_glyph, 1.4, true)
	else:
		draw_arc(bc + Vector2(-1.2, 1.2), 2.5, 0.0, TAU, 20, ink_glyph, 1.4, true)
		draw_line(bc + Vector2(0.8, -0.8), bc + Vector2(3.9, -3.9), ink_glyph, 1.5, true)
		draw_line(bc + Vector2(1.4, -3.9), bc + Vector2(3.9, -3.9), ink_glyph, 1.5, true)
		draw_line(bc + Vector2(3.9, -3.9), bc + Vector2(3.9, -1.4), ink_glyph, 1.5, true)
