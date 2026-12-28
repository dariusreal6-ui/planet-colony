extends Node

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Корневой скрипт игры: переключает экраны (главное меню -> настройки / кооператив ->
## лобби -> игра) и держит общие объекты (GameData, GameSettings, LobbyState, GameSession).
## Логика мира живёт в scripts/core и scripts/systems; экраны только читают состояние
## и присылают сигналы. UI отправляет команды через CommandProcessor.enqueue().

const SCREEN_MAIN_MENU: String = "main_menu"
const SCREEN_SETTINGS: String = "settings"
const SCREEN_COOP: String = "coop"
const SCREEN_LOBBY: String = "lobby"
const SCREEN_GAME: String = "game"
const SCREEN_NEW_GAME: String = "new_game"
const SCREEN_SAVES: String = "saves"
const SCREEN_SYNC: String = "sync"

const NewGameWizard = preload("res://scripts/ui/new_game_wizard.gd")
const SavesScreen = preload("res://scripts/ui/saves_screen.gd")
const SyncScreen = preload("res://scripts/ui/sync_screen.gd")

var data: GameData = null
var settings: GameSettings = null
var lobby: LobbyState = null
var session: GameSession = null

var _screen_root: Control = null
var _background: Control = null
var _current_screen: String = ""
var _local_player_id: int = 0
var _seed_arg: int = -1
var _gen_settings: WorldGenSettings = null
var _new_game_wizard: Control = null
var _saves_screen: Control = null
var _sync_screen: Control = null
var _save_name: String = ""
var _start_setup: Dictionary = {}
var _host: ViewHost = null
var _boot_notice: String = ""
var _boot_notice_ok: bool = true

# --- Этап 7: сеть (Net — автозагрузка), статус и CLI-хуки --mp-* ---
var _coop_screen: CoopScreen = null
var _coop_error: String = ""
var _net_status_label: Label = null
var _net_status_acc: float = 0.0
var _mp_args: Dictionary = {}
## "host" | "client" | "" — роль CLI-прогона (--mp-host / --mp-join=...).
var _mp_role: String = ""
var _mp_test: bool = false
## Headless --mp-test: main сам двигает симуляцию (без ViewHost/3D).
var _mp_driver_active: bool = false
var _mp_finished: bool = false
var _mp_last_ok: bool = false
var _mp_begin_ms: int = 0
var _mp_game_started_ms: int = 0
var _mp_quit_after_ms: int = 0
var _mp_sent_host_cmds: bool = false
var _mp_sent_client_cmds: bool = false
var _mp_commands_sent: int = 0
var _mp_auto_start_at_ms: int = 0
var _mp_end_tick: int = 90
var _mp_shot_dir: String = ""
var _mp_shot_flags: Dictionary = {}


func _ready() -> void:
	data = GameData.get_instance()
	settings = GameSettings.new()
	settings.load_from()
	settings.apply()
	_seed_arg = _read_seed_arg()

	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)

	_background = MenuBackground.new()
	layer.add_child(_background)

	_screen_root = Control.new()
	_screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_root.theme = UiTheme.build()
	layer.add_child(_screen_root)

	# CLI-режимы двухпроцессного прогона: --mp-host / --mp-join=127.0.0.1 (+ --mp-test).
	_mp_args = _read_mp_args()
	_mp_test = bool(_mp_args.get("test", false))
	_mp_shot_dir = String(_mp_args.get("shots", ""))
	_connect_net_signals()
	if bool(_mp_args.get("host", false)) or String(_mp_args.get("join", "")) != "":
		_mp_begin()
	else:
		go_to(SCREEN_MAIN_MENU)


## Показать экран по имени. Предыдущий экран освобождается.
func go_to(screen_name: String) -> void:
	if _screen_root == null:
		return
	if screen_name != SCREEN_GAME:
		_hide_loading()
	_net_status_label = null
	for child: Node in _screen_root.get_children():
		_screen_root.remove_child(child)
		child.queue_free()
	_current_screen = screen_name

	if screen_name == SCREEN_MAIN_MENU:
		_show_main_menu()
	elif screen_name == SCREEN_SETTINGS:
		_show_settings()
	elif screen_name == SCREEN_COOP:
		_show_coop()
	elif screen_name == SCREEN_LOBBY:
		_show_lobby()
	elif screen_name == SCREEN_GAME:
		_show_game()
	elif screen_name == SCREEN_NEW_GAME:
		_show_new_game()
	elif screen_name == SCREEN_SAVES:
		_show_saves()
	elif screen_name == SCREEN_SYNC:
		_show_sync()


# ---------------------------------------------------------------- Экраны

func _show_main_menu() -> void:
	_show_background(true)
	var screen: MainMenuScreen = MainMenuScreen.new()
	screen.single_player_pressed.connect(_on_single_player)
	screen.new_game_pressed.connect(_on_new_game_pressed)
	screen.load_pressed.connect(func() -> void: go_to(SCREEN_SAVES))
	screen.sync_pressed.connect(func() -> void: go_to(SCREEN_SYNC))
	screen.coop_pressed.connect(func() -> void: go_to(SCREEN_COOP))
	screen.settings_pressed.connect(func() -> void: go_to(SCREEN_SETTINGS))
	screen.quit_pressed.connect(_on_quit)
	_screen_root.add_child(screen)


func _on_new_game_pressed() -> void:
	# Этап В2: «Новая игра» сразу запускает партию с 3 сгенерированными
	# колонистами (стартовые роли/приоритеты назначаются автоматически).
	# Промежуточный экран выбора 3 колонистов больше не показывается.
	_begin_single_player()


