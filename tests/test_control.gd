class_name TestControl
extends RefCounted
## Тесты этапа 1 (управление и время):
## — Esc переключает вид (карта <-> поселение) через настоящий ViewHost и Viewport;
## — Esc на чужом секторе показывает причину и не меняет вид;
## — три быстрых нажатия паузы дают одно состояние, локального переключения нет;
## — пауза снимается той же командой (раньше тик не рос и снять паузу было нельзя);
## — x2 / x4 применяются к часам мира;
## — лимит тиков за кадр MAX_TICKS_PER_FRAME (config.json) и отбрасывание остатка;
## — потеря фокуса окна не меняет state_hash, часы и темп;
## — CommandQueue.take_type забирает только TIME_CONTROL.


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = _test_take_type() and ok
	ok = _test_time_panel() and ok
	ok = _test_frame_limit() and ok
	ok = await _test_esc_switching(tree) and ok
	ok = await _test_focus_no_change(tree) and ok
	return ok


static func _session(seed_value: int = 20261225) -> GameSession:
	return GameSession.new(seed_value, GameData.get_instance(), [])


static func _key_event(keycode: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	return ev


## Довести очередь до конца: команды темпа исполняются на issued_tick + input_delay,
## поэтому одного кадра мало. На паузе update() забирает только TIME_CONTROL.
static func _flush(session: GameSession) -> void:
	var guard: int = 0
	while session.world.command_queue.has_pending() and guard < 64:
		session.update(0.1)
		guard += 1


## Настоящее нажатие (через Input) — так событие проходит весь путь ввода Viewport.
static func _send_key(code: int) -> void:
	var down: InputEventKey = InputEventKey.new()
	down.keycode = code
	down.physical_keycode = code
	down.pressed = true
	Input.parse_input_event(down)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)


# ---------------------------------------------------------------- Очередь: только TIME_CONTROL

static func _test_take_type() -> bool:
	var t: MiniTest = MiniTest.new("Очередь команд: take_type берёт только нужный тип")
	var q: CommandQueue = CommandQueue.new()
	var tp: Command = Command.make_time_pause(1)
	tp.execute_tick = 5
	tp.seq = 1
	var mv: Command = Command.make_move(1, [1], Vector2i(2, 2))
	mv.execute_tick = 5
	mv.seq = 2
	var tp2: Command = Command.make_time_resume(1)
	tp2.execute_tick = 9
	tp2.seq = 3
	q.add(tp)
	q.add(mv)
	q.add(tp2)
	var taken: Array[Command] = q.take_type(Command.TIME_CONTROL)
	t.equal(taken.size(), 2, "забраны обе команды темпа")
	t.check(taken[0] == tp and taken[1] == tp2, "порядок: execute_tick, игрок, seq")
	t.equal(q.count, 1, "в очереди осталась только команда движения")
	t.check(q.has_pending(), "очередь не опустела")
	var rest: Array[Command] = q.take_due(10)
	t.equal(rest.size(), 1, "оставшаяся команда движения приходит на своём тике")
	return t.finish()


# ---------------------------------------------------------------- Пауза и скорость

static func _test_time_panel() -> bool:
	var t: MiniTest = MiniTest.new("Панель времени: пауза, снятие паузы, x2/x4")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _session()
	var panel: TimePanel = TimePanel.new()
	panel.setup(session)
	var screen: GameScreen = GameScreen.new()
	# Экран не добавляем в дерево: проверяем логику клавиш через _unhandled_input.
	screen.session = session
	screen.data = data
	screen._time_panel = panel

	# Три нажатия Space в одном кадре: локально часы НЕ меняются (только команды в очереди).
	screen._unhandled_input(_key_event(KEY_SPACE))
	screen._unhandled_input(_key_event(KEY_SPACE))
	screen._unhandled_input(_key_event(KEY_SPACE))
	t.check(not session.clock.paused, "до применения команды часа не трогаем (нет локального переключения)")
	t.equal(session.world.command_queue.count, 3, "три нажатия — три команды TIME_CONTROL в очереди")
	# Применение: 3 переключения дают одно итоговое состояние — пауза.
	_flush(session)
	t.check(session.clock.paused, "три нажатия паузы дают одно состояние: пауза")
	t.check(session.world.command_queue.count == 0, "команды темпа применены")

	# Пауза снимается той же клавишей: на паузе команда всё равно доходит до часов.
	screen._unhandled_input(_key_event(KEY_SPACE))
	session.update(0.1)
	t.check(not session.clock.paused, "повторный Space на паузе снимает паузу")
	t.near(session.clock.speed, 1.0, 1e-6, "скорость после снятия паузы — x1")

	# x2 / x4 из панели (общая точка управления — TimePanel.press_speed).
	panel.press_speed(2.0)
	_flush(session)
	t.near(session.clock.speed, 2.0, 1e-6, "кнопка x2 применяется к часам мира")
	panel.press_speed(4.0)
	_flush(session)
	t.near(session.clock.speed, 4.0, 1e-6, "кнопка x4 применяется к часам мира")
	t.check(not session.clock.paused, "смена скорости снимает паузу")

	# Стрелки ◀ ▶ и клавиши = / − идут в ту же панель.
	screen._unhandled_input(_key_event(KEY_MINUS))
	_flush(session)
	t.near(session.clock.speed, 2.0, 1e-6, "клавиша [−] снижает скорость до x2")
	panel.press_faster()
	_flush(session)
	t.near(session.clock.speed, 4.0, 1e-6, "кнопка «быстрее» — x4")
	panel.press_slower()
	_flush(session)
	t.near(session.clock.speed, 2.0, 1e-6, "кнопка «медленнее» — x2")

	# Подпись темпа читает часы после применения.
	t.equal(TimePanel.speed_text(session.clock), "x2", "подпись темпа: x2")
	session.clock.set_paused(true)
	t.equal(TimePanel.speed_text(session.clock), "ПАУЗА", "подпись темпа: ПАУЗА")
	panel.free()
	screen.free()
	return t.finish()


