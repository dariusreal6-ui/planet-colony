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


# ---------------------------------------------------------------- Экраны

func _show_main_menu() -> void:
	_show_background(true)
	var screen: MainMenuScreen = MainMenuScreen.new()
	screen.single_player_pressed.connect(_on_single_player)
	screen.coop_pressed.connect(func() -> void: go_to(SCREEN_COOP))
	screen.settings_pressed.connect(func() -> void: go_to(SCREEN_SETTINGS))
	screen.quit_pressed.connect(_on_quit)
	_screen_root.add_child(screen)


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
	_screen_root.add_child(host)


func _show_background(visible_now: bool) -> void:
	if _background != null:
		_background.visible = visible_now


# ---------------------------------------------------------------- Обработчики

func _on_single_player() -> void:
	if _seed_arg < 0:
		if _new_game_dialog != null:
			return
		var dlg: Control = load("res://scripts/ui/new_game_dialog.gd").new()
		_new_game_dialog = dlg
		# Диалог обязан жить в полноэкранном _screen_root (CanvasLayer + тема),
		# иначе Control с full-rect якорями оказывается вне раскладки/под фоном.
		_screen_root.add_child(dlg)
		dlg.start_requested.connect(func(s: WorldGenSettings) -> void:
			_gen_settings = s
			_new_game_dialog = null
			_begin_single_player())
		dlg.cancelled.connect(func() -> void:
			_new_game_dialog = null)
		dlg.open(_gen_settings)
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
	go_to(SCREEN_MAIN_MENU)


func _on_quit() -> void:
	get_tree().quit()


func _start_session() -> void:
	var chosen_seed: int = _seed_arg if _seed_arg >= 0 else (_gen_settings.world_seed if _gen_settings != null else -1)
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

func _show_loading() -> void:
	if _loading != null:
		return
	_loading = MenuBackground.new()
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var lb: Label = UiTheme.label("Формирование планеты…", 28, UiTheme.TEXT)
	lb.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_loading.add_child(lb)
	add_child(_loading)

func _hide_loading() -> void:
	if _loading != null:
		_loading.queue_free()
		_loading = null
