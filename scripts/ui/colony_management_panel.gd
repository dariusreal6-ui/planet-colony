class_name ColonyManagementPanel
extends PanelContainer
## Этап C: правая панель «Колония: производство и наука».
##
## Только читает WorldState и отправляет команды через CommandProcessor.enqueue:
##  - производство: закладка мастерской / исследовательского центра (сигнал build_requested,
##    режим выбора клетки включает GameScreen), выбор рецепта готового здания (SET_RECIPE);
##  - наука: старт исследования технологий (START_RESEARCH), прогресс активной технологии.
## Панель свёрнута в одну кнопку в правом верхнем углу под складом; открывается по клику.

signal build_requested(type_id: String)
## Открыть модальное древо технологий (кнопка на вкладке «Наука»).
signal tech_tree_requested
## Запрос переноса здания из строки панели (GameScreen включает режим выбора клетки).
signal move_requested(building_id: int)

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const INNER_W: float = 330.0
## Верхняя панель HUD заканчивается на y=78; панель начинается ниже и не наезжает на неё.
const TOP_OFFSET: float = 88.0
## Нижний отступ: оставляем место для нижней панели приказов (y≈662..712).
const BOTTOM_GAP: float = 74.0
const BUILDABLE: Array[String] = ["workshop", "research_center", "mine", "sawmill", "hunter_hut", "smelter", "tailor", "cookhouse", "tavern", "warehouse", "exchange"]
const TAB_PRODUCTION: String = "production"
const TAB_RESEARCH: String = "research"
const SHORT_BUILDINGS: Dictionary = {"workshop": "Мастерская", "research_center": "Исслед. центр", "mine": "Рудник", "sawmill": "Лесопилка", "hunter_hut": "Охотн. хижина", "smelter": "Плавильня", "tailor": "Кожевенная", "cookhouse": "Поварня", "tavern": "Таверна", "warehouse": "Склад", "exchange": "Обменный пункт"}

var session: GameSession = null
var data: GameData = null
var player_id: int = 1

var _open: bool = false
var _tab: String = TAB_PRODUCTION
var _world: WorldState = null
var _sector_id: int = -1

var _header_btn: Button = null
var _body: VBoxContainer = null
var _scroll: ScrollContainer = null
var _tabs_row: HBoxContainer = null
var _tab_buttons: Dictionary = {}
var _production_box: VBoxContainer = null
var _research_box: VBoxContainer = null
var _build_buttons: Dictionary = {}
var _buildings_box: VBoxContainer = null
var _empty_buildings_label: Label = null
var _building_rows: Dictionary = {}  # building_id -> {"root", "title", "status", "buttons"}
var _building_sig: String = ""
## Снос с подтверждением: первый клик — «Точно разобрать?», второй в течение 3 с — команда.
var _pending_dismantle_id: int = 0
var _pending_dismantle_until: int = 0
var _research_stock_label: Label = null
var _research_current_label: Label = null
var _research_current_bar: ProgressBar = null
var _tech_tree_btn: Button = null
var _tech_buttons: Dictionary = {}
var _feedback_label: Label = null


func setup(p_session: GameSession, p_data: GameData, p_player: int = 1) -> void:
	session = p_session
	data = p_data
	player_id = p_player
	if _header_btn == null:
		_build()


# ---------------------------------------------------------------- Построение интерфейса

