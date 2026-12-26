extends Control
## Кастомный курсор игры: видимый оверлей поверх всех экранов (CanvasLayer 128),
## следует за мышью и рисует читаемые формы со светлой заливкой и тёмной обводкой:
##   • arrow  — обычная стрелка (меню, панели);
##   • hover  — стрелка с голубым акцентом над кнопками/полями;
##   • aim    — прицел над 3D-видом поселения (ЛКМ — выбор, ПКМ — приказ);
##   • orbit  — круглая стрелка во время СКМ-драга (поворот камеры).
## Ввод не перехватывает (MOUSE_FILTER_IGNORE). Системный курсор скрывается на
## время жизни оверлея и возвращается в _exit_tree; в headless не создаётся.
## Создаётся ColonyView3D._ready() один раз в корне дерева — поэтому курсор виден
## не только в поселении, но и в меню/на карте после первого входа в 3D-вид.

const COL_FILL: Color = Color("fff8ea")
const COL_FILL_HOVER: Color = Color("c9f7ff")
const COL_EDGE: Color = Color("0a1118")
const COL_ACCENT: Color = Color("7de3ff")
const COL_SHADOW: Color = Color(0.01, 0.02, 0.04, 0.42)

## Точки стрелки (hotspot в (0,0)); компактный размер ~17 px по высоте, как
## системный/на карточке — курсор не должен казаться огромным.
const ARROW_PTS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(0.0, 14.6), Vector2(3.7, 11.4), Vector2(6.2, 17.4),
	Vector2(8.8, 16.4), Vector2(6.2, 10.6), Vector2(10.7, 10.6),
]

var _pos: Vector2 = Vector2(-9999.0, -9999.0)
var _mode: String = "arrow"
var _action_mode: String = ""
## Подсказка для orbit-курсора от GameCameraInput: ось и направление последнего
## движения (не крест из 4 стрелок): горизонтальная ↔/←/→ или вертикальная ↕/↑/↓.
var orbit_horizontal: bool = true
var orbit_dir: int = 0
## Позиция из последнего события мыши (обновляет GameCameraInput._input); (-1,-1) —
## ещё не было событий, тогда берём позицию ОС.
var pointer_pos: Vector2 = Vector2(-1.0, -1.0)
## Отладочный/съёмочный override позиции (обычно (-1,-1)); на геймплей не влияет.
var pointer_override: Vector2 = Vector2(-1.0, -1.0)
var _last_drawn_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _last_drawn_mode: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 4096
	add_to_group("game_cursor")
	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	set_process(true)


func _exit_tree() -> void:
	if DisplayServer.get_name() != "headless" and Input.get_mouse_mode() == Input.MOUSE_MODE_HIDDEN:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


## Режим от GameCameraInput: "orbit" во время СКМ-драга, "" — обычный.
func set_action_mode(mode: String) -> void:
	if mode == _action_mode:
		return
	_action_mode = mode
	_last_drawn_mode = ""


## Ось/направление движения при СКМ-драге (вызывает GameCameraInput).
## dir: +1 — вправо/вверх, -1 — влево/вниз, 0 — направление ещё не известно.
func set_orbit_hint(horizontal: bool, dir: int) -> void:
	orbit_horizontal = horizontal
	orbit_dir = 1 if dir > 0 else (-1 if dir < 0 else 0)
	_last_drawn_mode = ""


func _process(_delta: float) -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var mp: Vector2 = pointer_override if pointer_override.x >= 0.0 else (pointer_pos if pointer_pos.x >= 0.0 else vp.get_mouse_position())
	var hovered: Control = vp.gui_get_hovered_control()
	var over_view: bool = false
	var ci: Node = get_tree().get_first_node_in_group("game_camera_input")
	if ci != null and ci.has_method("is_cursor_over_view"):
		over_view = bool(ci.call("is_cursor_over_view"))
	var m: String = "arrow"
	if _action_mode == "orbit":
		m = "orbit|%s|%d" % ["h" if orbit_horizontal else "v", orbit_dir]
	elif over_view:
		m = "aim"
	elif hovered != null:
		if hovered is BaseButton or hovered is LineEdit or hovered.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND:
			m = "hover"
	_pos = mp
	if m != _mode or mp != _last_drawn_pos or m != _last_drawn_mode:
		_mode = m
		_last_drawn_pos = mp
		_last_drawn_mode = m
		queue_redraw()


