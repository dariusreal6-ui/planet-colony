class_name SettingsScreen
extends Control
## Экран настроек: громкость, видео (полноэкранный режим и масштаб окна), ник и
## фракция по умолчанию, режим отладки, настройки клавиш (действие -> клавиша).
## Работает с GameSettings: при изменении обновляет объект, по кнопке «Сохранить» —
## apply() + save_to(). Логика хранения в GameSettings, здесь только ввод.

signal back_pressed
signal saved

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const Graphics = preload("res://scripts/ui/graphics_settings.gd")
const SLIDER_STEP: float = 0.01
const UI_SCALE_STEP: float = 0.05

var settings: GameSettings = null
var data: GameData = null
## Куда сохранять (по умолчанию user://settings.cfg; тесты подменяют на tmp-файл).
var save_path: String = GameSettings.DEFAULT_PATH

var _master: HSlider = null
var _music: HSlider = null
var _sfx: HSlider = null
var _fullscreen: CheckButton = null
var _nickname: LineEdit = null
var _faction_picker: OptionButton = null
var _faction_ids: Array[String] = []
var _faction_desc: Label = null
var _faction_bonus: Label = null
var _status: Label = null
var _debug: CheckButton = null
## Подсказки управления на глобальной карте.
var _hints: CheckButton = null
var _ui_scale: HSlider = null
var _ui_scale_pct: Label = null
## Графика 3D-вида поселения: качество теней, погода, туман, облака.
var _shadow_quality: OptionButton = null
var _weather_effects: CheckButton = null
var _fog: CheckButton = null
var _clouds: CheckButton = null
## Этап Б: «Графика и интерфейс» — пресеты, разрешение, режим окна, UI scale,
## VSync, лимит FPS, 3D render scale, тени, MSAA, дальность прорисовки.
var _preset_picker: OptionButton = null
var _resolution_picker: OptionButton = null
var _resolution_values: Array[Vector2i] = []
var _window_mode_picker: OptionButton = null
var _vsync: CheckButton = null
var _fps_limit_picker: OptionButton = null
var _render_scale: HSlider = null
var _render_scale_pct: Label = null
var _msaa_picker: OptionButton = null
var _draw_distance: HSlider = null
var _draw_distance_lbl: Label = null
## Защита от рекурсии при программной установке значений контролов.
var _syncing_ui: bool = false
var _key_buttons: Dictionary = {}
var _key_status: Label = null
## Действие, для которого сейчас ждём новую клавишу ("" — не ждём).
var _capture_action: String = ""


