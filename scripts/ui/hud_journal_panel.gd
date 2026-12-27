extends PanelContainer
## Компактная панель «Чат и журнал» в правом нижнем углу, над плашкой расписания.
##  • Вкладка «Глобальный» — заглушка чата для будущего мультиплеера.
##  • Вкладка «Журнал» — лента реальных событий мира (до 50): завершение стройки,
##    старт/завершение исследования, голод колонистов, атака/ранение, снос/перенос,
##    закладка здания. Собирается опросом WorldState/CommandProcessor.last_result.
## Сворачивается кнопкой; прячется, когда открыта правая панель/модальные окна.
## Ничего не пишет в мир.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

const MAX_EVENTS: int = 50
const TAB_CHAT: String = "chat"
const TAB_JOURNAL: String = "journal"
const KIND_COLORS: Dictionary = {
	"build": Color("#c8a35a"),
	"research": Color("#c8a35a"),
	"hunger": Color("#e0b15a"),
	"attack": Color("#d98f7a"),
	"move": Color("#c9b8ff"),
	"dismantle": Color("#d9a080"),
	"system": Color("#9fafab"),
}

var session: GameSession = null
var data: GameData = null
var _events: Array[Dictionary] = []
var _tab: String = TAB_JOURNAL
var _collapsed: bool = false
var _inited: bool = false

var _tab_btns: Dictionary = {}
var _body: VBoxContainer = null
var _journal_box: VBoxContainer = null
var _journal_scroll: ScrollContainer = null
var _chat_box: VBoxContainer = null
var _collapse_btn: Button = null
var _list_sig: int = -1
var _rev: int = 0

var _seen_complete: Dictionary = {}
var _seen_incomplete: Dictionary = {}
var _seen_techs: Dictionary = {}
var _last_active: String = ""
var _hungry: Dictionary = {}
var _hp_seen: Dictionary = {}
var _hurt_logged: Dictionary = {}
var _last_result_json: String = ""
var _last_tick: int = -1


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -300.0
	offset_right = -8.0
	offset_top = -64.0
	offset_bottom = -64.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(292, 0)
	add_theme_stylebox_override("panel", HudFx.panel_style(HudFx.C_PANEL, HudFx.C_BORDER, 13, 10, 7, 10))
	_build()


func _small_tab(label: String, tab_id: String) -> Button:
	var b: Button = Button.new()
	b.text = label
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 24)
	b.add_theme_font_size_override("font_size", 11)
	HudFx.tab_button(b, 11)
	HudFx.wire_button(b)
	b.pressed.connect(func() -> void: set_tab(tab_id))
	_tab_btns[tab_id] = b
	return b


func _build() -> void:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	add_child(col)
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 3)
	col.add_child(head)
	var chat_tab: Button = _small_tab("Глобальный", TAB_CHAT)
	chat_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(chat_tab)
	var journal_tab: Button = _small_tab("Журнал", TAB_JOURNAL)
	journal_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(journal_tab)
	_collapse_btn = Button.new()
	_collapse_btn.text = "▾"
	_collapse_btn.focus_mode = Control.FOCUS_NONE
	_collapse_btn.tooltip_text = "Свернуть / развернуть чат и журнал"
	_collapse_btn.custom_minimum_size = Vector2(26, 24)
	_collapse_btn.add_theme_font_size_override("font_size", 11)
	HudFx.link_button(_collapse_btn, 11)
	HudFx.wire_button(_collapse_btn)
	_collapse_btn.pressed.connect(_toggle_collapsed)
	head.add_child(_collapse_btn)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 4)
	col.add_child(_body)

	# --- Журнал: прокручиваемая лента, новые сверху.
	_journal_scroll = ScrollContainer.new()
	_journal_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_journal_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_journal_scroll.custom_minimum_size = Vector2(272, 104)
	_journal_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(_journal_scroll)
	_journal_box = VBoxContainer.new()
	_journal_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_journal_box.add_theme_constant_override("separation", 3)
	_journal_scroll.add_child(_journal_box)

	# --- Чат: заглушка для будущего мультиплеера.
	_chat_box = VBoxContainer.new()
	_chat_box.add_theme_constant_override("separation", 5)
	_chat_box.custom_minimum_size = Vector2(272, 104)
	_chat_box.visible = false
	_body.add_child(_chat_box)
	var chat_note: Label = UiTheme.label("Чат появится в мультиплеере.", 12, HudFx.C_DIM)
	chat_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_note.custom_minimum_size = Vector2(268, 0)
	_chat_box.add_child(chat_note)
	var sys_line: Label = UiTheme.label("Глобальный канал • подключение не активно", 11, HudFx.C_MINT_DIM)
	sys_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sys_line.custom_minimum_size = Vector2(268, 0)
	_chat_box.add_child(sys_line)
	var input: LineEdit = LineEdit.new()
	input.placeholder_text = "Сообщение (недоступно без сети)…"
	input.editable = false
	input.focus_mode = Control.FOCUS_NONE
	input.custom_minimum_size = Vector2(268, 28)
	input.add_theme_font_size_override("font_size", 11)
	input.add_theme_color_override("font_color", HudFx.C_DIM)
	input.add_theme_color_override("font_placeholder_color", Color(HudFx.C_DIM, 0.65))
	_chat_box.add_child(input)

	set_tab(TAB_JOURNAL)
	set_collapsed(false)