func _draw() -> void:
	var vr: Rect2 = get_viewport_rect()
	if not vr.has_point(_pos):
		return
	match _mode:
		"orbit|h|0", "orbit|v|0", "orbit|h|1", "orbit|h|-1", "orbit|v|1", "orbit|v|-1":
			_draw_orbit(_pos)
		"aim":
			_draw_aim(_pos)
		"hover":
			_draw_arrow(_pos, true)
		_:
			_draw_arrow(_pos, false)


func _draw_arrow(p: Vector2, hover: bool) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	var sh: PackedVector2Array = PackedVector2Array()
	for q: Vector2 in ARROW_PTS:
		pts.append(p + q)
		sh.append(p + q + Vector2(1.2, 1.6))
	# мягкая тень + светлая заливка + тёмная обводка: читается на тёмном и светлом
	draw_colored_polygon(sh, COL_SHADOW)
	draw_colored_polygon(pts, COL_FILL_HOVER if hover else COL_FILL)
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, COL_EDGE, 2.8, true)
	if hover:
		draw_polyline(closed, COL_ACCENT, 1.25, true)
	else:
		draw_circle(p + Vector2(2.4, 2.7), 1.05, COL_EDGE)


func _draw_aim(p: Vector2) -> void:
	# компактный прицел (~21 px): чуть больше стрелки, но не «огромный»
	draw_circle(p, 10.0, Color(0.02, 0.04, 0.06, 0.20))
	draw_arc(p, 5.0, 0.0, TAU, 24, COL_EDGE, 3.0, true)
	draw_arc(p, 5.0, 0.0, TAU, 24, Color("eefcff"), 1.4, true)
	for i: int in range(4):
		var a: float = TAU * float(i) / 4.0
		var dir: Vector2 = Vector2(cos(a), sin(a))
		draw_line(p + dir * 7.4, p + dir * 10.6, COL_EDGE, 2.8, true)
		draw_line(p + dir * 7.7, p + dir * 10.3, COL_ACCENT, 1.3, true)
	draw_circle(p, 1.9, COL_EDGE)
	draw_circle(p, 1.1, COL_ACCENT)


func _draw_orbit(p: Vector2) -> void:
	# Только ось текущего движения: горизонтальная стрелка при yaw-вращении или
	# вертикальная при наклоне; направление — по движению мыши. Никакого креста
	# из 4 стрелок и большого диска. Нейтрально (до первого движения) — ↔ / ↕.
	var axis: Vector2 = Vector2(1.0, 0.0) if orbit_horizontal else Vector2(0.0, 1.0)
	var half: float = 7.0
	var a: Vector2 = p - axis * half
	var b: Vector2 = p + axis * half
	var head_len: float = 5.2
	var head_w: float = 4.4
	# лёгкая тёмная подложка только под стрелкой (контраст на светлом/тёмном)
	draw_circle(p, 11.0, Color(0.03, 0.07, 0.10, 0.34))
	# тёмная обводка: стержень + наконечник(и)
	draw_line(a, b, COL_EDGE, 4.4, true)
	var heads: Array = []
	if orbit_dir >= 0:
		heads.append(b)
	if orbit_dir <= 0:
		heads.append(a)
	for tip: Vector2 in heads:
		var back: Vector2 = tip - axis * head_len
		for side: float in [-1.0, 1.0]:
			var wing: Vector2 = back + Vector2(-axis.y, axis.x) * head_w * side
			draw_line(tip, wing, COL_EDGE, 4.2, true)
	# голубой акцент поверх
	draw_line(a, b, COL_ACCENT, 2.1, true)
	for tip2: Vector2 in heads:
		var back2: Vector2 = tip2 - axis * head_len
		for side2: float in [-1.0, 1.0]:
			var wing2: Vector2 = back2 + Vector2(-axis.y, axis.x) * head_w * side2
			draw_line(tip2, wing2, COL_ACCENT, 2.2, true)
