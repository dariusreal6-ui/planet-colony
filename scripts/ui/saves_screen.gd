extends Control
## Экран «Загрузить игру» (v14): список сохранений SaveSystem.list_saves():
## имя, seed, карта/сектора, тик/дата, колонисты, время сохранения; кнопки
## «Загрузить», «Удалить» (подтверждение вторым кликом), «Назад»; пустое состояние.
## Только чтение списка + сигналы; загрузку/удаление применяет main.gd/SaveSystem.

signal load_requested(save_name: String)
signal back_pressed

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const SAVE_PATH: String = "res://scripts/core/save_system.gd"

var data: GameData = null
var _save_script: GDScript = null
var _list_box: VBoxContainer = null
var _empty_box: VBoxContainer = null
var _count_label: Label = null
var _notice: Label = null
var _scroll: ScrollContainer = null
var _rows: Dictionary = {}
var _delete_armed: String = ""
var _delete_until: int = 0
var _confirm_btn: Button = null


func setup(p_data: GameData) -> void:
	data = p_data
	_save_script = load(SAVE_PATH) as GDScript if ResourceLoader.exists(SAVE_PATH) else null
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	refresh()


func _build() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	var tcol: VBoxContainer = VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.add_theme_constant_override("separation", 2)
	head.add_child(tcol)
	var title: Label = UiTheme.label("ЗАГРУЗИТЬ ИГРУ", 26, Color("#eaf6f1"))
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_x", 1)
	title.add_theme_constant_override("shadow_offset_y", 2)
	var df: Font = UiTheme.display_font()
	if df != null:
		title.add_theme_font_override("font", df)
	tcol.add_child(title)
	var sub: Label = UiTheme.label("Сохранения колонии на этом компьютере. Новая игра сохраняется автоматически под выбранным именем.", 13, Color("#d6e6e0"))
	sub.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	sub.add_theme_constant_override("shadow_offset_x", 1)
	sub.add_theme_constant_override("shadow_offset_y", 1)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tcol.add_child(sub)
	_count_label = UiTheme.label("", 12, HudFx.C_MINT)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_count_label)
	var back: Button = _btn("← Назад в меню", 176.0, false)
	back.pressed.connect(func() -> void: back_pressed.emit())
	head.add_child(back)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.028, 0.06, 0.078, 0.94), Color(0.545, 0.863, 0.796, 0.28), 16, 14, 12, 14))
	root.add_child(panel)
	var holder: Control = Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(holder)

	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	holder.add_child(_scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 7)
	_scroll.add_child(_list_box)

	_empty_box = VBoxContainer.new()
	_empty_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_box.add_theme_constant_override("separation", 8)
	_empty_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_empty_box)
	var etitle: Label = UiTheme.label("Сохранений пока нет", 22, HudFx.C_TEXT)
	etitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_box.add_child(etitle)
	var ehint: Label = UiTheme.label("Начните новую игру — она автоматически сохранится под выбранным именем.\nСюда же попадут сохранения из локальной синхронизации.", 13, HudFx.C_DIM)
	ehint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ehint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_box.add_child(ehint)

	_notice = UiTheme.label("", 12, HudFx.C_DIM)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size = Vector2(0, 18)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notice)
	var hint: Label = UiTheme.label("ЛКМ — выбрать сохранение · «Удалить» требует второго клика-подтверждения · Esc — назад", 11, Color("#cfe0da"))
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(hint)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and int((event as InputEventKey).keycode) == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_pressed.emit()


func refresh() -> void:
	if _list_box == null:
		return
	for ch: Node in _list_box.get_children():
		_list_box.remove_child(ch)
		ch.queue_free()
	_rows.clear()
	_delete_armed = ""
	_confirm_btn = null
	var saves: Array = []
	if _save_script != null:
		var res: Variant = _save_script.call("list_saves")
		if res is Array:
			saves = res as Array
	_list_box.visible = not saves.is_empty()
	_empty_box.visible = saves.is_empty()
	_scroll.visible = not saves.is_empty()
	_count_label.text = "Сохранений: %d" % saves.size()
	if saves.is_empty():
		_notice.text = ""
		return
	_notice.text = "Выберите сохранение и нажмите «Загрузить». Карта, колонисты, постройки и очередь исследований восстановятся из файла."
	for s0: Variant in saves:
		if s0 is Dictionary:
			_add_row(s0 as Dictionary)
	_scroll.scroll_vertical = 0


func show_error(text_value: String) -> void:
	if _notice == null:
		return
	_notice.text = text_value
	_notice.add_theme_color_override("font_color", UiTheme.WARN)


