extends Control
## Модальное окно «Древо технологий»: открывается по клику на шкалу исследования,
## кнопке «Древо» в верхней панели и из вкладки «Наука» панели колонии.
## Карточки-узлы, зависимости и состояния рисует HudTechCanvas по data/tech_tree.json.
## Клик по доступной технологии отправляет существующую команду START_RESEARCH
## через CommandProcessor.enqueue (одна активная технология за раз).

signal closed

const HudTechCanvas = preload("res://scripts/ui/hud_tech_canvas.gd")
const HudFx = preload("res://scripts/ui/hud_fx.gd")

const DEFAULT_HINT: String = "Кликните по доступной технологии, чтобы начать исследование.  Колёсико — прокрутка, Ctrl+колесо — масштаб, перетаскивание — сдвиг."
const LEGEND: Array[Dictionary] = [
	{"title": "изучено", "color": Color("#8a9a5c")},
	{"title": "доступно", "color": Color("#c8a35a")},
	{"title": "изучается", "color": Color("#c8a35a")},
	{"title": "заблокировано", "color": Color("#7d8b99")},
]

var screen = null
var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"

var _panel: PanelContainer = null
var _canvas: Control = null
var _stock_label: Label = null
var _notice_label: Label = null
var _zoom_label: Label = null
var _close_btn: Button = null
var _fade_tween: Tween = null
var _notice_tween: Tween = null


func setup(p_screen, p_session: GameSession, p_data: GameData, p_faction: String = "human") -> void:
	screen = p_screen
	session = p_session
	data = p_data
	faction_id = p_faction if p_faction != "" else "human"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 10
	_build()
	gui_input.connect(_on_root_gui_input)


func _build() -> void:
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.043, 0.035, 0.027, 0.74)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = 64.0
	_panel.offset_right = -64.0
	_panel.offset_top = 32.0
	_panel.offset_bottom = -32.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.063, 0.051, 0.039, 0.985), Color(0.914, 0.875, 0.776, 0.3), 18, 20, 16, 20))
	add_child(_panel)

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
	var title: Label = UiTheme.label("ДРЕВО ТЕХНОЛОГИЙ", 22, HudFx.C_MINT)
	var display_font: Font = UiTheme.display_font()
	if display_font != null:
		title.add_theme_font_override("font", display_font)
	title_col.add_child(title)
	var subtitle: Label = UiTheme.label("Клик по доступной технологии добавляет её в очередь. Активна первая в очереди; материалы списываются при постановке.", 12, UiTheme.TEXT_DIM)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.custom_minimum_size = Vector2(520, 0)
	title_col.add_child(subtitle)

	var stock_chip: PanelContainer = PanelContainer.new()
	stock_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stock_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stock_chip.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#14110d"), Color(0.914, 0.875, 0.776, 0.22), 9, 12, 7, 0))
	head.add_child(stock_chip)
	_stock_label = UiTheme.label("Очередь исследований: 0", 13, HudFx.C_MINT)
	stock_chip.add_child(_stock_label)

	_close_btn = Button.new()
	_close_btn.text = "Закрыть [Esc]"
	_close_btn.custom_minimum_size = Vector2(118, 34)
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_btn.tooltip_text = "Закрыть древо технологий [Esc]"
	HudFx.outline_button(_close_btn, 12)
	HudFx.wire_button(_close_btn)
	_close_btn.pressed.connect(close)
	head.add_child(_close_btn)

	# ---------------- Легенда состояний
	var legend_row: HBoxContainer = HBoxContainer.new()
	legend_row.add_theme_constant_override("separation", 14)
	col.add_child(legend_row)
	for item: Dictionary in LEGEND:
		var dot: Panel = Panel.new()
		dot.custom_minimum_size = Vector2(9, 9)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot_sb: StyleBoxFlat = StyleBoxFlat.new()
		dot_sb.bg_color = item.get("color", UiTheme.TEXT_DIM) as Color
		dot_sb.set_corner_radius_all(5)
		dot.add_theme_stylebox_override("panel", dot_sb)
		legend_row.add_child(dot)
		var lbl: Label = UiTheme.label(String(item.get("title", "")), 11, UiTheme.TEXT_DIM)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		legend_row.add_child(lbl)
	var legend_spacer: Control = Control.new()
	legend_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_row.add_child(legend_spacer)
	var tip: Label = UiTheme.label("Стрелки показывают, какую технологию нужно изучить раньше", 10, Color(UiTheme.TEXT_DIM, 0.7))
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend_row.add_child(tip)

	# ---------------- Полотно
	_canvas = HudTechCanvas.new()
	_canvas.setup(session, data, 1)
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.custom_minimum_size = Vector2(0, 260)
	_canvas.tech_clicked.connect(_on_tech_clicked)
	_canvas.zoom_changed.connect(_on_zoom_changed)
	col.add_child(_canvas)

	# ---------------- Нижняя строка: подсказка/сообщение и масштаб
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	col.add_child(foot)
	_notice_label = UiTheme.label(DEFAULT_HINT, 11, UiTheme.TEXT_DIM)
	_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice_label.clip_text = true
	_notice_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_notice_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice_label.tooltip_text = DEFAULT_HINT
	foot.add_child(_notice_label)

	var minus_btn: Button = Button.new()
	minus_btn.text = "−"
	minus_btn.tooltip_text = "Уменьшить масштаб"
	minus_btn.custom_minimum_size = Vector2(30, 28)
	HudFx.outline_button(minus_btn, 14)
	HudFx.wire_button(minus_btn)
	minus_btn.pressed.connect(func() -> void: _canvas.zoom_by(1.0 / 1.15))
	foot.add_child(minus_btn)

	_zoom_label = UiTheme.label("100%", 11, HudFx.C_MINT)
	_zoom_label.custom_minimum_size = Vector2(42, 0)
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(_zoom_label)

	var plus_btn: Button = Button.new()
	plus_btn.text = "+"
	plus_btn.tooltip_text = "Увеличить масштаб"
	plus_btn.custom_minimum_size = Vector2(30, 28)
	HudFx.outline_button(plus_btn, 14)
	HudFx.wire_button(plus_btn)
	plus_btn.pressed.connect(func() -> void: _canvas.zoom_by(1.15))
	foot.add_child(plus_btn)

	var reset_btn: Button = Button.new()
	reset_btn.text = "Сброс"
	reset_btn.tooltip_text = "Показать всё древо целиком"
	reset_btn.custom_minimum_size = Vector2(62, 28)
	HudFx.outline_button(reset_btn, 11)
	HudFx.wire_button(reset_btn)
	reset_btn.pressed.connect(func() -> void: _canvas.reset_view())
	foot.add_child(reset_btn)


