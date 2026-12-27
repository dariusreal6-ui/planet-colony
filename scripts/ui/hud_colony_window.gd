extends Control
## Модальное окно «Колония» (v13): две вкладки — «Здания» и «Колонисты».
## Здания: все постройки колонии (включая стройки) со статусом/работниками/прогрессом;
##   [Открыть] — карточка здания; [Назначить выбранных] — приказ выбранным колонистам;
##   [Остановить] — снять работников; для склада — [Улучшить до ратуши].
## Колонисты: занятие/здоровье/голод/радость; [Открыть] — карточка, [Выделить] — выбрать,
##   [График] — вкладка «График» карточки колониста (дневная сетка расписания).
## Окно только читает мир и шлёт сигналы; команды отправляет GameScreen.

signal close_requested
signal building_action_requested(building_id: int, action: String)
signal colonist_action_requested(unit_id: int, action: String)

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const BuildingGlyph = preload("res://scripts/ui/hud_building_glyph.gd")
const GradientBar = preload("res://scripts/ui/hud_gradient_bar.gd")
const ColonistPortrait = preload("res://scripts/ui/colonist_portrait.gd")

const CYAN_STOPS: Array = [Color("#c8a35a"), Color("#d9c08a")]
const GREEN_STOPS: Array = [Color("#5e6b3f"), Color("#a7b57a")]
const BLUE_STOPS: Array = [Color("#9a7a3f"), Color("#c8b88f")]
const MINT_STOPS: Array = [Color("#5e6b3f"), Color("#b8c48a")]
const WORK_KINDS: Array = ["build", "mine", "produce", "haul", "sleep", "gather", "rest"]

var screen = null
var session: GameSession = null
var data: GameData = null
var player_id: int = 1
var _tab: String = "buildings"
var _panel: PanelContainer = null
var _tabs: Dictionary = {}
var _selected_label: Label = null
var _sector_label: Label = null
var _notice: Label = null
var _buildings_scroll: ScrollContainer = null
var _buildings_list: VBoxContainer = null
var _colonists_scroll: ScrollContainer = null
var _colonists_list: VBoxContainer = null
var _brows: Dictionary = {}
var _crows: Dictionary = {}
var _bsig: String = ""
var _csig: String = ""
var _refresh_acc: float = 0.0


func setup(p_screen, p_session: GameSession, p_data: GameData, p_player: int = 1) -> void:
	screen = p_screen
	session = p_session
	data = p_data
	player_id = p_player
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 9
	_build()
	gui_input.connect(_on_root_input)


func is_open() -> bool:
	return visible


func open(tab: String = "buildings") -> void:
	_tab = tab if tab in ["buildings", "colonists"] else "buildings"
	visible = true
	_bsig = ""
	_csig = ""
	_apply_tab()
	refresh()
	set_notice("")


func close() -> void:
	if not visible:
		return
	visible = false
	close_requested.emit()


