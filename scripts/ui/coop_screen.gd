class_name CoopScreen
extends Control
## Меню подключения к кооперативу: создать лобби или подключиться по адресу.
## Настоящей сети пока нет (этап 7) — экран собирает только ввод (ник, адрес)
## и отдаёт его наружу сигналами; решения принимает main.gd.

signal back_pressed
signal host_requested(nickname: String)
signal join_requested(nickname: String, address: String)

var settings: GameSettings = null

var _nickname: LineEdit = null
var _address: LineEdit = null
var _hint: Label = null


func setup(p_settings: GameSettings) -> void:
	settings = p_settings


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if settings == null:
		settings = GameSettings.new()

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	panel.add_child(root)

	root.add_child(UiTheme.label("Кооператив", 32, UiTheme.TEXT))
	root.add_child(UiTheme.label("Игра на 2–4 игроков на одной планете. Выберите роль: хост создаёт лобби, остальные подключаются.", 15, UiTheme.TEXT_DIM))

	# --- Ник ---
	var nick_row: HBoxContainer = HBoxContainer.new()
	nick_row.add_theme_constant_override("separation", 12)
	var nick_label: Label = UiTheme.label("Ваш ник", 16, UiTheme.TEXT_DIM)
	nick_label.custom_minimum_size = Vector2(150, 0)
	nick_row.add_child(nick_label)
	_nickname = LineEdit.new()
	_nickname.text = settings.nickname
	_nickname.max_length = 20
	_nickname.placeholder_text = "Игрок"
	_nickname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nick_row.add_child(_nickname)
	root.add_child(nick_row)

	# --- Хост ---
	root.add_child(UiTheme.label("Создать игру", 18, UiTheme.ACCENT))
	var host_btn: Button = UiTheme.button("Создать лобби", 48)
	host_btn.pressed.connect(_on_host_pressed)
	root.add_child(host_btn)

	# --- Подключение ---
	root.add_child(UiTheme.label("Подключиться к игре", 18, UiTheme.ACCENT))
	var addr_row: HBoxContainer = HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 12)
	var addr_label: Label = UiTheme.label("Адрес хоста", 16, UiTheme.TEXT_DIM)
	addr_label.custom_minimum_size = Vector2(150, 0)
	addr_row.add_child(addr_label)
	_address = LineEdit.new()
	_address.text = "127.0.0.1"
	_address.placeholder_text = "127.0.0.1"
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addr_row.add_child(_address)
	root.add_child(addr_row)

	var join_btn: Button = UiTheme.button("Подключиться", 48)
	join_btn.pressed.connect(_on_join_pressed)
	root.add_child(join_btn)

	_hint = UiTheme.label("Сетевая игра появится позже (этап 7). Пока лобби работает локально: подключение создаёт заглушку второго игрока.", 14, UiTheme.WARN)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(560, 0)
	root.add_child(_hint)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(buttons)
	var back_btn: Button = UiTheme.button("Назад", 44)
	back_btn.custom_minimum_size = Vector2(160, 44)
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	buttons.add_child(back_btn)


func _current_nickname() -> String:
	return GameSettings.sanitize_nickname(_nickname.text)


func _on_host_pressed() -> void:
	var nick: String = _current_nickname()
	settings.nickname = nick
	host_requested.emit(nick)


func _on_join_pressed() -> void:
	var nick: String = _current_nickname()
	settings.nickname = nick
	join_requested.emit(nick, _address.text.strip_edges())
