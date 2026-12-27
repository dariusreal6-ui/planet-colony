class_name SettingsScreen
extends Control
## Экран настроек: громкость, видео (полноэкранный режим и масштаб окна), ник и
## фракция по умолчанию, режим отладки, настройки клавиш (действие -> клавиша).
## Работает с GameSettings: при изменении обновляет объект, по кнопке «Сохранить» —
## apply() + save_to(). Логика хранения в GameSettings, здесь только ввод.

signal back_pressed
signal saved

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const SLIDER_STEP: float = 0.01
const UI_SCALE_STEP: float = 0.05

var settings: GameSettings = null
var data: GameData = null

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

	# --- Видео ---
	root.add_child(_section("Видео"))
	_fullscreen = CheckButton.new()
	_fullscreen.text = "Полноэкранный режим"
	_fullscreen.button_pressed = settings.fullscreen
	root.add_child(_fullscreen)

	_ui_scale = _add_ui_scale_slider(root, settings.ui_scale)

	# --- Графика (3D-вид поселения) ---
	root.add_child(_section("Графика"))
	var shadow_row: HBoxContainer = HBoxContainer.new()
	shadow_row.add_theme_constant_override("separation", 12)
	var shadow_label: Label = UiTheme.label("Качество теней", 16, UiTheme.TEXT_DIM)
	shadow_label.custom_minimum_size = Vector2(200, 0)
	shadow_row.add_child(shadow_label)
	_shadow_quality = OptionButton.new()
	_shadow_quality.custom_minimum_size = Vector2(260, 0)
	for shadow_title: String in GameSettings.GRAPHICS_SHADOW_TITLES:
		_shadow_quality.add_item(shadow_title)
	_shadow_quality.select(clampi(settings.graphics_shadow_quality, GameSettings.GRAPHICS_SHADOW_OFF, GameSettings.GRAPHICS_SHADOW_MAX))
	shadow_row.add_child(_shadow_quality)
	root.add_child(shadow_row)

	_weather_effects = CheckButton.new()
	_weather_effects.text = "Погодные эффекты: дождь, снег, туман"
	_weather_effects.button_pressed = settings.graphics_weather_effects
	root.add_child(_weather_effects)
	_fog = CheckButton.new()
	_fog.text = "Туман и дымка над островом"
	_fog.button_pressed = settings.graphics_fog
	root.add_child(_fog)
	_clouds = CheckButton.new()
	_clouds.text = "Облака при отдалении камеры"
	_clouds.button_pressed = settings.graphics_clouds
	root.add_child(_clouds)
	var graphics_note: Label = UiTheme.label("Тени и облака — только в 3D-виде поселения; качество теней влияет на плавность. Погода берётся из календаря.", 14, UiTheme.TEXT_DIM)
	graphics_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	graphics_note.custom_minimum_size = Vector2(540, 0)
	root.add_child(graphics_note)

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
	settings.fullscreen = _fullscreen.button_pressed
	settings.ui_scale = clampf(float(_ui_scale.value), GameSettings.UI_SCALE_MIN, GameSettings.UI_SCALE_MAX)
	settings.debug_mode = _debug.button_pressed
	settings.show_map_hints = _hints.button_pressed
	settings.nickname = _nickname.text
	if _shadow_quality != null:
		settings.graphics_shadow_quality = clampi(_shadow_quality.selected, GameSettings.GRAPHICS_SHADOW_OFF, GameSettings.GRAPHICS_SHADOW_MAX)
	if _weather_effects != null:
		settings.graphics_weather_effects = _weather_effects.button_pressed
	if _fog != null:
		settings.graphics_fog = _fog.button_pressed
	if _clouds != null:
		settings.graphics_clouds = _clouds.button_pressed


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
	settings.save_to()
	_refresh_key_buttons()
	_nickname.text = settings.nickname
	_status.text = "Сохранено"
	saved.emit()
