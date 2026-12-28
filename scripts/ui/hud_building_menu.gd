extends PanelContainer
## Карточка выбранного здания (для ВСЕХ типов: house/farm/workshop/research_center/mine).
## Заголовок + статус + ×, крупная иконка, показатели, слоты работников (клик — выбрать
## колониста, ПКМ — «Выделить»/«Выгнать»), широкая шкала прогресса, склад колонии,
## кнопки [Перенести] [Снести] [Остановить]. Перетаскивается за заголовок.
## Только чтение WorldState/Colony/Unit; команды отправляет GameScreen по сигналам.

signal close_requested
signal move_requested(building_id: int)
signal demolish_requested(building_id: int)
signal stop_requested(building_id: int)
signal colonist_selected(unit_id: int)
signal eject_requested(unit_id: int)
signal recipe_requested(building_id: int, recipe_id: String)
signal research_action_requested(action: String, tech_id: String)
signal tech_tree_requested
## Этап В: клик «Где взять» при нехватке ресурсов у рецепта.
signal resource_help_requested(rid: String)

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const BuildingGlyph = preload("res://scripts/ui/hud_building_glyph.gd")
const GradientBar = preload("res://scripts/ui/hud_gradient_bar.gd")
const ColonistPortrait = preload("res://scripts/ui/colonist_portrait.gd")
const StatusDot = preload("res://scripts/ui/hud_status_dot.gd")

const CARD_W: float = 360.0
const ROLE_FALLBACK: Dictionary = {
	"house": "Жилец", "farm": "Фермер", "workshop": "Ремесленник",
	"research_center": "Учёный", "mine": "Шахтёр",
}
const CYAN_STOPS: Array = [Color("#c8a35a"), Color("#d9c08a")]
const GREEN_STOPS: Array = [Color("#5e6b3f"), Color("#a7b57a")]
const BLUE_STOPS: Array = [Color("#9a7a3f"), Color("#c8b88f")]
const MINT_STOPS: Array = [Color("#5e6b3f"), Color("#b8c48a")]
const SHORT_RES: Dictionary = {
	"wood": "дерево", "planks": "доски", "iron": "железо", "iron_ingot": "слитки", "metal": "металлы",
	"coal": "уголь", "gold": "золото", "food": "еда", "berries": "ягоды", "meat": "мясо", "hides": "шкуры",
	"leather": "кожа", "leather_clothes": "одежда", "leather_gloves": "перчатки", "work_boots": "ботинки",
	"iron_sword": "меч", "iron_armor": "броня", "pickaxe": "кирка", "wood_axe": "топор",
	"mining_helmet": "шахт. шлем", "iron_helmet": "жел. шлем", "hearty_meal": "жаркое", "berry_mead": "медовуха",
}
const SHORT_TITLE_PREFIXES: Array[String] = ["Выковать ", "Сшить ", "Сварить ", "Приготовить ", "Запечь ", "Вырастить ", "Изготовить ", "Создать ", "Продать ", "Купить ", "Обменять "]

var session: GameSession = null
var data: GameData = null
var player_id: int = 1

var _building_id: int = 0
var _built_id: int = -1
var _header: HBoxContainer = null
var _title: Label = null
var _status: Label = null
var _close_btn: Button = null
var _icon_holder: Control = null
var _icon: Control = null
var _stat_labels: Array[Label] = []
var _slots_row: HBoxContainer = null
var _slot_widgets: Array[Dictionary] = []
var _slot_units: Array[int] = []
var _slots_sig: String = ""
var _recipe_box: VBoxContainer = null
var _recipe_caption: Label = null
var _recipes_scroll: ScrollContainer = null
var _recipes_list: VBoxContainer = null
var _recipe_details: Label = null
var _recipe_source_btn: Button = null
var _recipe_missing_rid: String = ""
var _recipe_buttons: Dictionary = {}
var _recipes_sig: String = ""
var _research_box: VBoxContainer = null
var _research_scroll: ScrollContainer = null
var _research_list: VBoxContainer = null
var _research_empty: Label = null
var _research_rows: Dictionary = {}
var _research_sig: String = ""
var _bar_box: VBoxContainer = null
var _bar_caption: Label = null
var _bar: Control = null
var _bar_stops_key: String = ""
var _stock_label: Label = null
var _move_btn: Button = null
var _demolish_btn: Button = null
var _stop_btn: Button = null
var _context_menu: PopupMenu = null
var _context_uid: int = 0
var _demolish_armed: int = 0
var _demolish_until: int = 0
var _has_pos: bool = false
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO


func setup(p_session: GameSession, p_data: GameData, p_player: int = 1) -> void:
	session = p_session
	data = p_data
	player_id = p_player
	anchor_left = 0.0
	anchor_right = 0.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	custom_minimum_size = Vector2(CARD_W, 0.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.078, 0.063, 0.047, 0.985), HudFx.C_BORDER_HOT, 14, 12, 10, 14))
	visible = false
	_build()


