class_name TestUi
extends RefCounted
## Тесты этапа 3: фракции в данных, настройки (GameSettings), лобби (LobbyState)
## и «дымовой» тест экранов меню: экраны должны собираться без ошибок и
## показывать нужные кнопки.

const TMP_SETTINGS: String = "res://tests/tmp_settings.cfg"


static func run_all(tree_root: Window) -> bool:
	var ok: bool = true
	ok = _test_factions() and ok
	ok = _test_settings() and ok
	ok = _test_lobby_state() and ok
	ok = _test_shared_time() and ok
	ok = _test_screens(tree_root) and ok
	return ok


# ---------------------------------------------------------------- Общий темп игры (TIME_CONTROL)

static func _test_shared_time() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Общий темп игры (TIME_CONTROL)")

	var session: GameSession = GameSession.new(20261225, data)
	var clock: GameClock = session.clock
	t.check(clock == session.world.clock, "часы сессии — это часы мира (один объект)")

	# Скорости как в HOI: x1 / x2 / x4 и шаг по ступеням.
	t.equal(GameClock.SPEED_STEPS, [1.0, 2.0, 4.0], "ступени скорости: x1, x2, x4")
	t.near(clock.effective_speed(), 1.0, 1e-6, "стартовая скорость x1")

	# Пауза через команду: любой игрок (даже без юнитов) может её поставить.
	var res: Dictionary = session.commands.execute(Command.make_time_toggle_pause(2))
	t.check(bool(res.get("ok", false)), "TIME_CONTROL принимается от любого игрока, без юнитов")
	t.check(clock.paused, "toggle_pause ставит паузу")
	t.near(clock.effective_speed(), 0.0, 1e-6, "на паузе effective_speed = 0")
	session.commands.process_queue()

	# Команда от другого игрока действует на те же часы (общий темп).
	session.commands.execute(Command.make_time_resume(3))
	t.check(not clock.paused, "другой игрок снимает паузу — часы общие")

	# Установка скорости из панели: значение притягивается к ступени.
	session.commands.execute(Command.make_time_set_speed(1, 4.0))
	t.near(clock.speed, 4.0, 1e-6, "set_speed x4")
	t.check(not clock.paused, "осознанная смена скорости снимает паузу")
	session.commands.execute(Command.make_time_set_speed(1, 3.0))
	t.near(clock.speed, 4.0, 1e-6, "set_speed притягивает к ближайшей ступени (3 -> x4)")
	session.commands.execute(Command.make_time_set_speed(1, 0.1))
	t.near(clock.speed, 1.0, 1e-6, "set_speed притягивает к ближайшей ступени (0.1 -> x1)")

	# Стрелки: шаг вверх/вниз по ступеням.
	session.commands.execute(Command.make_time_speed_up(1))
	t.near(clock.speed, 2.0, 1e-6, "стрелка «быстрее»: x1 -> x2")
	session.commands.execute(Command.make_time_speed_up(1))
	t.near(clock.speed, 4.0, 1e-6, "стрелка «быстрее»: x2 -> x4")
	session.commands.execute(Command.make_time_speed_up(1))
	t.near(clock.speed, 4.0, 1e-6, "выше x4 скорость не растёт")
	session.commands.execute(Command.make_time_speed_down(1))
	t.near(clock.speed, 2.0, 1e-6, "стрелка «медленнее»: x4 -> x2")

	# Стрелка снимает паузу (как в HOI: шаг скорости продолжает игру).
	clock.set_paused(true)
	session.commands.execute(Command.make_time_speed_up(1))
	t.check(not clock.paused, "шаг скорости снимает паузу")
	t.near(clock.speed, 4.0, 1e-6, "после шага скорости — x4")

	# Неизвестное действие — явный отказ, часы не меняются.
	var bad: Dictionary = session.commands.execute(Command.make_time_set_speed(1, 2.0))
	t.check(bool(bad.get("ok", false)), "корректная команда скорости принята")
	clock.set_paused(false)
	clock.set_speed(2.0)
	var unknown: Command = Command.new()
	unknown.type = Command.TIME_CONTROL
	unknown.player = 1
	unknown.params["action"] = "warp"
	var bad_res: Dictionary = session.commands.execute(unknown)
	t.check(not bool(bad_res.get("ok", true)), "неизвестное действие темпом -> отказ")
	t.near(clock.speed, 2.0, 1e-6, "после отказа скорость не изменилась")

	# Команда сериализуется (для сети/реплеев) вместе с параметрами.
	var c: Command = Command.make_time_set_speed(2, 4.0)
	var c2: Command = Command.from_dict(c.to_dict())
	t.equal(c2.type, Command.TIME_CONTROL, "round-trip TIME_CONTROL: тип")
	t.equal(c2.player, 2, "round-trip TIME_CONTROL: игрок")
	t.equal(String(c2.params.get("action", "")), Command.TIME_SET_SPEED, "round-trip TIME_CONTROL: действие")
	t.near(float(c2.params.get("speed", 0.0)), 4.0, 1e-6, "round-trip TIME_CONTROL: скорость")

	# Скорость реально влияет на число тиков за кадр.
	var w_a: GameSession = GameSession.new(20261225, data)
	w_a.commands.execute(Command.make_time_set_speed(1, 1.0))
	var ticks_x1: int = w_a.update(0.4)
	var w_b: GameSession = GameSession.new(20261225, data)
	w_b.commands.execute(Command.make_time_set_speed(1, 4.0))
	var ticks_x4: int = w_b.update(0.4)
	t.check(ticks_x4 > ticks_x1, "x4 даёт больше тиков за кадр, чем x1 (x1=%d, x4=%d)" % [ticks_x1, ticks_x4])

	# Пауза останавливает тики.
	var w_c: GameSession = GameSession.new(20261225, data)
	w_c.commands.execute(Command.make_time_pause(1))
	t.equal(w_c.update(0.4), 0, "на паузе тиков нет")

	# Один и тот же объект часов виден из мира (симуляция читает его же).
	t.check(w_c.world.clock.paused, "часы мира — источник истины для темпа")

	return t.finish()