func _show_new_game() -> void:
	_show_background(true)
	_new_game_wizard = NewGameWizard.new()
	_new_game_wizard.setup(data, _gen_settings)
	_new_game_wizard.cancelled.connect(func() -> void:
		_new_game_wizard = null
		go_to(SCREEN_MAIN_MENU))
	_new_game_wizard.start_requested.connect(_on_wizard_started)
	_screen_root.add_child(_new_game_wizard)


func _show_saves() -> void:
	_show_background(true)
	_saves_screen = SavesScreen.new()
	_saves_screen.setup(data)
	_saves_screen.back_pressed.connect(func() -> void:
		_saves_screen = null
		go_to(SCREEN_MAIN_MENU))
	_saves_screen.load_requested.connect(_on_save_load_requested)
	_screen_root.add_child(_saves_screen)


func _show_sync() -> void:
	_show_background(true)
	_sync_screen = SyncScreen.new()
	_sync_screen.setup(data)
	_sync_screen.back_pressed.connect(func() -> void:
		_sync_screen = null
		go_to(SCREEN_MAIN_MENU))
	_screen_root.add_child(_sync_screen)


func _show_settings() -> void:
	_show_background(true)
	var screen: SettingsScreen = SettingsScreen.new()
	screen.setup(settings, data)
	screen.back_pressed.connect(func() -> void: go_to(SCREEN_MAIN_MENU))
	_screen_root.add_child(screen)


func _show_coop() -> void:
	_show_background(true)
	_coop_screen = null
	var screen: CoopScreen = CoopScreen.new()
	_coop_screen = screen
	screen.setup(settings)
	screen.back_pressed.connect(func() -> void:
		_coop_screen = null
		go_to(SCREEN_MAIN_MENU))
	screen.host_requested.connect(func(n: String) -> void: _on_coop_host(n, screen.get_port()))
	screen.join_requested.connect(func(n: String, a: String) -> void: _on_coop_join(n, a, screen.get_port()))
	_screen_root.add_child(screen)
	if _coop_error != "":
		screen.show_error(_coop_error)
		_coop_error = ""
	else:
		screen.set_busy(false)


func _show_lobby() -> void:
	_show_background(true)
	var screen: LobbyScreen = LobbyScreen.new()
	var net_mode: bool = _net().is_host() or _net().is_client()
	screen.setup(lobby, data, _local_player_id, net_mode)
	screen.back_pressed.connect(_on_lobby_back)
	screen.add_bot_requested.connect(_on_lobby_add_bot)
	screen.start_requested.connect(_on_lobby_start)
	if net_mode:
		screen.ready_requested.connect(func(ready: bool) -> void: _net().send_ready(ready))
		screen.faction_requested.connect(func(fid: String) -> void: _net().send_faction(fid))
	_screen_root.add_child(screen)


func _show_game() -> void:
	_show_background(false)
	# Headless --mp-test: без ViewHost/3D — симуляцию двигает main._process.
	# Это тот же GameSession/Simulation/CommandProcessor, что и в GUI.
	if _mp_test and DisplayServer.get_name() == "headless":
		_mp_driver_active = true
		_ensure_net_status_label()
		return
	# Хост видов: колония (ColonyView) и карта планеты (GlobalMapScreen) живут одновременно,
	# переключение — только видимостью, без загрузки сцен (камера и выделение сохраняются).
	var host: ViewHost = ViewHost.new()
	var fid: String = settings.faction if settings != null else "human"
	host.setup(session, fid)
	# Настройки (клавиши, режим отладки, масштаб окна) нужны до _ready(): виды берут их оттуда.
	host.settings = settings
	host.menu_requested.connect(_on_game_to_menu)
	host.save_requested.connect(func() -> void: _on_game_save_requested(false))
	host.save_and_exit_requested.connect(func() -> void: _on_game_save_requested(true))
	_screen_root.add_child(host)
	_host = host
	# Этап Б: пока идёт прогрев шейдеров (ViewHost._start_warmup), держим экран
	# загрузки поверх; скрываем его после прогрева (см. _finish_loading_after_warmup).
	if _loading == null:
		_show_loading("Подготовка поселения…")
	_finish_loading_after_warmup(host)
	if _boot_notice != "":
		host.show_toast(_boot_notice, _boot_notice_ok, 4.0)
		_boot_notice = ""
	_ensure_net_status_label()


## Скрыть экран загрузки после прогрева шейдеров/пайплайнов 3D-вида (1–2 с).
func _finish_loading_after_warmup(host: ViewHost) -> void:
	if _loading == null or host == null:
		return
	await host.wait_warmup()
	await get_tree().process_frame
	if _host == host:
		_hide_loading()


func _show_background(visible_now: bool) -> void:
	if _background != null:
		_background.visible = visible_now


# ---------------------------------------------------------------- Обработчики

func _on_single_player() -> void:
	# Этап В2: мгновенный старт без мастера выбора колонистов.
	_begin_single_player()


func _begin_single_player() -> void:
	_show_loading()
	await get_tree().process_frame
	await get_tree().process_frame
	lobby = LobbyState.new()
	var p: LobbyPlayer = lobby.add_player(settings.nickname, settings.faction, true, true)
	_local_player_id = p.id if p != null else 0
	_start_session()

	# Экран загрузки скрывается в _show_game после прогрева шейдеров.


# ---------------------------------------------------------------- v14: мастер, сохранения, синхронизация

