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

## Точки стрелки (hotspot в (0,0)).
const ARROW_PTS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(0.0, 18.2), Vector2(4.6, 14.3), Vector2(7.8, 21.8),
	Vector2(11.0, 20.5), Vector2(7.8, 13.2), Vector2(13.4, 13.2),
]

var _pos: Vector2 = Vector2(-9999.0, -9999.0)
var _mode: String = "arrow"
var _action_mode: String = ""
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
		m = "orbit"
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
		"orbit":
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
		sh.append(p + q + Vector2(1.5, 2.0))
	# мягкая тень + светлая заливка + тёмная обводка: читается на тёмном и светлом
	draw_colored_polygon(sh, COL_SHADOW)
	draw_colored_polygon(pts, COL_FILL_HOVER if hover else COL_FILL)
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, COL_EDGE, 3.4, true)
	if hover:
		draw_polyline(closed, COL_ACCENT, 1.5, true)
	else:
		draw_circle(p + Vector2(3.0, 3.2), 1.35, COL_EDGE)


func _draw_aim(p: Vector2) -> void:
	# лёгкая подложка для контраста на яркой траве и на тёмной воде
	draw_circle(p, 15.0, Color(0.02, 0.04, 0.06, 0.22))
	draw_arc(p, 7.4, 0.0, TAU, 28, COL_EDGE, 4.0, true)
	draw_arc(p, 7.4, 0.0, TAU, 28, Color("eefcff"), 1.8, true)
	for i: int in range(4):
		var a: float = TAU * float(i) / 4.0
		var dir: Vector2 = Vector2(cos(a), sin(a))
		draw_line(p + dir * 11.0, p + dir * 15.6, COL_EDGE, 3.6, true)
		draw_line(p + dir * 11.4, p + dir * 15.2, COL_ACCENT, 1.6, true)
	draw_circle(p, 2.6, COL_EDGE)
	draw_circle(p, 1.5, COL_ACCENT)


func _draw_orbit(p: Vector2) -> void:
	# тёмный диск-подложка + круговая стрелка
	draw_circle(p, 15.0, Color(0.03, 0.07, 0.11, 0.62))
	draw_arc(p, 12.2, 0.0, TAU, 28, Color(0.55, 0.9, 1.0, 0.28), 1.2, true)
	var a0: float = -2.35
	var a1: float = 0.55
	draw_arc(p, 8.6, a0, a1, 26, COL_EDGE, 5.2, true)
	draw_arc(p, 8.6, a0, a1, 26, COL_ACCENT, 2.7, true)
	# наконечник стрелки у конца дуги
	var base: Vector2 = p + Vector2(cos(a1), sin(a1)) * 8.6
	var dir: Vector2 = Vector2(cos(a1), sin(a1))
	var tan: Vector2 = Vector2(-sin(a1), cos(a1))
	var tip: Vector2 = base + tan * 7.4
	var head: PackedVector2Array = PackedVector2Array([base + dir * 4.2, tip, base - dir * 4.2])
	var head_sh: PackedVector2Array = PackedVector2Array([base + dir * 5.4 + tan * 1.2, tip + tan * 1.6, base - dir * 5.4 + tan * 1.2])
	draw_colored_polygon(head_sh, COL_EDGE)
	draw_colored_polygon(head, COL_ACCENT)
	# центр — маленькая точка
	draw_circle(p, 2.4, COL_EDGE)
	draw_circle(p, 1.4, COL_FILL)
