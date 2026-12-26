extends Node
## Обработчик СКМ-орбиты 3D-камеры поселения.
## Живёт в корне дерева (создаётся ColonyView3D._ready), потому что SubViewport
## не получает ввод напрямую, а события мыши приходят в основной Viewport.
##
## Зажал СКМ и двинул мышь → плавный поворот камеры вокруг острова (yaw) и
## небольшой наклон (elevation, в пределах CAM_ELEV_MIN..MAX). События СКМ
## поглощаются в _input ДО GUI, поэтому старая панорама 2D-сетки по СКМ не
## срабатывает и не конфликтует с ЛКМ/ПКМ/выбором. Shift/Alt+СКМ не трогаем —
## остаётся прежнее поведение (сдвиг 2D-сетки), если он где-то ещё нужен.
## Сглаживание — экспоненциальное накопление в _process; после отпускания
## остаток плавно «доезжает». Только визуал камеры: симуляция/мир не меняются.

const SENS_YAW: float = 0.0052
const SENS_ELEV: float = 0.0036
const SMOOTH_RATE: float = 18.0
const PENDING_EPS: float = 0.0005

var _view = null
var _dragging: bool = false
var _pending_yaw: float = 0.0
var _pending_elev: float = 0.0
## Текущая ось/направление для orbit-курсора (не крест): yaw → горизонтальная
## стрелка, elev → вертикальная; выбираем доминирующую ось движения.
var _orbit_horizontal: bool = true
var _orbit_dir: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("game_camera_input")
	set_process(true)
	set_process_input(true)


func _exit_tree() -> void:
	_set_cursor_mode("")


func bind(view) -> void:
	_view = view
	_dragging = false
	_pending_yaw = 0.0
	_pending_elev = 0.0
	_orbit_horizontal = true
	_orbit_dir = 0
	_set_cursor_mode("")


func _view_ok() -> bool:
	if _view == null or not is_instance_valid(_view) or not _view.is_inside_tree():
		return false
	# SubViewport — не CanvasItem, поэтому видимость смотрим у его контейнера
	# (SubViewportContainer -> _grid -> GameScreen). На карте/в меню он скрыт.
	var host: Node = _view.get_parent()
	return host != null and is_instance_valid(host) and host.is_visible_in_tree()


func _grid() -> Control:
	if _view == null or not is_instance_valid(_view):
		return null
	var host: Node = _view.get_parent()
	if host == null:
		return null
	return host.get_parent() as Control


## Мышь над 3D-видом (а не над HUD-панелью/кнопкой). Нужен и курсору для «прицела».
func is_cursor_over_view() -> bool:
	if not _view_ok():
		return false
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var hc: Control = vp.gui_get_hovered_control()
	var grid: Control = _grid()
	if hc != null:
		if grid != null and (hc == grid or grid.is_ancestor_of(hc)):
			return true
		return false
	var mp: Vector2 = vp.get_mouse_position()
	return vp.get_visible_rect().has_point(mp)


func _set_cursor_mode(mode: String) -> void:
	if not is_inside_tree():
		return
	var c: Node = get_tree().get_first_node_in_group("game_cursor")
	if c != null and c.has_method("set_action_mode"):
		c.call("set_action_mode", mode)


func _set_cursor_orbit(horizontal: bool, dir: int) -> void:
	if not is_inside_tree():
		return
	var c: Node = get_tree().get_first_node_in_group("game_cursor")
	if c != null and c.has_method("set_orbit_hint"):
		c.call("set_orbit_hint", horizontal, dir)


## Курсор следует за последним событием мыши (а не только за OS-позицией):
## так он не отстаёт и корректно рисуется в тестовых/синтетических прогонах.
func _set_cursor_pos(pos: Vector2) -> void:
	if not is_inside_tree():
		return
	var c: Node = get_tree().get_first_node_in_group("game_cursor")
	if c != null:
		c.set("pointer_pos", pos)


func _cancel_drag() -> void:
	if _dragging:
		_dragging = false
		_set_cursor_mode("")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_drag()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		_set_cursor_pos(mb.position)
		if mb.button_index != MOUSE_BUTTON_MIDDLE:
			return
		if mb.pressed:
			# Shift/Alt/Ctrl+СКМ не перехватываем (старый сдвиг 2D-сетки).
			if mb.shift_pressed or mb.alt_pressed or mb.ctrl_pressed:
				return
			if not _view_ok() or not is_cursor_over_view():
				return
			_dragging = true
			_pending_yaw = 0.0
			_pending_elev = 0.0
			_orbit_horizontal = true
			_orbit_dir = 0
			_set_cursor_mode("orbit")
			_set_cursor_orbit(true, 0)
			get_viewport().set_input_as_handled()
		elif _dragging:
			_dragging = false
			_set_cursor_mode("")
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_set_cursor_pos(mm.position)
		if _dragging:
			# Тянем мышь вправо — камера объезжает остров вправо; вверх — чуть выше.
			_pending_yaw -= mm.relative.x * SENS_YAW
			_pending_elev -= mm.relative.y * SENS_ELEV
			# Курсор показывает только доминирующую ось и направление движения:
			# горизонтальный драг → одна горизонтальная стрелка ←/→,
			# вертикальный → одна вертикальная ↑/↓ (не 4-стрелочный крест).
			var yaw_amt: float = absf(mm.relative.x) * SENS_YAW
			var elev_amt: float = absf(mm.relative.y) * SENS_ELEV
			if yaw_amt > 0.0004 or elev_amt > 0.0004:
				_orbit_horizontal = yaw_amt >= elev_amt
				if _orbit_horizontal:
					_orbit_dir = 1 if mm.relative.x > 0.0 else -1
				else:
					_orbit_dir = 1 if mm.relative.y < 0.0 else -1
				_set_cursor_orbit(_orbit_horizontal, _orbit_dir)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		# Отпускание вне окна/потеря фокуса — завершаем жест.
		_dragging = false
		_set_cursor_mode("")
	if not _view_ok():
		_cancel_drag()
		_pending_yaw = 0.0
		_pending_elev = 0.0
		return
	if absf(_pending_yaw) < PENDING_EPS and absf(_pending_elev) < PENDING_EPS:
		_pending_yaw = 0.0
		_pending_elev = 0.0
		return
	# Экспоненциальное сглаживание: резкие движения мыши превращаются в плавный
	# доворот; после отпускания остаток накопленного импульса плавно доезжает.
	var k: float = 1.0 - exp(-SMOOTH_RATE * clampf(delta, 0.0005, 0.05))
	var dy: float = _pending_yaw * k
	var de: float = _pending_elev * k
	_pending_yaw -= dy
	_pending_elev -= de
	_view.orbit_by(dy, de)
