extends Node
## Обработчик панорамы 3D-камеры поселения зажатой СКМ (Этап В).
## Живёт в корне дерева (создаётся ColonyView3D._ready), потому что SubViewport
## не получает ввод напрямую, а события мыши приходят в основной Viewport.
##
## Зажал СКМ и двинул мышь → плавная панорама карты (с захватом: тянем вправо —
## камера идёт влево). События СКМ поглощаются в _input ДО GUI, поэтому 2D-сетка
## не панорамирует второй раз и не конфликтует с ПКМ-приказами/ЛКМ-выбором.
## Сглаживание — экспоненциальное накопление в _process. Только камера.

const SMOOTH_RATE: float = 24.0
const PENDING_EPS: float = 0.05

var _view = null
var _dragging: bool = false
var _pending_pan: Vector2 = Vector2.ZERO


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
	_pending_pan = Vector2.ZERO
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


## GameScreen — родитель _grid (у него методы камеры _pan_camera_by_pixels и т.п.).
func _screen() -> Node:
	var grid: Control = _grid()
	return grid.get_parent() if grid != null else null


## Мышь над 3D-видом (а не над HUD-панелью/кнопкой).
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


## Курсор следует за последним событием мыши (а не только за OS-позицией).
func _set_cursor_pos(pos: Vector2) -> void:
	if not is_inside_tree():
		return
	var c: Node = get_tree().get_first_node_in_group("game_cursor")
	if c != null:
		c.set("pointer_pos", pos)


func _cancel_drag() -> void:
	if _dragging:
		_dragging = false
		_pending_pan = Vector2.ZERO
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
			# Shift/Alt/Ctrl+СКМ не перехватываем.
			if mb.shift_pressed or mb.alt_pressed or mb.ctrl_pressed:
				return
			if not _view_ok() or not is_cursor_over_view():
				return
			_dragging = true
			_pending_pan = Vector2.ZERO
			_set_cursor_mode("pan")
			get_viewport().set_input_as_handled()
		elif _dragging:
			_dragging = false
			_set_cursor_mode("")
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_set_cursor_pos(mm.position)
		if _dragging:
			# Тянем мышь — карта следует за курсором (камера идёт в обратную сторону).
			_pending_pan += mm.relative
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		# Отпускание вне окна/потеря фокуса — завершаем жест.
		_dragging = false
		_pending_pan = Vector2.ZERO
		_set_cursor_mode("")
	if not _view_ok():
		_cancel_drag()
		return
	if _pending_pan.length() < PENDING_EPS:
		_pending_pan = Vector2.ZERO
		return
	var k: float = 1.0 - exp(-SMOOTH_RATE * clampf(delta, 0.0005, 0.05))
	var step: Vector2 = _pending_pan * k
	_pending_pan -= step
	var scr: Node = _screen()
	if scr != null and scr.has_method("_pan_camera_by_pixels"):
		scr.call("_pan_camera_by_pixels", step)
