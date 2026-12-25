class_name TimePanel
extends HBoxContainer
## Единая панель времени для карты планеты и вида поселения:
##   [◀ медленнее] [пауза/плей] [▶ быстрее]  x1  x2  x4
## Панель только ЧИТАЕТ WorldState.clock (то, что уже применилось командой) и
## отправляет TIME_CONTROL через session.command_* -> CommandProcessor.enqueue().
## Локального переключения состояния нет: до применения команды вид не меняется,
## поэтому «на лету» одинаковое нажатие ничего не переключает.
## Клавиши Space / = / − в экранах зовут те же методы (press_pause / press_faster / press_slower),
## так что кнопки и клавиатура идут одной точкой управления.

const LOCAL_PLAYER: int = 1

var session: GameSession = null
var _btn_slower: TimeIconButton = null
var _btn_pause: TimeIconButton = null
var _btn_faster: TimeIconButton = null
var _speed_buttons: Dictionary = {}  # скорость -> Button


func setup(p_session: GameSession) -> void:
	session = p_session
	if session == null or _btn_pause != null:
		return
	_build()
	refresh()


func _ready() -> void:
	if session != null and _btn_pause == null:
		_build()
	refresh()


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		refresh()


func _build() -> void:
	add_theme_constant_override("separation", 4)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_btn_slower = _icon_button("left", "Медленнее (−)")
	_btn_slower.pressed.connect(press_slower)
	add_child(_btn_slower)

	_btn_pause = _icon_button("pause", "Пауза [Space]")
	_btn_pause.pressed.connect(press_pause)
	add_child(_btn_pause)

	_btn_faster = _icon_button("right", "Быстрее (=)")
	_btn_faster.pressed.connect(press_faster)
	add_child(_btn_faster)

	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(6, 0)
	add_child(gap)

	for step: Variant in GameClock.SPEED_STEPS:
		var sp: float = float(step)
		var b: Button = Button.new()
		b.text = "x%d" % int(sp)
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(40, 32)
		b.tooltip_text = "Скорость x%d" % int(sp)
		b.pressed.connect(func() -> void: press_speed(sp))
		add_child(b)
		_speed_buttons[sp] = b


func _icon_button(kind: String, tooltip: String) -> TimeIconButton:
	var b: TimeIconButton = TimeIconButton.new()
	b.kind = kind
	b.tooltip_text = tooltip
	return b


## Обновить вид панели по часам мира (после применения команды).
func refresh() -> void:
	if session == null or _btn_pause == null:
		return
	var clock: GameClock = session.clock
	_btn_pause.set_kind("play" if clock.paused else "pause")
	_btn_pause.tooltip_text = "Продолжить [Space]" if clock.paused else "Пауза [Space]"
	_btn_pause.queue_redraw()
	for step: Variant in _speed_buttons.keys():
		var sp: float = float(step)
		var b: Button = _speed_buttons[sp] as Button
		if b == null:
			continue
		b.set_pressed_no_signal(not clock.paused and is_equal_approx(clock.speed, sp))


# ---------------------------------------------------------------- Одна точка управления темпом

func press_pause() -> void:
	if session == null:
		return
	session.command_toggle_pause(LOCAL_PLAYER)


func press_faster() -> void:
	if session == null:
		return
	session.command_speed_up(LOCAL_PLAYER)


func press_slower() -> void:
	if session == null:
		return
	session.command_speed_down(LOCAL_PLAYER)


func press_speed(speed: float) -> void:
	if session == null:
		return
	session.command_set_speed(LOCAL_PLAYER, speed)


## Подпись текущего темпа (одна для карты и поселения): «ПАУЗА» или «x1»/«x2»/«x4».
static func speed_text(clock: GameClock) -> String:
	if clock == null:
		return ""
	return "ПАУЗА" if clock.paused else "x%d" % int(round(clock.speed))
