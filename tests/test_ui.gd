class_name TestUi
extends RefCounted
## Тесты этапа 3: фракции в данных, настройки (GameSettings), лобби (LobbyState)
## и «дымовой» тест экранов меню: экраны должны собираться без ошибок и
## показывать нужные кнопки.

const TMP_SETTINGS: String = "res://tests/tmp_settings.cfg"
const HudFx = preload("res://scripts/ui/hud_fx.gd")
const PlanetTiles = preload("res://scripts/ui/planet_tiles.gd")


static func run_all(tree_root: Window) -> bool:
	var ok: bool = true
	ok = _test_factions() and ok
	ok = _test_settings() and ok
	ok = _test_lobby_state() and ok
	ok = _test_shared_time() and ok
	ok = _test_screens(tree_root) and ok
	ok = _test_selection_model() and ok
	ok = _test_unit_orders() and ok
	ok = _test_icons() and ok
	ok = _test_control_scheme(tree_root) and ok
	ok = await _test_stage_v_ux(tree_root) and ok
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
	_flush_commands(session)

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
	var b: Button = node as Button
	if b != null:
		out.append(b.text)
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
	t.check(g_labels.has("Карта"), "игра: кнопка 'Карта' (новый HUD)")
	var to_menu: Array[bool] = [false]
	game_screen.menu_requested.connect(func() -> void: to_menu[0] = true)
	game_screen._unhandled_input(_key_event(KEY_ESCAPE))
	t.check(to_menu[0], "игра: Esc возвращает в меню")
	# Пауза по пробелу: идёт через слой команд (общий темп для всех игроков),
	# поэтому очередь надо обработать — как это делает session.update().
	game_screen._unhandled_input(_key_event(KEY_SPACE))
	_flush_commands(session)
	t.check(session.clock.paused, "игра: Space ставит паузу (через TIME_CONTROL)")
	# Снятие паузы тем же путём.
	game_screen._unhandled_input(_key_event(KEY_SPACE))
	_flush_commands(session)
	t.check(not session.clock.paused, "игра: повторный Space снимает паузу")
	# Стрелка скорости: [=] быстрее, [−] медленнее.
	game_screen._unhandled_input(_key_event(KEY_EQUAL))
	_flush_commands(session)
	t.near(session.clock.speed, 2.0, 1e-6, "игра: [=] ускоряет до x2")
	game_screen._unhandled_input(_key_event(KEY_MINUS))
	_flush_commands(session)
	t.near(session.clock.speed, 1.0, 1e-6, "игра: [-] замедляет обратно до x1")
	tree_root.remove_child(game_screen)
	game_screen.queue_free()

	return t.finish()