func _build() -> void:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	add_child(col)

	# --- Заголовок (draggable): название + статус + ×.
	_header = HBoxContainer.new()
	_header.add_theme_constant_override("separation", 6)
	_header.mouse_filter = Control.MOUSE_FILTER_STOP
	_header.gui_input.connect(_on_header_input)
	col.add_child(_header)
	_title = UiTheme.label("", 16, HudFx.C_TEXT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(_title)
	_status = UiTheme.label("", 11, HudFx.C_MINT)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_child(_status)
	_close_btn = Button.new()
	_close_btn.text = "×"
	_close_btn.tooltip_text = "Закрыть карточку здания"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.custom_minimum_size = Vector2(24, 24)
	_close_btn.add_theme_font_size_override("font_size", 16)
	HudFx.link_button(_close_btn, 16)
	HudFx.wire_button(_close_btn)
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	_header.add_child(_close_btn)

	# --- Иконка + показатели.
	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	col.add_child(top_row)
	_icon_holder = Control.new()
	_icon_holder.custom_minimum_size = Vector2(92, 92)
	_icon_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(_icon_holder)
	_icon = BuildingGlyph.new()
	_icon.kind = "house"
	_icon.show_tile = false
	_icon.custom_minimum_size = Vector2(92, 92)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_holder.add_child(_icon)
	_icon.position = Vector2.ZERO
	_icon.size = Vector2(92, 92)
	var stats_col: VBoxContainer = VBoxContainer.new()
	stats_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_col.add_theme_constant_override("separation", 2)
	top_row.add_child(stats_col)
	var stats_head: Label = UiTheme.label("ПОКАЗАТЕЛИ", 11, HudFx.C_MINT_DIM)
	stats_col.add_child(stats_head)
	for i: int in range(5):
		var lbl: Label = UiTheme.label("", 12 if i == 0 else 11, HudFx.C_TEXT if i == 0 else HudFx.C_DIM)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(0, 0)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stats_col.add_child(lbl)
		_stat_labels.append(lbl)

	# --- Слоты работников.
	var slots_head: Label = UiTheme.label("РАБОТНИКИ", 11, HudFx.C_MINT_DIM)
	col.add_child(slots_head)
	_slots_row = HBoxContainer.new()
	_slots_row.add_theme_constant_override("separation", 8)
	col.add_child(_slots_row)

	# --- Рецепты (только в окне выбранного здания; для мастерской/фермы/лесопилки/...).
	_recipe_box = VBoxContainer.new()
	_recipe_box.add_theme_constant_override("separation", 2)
	col.add_child(_recipe_box)
	_recipe_caption = UiTheme.label("РЕЦЕПТ", 11, HudFx.C_MINT_DIM)
	_recipe_box.add_child(_recipe_caption)
	_recipes_scroll = ScrollContainer.new()
	_recipes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_recipes_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_recipes_scroll.custom_minimum_size = Vector2(0, 0)
	_recipes_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipe_box.add_child(_recipes_scroll)
	_recipes_list = VBoxContainer.new()
	_recipes_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recipes_list.add_theme_constant_override("separation", 2)
	_recipes_scroll.add_child(_recipes_list)
	_recipe_details = UiTheme.label("", 11, HudFx.C_DIM)
	_recipe_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_recipe_details.custom_minimum_size = Vector2(0, 0)
	_recipe_details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recipe_box.add_child(_recipe_details)
	_recipe_source_btn = Button.new()
	_recipe_source_btn.visible = false
	_recipe_source_btn.focus_mode = Control.FOCUS_NONE
	_recipe_source_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_recipe_source_btn.clip_text = true
	_recipe_source_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	HudFx.link_button(_recipe_source_btn, 11)
	HudFx.wire_button(_recipe_source_btn)
	_recipe_source_btn.tooltip_text = "Показать ближайший источник ресурса на карте"
	_recipe_source_btn.pressed.connect(_on_recipe_source_pressed)
	_recipe_box.add_child(_recipe_source_btn)

	# --- Очередь исследований (только для исследовательского центра).
	_research_box = VBoxContainer.new()
	_research_box.add_theme_constant_override("separation", 3)
	col.add_child(_research_box)
	var rhead: Label = UiTheme.label("ОЧЕРЕДЬ ИССЛЕДОВАНИЙ", 11, HudFx.C_MINT_DIM)
	_research_box.add_child(rhead)
	_research_empty = UiTheme.label("Очередь пуста — выберите технологию в древе.", 11, HudFx.C_DIM)
	_research_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_research_box.add_child(_research_empty)
	_research_scroll = ScrollContainer.new()
	_research_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_research_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_research_scroll.custom_minimum_size = Vector2(0, 0)
	_research_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_research_box.add_child(_research_scroll)
	_research_list = VBoxContainer.new()
	_research_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_research_list.add_theme_constant_override("separation", 3)
	_research_scroll.add_child(_research_list)
	var rbtns: HBoxContainer = HBoxContainer.new()
	rbtns.add_theme_constant_override("separation", 6)
	_research_box.add_child(rbtns)
	var add_btn: Button = _action_button("Добавить технологию…", "Открыть древо технологий и добавить технологию в очередь")
	add_btn.pressed.connect(func() -> void: tech_tree_requested.emit())
	rbtns.add_child(add_btn)
	var tree_open_btn: Button = _action_button("Открыть древо", "Открыть древо технологий (очередь, зависимости, стоимость в материалах)")
	tree_open_btn.pressed.connect(func() -> void: tech_tree_requested.emit())
	rbtns.add_child(tree_open_btn)

	# --- Широкая шкала прогресса/заполненности.
	_bar_box = VBoxContainer.new()
	_bar_box.add_theme_constant_override("separation", 2)
	col.add_child(_bar_box)
	_bar_caption = UiTheme.label("", 11, HudFx.C_TEXT)
	_bar_box.add_child(_bar_caption)
	_bar = GradientBar.new()
	_bar.custom_minimum_size = Vector2(0, 12)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_box.add_child(_bar)

	# Склад в карточке здания не показываем (v13): он в отдельном окне «Склад».

	# --- Кнопки действий.
	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	col.add_child(btns)
	_move_btn = _action_button("Перенести", "Перенести здание на свободную клетку рядом с колонией")
	_move_btn.pressed.connect(func() -> void: move_requested.emit(_building_id))
	btns.add_child(_move_btn)
	_demolish_btn = _action_button("Снести", "Разобрать здание (вернётся половина стоимости). Второй клик — подтверждение.")
	_demolish_btn.pressed.connect(_on_demolish_pressed)
	btns.add_child(_demolish_btn)
	_stop_btn = _action_button("Остановить", "Снять назначенных работников с задания и вывести из здания")
	_stop_btn.pressed.connect(func() -> void: stop_requested.emit(_building_id))
	btns.add_child(_stop_btn)

	_context_menu = PopupMenu.new()
	_context_menu.add_theme_font_size_override("font_size", 12)
	_context_menu.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#1a1510"), HudFx.C_BORDER, 9, 8, 6, 8))
	_context_menu.id_pressed.connect(_on_context_id)
	add_child(_context_menu)


func _action_button(text_value: String, tip: String) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	HudFx.outline_button(b, 11)
	HudFx.wire_button(b)
	return b


# ---------------------------------------------------------------- Открытие/закрытие/перетаскивание

func open_for(building: Building) -> void:
	if building == null:
		return
	if not visible:
		visible = true
		if not _has_pos:
			var vw: float = 1280.0
			var vp: Viewport = get_viewport()
			if vp != null:
				vw = maxf(vp.get_visible_rect().size.x, 640.0)
			position = Vector2(maxf(8.0, vw - CARD_W - 8.0), 88.0)
			_has_pos = true
	refresh(building)


func close_card() -> void:
	visible = false
	_demolish_armed = 0
	_dragging = false
	if _context_menu != null and _context_menu.visible:
		_context_menu.hide()


func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_offset = get_global_mouse_position() - global_position
			else:
				_dragging = false
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var target: Vector2 = get_global_mouse_position() - _drag_offset
		var vp: Viewport = get_viewport()
		var vs: Vector2 = vp.get_visible_rect().size if vp != null else Vector2(1280, 720)
		target.x = clampf(target.x, 8.0, maxf(8.0, vs.x - size.x - 8.0))
		target.y = clampf(target.y, 72.0, maxf(72.0, vs.y - minf(size.y, 180.0) - 8.0))
		global_position = target
		accept_event()


# ---------------------------------------------------------------- Данные

func _sector(b: Building) -> Sector:
	return session.world.get_sector(b.sector_id) if session != null else null


func _title_of(b: Building) -> String:
	return String(data.building_entry(b.type_id).get("title", b.type_id))


func _status_of(b: Building) -> String:
	if not b.complete:
		return "строится"
	if b.exhausted:
		return "истощён"
	if b.idle_reason != "":
		return "простаивает"
	return "работает"


func _idle_text(reason: String) -> String:
	match reason:
		"no worker":
			return "нет работника"
		"no input":
			return "нет сырья"
		"stock full":
			return "склад полон"
		"no recipe":
			return "нет рецепта"
		"tech required":
			return "нужна технология"
	return reason


func _inside_ids(b: Building) -> Dictionary:
	var out: Dictionary = {}
	var sec: Sector = _sector(b)
	var c: SectorCell = sec.cell_at_vec(b.cell) if sec != null else null
	if c != null:
		for uid: int in c.unit_ids:
			out[uid] = true
	return out


## Назначенные/находящиеся в здании свои колонисты (детерминированно, по id).
func _assigned_units(b: Building) -> Array[Unit]:
	var out: Array[Unit] = []
	if session == null or b == null:
		return out
	var inside: Dictionary = _inside_ids(b)
	var keys: Array = session.world.units.keys()
	keys.sort()
	for key: Variant in keys:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != player_id or not u.is_colonist() or u.is_dead():
			continue
		if b.type_id == "warehouse" or b.type_id == "town_hall":
			if String(u.order_kind) == "carry" and u.colony_id == b.colony_id:
				out.append(u)
			continue
		var involves: bool = inside.has(u.id) or u.order_task_id == b.id
		if not involves and u.order_cell == b.cell:
			involves = [Unit.ORDER_BUILD, Unit.ORDER_MINE, Unit.ORDER_PRODUCE, Unit.ORDER_HAUL, Unit.ORDER_SLEEP, Unit.ORDER_GATHER, Unit.ORDER_REST].has(u.order_kind)
		if involves:
			out.append(u)
	return out


func _residents_count(b: Building) -> int:
	var inside: Dictionary = _inside_ids(b)
	var seen: Dictionary = {}
	if session == null:
		return 0
	for key: Variant in session.world.units.keys():
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != player_id or not u.is_colonist() or u.is_dead():
			continue
		if inside.has(u.id) or (u.order_kind == Unit.ORDER_SLEEP and u.order_task_id == b.id):
			seen[u.id] = true
	return seen.size()


func _role_of(b: Building, u: Unit) -> String:
	if u == null:
		return "Свободно"
	if u.order_kind == Unit.ORDER_BUILD:
		return "Строитель"
	if u.order_kind == Unit.ORDER_HAUL:
		return "Носильщик"
	if b.type_id == "house":
		return "Жилец"
	return String(ROLE_FALLBACK.get(b.type_id, "Работник"))


func _bar_info(b: Building, workers: Array[Unit]) -> Dictionary:
	# {"frac": float, "caption": String, "stops": Array} или {} (скрыть шкалу).
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		var fc: float = clampf(b.work_done / need_c, 0.0, 1.0)
		return {"frac": fc, "caption": "Стройка · %d%%" % clampi(roundi(fc * 100.0), 0, 100), "stops": CYAN_STOPS}
	if b.exhausted:
		return {}
	if b.type_id == "warehouse" or b.type_id == "town_hall":
		var cap_w: int = maxi(1, b.worker_slots)
		if session.world.get_colony(b.colony_id) != null and session.world.get_colony(b.colony_id).has_method("carrier_slots_total"):
			cap_w = maxi(1, int(session.world.get_colony(b.colony_id).call("carrier_slots_total")))
		return {"frac": clampf(float(workers.size()) / float(cap_w), 0.0, 1.0), "caption": "Носильщики · %d / %d" % [workers.size(), cap_w], "stops": MINT_STOPS}
	if b.type_id == "mine":
		var fm: float = clampf(b.recipe_progress, 0.0, 1.0)
		return {"frac": fm, "caption": "Добыча · %d%%" % clampi(roundi(fm * 100.0), 0, 100), "stops": GREEN_STOPS}
	if b.type_id == "house":
		var entry: Dictionary = data.building_entry(b.type_id)
		var cap: int = int((entry.get("provides", {}) as Dictionary).get("housing", 0))
		var res: int = _residents_count(b)
		if cap <= 0:
			return {}
		return {"frac": clampf(float(res) / float(cap), 0.0, 1.0), "caption": "Заполненность · %d / %d" % [res, cap], "stops": MINT_STOPS}
	if b.type_id == "research_center":
		var active: String = session.world.active_research(player_id)
		if active == "":
			return {}
		var ae: Dictionary = data.tech_entry(active)
		var an: float = maxf(float(ae.get("time", 60.0)), 0.001)
		var ad: float = session.world.research_progress(player_id, active)
		var af: float = clampf(ad / an, 0.0, 1.0)
		return {"frac": af, "caption": "Исследование · %d%%" % clampi(roundi(af * 100.0), 0, 100), "stops": BLUE_STOPS}
	var recipe: Dictionary = data.recipe_entry(b.recipe_id) if b.recipe_id != "" else {}
	if recipe.is_empty():
		return {}
	var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
	var fp: float = clampf(b.recipe_progress / need, 0.0, 1.0)
	return {"frac": fp, "caption": "Производство · %d%%" % clampi(roundi(fp * 100.0), 0, 100), "stops": GREEN_STOPS}


func _stat_lines(b: Building, workers: Array[Unit]) -> Array[String]:
	var lines: Array[String] = []
	var entry: Dictionary = data.building_entry(b.type_id)
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		lines.append("Готовность: %d%%" % clampi(roundi(b.work_done / need_c * 100.0), 0, 100))
		lines.append("Осталось работы: %.1f" % maxf(0.0, b.work_required - b.work_done))
		lines.append("Идёт строительство · работники: %d / %d" % [workers.size(), maxi(1, b.worker_slots)])
		return lines
	var sec: Sector = _sector(b)
	var cell: SectorCell = sec.cell_at_vec(b.cell) if sec != null else null
	if b.type_id == "mine":
		var rid: String = cell.resource if cell != null else ""
		if rid != "":
			lines.append("Ресурс: %s" % String(data.resource_entry(rid).get("title", rid)))
			lines.append("Запас жилы: %.0f / %.0f" % [cell.amount, maxf(cell.max_amount, 0.0)])
		else:
			lines.append("Месторождение: —")
		if b.exhausted:
			lines.append("Истощён — добыча остановлена")
		else:
			lines.append("Цикл добычи: %d%%" % clampi(roundi(clampf(b.recipe_progress, 0.0, 0.999) * 100.0), 0, 100))
		lines.append("Работники: %d / %d" % [workers.size(), maxi(1, b.worker_slots)])
		return lines
	if b.type_id == "warehouse" or b.type_id == "town_hall":
		var cap_w: int = maxi(1, b.worker_slots)
		var col_w: Colony = session.world.get_colony(b.colony_id)
		if col_w != null and col_w.has_method("carrier_slots_total"):
			cap_w = maxi(1, int(col_w.call("carrier_slots_total")))
		lines.append("Носильщики: %d / %d" % [workers.size(), cap_w])
		lines.append("Слотов переноса: %d" % cap_w)
		lines.append("Назначение: работа «Перенос» (носильщики) — включите её в окне «Склад»")
		return lines
	if b.type_id == "house":
		var cap: int = int((entry.get("provides", {}) as Dictionary).get("housing", 0))
		lines.append("Жильцы: %d / %d" % [_residents_count(b), cap])
		lines.append("Вместимость: %d" % cap)
		lines.append("Жилой дом · сон в своём доме")
		return lines
	if b.type_id == "research_center":
		var active: String = session.world.active_research(player_id)
		if active != "":
			var te: Dictionary = data.tech_entry(active)
			var tn: float = maxf(float(te.get("time", 60.0)), 0.001)
			var td: float = session.world.research_progress(player_id, active)
			lines.append("Исследование: «%s»" % String(te.get("title", active)))
			lines.append("Прогресс: %d%% (%.1f / %.1f)" % [clampi(roundi(td / tn * 100.0), 0, 100), td, tn])
		else:
			lines.append("Исследование не выбрано")
		lines.append("Работники: %d / %d" % [workers.size(), maxi(1, b.worker_slots)])
		return lines
	# farm / workshop / прочие производства: рецепт и прогресс (склад — в отдельном окне).
	var recipe: Dictionary = data.recipe_entry(b.recipe_id) if b.recipe_id != "" else {}
	if recipe.is_empty():
		lines.append("Рецепт не выбран")
	else:
		var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
		lines.append("Рецепт: «%s»" % String(recipe.get("title", b.recipe_id)))
		lines.append("Прогресс: %d%%" % clampi(roundi(b.recipe_progress / need * 100.0), 0, 100))
	lines.append("Работники: %d / %d" % [workers.size(), maxi(1, b.worker_slots)])
	return lines


# ---------------------------------------------------------------- Обновление

func refresh(building: Building) -> void:
	if building == null or session == null or data == null:
		return
	var b: Building = building
	_building_id = b.id
	var workers: Array[Unit] = _assigned_units(b)
	# Заголовок/статус.
	var title_text: String = "%s  №%d" % [_title_of(b), b.id]
	if _title.text != title_text:
		_title.text = title_text
	var st: String = _status_of(b)
	# Реальный статус по данным: дом с жильцами — «работает»; если работник уже назначен
	# (ручной приказ/сон), устаревший idle_reason «no worker» не должен показывать простой.
	if b.complete and not b.exhausted:
		if b.type_id == "house":
			st = "работает" if _residents_count(b) > 0 else "пустует"
		elif b.type_id == "mine":
			# У рудника свой цикл добычи (ORDER_MINE); ProductionSystem может оставлять
			# устаревший idle_reason «no recipe/no worker» — статус считаем по работникам.
			st = "работает" if not workers.is_empty() else "простаивает"
		elif b.type_id == "research_center":
			st = "работает" if (session.world.active_research(player_id) != "" and not workers.is_empty()) else "простаивает"
		elif b.type_id == "warehouse" or b.type_id == "town_hall":
			st = "работает" if not workers.is_empty() else "простаивает"
		elif b.idle_reason == "no worker" and not workers.is_empty():
			st = "работает"
	var st_text: String = st.capitalize()
	if _status.text != st_text:
		_status.text = st_text
		_status.add_theme_color_override("font_color", HudFx.C_MINT if st == "работает" else UiTheme.WARN)
	# Иконка здания (большая, без плитки-фона).
	if _built_id != b.id:
		_built_id = b.id
		(_icon as Control).set("kind", b.type_id)
		(_icon as Control).queue_redraw()
	# Показатели.
	var lines: Array[String] = _stat_lines(b, workers)
	# v15: сколько гексов занимает здание (форма/клетки — в tooltip строки).
	var fp_n: int = _fp_count(b)
	lines.append("Занимает: %d %s" % [fp_n, _cells_word(fp_n)])
	for i: int in range(_stat_labels.size()):
		var lbl: Label = _stat_labels[i]
		var txt: String = lines[i] if i < lines.size() else ""
		if lbl.text != txt:
			lbl.text = txt
		lbl.visible = txt != ""
		if txt.begins_with("Занимает:"):
			lbl.tooltip_text = _fp_tooltip(b)
			lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		else:
			lbl.tooltip_text = ""
	# Слоты работников.
	_update_slots(b, workers)
	# Шкала.
	var info: Dictionary = _bar_info(b, workers)
	_bar_box.visible = not info.is_empty()
	if not info.is_empty():
		var cap_txt: String = String(info.get("caption", ""))
		if _bar_caption.text != cap_txt:
			_bar_caption.text = cap_txt
		var key: String = str(info.get("stops", []))
		if key != _bar_stops_key:
			_bar_stops_key = key
			_bar.set("stops", info.get("stops", GREEN_STOPS))
			_bar.queue_redraw()
		var fv: float = float(info.get("frac", 0.0))
		if absf(float(_bar.get("value")) - fv) > 0.0005:
			_bar.set("value", fv)
	# Рецепты (выбор в окне выбранного здания) / очередь исследований.
	_update_recipe_section(b)
	_update_research_section(b)
	# Кнопки/подтверждение сноса.
	_update_buttons(b, workers)
	# Авторазмер по содержимому (позицию не сбрасываем).
	var min_sz: Vector2 = get_combined_minimum_size()
	if absf(size.x - min_sz.x) > 0.5 or absf(size.y - min_sz.y) > 0.5:
		size = Vector2(maxf(CARD_W, min_sz.x), min_sz.y)


func _fmt_num(v: float) -> String:
	if absf(v - roundf(v)) < 0.001:
		return str(roundi(v))
	return "%.1f" % v


func _has_prop(obj: Object, prop: String) -> bool:
	if obj == null:
		return false
	for p: Dictionary in obj.get_property_list():
		if String(p.get("name", "")) == prop:
			return true
	return false


func _cells_word(n: int) -> String:
	if n % 10 == 1 and n % 100 != 11:
		return "гекс"
	if n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14):
		return "гекса"
	return "гексов"


