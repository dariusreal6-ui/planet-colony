extends Node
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
var _new_game_dialog: Control = null
var _new_game_wizard: Control = null
var _saves_screen: Control = null
var _sync_screen: Control = null
var _save_name: String = ""
var _start_setup: Dictionary = {}
var _host: ViewHost = null
var _boot_notice: String = ""
var _boot_notice_ok: bool = true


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

	go_to(SCREEN_MAIN_MENU)


## Показать экран по имени. Предыдущий экран освобождается.
func go_to(screen_name: String) -> void:
	if _screen_root == null:
		return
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
	# --seed=… smoke: мастер можно пропустить (детерминированный мир, как раньше).
	if _seed_arg >= 0:
		_begin_single_player()
		return
	go_to(SCREEN_NEW_GAME)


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
	var screen: CoopScreen = CoopScreen.new()
	screen.setup(settings)
	screen.back_pressed.connect(func() -> void: go_to(SCREEN_MAIN_MENU))
	screen.host_requested.connect(_on_coop_host)
	screen.join_requested.connect(_on_coop_join)
	_screen_root.add_child(screen)


func _show_lobby() -> void:
	_show_background(true)
	var screen: LobbyScreen = LobbyScreen.new()
	screen.setup(lobby, data, _local_player_id)
	screen.back_pressed.connect(func() -> void: go_to(SCREEN_COOP))
	screen.add_bot_requested.connect(_on_lobby_add_bot)
	screen.start_requested.connect(_on_lobby_start)
	_screen_root.add_child(screen)


func _show_game() -> void:
	_show_background(false)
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
	if _boot_notice != "":
		host.show_toast(_boot_notice, _boot_notice_ok, 4.0)
		_boot_notice = ""


func _show_background(visible_now: bool) -> void:
	if _background != null:
		_background.visible = visible_now


# ---------------------------------------------------------------- Обработчики

func _on_single_player() -> void:
	if _seed_arg < 0:
		# v14: вместо старого диалога — пошаговый мастер (имя/мир → колонисты → старт).
		go_to(SCREEN_NEW_GAME)
		return
	_begin_single_player()


func _begin_single_player() -> void:
	_show_loading()
	await get_tree().process_frame
	await get_tree().process_frame
	lobby = LobbyState.new()
	var p: LobbyPlayer = lobby.add_player(settings.nickname, settings.faction, true, true)
	_local_player_id = p.id if p != null else 0
	_start_session()


	_hide_loading()

func _on_coop_host(nickname: String) -> void:
	lobby = LobbyState.new()
	var p: LobbyPlayer = lobby.add_player(nickname, settings.faction, true, true)
	_local_player_id = p.id if p != null else 0
	settings.nickname = nickname
	go_to(SCREEN_LOBBY)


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
	var res: Dictionary = SaveSystem.save_game(_save_name, session, _game_save_meta())
	if bool(res.get("ok", false)):
		_save_name = String(res.get("name", _save_name))
		session.save_name = _save_name
		_boot_notice = "Сохранено: %s" % _save_name
		_boot_notice_ok = true
	else:
		_boot_notice = "Игра создана, но автосохранение не удалось: %s. Esc → «Сохранить игру» попробует снова." % String(res.get("reason", "ошибка"))
		_boot_notice_ok = false
	_hide_loading()
	go_to(SCREEN_GAME)


func _on_save_load_requested(save_name: String) -> void:
	var loaded: GameSession = SaveSystem.load_game(save_name, data)
	if loaded == null:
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


## Заглушка подключения: сети пока нет (этап 7), поэтому создаём локального игрока
## в том же лобби. Когда появится ENet, здесь будет запрос к хосту по адресу.
func _on_coop_join(nickname: String, address: String) -> void:
	lobby = LobbyState.new()
	var host: LobbyPlayer = lobby.add_player("Хост", settings.faction, true, false)
	if host != null:
		host.ready = true
	var me: LobbyPlayer = lobby.add_player(nickname, settings.faction, false, true)
	_local_player_id = me.id if me != null else 0
	settings.nickname = nickname
	print("Кооператив: подключение-заглушка к %s (сеть будет на этапе 7)" % address)
	go_to(SCREEN_LOBBY)


func _on_lobby_add_bot() -> void:
	if lobby == null:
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


func _on_lobby_start() -> void:
	if lobby == null or not lobby.can_start():
		return
	_refresh_lobby_screen()
	_start_session()


func _on_game_to_menu() -> void:
	session = null
	_host = null
	_boot_notice = ""
	go_to(SCREEN_MAIN_MENU)


func _on_quit() -> void:
	get_tree().quit()


func _start_session() -> void:
	var chosen_seed: int = _seed_arg if _seed_arg >= 0 else (_gen_settings.world_seed if _gen_settings != null else -1)
	_save_name = ""
	_start_setup = {}
	session = GameSession.new(chosen_seed, null, [], _gen_settings)
	go_to(SCREEN_GAME)


func _refresh_lobby_screen() -> void:
	for child: Node in _screen_root.get_children():
		if child is LobbyScreen:
			(child as LobbyScreen).refresh()


## Поддержка аргумента вида `-- --seed=12345`.
func _read_seed_arg() -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			return int(arg.trim_prefix("--seed="))
	return -1

## Экран загрузки: фон меню + надпись, пока строится мир.
var _loading: Control = null

func _show_loading(text_value: String = "Формирование планеты…") -> void:
	if _loading != null:
		return
	_loading = MenuBackground.new()
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var lb: Label = UiTheme.label(text_value, 28, UiTheme.TEXT)
	lb.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_loading.add_child(lb)
	add_child(_loading)

func _hide_loading() -> void:
	if _loading != null:
		_loading.queue_free()
		_loading = null
