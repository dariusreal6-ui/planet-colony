extends VBoxContainer
## Этап В: кликабельные уведомления над HUD (под верхней панелью, по центру):
## «Колонист голоден», «Нет еды», «Нет материалов», «Атака».
## Каждая плашка — кнопка: клик центрирует камеру на событии (и выбирает
## колониста/здание). Список обновляется GameScreen 10 раз в секунду, перестройка
## только при изменении набора событий. Только чтение WorldState.

signal alert_clicked(kind: String, cell: Vector2i, unit_id: int)

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null
var _sig: String = ""
var _rows: Array[Button] = []
var _alerts: Array[Dictionary] = []


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)
	alignment = BoxContainer.ALIGNMENT_BEGIN


func _add_alert(out: Array[Dictionary], kind: String, text_value: String, cell: Vector2i, unit_id: int) -> void:
	for a: Dictionary in out:
		if String(a.get("kind", "")) == kind and a.get("cell") == cell and int(a.get("unit_id", 0)) == unit_id:
			return
	out.append({"kind": kind, "text": text_value, "cell": cell, "unit_id": unit_id})


func _collect(world: WorldState, sector_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if world == null or data == null:
		return out
	var thr: float = float(data.needs_cfg("satiety").get("hunger_threshold", 0.6))
	var hunger_shown: bool = false
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.owner != 1 or u.is_dead() or not u.is_colonist():
			continue
		if u.in_combat or u.order_kind == Unit.ORDER_ATTACK or u.order_kind == Unit.ORDER_ATTACK_MOVE:
			_add_alert(out, "attack", "Атака: %s" % (u.name if u.name != "" else "колонист"), u.cell, u.id)
		if u.satiety < thr and not hunger_shown:
			hunger_shown = true
			_add_alert(out, "hunger", "Колонист голоден: %s" % (u.name if u.name != "" else "колонист"), u.cell, u.id)
	# Нет еды на складе своей колонии в текущем секторе.
	var own_colony: Colony = null
	for c: Colony in world.colonies_of(1):
		if c != null and c.sector_id == sector_id:
			own_colony = c
			break
	if own_colony != null and own_colony.stock_of("food") <= 0.5:
		_add_alert(out, "food", "Нет еды", own_colony.cell, 0)
	# Нет материалов: производство/стройка простаивает из-за нехватки входов.
	var mat_shown: bool = false
	var bkeys: Array = world.buildings.keys()
	bkeys.sort()
	for key2: Variant in bkeys:
		var b: Building = world.buildings[key2] as Building
		if b == null or b.sector_id != sector_id:
			continue
		if b.complete and b.idle_reason == "no input":
			_add_alert(out, "materials", "Нет материалов: «%s»" % String(data.building_entry(b.type_id).get("title", b.type_id)), b.cell, 0)
			mat_shown = true
		elif not b.complete and b.work_required > 0.0 and b.work_done <= 0.0:
			_add_alert(out, "materials", "Нет материалов: стройка «%s»" % String(data.building_entry(b.type_id).get("title", b.type_id)), b.cell, 0)
			mat_shown = true
		if mat_shown:
			break
	return out


## Вызывается GameScreen._update_hud 10 Гц: kind/cell/unit_id → подписи и клики.
func refresh(world: WorldState, sector_id: int) -> void:
	var now: Array[Dictionary] = _collect(world, sector_id)
	var parts: PackedStringArray = PackedStringArray()
	for a: Dictionary in now:
		parts.append("%s|%s|%d|%s" % [String(a["kind"]), str(a["cell"]), int(a["unit_id"]), String(a["text"])])
	var sig: String = "||".join(parts)
	if sig == _sig:
		return
	_sig = sig
	_alerts = now
	for ch: Node in get_children():
		remove_child(ch)
		ch.queue_free()
	_rows.clear()
	for a2: Dictionary in _alerts:
		var b: Button = Button.new()
		b.text = String(a2["text"])
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(0, 28)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		var warn: bool = String(a2["kind"]) == "attack" or String(a2["kind"]) == "food"
		b.add_theme_color_override("font_color", Color("#f4dcc4") if not warn else Color("#ffd0b8"))
		b.add_theme_stylebox_override("normal", HudFx.panel_style(Color(0.10, 0.07, 0.05, 0.94), Color("#c46a4a") if warn else HudFx.C_GOLD, 8, 12, 5, 6))
		b.add_theme_stylebox_override("hover", HudFx.panel_style(Color(0.17, 0.12, 0.08, 0.98), Color("#e0b15a"), 8, 12, 5, 6))
		b.add_theme_stylebox_override("pressed", HudFx.panel_style(Color(0.24, 0.16, 0.10, 1.0), Color("#e0b15a"), 8, 12, 5, 6))
		b.tooltip_text = "Нажмите, чтобы перейти к событию"
		var kind: String = String(a2["kind"])
		var cell: Vector2i = a2["cell"] as Vector2i
		var uid: int = int(a2["unit_id"])
		b.pressed.connect(func() -> void: alert_clicked.emit(kind, cell, uid))
		add_child(b)
		_rows.append(b)
	visible = not _alerts.is_empty()


func alerts() -> Array[Dictionary]:
	return _alerts