func _game_save_meta() -> Dictionary:
	var meta: Dictionary = {}
	if _gen_settings != null:
		meta["gen_settings"] = _gen_settings.to_dict()
	if not _start_setup.is_empty():
		meta["start_setup"] = _start_setup
	if _save_name != "":
		meta["save_name"] = _save_name
	return meta


## Мастер завершён: создаём партию с start_setup (3 выбранных колониста, seed,
## WorldGenSettings с sector_count), автоматически сохраняем под именем и переходим в игру.
## Если сохранение не удалось — игру НЕ теряем: показываем предупреждение в игре.
func _on_wizard_started(setup: Dictionary) -> void:
	_new_game_wizard = null
	_start_setup = setup.duplicate(true)
	var gs_dict: Dictionary = (setup.get("settings", {}) as Dictionary) if setup.get("settings") is Dictionary else {}
	_gen_settings = WorldGenSettings.from_dict(gs_dict) if not gs_dict.is_empty() else WorldGenSettings.defaults()
	_save_name = String(setup.get("save_name", "")).strip_edges()
	if _save_name == "":
		_save_name = "Колония"
	_show_loading("Формирование планеты…")
	await get_tree().process_frame
	await get_tree().process_frame
	var seed_value: int = int(setup.get("seed", _gen_settings.world_seed))
	session = GameSession.new(seed_value, data, [], _gen_settings, _start_setup)
	session.save_name = _save_name
	session.gen_settings = _gen_settings
	session.start_setup = _start_setup
	# Этап В: ролевой «Быстрый старт» приоритетов — автоматически в новой игре.
	_apply_quick_start_priorities(session)
	var res: Dictionary = SaveSystem.save_game(_save_name, session, _game_save_meta())
	if bool(res.get("ok", false)):
		_save_name = String(res.get("name", _save_name))
		session.save_name = _save_name
		_boot_notice = "Сохранено: %s" % _save_name
		_boot_notice_ok = true
	else:
		_boot_notice = "Игра создана, но автосохранение не удалось: %s. Esc → «Сохранить игру» попробует снова." % String(res.get("reason", "ошибка"))
		_boot_notice_ok = false
	# Экран загрузки остаётся до окончания прогрева (см. _finish_loading_after_warmup).
	go_to(SCREEN_GAME)


func _on_save_load_requested(save_name: String) -> void:
	_show_loading("Загрузка поселения…")
	await get_tree().process_frame
	var loaded: GameSession = SaveSystem.load_game(save_name, data)
	if loaded == null:
		_hide_loading()
		var reason: String = String(SaveSystem.last_error) if SaveSystem != null else "load_failed"
		if _saves_screen != null and _saves_screen.has_method("show_error"):
			_saves_screen.call("show_error", "Не удалось загрузить «%s»: %s." % [save_name, reason])
		return
	session = loaded
	_gen_settings = loaded.gen_settings
	_start_setup = loaded.start_setup
	_save_name = loaded.save_name if loaded.save_name != "" else save_name
	_boot_notice = "Загружено: %s" % _save_name
	_boot_notice_ok = true
	go_to(SCREEN_GAME)


## Сохранение текущей партии (кнопка в меню игры / F5) и «Сохранить и выйти».
func _on_game_save_requested(exit_after: bool) -> void:
	if session == null:
		return
	var nm: String = session.save_name if session.save_name != "" else _save_name
	if nm == "":
		nm = "Колония"
	var res: Dictionary = SaveSystem.save_game(nm, session, _game_save_meta())
	if bool(res.get("ok", false)):
		_save_name = String(res.get("name", nm))
		session.save_name = _save_name
		var rmeta: Dictionary = res.get("meta", {}) as Dictionary
		var when: String = str(rmeta.get("saved_at_text", res.get("saved_at_text", res.get("saved_at", ""))))
		if _host != null:
			_host.set_save_notice("Сохранено: %s%s" % [_save_name, (" · " + when) if when != "" else ""], true)
			_host.show_toast("Сохранено: %s" % _save_name, true)
		if exit_after:
			if _host != null:
				_host.close_game_menu()
			_on_game_to_menu()
	else:
		var reason: String = String(res.get("reason", "ошибка"))
		if _host != null:
			_host.set_save_notice("Не удалось сохранить: %s" % reason, false)
			_host.show_toast("Не удалось сохранить: %s" % reason, false, 3.5)


# ---------------------------------------------------------------- Этап 7: сеть (ENet)

## Хост: поднять ENet-сервер и открыть лобби. Ошибка — показать на экране кооператива.
func _on_coop_host(nickname: String, port: int = 7777) -> void:
	settings.nickname = nickname
	if not _net().host_game(port, nickname, settings.faction):
		_coop_show_error(_net().error_text)
		return
	lobby = _net().lobby
	_local_player_id = _net().local_player_id
	go_to(SCREEN_LOBBY)


## Клиент: подключиться к хосту. Лобби придёт снапшотом от хоста (_net().lobby_updated).
func _on_coop_join(nickname: String, address: String, port: int = 7777) -> void:
	settings.nickname = nickname
	if not _net().join_game(address, port, nickname, settings.faction):
		_coop_show_error(_net().error_text)
		return
	lobby = LobbyState.new()
	_local_player_id = 0
	go_to(SCREEN_LOBBY)


func _coop_show_error(text: String) -> void:
	if _current_screen == SCREEN_COOP and _coop_screen != null and is_instance_valid(_coop_screen):
		_coop_screen.show_error(text)
	else:
		_coop_error = text
		go_to(SCREEN_COOP)


