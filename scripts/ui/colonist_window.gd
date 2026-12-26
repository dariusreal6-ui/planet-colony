extends PanelContainer
## Плавающая карточка колониста (слева): перетаскивание за заголовок, изменение размера
## за угол или Ctrl+колесо, сброс к исходному виду. Позиция и размер запоминаются на
## время сессии (static), в пределах экрана; карточка не уходит под верхнюю панель.
## Содержимое (имя, вкладки, редакторы) наполняет GameScreen через content (VBox).

const HudFx = preload("res://scripts/ui/hud_fx.gd")

const LEFT_DEFAULT: float = 8.0
const TOP_DEFAULT: float = 88.0
const TOP_MIN: float = 84.0
const EDGE: float = 8.0
const DEFAULT_SIZE: Vector2 = Vector2(344, 404)
const MIN_SIZE: Vector2 = Vector2(324, 300)
const MAX_SIZE: Vector2 = Vector2(560, 650)
const ZOOM_FACTOR: float = 1.07

static var _saved_pos: Vector2 = Vector2(-1.0, -1.0)
static var _saved_size: Vector2 = Vector2.ZERO

var content: VBoxContainer = null
var header: HBoxContainer = null
var header_title: Label = null

var _root: Control = null
var _handle: Control = null
var _reset_btn: Button = null
var _dragging: bool = false
var _drag_grab: Vector2 = Vector2.ZERO
var _resizing: bool = false
var _resize_start_mouse: Vector2 = Vector2.ZERO
var _resize_start_size: Vector2 = Vector2.ZERO
var _applied: bool = false
var _handle_hover: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = MIN_SIZE
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.035, 0.065, 0.09, 0.96), Color(0.914, 0.875, 0.776, 0.26), 14, 13, 11, 14))

	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_root)

	content = VBoxContainer.new()
	content.anchor_left = 0.0
	content.anchor_right = 1.0
	content.anchor_top = 0.0
	content.anchor_bottom = 1.0
	content.offset_left = 0.0
	content.offset_right = -13.0
	content.offset_top = 0.0
	content.offset_bottom = -13.0
	content.add_theme_constant_override("separation", 5)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(content)

	# Заголовок-ручка: за него карточку можно тащить по экрану.
	header = HBoxContainer.new()
	header.custom_minimum_size = Vector2(0.0, 22.0)
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.tooltip_text = "Перетащите за заголовок, чтобы переместить карточку.\nCtrl+колесо — масштаб, угол справа снизу — размер."
	header.add_theme_constant_override("separation", 6)
	header.gui_input.connect(_on_header_input)
	content.add_child(header)

	header_title = UiTheme.label("Колонист", 13, UiTheme.ACCENT)
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_title)

	var drag_hint: Label = UiTheme.label("перетащить", 10, Color(UiTheme.TEXT_DIM, 0.72))
	drag_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	drag_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(drag_hint)

	_reset_btn = Button.new()
	_reset_btn.text = "сброс"
	_reset_btn.tooltip_text = "Вернуть карточку к исходному размеру и позиции"
	_reset_btn.custom_minimum_size = Vector2(0.0, 18.0)
	HudFx.link_button(_reset_btn, 10)
	HudFx.wire_button(_reset_btn)
	_reset_btn.pressed.connect(reset_rect)
	header.add_child(_reset_btn)

	# Ручка изменения размера в правом нижнем углу.
	_handle = Control.new()
	_handle.anchor_left = 1.0
	_handle.anchor_right = 1.0
	_handle.anchor_top = 1.0
	_handle.anchor_bottom = 1.0
	_handle.offset_left = -13.0
	_handle.offset_right = 0.0
	_handle.offset_top = -13.0
	_handle.offset_bottom = 0.0
	_handle.mouse_filter = Control.MOUSE_FILTER_STOP
	_handle.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	_handle.tooltip_text = "Потяните, чтобы изменить размер карточки.\nCtrl+колесо — масштаб."
	_handle.gui_input.connect(_on_handle_input)
	_handle.mouse_entered.connect(_on_handle_hover.bind(true))
	_handle.mouse_exited.connect(_on_handle_hover.bind(false))
	_handle.draw.connect(_draw_handle.bind(_handle))
	_handle.resized.connect(_handle.queue_redraw)
	_root.add_child(_handle)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	var rect: Rect2 = Rect2(Vector2(LEFT_DEFAULT, TOP_DEFAULT), DEFAULT_SIZE)
	if _saved_size.x >= MIN_SIZE.x and _saved_pos.x >= 0.0:
		rect = Rect2(_saved_pos, _saved_size)
	applied_rect(rect)