func _build() -> void:
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.043, 0.035, 0.027, 0.66)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -450.0
	_panel.offset_right = 450.0
	_panel.offset_top = -280.0
	_panel.offset_bottom = 280.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.078, 0.063, 0.047, 0.99), HudFx.C_BORDER_HOT, 16, 18, 12, 16))
	add_child(_panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)

	# Заголовок.
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 1)
	head.add_child(title_col)
	var title: Label = UiTheme.label("КОЛОНИЯ", 22, HudFx.C_MINT)
	var df: Font = UiTheme.display_font()
	if df != null:
		title.add_theme_font_override("font", df)
	title_col.add_child(title)
	var subtitle: Label = UiTheme.label("Управление зданиями и колонистами. Назначение идёт выбранным колонистам (выделите их во вкладке «Колонисты» или в мире).", 12, HudFx.C_DIM)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(520, 0)
	title_col.add_child(subtitle)
	_selected_label = UiTheme.label("Выбрано: 0", 12, HudFx.C_MINT)
	_selected_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_selected_label)
	# v16: лимит 200 на владельца в секторе (10 на клетку) — счётчик в шапке окна.
	_sector_label = UiTheme.label("", 12, HudFx.C_DIM)
	_sector_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sector_label.tooltip_text = "Лимит: 10 юнитов на клетку, 200 юнитов владельца в секторе."
	head.add_child(_sector_label)
	var close_btn: Button = Button.new()
	close_btn.text = "×"
	close_btn.tooltip_text = "Закрыть окно [Esc]"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(32, 32)
	close_btn.add_theme_font_size_override("font_size", 20)
	HudFx.outline_button(close_btn, 18)
	HudFx.wire_button(close_btn)
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	head.add_child(close_btn)

	# Вкладки.
	var tabrow: HBoxContainer = HBoxContainer.new()
	tabrow.add_theme_constant_override("separation", 6)
	col.add_child(tabrow)
	for pair: Array in [["buildings", "Здания"], ["colonists", "Колонисты"]]:
		var tid: String = String(pair[0])
		var tb: Button = Button.new()
		tb.text = String(pair[1])
		tb.toggle_mode = true
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(140, 32)
		tb.add_theme_font_size_override("font_size", 13)
		HudFx.outline_button(tb, 13)
		HudFx.wire_button(tb)
		tb.pressed.connect(_on_tab_pressed.bind(tid))
		tabrow.add_child(tb)
		_tabs[tid] = tb

	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.914, 0.875, 0.776, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	# Контент: две прокручиваемые вкладки.
	_buildings_scroll = ScrollContainer.new()
	_buildings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_buildings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_buildings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_buildings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buildings_scroll.custom_minimum_size = Vector2(0, 350)
	col.add_child(_buildings_scroll)
	_buildings_list = VBoxContainer.new()
	_buildings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buildings_list.add_theme_constant_override("separation", 6)
	_buildings_scroll.add_child(_buildings_list)

	_colonists_scroll = ScrollContainer.new()
	_colonists_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_colonists_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_colonists_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_colonists_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonists_scroll.custom_minimum_size = Vector2(0, 350)
	col.add_child(_colonists_scroll)
	_colonists_list = VBoxContainer.new()
	_colonists_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonists_list.add_theme_constant_override("separation", 6)
	_colonists_scroll.add_child(_colonists_list)

	# Подвал: подсказка/уведомление.
	_notice = UiTheme.label("", 12, HudFx.C_DIM)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size = Vector2(0, 18)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_notice)
	set_notice("«Назначить выбранных»: для стройки — ASSIGN_BUILD; для производств — SET_RECIPE с текущим рецептом; для рудника/исследований/переноса — приоритет работы (SET_PRIORITY).")


func set_notice(text_value: String, warn: bool = false) -> void:
	if _notice == null:
		return
	_notice.text = text_value
	_notice.add_theme_color_override("font_color", UiTheme.WARN if warn else HudFx.C_DIM)


func _on_root_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			close_requested.emit()


func _on_tab_pressed(tid: String) -> void:
	_tab = tid
	_apply_tab()
	refresh()


func _apply_tab() -> void:
	for k: String in _tabs.keys():
		(_tabs[k] as Button).button_pressed = (k == _tab)
	_buildings_scroll.visible = _tab == "buildings"
	_colonists_scroll.visible = _tab == "colonists"


func _colony(world: WorldState) -> Colony:
	if screen != null and screen.sector_id >= 0:
		var c: Colony = world.colony_in_sector(screen.sector_id)
		if c != null:
			return c
	for c2: Colony in world.colonies.values():
		if c2.owner == player_id:
			return c2
	return null


func _assigned(b: Building, world: WorldState) -> Array[Unit]:
	var out: Array[Unit] = []
	var inside: Dictionary = {}
	var sec: Sector = world.get_sector(b.sector_id)
	var c: SectorCell = sec.cell_at_vec(b.cell) if sec != null else null
	if c != null:
		for uid0: int in c.unit_ids:
			inside[uid0] = true
	var keys: Array = world.units.keys()
	keys.sort()
	for key: Variant in keys:
		var u: Unit = world.units[key] as Unit
		if u == null or u.owner != player_id or not u.is_colonist() or u.is_dead():
			continue
		if b.type_id == "warehouse" or b.type_id == "town_hall":
			if String(u.order_kind) == "carry" and u.colony_id == b.colony_id:
				out.append(u)
			continue
		var involves: bool = inside.has(u.id) or u.order_task_id == b.id
		if not involves and u.order_cell == b.cell and WORK_KINDS.has(String(u.order_kind)):
			involves = true
		if involves:
			out.append(u)
	return out