func _on_lobby_add_bot() -> void:
	if lobby == null or _net().is_networked():
		return
	var used: Array[String] = lobby.factions_used()
	var faction_ids: Array[String] = data.faction_ids()
	var pick: String = faction_ids[0] if not faction_ids.is_empty() else "human"
	for fid: String in faction_ids:
		if not used.has(fid):
			pick = fid
			break
	var idx: int = lobby.count() + 1
	var bot: LobbyPlayer = lobby.add_player("Игрок %d" % idx, pick, false, false)
	if bot != null:
		bot.ready = true
	_refresh_lobby_screen()


## «Начать игру»: в сети — только хост; он рассылает стартовый пакет, оба создают
## одинаковый GameSession в _on_net_game_started. Вне сети — прежний одиночный старт.
func _on_lobby_start() -> void:
	if lobby == null or not lobby.can_start():
		return
	if _net().is_host() or _net().is_client():
		if not _net().is_host() or lobby.count() < 2:
			return
		var gen: Dictionary = WorldGenSettings.defaults().to_dict()
		var seed_value: int = _seed_arg if _seed_arg >= 0 else int(gen.get("world_seed", data.default_seed()))
		_net().start_game(seed_value, gen)
		return
	_refresh_lobby_screen()
	_start_session()


## «Назад» из лобби: закрыть сетевое соединение (клиенты получат server_disconnected).
func _on_lobby_back() -> void:
	if _net().is_networked() or _net().game_active:
		_net().leave_network()
		_mp_role = ""
	lobby = null
	_local_player_id = 0
	go_to(SCREEN_COOP)


func _on_game_to_menu() -> void:
	if _net().is_networked() or _net().game_active:
		_net().leave_network()
		_mp_role = ""
	session = null
	_host = null
	_boot_notice = ""
	go_to(SCREEN_MAIN_MENU)


# ---------------------------------------------------------------- Сетевые сигналы Net

## Автозагрузка Net через локатор (см. NetRef): работает и в обычном запуске, и в --script.
func _net() -> Node:
	return NetRefHelper.get_net()


func _connect_net_signals() -> void:
	_net().lobby_updated.connect(_on_net_lobby_updated)
	_net().game_started.connect(_on_net_game_started)
	_net().disconnected.connect(_on_net_disconnected)
	_net().error.connect(_on_net_error)
	_net().sync_report.connect(_on_net_sync_report)


func _on_net_lobby_updated(_snapshot: Dictionary) -> void:
	if _net().lobby == null:
		return
	lobby = _net().lobby
	_local_player_id = _net().local_player_id
	if _current_screen == SCREEN_LOBBY:
		_refresh_lobby_screen()
		_mp_shot_lobby()


## Оба (хост по своему сигналу, клиент по RPC) создают ОДИН И ТОТ ЖЕ мир:
## seed + WorldGenSettings из стартового пакета, пустые слоты, start_setup = null.
func _on_net_game_started(packet: Dictionary) -> void:
	var gs_raw: Dictionary = packet.get("gen_settings", {}) as Dictionary
	var gen: WorldGenSettings = WorldGenSettings.from_dict(gs_raw) if not gs_raw.is_empty() else null
	var seed_value: int = int(packet.get("seed", data.default_seed()))
	_gen_settings = gen
	_start_setup = {}
	_save_name = ""
	var raw_lobby: Dictionary = packet.get("lobby", {}) as Dictionary
	if not raw_lobby.is_empty():
		lobby = LobbyState.from_dict(raw_lobby)
		if _net().is_client():
			_local_player_id = _net().local_player_id
		else:
			_local_player_id = int(raw_lobby.get("host_id", 1))
	# shared-colony co-op: слоты пустые (как одиночная), оба играют за player_id = 1.
	session = GameSession.new(seed_value, data, [], gen, null)
	session.save_name = ""
	session.gen_settings = gen
	session.start_setup = {}
	# Этап В: одинаковый ролевой «Быстрый старт» на всех узлах новой сетевой партии.
	_apply_quick_start_priorities(session)
	_mp_game_started_ms = Time.get_ticks_msec()
	# Привязываем сессию к Net ДО перехода в игру: хост ждёт client_ready, клиент шлёт ready.
	_net().bind_session(session)
	print("MAIN_GAME_STARTED role=%s seed=%d tick=%d units=%d sectors=%d" % [
		_net().mode, seed_value, session.world.tick, session.world.units.size(),
		session.world.planet.sectors.size() if session.world.planet != null else -1])
	go_to(SCREEN_GAME)
	if _mp_test:
		print("MP_TEST game_started role=%s seed=%d" % [_mp_role, seed_value])


func _on_net_error(message: String) -> void:
	print("MAIN_NET_ERROR: " + message)
	if _mp_test:
		if not _mp_finished:
			_mp_finish(false, "net_error: " + message)
		return
	var was_in_game: bool = session != null or _current_screen == SCREEN_LOBBY
	if was_in_game:
		session = null
		_host = null
		_net().leave_network()
		_coop_show_error(message)


func _on_net_disconnected(reason: String) -> void:
	print("MAIN_NET_DISCONNECTED: " + reason)
	if _mp_test:
		# После собственного MP_RESULT (хост/клиент уже завершил прогон) разрыв — нормален.
		if _mp_finished:
			_net().leave_network()
			return
		_mp_finish(false, "disconnected: " + reason)
		return
	# GUI: сеть оборвалась — возвращаемся на экран кооператива с ошибкой.
	session = null
	_host = null
	_mp_role = ""
	_net().leave_network()
	_coop_error = "Соединение потеряно: " + reason
	go_to(SCREEN_COOP)


func _on_net_sync_report(_report: Dictionary) -> void:
	_update_net_status_label()
	_mp_shot_synced()