## Применить прямоугольник с ограничением по размеру экрана.
func applied_rect(rect: Rect2) -> void:
	var r: Rect2 = _clamp_rect(rect)
	position = r.position
	size = r.size
	_applied = true


func _parent_bounds() -> Vector2:
	var b: Vector2 = get_parent_area_size()
	if b.x <= 0.0 or b.y <= 0.0:
		b = get_viewport_rect().size
	return b


func _clamp_rect(rect: Rect2) -> Rect2:
	var b: Vector2 = _parent_bounds()
	var max_w: float = minf(MAX_SIZE.x, maxf(MIN_SIZE.x, b.x - EDGE * 2.0))
	var max_h: float = minf(MAX_SIZE.y, maxf(MIN_SIZE.y, b.y - TOP_MIN - EDGE))
	var w: float = clampf(rect.size.x, MIN_SIZE.x, max_w)
	var h: float = clampf(rect.size.y, MIN_SIZE.y, max_h)
	var x: float = clampf(rect.position.x, EDGE, maxf(EDGE, b.x - w - EDGE))
	var y: float = clampf(rect.position.y, TOP_MIN, maxf(TOP_MIN, b.y - h - EDGE))
	return Rect2(Vector2(x, y), Vector2(w, h))


func _save_state() -> void:
	_saved_pos = position
	_saved_size = size


func reset_rect() -> void:
	_saved_pos = Vector2(LEFT_DEFAULT, TOP_DEFAULT)
	_saved_size = DEFAULT_SIZE
	applied_rect(Rect2(Vector2(LEFT_DEFAULT, TOP_DEFAULT), DEFAULT_SIZE))
	_saved_pos = position
	_saved_size = size


## Переместить карточку (используется drag'ом и проверками геометрии).
func move_to(pos: Vector2) -> void:
	var r: Rect2 = _clamp_rect(Rect2(pos, size))
	position = r.position
	_save_state()


## Изменить размер (ручка, Ctrl+колесо).
func resize_to(new_size: Vector2) -> void:
	var r: Rect2 = _clamp_rect(Rect2(position, new_size))
	size = r.size
	position = r.position
	_save_state()


func _scale_by(factor: float) -> void:
	resize_to(Vector2(size.x * factor, size.y * factor))


func _input(event: InputEvent) -> void:
	if not _applied or not is_visible_in_tree():
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed or not mb.ctrl_pressed:
			return
		if mb.button_index != MOUSE_BUTTON_WHEEL_UP and mb.button_index != MOUSE_BUTTON_WHEEL_DOWN:
			return
		if not get_global_rect().has_point(mb.position):
			return
		_scale_by(ZOOM_FACTOR if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_FACTOR)
		if is_inside_tree() and get_viewport() != null:
			get_viewport().set_input_as_handled()


func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_dragging = true
			header.accept_event()
		elif _dragging:
			_dragging = false
			_save_state()
			header.accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var r: Rect2 = _clamp_rect(Rect2(position + mm.relative, size))
		position = r.position
		header.accept_event()


func _on_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_resizing = true
			_resize_start_size = size
			_handle.accept_event()
		elif _resizing:
			_resizing = false
			_save_state()
			_handle.accept_event()
	elif event is InputEventMouseMotion and _resizing:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		resize_to(size + mm.relative)
		_handle.accept_event()


func _on_handle_hover(hovered: bool) -> void:
	_handle_hover = hovered
	_handle.queue_redraw()


func _draw_handle(handle: Control) -> void:
	if handle == null:
		return
	var c: Vector2 = handle.size
	var col: Color = UiTheme.ACCENT if _handle_hover else Color(0.914, 0.875, 0.776, 0.5)
	for i: int in range(3):
		var off: float = 2.0 + float(i) * 3.5
		handle.draw_line(Vector2(c.x - off, c.y - 1.5), Vector2(c.x - 1.5, c.y - off), col, 1.5)