func _house_cap(b: Building) -> int:
	return int((data.building_entry(b.type_id).get("provides", {}) as Dictionary).get("housing", 0))


func _residents(b: Building, world: WorldState) -> int:
	var inside: Dictionary = {}
	var sec: Sector = world.get_sector(b.sector_id)
	var c: SectorCell = sec.cell_at_vec(b.cell) if sec != null else null
	if c != null:
		for uid0: int in c.unit_ids:
			inside[uid0] = true
	var seen: Dictionary = {}
	for u: Unit in world.units_in_sector(b.sector_id, player_id):
		if u == null or not u.is_colonist() or u.is_dead():
			continue
		if inside.has(u.id) or (String(u.order_kind) == "sleep" and u.order_task_id == b.id):
			seen[u.id] = true
	return seen.size()


func _warehouse_upgrading(b: Building, world: WorldState) -> bool:
	for key: Variant in world.work_tasks.keys():
		var t: WorkTask = world.work_tasks[key] as WorkTask
		if t != null and t.kind == WorkTask.UPGRADE_BUILDING and t.building == b:
			return true
	return false


func _info_for(b: Building, world: WorldState) -> Dictionary:
	var workers: Array[Unit] = _assigned(b, world)
	var entry: Dictionary = data.building_entry(b.type_id)
	var is_wh: bool = b.type_id == "warehouse" or b.type_id == "town_hall"
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		return {"status": "Стройка · %d%%" % clampi(roundi(b.work_done / need_c * 100.0), 0, 100), "warn": true, "frac": clampf(b.work_done / need_c, 0.0, 1.0), "stops": CYAN_STOPS, "sub": "Осталось %.1f работы · работники %d / %d" % [maxf(0.0, b.work_required - b.work_done), workers.size(), maxi(1, b.worker_slots)]}
	if b.exhausted:
		return {"status": "Истощён", "warn": true, "frac": 0.0, "stops": GREEN_STOPS, "sub": "Запас жилы исчерпан · работники %d / %d" % [workers.size(), maxi(1, b.worker_slots)]}
	if is_wh:
		var total: int = 0
		if screen != null and world.get_colony(b.colony_id) != null:
			var cc: Colony = world.get_colony(b.colony_id)
			total = cc.carrier_slots_total() if cc.has_method("carrier_slots_total") else maxi(1, b.worker_slots)
		var fpw: int = int(entry.get("footprint", 1))
		return {"status": "Работает" if not workers.is_empty() else "Простаивает", "warn": workers.is_empty(), "frac": clampf(float(workers.size()) / float(maxi(total, 1)), 0.0, 1.0), "stops": MINT_STOPS, "sub": "Носильщики %d / %d · перенос · %d %s" % [workers.size(), maxi(total, 1), fpw, _cells_word(fpw)]}
	if b.type_id == "house":
		var cap: int = _house_cap(b)
		var res: int = _residents(b, world)
		return {"status": "Работает" if res > 0 else "Пустует", "warn": res == 0, "frac": (clampf(float(res) / float(maxi(cap, 1)), 0.0, 1.0) if cap > 0 else 0.0), "stops": MINT_STOPS, "sub": "Жильцы %d / %d" % [res, cap]}
	if b.type_id == "research_center":
		var active: String = world.active_research(player_id)
		var rfrac: float = 0.0
		var rtitle: String = "не выбрано"
		if active != "":
			var te: Dictionary = data.tech_entry(active)
			rtitle = "«%s»" % String(te.get("title", active))
			var rn: float = maxf(float(te.get("time", 60.0)), 0.001)
			rfrac = clampf(world.research_progress(player_id, active) / rn, 0.0, 1.0)
		return {"status": "Работает" if (active != "" and not workers.is_empty()) else "Простаивает", "warn": active == "" or workers.is_empty(), "frac": rfrac, "stops": BLUE_STOPS, "sub": "Исследование %s · %d%% · работники %d / %d" % [rtitle, clampi(roundi(rfrac * 100.0), 1, 100) if active != "" else 0, workers.size(), maxi(1, b.worker_slots)]}
	if b.type_id == "mine":
		var mfrac: float = clampf(b.recipe_progress, 0.0, 1.0)
		return {"status": "Работает" if not workers.is_empty() else "Простаивает", "warn": workers.is_empty(), "frac": mfrac, "stops": GREEN_STOPS, "sub": "Цикл добычи %d%% · работники %d / %d" % [clampi(roundi(mfrac * 100.0), 0, 100), workers.size(), maxi(1, b.worker_slots)]}
	# Производства (вкл. обменный пункт): рецепт/прогресс/работники.
	var rid: String = b.recipe_id if b.recipe_id != "" else String(entry.get("default_recipe", ""))
	var rec: Dictionary = data.recipe_entry(rid) if rid != "" else {}
	var pfrac: float = 0.0
	var rtitle2: String = "не выбран"
	if not rec.is_empty():
		rtitle2 = "«%s»" % String(rec.get("title", rid))
		pfrac = clampf(b.recipe_progress / maxf(float(rec.get("time", 1.0)), 0.001), 0.0, 1.0)
	var idle: bool = b.idle_reason != "" or workers.is_empty()
	if b.idle_reason == "no worker" and not workers.is_empty():
		idle = false
	return {"status": "Простаивает" if idle else "Работает", "warn": idle, "frac": pfrac, "stops": GREEN_STOPS, "sub": "Рецепт %s · %d%% · работники %d / %d" % [rtitle2, clampi(roundi(pfrac * 100.0), 0, 100), workers.size(), maxi(1, b.worker_slots)]}


