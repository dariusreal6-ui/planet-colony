class_name GameScreen
extends Control
## Игровой экран (этап 4): сетка клеток сектора по WorldState, HUD с панелью времени
## (как в HOI), выделение юнитов (рамкой и кликом), контрольные группы (Ctrl/Shift+1..9),
## закладки камеры (Ctrl+F2..F8), сетка приказов по иконкам (Q W E R / A S D F / Z X C V)
## и схема управления: A+ЛКМ (атака-марш), S (стоп), H (держать), P (патруль), M (движение),
## Shift+действие (очередь приказов), Ctrl+ЛКМ / двойной клик (все юниты того же типа),
## Tab (подгруппы), F1 / «.» / «,» (свободный рабочий), F2..F8 (закладки камеры).
## Только читает состояние и отправляет команды через CommandProcessor.enqueue().

signal menu_requested

const CELL_SIZE: int = 30
const HUD_HEIGHT: int = 54
const ZOOM_MIN: float = 0.65
const ZOOM_MAX: float = 2.2
const ZOOM_STEP: float = 1.15
const CAMERA_SPEED: float = 420.0
const DRAG_THRESHOLD: float = 6.0
const DOUBLE_CLICK_SEC: float = 0.4
## Местный игрок: id фракции в мире (этап 3: один локальный игрок).
const LOCAL_PLAYER: int = 1

## Сетка приказов: слева направо, сверху вниз — клавиши левой части клавиатуры
## зеркально повторяют расположение иконок (этап 4, Grid Layout).
## id — внутренний код действия, hotkey — буква-подсказка, icon — имя файла в assets/icons.
const COMMAND_GRID: Array[Dictionary] = [
	{"id": "gather", "hotkey": "Q", "icon": "icon_mining", "title": "Добыча (колонист)"},
	{"id": "move", "hotkey": "W", "icon": "icon_pickup", "title": "Движение [M] — идти без боя"},
	{"id": "hold", "hotkey": "E", "icon": "icon_check", "title": "Держать позицию [H]"},
	{"id": "patrol", "hotkey": "R", "icon": "icon_patrol", "title": "Патруль [P]"},
	{"id": "attack_move", "hotkey": "A", "icon": "icon_attack", "title": "Атака-марш [A] + ЛКМ"},
	{"id": "stop", "hotkey": "S", "icon": "icon_close", "title": "Стоп [S]"},
	{"id": "build_house", "hotkey": "D", "icon": "icon_skill_crafting", "title": "Построить дом"},
	{"id": "build_farm", "hotkey": "F", "icon": "icon_skill_farming", "title": "Построить ферму"},
	{"id": "idle_worker", "hotkey": "Z", "icon": "icon_stats", "title": "Свободный рабочий [F1 / . / ,]"},
	{"id": "same_type", "hotkey": "X", "icon": "icon_skill_intellect", "title": "Все юниты того же типа на экране"},
	{"id": "center", "hotkey": "C", "icon": "icon_skill_communication", "title": "Камера к выделению"},
	{"id": "found_colony", "hotkey": "V", "icon": "icon_skill_construction", "title": "Основать колонию"},
]

var session: GameSession = null
var data: GameData = null
var sector_id: int = 0
## Фракция локального игрока (для набора иконок): human / dwarf / orc.
var faction_id: String = "human"

## Модель управления: выделение, группы, закладки камеры, подгруппы (Tab).
var selection: SelectionModel = SelectionModel.new()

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
var _press_pos: Vector2 = Vector2.ZERO
var _press_cell: Vector2i = Vector2i(-1, -1)
var _terrain_colors: Dictionary = {}
var _resource_colors: Dictionary = {}

## Камера: смещение и масштаб (этап 4 — закладки камеры F2..F8).
var _cam_pan: Vector2 = Vector2.ZERO
var _zoom: float = 1.0

## Сетка приказов в углу экрана.
var _card: PanelContainer = null
var _card_grid: GridContainer = null
var _card_buttons: Dictionary = {}  # id действия -> CommandSlotButton
var _info_label: Label = null
var _target_label: Label = null