func _fp_cells(b: Building) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if b != null and _has_prop(b, "cells"):
		var raw: Variant = b.get("cells")
		if raw is Array:
			for v: Variant in (raw as Array):
				if v is Vector2i:
					out.append(v as Vector2i)
	if out.is_empty() and b != null:
		out.append(b.cell)
	return out


func _fp_count(b: Building) -> int:
	var cells: Array[Vector2i] = _fp_cells(b)
	if cells.size() > 1:
		return cells.size()
	if data != null and b != null:
		return clampi(int(data.building_entry(b.type_id).get("footprint", cells.size())), 1, 6)
	return maxi(1, cells.size())


func _fp_tooltip(b: Building) -> String:
	var cells: Array[Vector2i] = _fp_cells(b)
	var n: int = _fp_count(b)
	var parts: PackedStringArray = PackedStringArray()
	for c: Vector2i in cells:
		var rel: Vector2i = c - b.cell
		if rel == Vector2i.ZERO:
			parts.append("центр (0, 0)")
		else:
			parts.append("(%d, %d)" % [rel.x, rel.y])
	var form: String = "центр + смежные гексы" if n > 1 else "один гекс"
	if parts.is_empty():
		return "Занимает %d %s: %s" % [n, _cells_word(n), form]
	return "Занимает %d %s (%s): %s. Клик по любой из клеток выбирает здание." % [n, _cells_word(n), form, ", ".join(parts)]