# ---------------------------------------------------------------- Обновление

func refresh() -> void:
	if not visible or session == null or data == null:
		return
	var world: WorldState = session.world
	if _sector_label != null:
		var sec_limit: int = 200
		if world.has_method("max_units_per_sector"):
			sec_limit = int(world.call("max_units_per_sector", data))
		var sec_units: int = 0
		if world.has_method("owner_units_in_sector"):
			sec_units = int(world.call("owner_units_in_sector", player_id, screen.sector_id))
		else:
			for uu: Unit in world.units_in_sector(screen.sector_id, player_id):
				if uu != null and not uu.is_dead():
					sec_units += 1
		_sector_label.text = "Колонистов в секторе: %d / %d" % [sec_units, sec_limit]
	var colony: Colony = _colony(world)
	var sel_n: int = 0
	if screen != null and screen.selection != null:
		sel_n = screen.selection.selected.size()
	_selected_label.text = "Выбрано: %d" % sel_n
	# Вкладка «Здания».
	var buildings: Array[Building] = []
	if colony != null:
		buildings = colony.buildings.duplicate()
	buildings.sort_custom(func(a: Building, c: Building) -> bool: return a.id < c.id)
	var bparts: PackedStringArray = PackedStringArray()
	for b: Building in buildings:
		var inf: Dictionary = _info_for(b, world)
		var wh_up: bool = _warehouse_upgrading(b, world)
		bparts.append("%d:%s:%s:%s:%s:%s:%s" % [b.id, b.type_id, b.complete, b.exhausted, inf.get("status"), str(wh_up), _house_cap(b) if b.type_id == "house" else 0])
	var bsig: String = str(bparts)
	if bsig != _bsig:
		_bsig = bsig
		_rebuild_buildings(buildings, colony, world)
	for b2: Building in buildings:
		var row: Dictionary = _brows.get(b2.id, {}) as Dictionary
		if row.is_empty():
			continue
		var inf2: Dictionary = _info_for(b2, world)
		var st_lbl: Label = row.get("status") as Label
		if st_lbl != null:
			st_lbl.text = String(inf2.get("status", ""))
			st_lbl.add_theme_color_override("font_color", UiTheme.WARN if bool(inf2.get("warn", false)) else HudFx.C_MINT)
		var sub_lbl: Label = row.get("sub") as Label
		if sub_lbl != null:
			sub_lbl.text = String(inf2.get("sub", ""))
		var bar: Control = row.get("bar") as Control
		if bar != null:
			var fv: float = float(inf2.get("frac", 0.0))
			if absf(float(bar.get("value")) - fv) > 0.0005:
				bar.set("value", fv)
		var btn_assign: Button = row.get("btn_assign") as Button
		if btn_assign != null:
			var can_assign: bool = b2.type_id != "house" and sel_n > 0
			btn_assign.disabled = not can_assign
			if b2.type_id == "house":
				btn_assign.tooltip_text = "Жилой дом: жильцы назначаются сном по расписанию"
			elif sel_n == 0:
				btn_assign.tooltip_text = "Сначала выделите колонистов (вкладка «Колонисты» или в мире)"
			else:
				btn_assign.tooltip_text = _assign_tip(b2)
	# Вкладка «Колонисты».
	var units: Array[Unit] = []
	if colony != null:
		for u: Unit in world.units_in_sector(colony.sector_id, player_id):
			if u != null and u.is_colonist() and not u.is_dead():
				units.append(u)
	units.sort_custom(func(a: Unit, c: Unit) -> bool: return a.id < c.id)
	var cparts: PackedStringArray = PackedStringArray()
	for u: Unit in units:
		cparts.append("%d:%s" % [u.id, u.name])
	var csig: String = str(cparts)
	if csig != _csig:
		_csig = csig
		_rebuild_colonists(units)
	for u2: Unit in units:
		var crow: Dictionary = _crows.get(u2.id, {}) as Dictionary
		if crow.is_empty():
			continue
		var act: Label = crow.get("action") as Label
		if act != null:
			var at: String = screen.action_text(u2) if screen != null and screen.has_method("action_text") else String(u2.order_kind)
			if act.text != at:
				act.text = at
		var stats: Label = crow.get("stats") as Label
		if stats != null:
			var stxt: String = "Здоровье %.0f / %.0f · Голод %d%% · Радость %.0f" % [u2.hp, u2.max_hp, clampi(roundi((1.0 - u2.satiety) * 100.0), 0, 100), u2.joy]
			if stats.text != stxt:
				stats.text = stxt
		var sel_btn: Button = crow.get("btn_select") as Button
		if sel_btn != null:
			sel_btn.button_pressed = screen != null and screen.selection != null and screen.selection.has_unit(u2.id)