# ---------------------------------------------------------------- Лимит тиков за кадр

static func _test_frame_limit() -> bool:
	var t: MiniTest = MiniTest.new("Лимит тиков за кадр: MAX_TICKS_PER_FRAME, остаток отбрасывается")
	var data: GameData = GameData.get_instance()
	var limit: int = data.max_ticks_per_frame()
	t.check(limit >= 1, "лимит из config.json читается (tick.max_ticks_per_frame = %d)" % limit)

	var session: GameSession = _session()
	t.equal(session.update(60.0), limit, "огромный delta: тиков ровно не больше лимита")
	t.equal(session.update(0.0), 0, "остаток отброшен: следующий кадр не догоняет")
	t.equal(session.world.tick, limit, "счётчик тиков равен лимиту")

	# После сворачивания (большой delta) мир не «догоняет» рывком и дальше.
	var s2: GameSession = _session()
	s2.world.clock.set_speed(4.0)
	var got: int = s2.update(120.0)
	t.equal(got, limit, "x4 и delta 120 c: тиков не больше лимита")
	t.equal(s2.update(0.0), 0, "после перегруженного кадра накопление не осталось")
	t.equal(s2.update(0.05), 2, "обычный кадр при x4 даёт свои 2 тика (0.05 * 4 = 0.2 c)")

	# Обычный кадр не ломается: 0.12 c при x1 = 1 тик.
	var s3: GameSession = _session()
	t.equal(s3.update(0.06), 0, "меньше тика — тиков нет")
	t.equal(s3.update(0.06), 1, "накопление 0.12 c даёт 1 тик")
	return t.finish()


# ---------------------------------------------------------------- Esc: переключение видов

static func _test_esc_switching(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Esc: карта <-> поселение и причина отказа")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	var cv: GameScreen = host.colony_view
	var mv: GlobalMapScreen = host.map_view
	t.check(not host.is_map_visible(), "старт: открыто поселение")

	# Esc в колонии -> карта.
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_map_visible() and mv.visible and not cv.visible, "Esc в поселении открывает карту")

	# Esc на карте по своему сектору с поселением -> обратно в поселение.
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(not host.is_map_visible() and cv.visible and not mv.visible, "Esc на карте по своему сектору возвращает в поселение")

	# Esc на карте по чужому/пустому сектору: вид не меняется, показана причина.
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_map_visible(), "снова карта")
	var w: WorldState = session.world
	var foreign: int = -1
	for sec: Sector in w.planet.sectors:
		var col: Colony = w.colony_in_sector(sec.id)
		if col == null or col.owner != 1:
			foreign = sec.id
			break
	t.check(foreign >= 0, "в мире есть сектор без своего поселения")
	mv.select_sector(foreign)
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_map_visible() and mv.visible and not cv.visible, "Esc по чужому сектору не переключает вид")
	t.check(mv.notice_text() != "", "Esc по чужому сектору показывает причину (\"%s\")" % mv.notice_text())
	t.check(host.colony_enter_reason(foreign) != "", "причина отказа берётся из состояния мира")

	# Esc при открытом меню ПКМ закрывает меню, а не переключает вид.
	mv.open_context_menu(w.planet.capital_sector_id, Vector2(200.0, 200.0))
	t.check(mv.menu_entries().size() > 0, "меню ПКМ открыто")
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(mv.menu_entries().is_empty(), "Esc закрывает меню ПКМ")
	t.check(host.is_map_visible(), "Esc при открытом меню вид не переключает")

	# Esc в меню по своему сектору: карта -> поселение.
	mv.select_sector(w.planet.capital_sector_id)
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(not host.is_map_visible(), "Esc по своему сектору после закрытия меню ведёт в поселение")

	host.queue_free()
	await tree.process_frame
	return t.finish()


# ---------------------------------------------------------------- Фокус окна

static func _test_focus_no_change(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Потеря фокуса окна: мир и темп не меняются")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	var speed_before: float = session.clock.speed
	var paused_before: bool = session.clock.paused
	var h0: int = session.state_hash()

	host.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	for i: int in range(3):
		await tree.process_frame
	t.equal(session.state_hash(), h0, "потеря фокуса: state_hash не изменился")
	t.check(session.clock.paused == paused_before, "потеря фокуса не меняет паузу")
	t.near(session.clock.speed, speed_before, 1e-6, "потеря фокуса не меняет скорость")
	t.check(host.colony_view._window_focused == false, "вид знает о потере фокуса")
	t.check(host.map_view._window_focused == false, "карта знает о потере фокуса")

	host.propagate_notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await tree.process_frame
	t.equal(session.state_hash(), h0, "возврат фокуса: state_hash не изменился")
	t.check(host.colony_view._window_focused, "вид получил фокус обратно")
	t.check(host.map_view._window_focused, "карта получила фокус обратно")
	host.queue_free()
	await tree.process_frame

	# После сворачивания (большой delta) тиков не больше лимита, остаток отбрасывается.
	var s2: GameSession = _session()
	var limit: int = s2.data.max_ticks_per_frame()
	s2.world.clock.set_speed(2.0)
	var h1: int = s2.state_hash()
	var n: int = s2.update(30.0)
	t.check(n <= limit, "огромный delta после сворачивания: тиков не больше лимита (%d <= %d)" % [n, limit])
	t.equal(s2.update(0.0), 0, "остаток после сворачивания отброшен")
	t.check(s2.state_hash() != h1, "обычный кадр двигает мир (hash меняется, пока не на паузе)")
	return t.finish()