func _amounts_text(d: Dictionary) -> String:
	if d.is_empty():
		return "—"
	var parts: PackedStringArray = PackedStringArray()
	var keys: Array = d.keys()
	keys.sort()
	for key: Variant in keys:
		var rid: String = String(key)
		parts.append("%s %s" % [_fmt_num(float(d[key])), String(data.resource_entry(rid).get("title", rid)).to_lower()])
	return ", ".join(parts)


func _req_text(recipe: Dictionary) -> String:
	var bits: PackedStringArray = PackedStringArray()
	var tech: String = String(recipe.get("requires_tech", ""))
	if tech != "":
		var known: bool = session.world.has_tech(tech, player_id)
		bits.append(("технология «%s»" % String(data.tech_entry(tech).get("title", tech))) if known else ("нужна технология «%s»" % String(data.tech_entry(tech).get("title", tech))))
	var skill: String = String(data.requires_skill(recipe))
	if skill != "":
		bits.append("навык «%s»" % String(data.skill_entry(skill).get("title", skill)))
	if bits.is_empty():
		return "без требований"
	return "; ".join(bits)


func _recipe_available(recipe: Dictionary) -> bool:
	var tech: String = String(recipe.get("requires_tech", ""))
	if tech == "":
		return true
	return session.world.has_tech(tech, player_id)


