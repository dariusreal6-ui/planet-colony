class_name ViewHost
extends Control
## Хост двух видов: колония (GameScreen) и карта планеты (GlobalMapScreen).
## Оба экрана создаются один раз и живут всё время игры; переключение — только
## видимостью (без загрузки сцен и без пересоздания GameSession).
## Общая модель выделения и камера каждого вида сохраняются между переключениями.
## Логика мира не здесь: виды только читают WorldState и шлют команды через CommandProcessor.

signal menu_requested
signal save_requested
signal save_and_exit_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"
var selection: SelectionModel = null

var colony_view: GameScreen = null
var map_view: GlobalMapScreen = null

var _showing_map: bool = false
var _back_sector: int = -1

## Этап Б: прогрев шейдеров/пайплайнов первого 3D-вида. Несколько кадров сцена
## рендерится под экраном загрузки (main._finish_loading_after_warmup), поэтому
## после показа игра идёт ровно с первых секунд. Один раз на процесс; в headless
## и в тестах не блокирует (асинхронно, прерывается при переключении на карту).
const WARMUP_FRAMES: int = 24
static var _warmed_once: bool = false
var _warmup_running: bool = false

## Настройки игры (клавиши, режим отладки, масштаб окна). null — значения по умолчанию.
var settings: GameSettings = null
## Меню игры (Esc) и вложенный экран настроек. Только UI: мир и state_hash не меняет.
var _game_menu: Control = null
var _settings_overlay: Control = null
var _save_notice: Label = null
var _toast: PanelContainer = null
var _toast_until: int = 0


func setup(p_session: GameSession, p_faction: String = "human", p_selection: SelectionModel = null) -> void:
	session = p_session
	data = session.data if session != null else null
	faction_id = p_faction if p_faction != "" else "human"
	selection = p_selection if p_selection != null else SelectionModel.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if session == null or colony_view != null:
		return

	colony_view = GameScreen.new()
	colony_view.setup(session, faction_id)
	colony_view.selection = selection
	colony_view.view_host = self
	colony_view.settings = settings
	colony_view.menu_requested.connect(_on_colony_menu)
	add_child(colony_view)

	map_view = GlobalMapScreen.new()
	map_view.setup(session, faction_id, selection)
	map_view.view_host = self
	map_view.settings = settings
	map_view.enter_colony_requested.connect(show_colony)
	map_view.back_requested.connect(_on_map_back_requested)
	add_child(map_view)

	_back_sector = colony_view.sector_id
	map_view._back_sector = _back_sector
	map_view.visible = false
	_start_warmup()


## Асинхронный прогрев: сцена уже в дереве и рендерится (загрузочный экран сверху).
func _start_warmup() -> void:
	if DisplayServer.get_name() == "headless" or _warmed_once:
		return
	if colony_view == null or _showing_map:
		return
	_warmed_once = true
	_warmup_running = true
	for i: int in range(WARMUP_FRAMES):
		if not is_inside_tree() or colony_view == null or not is_instance_valid(colony_view):
			break
		if _showing_map or not colony_view.visible:
			break
		await get_tree().process_frame
	_warmup_running = false


## Дождаться окончания прогрева (main держит экран загрузки, пока идёт прогрев).
func wait_warmup() -> void:
	while _warmup_running and is_inside_tree():
		await get_tree().process_frame


func _on_colony_menu() -> void:
	menu_requested.emit()


func _on_map_back_requested() -> void:
	open_game_menu()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		# F5 — быстрое сохранение текущей партии (под её save_name) в любой момент игры.
		if int((event as InputEventKey).keycode) == KEY_F5 and session != null:
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
			save_requested.emit()
			return
	if _game_menu == null:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var code: int = int((event as InputEventKey).keycode)
		var menu_key: int = GameSettings.default_key("menu")
		if settings != null:
			menu_key = settings.key_for("menu")
		if code == menu_key:
			if _settings_overlay != null:
				close_settings_overlay()
			else:
				close_game_menu()
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()


## Показать карту планеты (Enter / Esc из вида колонии).
func show_map() -> void:
	if session == null or map_view == null or colony_view == null:
		return
	_back_sector = colony_view.sector_id
	map_view._back_sector = _back_sector
	map_view.select_sector(colony_view.sector_id)
	_showing_map = true
	colony_view.visible = false
	map_view.visible = true


## Причина, по которой нельзя войти в поселение сектора ("" — можно войти).
## Ui показывает её короткой подсказкой вместо тихого перехода в другой сектор.
func colony_enter_reason(sector_id: int) -> String:
	if session == null or session.world == null:
		return "мир ещё не создан"
	var w: WorldState = session.world
	if sector_id < 0:
		return "сектор не выбран"
	if w.get_sector(sector_id) == null:
		return "сектора %d не существует" % (sector_id + 1)
	var colony: Colony = w.colony_in_sector(sector_id)
	if colony == null:
		return "в секторе %d нет поселения" % (sector_id + 1)
	if colony.owner != 1:
		return "поселение сектора %d не ваше" % (sector_id + 1)
	return ""


## Показать вид колонии (двойной клик по сектору / Esc с карты / кнопка «В поселение»).
## Возвращает true, если переход состоялся (в сектор с поселением).
func show_colony(sector_id: int = -1) -> bool:
	if session == null or map_view == null or colony_view == null:
		return false
	var sid: int = sector_id
	if sid < 0:
		sid = colony_view.sector_id
	var w: WorldState = session.world
	# Молчаливой подмены сектора нет: без поселения — не переходим (причину
	# показывает colony_enter_reason). Исключение — сам вызов без аргумента из UX.
	if w != null and w.colony_in_sector(sid) == null:
		if sector_id >= 0:
			return false
		sid = colony_view.sector_id
	if sid >= 0 and sid != colony_view.sector_id:
		colony_view.sector_id = sid
		colony_view.selection.clear()
	_showing_map = false
	map_view.visible = false
	colony_view.visible = true
	return true