func set_tab(tab_id: String) -> void:
	_tab = tab_id
	for key: Variant in _tab_btns.keys():
		(_tab_btns[key] as Button).set_pressed_no_signal(String(key) == tab_id)
	if _journal_scroll != null:
		_journal_scroll.visible = tab_id == TAB_JOURNAL
	if _chat_box != null:
		_chat_box.visible = tab_id == TAB_CHAT


func _toggle_collapsed() -> void:
	set_collapsed(not _collapsed)


func set_collapsed(flag: bool) -> void:
	_collapsed = flag
	if _body != null:
		_body.visible = not flag
	if _collapse_btn != null:
		_collapse_btn.text = "▸" if flag else "▾"


# ---------------------------------------------------------------- Сбор событий

func _clock_text(world: WorldState) -> String:
	if data == null or world == null:
		return "--:--"
	var seed_v: int = world.planet.seed_value if world.planet != null else 0
	var cal: Dictionary = GameCalendar.info(data, seed_v, world.tick)
	return String(cal.get("clock", "--:--"))


func _title_of(b: Building) -> String:
	if b == null or data == null:
		return "Здание"
	return String(data.building_entry(b.type_id).get("title", b.type_id))


func _add_event(kind: String, text: String, world: WorldState) -> void:
	_rev += 1
	_events.push_front({"kind": kind, "text": text, "time": _clock_text(world), "tick": world.tick})
	if _events.size() > MAX_EVENTS:
		_events.resize(MAX_EVENTS)


func _seed_snapshot(world: WorldState) -> void:
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null:
			continue
		if b.complete:
			_seen_complete[b.id] = true
		else:
			_seen_incomplete[b.id] = true
	for tid: String in data.tech_ids():
		if world.has_tech(tid, 1):
			_seen_techs[tid] = true
	_last_active = world.active_research(1)
	for key2: Variant in world.units.keys():
		var u: Unit = world.units[key2] as Unit
		if u == null or u.owner != 1 or not u.is_colonist():
			continue
		_hp_seen[u.id] = u.hp
	_last_result_json = JSON.stringify(session.commands.last_result) if session != null else ""
	_last_tick = world.tick
	_inited = true


