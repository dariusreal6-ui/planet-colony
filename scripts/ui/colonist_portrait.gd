extends Control
## Мини-аватар колониста для вкладки «Обзор»: стилизованная голова/плечи, нарисованные
## кодом (без фона и без 3D/картинок). Черты детерминированы по Unit.id (пол/возраст,
## цвет волос/кожи/одежды, роль по приоритетам). Лёгкое покачивание/дыхание и моргание
## раз в ~3–5 секунд. Портрет ничего не пишет в мир.

const SKIN: Array[Color] = [Color("#f2c9a5"), Color("#e6b48b"), Color("#d39a6f"), Color("#b97f58"), Color("#8d5c3e")]
const HAIR: Array[Color] = [Color("#33261f"), Color("#573a25"), Color("#8a5a2e"), Color("#c79a4e"), Color("#d9c7a3"), Color("#6b6b6b")]
const EYES: Array[Color] = [Color("#4a3a2a"), Color("#3f5f7a"), Color("#4f6f4a"), Color("#5b4636")]
const ROLE_CLOTHES: Dictionary = {
	"construction": Color("#3f7f78"),
	"research": Color("#52699a"),
	"mining": Color("#8a6a4a"),
	"plants": Color("#597f52"),
	"crafting": Color("#8a6f3f"),
	"cooking": Color("#8a5f52"),
	"medicine": Color("#5f7f8a"),
}
const DEFAULT_CLOTHES: Array[Color] = [Color("#4a6f7f"), Color("#5f6f8a"), Color("#6f6a7f"), Color("#4f7a6a")]

var unit: Unit = null
var _time: float = 0.0
var _next_blink: float = 3.4
var _blink_until: float = -1.0
var _redraw_acc: float = 0.0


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
	# Аватар — не 60 fps: 12 кадров/с достаточно для покачивания/дыхания, а моргание
	# и смена колониста перерисовываются сразу. Экономит десятки векторных draw-call'ов.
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