## Вызывается до добавления в дерево: settings и data обязательны.
func setup(p_settings: GameSettings, p_data: GameData) -> void:
	settings = p_settings
	data = p_data


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.apply_menu_theme(self)
	UiTheme.add_backdrop(self, "screen")
	if settings == null:
		settings = GameSettings.new()
	if data == null:
		data = GameData.get_instance()

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 0)
	panel.add_theme_stylebox_override("panel", HudFx.shield_style(true, 26, 18, 24))
	UiTheme.add_panel_frame(panel)
	center.add_child(panel)

	var outer: VBoxContainer = VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	outer.add_child(head)
	var crest: Control = UiTheme.crest(42.0)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(crest)
	var hcol: VBoxContainer = VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", 0)
	head.add_child(hcol)
	hcol.add_child(UiTheme.heading("Настройки", 31, UiTheme.IVORY, false))
	hcol.add_child(UiTheme.tagline("Свиток уклада · Хроники колонии", 13, Color("#cdbb94")))
	outer.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.34)))

	# Прокрутка: с настройками клавиш экран не влезает в небольшие окна —
	# теперь содержимое прокручивается, а кнопки всегда видны внизу.
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(636, 388)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(root)

	# --- Звук ---
	root.add_child(_section("Звук"))
	_master = _add_slider(root, "Общая громкость", settings.master_volume)
	_music = _add_slider(root, "Музыка", settings.music_volume)
	_sfx = _add_slider(root, "Эффекты", settings.sfx_volume)

	# --- Графика и интерфейс (этап Б) ---
	root.add_child(_section("Графика и интерфейс"))
	_build_graphics_section(root)

	# --- Интерфейс ---
	root.add_child(_section("Интерфейс"))
	_hints = CheckButton.new()
	_hints.text = "Показывать подсказки управления на глобальной карте"
	_hints.button_pressed = settings.show_map_hints
	root.add_child(_hints)

	# --- Отладка ---
	root.add_child(_section("Отладка"))
	_debug = CheckButton.new()
	_debug.text = "Показывать tick, seed и state_hash на HUD"
	_debug.button_pressed = settings.debug_mode
	root.add_child(_debug)
	var debug_note: Label = UiTheme.label("Журнал решений и служебные числа видны только при включённой отладке.", 14, UiTheme.TEXT_DIM)
	debug_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	debug_note.custom_minimum_size = Vector2(540, 0)
	root.add_child(debug_note)

	# --- Профиль ---
	root.add_child(_section("Профиль"))
	var nick_row: HBoxContainer = HBoxContainer.new()
	nick_row.add_theme_constant_override("separation", 12)
	var nick_label: Label = UiTheme.label("Ник", 16, UiTheme.TEXT_DIM)
	nick_label.custom_minimum_size = Vector2(200, 0)
	nick_row.add_child(nick_label)
	_nickname = LineEdit.new()
	_nickname.text = settings.nickname
	_nickname.max_length = 20
	_nickname.placeholder_text = "Игрок"
	_nickname.custom_minimum_size = Vector2(320, 0)
	nick_row.add_child(_nickname)
	root.add_child(nick_row)

	var faction_row: HBoxContainer = HBoxContainer.new()
	faction_row.add_theme_constant_override("separation", 12)
	var faction_label: Label = UiTheme.label("Фракция", 16, UiTheme.TEXT_DIM)
	faction_label.custom_minimum_size = Vector2(200, 0)
	faction_row.add_child(faction_label)
	_faction_picker = OptionButton.new()
	_faction_picker.custom_minimum_size = Vector2(320, 0)
	_faction_ids = data.faction_ids()
	for fid: String in _faction_ids:
		_faction_picker.add_item(data.faction_title(fid))
	_faction_picker.item_selected.connect(_on_faction_selected)
	faction_row.add_child(_faction_picker)
	root.add_child(faction_row)

	_faction_desc = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_faction_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_faction_desc.custom_minimum_size = Vector2(540, 0)
	root.add_child(_faction_desc)

	_faction_bonus = UiTheme.label("", 14, UiTheme.WARN)
	_faction_bonus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_faction_bonus.custom_minimum_size = Vector2(540, 0)
	root.add_child(_faction_bonus)

	# Выбрать текущую фракцию из настроек (если она есть в данных).
	var idx: int = _faction_ids.find(settings.faction)
	if idx < 0 and not _faction_ids.is_empty():
		idx = 0
		settings.faction = _faction_ids[0]
	if idx >= 0:
		_faction_picker.select(idx)
	_refresh_faction_text()

	# --- Клавиши ---
	root.add_child(_section("Настройки клавиш"))
	for action: String in GameSettings.ACTIONS:
		root.add_child(_build_key_row(action))
	var key_note: Label = UiTheme.label("Нажмите на поле с клавишей, чтобы назначить новую (Esc — отмена).", 14, UiTheme.TEXT_DIM)
	key_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	key_note.custom_minimum_size = Vector2(540, 0)
	root.add_child(key_note)
	_key_status = UiTheme.label("", 14, UiTheme.WARN)
	root.add_child(_key_status)
	var key_buttons: HBoxContainer = HBoxContainer.new()
	key_buttons.alignment = BoxContainer.ALIGNMENT_END
	var reset_btn: Button = UiTheme.button("Сбросить клавиши", 38)
	reset_btn.custom_minimum_size = Vector2(220, 38)
	HudFx.outline_button(reset_btn, 13)
	reset_btn.pressed.connect(_on_reset_keys_pressed)
	key_buttons.add_child(reset_btn)
	root.add_child(key_buttons)
	_refresh_key_buttons()

	_status = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	outer.add_child(_status)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	outer.add_child(buttons)

	var apply_btn: Button = UiTheme.button("Применить", 44)
	apply_btn.custom_minimum_size = Vector2(160, 44)
	apply_btn.focus_mode = Control.FOCUS_NONE
	HudFx.outline_button(apply_btn, 15)
	apply_btn.pressed.connect(_on_apply_pressed)
	buttons.add_child(apply_btn)

	var save_btn: Button = UiTheme.button("Сохранить", 44)
	save_btn.custom_minimum_size = Vector2(180, 44)
	HudFx.accent_button(save_btn, 15)
	save_btn.pressed.connect(_on_save_pressed)
	buttons.add_child(save_btn)

	var back_btn: Button = UiTheme.button("Назад", 44)
	back_btn.custom_minimum_size = Vector2(160, 44)
	HudFx.outline_button(back_btn, 15)
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	buttons.add_child(back_btn)


