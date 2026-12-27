class_name TestControl
extends RefCounted
## Тесты этапа 1 (управление и время):
## — Esc открывает меню игры (Продолжить / Настройки / заглушки), Tab переключает вид
##   (карта <-> сектор) через настоящий ViewHost и Viewport;
## — Esc на чужом секторе показывает причину и не меняет вид;
## — хоткеи на глобальной карте (Space / = / −) и настройки клавиш;
## — HUD: «Пн 06:25», год и сезон; tick — только в режиме отладки;
## — три быстрых нажатия паузы дают одно состояние, локального переключения нет;
## — пауза снимается той же командой (раньше тик не рос и снять паузу было нельзя);
## — x2 / x4 применяются к часам мира;
## — лимит тиков за кадр MAX_TICKS_PER_FRAME (config.json) и отбрасывание остатка;
## — потеря фокуса окна не меняет state_hash, часы и темп;
## — CommandQueue.take_type забирает только TIME_CONTROL.


const TMP_CTRL_SETTINGS: String = "res://tests/tmp_ctrl_settings.cfg"


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = _test_take_type() and ok
	ok = _test_time_panel() and ok
	ok = _test_frame_limit() and ok
	ok = await _test_map_hotkeys(tree) and ok
	ok = await _test_esc_switching(tree) and ok
	ok = await _test_colonist_panel(tree) and ok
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
	var t: MiniTest = MiniTest.new("Esc = меню игры, Tab = карта <-> сектор, причина отказа")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.settings = GameSettings.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	var cv: GameScreen = host.colony_view
	var mv: GlobalMapScreen = host.map_view
	t.check(not host.is_map_visible(), "старт: открыто поселение")

	# TAB в колонии -> карта планеты.
	_send_key(KEY_TAB)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_map_visible() and mv.visible and not cv.visible, "Tab в поселении открывает карту планеты")

	# TAB на карте -> обратно в поселение (тот же сектор).
	_send_key(KEY_TAB)
	await tree.process_frame
	await tree.process_frame
	t.check(not host.is_map_visible() and cv.visible and not mv.visible, "Tab на карте возвращает в поселение")

	# Esc в колонии -> меню игры (а не переключение вида).
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_game_menu_open(), "Esc в поселении открывает меню игры")
	t.check(not host.is_map_visible() and cv.visible, "Esc не переключает вид")
	var menu: Array[String] = []
	_collect_button_texts(host._game_menu, menu)
	t.check(menu.has("Продолжить"), "в меню игры есть пункт 'Продолжить'")
	t.check(menu.has("Настройки"), "в меню игры есть пункт 'Настройки'")
	t.check(menu.size() > 2, "в меню игры есть пункты-заглушки на будущее")
	# Пока меню открыто, клавиши вида не работают.
	_send_key(KEY_TAB)
	await tree.process_frame
	await tree.process_frame
	t.check(not host.is_map_visible(), "при открытом меню игры Tab не переключает вид")
	# Esc закрывает меню.
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(not host.is_game_menu_open(), "Esc закрывает меню игры")

	# Меню игры с карты планеты: Esc -> меню, пункт ПКМ закрывается первым.
	_send_key(KEY_TAB)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_map_visible(), "снова карта")
	var w: WorldState = session.world
	mv.open_context_menu(w.planet.capital_sector_id, Vector2(200.0, 200.0))
	t.check(mv.menu_entries().size() > 0, "меню ПКМ открыто")
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(mv.menu_entries().is_empty(), "Esc закрывает меню ПКМ")
	t.check(not host.is_game_menu_open(), "первый Esc закрывает только меню ПКМ")
	_send_key(KEY_ESCAPE)
	await tree.process_frame
	await tree.process_frame
	t.check(host.is_game_menu_open(), "Esc на карте открывает меню игры")
	t.check(host.is_map_visible(), "Esc на карте не переключает вид")

	# Причина отказа входа в поселение берётся из состояния мира.
	var foreign: int = -1
	for sec: Sector in w.planet.sectors:
		var col: Colony = w.colony_in_sector(sec.id)
		if col == null or col.owner != 1:
			foreign = sec.id
			break
	t.check(foreign >= 0, "в мире есть сектор без своего поселения")
	t.check(host.colony_enter_reason(foreign) != "", "причина отказа берётся из состояния мира")
	t.check(host.show_colony(foreign) == false, "в чужой/пустой сектор молча не переходим")
	host.close_game_menu()
	host.queue_free()
	await tree.process_frame
	return t.finish()


## Текст всех кнопок поддерева (для проверки пунктов меню).
static func _collect_button_texts(node: Node, out: Array[String]) -> void:
	if node is Button:
		out.append((node as Button).text)
	for child: Node in node.get_children():
		_collect_button_texts(child, out)


