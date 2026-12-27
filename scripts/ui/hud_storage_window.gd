extends Control
## Модальное окно «Склад» (v13): все ресурсы колонии с кодовыми иконками,
## количествами и слотами носильщиков (warehouse/town_hall worker_slots).
## Показывает назначенных носильщиков (ORDER_CARRY: order_kind=="carry"),
## их статус и груз (carry_type/carry_amount); пустые слоты — «Свободно».
## Кнопка «Назначить выбранных на перенос» ставит приоритет haul=4 (SET_PRIORITY).
## Только чтение мира; команды отправляет GameScreen.

signal close_requested
signal assign_haul_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const ResIcon = preload("res://scripts/ui/hud_resource_icon.gd")
const GradientBar = preload("res://scripts/ui/hud_gradient_bar.gd")
const ColonistPortrait = preload("res://scripts/ui/colonist_portrait.gd")
const StatusDot = preload("res://scripts/ui/hud_status_dot.gd")

const KEY_RES: Array[String] = ["wood", "planks", "iron", "iron_ingot", "metal", "coal", "gold", "food", "berries", "meat", "hides", "leather", "hearth_meal", "hearty_meal", "berry_mead"]
const SLOT_COLS: int = 3

var screen = null
var session: GameSession = null
var data: GameData = null
var player_id: int = 1
var _panel: PanelContainer = null
var _notice: Label = null
var _sel_label: Label = null
var _res_grid: GridContainer = null
var _res_cells: Dictionary = {}
var _res_sig: String = ""
var _slots_grid: GridContainer = null
var _slot_cards: Array[Dictionary] = []
var _slot_sig: String = ""
var _storage_hint: Label = null
var _assign_btn: Button = null
var _carriers_total: int = 0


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