## Секция «Графика и интерфейс»: компактные строки, всё в общем ScrollContainer.
func _build_graphics_section(parent: Control) -> void:
	_syncing_ui = true
	# --- Пресет ---
	_preset_picker = _add_option_row(parent, "Пресет графики", [])
	for pid: String in ["low", "medium", "high", "custom"]:
		_preset_picker.add_item(String(GameSettings.GRAPHICS_PRESET_TITLES.get(pid, pid)))
	_preset_picker.item_selected.connect(_on_preset_selected)
	# --- Разрешение ---
	_resolution_picker = _add_option_row(parent, "Разрешение экрана", [])
	_resolution_values.clear()
	var scr: Vector2i = Graphics.screen_size()
	_resolution_values.append(Vector2i(0, 0))
	_resolution_picker.add_item("Нативное (%d×%d)" % [scr.x, scr.y])
	for res: Vector2i in Graphics.RESOLUTIONS:
		_resolution_values.append(res)
		_resolution_picker.add_item("%d×%d" % [res.x, res.y])
	_resolution_picker.item_selected.connect(_on_resolution_selected)
	# --- Режим окна ---
	_window_mode_picker = _add_option_row(parent, "Режим окна", Graphics.WINDOW_TITLES)
	_window_mode_picker.item_selected.connect(_on_window_mode_selected)
	# --- UI Scale ---
	_ui_scale = _add_ui_scale_slider(parent, settings.ui_scale)
	_ui_scale.value_changed.connect(_on_ui_scale_changed)
	var ui_note: Label = UiTheme.label("Масштабируется только интерфейс (HUD, окна, меню); 3D-мир остаётся в полном разрешении. Авто: 1280×720 → 100%, 1920×1080 → 105%, 2560×1080 → 118%.", 13, UiTheme.TEXT_DIM)
	ui_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ui_note.custom_minimum_size = Vector2(560, 0)
	parent.add_child(ui_note)
	# --- VSync / лимит FPS ---
	_vsync = CheckButton.new()
	_vsync.text = "VSync (синхронизация с частотой экрана)"
	_vsync.button_pressed = settings.graphics_vsync
	_vsync.toggled.connect(_on_vsync_toggled)
	parent.add_child(_vsync)
	_fps_limit_picker = _add_option_row(parent, "Лимит FPS", Graphics.FPS_TITLES)
	_fps_limit_picker.item_selected.connect(_on_fps_limit_selected)
	# --- 3D Render Scale ---
	_render_scale = _add_pct_slider(parent, "3D Render Scale", 0.5, 1.0, 0.05, settings.graphics_render_scale)
	_render_scale.value_changed.connect(_on_render_scale_changed)
	# --- Тени / MSAA / дальность ---
	_shadow_quality = _add_option_row(parent, "Качество теней", GameSettings.GRAPHICS_SHADOW_TITLES)
	_shadow_quality.item_selected.connect(_on_graphics_control_changed)
	_msaa_picker = _add_option_row(parent, "Сглаживание MSAA", Graphics.MSAA_TITLES)
	_msaa_picker.item_selected.connect(_on_graphics_control_changed)
	_draw_distance = _add_slider_with_suffix(parent, "Дальность прорисовки", 60.0, 120.0, 5.0, settings.graphics_draw_distance, " м")
	_draw_distance.value_changed.connect(_on_draw_distance_changed)
	# --- Погода/туман/облака (совместимость с прежними настройками) ---
	_weather_effects = CheckButton.new()
	_weather_effects.text = "Погодные эффекты: дождь, снег, туман"
	_weather_effects.button_pressed = settings.graphics_weather_effects
	_weather_effects.toggled.connect(_on_legacy_graphics_toggled)
	parent.add_child(_weather_effects)
	_fog = CheckButton.new()
	_fog.text = "Туман и дымка над островом"
	_fog.button_pressed = settings.graphics_fog
	_fog.toggled.connect(_on_legacy_graphics_toggled)
	parent.add_child(_fog)
	_clouds = CheckButton.new()
	_clouds.text = "Облака при отдалении камеры"
	_clouds.button_pressed = settings.graphics_clouds
	_clouds.toggled.connect(_on_legacy_graphics_toggled)
	parent.add_child(_clouds)
	var graphics_note: Label = UiTheme.label("Пресет задаёт render scale, тени, MSAA, дальность, VSync и лимит FPS. Тени/облака — только в 3D-виде поселения; погода берётся из календаря. Изменения применяются сразу и сохраняются.", 13, UiTheme.TEXT_DIM)
	graphics_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	graphics_note.custom_minimum_size = Vector2(560, 0)
	parent.add_child(graphics_note)
	_load_graphics_controls()
	_syncing_ui = false


