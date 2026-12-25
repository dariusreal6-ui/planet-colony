class_name GameScreen
extends Control
## Минимальный игровой экран (этап 3, «визуал-заглушка»):
## рисует сетку клеток текущего сектора по WorldState (цвет рельефа из terrain.json,
## ресурсы, юниты, колонии) и HUD (тик, скорость, ресурсы планеты).
## Только читает состояние и отправляет команды через CommandProcessor.enqueue().

signal menu_requested

const CELL_SIZE: int = 30
const HUD_HEIGHT: int = 54

var session: GameSession = null
var data: GameData = null
var sector_id: int = 0

var _grid: Control = null
var _hud: PanelContainer = null
var _hud_label: Label = null
var _sector_label: Label = null
var _hint: Label = null
## Панель времени (как в HOI): ◀ пауза/плей ▶ и кнопки x1 / x2 / x4.
var _time_panel: HBoxContainer = null
var _btn_slower: TimeIconButton = null
var _btn_pause: TimeIconButton = null
var _btn_faster: TimeIconButton = null
var _speed_buttons: Dictionary = {}  # скорость -> Button
var _selected: Vector2i = Vector2i(-1, -1)
var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _drag_now: Vector2 = Vector2.ZERO
var _terrain_colors: Dictionary = {}
var _resource_colors: Dictionary = {}


func setup(p_session: GameSession) -> void:
	session = p_session
	data = session.data
	sector_id = session.world.planet.capital_sector_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if session == null:
		return
	_cache_colors()

	_grid = Control.new()
	_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grid.mouse_filter = Control.MOUSE_FILTER_STOP
	_grid.draw.connect(_draw_grid)
	_grid.gui_input.connect(_on_grid_input)
	add_child(_grid)

	# --- HUD сверху ---
	_hud = PanelContainer.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_hud.custom_minimum_size = Vector2(0, HUD_HEIGHT)
	add_child(_hud)

	var hud_row: HBoxContainer = HBoxContainer.new()
	hud_row.add_theme_constant_override("separation", 18)
	_hud.add_child(hud_row)

	_sector_label = UiTheme.label("", 18, UiTheme.ACCENT)
	hud_row.add_child(_sector_label)

	_hud_label = UiTheme.label("", 16, UiTheme.TEXT)
	_hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_row.add_child(_hud_label)

	# --- Панель времени (как в HOI): ◀ пауза/плей ▶ и кнопки x1 / x2 / x4 ---
	hud_row.add_child(_build_time_panel())

	var back_btn: Button = UiTheme.button("В меню", 36)
	back_btn.custom_minimum_size = Vector2(120, 36)
	back_btn.pressed.connect(func() -> void: menu_requested.emit())
	hud_row.add_child(back_btn)

	_hint = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.position.y = -28
	add_child(_hint)
	_update_hud()


func _cache_colors() -> void:
	_terrain_colors.clear()
	for tid: Variant in data.terrain.keys():
		var entry: Dictionary = data.terrain_entry(String(tid))
		_terrain_colors[String(tid)] = Color(String(entry.get("color", "#808080")))
	_resource_colors.clear()
	for rid: Variant in data.resources.keys():
		var entry: Dictionary = data.resource_entry(String(rid))
		_resource_colors[String(rid)] = Color(String(entry.get("color", "#ffffff")))


func _process(delta: float) -> void:
	if session == null:
		return
	session.update(delta)
	_update_hud()
	if _grid != null:
		_grid.queue_redraw()


func _update_hud() -> void:
	if _hud_label == null or session == null:
		return
	var w: WorldState = session.world
	var clock: GameClock = session.clock
	var speed_text: String = "ПАУЗА" if clock.paused else "x%.1f" % clock.speed
	_hud_label.text = "tick %d   •   %s   •   дерево %.0f   железо %.0f   металлы %.0f" % [
		w.tick, speed_text,
		w.planet.total_resource("wood"), w.planet.total_resource("iron"), w.planet.total_resource("metal")]
	var sector: Sector = w.get_sector(sector_id)
	if sector != null:
		_sector_label.text = "Сектор %d/%d%s  •  %s" % [
			sector.id + 1, w.planet.sectors.size(),
			"  ★ столица" if sector.is_capital else "",
			data.biome_entry(sector.biome).get("title", sector.biome)]
	if _hint != null:
		_hint.text = "ЛКМ — выбрать клетку   •   [Tab] / [F1..F6] — сектор   •   [Space] пауза   •   [−] / [=] скорость   •   [Esc] в меню"
	_hud.queue_redraw()
	if _hud_label != null:
		_hud_label.queue_redraw()
	_refresh_time_panel()