func _assign_tip(b: Building) -> String:
	if not b.complete:
		return "Назначить выбранных на строительство (ASSIGN_BUILD)"
	if b.type_id == "mine":
		return "Назначить выбранных на добычу: приоритет «Добыча» (SET_PRIORITY mining = 4)"
	if b.type_id == "research_center":
		return "Назначить выбранных учёными: приоритет «Исследования» (SET_PRIORITY research = 4)"
	if b.type_id == "warehouse" or b.type_id == "town_hall":
		return "Назначить выбранных носильщиками: приоритет «Перенос» (SET_PRIORITY haul = 4)"
	if b.type_id == "house":
		return "Жилой дом: жильцы назначаются сном по расписанию"
	var rid: String = b.recipe_id if b.recipe_id != "" else String(data.building_entry(b.type_id).get("default_recipe", ""))
	return "Назначить выбранных на «%s» (SET_RECIPE с текущим рецептом)" % String(data.recipe_entry(rid).get("title", rid))


func _cells_word(n: int) -> String:
	if n % 10 == 1 and n % 100 != 11:
		return "гекс"
	if n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14):
		return "гекса"
	return "гексов"


func _mini(text_value: String, width: float, tip: String = "") -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 28)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 11)
	HudFx.outline_button(b, 11)
	HudFx.wire_button(b)
	return b


func _row_style() -> StyleBoxFlat:
	return HudFx.panel_style(Color("#1a1510"), Color(1, 1, 1, 0.08), 10, 9, 6, 8)