# ---------------------------------------------------------------- Индикатор сети в игре

func _ensure_net_status_label() -> void:
	_net_status_label = null
	if not _net().is_network_game() or _screen_root == null or DisplayServer.get_name() == "headless":
		return
	# Маленький Label поверх игры (не трогает HUD/3D): статус сети и последней сверки.
	var lb: Label = UiTheme.label("", 13, UiTheme.TEXT)
	lb.name = "NetStatusLabel"
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	lb.offset_left = -660.0
	lb.offset_right = -14.0
	lb.offset_top = 8.0
	lb.offset_bottom = 32.0
	lb.add_theme_color_override("font_color", Color("#d8f0b0"))
	lb.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	lb.add_theme_constant_override("outline_size", 4)
	lb.z_index = 100
	_screen_root.add_child(lb)
	_net_status_label = lb
	_update_net_status_label()


func _update_net_status_label() -> void:
	if _net_status_label == null or not is_instance_valid(_net_status_label):
		return
	var role: String = "ХОСТ" if _net().is_host() else "КЛИЕНТ"
	var tick: int = session.world.tick if session != null and session.world != null else 0
	var txt: String = "Сеть: %s · тик %d" % [role, tick]
	var s: Dictionary = _net().last_sync
	if not s.is_empty():
		var ok: bool = bool(s.get("ok", false))
		txt += " · сверка %s @%d" % [("OK" if ok else "РАССИНХРОН"), int(s.get("tick", 0))]
		txt += " · команд %d" % _net().commands_applied_total()
		if ok:
			txt += " · hash %d" % int(s.get("client_hash", 0))
	_net_status_label.text = txt
	_net_status_label.add_theme_color_override("font_color", Color("#d8f0b0") if (s.is_empty() or bool(s.get("ok", false))) else Color("#ff8a70"))


# ---------------------------------------------------------------- Главный цикл main

func _process(delta: float) -> void:
	# Headless --mp-test: main двигает симуляцию (в GUI это делает GameScreen/GlobalMapScreen).
	# После печати MP_RESULT мир больше не двигаем: иначе клиент продолжит тикать
	# и слать отчёты уже после того, как хост закрыл соединение.
	if _mp_driver_active and session != null and not _mp_finished:
		session.update(delta)
	if _net_status_label != null:
		_net_status_acc += delta
		if _net_status_acc >= 0.25:
			_net_status_acc = 0.0
			_update_net_status_label()
	if _mp_role != "":
		_mp_poll()


# ---------------------------------------------------------------- CLI-хуки --mp-* (двухпроцессный прогон)

func _read_mp_args() -> Dictionary:
	var out: Dictionary = {
		"host": false, "join": "", "test": false, "auto": false,
		"port": 7777, "seed": -1, "shots": "", "latency": 0,
	}
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--mp-host":
			out["host"] = true
		elif arg == "--mp-test":
			out["test"] = true
		elif arg == "--mp-auto":
			out["auto"] = true
		elif arg.begins_with("--mp-join="):
			out["join"] = arg.trim_prefix("--mp-join=")
		elif arg.begins_with("--mp-port="):
			out["port"] = int(arg.trim_prefix("--mp-port="))
		elif arg.begins_with("--mp-seed="):
			out["seed"] = int(arg.trim_prefix("--mp-seed="))
		elif arg.begins_with("--mp-shots="):
			out["shots"] = arg.trim_prefix("--mp-shots=")
		elif arg.begins_with("--mp-latency="):
			out["latency"] = int(arg.trim_prefix("--mp-latency="))
	return out


func _mp_begin() -> void:
	_mp_begin_ms = Time.get_ticks_msec()
	if bool(_mp_args.get("host", false)):
		_mp_role = "host"
		var port: int = int(_mp_args.get("port", 7777))
		var raw_seed: int = int(_mp_args.get("seed", -1))
		if raw_seed >= 0:
			_seed_arg = raw_seed
		if not _net().host_game(port, "Хост", settings.faction):
			if _mp_test:
				_mp_finish(false, "host_game_failed: " + _net().error_text)
			else:
				_coop_show_error(_net().error_text)
			return
		lobby = _net().lobby
		_local_player_id = _net().local_player_id
		_net().set_simulated_latency(int(_mp_args.get("latency", 0)))
		print("MP_BEGIN role=host port=%d latency_one_way_ms=%d" % [port, int(_mp_args.get("latency", 0))])
		go_to(SCREEN_LOBBY)
	else:
		_mp_role = "client"
		var address: String = String(_mp_args.get("join", "127.0.0.1"))
		var port2: int = int(_mp_args.get("port", 7777))
		if not _net().join_game(address, port2, "Клиент", settings.faction):
			if _mp_test:
				_mp_finish(false, "join_game_failed: " + _net().error_text)
			else:
				_coop_show_error(_net().error_text)
			return
		lobby = LobbyState.new()
		_local_player_id = 0
		_net().set_simulated_latency(int(_mp_args.get("latency", 0)))
		print("MP_BEGIN role=client address=%s port=%d latency_one_way_ms=%d" % [address, port2, int(_mp_args.get("latency", 0))])
		go_to(SCREEN_LOBBY)


