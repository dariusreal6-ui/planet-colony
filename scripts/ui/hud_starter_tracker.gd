extends PanelContainer
## Этап В: компактный трекер первых шагов в левом верхнем углу HUD.
## Показывает четыре шага старта одной строкой-абзацем и отмечает выполненные:
##   1. Поставьте бесплатный Склад [B]
##   2. Отправьте колонистов на Ягоды/Дерево
##   3. Назначьте носильщиков на Склад
##   4. Постройте Ферму
## Только чтение WorldState; клик открывает меню строительства [B].

signal build_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")

const STEPS: Array[String] = [
	"Поставьте бесплатный Склад [B]",
	"Отправьте колонистов на Ягоды/Дерево",
	"Назначьте носильщиков на Склад",
	"Постройте Ферму",
]

var session: GameSession = null
var data: GameData = null
var _title: Label = null
var _body: Label = null
var _done: Array[bool] = [false, false, false, false]
var _sig: String = ""
var _all_done: bool = false


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Первые шаги колонии. Клик — открыть строительство [B]"
	add_theme_stylebox_override("panel", HudFx.panel_style(HudFx.C_PANEL, HudFx.C_BORDER, 11, 10, 6, 7))
	gui_input.connect(_on_gui_input)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)
	_title = UiTheme.label("ПЕРВЫЕ ШАГИ", 10, HudFx.C_MINT_DIM)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_title)
	_body = UiTheme.label("", 11, HudFx.C_TEXT)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(306, 0)
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_body)
	_refresh_text()


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			build_requested.emit()


func _refresh_text() -> void:
	var parts: PackedStringArray = PackedStringArray()
	for i: int in range(STEPS.size()):
		var mark: String = "✓" if _done[i] else str(i + 1)
		parts.append("%s. %s" % [mark, STEPS[i]])
	_body.text = " → ".join(parts)
	_title.text = "ПЕРВЫЕ ШАГИ ✓" if _all_done else "ПЕРВЫЕ ШАГИ"
	_body.add_theme_color_override("font_color", HudFx.C_MINT_DIM if _all_done else HudFx.C_TEXT)
	_body.modulate = Color(1, 1, 1, 0.7) if _all_done else Color(1, 1, 1, 1)


## Состояние шагов по миру: [склад, сбор ягод/дерева, носильщики, ферма].
func compute_steps(world: WorldState) -> Array[bool]:
	var out: Array[bool] = [false, false, false, false]
	if world == null:
		return out
	var has_warehouse: bool = false
	var has_farm: bool = false
	var own_colonies: Dictionary = {}
	for c: Colony in world.colonies_of(1):
		if c != null:
			own_colonies[c.id] = true
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null or not own_colonies.has(b.colony_id):
			continue
		if b.type_id == "warehouse":
			has_warehouse = true
		elif b.type_id == "farm":
			has_farm = true
	for key2: Variant in world.units.keys():
		var u: Unit = world.units[key2] as Unit
		if u == null or u.owner != 1 or not u.is_colonist() or u.is_dead():
			continue
		if u.priority_of("foraging") > 0 or u.order_kind == Unit.ORDER_GATHER:
			out[1] = true
		if u.priority_of("haul") > 0:
			out[2] = true
	out[0] = has_warehouse
	out[3] = has_farm
	return out


func refresh(world: WorldState) -> void:
	if world == null:
		return
	var now: Array[bool] = compute_steps(world)
	var sig: String = str(now)
	if sig == _sig:
		return
	_sig = sig
	_done = now
	_all_done = true
	for v: bool in _done:
		if not v:
			_all_done = false
			break
	_refresh_text()


func steps_done() -> int:
	var n: int = 0
	for v: bool in _done:
		if v:
			n += 1
	return n