## Опрос мира: вызывается из GameScreen._update_hud (10 Гц). Новые события добавляются
## в ленту; UI-список перестраивается только при изменении числа/состава событий.
func refresh(world: WorldState) -> void:
	if world == null or data == null:
		return
	if not _inited:
		_seed_snapshot(world)
		_add_event("system", "Журнал мира подключён. Последние события поселения — здесь.", world)
		_rebuild_list()
		return
	var thr: float = float(data.needs_cfg("satiety").get("hunger_threshold", 0.6))
	# --- Стройка: незавершённое стало готовым (или новое готовое после незавершённого).
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null:
			continue
		if b.complete:
			if not _seen_complete.has(b.id):
				if _seen_incomplete.has(b.id):
					_add_event("build", "Строительство завершено: «%s»" % _title_of(b), world)
				_seen_complete[b.id] = true
				_seen_incomplete.erase(b.id)
		else:
			_seen_incomplete[b.id] = true
	# Удалённые здания забываем (событие сноса/переноса приходит из last_result).
	for bid: Variant in _seen_complete.keys():
		if world.get_building(int(bid)) == null:
			_seen_complete.erase(bid)
	for bid2: Variant in _seen_incomplete.keys():
		if world.get_building(int(bid2)) == null:
			_seen_incomplete.erase(bid2)
	# --- Исследования: старт/завершение.
	for tid: String in data.tech_ids():
		if world.has_tech(tid, 1) and not _seen_techs.has(tid):
			_seen_techs[tid] = true
			var te: Dictionary = data.tech_entry(tid)
			_add_event("research", "Исследование завершено: «%s»" % String(te.get("title", tid)), world)
	var active: String = world.active_research(1)
	if active != _last_active:
		if active != "":
			var ae: Dictionary = data.tech_entry(active)
			_add_event("research", "Исследование начато: «%s»" % String(ae.get("title", active)), world)
		_last_active = active
	# --- Голод колонистов (фронт: только вход в голод, без спама каждый тик).
	for key3: Variant in world.units.keys():
		var u: Unit = world.units[key3] as Unit
		if u == null or u.owner != 1 or not u.is_colonist() or u.is_dead():
			continue
		var hungry: bool = u.satiety < thr
		if hungry and not _hungry.has(u.id):
			_hungry[u.id] = true
			_add_event("hunger", "Колонист голодает: %s (голод %d%%)" % [u.name if u.name != "" else "колонист", clampi(roundi((1.0 - u.satiety) * 100.0), 1, 100)], world)
		elif not hungry and _hungry.has(u.id):
			_hungry.erase(u.id)
	# --- Атака/ранение: HP своего колониста упал между опросами.
	for key4: Variant in world.units.keys():
		var u2: Unit = world.units[key4] as Unit
		if u2 == null or u2.owner != 1 or not u2.is_colonist():
			continue
		if _hp_seen.has(u2.id):
			var prev_hp: float = float(_hp_seen[u2.id])
			if u2.hp < prev_hp - 0.5:
				var last_hurt: int = int(_hurt_logged.get(u2.id, -9999))
				if world.tick - last_hurt > 80:
					_hurt_logged[u2.id] = world.tick
					_add_event("attack", "Нападение в секторе %d: %s ранен (HP %d)" % [u2.sector_id + 1, u2.name if u2.name != "" else "колонист", maxi(0, roundi(u2.hp))], world)
		_hp_seen[u2.id] = u2.hp
	# --- Результаты команд: закладка/снос/перенос (без дублей по last_result).
	if session != null:
		var r: Dictionary = session.commands.last_result
		var cur: String = JSON.stringify(r)
		if cur != _last_result_json:
			_last_result_json = cur
			var typ: String = String(r.get("type", ""))
			if bool(r.get("ok", false)):
				if typ == Command.BUILD:
					var nb: Building = world.get_building(int(r.get("building_id", 0)))
					_add_event("build", "Строительство начато: «%s»" % _title_of(nb), world)
				elif typ == Command.DISMANTLE_BUILDING:
					_add_event("dismantle", "Здание разобрано: «%s» (возвращено 50%% стоимости)" % String(data.building_entry(String(r.get("type_id", ""))).get("title", "здание")), world)
				elif typ == Command.MOVE_BUILDING:
					var mb: Building = world.get_building(int(r.get("building_id", 0)))
					_add_event("move", "Здание перенесено: «%s»" % _title_of(mb), world)
	_last_tick = world.tick
	if _rev != _list_sig:
		_rebuild_list()


func event_count() -> int:
	return _events.size()


func events() -> Array[Dictionary]:
	return _events


func _rebuild_list() -> void:
	if _journal_box == null:
		return
	_list_sig = _rev
	for ch: Node in _journal_box.get_children():
		_journal_box.remove_child(ch)
		ch.queue_free()
	for ev: Dictionary in _events:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot: Label = UiTheme.label("●", 9, KIND_COLORS.get(String(ev.get("kind", "system")), HudFx.C_DIM) as Color)
		dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(dot)
		var time_lbl: Label = UiTheme.label(String(ev.get("time", "")), 10, HudFx.C_DIM)
		time_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(time_lbl)
		var txt: Label = UiTheme.label(String(ev.get("text", "")), 11, HudFx.C_TEXT)
		txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt.custom_minimum_size = Vector2(204, 0)
		row.add_child(txt)
		_journal_box.add_child(row)
	if _journal_scroll != null:
		_journal_scroll.scroll_vertical = 0