func _rebuild_buildings(buildings: Array[Building], colony: Colony, world: WorldState) -> void:
	for ch: Node in _buildings_list.get_children():
		_buildings_list.remove_child(ch)
		ch.queue_free()
	_brows.clear()
	if buildings.is_empty():
		var emp: Label = UiTheme.label("В колонии пока нет зданий. Откройте «Строительство» внизу: «Склад» — бесплатно на старте.", 13, HudFx.C_DIM)
		emp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_buildings_list.add_child(emp)
		return
	# Есть ли уже ратуша/идущее улучшение (для кнопки склада).
	var has_town_hall: bool = false
	for b: Building in buildings:
		if b.type_id == "town_hall":
			has_town_hall = true
	for b2: Building in buildings:
		var inf: Dictionary = _info_for(b2, world)
		var row_panel: PanelContainer = PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _row_style())
		row_panel.mouse_filter = Control.MOUSE_FILTER_PASS
		_buildings_list.add_child(row_panel)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		row_panel.add_child(hb)
		var glyph: Control = BuildingGlyph.new()
		glyph.kind = b2.type_id
		glyph.custom_minimum_size = Vector2(40, 40)
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(glyph)
		var info: VBoxContainer = VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		hb.add_child(info)
		var trow: HBoxContainer = HBoxContainer.new()
		trow.add_theme_constant_override("separation", 8)
		info.add_child(trow)
		var nm: String = "%s №%d" % [String(data.building_entry(b2.type_id).get("title", b2.type_id)), b2.id]
		var title: Label = UiTheme.label(nm, 13, HudFx.C_TEXT)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		trow.add_child(title)
		var st: Label = UiTheme.label(String(inf.get("status", "")), 11, UiTheme.WARN if bool(inf.get("warn", false)) else HudFx.C_MINT)
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		trow.add_child(st)
		var sub: Label = UiTheme.label(String(inf.get("sub", "")), 11, HudFx.C_DIM)
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(sub)
		var bar: Control = GradientBar.new()
		bar.custom_minimum_size = Vector2(0, 7)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set("stops", inf.get("stops", GREEN_STOPS))
		bar.set("value", float(inf.get("frac", 0.0)))
		info.add_child(bar)
		var btns: HBoxContainer = HBoxContainer.new()
		btns.add_theme_constant_override("separation", 4)
		btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(btns)
		var b_open: Button = _mini("Открыть", 66, "Открыть карточку здания")
		b_open.pressed.connect(func() -> void: building_action_requested.emit(b2.id, "open"))
		btns.add_child(b_open)
		var b_assign: Button = _mini("Назначить выбранных", 134, _assign_tip(b2))
		b_assign.disabled = b2.type_id == "house" or (screen != null and screen.selection != null and screen.selection.selected.is_empty())
		b_assign.pressed.connect(func() -> void: building_action_requested.emit(b2.id, "assign"))
		btns.add_child(b_assign)
		var b_stop: Button = _mini("Остановить", 82, "Снять назначенных работников (STOP) и вывести из здания")
		b_stop.disabled = b2.type_id == "house" or _assigned(b2, world).is_empty()
		b_stop.pressed.connect(func() -> void: building_action_requested.emit(b2.id, "stop"))
		btns.add_child(b_stop)
		var b_up: Button = null
		if b2.type_id == "warehouse" and not data.building_entry("town_hall").is_empty():
			b_up = _mini("Улучшить до ратуши", 132 if not has_town_hall else 132, "Улучшить склад до ратуши (UPGRADE_BUILDING)")
			var upgrading: bool = _warehouse_upgrading(b2, world)
			if has_town_hall:
				b_up.disabled = true
				b_up.text = "Ратуша уже есть"
				b_up.tooltip_text = "В колонии уже есть ратуша"
			elif upgrading:
				b_up.disabled = true
				b_up.text = "Ратуша строится…"
				b_up.tooltip_text = "Улучшение уже идёт"
			elif not b2.complete:
				b_up.disabled = true
				b_up.tooltip_text = "Сначала достройте склад"
			else:
				var th_cost: Dictionary = data.building_entry("town_hall").get("cost", {}) as Dictionary
				var bits: PackedStringArray = PackedStringArray()
				for key: Variant in th_cost.keys():
					bits.append("%s %s" % [String(data.resource_entry(String(key)).get("title", String(key))).to_lower(), str(roundi(float(th_cost[key])))])
				b_up.tooltip_text = "Улучшить склад до ратуши (UPGRADE_BUILDING). Ратуша занимает 6 гексов — дополнительные клетки footprint должны быть свободны. Стоимость: %s. Стройка: %.0f с." % [(" · ".join(bits) if not bits.is_empty() else "бесплатно"), float(data.building_entry("town_hall").get("work", 30.0))]
			b_up.pressed.connect(func() -> void: building_action_requested.emit(b2.id, "upgrade"))
			btns.add_child(b_up)
		_brows[b2.id] = {"status": st, "sub": sub, "bar": bar, "btn_assign": b_assign, "btn_stop": b_stop, "btn_up": b_up}