func _recipe_row_text(recipe: Dictionary, rid: String, unlocked: bool) -> String:
	var title: String = _short_title(String(recipe.get("title", rid)))
	if not unlocked:
		# Закрытый рецепт: без времени (оно есть в подробностях/тултипе) — помещается «закрыто».
		return "%s · %s → %s · закрыто" % [title, _amounts_short(recipe.get("input", {}) as Dictionary), _amounts_short(recipe.get("output", {}) as Dictionary)]
	return "%s · %s → %s · %.0f с" % [title, _amounts_short(recipe.get("input", {}) as Dictionary), _amounts_short(recipe.get("output", {}) as Dictionary), float(recipe.get("time", 0.0))]


func _short_title(title: String) -> String:
	for pref: String in SHORT_TITLE_PREFIXES:
		if title.begins_with(pref):
			return title.trim_prefix(pref)
	return title


func _amounts_short(d: Dictionary) -> String:
	if d.is_empty():
		return "—"
	var parts: PackedStringArray = PackedStringArray()
	var keys: Array = d.keys()
	keys.sort()
	for key: Variant in keys:
		var rid: String = String(key)
		parts.append("%s %s" % [_fmt_num(float(d[key])), String(SHORT_RES.get(rid, String(data.resource_entry(rid).get("title", rid)).to_lower()))])
	return ", ".join(parts)