## Строка «подпись — OptionButton»; items добавляются вызывающим при необходимости.
func _add_option_row(parent: Control, text: String, items: Array) -> OptionButton:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label(text, 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var ob: OptionButton = OptionButton.new()
	ob.custom_minimum_size = Vector2(260, 0)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for it: String in items:
		ob.add_item(it)
	row.add_child(ob)
	parent.add_child(row)
	return ob


## Строка «подпись — HSlider — проценты» для 3D Render Scale.
func _add_pct_slider(parent: Control, text: String, min_v: float, max_v: float, step_v: float, value: float) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label(text, 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s: HSlider = HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = clampf(value, min_v, max_v)
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	var pct: Label = UiTheme.label("%d%%" % int(round(s.value * 100.0)), 16, UiTheme.TEXT)
	pct.custom_minimum_size = Vector2(56, 0)
	row.add_child(pct)
	if text == "3D Render Scale":
		_render_scale_pct = pct
	s.value_changed.connect(func(v: float) -> void: pct.text = "%d%%" % int(round(v * 100.0)))
	parent.add_child(row)
	return s


## Строка «подпись — HSlider — значение с суффиксом» (дальность прорисовки).
func _add_slider_with_suffix(parent: Control, text: String, min_v: float, max_v: float, step_v: float, value: float, suffix: String) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label(text, 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s: HSlider = HSlider.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step_v
	s.value = clampf(value, min_v, max_v)
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	var lbl: Label = UiTheme.label("%d%s" % [int(round(s.value)), suffix], 16, UiTheme.TEXT)
	lbl.custom_minimum_size = Vector2(56, 0)
	row.add_child(lbl)
	_draw_distance_lbl = lbl
	s.value_changed.connect(func(v: float) -> void: lbl.text = "%d%s" % [int(round(v)), suffix])
	parent.add_child(row)
	return s


## Программно выставить контролы из settings (без сигналов/рекурсии).
func _load_graphics_controls() -> void:
	if _preset_picker != null:
		var pi: int = ["low", "medium", "high", "custom"].find(settings.graphics_preset)
		_preset_picker.select(maxi(pi, 0))
	if _resolution_picker != null:
		var ri: int = _resolution_values.find(Vector2i(settings.screen_width, settings.screen_height))
		_resolution_picker.select(maxi(ri, 0))
	if _window_mode_picker != null:
		var wi: int = Graphics.WINDOW_MODES.find(settings.window_mode)
		_window_mode_picker.select(maxi(wi, 2))
	if _ui_scale != null:
		_ui_scale.set_value_no_signal(clampf(settings.ui_scale, GameSettings.UI_SCALE_MIN, GameSettings.UI_SCALE_MAX))
		if _ui_scale_pct != null:
			_ui_scale_pct.text = "%d%%" % int(round(settings.ui_scale * 100.0))
	if _vsync != null:
		_vsync.set_pressed_no_signal(settings.graphics_vsync)
	if _fps_limit_picker != null:
		_fps_limit_picker.select(maxi(Graphics.FPS_LIMITS.find(settings.graphics_fps_limit), 0))
	if _render_scale != null:
		_render_scale.set_value_no_signal(clampf(settings.graphics_render_scale, 0.5, 1.0))
		if _render_scale_pct != null:
			_render_scale_pct.text = "%d%%" % int(round(settings.graphics_render_scale * 100.0))
	if _shadow_quality != null:
		_shadow_quality.select(clampi(settings.graphics_shadow_quality, GameSettings.GRAPHICS_SHADOW_OFF, GameSettings.GRAPHICS_SHADOW_MAX))
	if _msaa_picker != null:
		_msaa_picker.select(clampi(settings.graphics_msaa, 0, 2))
	if _draw_distance != null:
		_draw_distance.set_value_no_signal(clampf(settings.graphics_draw_distance, 60.0, 120.0))
		if _draw_distance_lbl != null:
			_draw_distance_lbl.text = "%d м" % int(round(settings.graphics_draw_distance))
	if _weather_effects != null:
		_weather_effects.set_pressed_no_signal(settings.graphics_weather_effects)
	if _fog != null:
		_fog.set_pressed_no_signal(settings.graphics_fog)
	if _clouds != null:
		_clouds.set_pressed_no_signal(settings.graphics_clouds)


## Живое применение: сразу к движку + запись в user://settings.cfg.
func _apply_and_save_live(msg: String) -> void:
	if settings == null:
		return
	_sync_settings()
	settings.apply()
	settings.save_to(save_path)
	if _status != null:
		_status.text = msg


func _on_preset_selected(index: int) -> void:
	if _syncing_ui or settings == null:
		return
	var ids: Array[String] = ["low", "medium", "high", "custom"]
	var pid: String = ids[clampi(index, 0, 3)]
	if pid == "custom":
		return
	_syncing_ui = true
	settings.apply_preset(pid)
	_load_graphics_controls()
	_syncing_ui = false
	_apply_and_save_live("Пресет «%s» применён и сохранён" % String(GameSettings.GRAPHICS_PRESET_TITLES.get(pid, pid)))


func _on_resolution_selected(index: int) -> void:
	if _syncing_ui or settings == null or index < 0 or index >= _resolution_values.size():
		return
	var res: Vector2i = _resolution_values[index]
	settings.screen_width = res.x
	settings.screen_height = res.y
	if settings.ui_scale_auto:
		var eff: Vector2i = res if res.x > 0 and res.y > 0 else Graphics.screen_size()
		settings.ui_scale = Graphics.auto_ui_scale_for(eff)
		_syncing_ui = true
		_load_graphics_controls()
		_syncing_ui = false
	_apply_and_save_live("Разрешение: %s" % _resolution_picker.get_item_text(index))


func _on_window_mode_selected(index: int) -> void:
	if _syncing_ui or settings == null:
		return
	settings.window_mode = Graphics.WINDOW_MODES[clampi(index, 0, 2)]
	settings.fullscreen = settings.window_mode == GameSettings.WINDOW_MODE_EXCLUSIVE
	_apply_and_save_live("Режим окна: %s" % String(GameSettings.WINDOW_MODE_TITLES.get(settings.window_mode, settings.window_mode)))


func _on_ui_scale_changed(v: float) -> void:
	if _ui_scale_pct != null:
		_ui_scale_pct.text = "%d%%" % int(round(v * 100.0))
	if _syncing_ui or settings == null:
		return
	settings.set_ui_scale_manual(v)
	_apply_and_save_live("Масштаб интерфейса: %d%%" % int(round(v * 100.0)))


func _on_vsync_toggled(pressed: bool) -> void:
	if _syncing_ui or settings == null:
		return
	settings.graphics_vsync = pressed
	_mark_custom()
	_apply_and_save_live("VSync: %s" % ("вкл" if pressed else "выкл"))


func _on_fps_limit_selected(index: int) -> void:
	if _syncing_ui or settings == null:
		return
	settings.graphics_fps_limit = Graphics.FPS_LIMITS[clampi(index, 0, 3)]
	_mark_custom()
	_apply_and_save_live("Лимит FPS: %s" % _fps_limit_picker.get_item_text(index))


func _on_render_scale_changed(v: float) -> void:
	if _syncing_ui or settings == null:
		return
	settings.graphics_render_scale = clampf(v, 0.5, 1.0)
	_mark_custom()
	_apply_and_save_live("3D Render Scale: %d%%" % int(round(v * 100.0)))


func _on_draw_distance_changed(v: float) -> void:
	if _syncing_ui or settings == null:
		return
	settings.graphics_draw_distance = clampf(v, 60.0, 120.0)
	_mark_custom()
	_apply_and_save_live("Дальность прорисовки: %d м" % int(round(v)))


## Изменение отдельного параметра пресета → пресет становится «Настраиваемое».
func _mark_custom() -> void:
	settings.graphics_preset = GameSettings.GRAPHICS_PRESET_CUSTOM
	if _preset_picker != null:
		_preset_picker.select(3)


func _on_graphics_control_changed(_index: int = 0) -> void:
	if _syncing_ui or settings == null:
		return
	_mark_custom()
	_apply_and_save_live("Применено и сохранено")


func _on_legacy_graphics_toggled(_pressed: bool = false) -> void:
	if _syncing_ui or settings == null:
		return
	_apply_and_save_live("Применено и сохранено")


func _section(text: String) -> Label:
	var l: Label = UiTheme.heading(text, 18, UiTheme.ACCENT, false)
	return l


func _add_slider(parent: Control, text: String, value: float) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label(text, 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s: HSlider = HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = SLIDER_STEP
	s.value = value
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	var pct: Label = UiTheme.label("%d%%" % int(round(value * 100.0)), 16, UiTheme.TEXT)
	pct.custom_minimum_size = Vector2(56, 0)
	row.add_child(pct)
	s.value_changed.connect(func(v: float) -> void: pct.text = "%d%%" % int(round(v * 100.0)))
	parent.add_child(row)
	return s


## Масштаб окна (интерфейса): 0.75..1.5 шагом 0.05, рядом — проценты.
func _add_ui_scale_slider(parent: Control, value: float) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label("Масштаб окна", 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s: HSlider = HSlider.new()
	s.min_value = GameSettings.UI_SCALE_MIN
	s.max_value = GameSettings.UI_SCALE_MAX
	s.step = UI_SCALE_STEP
	s.value = clampf(value, GameSettings.UI_SCALE_MIN, GameSettings.UI_SCALE_MAX)
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(s)
	_ui_scale_pct = UiTheme.label("%d%%" % int(round(s.value * 100.0)), 16, UiTheme.TEXT)
	_ui_scale_pct.custom_minimum_size = Vector2(56, 0)
	row.add_child(_ui_scale_pct)
	s.value_changed.connect(func(v: float) -> void: _ui_scale_pct.text = "%d%%" % int(round(v * 100.0)))
	parent.add_child(row)
	return s


## Строка настройки клавиши: название действия и кнопка с текущей клавишей.
func _build_key_row(action: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l: Label = UiTheme.label(String(GameSettings.ACTION_TITLES.get(action, action)), 16, UiTheme.TEXT_DIM)
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var b: Button = UiTheme.button("", 38)
	b.custom_minimum_size = Vector2(220, 38)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void: _begin_capture(action))
	row.add_child(b)
	_key_buttons[action] = b
	return row


func _refresh_key_buttons() -> void:
	for action: String in _key_buttons.keys():
		var b: Button = _key_buttons[action] as Button
		if b == null:
			continue
		b.text = "…" if action == _capture_action else GameSettings.key_label(settings.key_for(action))


## Начать ожидание новой клавиши для действия.
func _begin_capture(action: String) -> void:
	_capture_action = action
	_key_status.text = "Нажмите клавишу для «%s» (Esc — отмена)" % String(GameSettings.ACTION_TITLES.get(action, action))
	_refresh_key_buttons()


func _end_capture(message: String = "") -> void:
	_capture_action = ""
	_key_status.text = message
	_refresh_key_buttons()


func _input(event: InputEvent) -> void:
	if _capture_action == "":
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	var code: int = int(key.keycode)
	if code == KEY_ESCAPE:
		_end_capture("Назначение клавиши отменено")
		_consume_input()
		return
	var action: String = _capture_action
	var action_title: String = String(GameSettings.ACTION_TITLES.get(action, action))
	if settings.set_key(action, code):
		_end_capture("Клавиша «%s» назначена на «%s»" % [GameSettings.key_label(code), action_title])
		_consume_input()
		return
	var owner_action: String = ""
	for other: String in GameSettings.ACTIONS:
		if other != action and settings.key_for(other) == code:
			owner_action = String(GameSettings.ACTION_TITLES.get(other, other))
	_end_capture("Клавиша «%s» уже занята: %s" % [GameSettings.key_label(code), owner_action])
	_consume_input()


func _consume_input() -> void:
	if is_inside_tree() and get_viewport() != null:
		get_viewport().set_input_as_handled()


func _on_reset_keys_pressed() -> void:
	settings.reset_keys()
	_end_capture("Клавиши сброшены по умолчанию")


func _on_faction_selected(index: int) -> void:
	if index >= 0 and index < _faction_ids.size():
		settings.faction = _faction_ids[index]
		_refresh_faction_text()


func _refresh_faction_text() -> void:
	var entry: Dictionary = data.faction_entry(settings.faction)
	_faction_desc.text = String(entry.get("description", ""))
	var bonus: Dictionary = entry.get("bonus", {}) as Dictionary
	if bonus.is_empty():
		_faction_bonus.text = ""
		return
	var suffix: String = "" if data.faction_bonuses_active() else " (бонусы пока не активны — будут позже)"
	_faction_bonus.text = "Бонус: %s — %s%s" % [String(bonus.get("title", "")), String(bonus.get("text", "")), suffix]


func _sync_settings() -> void:
	settings.master_volume = float(_master.value)
	settings.music_volume = float(_music.value)
	settings.sfx_volume = float(_sfx.value)
	if _fullscreen != null:
		settings.fullscreen = _fullscreen.button_pressed
	if _ui_scale != null:
		var want_us: float = clampf(float(_ui_scale.value), GameSettings.UI_SCALE_MIN, GameSettings.UI_SCALE_MAX)
		if not is_equal_approx(want_us, settings.ui_scale):
			settings.set_ui_scale_manual(want_us)
	settings.debug_mode = _debug.button_pressed
	settings.show_map_hints = _hints.button_pressed
	settings.nickname = _nickname.text
	if _preset_picker != null and _preset_picker.selected >= 0 and _preset_picker.selected < 3:
		settings.graphics_preset = ["low", "medium", "high"][_preset_picker.selected]
	if _window_mode_picker != null:
		settings.window_mode = Graphics.WINDOW_MODES[clampi(_window_mode_picker.selected, 0, 2)]
		settings.fullscreen = settings.window_mode == GameSettings.WINDOW_MODE_EXCLUSIVE
	if _resolution_picker != null and _resolution_picker.selected >= 0 and _resolution_picker.selected < _resolution_values.size():
		var rv: Vector2i = _resolution_values[_resolution_picker.selected]
		settings.screen_width = rv.x
		settings.screen_height = rv.y
	if _shadow_quality != null:
		settings.graphics_shadow_quality = clampi(_shadow_quality.selected, GameSettings.GRAPHICS_SHADOW_OFF, GameSettings.GRAPHICS_SHADOW_MAX)
	if _weather_effects != null:
		settings.graphics_weather_effects = _weather_effects.button_pressed
	if _fog != null:
		settings.graphics_fog = _fog.button_pressed
	if _clouds != null:
		settings.graphics_clouds = _clouds.button_pressed
	if _vsync != null:
		settings.graphics_vsync = _vsync.button_pressed
	if _fps_limit_picker != null:
		settings.graphics_fps_limit = Graphics.FPS_LIMITS[clampi(_fps_limit_picker.selected, 0, 3)]
	if _render_scale != null:
		settings.graphics_render_scale = clampf(float(_render_scale.value), 0.5, 1.0)
	if _msaa_picker != null:
		settings.graphics_msaa = clampi(_msaa_picker.selected, 0, 2)
	if _draw_distance != null:
		settings.graphics_draw_distance = clampf(float(_draw_distance.value), 60.0, 120.0)


func _on_apply_pressed() -> void:
	# Применить к движку (звук, окно, масштаб), не записывая файл настроек.
	_capture_action = ""
	_sync_settings()
	settings.apply()
	_status.text = "Применено (файл не записан — «Сохранить» пишет на диск)"


func _on_save_pressed() -> void:
	_capture_action = ""
	_sync_settings()
	settings.apply()
	settings.save_to(save_path)
	_refresh_key_buttons()
	_nickname.text = settings.nickname
	_load_graphics_controls()
	_status.text = "Сохранено"
	saved.emit()