## Режим выбора цели: "" | "attack_move" | "move" | "patrol" | "gather" | "build_house" | "build_farm" | "found_colony".
var _target_mode: String = ""
## Был ли Shift зажат при выборе режима цели (очередь приказов).
var _target_shift: bool = false

## Двойное нажатие: цифра группы и время (сек) для переноса камеры.
var _last_group_digit: int = 0
var _last_group_time: float = -100.0
var _last_click_time: float = -100.0
var _last_click_cell: Vector2i = Vector2i(-1, -1)
var _now: float = 0.0


func setup(p_session: GameSession, p_faction: String = "human") -> void:
	session = p_session
	data = session.data
	sector_id = session.world.planet.capital_sector_id
	faction_id = p_faction if p_faction != "" else "human"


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

	# --- Сетка приказов в углу экрана (иконки фракции + клавиши Q W E R / A S D F / Z X C V) ---
	add_child(_build_command_card())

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


# ---------------------------------------------------------------- Сетка приказов (иконки)

func _build_command_card() -> Control:
	_card = PanelContainer.new()
	_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_card.custom_minimum_size = Vector2(248, 0)
	_card.offset_left = -248.0
	_card.offset_top = -232.0
	_card.offset_right = -8.0
	_card.offset_bottom = -24.0
	_card.mouse_filter = Control.MOUSE_FILTER_STOP

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_card.add_child(col)

	_info_label = UiTheme.label("", 13, UiTheme.TEXT_DIM)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(216, 0)
	col.add_child(_info_label)

	_target_label = UiTheme.label("", 13, UiTheme.WARN)
	_target_label.custom_minimum_size = Vector2(216, 18)
	col.add_child(_target_label)

	_card_grid = GridContainer.new()
	_card_grid.columns = 4
	_card_grid.add_theme_constant_override("h_separation", 4)
	_card_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(_card_grid)

	for entry: Dictionary in COMMAND_GRID:
		var cmd_id: String = String(entry.get("id", ""))
		var b: CommandSlotButton = CommandSlotButton.new()
		b.command_id = cmd_id
		b.hotkey = String(entry.get("hotkey", ""))
		b.tooltip_text = String(entry.get("title", ""))
		b.icon = IconLibrary.texture(faction_id, String(entry.get("icon", "")))
		b.pressed.connect(func() -> void: _run_command(cmd_id))
		_card_grid.add_child(b)
		_card_buttons[cmd_id] = b

	return _card


func _set_target_mode(mode: String) -> void:
	_target_mode = mode
	if _target_label == null:
		return
	if mode == "":
		_target_label.text = ""
		return
	var titles: Dictionary = {
		"attack_move": "Атака-марш: укажите точку (ЛКМ), [Esc] — отмена",
		"move": "Движение: укажите точку (ЛКМ), [Esc] — отмена",
		"patrol": "Патруль: укажите вторую точку (ЛКМ), [Esc] — отмена",
		"gather": "Добыча: укажите клетку с ресурсом (ЛКМ)",
		"build_house": "Дом: укажите клетку стройки (ЛКМ)",
		"build_farm": "Ферма: укажите клетку стройки (ЛКМ)",
		"found_colony": "Колония: укажите клетку (ЛКМ)",
	}
	_target_label.text = String(titles.get(mode, ""))


# ---------------------------------------------------------------- Главный цикл кадра

func _process(delta: float) -> void:
	if session == null:
		return
	_now += delta
	session.update(delta)
	selection.prune(session.world.units)
	_pan_camera(delta)
	_update_hud()
	if _grid != null:
		_grid.queue_redraw()


func _pan_camera(delta: float) -> void:
	var dir: Vector2 = Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_UP):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_DOWN):
		dir.y -= 1.0
	if dir != Vector2.ZERO:
		_cam_pan += dir * CAMERA_SPEED * delta


# ---------------------------------------------------------------- HUD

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
		_hint.text = "ЛКМ — выбрать / рамкой — выделить   •   ПКМ — идти   •   [A]+ЛКМ атака-марш   •   [S] стоп   •   [H] держать   •   [P] патруль   •   [M] движение   •   [Ctrl/Shift+1..9] группы   •   [Shift+приказ] очередь   •   [F1] рабочий   •   [F2..F8] закладки   •   [Space] пауза   •   [−]/[=] скорость   •   [Esc] меню"
	_hud.queue_redraw()
	if _hud_label != null:
		_hud_label.queue_redraw()
	_refresh_time_panel()
	_refresh_card_info()