func _mp_poll() -> void:
	var now: int = Time.get_ticks_msec()
	if _mp_finished:
		if _mp_quit_after_ms > 0 and now >= _mp_quit_after_ms:
			_mp_quit_after_ms = 0
			print("MP_EXIT role=%s ok=%s" % [_mp_role, str(_mp_last_ok)])
			get_tree().quit(0 if _mp_last_ok else 1)
		return
	if _mp_begin_ms > 0 and now - _mp_begin_ms > 75000:
		_mp_finish(false, "wall_timeout")
		return
	# Автостарт у хоста: --mp-test — сразу при 2 готовых игроках; --mp-auto — через 2 с.
	if _mp_role == "host" and session == null and _net().is_host() and lobby != null:
		if lobby.count() >= 2 and lobby.all_ready():
			# --mp-test — сразу; --mp-auto — через 2.5 с (успеть показать/снять лобби).
			var delay_ms: int = 2500 if bool(_mp_args.get("auto", false)) else (0 if _mp_test else -1)
			if delay_ms >= 0:
				if _mp_auto_start_at_ms == 0:
					_mp_auto_start_at_ms = now + delay_ms
					print("MP_AUTO_START scheduled delay_ms=%d players=%d" % [delay_ms, lobby.count()])
				elif now >= _mp_auto_start_at_ms:
					_mp_auto_start_at_ms = 0
					print("MP_AUTO_START firing")
					_on_lobby_start()
	if session == null or not _net().is_network_game():
		# Клиент без старта/без подключения не должен висеть вечно.
		if _mp_role == "client" and session == null and now - _mp_begin_ms > 30000:
			_mp_finish(false, "client_no_game_started")
		return
	if _mp_test:
		_mp_drive_test(now)


func _mp_drive_test(now: int) -> void:
	var tick: int = session.world.tick
	var sync: Dictionary = _net().last_sync
	var accepted: int = _net().commands_accepted_total()
	var applied: int = _net().commands_applied_total()
	if _mp_role == "host":
		if not _mp_sent_host_cmds and tick >= 12:
			_mp_send_host_commands()
		if tick >= _mp_end_tick + 2 and int(sync.get("tick", -1)) >= _mp_end_tick \
				and bool(sync.get("ok", false)) and accepted >= 4 and applied >= accepted:
			_mp_finish(true, "")
		elif tick >= _mp_end_tick + 50 or now - _mp_game_started_ms > 45000:
			_mp_finish(false, "host_timeout tick=%d sync_tick=%d accepted=%d applied=%d" % [
				tick, int(sync.get("tick", -1)), accepted, applied])
	else:
		if not _mp_sent_client_cmds and tick >= 16:
			_mp_send_client_commands()
		if tick >= _mp_end_tick and int(sync.get("tick", -1)) >= _mp_end_tick \
				and bool(sync.get("ok", false)) and accepted >= 4 and applied >= 4:
			_mp_finish(true, "")
		elif now - _mp_game_started_ms > 45000:
			_mp_finish(false, "client_timeout tick=%d sync_tick=%d accepted=%d applied=%d" % [
				tick, int(sync.get("tick", -1)), accepted, applied])


func _mp_enqueue(cmd: Command, who: String) -> void:
	if cmd == null:
		return
	session.commands.enqueue(cmd)
	_mp_commands_sent += 1
	print("MP_TEST %s enqueue %s at tick=%d" % [who, cmd.type, session.world.tick])


## Хост: SET_PRIORITY (валидный для колониста вид работы) + TIME_CONTROL speed 2.0.
func _mp_send_host_commands() -> void:
	_mp_sent_host_cmds = true
	var u: Unit = _mp_pick_unit()
	if u == null:
		print("MP_TEST host: no colonist for commands")
		return
	var wt: String = _mp_pick_work_type(u, [])
	if wt == "":
		_mp_enqueue(Command.make_set_priority(1, u.id, "mining", 0), "host")
		print("MP_TEST host SET_PRIORITY fallback value=0 (нет доступного вида работ)")
	else:
		_mp_enqueue(Command.make_set_priority(1, u.id, wt, 3), "host")
	_mp_enqueue(Command.make_time_set_speed(1, 2.0), "host")
	print("MP_TEST host command plan: unit=%d work_type=%s value=3; time_control speed=2.0; tick=%d" % [
		u.id, wt if wt != "" else "mining", session.world.tick])


## Клиент: SET_PRIORITY на другой валидный вид работы + MOVE колониста в соседнюю клетку.
func _mp_send_client_commands() -> void:
	_mp_sent_client_cmds = true
	var u: Unit = _mp_pick_unit()
	if u == null:
		print("MP_TEST client: no colonist for commands")
		return
	var host_wt: String = _mp_pick_work_type(u, [])
	var wt: String = _mp_pick_work_type(u, [host_wt])
	if wt == "":
		wt = host_wt
	if wt == "":
		_mp_enqueue(Command.make_set_priority(1, u.id, "mining", 0), "client")
	else:
		_mp_enqueue(Command.make_set_priority(1, u.id, wt, 2), "client")
	var dest: Vector2i = _mp_pick_move_cell(u)
	_mp_enqueue(Command.make_move(1, [u.id], dest), "client")
	print("MP_TEST client command plan: unit=%d work_type=%s value=2; move->%s; tick=%d" % [
		u.id, wt if wt != "" else "mining", str(dest), session.world.tick])


func _mp_pick_unit() -> Unit:
	if session == null or session.world == null:
		return null
	var ids: Array = session.world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u != null and u.owner == 1:
			return u
	return null


## Первый вид работы из work_priorities.json, который колонист реально может выполнять
## (requires пройден), не входящий в skip. "" — не найден.
func _mp_pick_work_type(u: Unit, skip: Array) -> String:
	if u == null or session == null or session.data == null:
		return ""
	var order: Array[String] = [
		"mining", "construction", "cooking", "plants", "animals", "crafting",
		"research", "medicine", "haul", "clean", "foraging", "hunting",
	]
	for wt: String in order:
		if skip.has(wt):
			continue
		if not session.data.has_work_type(wt):
			continue
		var entry: Dictionary = session.data.work_type_entry(wt)
		var skill_id: String = session.data.requires_skill(entry)
		var fail: String = session.data.requires_failure(entry, u.skill_level(skill_id))
		if fail == "":
			return wt
	# Fallback: выключение приоритета (value=0) допустимо всегда.
	return ""