# ---------------------------------------------------------------- Фракции

static func _test_factions() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Фракции")

	var ids: Array[String] = data.faction_ids()
	t.equal(ids, ["dwarf", "human", "orc"] as Array[String], "три фракции: дворфы, люди, орки")
	t.equal(data.faction_title("human"), "Люди", "название фракции human")
	t.equal(data.faction_title("dwarf"), "Дворфы", "название фракции dwarf")
	t.equal(data.faction_title("orc"), "Орки", "название фракции orc")

	for fid: String in ids:
		var entry: Dictionary = data.faction_entry(fid)
		t.check(String(entry.get("description", "")) != "", "у фракции %s есть описание" % fid)
		var bonus: Dictionary = entry.get("bonus", {}) as Dictionary
		t.check(not bonus.is_empty() and String(bonus.get("text", "")) != "", "у фракции %s описан бонус" % fid)

	# Цвета фракций читаются как Color.
	var human_color: Color = data.faction_color("human")
	t.check(human_color.a > 0.9, "цвет фракции — непрозрачный Color")

	# Бонусы пока ВЫКЛЮЧЕНЫ (включаются позже) — это часть договорённости.
	t.check(not data.faction_bonuses_active(), "бонусы фракций пока не активны")

	# Неизвестная фракция не ломает getter-ы.
	t.check(data.faction_entry("nope").is_empty(), "неизвестная фракция -> пустая запись")
	t.equal(data.faction_title("nope"), "nope", "неизвестная фракция -> id как название")
	return t.finish()


# ---------------------------------------------------------------- Настройки