func _recipe_detail_text(recipe: Dictionary, unlocked: bool) -> String:
	if recipe.is_empty():
		return ""
	var head: String = "%s: %s → %s · %.0f с" % [String(recipe.get("title", "")), _amounts_text(recipe.get("input", {}) as Dictionary), _amounts_text(recipe.get("output", {}) as Dictionary), float(recipe.get("time", 0.0))]
	var tail: String = "Требования: %s · %s" % [_req_text(recipe), ("доступно" if unlocked else "закрыто")]
	return head + "\n" + tail


func _update_recipe_section(b: Building) -> void:
	var rids: Array = []
	if b.complete and b.type_id != "research_center" and b.type_id != "mine":
		rids = data.recipes_for_building(b.type_id)
	_recipe_box.visible = not rids.is_empty()
	if rids.is_empty():
		_recipes_sig = ""
		return
	var current: String = b.recipe_id
	if current == "":
		current = String(data.building_entry(b.type_id).get("default_recipe", ""))
	var unlocked_flags: Array = []
	for rid0: Variant in rids:
		unlocked_flags.append(_recipe_available(data.recipe_entry(String(rid0))))
	var sig: String = "%d|%s|%s" % [b.id, current, str(unlocked_flags)]
	if sig != _recipes_sig:
		_recipes_sig = sig
		# Порядок: текущий рецепт → остальные доступные → закрытые (алфавит внутри групп).
		var ordered: Array = []
		if rids.has(current):
			ordered.append(current)
		for rid1: Variant in rids:
			if String(rid1) != current and _recipe_available(data.recipe_entry(String(rid1))):
				ordered.append(rid1)
		for rid2: Variant in rids:
			if String(rid2) != current and not _recipe_available(data.recipe_entry(String(rid2))):
				ordered.append(rid2)
		_rebuild_recipes(ordered, current)
		_recipes_scroll.custom_minimum_size = Vector2(0, minf(float(rids.size()) * 25.0 + float(maxi(0, rids.size() - 1)) * 2.0, 146.0))
		_recipes_scroll.scroll_vertical = 0
		_recipes_scroll.call_deferred("set", "scroll_vertical", 0)
	var shown: String = current
	if not rids.has(shown):
		shown = String(rids[0])
	var rec: Dictionary = data.recipe_entry(shown)
	var unlocked: bool = _recipe_available(rec)
	var detail: String = _recipe_detail_text(rec, unlocked) if rec != null and not rec.is_empty() else ""
	# Этап В: при нехватке ресурсов показываем, где их взять, и кликабельный
	# переход к ближайшему источнику (жиле/зданию).
	var missing_ids: Array[String] = []
	if rec != null and not rec.is_empty() and session != null and session.world != null:
		var col: Colony = session.world.get_colony(b.colony_id)
		var inp: Dictionary = rec.get("input", {}) as Dictionary
		var ikeys: Array = inp.keys()
		ikeys.sort()
		for ik: Variant in ikeys:
			var rid_m: String = String(ik)
			if col == null or col.stock_of(rid_m) + 1e-6 < float(inp[ik]):
				missing_ids.append(rid_m)
	if not missing_ids.is_empty():
		var mparts: PackedStringArray = PackedStringArray()
		for mr: String in missing_ids:
			mparts.append(String(data.resource_entry(mr).get("title", mr)).to_lower())
		detail += "\nНе хватает: %s. Где взять: %s" % [", ".join(mparts), HudFx.missing_resource_hint(missing_ids[0])]
	if _recipe_source_btn != null:
		if not missing_ids.is_empty():
			_recipe_missing_rid = missing_ids[0]
			_recipe_source_btn.text = "Где взять: %s →" % HudFx.missing_resource_hint(_recipe_missing_rid)
			_recipe_source_btn.visible = true
			_recipe_source_btn.tooltip_text = "Показать ближайший источник: %s" % HudFx.missing_resource_hint(_recipe_missing_rid)
		else:
			_recipe_missing_rid = ""
			_recipe_source_btn.visible = false
	if _recipe_details.text != detail:
		_recipe_details.text = detail
		_recipe_details.add_theme_color_override("font_color", HudFx.C_DIM if unlocked else UiTheme.WARN)


func _on_recipe_source_pressed() -> void:
	if _recipe_missing_rid != "":
		resource_help_requested.emit(_recipe_missing_rid)