# ---------------------------------------------------------------- Панель времени (как в HOI)

## Собрать панель: [◀] [пауза/плей] [▶]  x1  x2  x4
func _build_time_panel() -> Control:
	_time_panel = HBoxContainer.new()
	_time_panel.add_theme_constant_override("separation", 4)
	_time_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_btn_slower = _make_icon_button("left", "Медленнее (−)")
	_btn_slower.pressed.connect(_on_time_slower)
	_time_panel.add_child(_btn_slower)

	_btn_pause = _make_icon_button("pause", "Пауза [Space]")
	_btn_pause.pressed.connect(_on_time_pause)
	_time_panel.add_child(_btn_pause)

	_btn_faster = _make_icon_button("right", "Быстрее (=)")
	_btn_faster.pressed.connect(_on_time_faster)
	_time_panel.add_child(_btn_faster)

	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(6, 0)
	_time_panel.add_child(gap)

	for step: Variant in GameClock.SPEED_STEPS:
		var sp: float = float(step)
		var b: Button = Button.new()
		b.text = "x%d" % int(sp)
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(40, 32)
		b.tooltip_text = "Скорость x%d" % int(sp)
		b.pressed.connect(func() -> void: _on_time_speed(sp))
		_time_panel.add_child(b)
		_speed_buttons[sp] = b

	return _time_panel


func _make_icon_button(kind: String, tooltip: String) -> TimeIconButton:
	var b: TimeIconButton = TimeIconButton.new()
	b.kind = kind
	b.tooltip_text = tooltip
	return b


## Обновить вид панели по текущим часам мира.
func _refresh_time_panel() -> void:
	if _time_panel == null or session == null:
		return
	var clock: GameClock = session.clock
	_btn_pause.set_kind("play" if clock.paused else "pause")
	_btn_pause.tooltip_text = "Продолжить [Space]" if clock.paused else "Пауза [Space]"
	_btn_pause.queue_redraw()
	for step: Variant in _speed_buttons.keys():
		var sp: float = float(step)
		var b: Button = _speed_buttons[sp] as Button
		if b == null:
			continue
		b.set_pressed_no_signal(not clock.paused and is_equal_approx(clock.speed, sp))


func _on_time_pause() -> void:
	if session == null:
		return
	session.command_toggle_pause(1)


func _on_time_faster() -> void:
	if session == null:
		return
	session.command_speed_up(1)


func _on_time_slower() -> void:
	if session == null:
		return
	session.command_speed_down(1)


func _on_time_speed(speed: float) -> void:
	if session == null:
		return
	session.command_set_speed(1, speed)


func _sector_origin() -> Vector2:
	if _grid == null:
		return Vector2.ZERO
	return Vector2(_grid.size.x * 0.5, _grid.size.y * 0.5 + HUD_HEIGHT * 0.5)


func _cell_center(sector: Sector, cell: Vector2i) -> Vector2:
	var size_now: Vector2 = Vector2(sector.width * CELL_SIZE, sector.height * CELL_SIZE)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	return origin + Vector2(cell.x, cell.y) * CELL_SIZE + Vector2(CELL_SIZE, CELL_SIZE) * 0.5