## Подпись в карточке приказов: сколько выбрано и кто именно.
func _refresh_card_info() -> void:
	if _info_label == null:
		return
	if selection.is_empty():
		_info_label.text = "Ничего не выбрано"
		return
	var titles: Array[String] = []
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u == null:
			continue
		var title: String = String(data.colonist_entry(u.type_id).get("title", "Юнит"))
		if not titles.has(title):
			titles.append(title)
	var sub: String = ""
	if selection.subgroup_count() > 1:
		sub = "  (%d/%d — Tab)" % [selection.subgroup_index() + 1, selection.subgroup_count()]
	_info_label.text = "Выбрано: %d — %s%s" % [selection.count(), ", ".join(titles), sub]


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


# ---------------------------------------------------------------- Камера и координаты

func _cell_px() -> float:
	return CELL_SIZE * _zoom


func _sector_origin() -> Vector2:
	if _grid == null:
		return Vector2.ZERO
	return Vector2(_grid.size.x * 0.5, _grid.size.y * 0.5 + HUD_HEIGHT * 0.5) + _cam_pan


func _cell_center(sector: Sector, cell: Vector2i) -> Vector2:
	var px: float = _cell_px()
	var size_now: Vector2 = Vector2(sector.width * px, sector.height * px)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	return origin + Vector2(cell.x, cell.y) * px + Vector2(px, px) * 0.5


func _unit_screen_pos(sector: Sector, u: Unit) -> Vector2:
	var px: float = _cell_px()
	var size_now: Vector2 = Vector2(sector.width * px, sector.height * px)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	var rp: Vector2 = u.render_pos if u.render_pos != Vector2.ZERO else Vector2(u.cell.x, u.cell.y)
	return origin + (rp + Vector2(0.5, 0.5)) * px


## Сохранить текущее положение камеры в слот (Ctrl + F-клавиша).
func _save_camera(slot: int) -> void:
	selection.save_bookmark(slot, sector_id, _cam_pan, _zoom)


## Прыгнуть к сохранённой закладке (F-клавиша без Ctrl).
func _jump_camera(slot: int) -> bool:
	if not selection.has_bookmark(slot):
		return false
	var bm: Dictionary = selection.bookmark(slot)
	sector_id = int(bm.get("sector", sector_id))
	_cam_pan = bm.get("pan", Vector2.ZERO) as Vector2
	_zoom = float(bm.get("zoom", 1.0))
	_selected = Vector2i(-1, -1)
	return true


## Перенести камеру к выделению (клавиша C).
func _center_on_selection() -> void:
	if selection.is_empty():
		return
	var u: Unit = session.world.units.get(selection.selected[0], null) as Unit
	if u == null:
		return
	sector_id = u.sector_id
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return
	# Сдвигаем камеру так, чтобы юнит оказался в центре сектора.
	var px: float = _cell_px()
	var size_now: Vector2 = Vector2(sector.width * px, sector.height * px)
	var center_cell: Vector2 = Vector2(sector.width, sector.height) * 0.5
	_cam_pan = (center_cell - (Vector2(u.cell.x, u.cell.y) + Vector2(0.5, 0.5))) * px


# ---------------------------------------------------------------- Отрисовка

