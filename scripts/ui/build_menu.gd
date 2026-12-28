extends Control
## Окно «Строительство»: список зданий с иконкой, названием, стоимостью, временем
## стройки, требованиями и доступностью. Выбор доступного здания закрывает окно и
## включает существующий режим размещения GameScreen (build_house / build_farm /
## build_workshop / build_research_center / build_mine). Только чтение WorldState;
## сама закладка идёт существующей командой BUILD после клика по клетке.

signal building_chosen(type_id: String)
signal closed
## Этап В: клик по «Где взять» в карточке — показать ближайший источник ресурса.
signal resource_help_requested(rid: String)

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const BuildingGlyph = preload("res://scripts/ui/hud_building_glyph.gd")
const ORDER: Array[String] = ["house", "farm", "workshop", "sawmill", "hunter_hut", "smelter", "tailor", "cookhouse", "tavern", "research_center", "mine", "warehouse", "exchange"]
const ICONS: Dictionary = {
	"house": "icon_skill_construction",
	"farm": "icon_skill_farming",
	"workshop": "icon_skill_crafting",
	"sawmill": "icon_skill_crafting",
	"research_center": "icon_skill_intellect",
	"mine": "icon_skill_mining",
	"hunter_hut": "icon_skill_animal_husbandry",
	"smelter": "icon_skill_crafting",
	"tailor": "icon_skill_crafting",
	"cookhouse": "icon_skill_cooking",
	"tavern": "icon_skill_cooking",
	"warehouse": "icon_skill_construction",
	"exchange": "icon_skill_crafting",
}
const TIPS: Dictionary = {
	"house": "Жильё для колонистов: +4 места. Доступно с самого начала.",
	"farm": "Растит еду на складе. Работники с приоритетом «Растения» подключатся сами.",
	"workshop": "Доски, железные слитки, а после «Кузнечного дела» — меч и броня.",
	"sawmill": "Пилорама: 2 дерева -> 2 доски. Нужна технология «Лесоводство». Лесорубы несут дерево сюда.",
	"research_center": "Учёные ведут исследования из очереди (древо технологий). Клик по шкале вверху открывает древо.",
	"mine": "Добывает железо, металлы, уголь или золото на гексе с рудой. Ставится только на рудный гекс.",
	"hunter_hut": "Сюда охотники несут мясо и шкуры. 2 мяса -> 3 еды; 2 шкуры -> 1 кожа. Нужна технология «Охота».",
	"smelter": "Плавильня: 2 железа + 1 уголь -> 2 железных слитка за 4.5 с. Вдвое выгоднее мастерской; уголь — топливо. Нужна «Металлургия».",
	"tailor": "Кожевенная мастерская: 3 кожи + 1 доска -> одежда (+2 брони, +5% работы); 1 кожа -> перчатки (+10% работы). Нужно «Кожевенное дело».",
	"cookhouse": "Поварня: 2 ягоды + 2 мяса -> 5 еды; 1 мясо -> 2 еды; 3 ягоды -> 2 еды. Нужна «Кулинария».",
	"tavern": "Таверна: 3 еды + 2 мяса + 2 ягоды -> 2 сытных жарких; 3 ягоды + 1 еда -> медовуха. Блюда сытнее и дают радость. Нужно «Пиршество».",
	"warehouse": "Склад колонии — бесплатно на старте. 3 слота носильщиков; его можно улучшить до Ратуши. Склад теперь отдельным окном внизу.",
	"exchange": "Обменный пункт: продаёт излишки и покупает нужное за золото. Рецепты — в карточке здания.",
	"town_hall": "Ратуша — улучшение склада; отдельно не строится.",
}
const TIME_SUFFIX: String = " с"
## Короткие заголовки для узких карточек сетки 5×2 (полное название не влезает в две строки).
const SHORT_TITLES: Dictionary = {"research_center": "Исслед. центр", "warehouse": "Склад", "exchange": "Обменный пункт"}

var screen = null
var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var _panel: PanelContainer = null
var _grid: GridContainer = null
var _cards: Dictionary = {}
var _stock_label: Label = null
var _notice_label: Label = null
var _close_btn: Button = null
var _world: WorldState = null
var _sector_id: int = -1
var _player_id: int = 1
var _hover_type: String = ""
var _fade_tween: Tween = null


func setup(p_screen, p_session: GameSession, p_data: GameData, p_faction: String = "human") -> void:
	screen = p_screen
	session = p_session
	data = p_data
	faction_id = p_faction if p_faction != "" else "human"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 11
	_build()
	gui_input.connect(_on_root_gui_input)