func _rebuild_recipes(rids: Array, current: String) -> void:
	for ch: Node in _recipes_list.get_children():
		_recipes_list.remove_child(ch)
		ch.queue_free()
	_recipe_buttons.clear()
	for rid0: Variant in rids:
		var rid: String = String(rid0)
		var rec: Dictionary = data.recipe_entry(rid)
		var unlocked: bool = _recipe_available(rec)
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.button_pressed = rid == current
		btn.disabled = not unlocked
		btn.text = _recipe_row_text(rec, rid, unlocked)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 25)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 11)
		btn.tooltip_text = _recipe_detail_text(rec, unlocked)
		HudFx.outline_button(btn, 11)
		HudFx.wire_button(btn)
		btn.pressed.connect(_on_recipe_button.bind(rid))
		_recipes_list.add_child(btn)
		_recipe_buttons[rid] = btn


func _on_recipe_button(rid: String) -> void:
	recipe_requested.emit(_building_id, rid)


func _update_research_section(b: Building) -> void:
	var is_research: bool = b.complete and b.type_id == "research_center"
	_research_box.visible = is_research
	if not is_research:
		_research_sig = ""
		return
	var q: Array = []
	if session.world.has_method("get_research_queue"):
		q = session.world.call("get_research_queue", player_id) as Array
	elif session.world.active_research(player_id) != "":
		q = [session.world.active_research(player_id)]
	var sig: String = "%d|%s" % [b.id, str(q)]
	if sig != _research_sig:
		_research_sig = sig
		_rebuild_research_rows(q)
		_research_scroll.custom_minimum_size = Vector2(0, minf(float(q.size()) * 40.0, 140.0)) if not q.is_empty() else Vector2(0, 0)
	_research_empty.visible = q.is_empty()
	_research_scroll.visible = not q.is_empty()
	# Обновить прогресс активной технологии в уже построенных строках.
	for tid0: Variant in _research_rows.keys():
		var tid: String = String(tid0)
		var row: Dictionary = _research_rows[tid] as Dictionary
		var status: Label = row.get("status") as Label
		if status == null:
			continue
		var idx: int = int(row.get("index", 0))
		if idx == 0:
			var need: float = maxf(float(data.tech_entry(tid).get("time", 60.0)), 0.001)
			var frac: float = 0.0
			if session.world.has_method("research_progress_frac"):
				frac = float(session.world.call("research_progress_frac", player_id, tid))
			else:
				frac = clampf(session.world.research_progress(player_id, tid) / need, 0.0, 1.0)
			var st_text: String = "Активно · %d%%" % clampi(roundi(frac * 100.0), 1, 100)
			if status.text != st_text:
				status.text = st_text
			status.add_theme_color_override("font_color", HudFx.C_MINT)
		else:
			var q_text: String = "В очереди · следующая" if idx == 1 else ("В очереди · %d-я" % (idx + 1))
			if status.text != q_text:
				status.text = q_text
			status.add_theme_color_override("font_color", HudFx.C_DIM)


func _rebuild_research_rows(q: Array) -> void:
	for ch: Node in _research_list.get_children():
		_research_list.remove_child(ch)
		ch.queue_free()
	_research_rows.clear()
	for i: int in range(q.size()):
		var tid: String = String(q[i])
		var entry: Dictionary = data.tech_entry(tid)
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_research_list.add_child(row)
		var info: VBoxContainer = VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 0)
		row.add_child(info)
		var title: Label = UiTheme.label(String(entry.get("title", tid)), 12, HudFx.C_TEXT)
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(title)
		var status: Label = UiTheme.label("", 11, HudFx.C_DIM)
		status.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(status)
		var btns: HBoxContainer = HBoxContainer.new()
		btns.add_theme_constant_override("separation", 3)
		btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(btns)
		if i == 0:
			var cancel_btn: Button = _mini_button("Отменить", 62.0, "Отменить исследование и убрать из очереди (материалы вернутся на склад)")
			cancel_btn.pressed.connect(_on_research_action.bind("cancel", tid))
			btns.add_child(cancel_btn)
		else:
			var up_btn: Button = _mini_button("↑", 24.0, "Выше в очереди")
			up_btn.pressed.connect(_on_research_action.bind("up", tid))
			btns.add_child(up_btn)
			var down_btn: Button = _mini_button("↓", 24.0, "Ниже в очереди")
			down_btn.disabled = i >= q.size() - 1
			down_btn.pressed.connect(_on_research_action.bind("down", tid))
			btns.add_child(down_btn)
			var remove_btn: Button = _mini_button("Убрать", 54.0, "Убрать из очереди (материалы вернутся на склад)")
			remove_btn.pressed.connect(_on_research_action.bind("cancel", tid))
			btns.add_child(remove_btn)
		_research_rows[tid] = {"status": status, "index": i, "title": title}


func _mini_button(text_value: String, width: float, tip: String) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 24)
	b.add_theme_font_size_override("font_size", 11)
	HudFx.outline_button(b, 11)
	HudFx.wire_button(b)
	return b


func _on_research_action(action: String, tid: String) -> void:
	research_action_requested.emit(action, tid)


func _update_buttons(b: Building, workers: Array[Unit]) -> void:
	var now: int = Time.get_ticks_msec()
	if _demolish_armed != 0 and (_demolish_armed != b.id or now > _demolish_until):
		_demolish_armed = 0
	var can_struct: bool = b.complete
	_move_btn.disabled = not can_struct
	_move_btn.tooltip_text = "Перенести здание на свободную клетку рядом с колонией" if can_struct else "Недостроенное здание переносить нельзя — сначала достройте"
	_demolish_btn.disabled = not can_struct
	_demolish_btn.tooltip_text = "Разобрать здание (вернётся половина стоимости). Второй клик — подтверждение." if can_struct else "Недостроенное здание разобрать нельзя — сначала достройте"
	var dem_text: String = "Точно снести?" if _demolish_armed == b.id else "Снести"
	if _demolish_btn.text != dem_text:
		_demolish_btn.text = dem_text
	var can_stop: bool = b.type_id != "house" and not workers.is_empty()
	_stop_btn.disabled = not can_stop
	if b.type_id == "house":
		_stop_btn.tooltip_text = "Для жилого дома остановка не используется"
	elif workers.is_empty():
		_stop_btn.tooltip_text = "Нет назначенных работников — останавливать некого"
	else:
		_stop_btn.tooltip_text = "Снять назначенных работников (%d) с задания и вывести из здания" % workers.size()