func toggle_view() -> void:
	if _showing_map:
		show_colony(_back_sector)
	else:
		show_map()


func is_map_visible() -> bool:
	return _showing_map


# ---------------------------------------------------------------- Меню игры (Esc)

## Открыто ли меню игры (пока открыто, клавиши видов не работают).
func is_game_menu_open() -> bool:
	return _game_menu != null


## Esc в любом виде: открыть меню игры (Продолжить / Настройки / заглушки).
## Только UI: мир, часы и state_hash не меняются.
func open_game_menu() -> void:
	if _game_menu != null or session == null:
		return
	_game_menu = Control.new()
	_game_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_game_menu.theme = UiTheme.menu_theme()
	add_child(_game_menu)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.02, 0.016, 0.012, 0.58)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_game_menu.add_child(dim)
	var veil: Control = UiTheme.backdrop("overlay")
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_game_menu.add_child(veil)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_menu.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(408, 0)
	panel.add_theme_stylebox_override("panel", HudFx.shield_style(true, 22, 16, 24))
	UiTheme.add_panel_frame(panel)
	center.add_child(panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var crest: Control = UiTheme.crest(42.0)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(crest)
	var hcol: VBoxContainer = VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", 0)
	head.add_child(hcol)
	hcol.add_child(UiTheme.heading("Меню игры", 26, UiTheme.IVORY, false))
	hcol.add_child(UiTheme.tagline("Передышка · Хроники колонии", 13, Color("#cdbb94")))
	col.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.34)))

	col.add_child(_menu_button("Продолжить", close_game_menu, "accent"))
	col.add_child(_menu_button("Сохранить игру  ·  F5", func() -> void:
		if _save_notice != null:
			_save_notice.text = "Сохранение…"
			_save_notice.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		save_requested.emit(), "outline"))
	col.add_child(_menu_button("Сохранить и выйти", func() -> void:
		if _save_notice != null:
			_save_notice.text = "Сохранение…"
		save_and_exit_requested.emit(), "outline"))
	col.add_child(_menu_button("Настройки", open_settings_overlay, "outline"))
	col.add_child(_menu_button("В главное меню", func() -> void:
		close_game_menu()
		menu_requested.emit(), "outline"))
	col.add_child(_menu_button("Выход из игры", func() -> void:
		get_tree().quit(), "danger"))
	_save_notice = UiTheme.label("", 12, HudFx.C_MINT)
	_save_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_notice.custom_minimum_size = Vector2(320, 0)
	_save_notice.tooltip_text = "Сохранение под именем текущей партии (SaveSystem.save_game). F5 — быстрое сохранение."
	col.add_child(_save_notice)


## Обновить статус сохранения в открытом меню игры («Сохранено: …» / ошибка).
func set_save_notice(text_value: String, ok: bool = true) -> void:
	if _save_notice != null:
		_save_notice.text = text_value
		_save_notice.add_theme_color_override("font_color", HudFx.C_MINT if ok else UiTheme.WARN)


## Короткое всплывающее уведомление поверх игры (например, «Сохранено» по F5).
func show_toast(text_value: String, ok: bool = true, seconds: float = 2.6) -> void:
	if _toast != null and is_instance_valid(_toast):
		_toast.queue_free()
		_toast = null
	_toast = PanelContainer.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.075, 0.06, 0.045, 0.97), UiTheme.ACCENT if ok else UiTheme.WARN, 8, 16, 9, 10))
	add_child(_toast)
	var lbl: Label = UiTheme.label(text_value, 13, HudFx.C_MINT if ok else UiTheme.WARN)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_child(lbl)
	_toast.reset_size()
	_toast.position = Vector2((1280.0 - _toast.size.x) * 0.5, 82.0)
	_toast_until = Time.get_ticks_msec() + int(seconds * 1000.0)


func _process(_delta: float) -> void:
	if _toast != null and is_instance_valid(_toast) and _toast_until > 0 and Time.get_ticks_msec() > _toast_until:
		_toast.queue_free()
		_toast = null
		_toast_until = 0


func _menu_button(text: String, handler: Callable, kind: String = "outline") -> Button:
	var b: Button = UiTheme.button(text, 44)
	b.custom_minimum_size = Vector2(364, 44)
	b.focus_mode = Control.FOCUS_NONE
	if kind == "accent":
		HudFx.accent_button(b, 15)
	elif kind == "danger":
		HudFx.danger_button(b, 14)
	else:
		HudFx.outline_button(b, 14)
	b.pressed.connect(handler)
	return b


## Закрыть меню игры (и вложенные настройки).
func close_game_menu() -> void:
	if _settings_overlay != null:
		close_settings_overlay()
	if _game_menu != null:
		_game_menu.queue_free()
		_game_menu = null


## Настройки из меню игры: тот же SettingsScreen, только поверх игры.
func open_settings_overlay() -> void:
	if _game_menu == null or _settings_overlay != null:
		return
	if settings == null:
		settings = GameSettings.new()
	var screen: SettingsScreen = SettingsScreen.new()
	screen.setup(settings, data)
	screen.back_pressed.connect(close_settings_overlay)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_menu.add_child(screen)
	_settings_overlay = screen


func close_settings_overlay() -> void:
	if _settings_overlay != null:
		_settings_overlay.queue_free()
		_settings_overlay = null
	if colony_view != null:
		colony_view.settings = settings
	if map_view != null:
		map_view.settings = settings
