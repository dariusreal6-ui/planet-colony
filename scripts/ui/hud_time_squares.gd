extends Control
## Компактные квадраты времени/даты в правой части верхней панели поселения:
##   [пауза/плей] [x1] [x2] [x4] | [календарь: день]
## Пауза — красный квадрат, когда игра на паузе; активная скорость — зелёная.
## Квадрат календаря открывает вкладку календаря. Всё рисуется кодом (без картинок).
## API совместим с TimePanel для GameScreen: setup/refresh/press_pause/press_faster/
## press_slower/press_speed (+ статический speed_text). TimePanel остаётся для карты.

signal calendar_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const CELL: float = 34.0
const GAP: float = 4.0
const DATE_W: float = 54.0
const KINDS: Array[String] = ["pause", "x1", "x2", "x4", "date"]
const SPEEDS: Dictionary = {"x1": 1.0, "x2": 2.0, "x4": 4.0}

var session: GameSession = null
var data: GameData = null
var _rects: Array[Rect2] = []
var _hover: int = -1
var _last_sig: String = ""
var _acc: float = 0.0


func setup(p_session: GameSession, p_data: GameData = null) -> void:
	session = p_session
	data = p_data
	custom_minimum_size = Vector2(210, 36)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Управление временем: пауза [Space], скорости [−]/[=], календарь"
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_layout)
	_layout()
	refresh()


func _layout() -> void:
	_rects.clear()
	var x: float = 0.0
	var h: float = maxf(size.y, 36.0)
	for i: int in range(KINDS.size()):
		var kind: String = KINDS[i]
		var w: float = DATE_W if kind == "date" else CELL
		if kind == "date":
			x += 5.0
		_rects.append(Rect2(x, 0.0, w, h))
		x += w + GAP
	queue_redraw()


func _on_mouse_entered() -> void:
	_update_tooltip()


func _on_mouse_exited() -> void:
	if _hover != -1:
		_hover = -1
		queue_redraw()
	tooltip_text = "Управление временем: пауза [Space], скорости [−]/[=], календарь"


## Экранный центр ячейки (для проверок/подсказок).
func cell_center(kind: String) -> Vector2:
	for i: int in range(KINDS.size()):
		if KINDS[i] == kind and i < _rects.size():
			return get_global_rect().position + _rects[i].get_center()
	return Vector2.ZERO


func _cell_at(pos: Vector2) -> int:
	for i: int in range(_rects.size()):
		if _rects[i].grow(1.0).has_point(pos):
			return i
	return -1


func _process(delta: float) -> void:
	# Состояние темпа/даты меняется редко: проверяем 5 раз/с, а не перерисовываем
	# пять StyleBox'ов и текст каждый кадр. Наведение/нажатия перерисовывают сразу.
	_acc += delta
	if _acc >= 0.2:
		_acc = 0.0
		if is_visible_in_tree():
			refresh()


func refresh() -> void:
	if session == null or session.world == null or data == null:
		queue_redraw()
		return
	var day_index: int = int(session.world.tick / maxi(1, data.ticks_per_day()))
	var sig: String = "%s|%.2f|%d" % [str(session.clock.paused), session.clock.speed, day_index]
	if sig != _last_sig:
		_last_sig = sig
		queue_redraw()


func _update_tooltip() -> void:
	if _hover < 0 or _hover >= KINDS.size() or session == null:
		return
	var clock: GameClock = session.clock
	match KINDS[_hover]:
		"pause":
			tooltip_text = "Продолжить [Space]" if clock.paused else "Пауза [Space]"
		"x1", "x2", "x4":
			tooltip_text = "Скорость %s" % KINDS[_hover]
		"date":
			tooltip_text = "Календарь: день, неделя, сезон, погода — открыть"


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var hit: int = _cell_at(mm.position)
		if hit != _hover:
			_hover = hit
			_update_tooltip()
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var idx: int = _cell_at(mb.position)
			if idx >= 0:
				_activate(KINDS[idx])
				accept_event()


func _activate(kind: String) -> void:
	match kind:
		"pause":
			press_pause()
		"x1", "x2", "x4":
			press_speed(float(SPEEDS[kind]))
		"date":
			calendar_requested.emit()


# ---------------------------------------------------------------- Совместимый API темпа

func press_pause() -> void:
	if session != null:
		session.command_toggle_pause(1)
	refresh()


func press_faster() -> void:
	if session != null:
		session.command_speed_up(1)
	refresh()


