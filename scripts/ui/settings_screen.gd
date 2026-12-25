class_name SettingsScreen
extends Control
## Экран настроек: громкость, полноэкранный режим, ник, фракция по умолчанию.
## Работает с GameSettings: при изменении обновляет объект, по кнопке «Сохранить» —
## apply() + save_to(). Логика хранения в GameSettings, здесь только ввод.

signal back_pressed
signal saved

const SLIDER_STEP: float = 0.01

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


## Вызывается до добавления в дерево: settings и data обязательны.
func setup(p_settings: GameSettings, p_data: GameData) -> void:
	settings = p_settings
	data = p_data


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if settings == null:
		settings = GameSettings.new()
	if data == null:
		data = GameData.get_instance()

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	panel.add_child(root)

	var title: Label = UiTheme.label("Настройки", 32, UiTheme.TEXT)
	root.add_child(title)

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

	_status = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	root.add_child(_status)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(buttons)

	var save_btn: Button = UiTheme.button("Сохранить", 44)
	save_btn.custom_minimum_size = Vector2(180, 44)
	save_btn.pressed.connect(_on_save_pressed)
	buttons.add_child(save_btn)

	var back_btn: Button = UiTheme.button("Назад", 44)
	back_btn.custom_minimum_size = Vector2(160, 44)
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	buttons.add_child(back_btn)


func _section(text: String) -> Label:
	var l: Label = UiTheme.label(text, 18, UiTheme.ACCENT)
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
	settings.nickname = _nickname.text


func _on_save_pressed() -> void:
	_sync_settings()
	settings.apply()
	settings.save_to()
	_nickname.text = settings.nickname
	_status.text = "Сохранено"
	saved.emit()