func _build() -> void:
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_END
	offset_left = -8.0
	offset_right = -8.0
	offset_top = TOP_OFFSET
	offset_bottom = TOP_OFFSET
	mouse_filter = Control.MOUSE_FILTER_STOP

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	add_child(col)

	_header_btn = Button.new()
	_header_btn.focus_mode = Control.FOCUS_NONE
	_header_btn.custom_minimum_size = Vector2(INNER_W, 32)
	_header_btn.add_theme_font_size_override("font_size", 13)
	_header_btn.tooltip_text = "Производство: мастерская, рецепты, исследовательский центр. Наука: технологии."
	HudFx.calm_button(_header_btn, 13)
	_header_btn.pressed.connect(_on_header_pressed)
	col.add_child(_header_btn)

	# P0 из UI-ревью: содержимое прокручивается, футер сообщений всегда виден.
	var scroll: ScrollContainer = ScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(INNER_W + 16.0, 0.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 7)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)

	_tabs_row = HBoxContainer.new()
	_tabs_row.add_theme_constant_override("separation", 5)
	_body.add_child(_tabs_row)
	for mode: String in [TAB_PRODUCTION, TAB_RESEARCH]:
		var tb: Button = _small_button("Производство" if mode == TAB_PRODUCTION else "Наука", 162.0, 28.0, 12)
		tb.toggle_mode = true
		tb.pressed.connect(_on_tab_pressed.bind(mode))
		_tabs_row.add_child(tb)
		_tab_buttons[mode] = tb

	_production_box = _build_production_box()
	_body.add_child(_production_box)
	_research_box = _build_research_box()
	_body.add_child(_research_box)

	_feedback_label = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.custom_minimum_size = Vector2(INNER_W, 0)
	_feedback_label.visible = false
	col.add_child(_feedback_label)
	_apply_open_state()


func _small_button(text_value: String, width: float, height: float, font_size: int = 12) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, height)
	b.add_theme_font_size_override("font_size", font_size)
	HudFx.calm_button(b, font_size)
	return b


func _section_label(text_value: String) -> Label:
	return UiTheme.label(text_value, 13, HudFx.C_MINT)


func _hint_label(text_value: String) -> Label:
	var l: Label = UiTheme.label(text_value, 11, UiTheme.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(INNER_W, 0)
	return l


func _build_production_box() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.add_child(_section_label("Строительство"))
	# HFlowContainer: четвёртая кнопка (лесопилка) переносится на следующую строку,
	# а не вылезает за ширину панели.
	var row: HFlowContainer = HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 5)
	for type_id: String in BUILDABLE:
		var entry: Dictionary = data.building_entry(type_id)
		if entry.is_empty():
			continue
		var bb: Button = _small_button(String(SHORT_BUILDINGS.get(type_id, entry.get("title", type_id))), 104.0, 30.0, 12)
		bb.pressed.connect(_on_build_pressed.bind(type_id))
		row.add_child(bb)
		_build_buttons[type_id] = bb
	box.add_child(row)
	box.add_child(_hint_label("Нажмите, затем укажите свободную клетку рядом с колонией. Нужные материалы спишутся сразу; работники с приоритетом «Строительство» подключатся сами."))
	box.add_child(_section_label("Здания колонии"))
	_empty_buildings_label = _hint_label("В этом секторе пока нет фермы, мастерской, лесопилки, плавильни, кожевенной мастерской, поварни, таверны, охотничьей хижины, исследовательского центра или рудника.")
	box.add_child(_empty_buildings_label)
	_buildings_box = VBoxContainer.new()
	_buildings_box.add_theme_constant_override("separation", 7)
	box.add_child(_buildings_box)
	return box


func _build_research_box() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	# Краткая сводка текущего исследования + доступ к древу (та же команда START_RESEARCH).
	_research_current_label = UiTheme.label("", 12, UiTheme.TEXT)
	_research_current_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_research_current_label.custom_minimum_size = Vector2(INNER_W, 0)
	box.add_child(_research_current_label)
	_research_current_bar = ProgressBar.new()
	_research_current_bar.min_value = 0.0
	_research_current_bar.max_value = 1.0
	_research_current_bar.step = 0.0
	_research_current_bar.show_percentage = false
	_research_current_bar.custom_minimum_size = Vector2(INNER_W, 12)
	_research_current_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_progress(_research_current_bar, HudFx.C_MINT)
	box.add_child(_research_current_bar)
	_tech_tree_btn = _small_button("Древо технологий  ▸", INNER_W, 32.0, 12)
	_tech_tree_btn.tooltip_text = "Открыть древо технологий: узлы, зависимости, стоимость и прогресс исследований"
	_tech_tree_btn.pressed.connect(func() -> void: tech_tree_requested.emit())
	box.add_child(_tech_tree_btn)
	_research_stock_label = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	_research_stock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_research_stock_label.custom_minimum_size = Vector2(INNER_W, 0)
	box.add_child(_research_stock_label)
	box.add_child(_hint_label("Исследование идёт, пока в готовом исследовательском центре работают учёные с приоритетом «Исследования». Одна активная технология за раз."))
	for tech_id: String in data.tech_ids():
		var entry: Dictionary = data.tech_entry(tech_id)
		var tb: Button = Button.new()
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(INNER_W, 48)
		tb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		HudFx.calm_button(tb, 12)
		tb.pressed.connect(_on_research_pressed.bind(tech_id))
		box.add_child(tb)
		_tech_buttons[tech_id] = tb
		# Текст и доступность обновляются в _refresh_research по состоянию мира.
		tb.text = String(entry.get("title", tech_id))
	return box