static func _test_settings() -> bool:
	var t: MiniTest = MiniTest.new("Настройки (GameSettings)")

	# Санитайзер ника.
	t.equal(GameSettings.sanitize_nickname("  Вася  "), "Вася", "ник обрезается по краям")
	t.equal(GameSettings.sanitize_nickname(""), "Игрок", "пустой ник заменяется на 'Игрок'")
	t.equal(GameSettings.sanitize_nickname("   "), "Игрок", "ник из пробелов заменяется на 'Игрок'")
	t.equal(GameSettings.sanitize_nickname("А".repeat(40)).length(), 20, "ник ограничен 20 символами")

	# Зажим громкости.
	var s: GameSettings = GameSettings.new()
	s.master_volume = 5.0
	s.music_volume = -1.0
	s.sfx_volume = 0.5
	s.sanitize()
	t.near(s.master_volume, 1.0, 1e-6, "громкость > 1 зажата до 1")
	t.near(s.music_volume, 0.0, 1e-6, "громкость < 0 зажата до 0")
	t.near(s.sfx_volume, 0.5, 1e-6, "корректная громкость не меняется")

	# Сохранение и загрузка через ConfigFile (временный файл внутри проекта).
	s.master_volume = 0.3
	s.music_volume = 0.4
	s.sfx_volume = 0.7
	s.fullscreen = true
	s.nickname = "Тест"
	s.faction = "orc"
	s.save_to(TMP_SETTINGS)

	var loaded: GameSettings = GameSettings.new()
	loaded.load_from(TMP_SETTINGS)
	t.near(loaded.master_volume, 0.3, 1e-6, "загрузка: общая громкость")
	t.near(loaded.music_volume, 0.4, 1e-6, "загрузка: музыка")
	t.near(loaded.sfx_volume, 0.7, 1e-6, "загрузка: эффекты")
	t.check(loaded.fullscreen, "загрузка: полноэкранный режим")
	t.equal(loaded.nickname, "Тест", "загрузка: ник")
	t.equal(loaded.faction, "orc", "загрузка: фракция")

	# Загрузка отсутствующего файла не падает и оставляет значения по умолчанию.
	var fresh: GameSettings = GameSettings.new()
	fresh.load_from("res://tests/__no_such_settings__.cfg")
	t.equal(fresh.nickname, "Игрок", "нет файла -> значения по умолчанию")
	t.near(fresh.master_volume, 0.8, 1e-6, "нет файла -> громкость по умолчанию")

	# apply() в headless безопасен (AudioServer / DisplayServer).
	loaded.apply()
	t.check(true, "apply() выполняется без ошибок в headless")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_SETTINGS))
	return t.finish()


# ---------------------------------------------------------------- Лобби

static func _test_lobby_state() -> bool:
	var t: MiniTest = MiniTest.new("Лобби (LobbyState)")

	var lobby: LobbyState = LobbyState.new()
	t.equal(lobby.count(), 0, "новое лобби пустое")
	t.check(not lobby.can_start(), "пустое лобби стартовать нельзя")
	t.check(lobby.host() == null, "в пустом лобби нет хоста")

	var host: LobbyPlayer = lobby.add_player("Хост", "human", true, true)
	t.check(host != null and host.is_host and host.local, "хост добавлен и помечен")
	t.equal(lobby.count(), 1, "в лобби один игрок")
	t.equal(lobby.host().nickname, "Хост", "host() возвращает хоста")

	var guest: LobbyPlayer = lobby.add_player("Гость", "orc", false, false)
	t.check(guest != null and not guest.is_host, "второй игрок добавлен")
	t.check(not lobby.can_start(), "пока не все готовы — стартовать нельзя")

	lobby.set_faction(guest.id, "dwarf")
	t.equal(lobby.get_player(guest.id).faction, "dwarf", "смена фракции применяется")
	t.check(not lobby.set_faction(9999, "human"), "смена фракции несуществующего игрока -> false")

	lobby.set_ready(host.id, true)
	t.check(not lobby.all_ready(), "готовность не всех — all_ready() == false")
	t.check(not lobby.can_start(), "один готов — стартовать ещё нельзя")
	lobby.set_ready(guest.id, true)
	t.check(lobby.all_ready(), "все готовы")
	t.check(lobby.can_start(), "когда все готовы — можно стартовать")

	# Лимит на 4 игрока.
	lobby.add_player("Третий", "orc", false, false)
	lobby.add_player("Четвёртый", "human", false, false)
	t.equal(lobby.count(), LobbyState.MAX_PLAYERS, "лобби вмещает 4 игроков")
	var overflow: LobbyPlayer = lobby.add_player("Пятый", "human", false, false)
	t.check(overflow == null, "пятый игрок не добавляется")

	# Удаление игрока.
	t.check(lobby.remove_player(guest.id), "удаление игрока")
	t.equal(lobby.count(), LobbyState.MAX_PLAYERS - 1, "после удаления игроков меньше")
	t.check(not lobby.remove_player(9999), "удаление несуществующего -> false")

	# Использованные фракции (без повторов).
	var used: Array[String] = lobby.factions_used()
	t.check(used.has("human") and used.has("orc"), "factions_used() перечисляет выбранные фракции")
	t.check(used.size() <= lobby.count(), "factions_used() без дублей")
	return t.finish()