static func _key_event(keycode: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	return ev


# ---------------------------------------------------------------- Этап 4: выделение и группы

static func _test_selection_model() -> bool:
	var t: MiniTest = MiniTest.new("Выделение, группы, закладки, подгруппы")

	var sm: SelectionModel = SelectionModel.new()
	t.check(sm.is_empty(), "новая модель: ничего не выбрано")

	sm.select_units([3, 1, 2, 1])
	t.equal(sm.count(), 3, "выбор без дублей")
	t.check(sm.has_unit(1) and sm.has_unit(3), "выбранные юниты в модели")

	sm.add_units([4])
	t.equal(sm.count(), 4, "add_units дополняет выделение")
	sm.toggle_unit(4)
	t.check(not sm.has_unit(4), "toggle снимает выделение")
	sm.toggle_unit(4)
	t.equal(sm.count(), 4, "toggle возвращает юнита")

	# Группы: Ctrl+цифра назначает, Shift+цифра добавляет.
	sm.clear()
	sm.select_units([1, 2])
	sm.assign_group(1, sm.selected)
	t.equal(sm.group_of(1), [1, 2] as Array[int], "Ctrl+1: группа из выбранных")
	sm.select_units([5])
	sm.add_to_group(1, sm.selected)
	t.equal(sm.group_of(1), [1, 2, 5] as Array[int], "Shift+1: добавление к группе")
	sm.add_to_group(1, [5, 6])
	t.equal(sm.group_of(1), [1, 2, 5, 6] as Array[int], "повторное добавление без дублей")
	sm.clear()
	var picked: Array[int] = sm.select_group(1)
	t.equal(picked, [1, 2, 5, 6] as Array[int], "цифра 1: выбор группы")
	t.equal(sm.count(), 4, "выделение стало группой")
	t.check(sm.select_group(9).is_empty(), "пустая группа -> пустой выбор")
	t.check(not sm.has_group(9), "has_group для пустой группы = false")
	# Замена группы.
	sm.assign_group(2, [7])
	t.equal(sm.group_of(2), [7] as Array[int], "назначение новой группы")
	# Мусорные номера не ломают модель.
	sm.assign_group(0, [1])
	t.check(not sm.has_group(0), "группа 0 не создаётся")

	# prune убирает погибших.
	sm.select_units([1, 2])
	sm.groups[3] = [1, 2] as Array[int]
	sm.prune({1: "u1"})
	t.equal(sm.selected, [1] as Array[int], "prune убирает несуществующих из выделения")
	t.equal(sm.group_of(3), [1] as Array[int], "prune чистит и группы")

	# Закладки камеры.
	t.check(not sm.has_bookmark(2), "закладки ещё нет")
	sm.save_bookmark(2, 3, Vector2(10, -5), 1.25)
	t.check(sm.has_bookmark(2), "закладка сохранена")
	var bm: Dictionary = sm.bookmark(2)
	t.equal(int(bm.get("sector", -1)), 3, "закладка: сектор")
	t.near(float(bm.get("zoom", 0.0)), 1.25, 1e-6, "закладка: масштаб")

	# Подгруппы (Tab): два типа юнитов в выделении.
	sm.select_units([1, 2, 3])
	var type_of: Dictionary = {1: "settler", 2: "settler", 3: "scout"}
	var sub: Array[int] = sm.cycle_subgroup(type_of)
	t.equal(sm.subgroup_count(), 2, "две подгруппы в выделении")
	t.equal(sub, [1, 2] as Array[int], "Tab: первая подгруппа — первый тип")
	var sub2: Array[int] = sm.cycle_subgroup(type_of)
	t.equal(sub2, [3] as Array[int], "Tab: следующая подгруппа")
	var sub3: Array[int] = sm.cycle_subgroup(type_of)
	t.equal(sub3, [1, 2] as Array[int], "Tab: по кругу обратно")
	# Один тип — Tab ничего не меняет.
	sm.select_units([1, 2])
	t.equal(sm.cycle_subgroup(type_of), [1, 2] as Array[int], "один тип: Tab не меняет выделение")
	return t.finish()


# ---------------------------------------------------------------- Этап 4: приказы движения

## Прогнать тики, пока очередь команд не опустеет: команды исполняются на своём
## execute_tick = issued_tick + input_delay (раздел 2.2), а не в момент нажатия.
static func _flush_commands(session: GameSession) -> void:
	var guard: int = 0
	while session.world.command_queue.has_pending() and guard < 256:
		session.step_ticks(1)
		guard += 1


static func _flat_session() -> GameSession:
	# Мир из одного плоского сектора 12x12: удобно для проверки приказов.
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(20261225, data)
	var sector: Sector = Sector.new()
	sector.id = 0
	sector.width = 12
	sector.height = 12
	sector.biome = "plains"
	for y: int in range(12):
		for x: int in range(12):
			var c: SectorCell = SectorCell.new()
			c.x = x
			c.y = y
			c.terrain = "land"
			c.height = 1
			c.passable = true
			sector.cells.append(c)
	session.world.planet.sectors = [sector] as Array[Sector]
	session.world.planet.capital_sector_id = 0
	session.world.planet.capital_cell = Vector2i(1, 1)
	session.world.units.clear()
	session.world.colonies.clear()
	session.world.stockpiles.clear()
	session.world.research.clear()
	session.world.techs.clear()
	session.world.production.clear()
	session.world.work_tasks.clear()
	session.world.buildings.clear()
	session.world.command_queue.clear()
	session.world.explored.clear()
	session.world.loot_cooldowns.clear()
	session.world.alliances.clear()
	return session


static func _test_unit_orders() -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Приказы: атака-марш, удержание, очередь (Shift)")

	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var cmds: CommandProcessor = session.commands

	var u: Unit = w.spawn_unit(1, 0, Vector2i(1, 1))
	var target: Vector2i = Vector2i(9, 9)

	# Атака-марш: юнит идёт, приказ помечен ORDER_ATTACK_MOVE.
	var res: Dictionary = cmds.execute(Command.make_attack_move(1, [u.id], target))
	t.check(bool(res.get("ok", false)), "ATTACK_MOVE принимается")
	t.equal(u.order_kind, Unit.ORDER_ATTACK_MOVE, "приказ движения помечен как атака-марш")
	t.check(u.is_moving(), "юнит получил путь")
	t.check(not u.is_idle(), "идущий юнит не бездействует")

	# Shift-очередь: второй и третий приказы не заменяют первый, а встают в очередь.
	var q1: Dictionary = cmds.execute(Command.make_move(1, [u.id], Vector2i(9, 1), true))
	t.check(bool(q1.get("ok", false)), "Shift+движение: приказ в очередь")
	t.equal(int(q1.get("queued", 0)), 1, "Shift+движение: поставлен в очередь, а не выполняется")
	t.equal(u.order_kind, Unit.ORDER_ATTACK_MOVE, "текущий приказ не заменён")
	t.equal(u.order_queue.size(), 1, "в очереди один приказ")
	cmds.execute(Command.make_hold_position(1, [u.id], true))
	t.equal(u.order_queue.size(), 2, "Shift+H добавляет удержание в очередь")

	# Прогоняем тики: юнит проходит первую точку, затем вторую, затем встаёт на HOLD.
	var tick_dt: float = 1.0 / float(data.tick_rate())
	var guard: int = 0
	var route: Array[Vector2i] = []
	while guard < 4000 and (u.is_moving() or not u.order_queue.is_empty()):
		session.sim.step(tick_dt)
		guard += 1
		if route.is_empty() or route[route.size() - 1] != u.cell:
			route.append(u.cell)
	t.equal(u.cell, Vector2i(9, 1), "юнит дошёл до второй точки из очереди")
	t.equal(u.order_kind, Unit.ORDER_HOLD, "последний приказ очереди — удержание")
	t.check(not u.is_moving(), "после HOLD юнит стоит")
	t.check(guard < 4000, "цепочка приказов завершилась за разумное время")

	# Удержание: юнит не двигается даже по следующему обычному приказу? Нет —
	# обычный (не Shift) приказ заменяет удержание, а сам HOLD не даёт пути.
	cmds.execute(Command.make_hold_position(1, [u.id]))
	t.check(not u.is_moving(), "HOLD: юнит стоит на месте")
	t.equal(u.order_kind, Unit.ORDER_HOLD, "HOLD: приказ удержания выставлен")
	t.check(not u.is_idle(), "юнит на HOLD не считается бездействующим")

	# STOP снимает всё: путь, работу, очередь и удержание.
	cmds.execute(Command.make_move(1, [u.id], Vector2i(1, 1), true))
	cmds.execute(Command.make_stop(1, [u.id]))
	t.check(not u.is_moving(), "STOP останавливает юнита")
	t.equal(u.order_kind, Unit.ORDER_NONE, "STOP сбрасывает приказ")
	t.check(u.order_queue.is_empty(), "STOP очищает очередь")
	t.check(u.is_idle(), "после STOP юнит свободен (F1 его найдёт)")

	# Обычный (без Shift) приказ движения заменяет очередь.
	cmds.execute(Command.make_move(1, [u.id], Vector2i(9, 9)))
	cmds.execute(Command.make_move(1, [u.id], Vector2i(1, 9), true))
	t.equal(u.order_queue.size(), 1, "в очереди один приказ")
	cmds.execute(Command.make_move(1, [u.id], Vector2i(9, 1)))
	t.check(u.order_queue.is_empty(), "новый приказ без Shift очищает очередь")
	t.equal(u.order_kind, Unit.ORDER_MOVE, "обычный приказ движения — ORDER_MOVE")

	# ATTACK по-прежнему честно отказывает (бой — этап 3).
	var atk: Dictionary = cmds.execute(Command.make_attack(1, [u.id], 0))
	t.check(not bool(atk.get("ok", true)), "ATTACK всё ещё заглушка этапа 3")

	# Сериализация новых команд.
	var am: Command = Command.make_attack_move(1, [u.id], Vector2i(3, 4), true)
	var am2: Command = Command.from_dict(am.to_dict())
	t.equal(am2.type, Command.ATTACK_MOVE, "round-trip ATTACK_MOVE: тип")
	t.check(bool(am2.params.get("append", false)), "round-trip ATTACK_MOVE: флаг Shift")
	var hp: Command = Command.make_hold_position(1, [u.id])
	t.equal(Command.from_dict(hp.to_dict()).type, Command.HOLD_POSITION, "round-trip HOLD_POSITION: тип")

	# Чужими юнитами командовать нельзя и для новых приказов.
	var not_mine: Dictionary = cmds.execute(Command.make_attack_move(99, [u.id], Vector2i(2, 2)))
	t.equal(String(not_mine.get("reason", "")), "not_owner", "ATTACK_MOVE чужим юнитам -> 'not_owner'")
	return t.finish()


# ---------------------------------------------------------------- Этап 4: иконки

static func _test_icons() -> bool:
	var t: MiniTest = MiniTest.new("Иконки фракций (assets/icons)")

	t.equal(IconLibrary.folder_for("human"), "humans", "фракция human -> папка humans")
	t.equal(IconLibrary.folder_for("dwarf"), "dwarves", "фракция dwarf -> папка dwarves")
	t.equal(IconLibrary.folder_for("orc"), "orcs", "фракция orc -> папка orcs")

	for fid: String in ["human", "dwarf", "orc"]:
		var tex_attack: Texture2D = IconLibrary.texture(fid, "icon_attack")
		t.check(tex_attack != null, "у фракции %s есть иконка атаки" % fid)
		var tex_logo: Texture2D = IconLibrary.texture(fid, "logo_faction_" + IconLibrary.folder_for(fid))
		t.check(tex_logo != null, "у фракции %s есть логотип" % fid)
		t.check(IconLibrary.texture(fid, "icon_skill_crafting") != null, "у фракции %s есть иконка ремесла" % fid)
		t.check(IconLibrary.texture(fid, "ui_health_bar") != null, "у фракции %s есть полоска здоровья" % fid)

	# Подмена по смыслу: у дворфов нет icon_pickup — берём icon_skill_construction.
	var dwarf_pickup: Texture2D = IconLibrary.texture("dwarf", "icon_pickup")
	t.check(dwarf_pickup != null, "icon_pickup для дворфов подменяется доступной иконкой")
	# Нет такой иконки нигде — null, без ошибок.
	t.check(IconLibrary.texture("human", "icon_does_not_exist") == null, "неизвестная иконка -> null")
	# Все иконки из сетки приказов существуют для каждой фракции.
	for entry: Dictionary in GameScreen.COMMAND_GRID:
		var icon_name: String = String(entry.get("icon", ""))
		for fid: String in ["human", "dwarf", "orc"]:
			t.check(IconLibrary.texture(fid, icon_name) != null,
				"сетка приказов: иконка %s есть у фракции %s" % [icon_name, fid])
	return t.finish()


# ---------------------------------------------------------------- Этап 4: схема управления на экране

static func _key_event_mod(keycode: Key, ctrl: bool = false, shift: bool = false) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.pressed = true
	ev.ctrl_pressed = ctrl
	ev.shift_pressed = shift
	return ev


static func _test_control_scheme(tree_root: Window) -> bool:
	var data: GameData = GameData.get_instance()
	var t: MiniTest = MiniTest.new("Схема управления (этап 4)")

	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var u1: Unit = w.spawn_colonist(1, 0, Vector2i(1, 1), data)
	var u2: Unit = w.spawn_colonist(1, 0, Vector2i(2, 1), data)
	u1.type_id = "settler"
	u2.type_id = "settler"

	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "dwarf")
	_attach(tree_root, screen)
	t.equal(screen.faction_id, "dwarf", "экран получает фракцию игрока (набор иконок)")
	t.check(screen._command_bar != null, "нижняя панель приказов создана")
	var bar_buttons: Dictionary = screen._command_bar._buttons
	t.check(bar_buttons.has("attack_move") and bar_buttons.has("move") and bar_buttons.has("stop") and bar_buttons.has("hold") and bar_buttons.has("patrol"), "в нижней панели все 5 основных приказов")
	var b_attack: Button = bar_buttons.get("attack_move", null) as Button
	t.check(b_attack != null and b_attack.tooltip_text.find("Атака") >= 0, "кнопка атака-марша подписана")
	# Этап В: WASD освобождены для камеры; Q/E/R/F/Z/X/C/V остаются приказами.
	t.equal(String(GameScreen.COMMAND_GRID[0].get("hotkey", "")), "Q", "горячая клавиша добычи — Q")
	t.equal(String(GameScreen.COMMAND_GRID[4].get("hotkey", "")), "", "у атака-марша больше нет клавиши A (WASD — камера)")
	t.equal(String(GameScreen.COMMAND_GRID[8].get("hotkey", "")), "Z", "горячая клавиша свободного рабочего — Z")
	for code_v: int in [KEY_W, KEY_A, KEY_S, KEY_D]:
		t.equal(screen._command_for_key(code_v), "", "WASD не запускает старую RTS-команду (%s)" % OS.get_keycode_string(code_v as Key))

	# --- Выделение: клик по юниту ---
	var center1: Vector2 = screen._cell_center(w.get_sector(0), u1.cell)
	screen._finish_left_press(center1, false, false)
	t.equal(screen.selection.count(), 1, "ЛКМ по юниту: выбран один")
	t.check(screen.selection.has_unit(u1.id), "выбран именно этот юнит")

	# Shift+клик — добавить.
	var center2: Vector2 = screen._cell_center(w.get_sector(0), u2.cell)
	screen._finish_left_press(center2, true, false)
	t.equal(screen.selection.count(), 2, "Shift+ЛКМ добавляет к выделению")

	# Ctrl+ЛКМ — все того же типа на экране.
	screen.selection.clear()
	screen._finish_left_press(center1, false, false)
	screen._finish_left_press(center2, false, true)
	t.equal(screen.selection.count(), 2, "Ctrl+ЛКМ: все юниты того же типа")

	# --- Приказы с клавиатуры ---
	# Кнопка «Атака» + ЛКМ: режим атака-марша, клик по клетке — команда ATTACK_MOVE.
	screen.selection.select_units([u1.id, u2.id])
	screen._run_command("attack_move", false)
	t.equal(screen._target_mode, "attack_move", "«Атака» включает режим атака-марша")
	screen._finish_left_press(screen._cell_center(w.get_sector(0), Vector2i(8, 8)), false, false)
	t.equal(screen._target_mode, "", "после клика режим цели сбрасывается")
	_flush_commands(session)
	t.equal(u1.order_kind, Unit.ORDER_ATTACK_MOVE, "атака-марш+ЛКМ: юнит получил приказ")
	t.check(u1.is_moving(), "атака-марш+ЛКМ: юнит идёт")
	t.equal(u2.order_kind, Unit.ORDER_ATTACK_MOVE, "атака-марш+ЛКМ: приказ на всех выделенных")

	# Shift+атака-марш + ЛКМ: второй приказ уходит в очередь.
	screen._run_command("attack_move", true)
	screen._finish_left_press(screen._cell_center(w.get_sector(0), Vector2i(2, 8)), false, false)
	_flush_commands(session)
	t.equal(u1.order_queue.size(), 1, "Shift+приказ: очередь")

	# M — обычное движение (без боя).
	screen._unhandled_input(_key_event(KEY_M))
	t.equal(screen._target_mode, "move", "M включает режим движения")
	screen._finish_left_press(screen._cell_center(w.get_sector(0), Vector2i(6, 6)), false, false)
	_flush_commands(session)
	t.equal(u1.order_kind, Unit.ORDER_MOVE, "M+ЛКМ: приказ движения без боя")

	# H — удержание позиции.
	screen._unhandled_input(_key_event(KEY_H))
	_flush_commands(session)
	t.equal(u1.order_kind, Unit.ORDER_HOLD, "H: удержание позиции")
	t.check(not u1.is_moving(), "H: юнит остановлен")

	# Стоп — кнопкой/командой (S теперь движение камеры).
	screen._run_command("stop", false)
	_flush_commands(session)
	t.equal(u1.order_kind, Unit.ORDER_NONE, "Стоп: приказ сброшен")
	t.check(u1.is_idle(), "Стоп: юнит свободен")

	# P — патруль: две точки (своя клетка и цель).
	screen._unhandled_input(_key_event(KEY_P))
	t.equal(screen._target_mode, "patrol", "P включает режим патруля")
	screen._finish_left_press(screen._cell_center(w.get_sector(0), Vector2i(7, 5)), false, false)
	_flush_commands(session)
	t.check(u1.patrol_points.size() >= 2, "P+ЛКМ: задан патруль (2+ точки)")

	# --- Этап В: 1 / 2 / 3 — скорость времени ---
	screen._unhandled_input(_key_event(KEY_3))
	_flush_commands(session)
	t.near(session.clock.speed, 4.0, 1e-6, "3 включает скорость x4")
	screen._unhandled_input(_key_event(KEY_2))
	_flush_commands(session)
	t.near(session.clock.speed, 2.0, 1e-6, "2 включает скорость x2")
	screen._unhandled_input(_key_event(KEY_1))
	_flush_commands(session)
	t.near(session.clock.speed, 1.0, 1e-6, "1 включает скорость x1")

	# --- Контрольные группы: Ctrl/Shift+1..9 назначают, 4..9 выбирают (1..3 — скорость) ---
	screen.selection.select_units([u1.id, u2.id])
	screen._unhandled_input(_key_event_mod(KEY_4, true, false))
	t.equal(screen.selection.group_of(4), [u1.id, u2.id] as Array[int], "Ctrl+4 назначает группу")
	screen._unhandled_input(_key_event_mod(KEY_1, true, false))
	t.equal(screen.selection.group_of(1), [u1.id, u2.id] as Array[int], "Ctrl+1 по-прежнему назначает группу")
	screen.selection.select_units([u2.id])
	screen._unhandled_input(_key_event_mod(KEY_4, false, true))
	t.equal(screen.selection.group_of(4).size(), 2, "Shift+4 добавляет к группе без дублей")
	screen.selection.clear()
	screen._unhandled_input(_key_event(KEY_4))
	t.equal(screen.selection.count(), 2, "4 выбирает группу")

	# --- Закладки камеры ---
	var pan_before: Vector2 = screen._cam_pan
	screen._unhandled_input(_key_event_mod(KEY_F3, true, false))
	t.check(screen.selection.has_bookmark(3), "Ctrl+F3 сохраняет закладку камеры")
	screen._unhandled_input(_key_event_mod(KEY_F1, false, false))
	screen._unhandled_input(_key_event(KEY_F3))
	t.check(screen.selection.has_bookmark(3), "F3 прыгает к закладке")
	t.near(screen._cam_pan.x, pan_before.x, 1e-3, "прыжок к закладке возвращает камеру")

	# --- F1: свободный рабочий ---
	# Сначала останавливаем всех, чтобы в мире были бездействующие юниты.
	for uid: int in [u1.id, u2.id]:
		w.units[uid].clear_orders()
	screen.selection.clear()
	screen._unhandled_input(_key_event(KEY_F1))
	t.equal(screen.selection.count(), 1, "F1 выбирает бездействующего рабочего")
	t.equal(screen._target_mode, "", "F1 не оставляет режим цели")

	# --- Tab: подгруппы ---
	var u3: Unit = w.spawn_colonist(1, 0, Vector2i(3, 1), data)
	u3.type_id = "scout"
	screen.selection.select_units([u1.id, u2.id, u3.id])
	screen._unhandled_input(_key_event(KEY_TAB))
	t.equal(screen.selection.subgroup_count(), 2, "Tab: две подгруппы в выделении")
	t.check(screen.selection.count() < 3, "Tab: выделение сужено до одной подгруппы")

	# --- Esc в режиме цели не выходит в меню ---
	var exit_flag: Array[bool] = [false]
	screen.menu_requested.connect(func() -> void: exit_flag[0] = true)
	screen._run_command("move", false)
	t.equal(screen._target_mode, "move", "клик по иконке «движение» включает режим цели")
	screen._unhandled_input(_key_event(KEY_ESCAPE))
	t.equal(screen._target_mode, "", "Esc отменяет режим цели")
	t.check(not exit_flag[0], "Esc в режиме цели не уходит в меню")

	# --- Двойное нажатие цифры группы (4..9) переносит камеру ---
	screen._run_command("idle_worker", false)
	screen.selection.select_units([u1.id, u2.id])
	screen._unhandled_input(_key_event_mod(KEY_4, true, false))
	screen._now = 100.0
	screen._unhandled_input(_key_event(KEY_4))
	t.check(screen._last_group_digit == 4, "первое нажатие 4 запоминает группу")
	screen._unhandled_input(_key_event(KEY_4))
	t.equal(screen._last_group_digit, 0, "двойное нажатие 4 переносит камеру и сбрасывает счётчик")

	tree_root.remove_child(screen)
	screen.queue_free()
	return t.finish()