func _draw_grid() -> void:
	if session == null or _grid == null:
		return
	_grid.draw_rect(Rect2(Vector2.ZERO, _grid.size), Color("#080c16"))
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return

	var size_now: Vector2 = Vector2(sector.width * CELL_SIZE, sector.height * CELL_SIZE)
	var origin: Vector2 = _sector_origin() - size_now * 0.5

	for y: int in range(sector.height):
		for x: int in range(sector.width):
			var c: SectorCell = sector.cell_at(x, y)
			if c == null:
				continue
			var rect: Rect2 = Rect2(origin + Vector2(x, y) * CELL_SIZE, Vector2(CELL_SIZE, CELL_SIZE))
			var base: Color = _terrain_colors.get(c.terrain, Color("#556655"))
			# Небольшое затемнение по высоте: рельеф читается по ступеням.
			var shade: float = 1.0 - clampf(float(c.height), 0.0, 3.0) * 0.04
			_grid.draw_rect(rect, Color(base.r * shade, base.g * shade, base.b * shade))

			# Точка ресурса: кружок в центре клетки.
			if c.resource != "" and c.amount > 0.0:
				var col: Color = _resource_colors.get(c.resource, Color.WHITE)
				var r: float = CELL_SIZE * 0.16 + CELL_SIZE * 0.12 * clampf(c.amount / maxf(c.max_amount, 0.001), 0.0, 1.0)
				_grid.draw_circle(rect.get_center(), r, Color(col.r, col.g, col.b, 0.85))

			# Занятость: здание — квадрат, юнит — круг.
			if c.occupant_kind == "building":
				_grid.draw_rect(rect.grow(-CELL_SIZE * 0.22), Color(0.85, 0.8, 0.55, 0.95))
			elif c.occupant_kind == "unit":
				var unit: Unit = session.world.units.get(c.occupant_id, null) as Unit
				var color: Color = Color("#f5f5f5")
				if unit != null:
					color = data.faction_color("human") if unit.owner == 1 else Color("#e07a5f")
				_grid.draw_circle(rect.get_center(), CELL_SIZE * 0.3, color)

			_grid.draw_rect(rect, Color(0, 0, 0, 0.18), false, 1.0)

	# Колонии: обводка + подпись.
	for colony: Colony in session.world.colonies.values():
		if colony.sector_id != sector_id:
			continue
		var center: Vector2 = _cell_center(sector, colony.cell)
		var rr: Rect2 = Rect2(center - Vector2(CELL_SIZE, CELL_SIZE) * 0.5, Vector2(CELL_SIZE, CELL_SIZE))
		_grid.draw_rect(rr.grow(-2.0), Color("#ffd166"), false, 3.0)
		_grid.draw_string(ThemeDB.fallback_font, center + Vector2(-CELL_SIZE, -CELL_SIZE * 0.72),
			"колония (%d)" % colony.population, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#ffe8a3"))

	# Выделение клетки.
	if _selected.x >= 0:
		_grid.draw_rect(Rect2(origin + Vector2(_selected) * CELL_SIZE, Vector2(CELL_SIZE, CELL_SIZE)), Color.WHITE, false, 2.0)

	# Рамка выделения (если тащим мышью).
	if _dragging:
		var a: Vector2 = Vector2(minf(_drag_start.x, _drag_now.x), minf(_drag_start.y, _drag_now.y))
		var b: Vector2 = Vector2(maxf(_drag_start.x, _drag_now.x), maxf(_drag_start.y, _drag_now.y))
		_grid.draw_rect(Rect2(a, b - a), Color(UiTheme.ACCENT, 0.25), true)
		_grid.draw_rect(Rect2(a, b - a), UiTheme.ACCENT, false, 1.5)


func _screen_to_cell(pos: Vector2) -> Vector2i:
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return Vector2i(-1, -1)
	var size_now: Vector2 = Vector2(sector.width * CELL_SIZE, sector.height * CELL_SIZE)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	var local: Vector2 = pos - origin
	var cell: Vector2i = Vector2i(int(floor(local.x / CELL_SIZE)), int(floor(local.y / CELL_SIZE)))
	if cell.x < 0 or cell.y < 0 or cell.x >= sector.width or cell.y >= sector.height:
		return Vector2i(-1, -1)
	return cell


func _on_grid_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_selected = _screen_to_cell(mb.position)
			_dragging = false
			if _grid != null:
				_grid.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if session == null:
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE:
		menu_requested.emit()
	elif key.keycode == KEY_SPACE:
		# Пауза — через слой команд: темп общий для всех игроков.
		session.command_toggle_pause(1)
	elif key.keycode == KEY_EQUAL:
		session.command_speed_up(1)
	elif key.keycode == KEY_MINUS:
		session.command_speed_down(1)
	elif key.keycode == KEY_TAB:
		_cycle_sector(1)
	elif key.keycode >= KEY_F1 and key.keycode <= KEY_F6:
		var idx: int = key.keycode - KEY_F1
		if idx < session.world.planet.sectors.size():
			sector_id = idx
			_selected = Vector2i(-1, -1)
			_update_hud()


func _cycle_sector(step: int) -> void:
	var total: int = session.world.planet.sectors.size()
	if total <= 0:
		return
	sector_id = (sector_id + step + total) % total
	_selected = Vector2i(-1, -1)
	_update_hud()