func _on_demolish_pressed() -> void:
	var now: int = Time.get_ticks_msec()
	if _demolish_armed != _building_id or now > _demolish_until:
		_demolish_armed = _building_id
		_demolish_until = now + 3000
		if _demolish_btn != null:
			_demolish_btn.text = "Точно снести?"
		return
	_demolish_armed = 0
	_demolish_until = 0
	if _demolish_btn != null:
		_demolish_btn.text = "Снести"
	demolish_requested.emit(_building_id)


func _update_slots(b: Building, workers: Array[Unit]) -> void:
	var count: int = maxi(1, b.worker_slots)
	var uids: Array[int] = []
	for i: int in range(count):
		uids.append(workers[i].id if i < workers.size() else 0)
	var sig: String = "%d|%s" % [b.id, str(uids)]
	if sig != _slots_sig:
		_slots_sig = sig
		_rebuild_slots(b, count)
	_slot_units = uids
	for i: int in range(mini(count, _slot_widgets.size())):
		var w: Dictionary = _slot_widgets[i]
		var u: Unit = workers[i] if i < workers.size() else null
		var role_lbl: Label = w.get("role") as Label
		var role_text: String = _role_of(b, u)
		if role_lbl.text != role_text:
			role_lbl.text = role_text
			role_lbl.add_theme_color_override("font_color", HudFx.C_TEXT if u != null else Color(HudFx.C_DIM, 0.8))
		var portrait: Control = w.get("portrait") as Control
		portrait.visible = u != null
		if u != null:
			portrait.call("set_unit", u)
		var empty_lbl: Label = w.get("empty") as Label
		empty_lbl.visible = u == null
		var dot: Control = w.get("dot") as Control
		dot.visible = u != null
		if u != null:
			dot.call("set_color", StatusDot.color_for_order(u.order_kind))
		var holder: Control = w.get("holder") as Control
		holder.tooltip_text = ("%s — %s" % [u.name if u.name != "" else "Колонист", role_text]) if u != null else "Свободный слот · %s" % _title_of(b)
		holder.set_meta("uid", u.id if u != null else 0)


func _rebuild_slots(b: Building, count: int) -> void:
	for ch: Node in _slots_row.get_children():
		_slots_row.remove_child(ch)
		ch.queue_free()
	_slot_widgets.clear()
	_slot_units.clear()
	for i: int in range(count):
		var slot_col: VBoxContainer = VBoxContainer.new()
		slot_col.add_theme_constant_override("separation", 2)
		slot_col.custom_minimum_size = Vector2(66, 0)
		_slots_row.add_child(slot_col)
		var role_lbl: Label = UiTheme.label("Свободно", 11, Color(HudFx.C_DIM, 0.8))
		role_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		role_lbl.custom_minimum_size = Vector2(66, 0)
		role_lbl.clip_text = true
		role_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_col.add_child(role_lbl)
		var holder: Control = Control.new()
		holder.clip_contents = true
		holder.custom_minimum_size = Vector2(40, 46)
		holder.size = Vector2(40, 46)
		holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		holder.mouse_filter = Control.MOUSE_FILTER_STOP
		holder.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		holder.gui_input.connect(_on_slot_input.bind(i))
		slot_col.add_child(holder)
		var bg: Panel = Panel.new()
		bg.position = Vector2.ZERO
		bg.size = Vector2(40, 46)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", UiTheme.box(Color("#100d0a"), Color("#263b46"), 8))
		holder.add_child(bg)
		var portrait: Control = ColonistPortrait.new()
		portrait.custom_minimum_size = Vector2(78, 88)
		portrait.scale = Vector2(0.46, 0.46)
		portrait.position = Vector2(2.0, 2.0)
		portrait.visible = false
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(portrait)
		portrait.set_process(false)
		var empty_lbl: Label = UiTheme.label("—", 16, Color(HudFx.C_DIM, 0.45))
		empty_lbl.position = Vector2(0, 9)
		empty_lbl.size = Vector2(40, 24)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(empty_lbl)
		var dot: Control = StatusDot.new()
		dot.position = Vector2(26, 33)
		dot.visible = false
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(dot)
		_slot_widgets.append({"role": role_lbl, "holder": holder, "portrait": portrait, "empty": empty_lbl, "dot": dot})
		# Клик по слоту обрабатывается holder (дочерние элементы — MOUSE_FILTER_IGNORE).
		# Важно: portrait создан с clip_contents и process=false; анимации не нужны в мини-слоте.


func _on_slot_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			return
		var uid: int = int(_slot_units[index]) if index >= 0 and index < _slot_units.size() else 0
		if uid == 0:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			colonist_selected.emit(uid)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_show_context(uid, index)
			accept_event()


func _show_context(uid: int, index: int) -> void:
	_context_uid = uid
	_context_menu.clear()
	_context_menu.add_item("Выделить", 0)
	_context_menu.add_item("Выгнать", 1)
	_context_menu.position = Vector2i(get_global_mouse_position())
	_context_menu.popup()
	# Кнопки контекста применяются к uid слота; index оставлен для отладки.


func _on_context_id(id: int) -> void:
	if _context_uid == 0:
		return
	if id == 0:
		colonist_selected.emit(_context_uid)
	elif id == 1:
		eject_requested.emit(_context_uid)
	_context_uid = 0