## Единый стиль полосок прогресса панели (фон/заливка). Не меняет UiTheme.
func _style_progress(bar: ProgressBar, fill_color: Color) -> void:
	if bar == null:
		return
	var bg: StyleBoxFlat = UiTheme.box(Color("#07121c"), Color(1.0, 1.0, 1.0, 0.07), 5)
	bg.content_margin_left = 0
	bg.content_margin_right = 0
	bg.content_margin_top = 0
	bg.content_margin_bottom = 0
	bar.add_theme_stylebox_override("background", bg)
	_set_progress_color(bar, fill_color)


func _set_progress_color(bar: ProgressBar, fill_color: Color) -> void:
	if bar == null:
		return
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("fill", fill)


# ---------------------------------------------------------------- Управление панелью

func is_open() -> bool:
	return _open


func _on_header_pressed() -> void:
	set_open(not _open)


func set_open(value: bool) -> void:
	_open = value
	_apply_open_state()
	if _open:
		refresh(_world, _sector_id)


func _apply_open_state() -> void:
	if _header_btn == null:
		return
	_header_btn.text = "Колония: производство и наука  %s" % ("▾" if _open else "▸")
	# Развёрнутая панель тянется до низа, но не заходит на нижнюю панель приказов;
	# содержимое прокручивается, футер с сообщением всегда виден над нижним краем.
	anchor_top = 0.0
	if _open:
		anchor_bottom = 1.0
		offset_top = TOP_OFFSET
		offset_bottom = -BOTTOM_GAP
	else:
		anchor_bottom = 0.0
		offset_top = TOP_OFFSET
		offset_bottom = TOP_OFFSET
	if _body != null:
		_body.visible = _open
	# В свёрнутой панели не оставляем пустую высокую область прокрутки.
	if _scroll != null:
		_scroll.visible = _open
	if _feedback_label != null and not _open:
		_feedback_label.visible = false


func _on_tab_pressed(mode: String) -> void:
	if mode != TAB_PRODUCTION and mode != TAB_RESEARCH:
		return
	_tab = mode
	refresh(_world, _sector_id)


# ---------------------------------------------------------------- Обновление из состояния мира

## Вызывается каждый кадр из GameScreen. Только чтение мира; анимация прогресса — текст кнопок.
func refresh(world: WorldState, sector_id: int) -> void:
	if _header_btn == null:
		return
	_world = world
	_sector_id = sector_id
	if not _open or world == null or session == null:
		return
	for mode: Variant in _tab_buttons.keys():
		(_tab_buttons[mode] as Button).button_pressed = String(mode) == _tab
	_production_box.visible = _tab == TAB_PRODUCTION
	_research_box.visible = _tab == TAB_RESEARCH
	if _tab == TAB_PRODUCTION:
		_refresh_production(world)
	else:
		_refresh_research(world)
	_refresh_feedback(world)


func _colony_in_sector(world: WorldState) -> Colony:
	for c: Colony in world.colonies_of(player_id):
		if c.sector_id == _sector_id:
			return c
	return null