func _add_row(s: Dictionary) -> void:
	var name_text: String = String(s.get("name", s.get("save_name", "—")))
	var row: PanelContainer = PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 78)
	row.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#0d1c25"), Color(1, 1, 1, 0.08), 11, 12, 7, 8))
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_list_box.add_child(row)
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	row.add_child(hb)
	var ic: Control = _SaveBadge.new()
	ic.custom_minimum_size = Vector2(40, 44)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(ic)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	hb.add_child(info)
	var trow: HBoxContainer = HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	info.add_child(trow)
	var nm: Label = UiTheme.label(name_text, 16, HudFx.C_TEXT)
	nm.clip_text = true
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(nm)
	var players: int = int(s.get("colonists", 0))
	if players <= 0:
		var meta: Dictionary = s.get("meta", {}) as Dictionary
		var cols: Variant = meta.get("colonists", null)
		if cols is Array:
			players = (cols as Array).size()
	var line1: String = "Seed %s · Карта: %s · Сохранено: %s" % [str(s.get("seed", "—")), str(s.get("map_size", "%s секторов" % str(s.get("sector_count", "—")))), str(s.get("saved_at_text", s.get("date", "—")))]
	var tick_text: String = "Тик %s" % str(s.get("tick", "—"))
	var line2: String = "Колонисты: %d · %s" % [players, tick_text]
	if s.has("playtime_seconds"):
		var sec: int = int(s.get("playtime_seconds", 0))
		if sec > 0:
			line2 += " · в игре %d мин" % maxi(1, roundi(float(sec) / 60.0))
	var l1: Label = UiTheme.label(line1, 12, Color("#c6d6d1"))
	l1.clip_text = true
	info.add_child(l1)
	var l2: Label = UiTheme.label(line2, 11, HudFx.C_DIM)
	l2.clip_text = true
	info.add_child(l2)
	var load_btn: Button = _btn("Загрузить", 112.0, true)
	load_btn.tooltip_text = "Загрузить сохранение «%s» и продолжить игру" % name_text
	load_btn.pressed.connect(func() -> void: load_requested.emit(name_text))
	hb.add_child(load_btn)
	var del_btn: Button = _btn("Удалить", 96.0, false)
	del_btn.tooltip_text = "Удалить сохранение (потребуется подтверждение)"
	del_btn.pressed.connect(_on_delete_pressed.bind(name_text))
	hb.add_child(del_btn)
	_rows[name_text] = {"row": row, "load": load_btn, "delete": del_btn}


func _on_delete_pressed(save_name: String) -> void:
	var now: int = Time.get_ticks_msec()
	if _delete_armed != save_name or now > _delete_until:
		if _confirm_btn != null and _rows.has(_delete_armed):
			var old: Button = (_rows[_delete_armed] as Dictionary).get("delete") as Button
			if old != null:
				old.text = "Удалить"
		_delete_armed = save_name
		_delete_until = now + 3000
		var b: Button = (_rows[save_name] as Dictionary).get("delete") as Button
		if b != null:
			b.text = "Точно удалить?"
		_confirm_btn = b
		_notice.text = "Нажмите «Точно удалить?» ещё раз в течение 3 секунд, чтобы удалить «%s»." % save_name
		_notice.add_theme_color_override("font_color", Color("#f0c27a"))
		return
	# Второй клик — удаляем.
	var ok: bool = false
	if _save_script != null:
		ok = bool(_save_script.call("delete_save", save_name))
	_notice.add_theme_color_override("font_color", HudFx.C_MINT if ok else UiTheme.WARN)
	_notice.text = ("Сохранение «%s» удалено." % save_name) if ok else ("Не удалось удалить сохранение «%s»." % save_name)
	_delete_armed = ""
	_confirm_btn = null
	refresh()
	if ok:
		_notice.text = "Сохранение «%s» удалено." % save_name
		_notice.add_theme_color_override("font_color", HudFx.C_MINT)


func _btn(text_value: String, width: float, accent: bool) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 34)
	b.add_theme_font_size_override("font_size", 13)
	b.tooltip_text = text_value
	if accent:
		HudFx.accent_button(b, 13)
	else:
		HudFx.outline_button(b, 13)
	HudFx.wire_button(b)
	return b


## Маленькая иконка дискеты/свитка для строки сохранения (рисуется кодом).
class _SaveBadge:
	extends Control
	func _draw() -> void:
		var c: Vector2 = size * 0.5
		draw_circle(c, 20.0, Color(0.08, 0.17, 0.2, 0.95))
		draw_arc(c, 20.0, 0.0, TAU, 28, Color(0.545, 0.863, 0.796, 0.35), 1.4, true)
		var r: Rect2 = Rect2(c + Vector2(-10, -10), Vector2(20, 20))
		draw_rect(r, Color("#cfe0da"))
		draw_rect(Rect2(r.position + Vector2(3, 2), Vector2(9, 6)), Color("#34505c"))
		draw_rect(Rect2(r.position + Vector2(11, 2), Vector2(5, 6)), Color("#8bdbca"))
		draw_rect(Rect2(r.position + Vector2(4, 12), Vector2(12, 6)), Color("#f4fbf8"))
		draw_line(r.position + Vector2(5, 15), r.position + Vector2(14, 15), Color("#5d7b85"), 1.2)