## Свободная проходимая клетка рядом с колонистом (для MOVE).
func _mp_pick_move_cell(u: Unit) -> Vector2i:
	if u == null or session == null or session.world == null:
		return Vector2i(-1, -1)
	var sec: Sector = session.world.get_sector(u.sector_id)
	if sec == null:
		return u.cell
	for radius: int in range(1, 5):
		for dy: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var c: Vector2i = u.cell + Vector2i(dx, dy)
				var cell: SectorCell = sec.cell_at_vec(c)
				if cell != null and cell.passable and cell.is_free():
					return c
	return u.cell


func _mp_evaluate_ok() -> bool:
	if session == null or session.world == null or _net().lobby == null:
		return false
	if _net().lobby.count() != 2:
		return false
	var s: Dictionary = _net().last_sync
	if s.is_empty() or not bool(s.get("ok", false)):
		return false
	if int(s.get("tick", 0)) < _mp_end_tick:
		return false
	if int(s.get("host_hash", 0)) != int(s.get("client_hash", -1)):
		return false
	if _net().mismatch_count() != 0 or _net().late_commands_total() != 0:
		return false
	if int(_net().commands_accepted_total()) < 4 or int(_net().commands_applied_total()) < 4:
		return false
	if _net().commands_applied_total() < _net().commands_accepted_total():
		return false
	if _mp_commands_sent < 2:
		return false
	return true


func _mp_unit_states() -> Array:
	var out: Array = []
	if session == null or session.world == null:
		return out
	var ids: Array = session.world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != 1:
			continue
		out.append({
			"id": u.id,
			"cell": [u.cell.x, u.cell.y],
			"order_kind": u.order_kind,
			"priorities": u.priorities.duplicate(true),
		})
	return out


func _mp_build_result(ok: bool, reason: String) -> Dictionary:
	var evaluated_ok: bool = ok and _mp_evaluate_ok()
	var sync: Dictionary = _net().last_sync.duplicate(true)
	var hashes: Dictionary = {}
	if session != null and session.world != null:
		for key: Variant in session.world.state_hashes.keys():
			# Канонический срез 10..end_tick: при задержке хост успевает протикать дальше,
			# пока ждёт отчёт клиента, поэтому тики > end_tick в MP_RESULT не сравниваем.
			if int(key) <= _mp_end_tick:
				hashes[str(int(key))] = int(session.world.state_hashes[key])
	var lobby_players: Array = []
	if _net().lobby != null:
		lobby_players = (_net().lobby.to_dict() as Dictionary).get("players", []) as Array
	var res: Dictionary = {
		"role": _mp_role,
		"ok": evaluated_ok,
		"reason": "" if evaluated_ok else (reason if reason != "" else "verification_failed"),
		"pid": OS.get_process_id(),
		"port": int(_mp_args.get("port", 7777)),
		"address": String(_mp_args.get("join", "127.0.0.1")) if _mp_role == "client" else "",
		"protocol": _net().PROTOCOL_VERSION,
		"seed": int(session.world.planet.seed_value) if session != null and session.world != null and session.world.planet != null else -1,
		"tick": int(session.world.tick) if session != null and session.world != null else -1,
		"end_tick": _mp_end_tick,
		"lobby_players": lobby_players,
		"local_player_id": _net().local_player_id,
		"state_hashes": hashes,
		"final_state_hash": int(session.state_hash()) if session != null and session.world != null else 0,
		"last_sync": sync,
		"sync_history": _net().sync_history.duplicate(true),
		"commands_sent": _mp_commands_sent,
		"commands_accepted": _net().commands_accepted_total(),
		"commands_applied": _net().commands_applied_total(),
		"accepted_trace": _net().accepted_trace.duplicate(true),
		"command_trace": _net().command_trace.duplicate(true),
		"mismatches": _net().mismatch_count(),
		"late_commands": _net().late_commands_total(),
		"unit_states_at_finish": _mp_unit_states(),
	}
	return res


func _mp_finish(ok: bool, reason: String) -> void:
	if _mp_finished:
		return
	var res: Dictionary = _mp_build_result(ok, reason)
	_mp_finished = true
	_mp_last_ok = bool(res.get("ok", false))
	# Хост уходит первым, клиент чуть позже (чтобы хост успел получить отчёт о hash).
	_mp_quit_after_ms = Time.get_ticks_msec() + (900 if _mp_role == "host" else 2000)
	print("MP_RESULT " + JSON.stringify(res))


# ---------------------------------------------------------------- GUI-скриншоты сетевого прогона (--mp-shots=<dir>)

func _mp_shoot(name: String) -> void:
	if _mp_shot_dir == "" or DisplayServer.get_name() == "headless":
		return
	if bool(_mp_shot_flags.get(name, false)):
		return
	_mp_shot_flags[name] = true
	# Даём UI перерисоваться после refresh() (слоты лобби пересоздаются) и только потом снимаем.
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.25).timeout
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or get_viewport() == null:
		return
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		return
	var dir_abs: String = _mp_shot_dir
	if dir_abs.begins_with("res://"):
		dir_abs = ProjectSettings.globalize_path(dir_abs)
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var path: String = dir_abs.path_join(name)
	var err: int = img.save_png(path)
	print("MP_SHOT %s err=%d" % [path, err])


