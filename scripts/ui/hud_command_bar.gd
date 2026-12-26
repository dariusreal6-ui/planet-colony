extends PanelContainer
## Компактная нижняя панель приказов: Идти, Стоп, Держать, Патруль, Атака,
## заметная (но спокойная, без золота) кнопка «Строительство» и «Ещё» с остальными
## действиями. Иконки — простые векторные, рисуются кодом в HudActionButton.
## Только испускает сигналы; команды отправляет GameScreen.

signal command_requested(cmd_id: String)
signal build_requested
signal tech_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const ActionButton = preload("res://scripts/ui/hud_action_button.gd")

const ACTIONS: Array[Dictionary] = [
	{"id": "move", "title": "Идти", "hotkey": "M", "glyph": "move"},
	{"id": "stop", "title": "Стоп", "hotkey": "S", "glyph": "stop"},
	{"id": "hold", "title": "Держать", "hotkey": "H", "glyph": "hold"},
	{"id": "patrol", "title": "Патруль", "hotkey": "P", "glyph": "patrol"},
	{"id": "attack_move", "title": "Атака", "hotkey": "A", "glyph": "attack"},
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
var _tech_btn: Button = null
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
	add_theme_stylebox_override("panel", HudFx.panel_style(HudFx.C_PANEL, HudFx.C_BORDER, 13, 7, 6, 12))
	_build()


func _build() -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(row)

	for entry: Dictionary in ACTIONS:
		var cmd_id: String = String(entry.get("id", ""))
		var b: Button = ActionButton.new()
		b.setup(String(entry.get("title", cmd_id)), String(entry.get("glyph", "move")), String(entry.get("hotkey", "")), false)
		b.pressed.connect(_on_action_pressed.bind(cmd_id))
		row.add_child(b)
		_buttons[cmd_id] = b

	# «Ещё» — к основным приказам; «Строительство» и «Технологии» — отдельно правее.
	_more_btn = ActionButton.new()
	_more_btn.setup("Ещё", "more", "", false)
	_more_btn.tooltip_text = "Другие приказы: добыча, свободный рабочий, все того же типа, камера, основание колонии"
	_more_btn.pressed.connect(_show_more)
	row.add_child(_more_btn)

	row.add_child(_separator())

	_build_btn = ActionButton.new()
	_build_btn.setup("Строительство", "build", "B", true)
	_build_btn.tooltip_text = "Открыть окно строительства [B]"
	_build_btn.pressed.connect(func() -> void: build_requested.emit())
	row.add_child(_build_btn)

	_tech_btn = ActionButton.new()
	_tech_btn.setup("Технологии", "tech", "", false)
	_tech_btn.tooltip_text = "Открыть древо технологий (узлы, зависимости, прогресс)"
	_tech_btn.pressed.connect(func() -> void: tech_requested.emit())
	row.add_child(_tech_btn)

	_more_menu = PopupMenu.new()
	_more_menu.name = "CommandMoreMenu"
	_more_menu.add_theme_font_size_override("font_size", 13)
	_more_menu.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#0e1c25"), HudFx.C_BORDER, 10, 8, 6, 10))
	_more_menu.add_theme_color_override("font_color", HudFx.C_TEXT)
	_more_menu.add_theme_color_override("font_hover_color", Color("#f2fffb"))
	_more_menu.add_theme_stylebox_override("hover", HudFx.panel_style(Color("#1c3f48"), Color(HudFx.C_MINT, 0.35), 6, 8, 4, 0))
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
	line.color = Color(1.0, 1.0, 1.0, 0.1)
	line.custom_minimum_size = Vector2(1, 20)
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