func _refresh_production(world: WorldState) -> void:
	if _pending_dismantle_id != 0 and Time.get_ticks_msec() > _pending_dismantle_until:
		_reset_dismantle_confirm()
	var colony: Colony = _colony_in_sector(world)
	for type_id: Variant in _build_buttons.keys():
		var bb: Button = _build_buttons[type_id] as Button
		var entry: Dictionary = data.building_entry(String(type_id))
		bb.disabled = colony == null
		if colony == null:
			bb.tooltip_text = "В этом секторе нет вашей колонии — строить не для кого."
		else:
			bb.tooltip_text = "%s\n%s\nСтоимость: %s. Работа: %.0f.\nНажмите и укажите клетку на видимой колонии." % [
				String(entry.get("title", type_id)), String(entry.get("description", "")),
				_format_cost(entry.get("cost", {}) as Dictionary), float(entry.get("work", 0.0))]
	var wanted: Array[Building] = []
	if colony != null:
		for b: Building in colony.buildings:
			if b == null:
				continue
			if b.type_id == "mine" or not data.recipes_for_building(b.type_id).is_empty():
				wanted.append(b)
	var parts: PackedStringArray = PackedStringArray()
	for b: Building in wanted:
		parts.append("%d:%s:%s:%s" % [b.id, b.type_id, "1" if b.complete else "0", _effective_recipe(b)])
	var sig: String = "|".join(parts)
	if sig != _building_sig:
		_rebuild_building_rows(wanted)
		_building_sig = sig
	_empty_buildings_label.visible = wanted.is_empty()
	for b: Building in wanted:
		var row: Dictionary = _building_rows.get(b.id, {}) as Dictionary
		if row.is_empty():
			continue
		var title_lbl: Label = row.get("title") as Label
		var status_lbl: Label = row.get("status") as Label
		var buttons: Dictionary = row.get("buttons", {}) as Dictionary
		var title_text: String = "№%d  %s" % [b.id, String(data.building_entry(b.type_id).get("title", b.type_id))]
		if not b.complete:
			title_text += " — строится"
		title_lbl.text = title_text
		status_lbl.text = _building_status_text(b)
		status_lbl.add_theme_color_override("font_color", UiTheme.WARN if (not b.complete or b.idle_reason != "") else UiTheme.TEXT_DIM)
		var workers_lbl: Label = row.get("workers") as Label
		if workers_lbl != null:
			workers_lbl.text = _building_workers_text(world, b)
		var storage_lbl: Label = row.get("storage") as Label
		if storage_lbl != null:
			storage_lbl.text = _building_storage_text(b)
		var current: String = _effective_recipe(b)
		for rid: Variant in buttons.keys():
			var rb: Button = buttons[rid] as Button
			var recipe: Dictionary = data.recipe_entry(String(rid))
			rb.button_pressed = String(rid) == current
			rb.disabled = not b.complete or not _recipe_unlocked(recipe)


