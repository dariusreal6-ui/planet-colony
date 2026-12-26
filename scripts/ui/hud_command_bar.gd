extends PanelContainer
## Компактная нижняя панель приказов: Идти, Стоп, Держать, Патруль, Атака,
## заметная кнопка «Строительство» (открывает окно выбора здания) и меню «Ещё»
## с остальными действиями (добыча, выбор рабочего, камера, основание колонии).
## Только испускает сигналы; команды отправляет GameScreen.
## Горячие клавиши при этом продолжает обрабатывать GameScreen (_unhandled_input).

signal command_requested(cmd_id: String)
signal build_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")

const ACTIONS: Array[Dictionary] = [
	{"id": "move", "title": "Идти", "hotkey": "M", "icon": "icon_pickup"},
	{"id": "stop", "title": "Стоп", "hotkey": "S", "icon": "icon_close"},
	{"id": "hold", "title": "Держать", "hotkey": "H", "icon": "icon_check"},
	{"id": "patrol", "title": "Патруль", "hotkey": "P", "icon": "icon_patrol"},
	{"id": "attack_move", "title": "Атака", "hotkey": "A", "icon": "icon_attack"},
]

const MORE_ITEMS: Array[Dictionary] = [
	{"id": "gather", "title": "Добыча (Q) — указать клетку с ресурсом"},
	{"id": "idle_worker", "title": "Свободный рабочий (F1)"},
	{"id": "same_type", "title": "Все того же типа (X)"},
	{"id": "center", "title": "Камера к выделению (C)"},
	{"id": "found_colony", "title": "Основать колонию (V)"},
	{"id": "sector_colonists", "title": "Все колонисты сектора"},
]

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var _buttons: Dictionary = {}
var _build_btn: Button = null
var _more_btn: Button = null
var _more_menu: PopupMenu = null


func setup(p_session: GameSession, p_data: GameData, p_faction: String = "human") -> void:
	session = p_session
	data = p_data
	faction_id = p_faction if p_faction != "" else "human"
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = -8.0
	offset_bottom = -8.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.031, 0.067, 0.102, 0.94), Color(0.914, 0.875, 0.776, 0.22), 14, 8, 7, 12))
	_build()


func _build() -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(row)

	for entry: Dictionary in ACTIONS:
		var cmd_id: String = String(entry.get("id", ""))
		var b: Button = Button.new()
		b.text = String(entry.get("title", cmd_id))
		b.icon = HudFx.icon_scaled(faction_id, String(entry.get("icon", "")), 18)
		b.tooltip_text = "%s [%s]" % [String(entry.get("title", cmd_id)), String(entry.get("hotkey", ""))]
		b.custom_minimum_size = Vector2(0, 36)
		HudFx.command_button(b, false, 12)
		HudFx.wire_button(b)
		b.pressed.connect(_on_action_pressed.bind(cmd_id))
		row.add_child(b)
		_buttons[cmd_id] = b

	row.add_child(_separator())

	_build_btn = Button.new()
	_build_btn.text = "Строительство"
	_build_btn.icon = HudFx.icon_scaled(faction_id, "icon_skill_construction", 18)
	_build_btn.tooltip_text = "Открыть окно строительства [B] — список зданий с ценой и требованиями"
	_build_btn.custom_minimum_size = Vector2(0, 36)
	HudFx.command_button(_build_btn, true, 12)
	HudFx.wire_button(_build_btn)
	_build_btn.pressed.connect(func() -> void: build_requested.emit())
	row.add_child(_build_btn)

	_more_btn = Button.new()
	_more_btn.text = "Ещё ▾"
	_more_btn.tooltip_text = "Другие приказы: добыча, свободный рабочий, все того же типа, камера, основание колонии"
	_more_btn.custom_minimum_size = Vector2(0, 36)
	HudFx.command_button(_more_btn, false, 12)
	HudFx.wire_button(_more_btn)
	_more_btn.pressed.connect(_show_more)
	row.add_child(_more_btn)

	_more_menu = PopupMenu.new()
	_more_menu.name = "CommandMoreMenu"
	_more_menu.add_theme_font_size_override("font_size", 13)
	_more_menu.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#0c1926"), Color(0.914, 0.875, 0.776, 0.3), 10, 8, 6, 10))
	_more_menu.add_theme_color_override("font_color", UiTheme.TEXT)
	_more_menu.add_theme_color_override("font_hover_color", UiTheme.ACCENT)
	_more_menu.add_theme_stylebox_override("hover", HudFx.panel_style(Color("#152b3c"), Color(0.914, 0.875, 0.776, 0.16), 6, 8, 4, 0))
	add_child(_more_menu)
	var idx: int = 0
	for item: Dictionary in MORE_ITEMS:
		_more_menu.add_item(String(item.get("title", "")), idx)
		idx += 1
	_more_menu.id_pressed.connect(_on_more_id_pressed)


func _separator() -> Control:
	var holder: MarginContainer = MarginContainer.new()
	holder.add_theme_constant_override("margin_left", 2)
	holder.add_theme_constant_override("margin_right", 2)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line: ColorRect = ColorRect.new()
	line.color = Color(0.914, 0.875, 0.776, 0.18)
	line.custom_minimum_size = Vector2(1, 22)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(line)
	return holder


func _on_action_pressed(cmd_id: String) -> void:
	command_requested.emit(cmd_id)


func _show_more() -> void:
	if _more_menu == null or _more_btn == null:
		return
	_more_menu.reset_size()
	var sp: Vector2 = _more_btn.get_screen_position()
	var px: int = int(sp.x) - 120
	var py: int = int(sp.y) - _more_menu.size.y - 8
	_more_menu.position = Vector2i(maxi(8, px), maxi(8, py))
	_more_menu.popup()


func _on_more_id_pressed(id: int) -> void:
	if id < 0 or id >= MORE_ITEMS.size():
		return
	command_requested.emit(String(MORE_ITEMS[id].get("id", "")))