func _mp_shot_lobby() -> void:
	if _mp_shot_dir == "" or DisplayServer.get_name() == "headless":
		return
	if lobby == null or lobby.count() < 2:
		return
	if _mp_role == "host":
		_mp_shoot("network_host.png")
	elif _mp_role == "client":
		# Первый снапшот приходит ещё до welcome (local_player_id=0) — ждём, пока
		# клиент узнает свой слот, иначе на скриншоте будет «Выберите слот».
		if _local_player_id <= 0:
			return
		_mp_shoot("network_client_lobby.png")


func _mp_shot_synced() -> void:
	if _mp_shot_dir == "" or DisplayServer.get_name() == "headless":
		return
	var s: Dictionary = _net().last_sync
	if s.is_empty() or not bool(s.get("ok", false)) or int(s.get("tick", 0)) < 60:
		return
	if _mp_role == "host":
		_mp_shoot("network_synced.png")
	elif _mp_role == "client":
		_mp_shoot("network_synced_client.png")


func _on_quit() -> void:
	get_tree().quit()


func _start_session() -> void:
	var chosen_seed: int = _seed_arg if _seed_arg >= 0 else (_gen_settings.world_seed if _gen_settings != null else -1)
	_save_name = ""
	_start_setup = {}
	session = GameSession.new(chosen_seed, null, [], _gen_settings)
	_apply_quick_start_priorities(session)
	go_to(SCREEN_GAME)


## Этап В: автоматически включает ролевой «Быстрый старт» приоритетов работ
## стартовым колонистам новой игры (строитель / снабженец / учёный по кругу).
## Приоритеты выставляются сразу (до автосохранения), как будто игрок нажал
## кнопку «Быстрый старт» у каждого колониста; в сейв попадает готовое состояние.
func _apply_quick_start_priorities(session_ref: GameSession) -> int:
	if session_ref == null or session_ref.world == null or data == null:
		return 0
	var own: Array[Unit] = session_ref.world.units_of(1)
	var colonists: Array[Unit] = []
	for u: Unit in own:
		if u != null and u.is_colonist() and not u.is_dead():
			colonists.append(u)
	colonists.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	var applied: int = 0
	for i: int in range(colonists.size()):
		var cu: Unit = colonists[i]
		var has_any: bool = false
		for wt0: String in data.work_type_ids():
			if cu.priority_of(wt0) > 0:
				has_any = true
				break
		if has_any:
			continue
		var prof: Dictionary = data.work_quick_start_profile(i)
		var pr: Dictionary = prof.get("priorities", {}) as Dictionary
		for wt: String in data.work_type_ids():
			var val: int = int(pr.get(wt, 0))
			if val <= 0 or not data.is_valid_priority(val):
				continue
			var entry: Dictionary = data.work_type_entry(wt)
			var skill: String = data.requires_skill(entry)
			if data.requires_failure(entry, cu.skill_level(skill)) != "":
				continue
			cu.priorities[wt] = val
			applied += 1
	return applied


func _refresh_lobby_screen() -> void:
	for child: Node in _screen_root.get_children():
		if child is LobbyScreen:
			var ls: LobbyScreen = child as LobbyScreen
			# Клиенту снапшот приходит НОВЫМ LobbyState (from_dict): экран должен
			# переключиться на актуальное зеркало и свой id, иначе он навсегда
			# останется на пустом локальном объекте, созданном до подключения.
			if lobby != null:
				ls.lobby = lobby
			ls.local_player_id = _local_player_id
			ls.refresh()


## Поддержка аргумента вида `-- --seed=12345`.
func _read_seed_arg() -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			return int(arg.trim_prefix("--seed="))
	return -1

## Экран загрузки: фон меню + надпись, пока строится мир.
var _loading: Control = null

## Тёмный экран загрузки: гербовая эмблема, летописный титул, полоса-блик и совет.
func _show_loading(text_value: String = "Формирование планеты…") -> void:
	if _loading != null:
		return
	_loading = Control.new()
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading.theme = UiTheme.menu_theme()
	_loading.mouse_filter = Control.MOUSE_FILTER_STOP
	# Экран загрузки — поверх CanvasLayer с меню/игрой (у layer слой 1, у main — 0).
	if _screen_root != null and _screen_root.get_parent() != null:
		_screen_root.get_parent().add_child(_loading)
	else:
		add_child(_loading)

	var bg: MenuBackground = MenuBackground.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading.add_child(bg)

	var veil: Control = UiTheme.backdrop("loading")
	_loading.add_child(veil)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(center)

	var col: VBoxContainer = VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 8)
	center.add_child(col)

	var crest: Control = UiTheme.crest(112.0)
	crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(crest)

	var title: Label = UiTheme.heading("PLANET COLONY", 42, UiTheme.IVORY, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var tag: Label = UiTheme.tagline("Хроники колонии · На границе миров", 17, Color("#dcc99c"))
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(tag)

	var dv: Control = UiTheme.divider(430, Color(0.784, 0.639, 0.353, 0.42))
	dv.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(dv)

	var status: Label = UiTheme.label(text_value, 19, UiTheme.TEXT_HOT)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(status)

	var bar: Control = UiTheme.loading_bar(520.0, 14.0)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(bar)

	var tip: Label = UiTheme.tagline("«Терпение и труд — вот и весь герб колонии»", 14, Color("#bda97f"))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(tip)

func _hide_loading() -> void:
	if _loading != null:
		_loading.queue_free()
		_loading = null
