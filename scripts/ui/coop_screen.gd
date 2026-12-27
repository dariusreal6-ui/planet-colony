class_name CoopScreen
extends Control
## Меню подключения к кооперативу: создать ENet-лобби (хост) или подключиться по адресу.
## Экран собирает ввод (ник, адрес, порт) и отдаёт его наружу сигналами; само соединение
## и лобби ведёт Net (автозагрузка) через main.gd.

signal back_pressed
signal host_requested(nickname: String)
signal join_requested(nickname: String, address: String)

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const DEFAULT_PORT: int = 7777

var settings: GameSettings = null

var _nickname: LineEdit = null
var _address: LineEdit = null
var _port: LineEdit = null
var _hint: Label = null
var _status: Label = null
var _host_btn: Button = null
var _join_btn: Button = null


func setup(p_settings: GameSettings) -> void:
	settings = p_settings


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.apply_menu_theme(self)
	UiTheme.add_backdrop(self, "screen")
	if settings == null:
		settings = GameSettings.new()

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 0)
	panel.add_theme_stylebox_override("panel", HudFx.shield_style(true, 26, 20, 22))
	UiTheme.add_panel_frame(panel)
	center.add_child(panel)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 11)
	panel.add_child(root)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	var crest: Control = UiTheme.crest(44.0)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(crest)
	var hcol: VBoxContainer = VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", 2)
	head.add_child(hcol)
	hcol.add_child(UiTheme.heading("Кооператив", 31, UiTheme.IVORY, false))
	hcol.add_child(UiTheme.tagline("Общее знамя · Хроники колонии", 13, Color("#cdbb94")))
	var sub_lbl: Label = UiTheme.label("Игра на 2–4 игроков на одной планете. Выберите роль: хозяин создаёт лобби, остальные подключаются.", 14, UiTheme.TEXT_DIM)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hcol.add_child(sub_lbl)
	root.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.34)))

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
	root.add_child(UiTheme.section("СОЗДАТЬ ИГРУ"))
	_host_btn = UiTheme.button("Создать лобби", 48)
	HudFx.accent_button(_host_btn, 15)
	_host_btn.pressed.connect(_on_host_pressed)
	root.add_child(_host_btn)

	# --- Подключение ---
	root.add_child(UiTheme.section("ПОДКЛЮЧИТЬСЯ К ИГРЕ"))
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
	var port_label: Label = UiTheme.label("Порт", 16, UiTheme.TEXT_DIM)
	port_label.custom_minimum_size = Vector2(50, 0)
	addr_row.add_child(port_label)
	_port = LineEdit.new()
	_port.text = str(DEFAULT_PORT)
	_port.placeholder_text = str(DEFAULT_PORT)
	_port.max_length = 5
	_port.custom_minimum_size = Vector2(90, 0)
	addr_row.add_child(_port)
	root.add_child(addr_row)

	_join_btn = UiTheme.button("Подключиться", 48)
	HudFx.outline_button(_join_btn, 15)
	_join_btn.add_theme_font_override("font", UiTheme.serif_font(600))
	_join_btn.pressed.connect(_on_join_pressed)
	root.add_child(_join_btn)

	_status = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(560, 0)
	root.add_child(_status)

	_hint = UiTheme.label("Сеть ENet: хозяин открывает порт, остальные подключаются по адресу. Все играют за одну колонию.", 13, UiTheme.TEXT_DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(560, 0)
	root.add_child(_hint)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(buttons)
	var back_btn: Button = UiTheme.button("Назад", 44)
	back_btn.custom_minimum_size = Vector2(160, 44)
	HudFx.outline_button(back_btn, 14)
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	buttons.add_child(back_btn)


func _current_nickname() -> String:
	return GameSettings.sanitize_nickname(_nickname.text)


## Порт из поля ввода (при некорректном — 0 и сообщение об ошибке).
func get_port() -> int:
	if _port == null:
		return DEFAULT_PORT
	var txt: String = _port.text.strip_edges()
	if not txt.is_valid_int():
		show_error("Порт должен быть числом 1..65535.")
		return 0
	var p: int = int(txt)
	if p < 1 or p > 65535:
		show_error("Порт должен быть числом 1..65535.")
		return 0
	return p


## Адрес из поля ввода.
func get_address() -> String:
	if _address == null:
		return "127.0.0.1"
	var a: String = _address.text.strip_edges()
	return a if a != "" else "127.0.0.1"


## Показать ошибку подключения/создания лобби (вызывается из main.gd).
func show_error(text: String) -> void:
	if _hint != null:
		_hint.text = text
		_hint.add_theme_color_override("font_color", UiTheme.WARN)
	set_busy(false)


## Показать строку статуса (например, «Подключение…»).
func show_status(text: String) -> void:
	if _status != null:
		_status.text = text


## Заблокировать кнопки на время подключения.
func set_busy(busy: bool) -> void:
	if _host_btn != null:
		_host_btn.disabled = busy
	if _join_btn != null:
		_join_btn.disabled = busy


func _on_host_pressed() -> void:
	var p: int = get_port()
	if p <= 0:
		return
	var nick: String = _current_nickname()
	settings.nickname = nick
	show_status("Создаём лобби на порту %d…" % p)
	set_busy(true)
	host_requested.emit(nick)


func _on_join_pressed() -> void:
	var p: int = get_port()
	if p <= 0:
		return
	var nick: String = _current_nickname()
	settings.nickname = nick
	show_status("Подключаемся к %s:%d…" % [get_address(), p])
	set_busy(true)
	join_requested.emit(nick, get_address())