## Хоткеи на глобальной карте: раньше карта слушала только Esc и Enter.
static func _test_map_hotkeys(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Хоткеи на глобальной карте и настройки клавиш")
	var session: GameSession = _session()
	var data: GameData = GameData.get_instance()
	var mv: GlobalMapScreen = GlobalMapScreen.new()
	mv.setup(session, "human")
	mv.session = session
	mv._time_panel = TimePanel.new()
	mv._time_panel.setup(session)
	# Экран в дереве: иначе обработчик ввода считает вид скрытым и не реагирует.
	tree.root.add_child(mv)
	await tree.process_frame
	mv._unhandled_input(_key_event(KEY_SPACE))
	_flush(session)
	t.check(session.clock.paused, "карта: Space ставит паузу")
	mv._unhandled_input(_key_event(KEY_SPACE))
	_flush(session)
	t.check(not session.clock.paused, "карта: повторный Space снимает паузу")
	mv._unhandled_input(_key_event(KEY_EQUAL))
	_flush(session)
	t.near(session.clock.speed, 2.0, 1e-6, "карта: [=] ускоряет до x2")
	mv._unhandled_input(_key_event(KEY_MINUS))
	_flush(session)
	t.near(session.clock.speed, 1.0, 1e-6, "карта: [−] снижает до x1")

	# Настройки клавиш: переназначение меняет и подпись, и поведение.
	var s: GameSettings = GameSettings.new()
	t.equal(s.key_for("pause"), KEY_SPACE, "по умолчанию пауза — Space")
	t.equal(s.key_for("toggle_view"), KEY_TAB, "по умолчанию карта/сектор — Tab")
	t.equal(s.key_for("menu"), KEY_ESCAPE, "по умолчанию меню игры — Esc")
	t.check(s.set_key("pause", KEY_P), "переназначить паузу на P можно")
	t.equal(s.key_for("pause"), KEY_P, "новая клавиша паузы сохранена")
	t.check(not s.set_key("pause", KEY_TAB), "занятая другим действием клавиша отклоняется")
	t.check(not s.set_key("pause", 0), "нулевой код клавиши отклоняется")
	s.reset_keys()
	t.equal(s.key_for("pause"), KEY_SPACE, "сброс возвращает значения по умолчанию")

	# В экране карты новая клавиша работает, старая — нет.
	mv.settings = s
	s.set_key("pause", KEY_P)
	mv._unhandled_input(_key_event(KEY_SPACE))
	t.equal(session.world.command_queue.count, 0, "старая клавиша паузы больше не работает")
	mv._unhandled_input(_key_event(KEY_P))
	t.equal(session.world.command_queue.count, 1, "новая клавиша паузы работает")
	_flush(session)

	# Режим отладки: по умолчанию выключен, сохраняется.
	var dbg: GameSettings = GameSettings.new()
	t.check(not dbg.debug_mode, "режим отладки по умолчанию выключен")
	dbg.debug_mode = true
	dbg.ui_scale = 5.0
	dbg.sanitize()
	t.check(dbg.ui_scale <= GameSettings.UI_SCALE_MAX, "масштаб окна зажат в допустимый предел")
	dbg.save_to(TMP_CTRL_SETTINGS)
	var loaded: GameSettings = GameSettings.new()
	loaded.load_from(TMP_CTRL_SETTINGS)
	t.check(loaded.debug_mode, "режим отладки сохраняется")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_CTRL_SETTINGS))

	# HUD: время «Пн 06:25», год и сезон; tick — только в режиме отладки.
	var cal: Dictionary = GameCalendar.info(data, 20261225, 0)
	# v18: день стартует в 08:00 (calendar.start_hour=8); tick 0 → «Пн 08:00».
	t.equal(String(cal.get("clock", "")), "Пн 08:00", "HUD: начало суток — «Пн 08:00» (start_hour=8)")
	t.equal(String(GameCalendar.time_text(data.ticks_per_day() / 4, data.ticks_per_day())), "06:00", "06:00 на четверти суток")
	t.equal(String(GameCalendar.time_text(data.ticks_per_day() - 1, data.ticks_per_day())), "23:59", "конец суток — 23:59")
	t.equal(int(cal.get("year", 0)), 1, "первый год — 1")
	var screen: GameScreen = GameScreen.new()
	screen.session = session
	screen.data = data
	screen._hud_label = Label.new()
	screen._hud = PanelContainer.new()
	screen._sector_label = Label.new()
	screen._hint = Label.new()
	screen.settings = GameSettings.new()
	screen._update_hud()
	t.check(screen._hud_label.text.find(":") >= 0 and screen._hud_label.text.find("год ") >= 0, "HUD показывает время суток и год")
	t.check(screen._hud_label.text.find("tick ") < 0, "без отладки tick на HUD не показывается")
	screen.settings.debug_mode = true
	screen._update_hud()
	t.check(screen._hud_label.text.find("tick ") >= 0, "в режиме отладки tick на HUD есть")
	screen._hud_label.free()
	screen._hud.free()
	screen._sector_label.free()
	screen._hint.free()
	mv._time_panel.free()
	if mv.is_inside_tree():
		tree.root.remove_child(mv)
	mv.free()
	screen.free()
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


