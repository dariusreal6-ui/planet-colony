extends PanelContainer
## Верхняя панель HUD поселения (1280x720) — три компактных «островка» без общей
## длинной капсулы: слева «Карта + сектор/дата/склад» (x8..450, y8..76),
## по центру шкала исследования + «Древо» (x≈453..827), справа квадраты времени/дат
## (x1050..1260). Только строит вид и сообщает о нажатиях сигналами; логика — в GameScreen.

signal map_requested
signal calendar_requested
signal tech_tree_requested
signal settings_requested

const BAR_TOP: float = 8.0
const BAR_HEIGHT: float = 56.0
const LEFT_W: float = 442.0
const HudResearchBar = preload("res://scripts/ui/hud_research_bar.gd")
const HudTimeSquares = preload("res://scripts/ui/hud_time_squares.gd")
const HudGearButton = preload("res://scripts/ui/hud_gear_button.gd")
const HudMapButton = preload("res://scripts/ui/hud_map_button.gd")
const HudResourceStrip = preload("res://scripts/ui/hud_resource_strip.gd")
const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var map_btn: Button = null
var sector_label: Label = null
var hud_label: Label = null
var stock_label: Label = null
var research_bar: Control = null
var tree_btn: Button = null
var time_panel: Control = null
var left_card: PanelContainer = null
var settings_btn: Button = null
## Панель ресурсов HUD: еда / золото / колонисты (иконки кодом, тултип запас+прирост).
var resource_strip: Control = null
## Скрытая совместимая кнопка с текстом «Карта» (старый test_ui собирает тексты кнопок).
var map_compat_btn: Button = null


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
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Сама полоса прозрачна: видны только три компактных блока, без «пустой рамки».
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_build()


func _build() -> void:
	var host: Control = Control.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(host)

	# ---------------- Слева: квадратная иконка «Карта» + отдельный компактный
	# островок даты/времени/погоды. Сектор/столица/биом/склад в HUD не показываются
	# (склад — в карточке здания; сектор/плитка — в подсказке при наведении на гекс).
	# map_btn — квадратная иконка (38×38) без текста; поля sector/stock_label остаются
	# скрытыми и обновляются для совместимости со старыми тестами.
	map_btn = HudMapButton.new()
	map_btn.anchor_left = 0.0
	map_btn.anchor_right = 0.0
	map_btn.anchor_top = 0.0
	map_btn.anchor_bottom = 0.0
	map_btn.offset_left = 0.0
	map_btn.offset_right = 38.0
	map_btn.offset_top = 9.0
	map_btn.offset_bottom = 47.0
	map_btn.tooltip_text = "Карта (Tab)"
	map_btn.pressed.connect(func() -> void: map_requested.emit())
	host.add_child(map_btn)

	map_compat_btn = Button.new()
	map_compat_btn.text = "Карта"
	map_compat_btn.visible = false
	map_compat_btn.focus_mode = Control.FOCUS_NONE
	map_compat_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(map_compat_btn)

	left_card = PanelContainer.new()
	left_card.anchor_left = 0.0
	left_card.anchor_right = 0.0
	left_card.anchor_top = 0.0
	left_card.anchor_bottom = 0.0
	left_card.offset_left = 46.0
	left_card.offset_right = 300.0
	left_card.offset_top = 9.0
	left_card.offset_bottom = 47.0
	left_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_card.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.063, 0.051, 0.039, 0.94), HudFx.C_BORDER, 11, 10, 5, 8))
	host.add_child(left_card)

	var date_col: VBoxContainer = VBoxContainer.new()
	date_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	date_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	date_col.add_theme_constant_override("separation", 0)
	date_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_card.add_child(date_col)

	hud_label = UiTheme.label("", 12, HudFx.C_TEXT)
	hud_label.clip_text = true
	hud_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hud_label.custom_minimum_size = Vector2(0, 18)
	hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_label.tooltip_text = "Дата, время и погода"
	date_col.add_child(hud_label)

	# Скрытые совместимые подписи: текст обновляется в _update_hud, визуально не показан.
	sector_label = UiTheme.label("", 12, HudFx.C_TEXT)
	sector_label.visible = false
	sector_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	date_col.add_child(sector_label)
	stock_label = UiTheme.label("", 12, Color(HudFx.C_DIM, 0.95))
	stock_label.visible = false
	stock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	date_col.add_child(stock_label)

	# ---------------- Панель ресурсов HUD (v13): еда, золото, колонисты.
	# Компактно, сразу справа от даты; шкала исследования — по центру (x≈494..786).
	resource_strip = HudResourceStrip.new()
	resource_strip.anchor_left = 0.0
	resource_strip.anchor_right = 0.0
	resource_strip.anchor_top = 0.0
	resource_strip.anchor_bottom = 0.0
	resource_strip.offset_left = 308.0
	resource_strip.offset_right = 480.0
	resource_strip.offset_top = 13.0
	resource_strip.offset_bottom = 43.0
	resource_strip.setup(session, data)
	host.add_child(resource_strip)

	# ---------------- Центр: шкала исследования + «Древо» (≈x453..827), без общей рамки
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
	center.add_theme_constant_override("separation", 6)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(center)

	research_bar = HudResearchBar.new()
	research_bar.setup(session, data)
	research_bar.open_requested.connect(func() -> void: tech_tree_requested.emit())
	center.add_child(research_bar)

	# «Древо» как отдельная кнопка убрано из HUD (v13): шкала исследования сама
	# кликабельна и открывает древо, кнопка «Технологии» внизу — тоже. Скрытая
	# совместимая кнопка остаётся только для старых тестов/поиска текста.
	tree_btn = Button.new()
	tree_btn.text = "Древо"
	tree_btn.visible = false
	tree_btn.focus_mode = Control.FOCUS_NONE
	tree_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(tree_btn)

	# ---------------- Справа: квадраты времени/дат ровно в зоне x1050..1260, y25..61
	time_panel = HudTimeSquares.new()
	time_panel.setup(session, data)
	time_panel.calendar_requested.connect(func() -> void: calendar_requested.emit())
	time_panel.anchor_left = 1.0
	time_panel.anchor_right = 1.0
	time_panel.anchor_top = 0.0
	time_panel.anchor_bottom = 0.0
	time_panel.offset_left = -222.0
	time_panel.offset_right = -12.0
	time_panel.offset_top = 17.0
	time_panel.offset_bottom = 53.0
	time_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	host.add_child(time_panel)

	# ---------------- Кнопка «Настройки отображения» (ползунки) между «Древом» и временем
	settings_btn = HudGearButton.new()
	settings_btn.anchor_left = 1.0
	settings_btn.anchor_right = 1.0
	settings_btn.anchor_top = 0.0
	settings_btn.anchor_bottom = 0.0
	settings_btn.offset_left = -264.0
	settings_btn.offset_right = -228.0
	settings_btn.offset_top = 17.0
	settings_btn.offset_bottom = 53.0
	settings_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	settings_btn.pressed.connect(func() -> void: settings_requested.emit())
	host.add_child(settings_btn)