func open() -> void:
	visible = true
	_res_sig = ""
	_slot_sig = ""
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
	_panel.offset_left = -410.0
	_panel.offset_right = 410.0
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
	var title: Label = UiTheme.label("СКЛАД КОЛОНИИ", 22, HudFx.C_MINT)
	var df: Font = UiTheme.display_font()
	if df != null:
		title.add_theme_font_override("font", df)
	title_col.add_child(title)
	var subtitle: Label = UiTheme.label("Запасы колонии и носильщики. Наличие и прирост еды/золота — в панели ресурсов вверху (наведите на иконки).", 12, HudFx.C_DIM)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(520, 0)
	title_col.add_child(subtitle)
	var close_btn: Button = Button.new()
	close_btn.text = "×"
	close_btn.tooltip_text = "Закрыть окно склада [Esc]"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(32, 32)
	close_btn.add_theme_font_size_override("font_size", 20)
	HudFx.outline_button(close_btn, 18)
	HudFx.wire_button(close_btn)
	close_btn.pressed.connect(func() -> void: close_requested.emit())
	head.add_child(close_btn)

	# --- Ресурсы.
	var res_head: Label = UiTheme.label("РЕСУРСЫ КОЛОНИИ", 11, HudFx.C_MINT_DIM)
	col.add_child(res_head)
	_res_grid = GridContainer.new()
	_res_grid.columns = 4
	_res_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_grid.add_theme_constant_override("h_separation", 10)
	_res_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(_res_grid)
	var sep: ColorRect = ColorRect.new()
	sep.color = Color(0.914, 0.875, 0.776, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)

	# --- Склад/носильщики.
	var slot_head_row: HBoxContainer = HBoxContainer.new()
	slot_head_row.add_theme_constant_override("separation", 8)
	col.add_child(slot_head_row)
	var slot_head: Label = UiTheme.label("НОСИЛЬЩИКИ СКЛАДА / РАТУШИ", 11, HudFx.C_MINT_DIM)
	slot_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_head_row.add_child(slot_head)
	_storage_hint = UiTheme.label("", 11, HudFx.C_DIM)
	slot_head_row.add_child(_storage_hint)
	_slots_grid = GridContainer.new()
	_slots_grid.columns = SLOT_COLS
	_slots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_grid.add_theme_constant_override("h_separation", 8)
	_slots_grid.add_theme_constant_override("v_separation", 6)
	col.add_child(_slots_grid)

	# --- Подвал: выбранные + кнопка назначения + уведомление.
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	col.add_child(foot)
	_sel_label = UiTheme.label("Выбрано: 0", 12, HudFx.C_MINT)
	_sel_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_sel_label)
	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	_assign_btn = Button.new()
	_assign_btn.text = "Назначить выбранных на перенос"
	_assign_btn.tooltip_text = "Поставить выбранным колонистам приоритет «Перенос» (haul = 4): они станут носильщиками склада/ратуши"
	_assign_btn.focus_mode = Control.FOCUS_NONE
	_assign_btn.custom_minimum_size = Vector2(260, 32)
	_assign_btn.add_theme_font_size_override("font_size", 12)
	HudFx.accent_button(_assign_btn, 12)
	HudFx.wire_button(_assign_btn)
	_assign_btn.pressed.connect(func() -> void: assign_haul_requested.emit())
	foot.add_child(_assign_btn)
	_notice = UiTheme.label("", 12, HudFx.C_DIM)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size = Vector2(0, 18)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_notice)
	var hint: Label = UiTheme.label("Приоритет «Перенос» (haul = 4) при наличии склада/ратуши делает колониста носильщиком. Если склад ещё не построен — постройте «Склад» бесплатно в окне «Строительство».", 11, HudFx.C_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(hint)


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


func _colony(world: WorldState) -> Colony:
	if screen != null and screen.sector_id >= 0:
		var c: Colony = world.colony_in_sector(screen.sector_id)
		if c != null:
			return c
	for c2: Colony in world.colonies.values():
		if c2.owner == player_id:
			return c2
	return null


func _storage_buildings(colony: Colony) -> Array[Building]:
	var out: Array[Building] = []
	if colony == null:
		return out
	for b: Building in colony.buildings:
		if b.type_id == "warehouse" or b.type_id == "town_hall":
			out.append(b)
	return out


func _carrier_slots(colony: Colony, world: WorldState) -> int:
	if colony == null:
		return 0
	if colony.has_method("carrier_slots_total"):
		return int(colony.call("carrier_slots_total"))
	if colony.has_method("city_center"):
		var cc: Building = colony.call("city_center")
		if cc != null:
			return maxi(1, cc.worker_slots)
	var total: int = 0
	for b: Building in _storage_buildings(colony):
		total += maxi(1, b.worker_slots)
	return total


func _carriers(colony: Colony, world: WorldState) -> Array[Unit]:
	var out: Array[Unit] = []
	if colony == null:
		return out
	for u: Unit in world.units_of(player_id):
		if u == null or not u.is_colonist() or u.is_dead():
			continue
		if String(u.order_kind) == "carry" and u.colony_id == colony.id:
			out.append(u)
	out.sort_custom(func(a: Unit, c: Unit) -> bool: return a.id < c.id)
	return out


func _res_ids(colony: Colony) -> Array[String]:
	var out: Array[String] = []
	for rid: String in KEY_RES:
		if rid == "hearth_meal":
			continue
		if data.resource_entry(rid).is_empty():
			continue
		out.append(rid)
	if colony != null:
		var keys: Array = colony.stock.keys()
		keys.sort()
		for k: Variant in keys:
			var rid2: String = String(k)
			if rid2 == "research" or out.has(rid2):
				continue
			if colony.stock_of(rid2) > 0.0 and not data.resource_entry(rid2).is_empty():
				out.append(rid2)
	return out


func refresh() -> void:
	if not visible or session == null or data == null:
		return
	var world: WorldState = session.world
	var colony: Colony = _colony(world)
	var sel_n: int = 0
	if screen != null and screen.selection != null:
		sel_n = screen.selection.selected.size()
	_sel_label.text = "Выбрано: %d" % sel_n
	var slots_total: int = _carrier_slots(colony, world)
	var carriers: Array[Unit] = _carriers(colony, world)
	var has_storage: bool = not _storage_buildings(colony).is_empty()
	# --- Ресурсы.
	var ids: Array[String] = _res_ids(colony)
	var rsig_parts: PackedStringArray = PackedStringArray()
	for rid: String in ids:
		rsig_parts.append("%s=%.2f" % [rid, colony.stock_of(rid) if colony != null else 0.0])
	var rsig: String = str(rsig_parts)
	if rsig != _res_sig:
		_res_sig = rsig
		_rebuild_resources(ids, colony)
	# --- Слоты носильщиков.
	var s_uids: Array[int] = []
	for i: int in range(slots_total):
		s_uids.append(carriers[i].id if i < carriers.size() else 0)
	var ssig: String = "%d|%s" % [slots_total, str(s_uids)]
	var has_wh_text: String = "Склад не построен — постройте «Склад» (бесплатно) в «Строительстве»." if not has_storage else ""
	if ssig != _slot_sig:
		_slot_sig = ssig
		_rebuild_slots(slots_total, carriers, world)
	# Заголовок-подсказка о складских зданиях.
	if has_storage:
		var bits: PackedStringArray = PackedStringArray()
		for b: Building in _storage_buildings(colony):
			bits.append("%s №%d%s" % [String(data.building_entry(b.type_id).get("title", b.type_id)), b.id, "" if b.complete else " (строится)"])
		_storage_hint.text = "%s · слотов: %d" % [", ".join(bits), slots_total]
	else:
		_storage_hint.text = "склад ещё не построен"
	# Статусы/груз носильщиков в слотах обновляем на месте.
	for i: int in range(mini(slots_total, _slot_cards.size())):
		var card: Dictionary = _slot_cards[i]
		var u: Unit = carriers[i] if i < carriers.size() else null
		var status_lbl: Label = card.get("status") as Label
		var name_lbl: Label = card.get("name") as Label
		var role_lbl: Label = card.get("role") as Label
		var portrait: Control = card.get("portrait") as Control
		var empty_lbl: Label = card.get("empty") as Label
		var dot: Control = card.get("dot") as Control
		portrait.visible = u != null
		empty_lbl.visible = u == null
		dot.visible = u != null
		if u != null:
			portrait.call("set_unit", u)
			name_lbl.text = u.name if u.name != "" else "Колонист"
			role_lbl.text = "Носильщик"
			var carry_text: String = ""
			if u.carry_amount > 0 and u.carry_type != "":
				carry_text = "несёт: %s ×%d" % [String(data.resource_entry(u.carry_type).get("title", u.carry_type)).to_lower(), u.carry_amount]
			else:
				carry_text = "без груза · %s" % (screen.action_text(u) if screen != null and screen.has_method("action_text") else "в пути")
			status_lbl.text = carry_text
			dot.call("set_color", StatusDot.color_for_order(String(u.order_kind)))
		else:
			name_lbl.text = "Свободно"
			role_lbl.text = "Слот носильщика"
			status_lbl.text = "Назначьте колонистов кнопкой ниже" if has_storage else "Сначала постройте Склад"
	# Кнопка назначения.
	_assign_btn.disabled = sel_n == 0 or not has_storage
	if not has_storage:
		_assign_btn.tooltip_text = "Сначала постройте «Склад» (бесплатно в «Строительстве»)"
	elif sel_n == 0:
		_assign_btn.tooltip_text = "Сначала выделите колонистов (вкладка «Колонисты» окна «Колония» или в мире)"
	else:
		_assign_btn.tooltip_text = "Поставить выбранным (%d) приоритет «Перенос» (haul = 4): они станут носильщиками склада/ратуши" % sel_n


func _rebuild_resources(ids: Array[String], colony: Colony) -> void:
	for ch: Node in _res_grid.get_children():
		_res_grid.remove_child(ch)
		ch.queue_free()
	_res_cells.clear()
	for rid: String in ids:
		var cell: PanelContainer = PanelContainer.new()
		cell.custom_minimum_size = Vector2(182, 36)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#1a1510"), Color(1, 1, 1, 0.07), 9, 8, 4, 6))
		_res_grid.add_child(cell)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(hb)
		var icon: Control = ResIcon.new()
		icon.custom_minimum_size = Vector2(26, 26)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(icon)
		icon.setup(rid, 23.0)
		var nm: Label = UiTheme.label(String(data.resource_entry(rid).get("title", rid)), 12, HudFx.C_TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(nm)
		var amount: float = colony.stock_of(rid) if colony != null else 0.0
		var atxt: String = str(roundi(amount)) if absf(amount - roundf(amount)) < 0.05 else ("%.1f" % amount)
		var val: Label = UiTheme.label(atxt, 13, Color("#ece2cb") if amount > 0.0 else Color(HudFx.C_DIM, 0.7))
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.custom_minimum_size = Vector2(42, 0)
		val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		val.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(val)
		_res_cells[rid] = {"val": val, "amount": amount}


func _rebuild_slots(total: int, carriers: Array[Unit], world: WorldState) -> void:
	for ch: Node in _slots_grid.get_children():
		_slots_grid.remove_child(ch)
		ch.queue_free()
	_slot_cards.clear()
	if total <= 0:
		var lbl: Label = UiTheme.label("Слотов носильщиков пока нет: нужен готовый «Склад» или «Ратуша». Смотрите вкладку «Здания» окна «Колония».", 12, HudFx.C_DIM)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(740, 0)
		_slots_grid.add_child(lbl)
		return
	for i: int in range(total):
		var card: PanelContainer = PanelContainer.new()
		card.custom_minimum_size = Vector2(250, 64)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#1a1510"), Color(1, 1, 1, 0.08), 10, 8, 5, 8))
		_slots_grid.add_child(card)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(hb)
		var ph: Control = Control.new()
		ph.clip_contents = true
		ph.custom_minimum_size = Vector2(40, 46)
		ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(ph)
		var bg: Panel = Panel.new()
		bg.position = Vector2.ZERO
		bg.size = Vector2(40, 46)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_theme_stylebox_override("panel", UiTheme.box(Color("#100d0a"), Color("#263b46"), 8))
		ph.add_child(bg)
		var portrait: Control = ColonistPortrait.new()
		portrait.custom_minimum_size = Vector2(78, 88)
		portrait.scale = Vector2(0.46, 0.46)
		portrait.position = Vector2(2.0, 2.0)
		portrait.visible = false
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ph.add_child(portrait)
		portrait.set_process(false)
		var empty_lbl: Label = UiTheme.label("—", 18, Color(HudFx.C_DIM, 0.5))
		empty_lbl.position = Vector2(0, 8)
		empty_lbl.size = Vector2(40, 26)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ph.add_child(empty_lbl)
		var dot: Control = StatusDot.new()
		dot.position = Vector2(26, 33)
		dot.visible = false
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ph.add_child(dot)
		var col: VBoxContainer = VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(col)
		var role: Label = UiTheme.label("Слот носильщика", 10, HudFx.C_MINT_DIM)
		role.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(role)
		var name_lbl: Label = UiTheme.label("Свободно", 13, HudFx.C_TEXT if false else HudFx.C_DIM)
		name_lbl.clip_text = true
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(name_lbl)
		var status_lbl: Label = UiTheme.label("", 11, HudFx.C_DIM)
		status_lbl.clip_text = true
		status_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(status_lbl)
		_slot_cards.append({"portrait": portrait, "empty": empty_lbl, "dot": dot, "role": role, "name": name_lbl, "status": status_lbl})