# ---------------------------------------------------------------- Этап 2 UI: панель колониста, лог, заглушка

static func _test_colonist_panel(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Панель колониста, отладочный лог, заглушка «Графики»")
	var session: GameSession = _session()
	var data: GameData = GameData.get_instance()
	session.world.clock.set_paused(true)
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	screen.settings = GameSettings.new()
	tree.root.add_child(screen)
	await tree.process_frame

	# --- Заглушка «Графики (скоро)»: кнопка есть, выключена, текста в сетке команд ---
	t.check(screen._charts_btn != null, "заглушка «Графики» создана")
	t.check(screen._charts_btn.disabled, "заглушка «Графики» выключена (логики нет)")
	t.check(screen._charts_btn.text.find("Графики") >= 0, "подпись заглушки — «Графики …»")

	# --- Панель колониста: без выделения ---
	t.check(screen._colonist_panel != null, "панель колониста создана")
	t.equal(screen._colonist_name.text, "не выбран", "без выделения панель пишет «не выбран»")
	t.equal(screen._panel_unit(), null, "без выделения панели некого показывать")

	# --- Выделение колониста: имя, пол, возраст, действие, сытость, расписание ---
	var units: Array[Unit] = session.world.units_in_sector(screen.sector_id, 1)
	t.check(units.size() > 0, "в столичном секторе есть колонисты")
	var u: Unit = units[0]
	screen.selection.select_units([u.id])
	screen._refresh_colonist_panel()
	var title: String = screen.colonist_title(u)
	t.check(u.name != "" and title.find(u.name) >= 0, "панель показывает имя колониста")
	t.check(title.find("муж.") >= 0 or title.find("жен.") >= 0, "панель показывает пол")
	t.check(title.find("лет") >= 0, "панель показывает возраст")
	t.equal(screen._colonist_name.text, title, "подпись панели — та же строка, что colonist_title()")
	t.equal(screen.action_text(u), "Свободен", "пустой колонист — «Свободен»")
	t.check(screen._colonist_action.text.find("Свободен") >= 0, "панель показывает действие")
	t.near(screen._colonist_satiety_bar.value, u.satiety, 1e-6, "полоска показывает сытость из состояния")
	t.check(screen.schedule_text(u).find("Расписание:") >= 0, "панель показывает расписание")
	t.check(screen.schedule_text(u).find("ч в сутках") >= 0, "в расписании есть часы блока")
	t.check(screen._colonist_reason.text.find("приказа нет") >= 0, "причина для свободного — из состояния")

	# --- Действие по приказу: голод -> «Ест», низкая сытость -> причина «голоден» ---
	u.satiety = 0.5
	screen._refresh_colonist_panel()
	t.check(screen._colonist_reason.text.find("голоден") >= 0, "сытость ниже порога — причина «голоден»")
	u.order_kind = Unit.ORDER_MOVE
	t.check(screen.action_text(u) == "Идёт", "приказ движения — «Идёт»")
	u.order_kind = Unit.ORDER_GATHER
	t.equal(screen.action_text(u), "Добывает", "приказ добычи — «Добывает»")
	u.order_kind = Unit.ORDER_NONE
	u.satiety = 1.0

	# --- Журнал решений: причина из лога и НЕ в state_hash ---
	var h0: int = session.state_hash()
	session.world.log_decision(u, "gather", "навык mining 0 < 1 — добыча недоступна")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_reason.text.find("навык mining") >= 0, "причина из журнала решений попадает в панель")
	var log_before: int = session.world.decision_log.size()
	session.world.decision_log.add(session.world.tick, u.id, "eat", "дубль для лимита")
	t.equal(session.world.decision_log.size(), log_before + 1, "журнал решений растёт от записи")
	t.equal(session.world.decision_log.size() <= DecisionLog.LIMIT, true, "журнал решений не больше лимита")

	# --- Отладочный лог на экране: только при debug_mode ---
	screen.settings.debug_mode = false
	screen._refresh_debug_log()
	t.check(not screen._debug_log.visible, "без отладки лог на экране скрыт")
	screen.settings.debug_mode = true
	screen._refresh_debug_log()
	t.check(screen._debug_log.visible, "в отладке лог на экране виден")
	t.check(screen._debug_log.text.find("Журнал решений") >= 0, "лог на экране подписан")
	t.check(screen._debug_log.text.find("навык mining") >= 0, "лог на экране показывает записанную причину")
	screen._update_hud()
	t.check(screen._debug_log.visible, "обновление HUD не скрывает лог в отладке")

	# Панель и лог — только чтение: state_hash не меняется.
	t.equal(session.state_hash(), h0, "панель колониста, лог и заглушка не меняют state_hash")
	screen._refresh_colonist_panel()
	screen._refresh_debug_log()
	t.equal(session.state_hash(), h0, "повторное обновление панели не меняет state_hash")

	tree.root.remove_child(screen)
	screen.queue_free()
	await tree.process_frame
	return t.finish()