func press_slower() -> void:
	if session != null:
		session.command_speed_down(1)
	refresh()


func press_speed(speed: float) -> void:
	if session != null:
		session.command_set_speed(1, speed)
	refresh()


static func speed_text(clock: GameClock) -> String:
	if clock == null:
		return ""
	return "ПАУЗА" if clock.paused else "x%d" % int(round(clock.speed))


# ---------------------------------------------------------------- Отрисовка

func _font() -> Font:
	var f: Font = get_theme_font("font", "Label")
	return f if f != null else ThemeDB.fallback_font


func _draw() -> void:
	if _rects.is_empty():
		_layout()
		return
	var clock: GameClock = session.clock if session != null else null
	var paused: bool = clock.paused if clock != null else false
	var speed: float = clock.speed if clock != null else 1.0
	var font: Font = _font()
	for i: int in range(KINDS.size()):
		var kind: String = KINDS[i]
		var r: Rect2 = _rects[i]
		var hovered: bool = i == _hover
		var bg: Color = Color("#14110d")
		var border: Color = Color(1.0, 1.0, 1.0, 0.08)
		if kind == "pause" and paused:
			bg = HudFx.C_RED
			border = Color("#d98f7a")
		elif kind != "pause" and kind != "date" and not paused and is_equal_approx(speed, float(SPEEDS[kind])):
			bg = Color("#5e6b3f")
			border = Color("#a7b57a")
		elif hovered:
			bg = Color("#2a2219")
			border = Color(HudFx.C_MINT, 0.45)
		if hovered and not (kind == "pause" and paused):
			bg = bg.lightened(0.08)
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		draw_style_box(sb, r)
		var c: Vector2 = r.get_center()
		match kind:
			"pause":
				if paused:
					# Красный квадрат паузы: белый треугольник «продолжить».
					var tri: PackedVector2Array = PackedVector2Array([
						c + Vector2(-3.5, -6.5), c + Vector2(7.0, 0.0), c + Vector2(-3.5, 6.5),
					])
					draw_colored_polygon(tri, Color("#fff7f4"))
				else:
					draw_rect(Rect2(c + Vector2(-5.5, -6.5), Vector2(3.6, 13.0)), Color("#d8ccb4"))
					draw_rect(Rect2(c + Vector2(1.9, -6.5), Vector2(3.6, 13.0)), Color("#d8ccb4"))
			"x1", "x2", "x4":
				var active: bool = not paused and is_equal_approx(speed, float(SPEEDS[kind]))
				var fg: Color = Color("#f4fffa") if active else HudFx.C_DIM
				if hovered and not active:
					fg = HudFx.C_TEXT
				var tw: float = font.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				draw_string(font, Vector2(c.x - tw * 0.5, c.y + 4.5), kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fg)
			"date":
				# Векторная иконка календаря + число дня.
				var icol: Color = HudFx.C_MINT if hovered else Color("#c9bca4")
				var ic: Vector2 = Vector2(r.position.x + 14.0, c.y)
				draw_rect(Rect2(ic + Vector2(-6.0, -5.5), Vector2(12.0, 11.5)), icol, false, 1.4)
				draw_line(ic + Vector2(-6.0, -2.0), ic + Vector2(6.0, -2.0), icol, 1.2)
				draw_line(ic + Vector2(-3.0, -7.0), ic + Vector2(-3.0, -5.0), icol, 1.4)
				draw_line(ic + Vector2(3.0, -7.0), ic + Vector2(3.0, -5.0), icol, 1.4)
				draw_rect(Rect2(ic + Vector2(-2.5, 1.0), Vector2(2.0, 2.0)), icol)
				var day_text: String = "—"
				if session != null and data != null and session.world != null:
					var cal: Dictionary = GameCalendar.info(data, session.world.planet.seed_value if session.world.planet != null else 0, session.world.tick)
					day_text = str(int(cal.get("day", 1)))
				draw_string(font, Vector2(r.position.x + 27.0, c.y + 4.5), day_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HudFx.C_TEXT if hovered else Color("#c9bca4"))
	# Тонкий разделитель между скоростями и календарём.
	if _rects.size() == KINDS.size():
		var dx: float = _rects[4].position.x - 4.5
		draw_line(Vector2(dx, 9.0), Vector2(dx, size.y - 9.0), Color(1.0, 1.0, 1.0, 0.1), 1.0)