func _rebuild_building_rows(wanted: Array[Building]) -> void:
	_pending_dismantle_id = 0
	_pending_dismantle_until = 0
	for key: Variant in _building_rows.keys():
		var old: Dictionary = _building_rows[key] as Dictionary
		var old_root: Node = old.get("root") as Node
		if old_root != null and is_instance_valid(old_root):
			_buildings_box.remove_child(old_root)
			old_root.queue_free()
	_building_rows.clear()
	for b: Building in wanted:
		var holder: VBoxContainer = VBoxContainer.new()
		holder.add_theme_constant_override("separation", 2)
		var title_lbl: Label = UiTheme.label("", 13, HudFx.C_TEXT)
		holder.add_child(title_lbl)
		var status_lbl: Label = UiTheme.label("", 11, UiTheme.TEXT_DIM)
		status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status_lbl.custom_minimum_size = Vector2(INNER_W, 0)
		holder.add_child(status_lbl)
		var workers_lbl: Label = UiTheme.label("", 11, HudFx.C_MINT_DIM)
		workers_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		workers_lbl.custom_minimum_size = Vector2(INNER_W, 0)
		holder.add_child(workers_lbl)
		var storage_lbl: Label = UiTheme.label("", 11, UiTheme.TEXT_DIM)
		storage_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		storage_lbl.custom_minimum_size = Vector2(INNER_W, 0)
		holder.add_child(storage_lbl)
		var grid: GridContainer = GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		var buttons: Dictionary = {}
		for rid: String in data.recipes_for_building(b.type_id):
			var recipe: Dictionary = data.recipe_entry(rid)
			var rb: Button = _small_button(String(recipe.get("title", rid)), 160.0, 26.0, 11)
			rb.toggle_mode = true
			rb.tooltip_text = _recipe_tooltip(recipe)
			rb.pressed.connect(_on_recipe_pressed.bind(b.id, rid))
			grid.add_child(rb)
			buttons[rid] = rb
		holder.add_child(grid)
		var actions_row: HBoxContainer = HBoxContainer.new()
		actions_row.add_theme_constant_override("separation", 4)
		var mv: Button = _small_button("Перенести", 158.0, 24.0, 11)
		mv.tooltip_text = "Перенести готовое здание на свободную клетку рядом с колонией. Тип, рецепт, прогресс и склад сохраняются; внутри не должно быть колонистов."
		mv.pressed.connect(_on_move_pressed.bind(b.id))
		actions_row.add_child(mv)
		var dis: Button = _small_button("Разобрать", 158.0, 24.0, 11)
		dis.tooltip_text = "Разобрать готовое здание. Внутри не должно быть колонистов; вернётся половина стоимости. Второй клик — подтверждение."
		dis.pressed.connect(_on_dismantle_pressed.bind(b.id))
		actions_row.add_child(dis)
		holder.add_child(actions_row)
		_buildings_box.add_child(holder)
		_building_rows[b.id] = {"root": holder, "title": title_lbl, "status": status_lbl, "workers": workers_lbl, "storage": storage_lbl, "buttons": buttons, "dismantle": dis, "move": mv}


## Этап R: ячейки работников здания — кто физически находится внутри и какую роль выполняет.
func _building_workers_text(world: WorldState, b: Building) -> String:
	if not b.complete:
		return "Работники: стройплощадка закрыта до завершения"
	# Работники здания: назначенные на него (ORDER_PRODUCE и т.п.) и стоящие вплотную
	# (Чебышёв <= 1) — как их видит ProductionSystem. Раньше считались только юниты,
	# физически зашедшие в клетку здания, поэтому панель почти всегда показывала 0/N.
	var ids: Array = world.units.keys()
	ids.sort()
	var names: Array[String] = []
	for key: Variant in ids:
		var u: Unit = world.units[key] as Unit
		if u == null or not u.is_colonist() or u.sector_id != b.sector_id:
			continue
		if maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y)) > 1:
			continue
		if (u.order_kind == Unit.ORDER_MINE or u.order_kind == Unit.ORDER_PRODUCE or u.order_kind == Unit.ORDER_HAUL) and u.order_task_id == b.id:
			var role: String = "шахтёр" if (u.order_kind == Unit.ORDER_MINE or u.order_kind == Unit.ORDER_HAUL) else "работник"
			names.append("%s (%s)" % [u.name if u.name != "" else "колонист", role])
	return "Работники %d/%d: %s" % [names.size(), b.worker_slots, ", ".join(names) if not names.is_empty() else "— свободно"]


func _building_storage_text(b: Building) -> String:
	if b.storage_slots <= 0:
		return "Склад: не предусмотрен"
	if b.storage.is_empty():
		return "Склад %d: пусто" % b.storage_slots
	var parts: PackedStringArray = PackedStringArray()
	for rid: Variant in b.storage.keys():
		var title: String = String(data.resource_entry(String(rid)).get("title", rid))
		parts.append("%s ×%.1f" % [title, float(b.storage[rid])])
	return "Склад %d: %s" % [b.storage_slots, ", ".join(parts)]


func _effective_recipe(b: Building) -> String:
	if b.recipe_id != "":
		return b.recipe_id
	return String(data.building_entry(b.type_id).get("default_recipe", ""))


func _recipe_unlocked(recipe: Dictionary) -> bool:
	var tech: String = String(recipe.get("requires_tech", ""))
	if tech == "" or _world == null:
		return true
	return _world.has_tech(tech, player_id)