# ---------------------------------------------------------------- Экраны (дымовой тест)

## Добавить экран в дерево и гарантировать, что его _ready() выполнился.
## В SceneTree-скрипте тесты идут в _initialize(), до старта главного цикла,
## поэтому движок сам _ready() не вызывает — вызываем вручную.
static func _attach(host: Window, node: Control) -> void:
	host.add_child(node)
	if not node.is_node_ready():
		node._ready()


static func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text.begins_with(text):
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


static func _collect_button_texts(node: Node, out: Array[String]) -> void:
	if node is Button:
		out.append((node as Button).text)
	for child: Node in node.get_children():
		_collect_button_texts(child, out)


static func _test_screens(tree_root: Window) -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Экраны меню (дымовой тест)")

	# --- Главное меню ---
	var menu: MainMenuScreen = MainMenuScreen.new()
	_attach(tree_root, menu)
	var labels: Array[String] = []
	_collect_button_texts(menu, labels)
	t.check(labels.has("Одиночная игра"), "меню: кнопка 'Одиночная игра'")
	t.check(labels.has("Кооператив"), "меню: кнопка 'Кооператив'")
	t.check(labels.has("Настройки"), "меню: кнопка 'Настройки'")
	t.check(labels.has("Выход"), "меню: кнопка 'Выход'")

	# Сигнал «Одиночная игра» доходит до подписчика.
	var fired: Array[bool] = [false]
	menu.single_player_pressed.connect(func() -> void: fired[0] = true)
	var single_btn: Button = _find_button(menu, "Одиночная игра")
	if single_btn != null:
		single_btn.pressed.emit()
	t.check(fired[0], "меню: нажатие 'Одиночная игра' испускает сигнал")
	tree_root.remove_child(menu)
	menu.queue_free()

	# --- Настройки ---
	var settings: GameSettings = GameSettings.new()
	settings.nickname = "Тестер"
	settings.faction = "dwarf"
	var settings_screen: SettingsScreen = SettingsScreen.new()
	settings_screen.setup(settings, data)
	_attach(tree_root, settings_screen)
	var s_labels: Array[String] = []
	_collect_button_texts(settings_screen, s_labels)
	t.check(s_labels.has("Сохранить"), "настройки: кнопка 'Сохранить'")
	t.check(s_labels.has("Назад"), "настройки: кнопка 'Назад'")
	t.check(settings_screen._faction_picker != null and settings_screen._faction_picker.item_count == data.faction_ids().size(),
		"настройки: в списке фракций столько же пунктов, сколько фракций в данных")
	tree_root.remove_child(settings_screen)
	settings_screen.queue_free()

	# --- Меню кооператива ---
	var coop: CoopScreen = CoopScreen.new()
	coop.setup(settings)
	_attach(tree_root, coop)
	var c_labels: Array[String] = []
	_collect_button_texts(coop, c_labels)
	t.check(c_labels.has("Создать лобби"), "кооператив: кнопка 'Создать лобби'")
	t.check(c_labels.has("Подключиться"), "кооператив: кнопка 'Подключиться'")
	var coop_nick: Array[String] = [""]
	coop.host_requested.connect(func(n: String) -> void: coop_nick[0] = n)
	var host_btn: Button = _find_button(coop, "Создать лобби")
	if host_btn != null:
		host_btn.pressed.emit()
	t.equal(coop_nick[0], "Тестер", "кооператив: 'Создать лобби' передаёт ник из настроек")
	tree_root.remove_child(coop)
	coop.queue_free()

	# --- Лобби ---
	var lobby: LobbyState = LobbyState.new()
	var me: LobbyPlayer = lobby.add_player("Тестер", "dwarf", true, true)
	var lobby_screen: LobbyScreen = LobbyScreen.new()
	lobby_screen.setup(lobby, data, me.id)
	_attach(tree_root, lobby_screen)
	lobby_screen.refresh()
	var l_labels: Array[String] = []
	_collect_button_texts(lobby_screen, l_labels)
	t.check(l_labels.has("Начать игру"), "лобби: кнопка 'Начать игру'")
	t.check(l_labels.has("Готов"), "лобби: кнопка 'Готов'")
	t.check(l_labels.has("Назад"), "лобби: кнопка 'Назад'")
	t.check(lobby_screen._start_btn.disabled, "лобби: 'Начать игру' выключена, пока не все готовы")

	# Второй игрок (заглушка) ещё не готов — старт должен оставаться выключенным.
	var bot: LobbyPlayer = lobby.add_player("Игрок 2", "orc", false, false)
	lobby_screen.refresh()
	t.check(lobby_screen._start_btn.disabled, "лобби: есть неготовый игрок — старт выключен")

	# Готовность и старт через сигналы экрана.
	var start_fired: Array[bool] = [false]
	lobby_screen.start_requested.connect(func() -> void: start_fired[0] = true)
	var ready_btn: Button = _find_button(lobby_screen, "Готов")
	if ready_btn != null:
		ready_btn.pressed.emit()
	t.check(lobby.players[0].ready, "лобби: кнопка 'Готов' меняет готовность в модели")
	t.check(lobby_screen._start_btn.disabled, "лобби: старт недоступен, пока есть неготовый игрок")

	# Второй игрок тоже готов — старт становится доступен.
	bot.ready = true
	lobby_screen.refresh()
	t.check(not lobby_screen._start_btn.disabled, "лобби: когда все готовы, 'Начать игру' активна")
	var start_btn: Button = _find_button(lobby_screen, "Начать игру")
	if start_btn != null:
		start_btn.pressed.emit()
	t.check(start_fired[0], "лобби: 'Начать игру' испускает start_requested")
	tree_root.remove_child(lobby_screen)
	lobby_screen.queue_free()

	# --- Игровой экран ---
	var session: GameSession = GameSession.new(20261225, data)
	var game_screen: GameScreen = GameScreen.new()
	game_screen.setup(session)
	_attach(tree_root, game_screen)
	t.check(game_screen.sector_id == session.world.planet.capital_sector_id, "игра: открыт столичный сектор")
	t.check(game_screen._hud_label != null, "игра: HUD создан")
	var g_labels: Array[String] = []
	_collect_button_texts(game_screen, g_labels)
	t.check(g_labels.has("В меню"), "игра: кнопка 'В меню'")
	var to_menu: Array[bool] = [false]
	game_screen.menu_requested.connect(func() -> void: to_menu[0] = true)
	game_screen._unhandled_input(_key_event(KEY_ESCAPE))
	t.check(to_menu[0], "игра: Esc возвращает в меню")
	# Пауза по пробелу: идёт через слой команд (общий темп для всех игроков),
	# поэтому очередь надо обработать — как это делает session.update().
	game_screen._unhandled_input(_key_event(KEY_SPACE))
	session.commands.process_queue()
	t.check(session.clock.paused, "игра: Space ставит паузу (через TIME_CONTROL)")
	# Снятие паузы тем же путём.
	game_screen._unhandled_input(_key_event(KEY_SPACE))
	session.commands.process_queue()
	t.check(not session.clock.paused, "игра: повторный Space снимает паузу")
	# Стрелка скорости: [=] быстрее, [−] медленнее.
	game_screen._unhandled_input(_key_event(KEY_EQUAL))
	session.commands.process_queue()
	t.near(session.clock.speed, 2.0, 1e-6, "игра: [=] ускоряет до x2")
	game_screen._unhandled_input(_key_event(KEY_MINUS))
	session.commands.process_queue()
	t.near(session.clock.speed, 1.0, 1e-6, "игра: [-] замедляет обратно до x1")
	tree_root.remove_child(game_screen)
	game_screen.queue_free()

	return t.finish()


static func _key_event(keycode: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	return ev
