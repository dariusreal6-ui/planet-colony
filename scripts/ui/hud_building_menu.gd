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
const CYAN_STOPS: Array = [Color("#2f9fe6"), Color("#93e7ff")]
const GREEN_STOPS: Array = [Color("#2c9a59"), Color("#8ff0a8")]
const BLUE_STOPS: Array = [Color("#4f7fd8"), Color("#9fd0ff")]
const MINT_STOPS: Array = [Color("#2f8f5c"), Color("#a4efb5")]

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
	add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.032, 0.065, 0.088, 0.985), HudFx.C_BORDER_HOT, 14, 12, 10, 14))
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
	for i: int in range(4):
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

	# --- Склад колонии (перенесён из верхнего HUD сюда).
	_stock_label = UiTheme.label("", 11, HudFx.C_DIM)
	_stock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stock_label.custom_minimum_size = Vector2(0, 0)
	_stock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_stock_label)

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
	_context_menu.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#0e1c25"), HudFx.C_BORDER, 9, 8, 6, 8))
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
	# farm / workshop: рецепт, прогресс, склад.
	var recipe: Dictionary = data.recipe_entry(b.recipe_id) if b.recipe_id != "" else {}
	if recipe.is_empty():
		lines.append("Рецепт не выбран")
	else:
		var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
		lines.append("Рецепт: «%s»" % String(recipe.get("title", b.recipe_id)))
		lines.append("Прогресс: %d%%" % clampi(roundi(b.recipe_progress / need * 100.0), 0, 100))
	if b.storage.is_empty():
		lines.append("Склад: пусто")
	else:
		var parts: PackedStringArray = PackedStringArray()
		for rid: Variant in b.storage.keys():
			parts.append("%s %.0f" % [String(data.resource_entry(String(rid)).get("title", rid)), float(b.storage[rid])])
		lines.append("Склад: " + ", ".join(parts))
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
			st = "работает" if session.world.active_research(player_id) != "" else "простаивает"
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
	for i: int in range(_stat_labels.size()):
		var lbl: Label = _stat_labels[i]
		var txt: String = lines[i] if i < lines.size() else ""
		if lbl.text != txt:
			lbl.text = txt
		lbl.visible = txt != ""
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
	# Склад колонии.
	var colony: Colony = session.world.get_colony(b.colony_id)
	var stock_text: String = "Склад колонии: "
	if colony != null:
		stock_text += "дерево %.0f · железо %.0f · металлы %.0f · доски %.0f" % [colony.stock_of("wood"), colony.stock_of("iron"), colony.stock_of("metal"), colony.stock_of("planks")]
	else:
		stock_text += "—"
	if _stock_label.text != stock_text:
		_stock_label.text = stock_text
	# Кнопки/подтверждение сноса.
	_update_buttons(b, workers)
	# Авторазмер по содержимому (позицию не сбрасываем).
	var min_sz: Vector2 = get_combined_minimum_size()
	if absf(size.x - min_sz.x) > 0.5 or absf(size.y - min_sz.y) > 0.5:
		size = Vector2(maxf(CARD_W, min_sz.x), min_sz.y)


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
		bg.add_theme_stylebox_override("panel", UiTheme.box(Color("#0d1a23"), Color("#263b46"), 8))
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