func is_open() -> bool:
	return visible


func open() -> void:
	if session == null or data == null:
		return
	visible = true
	_canvas.clear_selection()
	_canvas.prepare_open()
	_set_notice(DEFAULT_HINT, 0)
	refresh(session.world)
	_canvas.call_deferred("reset_view")
	_update_zoom_label()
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


func refresh(world: WorldState = null) -> void:
	if not visible or world == null:
		return
	if world.has_method("get_research_queue"):
		var q: Array = world.call("get_research_queue", 1) as Array
		_stock_label.text = "Очередь исследований: %d" % q.size()
	else:
		_stock_label.text = "Очередь исследований: %d" % (1 if world.active_research(1) != "" else 0)
	_canvas.refresh(world)


func _on_zoom_changed(_zoom: float) -> void:
	_update_zoom_label()


func _update_zoom_label() -> void:
	if _zoom_label != null and _canvas != null:
		_zoom_label.text = "%d%%" % roundi(float(_canvas.get_zoom()) * 100.0)


## Уровень сообщения: 0 — подсказка, 1 — успех, 2 — предупреждение.
func _set_notice(text: String, kind: int) -> void:
	if _notice_label == null:
		return
	_notice_label.text = text
	_notice_label.tooltip_text = text
	if kind == 1:
		_notice_label.add_theme_color_override("font_color", HudFx.C_MINT)
	elif kind == 2:
		_notice_label.add_theme_color_override("font_color", UiTheme.WARN)
	else:
		_notice_label.add_theme_color_override("font_color", UiTheme.TEXT_DIM)


func _on_tech_clicked(tid: String) -> void:
	if tid == "" or session == null or data == null:
		_set_notice(DEFAULT_HINT, 0)
		return
	var world: WorldState = session.world
	var entry: Dictionary = data.tech_entry(tid)
	if entry.is_empty():
		return
	var title: String = String(entry.get("title", tid))
	if world.has_tech(tid, 1):
		_set_notice("«%s» уже изучено." % title, 1)
		return
	var queued: bool = false
	if world.has_method("is_tech_queued"):
		queued = bool(world.call("is_tech_queued", 1, tid))
	elif world.has_method("get_research_queue"):
		queued = (world.call("get_research_queue", 1) as Array).has(tid)
	else:
		queued = world.active_research(1) == tid
	if queued:
		_set_notice("«%s» уже в очереди исследований." % title, 1)
		return
	var missing: PackedStringArray = PackedStringArray()
	for req: Variant in (entry.get("requires", []) as Array):
		if not world.has_tech(String(req), 1):
			missing.append(String(data.tech_entry(String(req)).get("title", String(req))))
	if not missing.is_empty():
		_set_notice("«%s» заблокировано: сначала изучите «%s»." % [title, ", ".join(missing)], 2)
		return
	var active_before: String = world.active_research(1)
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	# Очков исследований больше нет: проверяем и списываем только материалы (кроме
	# возможного устаревшего ключа research — его не показываем и не требуем).
	var cost_keys: Array = cost.keys()
	cost_keys.sort()
	for key: Variant in cost_keys:
		var rid: String = String(key)
		if rid == "research":
			continue
		var need: float = float(cost[key])
		var have: float = world.player_stock_of(1, rid)
		if have + 1e-6 < need:
			var res_title: String = String(data.resource_entry(rid).get("title", rid)).to_lower()
			_set_notice("Не хватает ресурса: %s (нужно %s, есть %.1f)." % [res_title, _num_text(need), have], 2)
			return
	session.commands.enqueue(Command.make_start_research(1, tid))
	if active_before == "":
		_set_notice("Исследование начато: «%s». Материалы списаны со склада." % title, 1)
	else:
		_set_notice("«%s» добавлено в очередь исследований." % title, 1)


func _num_text(v: float) -> String:
	if absf(v - roundf(v)) < 0.001:
		return str(roundi(v))
	return "%.1f" % v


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