func _build() -> void:
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.043, 0.035, 0.027, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(1236, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.063, 0.051, 0.039, 0.985), HudFx.C_BORDER, 18, 22, 16, 20))
	center.add_child(_panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)

	# ---------------- Заголовок
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	head.add_child(title_col)
	var title: Label = UiTheme.label("СТРОИТЕЛЬСТВО", 22, HudFx.C_TEXT)
	var display_font: Font = UiTheme.display_font()
	if display_font != null:
		title.add_theme_font_override("font", display_font)
	title_col.add_child(title)
	var subtitle: Label = UiTheme.label("Выберите здание, затем укажите свободную клетку рядом с колонией. Стоимость спишется сразу.", 13, HudFx.C_DIM)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(430, 0)
	title_col.add_child(subtitle)

	var stock_chip: PanelContainer = PanelContainer.new()
	stock_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stock_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stock_chip.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#1a1510"), HudFx.C_BORDER, 9, 12, 7, 0))
	head.add_child(stock_chip)
	# Склад-здание теперь бесплатно на старте; список ресурсов — в отдельном окне «Склад».
	_stock_label = UiTheme.label("Склад — бесплатно", 13, HudFx.C_MINT)
	stock_chip.add_child(_stock_label)

	_close_btn = Button.new()
	_close_btn.text = "Закрыть [Esc]"
	_close_btn.custom_minimum_size = Vector2(118, 34)
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_btn.tooltip_text = "Закрыть окно строительства [Esc]"
	HudFx.outline_button(_close_btn, 12)
	HudFx.wire_button(_close_btn)
	_close_btn.pressed.connect(close)
	head.add_child(_close_btn)

	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.914, 0.875, 0.776, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	# ---------------- Сетка карточек (11 зданий: 5 колонок; 2 ряда видны, 3-й — прокруткой)
	var grid_scroll: ScrollContainer = ScrollContainer.new()
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	grid_scroll.custom_minimum_size = Vector2(0, 492)
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(grid_scroll)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	grid_scroll.add_child(_grid)

	for type_id: String in _build_order():
		_make_card(type_id)

	# ---------------- Нижняя строка
	_notice_label = UiTheme.label("Строители с приоритетом «Строительство» подключатся сами. ПКМ: по стройке — назначить колонистов, по готовому зданию — работников.", 12, HudFx.C_DIM)
	_notice_label.clip_text = true
	_notice_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_notice_label.custom_minimum_size = Vector2(600, 18)
	col.add_child(_notice_label)


## Список для стройки: базовый порядок + все новые data-driven здания, кроме
## недоступных к постройке (town_hall строится только улучшением склада).
func _build_order() -> Array[String]:
	var out: Array[String] = []
	# Новый старт (v13): «Склад» — бесплатно и первым в списке; «Обменный пункт» — рядом.
	for first: String in ["warehouse", "exchange"]:
		if _is_buildable(first) and not out.has(first):
			out.append(first)
	for t: String in ORDER:
		if _is_buildable(t) and not out.has(t):
			out.append(t)
	if data != null:
		for t2: String in data.building_ids():
			if out.has(t2) or t2 == "town_hall":
				continue
			if _is_buildable(t2):
				out.append(t2)
	return out


func _cells_word(n: int) -> String:
	if n % 10 == 1 and n % 100 != 11:
		return "гекс"
	if n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14):
		return "гекса"
	return "гексов"


func _is_buildable(type_id: String) -> bool:
	if data == null:
		return false
	var e: Dictionary = data.building_entry(type_id)
	if e.is_empty():
		return false
	if e.has("buildable") and not bool(e.get("buildable", true)):
		return false
	return true