## Этап В: UX-поток — подписи кнопок, явный сбор/роспуск отряда, трекер первых
## шагов, кликабельное уведомление с центрированием камеры и новый смысл Esc.
static func _test_stage_v_ux(tree_root: Window) -> bool:
	var t: MiniTest = MiniTest.new("Этап В: UX — отряды, трекер, уведомления, Esc")
	var data: GameData = GameData.get_instance()
	var session: GameSession = _flat_session()
	var w: WorldState = session.world
	var u: Unit = w.spawn_colonist(1, 0, Vector2i(3, 3), data)
	var u2: Unit = w.spawn_colonist(1, 0, Vector2i(4, 3), data)
	for v: Unit in [u, u2]:
		v.schedule = {}
		v.priorities = {}
		v.satiety = 1.0
		v.sleep_debt = 0.0
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	_attach(tree_root, screen)
	# Дать GameScreen._process создать 3D-вид (нужен для центрирования камеры).
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	await loop.process_frame
	await loop.process_frame
	# Текстовые подписи кнопок «Колония» и «Склад».
	t.equal(String(screen._command_bar._colony_btn.label_text), "Колония", "у кнопки «Колония» есть видимая подпись")
	t.equal(String(screen._command_bar._storage_btn.label_text), "Склад", "у кнопки «Склад» есть видимая подпись")
	# Боевые кнопки скрыты без выделения и появляются при выборе юнита.
	var bb: Dictionary = screen._command_bar._buttons
	screen._refresh_card_info()
	t.check(not (bb["move"] as Button).visible, "без выделения кнопка «Идти» скрыта")
	screen.selection.select_units([u.id])
	screen._refresh_card_info()
	t.check((bb["move"] as Button).visible, "при выбранном юните боевые кнопки видны")
	# G — явный сбор отряда; кнопка «Распустить» — роспуск.
	screen.selection.select_units([u.id, u2.id])
	screen._refresh_card_info()
	screen._unhandled_input(_key_event(KEY_G))
	_flush_commands(session)
	t.equal(w.squads.size(), 1, "G собирает отряд из выбранных колонистов")
	var sq: Squad = w.get_squad(int(w.squads.keys()[0])) if w.squads.size() == 1 else null
	t.check(sq != null and not sq.auto_formed, "отряд собран явно (auto_formed == false)")
	t.check(screen._command_bar._squad_row.visible, "строка кнопок отряда видна после сбора")
	screen.selection.select_units([u.id])
	screen._refresh_card_info()
	screen._run_command("disband_squad", false)
	_flush_commands(session)
	t.equal(w.squads.size(), 0, "«Распустить отряд» распускает отряд")
	t.equal(u.squad_id, 0, "после роспуска колонист снова соло")
	# Трекер первых шагов.
	var tracker = screen._starter_tracker
	tracker.refresh(w)
	var st0: Array[bool] = tracker.compute_steps(w)
	t.check(not st0[0] and not st0[1] and not st0[2] and not st0[3], "в начале трекера все шаги не выполнены")
	t.check(tracker._body.text.find("Поставьте бесплатный Склад") >= 0 and tracker._body.text.find("Постройте Ферму") >= 0 and tracker._body.text.find("→") >= 0, "трекер показывает все четыре шага со стрелками")
	u.priorities["foraging"] = 2
	u.priorities["haul"] = 3
	var st1: Array[bool] = tracker.compute_steps(w)
	t.check(st1[1] and st1[2] and not st1[0] and not st1[3], "шаги 2–3 отмечаются по приоритетам колонистов")
	tracker.refresh(w)
	t.check(tracker._body.text.find("✓. Отправьте") >= 0, "выполненный шаг отмечен галочкой")
	# Кликабельное уведомление: выбор колониста и центрирование камеры на событии.
	u.priorities.erase("foraging")
	u.priorities["haul"] = 0
	u.satiety = 0.1
	screen.selection.clear()
	screen._update_hud()
	var alerts: Array = screen._alerts.alerts()
	var has_hunger: bool = false
	for a: Dictionary in alerts:
		if String(a.get("kind", "")) == "hunger":
			has_hunger = true
	t.check(has_hunger, "уведомление «Колонист голоден» появилось")
	screen._on_alert_clicked("hunger", u.cell, u.id)
	t.check(screen.selection.has_unit(u.id), "клик по уведомлению выбирает колониста")
	t.check(screen._pan3d != Vector2.ZERO, "клик по уведомлению центрирует камеру на событии")
	# Esc: сначала снимает выделение, меню — только на пустом экране.
	var exit_flag: Array[bool] = [false]
	screen.menu_requested.connect(func() -> void: exit_flag[0] = true)
	screen.selection.select_units([u.id])
	screen._refresh_card_info()
	screen._unhandled_input(_key_event(KEY_ESCAPE))
	t.check(screen.selection.is_empty(), "Esc снимает выделение юнита")
	t.check(not exit_flag[0], "Esc с выделением не открывает меню паузы")
	screen._unhandled_input(_key_event(KEY_ESCAPE))
	t.check(exit_flag[0], "Esc на пустом экране открывает меню паузы")
	# Подсказки «где взять ресурс».
	t.check(HudFx.missing_resource_hint("iron").find("жила") >= 0, "подсказка для железа указывает на жилу")
	t.check(HudFx.missing_resource_hint("planks").find("лесопилк") >= 0, "подсказка для досок указывает на лесопилку")
	# Этап В2: ЛКМ по фигурке/маркеру колониста выделяет его; сетка гексов — 3D, не 2D.
	var v3 = screen._view3d
	if v3 != null:
		screen.selection.clear()
		t.check(screen._view3d_host.stretch, "3D: SubViewportContainer.stretch=true (нет серой полосы)")
		t.check(screen._view3d_host.anchor_left == 0.0 and screen._view3d_host.anchor_right == 1.0 \
			and screen._view3d_host.anchor_top == 0.0 and screen._view3d_host.anchor_bottom == 1.0,
			"3D: контейнер растянут на 100% (PRESET_FULL_RECT)")
		var sp: Vector2 = v3.unit_screen_pos(u.id)
		var zs: float = clampf(13.5 / maxf(float(v3._zoom), 0.1), 0.6, 1.5)
		var pxk: float = maxf(float(v3.size.y) / 720.0, 0.5)
		var marker: Vector2 = sp + Vector2(0.0, -32.0 * zs * pxk)
		t.equal(v3.unit_at(marker), u.id, "хит-тест unit_at находит колониста по маркеру над головой")
		screen._finish_left_press(marker, false, false)
		t.check(screen.selection.has_unit(u.id), "ЛКМ по маркеру HP выделяет колониста (независимо от пикинга клетки)")
		t.check(not screen._world_overlay.has_method("_draw_hex_grid"), "2D-отрисовки сетки гексов больше нет")
		v3.set_hex_grid(true, Vector2i(-1, -1), false)
		t.check(v3._grid_all != null and v3._grid_all.visible, "сетка всех гексов видна в 3D-режиме стройки")
		v3.set_hex_grid(false, Vector2i(4, 4), true)
		t.check(v3._grid_hover != null and v3._grid_hover.visible and not v3._grid_all.visible, "при наведении виден только 3D-гекс под курсором")
		v3.set_hex_grid(false, Vector2i(-1, -1), false)
		t.check(not v3._grid_hover.visible, "без наведения сетка скрыта")
		# Пресет «Низкое»: без контактных теней, лишних источников и нормал-мап.
		var low_s: GameSettings = GameSettings.new()
		low_s.graphics_shadow_quality = 0
		low_s.graphics_render_scale = 0.65
		v3.apply_graphics_settings(low_s)
		v3._update_unit_shadows()
		t.check(v3._low_quality, "пресет «Низкое» включает облегчённый профиль рендера")
		t.check(not v3._fill.visible, "«Низкое»: лишний заполняющий свет выключен")
		t.check(v3._unit_shadow_mm != null and not v3._unit_shadow_mm.visible, "«Низкое»: контактные тени юнитов выключены")
		t.check(v3._tree_shadow_mm == null or not v3._tree_shadow_mm.visible, "«Низкое»: контактные тени деревьев выключены")
		t.check(not PlanetTiles.smooth_material().normal_enabled, "«Низкое»: нормал-мапы отключены")
		var high_s: GameSettings = GameSettings.new()
		high_s.graphics_shadow_quality = 3
		high_s.graphics_render_scale = 1.0
		v3.apply_graphics_settings(high_s)
		t.check(not v3._low_quality and v3._fill.visible, "«Высокое» возвращает полный профиль")
		t.check(PlanetTiles.smooth_material().normal_enabled, "«Высокое»: нормал-мапы включены")
	tree_root.remove_child(screen)
	screen.queue_free()
	return t.finish()
