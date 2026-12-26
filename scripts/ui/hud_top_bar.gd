extends PanelContainer
## Верхняя панель HUD поселения (1280x720):
##   слева  — «Карта», сектор, календарь (дата/погода), запас ресурсов;
##   центр  — кликабельная шкала исследования + кнопка «Древо»;
##   справа — управление временем (TimePanel: пауза/скорости).
## Только строит вид и сообщает о нажатиях сигналами; логика — в GameScreen.
## Ссылки на TimePanel/лейблы отдаются наружу, чтобы сохранить совместимость тестов.

signal map_requested
signal calendar_requested
signal tech_tree_requested

const BAR_TOP: float = 8.0
const BAR_HEIGHT: float = 70.0
const HudResearchBar = preload("res://scripts/ui/hud_research_bar.gd")
const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var map_btn: Button = null
var calendar_btn: Button = null
var sector_label: Label = null
var hud_label: Label = null
var stock_label: Label = null
var research_bar: Control = null
var tree_btn: Button = null
var time_panel: TimePanel = null


func setup(p_session: GameSession, p_data: GameData, p_faction: String = "human") -> void:
	session = p_session
	data = p_data
	faction_id = p_faction if p_faction != "" else "human"
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = 8.0
	offset_right = -8.0
	offset_top = BAR_TOP
	offset_bottom = BAR_TOP + BAR_HEIGHT
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(0.0, BAR_HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.031, 0.067, 0.102, 0.91), Color(0.914, 0.875, 0.776, 0.2), 14, 12, 8, 12))
	_build()


func _build() -> void:
	var host: Control = Control.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(host)

	# ---------------- Левая зона: карта, сектор, календарь, склад
	var left: HBoxContainer = HBoxContainer.new()
	left.anchor_left = 0.0
	left.anchor_right = 0.0
	left.anchor_top = 0.0
	left.anchor_bottom = 1.0
	left.offset_left = 0.0
	left.offset_right = 400.0
	left.offset_top = 0.0
	left.offset_bottom = 0.0
	left.grow_vertical = Control.GROW_DIRECTION_BOTH
	left.add_theme_constant_override("separation", 10)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(left)

	map_btn = UiTheme.button("Карта", 34)
	map_btn.custom_minimum_size = Vector2(80, 34)
	map_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	map_btn.tooltip_text = "Открыть карту планеты [Tab]"
	map_btn.pressed.connect(func() -> void: map_requested.emit())
	HudFx.wire_button(map_btn)
	left.add_child(map_btn)

	var info_col: VBoxContainer = VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_col.add_theme_constant_override("separation", 1)
	info_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(info_col)

	sector_label = UiTheme.label("", 13, UiTheme.ACCENT)
	sector_label.clip_text = true
	sector_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sector_label.custom_minimum_size = Vector2(0, 18)
	sector_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sector_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_col.add_child(sector_label)

	var date_row: HBoxContainer = HBoxContainer.new()
	date_row.add_theme_constant_override("separation", 6)
	date_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_col.add_child(date_row)

	calendar_btn = Button.new()
	calendar_btn.text = "Календарь"
	calendar_btn.tooltip_text = "Календарь: день, сезон, погода и время суток"
	calendar_btn.custom_minimum_size = Vector2(0, 18)
	calendar_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	HudFx.link_button(calendar_btn, 11)
	HudFx.wire_button(calendar_btn)
	calendar_btn.pressed.connect(func() -> void: calendar_requested.emit())
	date_row.add_child(calendar_btn)

	hud_label = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	hud_label.clip_text = true
	hud_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hud_label.custom_minimum_size = Vector2(200, 17)
	hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	date_row.add_child(hud_label)

	stock_label = UiTheme.label("", 11, Color(UiTheme.TEXT_DIM, 0.9))
	stock_label.clip_text = true
	stock_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stock_label.custom_minimum_size = Vector2(0, 16)
	stock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stock_label.tooltip_text = "Общий запас ресурсов на планете (все секторы)"
	info_col.add_child(stock_label)

	# ---------------- Центр: шкала исследования + «Древо»
	var center: HBoxContainer = HBoxContainer.new()
	center.anchor_left = 0.5
	center.anchor_right = 0.5
	center.anchor_top = 0.0
	center.anchor_bottom = 1.0
	center.offset_left = 0.0
	center.offset_right = 0.0
	center.offset_top = 0.0
	center.offset_bottom = 0.0
	center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 8)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(center)

	research_bar = HudResearchBar.new()
	research_bar.setup(session, data)
	research_bar.open_requested.connect(func() -> void: tech_tree_requested.emit())
	center.add_child(research_bar)

	tree_btn = Button.new()
	tree_btn.text = "Древо ▸"
	tree_btn.custom_minimum_size = Vector2(82, 36)
	tree_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tree_btn.tooltip_text = "Открыть древо технологий (узлы, зависимости, прогресс)"
	HudFx.outline_button(tree_btn, 12)
	HudFx.wire_button(tree_btn)
	tree_btn.pressed.connect(func() -> void: tech_tree_requested.emit())
	center.add_child(tree_btn)

	# ---------------- Правая зона: управление временем
	time_panel = TimePanel.new()
	time_panel.setup(session)
	time_panel.anchor_left = 1.0
	time_panel.anchor_right = 1.0
	time_panel.anchor_top = 0.0
	time_panel.anchor_bottom = 1.0
	time_panel.offset_left = 0.0
	time_panel.offset_right = 0.0
	time_panel.offset_top = 11.0
	time_panel.offset_bottom = -11.0
	time_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	time_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	host.add_child(time_panel)