func _rebuild_colonists(units: Array[Unit]) -> void:
	for ch: Node in _colonists_list.get_children():
		_colonists_list.remove_child(ch)
		ch.queue_free()
	_crows.clear()
	if units.is_empty():
		var emp: Label = UiTheme.label("В секторе нет колонистов.", 13, HudFx.C_DIM)
		_colonists_list.add_child(emp)
		return
	for u: Unit in units:
		var row_panel: PanelContainer = PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _row_style())
		_colonists_list.add_child(row_panel)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		row_panel.add_child(hb)
		var ph: Control = Control.new()
		ph.clip_contents = true
		ph.custom_minimum_size = Vector2(42, 46)
		ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(ph)
		var bg: Panel = Panel.new()
		bg.position = Vector2.ZERO
		bg.size = Vector2(42, 46)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", UiTheme.box(Color("#100d0a"), Color("#263b46"), 8))
		ph.add_child(bg)
		var portrait: Control = ColonistPortrait.new()
		portrait.custom_minimum_size = Vector2(78, 88)
		portrait.scale = Vector2(0.48, 0.48)
		portrait.position = Vector2(2.2, 1.8)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ph.add_child(portrait)
		portrait.call("set_unit", u)
		portrait.set_process(false)
		var info: VBoxContainer = VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		hb.add_child(info)
		var name_lbl: Label = UiTheme.label(u.name if u.name != "" else "Колонист", 13, HudFx.C_TEXT)
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(name_lbl)
		var act_lbl: Label = UiTheme.label(screen.action_text(u) if screen != null and screen.has_method("action_text") else "", 11, HudFx.C_MINT)
		act_lbl.clip_text = true
		act_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(act_lbl)
		var stats_lbl: Label = UiTheme.label("Здоровье %.0f / %.0f · Голод %d%% · Радость %.0f" % [u.hp, u.max_hp, clampi(roundi((1.0 - u.satiety) * 100.0), 0, 100), u.joy], 11, HudFx.C_DIM)
		stats_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(stats_lbl)
		var btns: HBoxContainer = HBoxContainer.new()
		btns.add_theme_constant_override("separation", 4)
		btns.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hb.add_child(btns)
		var b_open: Button = _mini("Открыть", 66, "Выбрать колониста, закрыть окно и открыть его карточку")
		b_open.pressed.connect(func() -> void: colonist_action_requested.emit(u.id, "open"))
		btns.add_child(b_open)
		var b_sel: Button = _mini("Выделить", 74, "Выделить колониста (для «Назначить выбранных»)")
		b_sel.toggle_mode = true
		b_sel.toggled.connect(func(on: bool) -> void: colonist_action_requested.emit(u.id, "select" if on else "unselect"))
		btns.add_child(b_sel)
		var b_sch: Button = _mini("График", 68, "Открыть вкладку «График» карточки колониста (дневная сетка расписания)")
		b_sch.pressed.connect(func() -> void: colonist_action_requested.emit(u.id, "schedule"))
		btns.add_child(b_sch)
		_crows[u.id] = {"action": act_lbl, "stats": stats_lbl, "btn_select": b_sel}