func _draw_grid() -> void:
	if session == null or _grid == null:
		return
	_grid.draw_rect(Rect2(Vector2.ZERO, _grid.size), Color("#080c16"))
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return

	var px: float = _cell_px()
	var size_now: Vector2 = Vector2(sector.width * px, sector.height * px)
	var origin: Vector2 = _sector_origin() - size_now * 0.5

	for y: int in range(sector.height):
		for x: int in range(sector.width):
			var c: SectorCell = sector.cell_at(x, y)
			if c == null:
				continue
			var rect: Rect2 = Rect2(origin + Vector2(x, y) * px, Vector2(px, px))
			var base: Color = _terrain_colors.get(c.terrain, Color("#556655"))
			# Небольшое затемнение по высоте: рельеф читается по ступеням.
			var shade: float = 1.0 - clampf(float(c.height), 0.0, 3.0) * 0.04
			_grid.draw_rect(rect, Color(base.r * shade, base.g * shade, base.b * shade))

			# Точка ресурса: кружок в центре клетки.
			if c.resource != "" and c.amount > 0.0:
				var col: Color = _resource_colors.get(c.resource, Color.WHITE)
				var r: float = px * 0.16 + px * 0.12 * clampf(c.amount / maxf(c.max_amount, 0.001), 0.0, 1.0)
				_grid.draw_circle(rect.get_center(), r, Color(col.r, col.g, col.b, 0.85))

			# Занятость: здание — квадрат, юнит — круг.
			if c.occupant_kind == "building":
				_grid.draw_rect(rect.grow(-px * 0.22), Color(0.85, 0.8, 0.55, 0.95))

			_grid.draw_rect(rect, Color(0, 0, 0, 0.18), false, 1.0)

	# Юниты поверх клеток (с отрисовкой по render_pos и подсветкой выделения).
	for key: Variant in session.world.units.keys():
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.sector_id != sector_id:
			continue
		var pos: Vector2 = _unit_screen_pos(sector, u)
		var color: Color = data.faction_color("human") if u.owner == LOCAL_PLAYER else Color("#e07a5f")
		_grid.draw_circle(pos, px * 0.3, color)
		if selection.has_unit(u.id):
			_grid.draw_arc(pos, px * 0.42, 0.0, TAU, 20, Color("#ffffff"), 2.0)
		# Полоска здоровья (иконка ui_health_bar даёт цвет и форму).
		if u.max_hp > 0.0 and u.hp < u.max_hp:
			var w: float = px * 0.7
			var hp_rect: Rect2 = Rect2(pos + Vector2(-w * 0.5, -px * 0.55), Vector2(w, 3.0))
			_grid.draw_rect(hp_rect, Color(0, 0, 0, 0.6))
			_grid.draw_rect(Rect2(hp_rect.position, Vector2(w * clampf(u.hp / u.max_hp, 0.0, 1.0), 3.0)), Color("#d64545"))

	# Колонии: обводка + подпись.
	for colony: Colony in session.world.colonies.values():
		if colony.sector_id != sector_id:
			continue
		var center: Vector2 = _cell_center(sector, colony.cell)
		var rr: Rect2 = Rect2(center - Vector2(px, px) * 0.5, Vector2(px, px))
		_grid.draw_rect(rr.grow(-2.0), Color("#ffd166"), false, 3.0)
		_grid.draw_string(ThemeDB.fallback_font, center + Vector2(-px, -px * 0.72),
			"колония (%d)" % colony.population, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#ffe8a3"))

	# Выделение клетки.
	if _selected.x >= 0:
		_grid.draw_rect(Rect2(origin + Vector2(_selected) * px, Vector2(px, px)), Color.WHITE, false, 2.0)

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
	var px: float = _cell_px()
	var size_now: Vector2 = Vector2(sector.width * px, sector.height * px)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	var local: Vector2 = pos - origin
	var cell: Vector2i = Vector2i(int(floor(local.x / px)), int(floor(local.y / px)))
	if cell.x < 0 or cell.y < 0 or cell.x >= sector.width or cell.y >= sector.height:
		return Vector2i(-1, -1)
	return cell


## Юнит местного игрока в клетке (или null).
func _unit_at_cell(cell: Vector2i) -> Unit:
	if cell.x < 0:
		return null
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return null
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or c.occupant_kind != "unit":
		return null
	var u: Unit = session.world.units.get(c.occupant_id, null) as Unit
	if u == null or u.owner != LOCAL_PLAYER:
		return null
	return u


## Все юниты местного игрока этого сектора, попавшие в прямоугольник экрана.
func _units_in_rect(rect: Rect2) -> Array[int]:
	var out: Array[int] = []
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return out
	var ids: Array = session.world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != LOCAL_PLAYER or u.sector_id != sector_id:
			continue
		if rect.has_point(_unit_screen_pos(sector, u)):
			out.append(u.id)
	return out


## Все юниты того же типа, что type_id, видимые в этом секторе (Ctrl+ЛКМ / двойной клик).
func _units_of_type_on_screen(type_id: String) -> Array[int]:
	var out: Array[int] = []
	var ids: Array = session.world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != LOCAL_PLAYER or u.sector_id != sector_id:
			continue
		if u.type_id == type_id:
			out.append(u.id)
	return out


# ---------------------------------------------------------------- Ввод: мышь по сетке

func _on_grid_input(event: InputEvent) -> void:
	if session == null:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom = clampf(_zoom * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			_grid.queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom = clampf(_zoom / ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			_grid.queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_drag_start = mb.position
				_drag_now = mb.position
				_dragging = false
				_press_cell = _screen_to_cell(mb.position)
			else:
				_finish_left_press(mb.position, mb.shift_pressed, mb.ctrl_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_smart_right_click(_screen_to_cell(mb.position))
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag_now = mm.position
			if not _dragging and _press_pos.distance_to(mm.position) > DRAG_THRESHOLD:
				_dragging = true
		elif (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			_cam_pan += mm.relative
		if _grid != null:
			_grid.queue_redraw()


func _finish_left_press(pos: Vector2, shift: bool, ctrl: bool) -> void:
	_dragging = _dragging and _press_pos.distance_to(pos) > DRAG_THRESHOLD
	if _dragging:
		_finish_drag_select(shift)
		_dragging = false
		return
	_dragging = false

	var cell: Vector2i = _screen_to_cell(pos)
	if cell.x < 0:
		return

	# Режим выбора цели (после A / M / P / Q / D / F / V): клик отдаёт приказ.
	if _target_mode != "":
		_apply_target_cell(_target_mode, cell, shift or _target_shift)
		_set_target_mode("")
		return

	_selected = cell
	var unit: Unit = _unit_at_cell(cell)

	# Двойной клик по своему юниту (или Ctrl+ЛКМ) — выбрать всех того же типа на экране.
	var is_double: bool = cell == _last_click_cell and (_now - _last_click_time) <= DOUBLE_CLICK_SEC
	_last_click_time = _now
	_last_click_cell = cell
	if unit != null and (ctrl or is_double):
		var ids: Array[int] = _units_of_type_on_screen(unit.type_id)
		selection.select_units(ids)
		_refresh_card_info()
		return

	if unit == null:
		if not shift:
			selection.clear()
		_refresh_card_info()
		return
	if shift:
		selection.toggle_unit(unit.id)
	else:
		selection.select_units([unit.id])
	_refresh_card_info()


func _finish_drag_select(shift: bool) -> void:
	var a: Vector2 = Vector2(minf(_drag_start.x, _drag_now.x), minf(_drag_start.y, _drag_now.y))
	var b: Vector2 = Vector2(maxf(_drag_start.x, _drag_now.x), maxf(_drag_start.y, _drag_now.y))
	var ids: Array[int] = _units_in_rect(Rect2(a, b - a))
	if shift:
		selection.add_units(ids)
	elif not ids.is_empty():
		selection.select_units(ids)
	else:
		selection.clear()
	_refresh_card_info()


## ПКМ по клетке: умное действие для выделенных — добыча по ресурсу, иначе движение.
func _smart_right_click(cell: Vector2i) -> void:
	if cell.x < 0 or selection.is_empty():
		return
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return
	var c: SectorCell = sector.cell_at_vec(cell)
	if c != null and c.resource != "":
		_issue_gather(cell, false)
	else:
		_issue_move(selection.selected, cell, "move", false)


# ---------------------------------------------------------------- Приказы

## Нажатие на иконку сетки или горячую клавишу (Shift — очередь приказов).
func _run_command(cmd_id: String, shift: bool = false) -> void:
	if session == null:
		return
	if cmd_id == "stop":
		session.commands.enqueue(Command.make_stop(LOCAL_PLAYER, selection.selected))
	elif cmd_id == "hold":
		session.commands.enqueue(Command.make_hold_position(LOCAL_PLAYER, selection.selected, shift))
	elif cmd_id == "idle_worker":
		_select_idle_worker()
	elif cmd_id == "same_type":
		_select_same_type()
	elif cmd_id == "center":
		_center_on_selection()
	elif cmd_id == "attack_move" or cmd_id == "move" or cmd_id == "patrol" \
			or cmd_id == "gather" or cmd_id == "build_house" or cmd_id == "build_farm" \
			or cmd_id == "found_colony":
		if selection.is_empty():
			return
		_target_shift = shift
		_set_target_mode(cmd_id)


## Применить выбранный режим цели к клетке (ЛКМ в режиме выбора цели).
func _apply_target_cell(mode: String, cell: Vector2i, shift: bool) -> void:
	var ids: Array[int] = selection.selected.duplicate()
	match mode:
		"attack_move":
			_issue_move(ids, cell, "attack_move", shift)
		"move":
			_issue_move(ids, cell, "move", shift)
		"patrol":
			for uid: int in ids:
				var u: Unit = session.world.units.get(uid, null) as Unit
				if u == null:
					continue
				session.commands.enqueue(Command.make_patrol(LOCAL_PLAYER, [uid], [u.cell, cell], shift))
		"gather":
			_issue_gather(cell, shift)
		"build_house":
			_issue_build("house", cell)
		"build_farm":
			_issue_build("farm", cell)
		"found_colony":
			_issue_found_colony(ids, cell)


func _issue_move(ids: Array[int], cell: Vector2i, kind: String, shift: bool) -> void:
	if ids.is_empty():
		return
	if kind == "attack_move":
		session.commands.enqueue(Command.make_attack_move(LOCAL_PLAYER, ids, cell, shift))
	else:
		session.commands.enqueue(Command.make_move(LOCAL_PLAYER, ids, cell, shift))


func _issue_gather(cell: Vector2i, shift: bool) -> void:
	if selection.is_empty():
		return
	session.commands.enqueue(Command.make_gather(LOCAL_PLAYER, selection.selected, cell, shift))


func _issue_build(type_id: String, cell: Vector2i) -> void:
	var colony: Colony = _colony_for_build()
	if colony == null:
		return
	session.commands.enqueue(Command.make_build(LOCAL_PLAYER, colony.id, type_id, cell, selection.selected))


func _issue_found_colony(ids: Array[int], cell: Vector2i) -> void:
	var target: Vector2i = cell
	if selection.count() == 1:
		var u: Unit = session.world.units.get(selection.selected[0], null) as Unit
		if u != null:
			target = u.cell
	session.commands.enqueue(Command.make_found_colony(LOCAL_PLAYER, ids, target))


func _colony_for_build() -> Colony:
	var w: WorldState = session.world
	for uid: int in selection.selected:
		var u: Unit = w.units.get(uid, null) as Unit
		if u == null or u.colony_id <= 0:
			continue
		var c: Colony = w.get_colony(u.colony_id)
		if c != null and c.owner == LOCAL_PLAYER and c.sector_id == sector_id:
			return c
	for c: Colony in w.colonies_of(LOCAL_PLAYER):
		if c.sector_id == sector_id:
			return c
	return null


# ---------------------------------------------------------------- Специальные действия

## F1 (или «.» / «,»): выбрать свободного (бездействующего) рабочего.
func _select_idle_worker() -> int:
	var ids: Array = session.world.units.keys()
	ids.sort()
	var idle: Array[int] = []
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != LOCAL_PLAYER:
			continue
		if u.is_idle():
			idle.append(u.id)
	if idle.is_empty():
		return 0
	# Если уже выбран бездействующий — берём следующего по кругу.
	var next: int = idle[0]
	if selection.count() == 1 and idle.has(selection.selected[0]):
		var idx: int = idle.find(selection.selected[0])
		next = idle[(idx + 1) % idle.size()]
	selection.select_units([next])
	var u2: Unit = session.world.units.get(next, null) as Unit
	if u2 != null:
		sector_id = u2.sector_id
	_refresh_card_info()
	return next


## Ctrl+ЛКМ / двойной клик (или клавиша X): все юниты того же типа на экране.
func _select_same_type() -> void:
	if selection.is_empty():
		return
	var first: Unit = session.world.units.get(selection.selected[0], null) as Unit
	if first == null:
		return
	selection.select_units(_units_of_type_on_screen(first.type_id))
	_refresh_card_info()


# ---------------------------------------------------------------- Клавиатура

func _unhandled_input(event: InputEvent) -> void:
	if session == null:
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	var ctrl: bool = key.ctrl_pressed
	var shift: bool = key.shift_pressed
	var code: int = int(key.keycode)

	if code == KEY_ESCAPE:
		if _target_mode != "":
			_set_target_mode("")
			return
		menu_requested.emit()
		return
	if code == KEY_SPACE:
		session.command_toggle_pause(1)
		return
	if code == KEY_EQUAL:
		session.command_speed_up(1)
		return
	if code == KEY_MINUS:
		session.command_speed_down(1)
		return
	if code == KEY_TAB:
		_cycle_subgroup()
		return
	if code == KEY_PAGEUP:
		_cycle_sector(-1)
		return
	if code == KEY_PAGEDOWN:
		_cycle_sector(1)
		return

	# --- Закладки камеры и выбор свободного рабочего (F-клавиши) ---
	if code == KEY_F1:
		_select_idle_worker()
		return
	if code >= KEY_F2 and code <= KEY_F8:
		var slot: int = code - KEY_F1 + 1
		if ctrl:
			_save_camera(slot)
		else:
			_jump_camera(slot)
		return
	if code == KEY_PERIOD or code == KEY_COMMA:
		_select_idle_worker()
		return

	# --- Контрольные группы: Ctrl+1..9 назначить, Shift+1..9 добавить, 1..9 выбрать ---
	if code >= KEY_1 and code <= KEY_9:
		var digit: int = code - KEY_1 + 1
		if ctrl:
			selection.assign_group(digit, selection.selected)
		elif shift:
			selection.add_to_group(digit, selection.selected)
		else:
			var grp: Array[int] = selection.group_of(digit)
			var was_selected: bool = not grp.is_empty() and selection.has_unit(grp[0])
			var ids: Array[int] = selection.select_group(digit)
			if not ids.is_empty():
				if was_selected and _last_group_digit == digit and (_now - _last_group_time) <= DOUBLE_CLICK_SEC:
					# Двойное нажатие — перенести камеру к группе.
					_center_on_selection()
					_last_group_digit = 0
				else:
					_last_group_digit = digit
					_last_group_time = _now
				_refresh_card_info()
		return

	# --- Сетка приказов: Q W E R / A S D F / Z X C V ---
	var cmd_id: String = _command_for_key(code)
	if cmd_id != "":
		_run_command(cmd_id, shift)
		return

	# --- Дополнительные буквы схемы: H — держать, P — патруль, M — движение ---
	if code == KEY_H:
		_run_command("hold", shift)
	elif code == KEY_P:
		_run_command("patrol", shift)
	elif code == KEY_M:
		_run_command("move", shift)
	elif code == KEY_T:
		_run_command("same_type", shift)


## Буква сетки -> id приказа (см. COMMAND_GRID).
func _command_for_key(code: int) -> String:
	var letters: Dictionary = {
		KEY_Q: "Q", KEY_W: "W", KEY_E: "E", KEY_R: "R",
		KEY_A: "A", KEY_S: "S", KEY_D: "D", KEY_F: "F",
		KEY_Z: "Z", KEY_X: "X", KEY_C: "C", KEY_V: "V",
	}
	if not letters.has(code):
		return ""
	var letter: String = String(letters[code])
	for entry: Dictionary in COMMAND_GRID:
		if String(entry.get("hotkey", "")) == letter:
			return String(entry.get("id", ""))
	return ""


func _cycle_subgroup() -> void:
	if selection.is_empty():
		return
	var type_of: Dictionary = {}
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u != null:
			type_of[u.id] = u.type_id
	selection.cycle_subgroup(type_of)
	_refresh_card_info()


func _cycle_sector(step: int) -> void:
	var total: int = session.world.planet.sectors.size()
	if total <= 0:
		return
	sector_id = (sector_id + step + total) % total
	_selected = Vector2i(-1, -1)
	_update_hud()