func _make_card(type_id: String) -> void:
	var entry: Dictionary = data.building_entry(type_id)
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.add_theme_stylebox_override("panel", _card_style(true, false))
	card.gui_input.connect(_on_card_gui_input.bind(type_id))
	card.mouse_entered.connect(_on_card_hover.bind(type_id, true))
	card.mouse_exited.connect(_on_card_hover.bind(type_id, false))
	_grid.add_child(card)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)

	# Шапка: иконка + название в 2 строки (без бейджа — он уходит в подвал карточки).
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hb)
	var icon: Control = BuildingGlyph.new()
	icon.kind = type_id
	icon.custom_minimum_size = Vector2(38, 38)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(icon)

	var title: Label = UiTheme.label(String(SHORT_TITLES.get(type_id, entry.get("title", type_id))), 14, HudFx.C_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 2
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.custom_minimum_size = Vector2(0, 0)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(title)

	var desc: Label = UiTheme.label(String(TIPS.get(type_id, entry.get("description", ""))), 12, HudFx.C_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.max_lines_visible = 2
	desc.custom_minimum_size = Vector2(0, 34)
	desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(desc)

	# Стоимость и время — отдельными строками, чтобы длинная стоимость не обрезалась.
	var cost_box: VBoxContainer = VBoxContainer.new()
	cost_box.add_theme_constant_override("separation", 1)
	cost_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cost_box)
	var cost: Label = UiTheme.label("Стоимость: " + _format_cost(entry.get("cost", {}) as Dictionary), 11, HudFx.C_TEXT)
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.custom_minimum_size = Vector2(0, 0)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_box.add_child(cost)
	var fp_n: int = clampi(int(entry.get("footprint", 1)), 1, 6)
	var time_lbl: Label = UiTheme.label("Стройка: %.0f с · занимает %d %s" % [float(entry.get("work", 0.0)), fp_n, _cells_word(fp_n)], 11, HudFx.C_DIM)
	time_lbl.tooltip_text = ("Занимает %d %s: центр и смежные гексы footprint. Клик по любой из занятых клеток выбирает здание." % [fp_n, _cells_word(fp_n)]) if fp_n > 1 else "Занимает один гекс."
	time_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_box.add_child(time_lbl)

	var req: Label = UiTheme.label(_requirements_text(type_id, entry), 11, HudFx.C_DIM)
	req.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	req.custom_minimum_size = Vector2(0, 0)
	req.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(req)

	# Причина недоступности: отдельная строка, появляется только когда здание недоступно.
	var reason: Label = UiTheme.label("", 11, UiTheme.WARN)
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.custom_minimum_size = Vector2(0, 0)
	reason.visible = false
	reason.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(reason)
	# Этап В: кликабельная строка «Где взять: …» при нехватке ресурсов.
	var source_btn: Button = Button.new()
	source_btn.visible = false
	source_btn.focus_mode = Control.FOCUS_NONE
	source_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	source_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	source_btn.clip_text = true
	HudFx.link_button(source_btn, 11)
	HudFx.wire_button(source_btn)
	source_btn.tooltip_text = "Показать ближайший источник ресурса на карте"
	source_btn.pressed.connect(_on_source_pressed.bind(type_id))
	v.add_child(source_btn)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(foot)
	var badge_box: PanelContainer = PanelContainer.new()
	badge_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_box.add_theme_stylebox_override("panel", _badge_style(true))
	foot.add_child(badge_box)
	var badge: Label = UiTheme.label("ДОСТУПНО", 9, Color("#ece2cb"))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_box.add_child(badge)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(spacer)
	var btn: Button = Button.new()
	btn.text = "Выбрать"
	btn.custom_minimum_size = Vector2(98, 28)
	btn.add_theme_font_size_override("font_size", 12)
	btn.tooltip_text = "Выбрать здание и указать клетку"
	HudFx.accent_button(btn, 12)
	HudFx.wire_button(btn)
	btn.pressed.connect(_choose.bind(type_id))
	foot.add_child(btn)

	_cards[type_id] = {
		"root": card, "icon": icon, "title": title, "badge_box": badge_box, "badge": badge,
		"desc": desc, "cost": cost, "time": time_lbl, "req": req, "reason": reason, "btn": btn,
		"source": source_btn, "available": true, "reason_text": "", "missing_rid": "",
	}


func _on_source_pressed(type_id: String) -> void:
	if not _cards.has(type_id):
		return
	var rid: String = String((_cards[type_id] as Dictionary).get("missing_rid", ""))
	if rid != "":
		resource_help_requested.emit(rid)


func _make_tip_card() -> void:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 150)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#14110d"), HudFx.C_BORDER, 12, 14, 10, 0))
	_grid.add_child(card)
	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var title: Label = UiTheme.label("Как строить", 14, HudFx.C_MINT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(title)
	var text: String = "1.  Нажмите «Выбрать» — включится режим размещения.\n2.  Укажите свободную клетку рядом с колонией (ЛКМ).\n3.  Стоимость спишется сразу, строители подключатся сами.\n\nПКМ по недостроенному зданию — назначить выбранных колонистов. ПКМ по готовому — назначить работников на рецепт.\n\nРудник ставится только на гекс с рудой (железо, металлы, уголь)."
	var body: Label = UiTheme.label(text, 11, HudFx.C_DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(400, 0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(body)


func _badge_style(ok: bool) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#2b3322") if ok else Color("#3a1f1a")
	sb.border_color = Color("#9a7a3f") if ok else Color("#8f2f25")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


func _card_style(available: bool, hovered: bool) -> StyleBoxFlat:
	var bg: Color = Color("#14110d") if available else Color("#14110d")
	var border: Color = HudFx.C_BORDER if available else Color(1.0, 1.0, 1.0, 0.05)
	if hovered:
		if available:
			bg = Color("#2a2219")
			border = HudFx.C_BORDER_HOT
		else:
			bg = Color("#14110d")
			border = Color(1.0, 1.0, 1.0, 0.12)
	return HudFx.panel_style(bg, border, 12, 14, 10, 6)


func _format_cost(cost: Dictionary) -> String:
	if cost.is_empty():
		return "бесплатно"
	var keys: Array = cost.keys()
	keys.sort()
	var parts: PackedStringArray = PackedStringArray()
	for key: Variant in keys:
		var rid: String = String(key)
		var title: String = String(data.resource_entry(rid).get("title", rid)).to_lower()
		var amount: float = float(cost[key])
		if absf(amount - roundf(amount)) < 0.001:
			parts.append("%d %s" % [roundi(amount), title])
		else:
			parts.append("%.1f %s" % [amount, title])
	return " · ".join(parts)


func _requirements_text(type_id: String, entry: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var skill: String = data.requires_skill(entry)
	var need: int = data.requires_level(entry)
	if skill != "":
		var skill_title: String = String(data.skill_entry(skill).get("title", skill))
		parts.append("навык «%s»: нужен %d ур." % [skill_title, need])
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "":
		parts.append("технология «%s»" % String(data.tech_entry(tech).get("title", tech)))
	if type_id == "mine":
		parts.append("гекс с рудой")
	var base: String = "Требуется: " + ", ".join(parts) if not parts.is_empty() else "Особых требований нет"
	return base


func is_open() -> bool:
	return visible


func open() -> void:
	if session == null or data == null:
		return
	visible = true
	_hover_type = ""
	_set_notice("Работники с приоритетом «Строительство» подключатся к стройке сами. ПКМ по зданию — назначить колонистов.", false)
	refresh(session.world, int(screen.sector_id) if screen != null else -1, 1)
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	modulate = Color(1, 1, 1, 0)
	_fade_tween = create_tween()
	_fade_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(self, "modulate", Color.WHITE, 0.14)


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _set_notice(text: String, warn: bool) -> void:
	if _notice_label == null:
		return
	_notice_label.text = text
	_notice_label.tooltip_text = text
	_notice_label.add_theme_color_override("font_color", UiTheme.WARN if warn else HudFx.C_DIM)


func _colony_in_sector(world: WorldState) -> Colony:
	if world == null:
		return null
	for c: Colony in world.colonies_of(_player_id):
		if c.sector_id == _sector_id:
			return c
	return null


func refresh(world: WorldState, sector_id: int, player_id: int = 1) -> void:
	if world == null or data == null:
		return
	_world = world
	_sector_id = sector_id
	_player_id = player_id
	if not visible:
		return
	var colony: Colony = _colony_in_sector(world)
	if colony == null:
		_stock_label.text = "Склад — бесплатно"
	else:
		_stock_label.text = "Склад — бесплатно"

	for type_id: String in _build_order():
		if not _cards.has(type_id):
			continue
		var entry: Dictionary = data.building_entry(type_id)
		var card: Dictionary = _cards[type_id] as Dictionary
		var avail: Dictionary = _availability(type_id, entry, colony, world)
		var ok: bool = bool(avail.get("ok", false))
		var reason_text: String = String(avail.get("reason", ""))
		card["available"] = ok
		card["reason_text"] = reason_text
		var root: PanelContainer = card.get("root") as PanelContainer
		var badge: Label = card.get("badge") as Label
		var badge_box: PanelContainer = card.get("badge_box") as PanelContainer
		var icon: Control = card.get("icon") as Control
		var title: Label = card.get("title") as Label
		var cost: Label = card.get("cost") as Label
		var reason: Label = card.get("reason") as Label
		var btn: Button = card.get("btn") as Button
		badge.text = "ДОСТУПНО" if ok else "НЕДОСТУПНО"
		badge.add_theme_color_override("font_color", Color("#ece2cb") if ok else Color("#f0c8b8"))
		badge_box.add_theme_stylebox_override("panel", _badge_style(ok))
		icon.modulate = Color(1, 1, 1, 1) if ok else Color(1, 1, 1, 0.45)
		title.add_theme_color_override("font_color", HudFx.C_TEXT if ok else HudFx.C_DIM)
		cost.add_theme_color_override("font_color", HudFx.C_TEXT if ok else UiTheme.WARN)
		reason.text = "" if ok else reason_text
		reason.visible = not ok
		var missing_rid: String = String(avail.get("missing_rid", ""))
		card["missing_rid"] = missing_rid
		var src_btn: Button = card.get("source") as Button
		if not ok and missing_rid != "":
			var where: String = HudFx.missing_resource_hint(missing_rid)
			src_btn.text = "Где взять: %s →" % where
			src_btn.visible = true
			src_btn.tooltip_text = "Показать ближайший источник: %s" % where
		else:
			src_btn.visible = false
		btn.disabled = not ok
		btn.text = "Выбрать" if ok else "Недоступно"
		if ok:
			HudFx.accent_button(btn, 12)
			btn.tooltip_text = "Выбрать «%s» и указать клетку на карте" % String(entry.get("title", type_id))
		else:
			HudFx.outline_button(btn, 12)
			btn.tooltip_text = reason_text
		var tip: String = "%s\nСтоимость: %s. Стройка: %.0f с.\n%s" % [
			String(TIPS.get(type_id, entry.get("description", ""))),
			_format_cost(entry.get("cost", {}) as Dictionary),
			float(entry.get("work", 0.0)),
			_requirements_text(type_id, entry)]
		if not ok:
			tip += "\nНедоступно: " + reason_text
			if missing_rid != "":
				tip += "\nГде взять: " + HudFx.missing_resource_hint(missing_rid)
		root.tooltip_text = tip
		root.add_theme_stylebox_override("panel", _card_style(ok, _hover_type == type_id))


func _availability(type_id: String, entry: Dictionary, colony: Colony, world: WorldState) -> Dictionary:
	if colony == null:
		return {"ok": false, "reason": "В этом секторе нет вашей колонии"}
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech, _player_id):
		# Полное название технологии уже есть в строке требований и в tooltip карточки;
		# в нижней строке оставляем короткий текст, чтобы он не обрезался в сетке 3×3.
		return {"ok": false, "reason": "Нужна технология"}
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	var missing: PackedStringArray = PackedStringArray()
	var missing_rids: Array[String] = []
	var keys: Array = cost.keys()
	keys.sort()
	for key: Variant in keys:
		var rid: String = String(key)
		var need: float = float(cost[key])
		var have: float = colony.stock_of(rid)
		if have + 1e-6 < need:
			missing.append("%s %.0f" % [String(data.resource_entry(rid).get("title", rid)).to_lower(), need - have])
			if not missing_rids.has(rid):
				missing_rids.append(rid)
	if not missing.is_empty():
		return {"ok": false, "reason": "Не хватает: " + ", ".join(missing), "missing_rid": String(missing_rids[0])}
	var skill: String = data.requires_skill(entry)
	var need_level: int = data.requires_level(entry)
	if skill != "" and need_level > 0:
		var found: bool = false
		for u: Unit in world.units_in_sector(_sector_id, _player_id):
			if u != null and u.is_colonist() and u.skill_level(skill) >= need_level:
				found = true
				break
		if not found:
			var skill_title: String = String(data.skill_entry(skill).get("title", skill))
			return {"ok": false, "reason": "Нужен колонист с навыком «%s» ≥ %d" % [skill_title, need_level]}
	return {"ok": true, "reason": ""}


func _on_card_hover(type_id: String, hovered: bool) -> void:
	if hovered:
		_hover_type = type_id
	elif _hover_type == type_id:
		_hover_type = ""
	if not _cards.has(type_id):
		return
	var card: Dictionary = _cards[type_id] as Dictionary
	var root: PanelContainer = card.get("root") as PanelContainer
	if root != null:
		root.add_theme_stylebox_override("panel", _card_style(bool(card.get("available", false)), hovered))


func _on_card_gui_input(event: InputEvent, type_id: String) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_choose(type_id)
			accept_event()


func _choose(type_id: String) -> void:
	if not visible or not _cards.has(type_id):
		return
	var card: Dictionary = _cards[type_id] as Dictionary
	if not bool(card.get("available", false)):
		var reason_text: String = String(card.get("reason_text", "Недоступно"))
		_set_notice("«%s» пока нельзя построить: %s." % [String(data.building_entry(type_id).get("title", type_id)), reason_text], true)
		return
	visible = false
	building_chosen.emit(type_id)
	closed.emit()


func _on_root_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close()
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.keycode == KEY_BACKSPACE):
			close()
			if is_inside_tree() and get_viewport() != null:
				get_viewport().set_input_as_handled()
