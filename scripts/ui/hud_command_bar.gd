extends PanelContainer
## Компактная нижняя панель приказов: Идти, Стоп, Держать, Патруль, Атака,
## заметная (но спокойная, без золота) кнопка «Строительство» и «Ещё» с остальными
## действиями. Иконки — простые векторные, рисуются кодом в HudActionButton.
## Только испускает сигналы; команды отправляет GameScreen.

signal command_requested(cmd_id: String)
signal build_requested
signal tech_requested
signal colony_requested
signal storage_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const ActionButton = preload("res://scripts/ui/hud_action_button.gd")
const UtilButton = preload("res://scripts/ui/hud_util_button.gd")

const ACTIONS: Array[Dictionary] = [
	{"id": "move", "title": "Идти", "hotkey": "M", "glyph": "move"},
	{"id": "stop", "title": "Стоп", "hotkey": "S", "glyph": "stop"},
	{"id": "hold", "title": "Держать", "hotkey": "H", "glyph": "hold"},
	{"id": "patrol", "title": "Патруль", "hotkey": "P", "glyph": "patrol"},
	{"id": "attack_move", "title": "Атака", "hotkey": "A", "glyph": "attack"},
]

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var _buttons: Dictionary = {}
var _build_btn: Button = null
var _tech_btn: Button = null
var _colony_btn: Button = null
var _storage_btn: Button = null
var _squad_form_btn: Button = null
var _squad_disband_btn: Button = null
var _squad_row: HBoxContainer = null
var _compact: bool = false
var _last_count: int = 0
var _last_has_squad: bool = false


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
	var root: VBoxContainer = VBoxContainer.new()
	root.name = "Rows"
	root.add_theme_constant_override("separation", 3)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(root)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(row)

	# v13: кнопка «Колония» (модальное окно управления) и «Склад» (отдельное окно).
	_colony_btn = UtilButton.new()
	_colony_btn.setup("colony", "Колония — управление зданиями и колонистами", "Колония")
	_colony_btn.pressed.connect(func() -> void: colony_requested.emit())
	row.add_child(_colony_btn)
	_storage_btn = UtilButton.new()
	_storage_btn.setup("storage", "Склад — ресурсы колонии и носильщики", "Склад")
	_storage_btn.pressed.connect(func() -> void: storage_requested.emit())
	row.add_child(_storage_btn)

	for entry: Dictionary in ACTIONS:
		var cmd_id: String = String(entry.get("id", ""))
		var b: Button = ActionButton.new()
		b.setup(String(entry.get("title", cmd_id)), String(entry.get("glyph", "move")), String(entry.get("hotkey", "")), false)
		b.pressed.connect(_on_action_pressed.bind(cmd_id))
		row.add_child(b)
		_buttons[cmd_id] = b

	# Плотный ряд без «Ещё» и без пустых промежутков: приказы → Строительство → Технологии.
	# Команды бывшего «Ещё» остаются на горячих клавишах (Q — добыча, F1 — свободный
	# рабочий, X/T — свои, C — центр, V — колония, G — все колонисты сектора).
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

	# Этап В: отряды собираются/распускаются только явными кнопками (автосбора нет).
	_squad_form_btn = ActionButton.new()
	_squad_form_btn.setup("Собрать отряд", "hold", "G", false)
	_squad_form_btn.tooltip_text = "Собрать отряд из выбранных 2–10 колонистов [G]"
	_squad_form_btn.pressed.connect(func() -> void: command_requested.emit("form_squad"))
	# Отдельная строка над основной: на узких окнах/UI Scale 140% ряд отрядов
	# не распирает нижнюю панель по ширине.
	_squad_row = HBoxContainer.new()
	_squad_row.name = "SquadRow"
	_squad_row.add_theme_constant_override("separation", 3)
	_squad_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(_squad_row)
	_squad_row.add_child(_squad_form_btn)
	_squad_disband_btn = ActionButton.new()
	_squad_disband_btn.setup("Распустить", "stop", "", false)
	_squad_disband_btn.tooltip_text = "Распустить выбранный отряд (участники остаются соло)"
	_squad_disband_btn.pressed.connect(func() -> void: command_requested.emit("disband_squad"))
	_squad_row.add_child(_squad_disband_btn)
	set_selection_state(0, false)


## Этап В: боевые кнопки (Идти/Стоп/Держать/Патруль/Атака) видны только при
## выбранном юните; «Собрать отряд» — при 2+ выбранных, «Распустить» — при отряде.
func set_selection_state(count: int, has_squad: bool) -> void:
	_last_count = count
	_last_has_squad = has_squad
	var combat_vis: bool = count > 0
	for key: Variant in _buttons.keys():
		var show_it: bool = combat_vis
		# На узком логическом холсте (1280×720 при UI Scale 140%) оставляем
		# основные боевые кнопки; «Держать»/«Патруль» доступны горячими H/P.
		if _compact and (String(key) == "hold" or String(key) == "patrol"):
			show_it = false
		(_buttons[key] as Button).visible = show_it
	if _squad_form_btn != null:
		_squad_form_btn.visible = count >= 2
	if _squad_disband_btn != null:
		_squad_disband_btn.visible = has_squad
	if _squad_row != null:
		_squad_row.visible = (_squad_form_btn != null and _squad_form_btn.visible) or (_squad_disband_btn != null and _squad_disband_btn.visible)


## Этап В: компактный режим для узкого холста — скрываем дублирующую «Технологии»
## (древо доступно из верхней панели) и второстепенные боевые кнопки.
func set_compact_mode(flag: bool) -> void:
	if _compact == flag:
		return
	_compact = flag
	if _tech_btn != null:
		_tech_btn.visible = not flag
	set_selection_state(_last_count, _last_has_squad)


func _on_action_pressed(cmd_id: String) -> void:
	command_requested.emit(cmd_id)