func _recipe_tooltip(recipe: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("%s: %s → %s." % [String(recipe.get("title", "")), _format_cost(recipe.get("input", {}) as Dictionary, "ничего"), _format_cost(recipe.get("output", {}) as Dictionary)])
	lines.append("Время цикла: %.0f с. Навык: %s." % [float(recipe.get("time", 0.0)), String(data.skill_entry(String(data.requires_skill(recipe))).get("title", "—"))])
	lines.append(String(recipe.get("description", "")))
	var tech: String = String(recipe.get("requires_tech", ""))
	if tech != "" and _world != null and not _world.has_tech(tech, player_id):
		lines.append("Заблокировано технологией «%s»." % String(data.tech_entry(tech).get("title", tech)))
	lines.append("Работники берутся из колонистов с нужным приоритетом (панель слева).")
	return "\n".join(lines)


func _building_status_text(b: Building) -> String:
	if not b.complete:
		return "Стройка: осталось %.1f из %.1f работы." % [maxf(b.work_required - b.work_done, 0.0), b.work_required]
	if b.idle_reason != "":
		return "Простой: " + _idle_reason_text(b)
	var recipe: Dictionary = data.recipe_entry(_effective_recipe(b))
	var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
	if b.recipe_progress > 0.0:
		return "Работает: цикл «%s» — %d%%." % [String(recipe.get("title", b.recipe_id)), clampi(roundi(b.recipe_progress / need * 100.0), 0, 100)]
	return "Готово к запуску: нужен работник с нужным навыком и приоритетом."


func _idle_reason_text(b: Building) -> String:
	match b.idle_reason:
		"no worker":
			var hint: String = {"farm": "Растения", "workshop": "Ремесло", "sawmill": "Ремесло", "research_center": "Исследования"}.get(b.type_id, "профессию")
			return "нет работника. Включите подходящий приоритет «%s» в панели колониста." % hint
		"no input":
			return "на складе не хватает сырья для рецепта."
		"stock full":
			return "склад заполнен этим товаром — выберите другой рецепт."
		"tech required":
			return "нужна технология."
		"no recipe":
			return "рецепт не выбран."
	return b.idle_reason


func _refresh_research(world: WorldState) -> void:
	var active: String = world.active_research(player_id)
	var stock: float = world.player_stock_of(player_id, "research")
	_research_stock_label.text = "Очки исследований на складе: %.1f" % stock
	if _research_current_label != null and _research_current_bar != null:
		if active == "":
			_research_current_label.text = "Сейчас ничего не изучается. Выберите технологию ниже или откройте древо."
			_research_current_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
			_research_current_bar.value = 0.0
			_set_progress_color(_research_current_bar, HudFx.C_MINT_DIM)
		else:
			var active_entry: Dictionary = data.tech_entry(active)
			var active_need: float = maxf(float(active_entry.get("time", 60.0)), 0.001)
			var active_done: float = world.research_progress(player_id, active)
			var active_frac: float = clampf(active_done / active_need, 0.0, 1.0)
			var active_pct: int = clampi(roundi(active_frac * 100.0), 1, 100)
			_research_current_label.text = "Изучается: «%s» — %d%%" % [String(active_entry.get("title", active)), active_pct]
			_research_current_label.add_theme_color_override("font_color", HudFx.C_MINT)
			_research_current_bar.value = active_frac
			_set_progress_color(_research_current_bar, HudFx.C_MINT)
	for tech_id: Variant in _tech_buttons.keys():
		var tid: String = String(tech_id)
		var tb: Button = _tech_buttons[tech_id] as Button
		var entry: Dictionary = data.tech_entry(tid)
		var title: String = String(entry.get("title", tid))
		var desc: String = String(entry.get("description", ""))
		var cost_text: String = _format_cost(entry.get("cost", {}) as Dictionary)
		if world.has_tech(tid, player_id):
			tb.disabled = true
			tb.text = "%s — открыто\n%s" % [title, desc]
			tb.tooltip_text = desc
			continue
		if active == tid:
			var need: float = maxf(float(entry.get("time", 60.0)), 0.001)
			var done: float = world.research_progress(player_id, tid)
			var pct: int = clampi(roundi(done / need * 100.0), 0, 100)
			tb.disabled = true
			tb.text = "%s — изучается: %d%%\nПрогресс %.1f / %.1f с работы исследователей" % [title, pct, done, need]
			tb.tooltip_text = desc
			continue
		if active != "":
			tb.disabled = true
			tb.text = "%s\nСначала завершите: «%s»" % [title, String(data.tech_entry(active).get("title", active))]
			tb.tooltip_text = desc
			continue
		var missing: PackedStringArray = PackedStringArray()
		for req: Variant in (entry.get("requires", []) as Array):
			if not world.has_tech(String(req), player_id):
				missing.append(String(data.tech_entry(String(req)).get("title", req)))
		if not missing.is_empty():
			tb.disabled = true
			tb.text = "%s\nНужна технология: %s" % [title, ", ".join(missing)]
			tb.tooltip_text = desc
			continue
		tb.disabled = false
		tb.text = "Исследовать: %s\n%s  ·  %.0f с" % [title, cost_text, float(entry.get("time", 0.0))]
		var tip: String = "%s\nСтоимость: %s.\nВремя: %.0f с при одном исследователе.\nНаграда: %s" % [
			desc, cost_text, float(entry.get("time", 0.0)), _unlocks_text(entry.get("unlocks", []) as Array, entry)]
		if stock + 1e-6 < float((entry.get("cost", {}) as Dictionary).get("research", 0.0)):
			tip += "\nСейчас на складе %.1f очков исследований — пока не хватает." % stock
		tb.tooltip_text = tip


func _unlocks_text(unlocks: Array, entry: Dictionary = {}) -> String:
	if unlocks.is_empty():
		return "задел на будущие бонусы"
	var parts: PackedStringArray = PackedStringArray()
	for raw: Variant in unlocks:
		var s: String = String(raw)
		if s.begins_with("resource:"):
			var rid: String = s.trim_prefix("resource:")
			parts.append("добыча ресурса «%s»" % String(data.resource_entry(rid).get("title", rid)))
		elif s.begins_with("recipe:"):
			var recipe: Dictionary = data.recipe_entry(s.trim_prefix("recipe:"))
			parts.append("рецепт «%s»" % String(recipe.get("title", s)))
		elif s.begins_with("building:"):
			var bid: String = s.trim_prefix("building:")
			parts.append("здание «%s»" % String(data.building_entry(bid).get("title", bid)))
		elif s.begins_with("effect:"):
			parts.append(TechnologyEffects.unlock_effect_text(entry, s.trim_prefix("effect:")))
		else:
			parts.append(s)
	return ", ".join(parts)


func _format_cost(cost: Dictionary, empty_text: String = "бесплатно") -> String:
	if cost.is_empty():
		return empty_text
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
	return ", ".join(parts)


func _refresh_feedback(world: WorldState) -> void:
	var r: Dictionary = session.commands.last_result
	var typ: String = String(r.get("type", ""))
	if r.is_empty() or (typ != Command.BUILD and typ != Command.SET_RECIPE and typ != Command.START_RESEARCH and typ != Command.DISMANTLE_BUILDING and typ != Command.MOVE_BUILDING):
		return
	var ok: bool = bool(r.get("ok", false))
	_feedback_label.add_theme_color_override("font_color", HudFx.C_MINT if ok else UiTheme.WARN)
	if ok:
		if typ == Command.BUILD:
			var b: Building = world.get_building(int(r.get("building_id", 0)))
			var title: String = String(data.building_entry(b.type_id).get("title", "Здание")) if b != null else "Здание"
			_feedback_label.text = "Заложено: «%s». Стройка начнётся по приоритету «Строительство»." % title
		elif typ == Command.SET_RECIPE:
			var recipe: Dictionary = data.recipe_entry(String(r.get("recipe_id", "")))
			_feedback_label.text = "Рецепт выбран: «%s». Работники с нужным приоритетом возьмутся за цикл." % String(recipe.get("title", r.get("recipe_id", "")))
		elif typ == Command.DISMANTLE_BUILDING:
			_feedback_label.text = "Здание разобрано. Материалы возвращены на склад."
		elif typ == Command.MOVE_BUILDING:
			_feedback_label.text = "Здание перенесено. Тип, рецепт, прогресс и склад сохранены."
		else:
			var tech: Dictionary = data.tech_entry(String(r.get("tech_id", "")))
			_feedback_label.text = "Исследование начато: «%s». Очки и материалы списаны со склада." % String(tech.get("title", r.get("tech_id", "")))
	else:
		_feedback_label.text = "Не выполнено: " + _failure_text(typ, String(r.get("reason", "")))
	_feedback_label.visible = _feedback_label.text != ""


func _failure_text(typ: String, reason: String) -> String:
	if reason == "not_owner":
		return "это чужая колония."
	if reason == "not enough resources":
		return "на складе не хватает материалов."
	if reason == "not enough research":
		return "на складе недостаточно очков исследований."
	if reason == "already researched":
		return "технология уже открыта."
	if reason == "research_in_progress" or reason.begins_with("research_in_progress"):
		return "уже идёт другое исследование — дождитесь его завершения."
	if reason.begins_with("tech_required"):
		return "сначала нужна указанная технология."
	if reason == "not built":
		return "здание ещё не достроено."
	if reason == "workers inside":
		return "внутри ещё колонисты — сначала выведите их."
	if reason == "resources on cell":
		return "на клетке есть ценные ресурсы."
	if reason == "same cell":
		return "это то же самое место."
	if reason == "no building":
		return "здание не найдено."
	if reason == "unknown building":
		return "здание не найдено."
	if reason == "unknown recipe" or reason.begins_with("unknown recipe"):
		return "рецепт не найден."
	if reason == "recipe_not_for_building":
		return "рецепт не подходит этому зданию."
	if reason == "not enough resources":
		return "не хватает материалов."
	if reason == "no colony":
		return "в этом секторе нет вашей колонии."
	if reason == "out of colony radius":
		return "слишком далеко от колонии."
	if reason == "cell occupied":
		return "клетка уже занята."
	if reason == "bad cell":
		return "сюда строить нельзя."
	if reason == "not_implemented":
		return "действие пока не реализовано."
	return reason + "."


# ---------------------------------------------------------------- Действия игрока (только команды)

func _on_build_pressed(type_id: String) -> void:
	if session == null or _world == null:
		return
	if _colony_in_sector(_world) == null:
		return
	build_requested.emit(type_id)


func _on_recipe_pressed(building_id: int, recipe_id: String) -> void:
	if session == null:
		return
	session.commands.enqueue(Command.make_set_recipe(player_id, building_id, recipe_id, []))


func _on_research_pressed(tech_id: String) -> void:
	if session == null:
		return
	session.commands.enqueue(Command.make_start_research(player_id, tech_id))


func _on_dismantle_pressed(building_id: int) -> void:
	if session == null:
		return
	# Снос с подтверждением: первый клик только меняет подпись кнопки и даёт 3 с на
	# второй клик; команда DISMANTLE_BUILDING уходит лишь после подтверждения.
	var now: int = Time.get_ticks_msec()
	if _pending_dismantle_id != building_id or now > _pending_dismantle_until:
		_reset_dismantle_confirm()
		_pending_dismantle_id = building_id
		_pending_dismantle_until = now + 3000
		var row: Dictionary = _building_rows.get(building_id, {}) as Dictionary
		var btn: Button = row.get("dismantle") as Button
		if btn != null and is_instance_valid(btn):
			btn.text = "Точно разобрать?"
		return
	_reset_dismantle_confirm()
	session.commands.enqueue(Command.make_dismantle_building(player_id, building_id))


func _on_move_pressed(building_id: int) -> void:
	if session == null:
		return
	_reset_dismantle_confirm()
	move_requested.emit(building_id)


func _reset_dismantle_confirm() -> void:
	if _pending_dismantle_id != 0:
		var row: Dictionary = _building_rows.get(_pending_dismantle_id, {}) as Dictionary
		var btn: Button = row.get("dismantle") as Button
		if btn != null and is_instance_valid(btn):
			btn.text = "Разобрать"
	_pending_dismantle_id = 0
	_pending_dismantle_until = 0