func _traits() -> Dictionary:
	var uid: int = unit.id if unit != null else 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = uid * 7919 + 17
	var female: bool = unit != null and unit.gender == "female"
	var age: int = unit.age if unit != null else 25
	var skin: Color = SKIN[rng.randi_range(0, SKIN.size() - 1)]
	var hair: Color = HAIR[rng.randi_range(0, HAIR.size() - 1)]
	if age >= 55:
		hair = Color("#9a9792") if rng.randf() < 0.7 else Color("#6f6c69")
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
		# Пустой слот: деликатный силуэт без фона.
		var dim: Color = Color(0.78, 0.86, 0.84, 0.28)
		_ellipse(Vector2(39, 36), 21, 24, dim)
		_ellipse(Vector2(39, 86), 30, 19, dim)
		return
	var sway: float = sin(_time * 1.35) * 0.9
	var breath: float = sin(_time * 1.7) * 0.8
	# Рисуем в собственной системе 78×110, но вписываем в клип 78×88 целиком:
	# масштаб 0.82 + центрирование по X, лёгкое покачивание/дыхание — внутри рамки.
	# Так голова/плечи не выходят за контейнер и не наезжают на «Здоровье».
	var fit: float = 0.82
	draw_set_transform(Vector2(39.0 * (1.0 - fit) + sway, -1.0 + breath * 0.3), 0.0, Vector2(fit, fit))
	var skin: Color = t["skin"] as Color
	var hair: Color = t["hair"] as Color
	var clothes: Color = t["clothes"] as Color
	var eye: Color = t["eye"] as Color
	var female: bool = bool(t["female"])
	var cx: float = 39.0

	# Задние длинные волосы (если есть).
	if female:
		_ellipse(Vector2(cx, 43), 26.0, 30.0, hair.darkened(0.12))
		_ellipse(Vector2(cx - 24, 58), 7.0, 16.0, hair.darkened(0.08))
		_ellipse(Vector2(cx + 24, 58), 7.0, 16.0, hair.darkened(0.08))

	# Плечи/одежда + воротник.
	_ellipse(Vector2(cx, 88.0 + breath * 0.6), 31.0, 20.0, clothes)
	_ellipse(Vector2(cx, 82.0), 13.0, 7.0, clothes.lightened(0.1))
	# Воротник «V»: светлые треугольники.
	draw_colored_polygon(PackedVector2Array([Vector2(cx - 13, 72), Vector2(cx, 82), Vector2(cx - 4, 86), Vector2(cx - 16, 77)]), clothes.lightened(0.32))
	draw_colored_polygon(PackedVector2Array([Vector2(cx + 13, 72), Vector2(cx, 82), Vector2(cx + 4, 86), Vector2(cx + 16, 77)]), clothes.lightened(0.32))
	draw_circle(Vector2(cx, 84), 2.2, clothes.lightened(0.5))

	# Шея.
	draw_rect(Rect2(cx - 7.5, 56.0, 15.0, 18.0), skin.darkened(0.1))
	_ellipse(Vector2(cx, 70.0), 10.0, 4.5, skin.darkened(0.12))

	# Уши.
	_ellipse(Vector2(cx - 22.0, 40.0), 5.2, 7.0, skin.darkened(0.04))
	_ellipse(Vector2(cx + 22.0, 40.0), 5.2, 7.0, skin.darkened(0.04))
	_ellipse(Vector2(cx - 22.2, 40.5), 2.4, 3.6, skin.darkened(0.16))
	_ellipse(Vector2(cx + 22.2, 40.5), 2.4, 3.6, skin.darkened(0.16))

	# Голова.
	_ellipse(Vector2(cx, 38.0), 22.0, 25.0, skin)
	# Мягкая тень у подбородка/щеки.
	_ellipse(Vector2(cx + 8.0, 48.0), 12.0, 13.0, Color(skin.darkened(0.08), 0.35))
	# Румянец.
	draw_circle(Vector2(cx - 13.0, 47.0), 4.2, Color(0.94, 0.48, 0.42, 0.22))
	draw_circle(Vector2(cx + 13.0, 47.0), 4.2, Color(0.94, 0.48, 0.42, 0.22))

	# Волосы: шапка + чёлка; для длинных — боковые пряди поверх.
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
	# Блик на волосах.
	draw_arc(Vector2(cx, 21.0), 15.0, PI * 1.12, PI * 1.55, 12, Color(1, 1, 1, 0.16), 2.2, true)

	# Брови.
	var brow_y: float = 28.6
	draw_line(Vector2(cx - 15.0, brow_y + 0.8), Vector2(cx - 5.5, brow_y - 1.0), hair.darkened(0.15), 2.3, true)
	draw_line(Vector2(cx + 5.5, brow_y - 1.0), Vector2(cx + 15.0, brow_y + 0.8), hair.darkened(0.15), 2.3, true)

	# Глаза: белки, радужка, зрачок, блик. При моргании — сомкнутые веки.
	var blinking: bool = _blink_until > 0.0 and _time < _blink_until
	for side: float in [-1.0, 1.0]:
		var ec: Vector2 = Vector2(cx + side * 9.3, 37.4)
		if blinking:
			draw_arc(ec + Vector2(0.0, 1.0), 5.6, PI * 1.08, PI * 1.92, 12, hair.darkened(0.05), 2.0, true)
			continue
		_ellipse(ec, 6.0, 5.2, Color("#f7f4ec"))
		_ellipse(ec, 6.0, 5.2, Color(0.1, 0.08, 0.06, 0.18), 20)
		_ellipse(ec, 5.3, 4.6, Color("#f7f4ec"))
		draw_circle(ec + Vector2(0.0, 0.3), 3.2, eye)
		draw_circle(ec + Vector2(0.0, 0.3), 1.7, Color("#161b1e"))
		draw_circle(ec + Vector2(-1.2, -1.1), 1.15, Color(1.0, 1.0, 1.0, 0.95))
		# Верхнее веко.
		draw_arc(ec + Vector2(0.0, -0.6), 5.5, PI * 1.05, PI * 1.95, 12, hair.darkened(0.2), 1.3, true)

	# Очки (у учёных — иногда).
	if bool(t["glasses"]):
		var gc: Color = Color("#2f3a3c")
		for side2: float in [-1.0, 1.0]:
			draw_arc(Vector2(cx + side2 * 9.3, 37.4), 7.6, 0.0, TAU, 22, gc, 1.6, true)
		draw_line(Vector2(cx - 1.7, 37.2), Vector2(cx + 1.7, 37.2), gc, 1.6, true)
		draw_line(Vector2(cx - 17.0, 36.5), Vector2(cx - 22.5, 34.5), gc, 1.4, true)
		draw_line(Vector2(cx + 17.0, 36.5), Vector2(cx + 22.5, 34.5), gc, 1.4, true)

	# Нос.
	draw_line(Vector2(cx - 1.0, 42.5), Vector2(cx - 2.2, 47.5), skin.darkened(0.22), 1.7, true)
	draw_arc(Vector2(cx, 47.6), 3.0, PI * 0.15, PI * 0.85, 10, skin.darkened(0.28), 1.6, true)

	# Рот: улыбка/нейтральный; губы чуть темнее кожи.
	var lip: Color = Color("#9a5a4f") if female else Color("#7a4c3c")
	if bool(t["smile"]):
		draw_arc(Vector2(cx, 53.4), 7.2, PI * 0.17, PI * 0.83, 16, lip, 2.1, true)
		draw_arc(Vector2(cx, 53.6), 5.2, PI * 0.25, PI * 0.75, 12, Color(lip.lightened(0.22), 0.7), 1.2, true)
	else:
		draw_line(Vector2(cx - 6.4, 55.0), Vector2(cx + 6.4, 55.0), lip, 2.1, true)

	# Веснушки.
	if bool(t["freckles"]):
		for i: int in range(5):
			var fx: float = cx - 12.0 + float(i) * 2.4
			draw_circle(Vector2(fx, 45.5 + (0.8 if i % 2 == 0 else 0.0)), 0.8, skin.darkened(0.28))
		for i: int in range(4):
			var fx2: float = cx + 5.5 + float(i) * 2.3
			draw_circle(Vector2(fx2, 45.8 + (0.7 if i % 2 == 0 else 0.0)), 0.8, skin.darkened(0.28))

	# Возраст: лёгкие линии у глаз/лба для старших.
	if int(t["age"]) >= 50:
		draw_line(Vector2(cx - 6, 24.5), Vector2(cx + 5, 24.5), Color(skin.darkened(0.2), 0.5), 1.0, true)
		draw_line(Vector2(cx + 17.5, 40.0), Vector2(cx + 20.0, 42.0), Color(skin.darkened(0.24), 0.6), 1.2, true)
		draw_line(Vector2(cx + 18.0, 44.0), Vector2(cx + 20.2, 45.0), Color(skin.darkened(0.24), 0.45), 1.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Бейдж пола в нижнем правом углу аватара (внутри портрета, не выходит за клип):
	# мальчик — синий значок ♂, девочка — розовый значок ♀.
	var female_badge: bool = unit.gender == "female" or (unit.gender == "" and unit.id % 2 == 0)
	var bc: Vector2 = Vector2(65.5, 73.5)
	var bcol: Color = Color("#e070a8") if female_badge else Color("#4f8fdf")
	draw_circle(bc, 9.6, Color(0.02, 0.05, 0.07, 0.92))
	draw_circle(bc, 8.4, bcol)
	draw_arc(bc, 8.4, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.55), 1.2, true)
	var ink: Color = Color("#fffaf4")
	if female_badge:
		# ♀: кружок сверху и крест снизу.
		draw_arc(bc + Vector2(0.0, -1.6), 3.2, 0.0, TAU, 20, ink, 1.6, true)
		draw_line(bc + Vector2(0.0, 1.6), bc + Vector2(0.0, 5.4), ink, 1.6, true)
		draw_line(bc + Vector2(-2.4, 3.9), bc + Vector2(2.4, 3.9), ink, 1.6, true)
	else:
		# ♂: кружок снизу-слева и стрелка вверх-вправо.
		draw_arc(bc + Vector2(-1.4, 1.4), 3.0, 0.0, TAU, 20, ink, 1.6, true)
		draw_line(bc + Vector2(0.9, -0.9), bc + Vector2(4.8, -4.8), ink, 1.7, true)
		draw_line(bc + Vector2(1.7, -4.8), bc + Vector2(4.8, -4.8), ink, 1.7, true)
		draw_line(bc + Vector2(4.8, -4.8), bc + Vector2(4.8, -1.7), ink, 1.7, true)
