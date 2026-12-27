extends Control
## Мастер новой игры v17 (2 шага, 1280×720):
##  Шаг 1 — имя сохранения, seed, размер глобальной карты (14 / 64 / своё 14..64),
##           настройки генерации мира (WorldGenSettings: ресурсные гексы, типы и два
##           пресета — «Запас ресурсов в гексе» и «Леса», включающий частоту и кучность);
##           вкладки шагов кликабельны и сохраняют введённые параметры и выбор.
##  Шаг 2 — выбор колонистов (6 кандидатов ColonistRoster.generate): карточки с портретом,
##           именем/возрастом, происхождением, бонусами (зелёные) и дебаффами (красные),
##           навыками; выбор ровно 3; распределение свободных очков (+/−, не больше пула,
##           сброс); «Перегенерировать кандидатов»; «Начать игру».
## Результат: сигнал start_requested(setup) — start_setup от ColonistRoster.to_setup
## (save_name, seed, settings, colonists[3]); main.gd создаёт GameSession и автосохраняет.
## Только UI; мир не создаётся здесь.

signal start_requested(setup: Dictionary)
signal cancelled

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const ColonistPortrait = preload("res://scripts/ui/colonist_portrait.gd")
const ROSTER_PATH: String = "res://scripts/core/colonist_roster.gd"
const SAVE_SYSTEM_PATH: String = "res://scripts/core/save_system.gd"
const SKILL_SHORT: Dictionary = {
	"shooting": "Стрельба", "melee": "Ближ. бой", "construction": "Стройка", "mining": "Горное дело",
	"cooking": "Кулинария", "plants": "Растения", "animals": "Животные", "crafting": "Ремесло",
	"artistic": "Искусство", "medicine": "Медицина", "social": "Общение", "intellectual": "Ум. труд",
}
const MAP_MIN: int = 14
const MAP_MAX: int = 64
## Пресеты «Запас ресурсов в гексе» (доля от cell_max): канонический маппинг в WorldGenSettings.
const RESOURCE_PRESETS: Array[Dictionary] = [
	{"id": "minimum", "title": "Минимальное", "min": 0.20, "max": 0.55, "percent": "20–55 % от максимума"},
	{"id": "standard", "title": "Стандартное", "min": 0.45, "max": 1.00, "percent": "45–100 % от максимума"},
	{"id": "maximum", "title": "Максимальное", "min": 0.75, "max": 1.00, "percent": "75–100 % от максимума"},
]
## Пресеты «Леса»: частота и кучность одним выбором.
const FOREST_PRESETS: Array[Dictionary] = [
	{"id": "rare", "title": "Редко", "frequency": 0.50, "cluster": 0.25, "detail": "частота 0.50 · кучность 0.25"},
	{"id": "standard", "title": "Стандарт", "frequency": 1.00, "cluster": 0.55, "detail": "частота 1.00 · кучность 0.55"},
	{"id": "abundant", "title": "Много", "frequency": 1.75, "cluster": 0.85, "detail": "частота 1.75 · кучность 0.85"},
]
static var _gold_arrow_tex: Texture2D = null

var data: GameData = null
var _settings: WorldGenSettings = null
var _step: int = 1
var _roster_script: GDScript = null
var _save_script: GDScript = null

# Шаг 1.
var _name_edit: LineEdit = null
var _name_status: Label = null
var _seed_spin: SpinBox = null
var _hexes: SpinBox = null
var _types: SpinBox = null
## Пресеты вместо ползунков: «Запас ресурсов в гексе» и «Леса» (частота + кучность).
var _resource_preset: OptionButton = null
var _forest_preset: OptionButton = null
var _resource_preset_id: String = "standard"
var _forest_preset_id: String = "standard"
var _resource_preset_info: Label = null
var _forest_preset_info: Label = null
var _map_small: Button = null
var _map_large: Button = null
var _map_custom: Button = null
var _map_spin: SpinBox = null
var _map_mode: String = "small"
var _map_value: int = 14
var _error1: Label = null
var _step1_root: VBoxContainer = null
var _step2_root: VBoxContainer = null
var _step_pills: Array[Button] = []

# Шаг 2.
## Зерно подбора кандидатов (world_seed; «Перегенерировать» увеличивает его на 1).
var _roster_seed: int = 0
## Зерно мира, для которого собран текущий ростер: смена seed на шаге 1 → пересборка.
var _roster_source_seed: int = -1
var _candidates: Array[Dictionary] = []
var _selected: Array[String] = []
var _alloc: Dictionary = {}  # id -> {skill: points}
var _cards_grid: GridContainer = null
var _cards: Dictionary = {}  # id -> {panel, btn_select, points_label, ...}
var _counter_label: Label = null
var _points_label: Label = null
var _error2: Label = null
var _start_btn: Button = null
var _reroll_btn: Button = null
var _back_btn: Button = null
var _step2_hint: Label = null


func setup(p_data: GameData, current: WorldGenSettings = null) -> void:
	data = p_data
	_settings = current if current != null else WorldGenSettings.defaults()
	if _settings == null:
		_settings = WorldGenSettings.defaults()
	_roster_script = load(ROSTER_PATH) as GDScript if ResourceLoader.exists(ROSTER_PATH) else null
	_save_script = load(SAVE_SYSTEM_PATH) as GDScript if ResourceLoader.exists(SAVE_SYSTEM_PATH) else null
	_roster_seed = int(_settings.world_seed)
	_roster_source_seed = int(_settings.world_seed)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()


func _ready() -> void:
	pass


# ---------------------------------------------------------------- Каркас

func _build() -> void:
	UiTheme.apply_menu_theme(self)
	UiTheme.add_backdrop(self, "screen")
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 7)
	margin.add_child(root)

	# Шапка: заголовок + шаги + «в меню».
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	root.add_child(head)
	var title: Label = UiTheme.heading("НОВАЯ ИГРА", 25, UiTheme.IVORY)
	head.add_child(title)
	var title_tag: Label = UiTheme.tagline("· Хроники колонии", 13, Color("#cdbb94"))
	title_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title_tag)
	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	for i: int in range(2):
		var pill: Button = Button.new()
		pill.text = ("1 · Мир и сохранение" if i == 0 else "2 · Колонисты")
		pill.focus_mode = Control.FOCUS_NONE
		pill.custom_minimum_size = Vector2(184, 32)
		pill.add_theme_font_size_override("font_size", 12)
		pill.toggle_mode = true
		pill.tooltip_text = ("Шаг 1 · Мир и сохранение: имя, зерно, карта и пресеты" if i == 0 else "Шаг 2 · Колонисты: выбор тройки и очки навыков")
		HudFx.tab_button(pill, 12)
		HudFx.wire_button(pill)
		pill.pressed.connect(_on_step_pill_pressed.bind(i + 1))
		head.add_child(pill)
		_step_pills.append(pill)
	var close_x: Button = Button.new()
	close_x.text = "×"
	close_x.tooltip_text = "Вернуться в главное меню"
	close_x.focus_mode = Control.FOCUS_NONE
	close_x.custom_minimum_size = Vector2(34, 32)
	close_x.add_theme_font_size_override("font_size", 18)
	HudFx.outline_button(close_x, 18)
	close_x.add_theme_font_override("font", UiTheme.serif_font(600))
	HudFx.wire_button(close_x)
	close_x.pressed.connect(_on_cancel_pressed)
	head.add_child(close_x)

	# --- Шаг 1.
	_step1_root = VBoxContainer.new()
	_step1_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_step1_root.add_theme_constant_override("separation", 7)
	root.add_child(_step1_root)
	_build_step1(_step1_root)

	# --- Шаг 2.
	_step2_root = VBoxContainer.new()
	_step2_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_step2_root.add_theme_constant_override("separation", 5)
	_step2_root.visible = false
	root.add_child(_step2_root)
	_build_step2(_step2_root)

	_goto_step(1)
	_refresh_name_status()


func _panel_style(accent: bool = false) -> StyleBoxFlat:
	return HudFx.shield_style(accent, 16, 11, 10)


## Карточка колониста: тёмный камень/дерево; выбранная — с золотой печатью-окантовкой.
func _card_style(selected: bool) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.105, 0.079, 0.055, 0.97) if selected else Color(0.063, 0.051, 0.039, 0.94)
	sb.border_color = UiTheme.ACCENT if selected else Color(0.784, 0.639, 0.353, 0.22)
	sb.set_border_width_all(1)
	if selected:
		sb.border_width_left = 3
		sb.border_width_bottom = 2
		sb.shadow_color = Color(0.784, 0.639, 0.353, 0.22)
		sb.shadow_size = 9
		sb.shadow_offset = Vector2(0.0, 2.0)
	else:
		sb.border_width_bottom = 2
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
		sb.shadow_size = 7
		sb.shadow_offset = Vector2(0.0, 3.0)
	sb.set_corner_radius_all(8)
	sb.corner_detail = 5
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	sb.anti_aliasing = true
	return sb


func _section_title(text_value: String) -> Label:
	var l: Label = UiTheme.label(text_value, 12, UiTheme.ACCENT)
	l.add_theme_font_override("font", UiTheme.serif_font(700))
	return l


# ---------------------------------------------------------------- Шаг 1

func _build_step1(parent: VBoxContainer) -> void:
	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(cols)

	# Левая колонка: сохранение, seed, карта.
	var left: PanelContainer = PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	left.add_theme_stylebox_override("panel", _panel_style())
	cols.add_child(left)
	var lc: VBoxContainer = VBoxContainer.new()
	lc.add_theme_constant_override("separation", 6)
	left.add_child(lc)
	UiTheme.add_panel_frame(left)
	lc.add_child(_section_title("СВИТОК И МИР"))
	var name_lbl: Label = UiTheme.label("Название сохранения", 13, HudFx.C_TEXT)
	lc.add_child(name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Например, Колония 1"
	_name_edit.max_length = 40
	_name_edit.custom_minimum_size = Vector2(0, 34)
	_name_edit.text = _default_save_name()
	_name_edit.select_all_on_focus = true
	_name_edit.add_theme_font_size_override("font_size", 14)
	_name_edit.text_changed.connect(func(_t: String) -> void: _refresh_name_status())
	lc.add_child(_name_edit)
	_name_status = UiTheme.label("", 11, HudFx.C_DIM)
	_name_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name_status.custom_minimum_size = Vector2(0, 16)
	lc.add_child(_name_status)

	var seed_row: HBoxContainer = HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 8)
	lc.add_child(seed_row)
	var seed_lbl: Label = UiTheme.label("Зерно мира (seed)", 13, HudFx.C_TEXT)
	seed_lbl.custom_minimum_size = Vector2(132, 0)
	seed_row.add_child(seed_lbl)
	_seed_spin = _spin(0.0, 2147483000.0, 1.0, 0)
	_seed_spin.value = float(_settings.world_seed)
	_seed_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_spin.tooltip_text = "Детерминированное зерно генерации планеты: одинаковое зерно даёт один и тот же мир."
	seed_row.add_child(_seed_spin)
	var rnd_btn: Button = _small_button("Случайный", 100.0, "Сгенерировать случайный seed мира")
	rnd_btn.pressed.connect(func() -> void:
		_seed_spin.value = float(randi() % 2000000000 + 1))
	seed_row.add_child(rnd_btn)

	var map_head: Label = UiTheme.label("Размер глобальной карты", 13, HudFx.C_TEXT)
	lc.add_child(map_head)
	var map_row: HBoxContainer = HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 6)
	lc.add_child(map_row)
	_map_small = _map_button("Маленькая — 14 гексов", "small")
	_map_large = _map_button("Большая — 64 гекса", "large")
	_map_custom = _map_button("Своё значение", "custom")
	map_row.add_child(_map_small)
	map_row.add_child(_map_large)
	map_row.add_child(_map_custom)
	var custom_row: HBoxContainer = HBoxContainer.new()
	custom_row.add_theme_constant_override("separation", 8)
	lc.add_child(custom_row)
	var custom_lbl: Label = UiTheme.label("Секторов (14–64):", 12, HudFx.C_DIM)
	custom_row.add_child(custom_lbl)
	_map_spin = _spin(float(MAP_MIN), float(MAP_MAX), 1.0, 0)
	_map_spin.value = float(MAP_MIN)
	_map_spin.custom_minimum_size = Vector2(96, 30)
	_map_spin.value_changed.connect(func(v: float) -> void:
		_map_value = clampi(roundi(v), MAP_MIN, MAP_MAX)
		if _map_mode == "custom":
			_update_map_buttons())
	custom_row.add_child(_map_spin)
	var map_hint: Label = UiTheme.label("14 — быстрая компактная планета; 64 — большая карта. Стартовая клетка выбирается генератором по seed.", 11, HudFx.C_DIM)
	map_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_hint.custom_minimum_size = Vector2(0, 0)
	lc.add_child(map_hint)
	var start_hint: Label = UiTheme.label("Старт: трое колонистов, пустой склад. «Склад» — бесплатно в строительстве, затем его можно возвести до Ратуши. Столица — случайная клетка у дерева, железа и ягод.", 11, Color("#b9a67c"))
	start_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	start_hint.custom_minimum_size = Vector2(0, 0)
	lc.add_child(start_hint)
	var lsp: Control = Control.new()
	lsp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lc.add_child(lsp)
	lc.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.30)))
	var lquote: Label = UiTheme.tagline("«Кто держит слово — держит и землю»", 13, Color("#c8b58c"))
	lquote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lc.add_child(lquote)
	# Размер карты из переданных настроек (повторная игра/возврат): 14 → маленькая,
	# 64 → большая, 14..64 → «своё значение»; legacy 7 показываем как 14 (не скрыто).
	var start_sectors: int = int(_settings.sector_count) if _settings != null else MAP_MIN
	if start_sectors == 64:
		_map_mode = "large"
		_map_value = 64
	elif start_sectors > MAP_MIN and start_sectors < MAP_MAX:
		_map_mode = "custom"
		_map_value = start_sectors
	else:
		_map_mode = "small"
		_map_value = MAP_MIN
	_update_map_buttons()

	# Правая колонка: параметры генерации.
	var right: PanelContainer = PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.add_theme_stylebox_override("panel", _panel_style())
	cols.add_child(right)
	var rc: VBoxContainer = VBoxContainer.new()
	rc.add_theme_constant_override("separation", 4)
	right.add_child(rc)
	UiTheme.add_panel_frame(right)
	rc.add_child(_section_title("ЛЕТОПИСЬ МИРА · ГЕНЕРАЦИЯ"))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 4)
	rc.add_child(grid)
	_hexes = _grid_spin(grid, "Ресурсных гексов на сектор (0–12)", _settings.resource_hexes_per_sector, 0.0, 12.0, 1.0, 0, "Сколько гексов с ресурсами (руда/лес/ягоды) стараться разместить в каждом секторе, кроме столицы.")
	_types = _grid_spin(grid, "Макс. типов ресурсов на сектор (1–4)", _settings.max_resource_types_per_sector, 1.0, 4.0, 1.0, 0, "Ограничение разнообразия ресурсных типов в одном секторе. Рекомендуется 2.")
	# Пресеты вместо ползунков: запас ресурсов в гексе и леса (частота + кучность).
	var presets: Dictionary = _preset_from_settings(_settings)
	_resource_preset_id = String(presets.get("resource", "standard"))
	_forest_preset_id = String(presets.get("forest", "standard"))
	var res_lbl: Label = UiTheme.label("Запас ресурсов в гексе", 12, HudFx.C_TEXT)
	res_lbl.tooltip_text = "Запас ресурса в гексе — доля от максимума. Минимальное: 0.20–0.55; Стандартное: 0.45–1.00; Максимальное: 0.75–1.00."
	res_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	res_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_child(res_lbl)
	_resource_preset = _preset_option(RESOURCE_PRESETS, _resource_preset_id, "Запас ресурсов в гексе: Минимальное — 0.20–0.55, Стандартное — 0.45–1.00, Максимальное — 0.75–1.00 (доля от максимума).")
	_resource_preset.item_selected.connect(_on_resource_preset_selected)
	grid.add_child(_resource_preset)
	var forest_lbl: Label = UiTheme.label("Леса (частота и кучность)", 12, HudFx.C_TEXT)
	forest_lbl.tooltip_text = "Один выбор задаёт и частоту леса, и кучность. Редко: частота 0.5, кучность 0.25; Стандарт: 1.0 / 0.55; Много: 1.75 / 0.85."
	forest_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forest_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	grid.add_child(forest_lbl)
	_forest_preset = _preset_option(FOREST_PRESETS, _forest_preset_id, "Леса: Редко — частота 0.5, кучность 0.25; Стандарт — 1.0 / 0.55; Много — 1.75 / 0.85.")
	_forest_preset.item_selected.connect(_on_forest_preset_selected)
	grid.add_child(_forest_preset)
	var preset_hint: Label = UiTheme.label("Пресеты задают фиксированные значения; «Леса» включают и кучность.", 11, Color("#b9a67c"))
	preset_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(preset_hint)
	_resource_preset_info = UiTheme.label("", 11, Color("#c9bca0"))
	_resource_preset_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(_resource_preset_info)
	_forest_preset_info = UiTheme.label("", 11, Color("#c9bca0"))
	_forest_preset_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(_forest_preset_info)
	_refresh_preset_hints()
	var note: Label = UiTheme.label("Мир строится детерминированно из зерна. Ресурсы конечны; лес проходим, но замедляет движение. Настройки можно изменить позже только новой игрой.", 11, HudFx.C_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size = Vector2(0, 0)
	rc.add_child(note)
	var rsp: Control = Control.new()
	rsp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rc.add_child(rsp)
	rc.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.30)))
	var rquote: Label = UiTheme.tagline("«Мир строят не за день — его строят поколениями»", 13, Color("#c8b58c"))
	rquote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rc.add_child(rquote)

	_error1 = UiTheme.label("", 12, UiTheme.WARN)
	_error1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error1.custom_minimum_size = Vector2(0, 18)
	parent.add_child(_error1)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	parent.add_child(foot)
	var back: Button = _footer_button("← Назад в меню", 170.0, false)
	back.pressed.connect(_on_cancel_pressed)
	foot.add_child(back)
	var sp2: Control = Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp2)
	var next: Button = _footer_button("Далее · Выбор колонистов →", 270.0, true)
	next.pressed.connect(_on_next_pressed)
	foot.add_child(next)


func _map_button(text_value: String, mode: String) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(0, 32)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 11)
	HudFx.tab_button(b, 11)
	HudFx.wire_button(b)
	b.pressed.connect(func() -> void: _set_map_mode(mode))
	return b


func _set_map_mode(mode: String) -> void:
	_map_mode = mode
	if mode == "small":
		_map_value = 14
	elif mode == "large":
		_map_value = 64
	elif mode == "custom":
		_map_value = clampi(roundi(_map_spin.value), MAP_MIN, MAP_MAX)
	_update_map_buttons()


func _update_map_buttons() -> void:
	if _map_small != null:
		_map_small.button_pressed = _map_mode == "small"
		_map_large.button_pressed = _map_mode == "large"
		_map_custom.button_pressed = _map_mode == "custom"
	if _map_spin != null:
		_map_spin.editable = _map_mode == "custom"
		_map_spin.modulate = Color(1, 1, 1, 1.0 if _map_mode == "custom" else 0.55)
		if _map_mode == "custom":
			_map_spin.value = _map_value
		elif _map_mode == "small":
			_map_spin.value = 14.0
			_map_value = 14
		elif _map_mode == "large":
			_map_spin.value = 64.0
			_map_value = 64


# ---------------------------------------------------------------- Пресеты (шаг 1)

func _preset_index(presets: Array[Dictionary], preset_id: String) -> int:
	for i: int in range(presets.size()):
		if String(presets[i].get("id", "")) == preset_id:
			return i
	return 0


## Тёмный выпадающий список пресета с золотой стрелкой (OptionButton в теме UiTheme).
func _preset_option(presets: Array[Dictionary], selected_id: String, tip: String) -> OptionButton:
	var opt: OptionButton = OptionButton.new()
	opt.focus_mode = Control.FOCUS_ALL
	opt.custom_minimum_size = Vector2(0, 32)
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.add_theme_font_size_override("font_size", 13)
	opt.add_theme_icon_override("arrow", _gold_arrow_icon())
	opt.add_theme_constant_override("arrow_margin", 10)
	opt.tooltip_text = tip
	for p: Dictionary in presets:
		opt.add_item(String(p.get("title", "")))
	opt.select(_preset_index(presets, selected_id))
	return opt


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Золотая стрелка-шеврон для выпадающих списков (рисуется кодом, кэшируется).
static func _gold_arrow_icon() -> Texture2D:
	if _gold_arrow_tex != null:
		return _gold_arrow_tex
	var img: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var gold: Color = Color("#e3c37a")
	for y: int in range(16):
		for x: int in range(16):
			var p: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			var d: float = minf(_seg_dist(p, Vector2(3.5, 5.5), Vector2(8.0, 10.0)), _seg_dist(p, Vector2(8.0, 10.0), Vector2(12.5, 5.5)))
			var a: float = clampf(1.55 - d, 0.0, 1.0)
			if a > 0.0:
				img.set_pixel(x, y, Color(gold.r, gold.g, gold.b, a))
	_gold_arrow_tex = ImageTexture.create_from_image(img)
	return _gold_arrow_tex


## Ближайший пресет к произвольным значениям WorldGenSettings (для загрузки/возврата
## из сохранения): dropdown показывает ближайший вариант, скрытых изменений нет.
func _preset_from_settings(s: WorldGenSettings) -> Dictionary:
	var mn: float = 0.45
	var mx: float = 1.0
	var ff: float = 1.0
	var fc: float = 0.55
	if s != null:
		mn = s.resource_amount_min
		mx = s.resource_amount_max
		ff = s.forest_frequency
		fc = s.forest_cluster
	var res_id: String = "standard"
	var best_r: float = INF
	for p: Dictionary in RESOURCE_PRESETS:
		var d: float = absf(mn - float(p["min"])) + absf(mx - float(p["max"]))
		# При равенстве предпочитаем «Стандартное» (предсказуемый дефолт).
		if d < best_r - 1e-6 or (absf(d - best_r) <= 1e-6 and String(p["id"]) == "standard"):
			best_r = d
			res_id = String(p["id"])
	var forest_id: String = "standard"
	var best_f: float = INF
	for p2: Dictionary in FOREST_PRESETS:
		var d2: float = absf(ff - float(p2["frequency"])) + absf(fc - float(p2["cluster"]))
		if d2 < best_f - 1e-6 or (absf(d2 - best_f) <= 1e-6 and String(p2["id"]) == "standard"):
			best_f = d2
			forest_id = String(p2["id"])
	return {"resource": res_id, "forest": forest_id}


func _resource_preset_values(preset_id: String) -> Dictionary:
	for p: Dictionary in RESOURCE_PRESETS:
		if String(p.get("id", "")) == preset_id:
			return p
	return RESOURCE_PRESETS[1]


func _forest_preset_values(preset_id: String) -> Dictionary:
	for p: Dictionary in FOREST_PRESETS:
		if String(p.get("id", "")) == preset_id:
			return p
	return FOREST_PRESETS[1]


func _current_resource_preset_id() -> String:
	if _resource_preset != null and _resource_preset.selected >= 0 and _resource_preset.selected < RESOURCE_PRESETS.size():
		return String(RESOURCE_PRESETS[_resource_preset.selected].get("id", "standard"))
	return _resource_preset_id


func _current_forest_preset_id() -> String:
	if _forest_preset != null and _forest_preset.selected >= 0 and _forest_preset.selected < FOREST_PRESETS.size():
		return String(FOREST_PRESETS[_forest_preset.selected].get("id", "standard"))
	return _forest_preset_id


func _on_resource_preset_selected(index: int) -> void:
	if index < 0 or index >= RESOURCE_PRESETS.size():
		return
	_resource_preset_id = String(RESOURCE_PRESETS[index].get("id", "standard"))
	_refresh_preset_hints()


func _on_forest_preset_selected(index: int) -> void:
	if index < 0 or index >= FOREST_PRESETS.size():
		return
	_forest_preset_id = String(FOREST_PRESETS[index].get("id", "standard"))
	_refresh_preset_hints()


func _refresh_preset_hints() -> void:
	if _resource_preset_info != null:
		var rp: Dictionary = _resource_preset_values(_current_resource_preset_id())
		_resource_preset_info.text = "Запас в гексе: %s" % String(rp.get("percent", ""))
	if _forest_preset_info != null:
		var fp: Dictionary = _forest_preset_values(_current_forest_preset_id())
		_forest_preset_info.text = "Леса: %s" % String(fp.get("detail", ""))


func _default_save_name() -> String:
	var taken: Dictionary = {}
	for s: Dictionary in _existing_saves():
		taken[String(s.get("name", s.get("save_name", "")))] = true
	var idx: int = 1
	while idx < 999:
		var nm: String = "Колония %d" % idx
		if not taken.has(nm) and not taken.has(_sanitize(nm)):
			return nm
		idx += 1
	return "Колония"


func _existing_saves() -> Array:
	if _save_script != null:
		var res: Variant = _save_script.call("list_saves")
		if res is Array:
			return res as Array
	# Fallback до появления SaveSystem: смотрим только имя файла в user://saves.
	var out: Array = []
	var dir: DirAccess = DirAccess.open("user://saves")
	if dir != null:
		for f: String in dir.get_files():
			if f.ends_with(".sav"):
				out.append({"name": f.trim_suffix(".sav")})
	return out


func _sanitize(name_text: String) -> String:
	if _save_script != null and _save_script.has_method("sanitize_name"):
		return String(_save_script.call("sanitize_name", name_text))
	return name_text.strip_edges()


func _refresh_name_status() -> void:
	if _name_status == null or _name_edit == null:
		return
	var raw: String = _name_edit.text.strip_edges()
	if raw.length() < 2:
		_name_status.text = "Введите название сохранения (минимум 2 символа)."
		_name_status.add_theme_color_override("font_color", UiTheme.WARN)
		return
	# Пользователь исправил имя — убираем прежнюю ошибку шага (остальные поля
	# перепроверятся при «Далее»).
	if _error1 != null and _error1.text != "":
		_error1.text = ""
	var taken: bool = false
	for s: Dictionary in _existing_saves():
		var sn: String = String(s.get("name", s.get("save_name", "")))
		if sn == raw or sn == _sanitize(raw) or _sanitize(raw) == _sanitize(sn):
			taken = true
			break
	if taken:
		_name_status.text = "Сохранение с таким именем уже есть — при старте оно будет перезаписано (старая версия уйдёт в backups)."
		_name_status.add_theme_color_override("font_color", UiTheme.ACCENT_HOT)
	else:
		_name_status.text = "Имя свободно · файл: %s.sav" % _sanitize(raw)
		_name_status.add_theme_color_override("font_color", HudFx.C_MINT)


func _read_settings() -> WorldGenSettings:
	var s: WorldGenSettings = _settings if _settings != null else WorldGenSettings.defaults()
	s.world_seed = maxi(0, int(_seed_spin.value)) if _seed_spin != null else s.world_seed
	s.resource_hexes_per_sector = int(_hexes.value) if _hexes != null else s.resource_hexes_per_sector
	s.max_resource_types_per_sector = int(_types.value) if _types != null else s.max_resource_types_per_sector
	# Пресеты: единый источник значений (варианты фиксированы, не ползунки).
	var rp: Dictionary = _resource_preset_values(_current_resource_preset_id())
	s.resource_amount_min = float(rp.get("min", 0.45))
	s.resource_amount_max = float(rp.get("max", 1.0))
	var fp: Dictionary = _forest_preset_values(_current_forest_preset_id())
	s.forest_frequency = float(fp.get("frequency", 1.0))
	s.forest_cluster = float(fp.get("cluster", 0.55))
	# Размер глобальной карты: 14 / 64 / своё (14..64). 7 — только legacy-тесты.
	s.sector_count = clampi(_map_value, MAP_MIN, MAP_MAX)
	s.clamp_values()
	return s


func _validate_step1() -> String:
	var raw: String = _name_edit.text.strip_edges()
	if raw.length() < 2:
		return "Введите название сохранения (минимум 2 символа)."
	if raw.length() > 40:
		return "Название сохранения слишком длинное (максимум 40 символов)."
	var s: WorldGenSettings = _read_settings()
	var errs: Array[String] = s.validate()
	# sector_count: допустимо 14..64 (7 — только legacy-тесты, не новая игра).
	if not errs.is_empty() and str(errs).find("sector_count") >= 0:
		return "Размер карты должен быть от 14 до 64 секторов."
	if not errs.is_empty():
		return "Проверьте параметры мира: " + ", ".join(errs)
	return ""


## «Далее»: валидирует шаг 1 (имя/параметры) и переходит на шаг 2.
## Кандидаты пересобираются только если ростер ещё не собран или изменился seed.
func _on_next_pressed() -> void:
	_error1.text = _validate_step1()
	if _error1.text != "":
		return
	_settings = _read_settings()
	_goto_step(2)


func _on_cancel_pressed() -> void:
	cancelled.emit()


## Клик по вкладке-шагу: переключает шаг БЕЗ валидации имени; параметры и выбор
## сохраняются. Кандидаты пересобираются только при смене seed мира.
func _on_step_pill_pressed(step: int) -> void:
	if step < 1 or step > 2:
		return
	# Клик по активной вкладке безопасен: просто перерисовываем текущий шаг.
	_goto_step(step)


func _goto_step(step: int) -> void:
	step = clampi(step, 1, 2)
	_step = step
	_step1_root.visible = step == 1
	_step2_root.visible = step == 2
	for i: int in range(_step_pills.size()):
		_step_pills[i].button_pressed = (i + 1) == step
	if step == 2:
		# Фиксируем введённые на шаге 1 параметры (без проверки имени: её делает
		# только «Далее»/«Начать игру»). Это не сбрасывает выбор и очки.
		_settings = _read_settings()
		var reseeded: bool = _sync_roster_with_seed()
		_rebuild_cards()
		if reseeded:
			_step2_hint.text = "Зерно изменилось — кандидаты подобраны заново, выбор сброшен"
			_step2_hint.add_theme_color_override("font_color", UiTheme.ACCENT_HOT)
	else:
		_refresh_name_status()


## Синхронизирует ростер с текущим зерном мира. Возвращает true, если кандидаты
## были пересобраны из-за смены seed (выбор и очки при этом сбрасываются).
## Простое переключение вкладок 2→1→2 (seed не менялся) ростер и выбор сохраняет;
## «Перегенерировать» меняет только _roster_seed, а не _roster_source_seed.
func _sync_roster_with_seed(world_seed: int = -1) -> bool:
	var ws: int = world_seed
	if ws < 0:
		ws = maxi(0, int(_seed_spin.value)) if _seed_spin != null else int(_settings.world_seed)
	if _candidates.is_empty():
		_roster_source_seed = ws
		_roster_seed = ws
		_selected.clear()
		_alloc.clear()
		_candidates = _generate_candidates(_roster_seed)
		return false
	if ws != _roster_source_seed:
		_roster_source_seed = ws
		_roster_seed = ws
		_selected.clear()
		_alloc.clear()
		_error2.text = ""
		_candidates = _generate_candidates(_roster_seed)
		return true
	return false


# ---------------------------------------------------------------- Шаг 2

func _build_step2(parent: VBoxContainer) -> void:
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	parent.add_child(top)
	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	top.add_child(info)
	var title: Label = UiTheme.heading("ВЫБОР КОЛОНИСТОВ", 21, UiTheme.IVORY)
	info.add_child(title)
	var sub: Label = UiTheme.label("Выберите ровно 3 из 6 кандидатов и распределите свободные очки навыков у выбранных. Клик по карточке или «Выбрать»; +/− — навыки; бонусы — мшистые, дебаффы — багряные (наведите — подробности).", 11, Color("#d3c4a4"))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(600, 0)
	info.add_child(sub)
	var counters: VBoxContainer = VBoxContainer.new()
	counters.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	counters.add_theme_constant_override("separation", 2)
	top.add_child(counters)
	_counter_label = UiTheme.label("Выбрано: 0 / 3", 14, HudFx.C_TEXT)
	_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	counters.add_child(_counter_label)
	_points_label = UiTheme.label("Осталось очков: 0", 12, HudFx.C_MINT)
	_points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	counters.add_child(_points_label)

	_cards_grid = GridContainer.new()
	_cards_grid.columns = 3
	_cards_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards_grid.add_theme_constant_override("h_separation", 8)
	_cards_grid.add_theme_constant_override("v_separation", 7)
	parent.add_child(_cards_grid)

	_error2 = UiTheme.label("", 11, UiTheme.WARN)
	_error2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error2.custom_minimum_size = Vector2(0, 16)
	parent.add_child(_error2)

	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	parent.add_child(foot)
	_back_btn = _footer_button("← Назад к миру", 160.0, false)
	_back_btn.pressed.connect(func() -> void: _goto_step(1))
	foot.add_child(_back_btn)
	_reroll_btn = _footer_button("⟳ Перегенерировать кандидатов", 250.0, false)
	_reroll_btn.tooltip_text = "Сгенерировать новый набор из 6 кандидатов (новый seed подбора; выбранные и очки сбрасываются)"
	_reroll_btn.pressed.connect(func() -> void: _reroll_roster(false))
	foot.add_child(_reroll_btn)
	var sp: Control = Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	_step2_hint = UiTheme.tagline("", 12, Color("#d9c79b"))
	_step2_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_step2_hint)
	_start_btn = _footer_button("Начать игру →", 210.0, true)
	_start_btn.pressed.connect(_on_start_pressed)
	foot.add_child(_start_btn)


func _reroll_roster(first: bool = false) -> void:
	if not first:
		# «Перегенерировать»: новый seed подбора, но seed мира не меняется —
		# при переключении вкладок этот ростер сохранится.
		_roster_seed = int(_roster_seed + 1) % 2000000000
	elif _candidates.is_empty():
		var ws: int = maxi(0, int(_seed_spin.value)) if _seed_spin != null else int(_settings.world_seed)
		_roster_seed = ws % 2000000000
		_roster_source_seed = ws
	_selected.clear()
	_alloc.clear()
	_error2.text = ""
	_candidates = _generate_candidates(_roster_seed)
	if _step == 2:
		_rebuild_cards()


func _generate_candidates(seed_value: int) -> Array[Dictionary]:
	if _roster_script != null:
		var res: Variant = _roster_script.call("generate", seed_value, data)
		if res is Array and not (res as Array).is_empty():
			var out: Array[Dictionary] = []
			for c: Variant in (res as Array):
				if c is Dictionary:
					out.append((c as Dictionary).duplicate(true))
			return out
	return _fallback_candidates(seed_value)


func _fallback_candidates(seed_value: int) -> Array[Dictionary]:
	# Заглушка до появления ColonistRoster (совпадает с финальной схемой полей).
	var out: Array[Dictionary] = []
	var base_skills: Dictionary = (data.colonist_entry("settler").get("skills", {}) as Dictionary).duplicate(true) if data != null else {}
	var origins: Array[Dictionary] = [
		{"id": "settler", "title": "Поселенец", "desc": "Первые шаги на новой планете."},
		{"id": "engineer", "title": "Инженер", "desc": "Любит механизмы и стройку."},
		{"id": "botanist", "title": "Ботаник", "desc": "Разбирается в растениях."},
		{"id": "medic", "title": "Медик", "desc": "Заботится о здоровье колонии."},
	]
	var male: Array = data.names_for_gender("male") if data != null else ["Иван"]
	var female: Array = data.names_for_gender("female") if data != null else ["Анна"]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in range(6):
		var female_i: bool = (i % 2) == 1
		var pool: Array = female if female_i else male
		var nm: String = String(pool[rng.randi_range(0, maxi(0, pool.size() - 1))]) if not pool.is_empty() else "Колонист"
		var age: int = rng.randi_range(21, 46)
		var sk: Dictionary = base_skills.duplicate(true)
		var origin: Dictionary = origins[i % origins.size()]
		var bonus_skill: String = ["construction", "plants", "crafting", "intellectual", "cooking", "medicine"][i % 6] as String
		sk[bonus_skill] = int(sk.get(bonus_skill, 0)) + 1
		var bonuses: Array[String] = []
		var penalties: Array[String] = []
		var traits: Array[Dictionary] = []
		if i % 2 == 0:
			bonuses.append("+1 к навыку «%s»" % SKILL_SHORT.get(bonus_skill, bonus_skill))
			traits.append({"id": "apt_%s" % bonus_skill, "title": "Способности", "description": "+1 к навыку «%s»" % SKILL_SHORT.get(bonus_skill, bonus_skill), "effects": {"%s_bonus" % bonus_skill: 1}})
		else:
			penalties.append("−1 к «%s»" % SKILL_SHORT.get(bonus_skill, bonus_skill))
			sk[bonus_skill] = maxi(0, int(sk.get(bonus_skill, 0)) - 1)
			traits.append({"id": "weak_%s" % bonus_skill, "title": "Слабость", "description": "−1 к навыку «%s»" % SKILL_SHORT.get(bonus_skill, bonus_skill), "effects": {"%s_bonus" % bonus_skill: -1}})
		var cand: Dictionary = {
			"id": "cand_%d" % i, "name": nm, "title": "%s, %d" % [nm, age], "age": age,
			"gender": "female" if female_i else "male", "origin_id": String(origin["id"]),
			"origin_title": String(origin["title"]), "origin_desc": String(origin["desc"]),
			"skills": sk, "free_points": 6, "traits": traits, "bonuses": bonuses, "penalties": penalties,
			"starting_bonus": {"free_points": 6, "equipment": []},
		}
		out.append(cand)
	return out


func _rebuild_cards() -> void:
	if _cards_grid == null:
		return
	for ch: Node in _cards_grid.get_children():
		_cards_grid.remove_child(ch)
		ch.queue_free()
	_cards.clear()
	for i: int in range(_candidates.size()):
		_build_card(i, _candidates[i])
	_update_selection_ui()


func _skill_ids() -> Array:
	var ids: Array = data.skill_ids() if data != null else []
	if ids.is_empty():
		ids = ["shooting", "melee", "construction", "mining", "cooking", "plants", "animals", "crafting", "artistic", "medicine", "social", "intellectual"]
	return ids


func _make_temp_unit(c: Dictionary, index: int) -> Unit:
	var u: Unit = Unit.new()
	u.id = 9000 + index
	u.owner = 1
	u.type_id = "settler"
	u.name = String(c.get("name", "Колонист"))
	u.gender = String(c.get("gender", "male"))
	u.age = int(c.get("age", 25))
	u.skills = (c.get("skills", {}) as Dictionary).duplicate(true)
	# Костюм портрета — по двум сильнейшим навыкам (как роль в карточке).
	var sk: Dictionary = c.get("skills", {}) as Dictionary
	var keys: Array = sk.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(sk[a]) > int(sk[b]))
	var wt_map: Dictionary = {"construction": "construction", "mining": "mining", "plants": "plants", "cooking": "cooking", "crafting": "crafting", "intellectual": "research", "medicine": "medicine"}
	for j: int in range(mini(2, keys.size())):
		var wt: String = String(wt_map.get(String(keys[j]), ""))
		if wt != "":
			u.priorities[wt] = 4 - j
	return u


func _build_card(index: int, c: Dictionary) -> void:
	var cid: String = String(c.get("id", "cand_%d" % index))
	var selected: bool = _selected.has(cid)
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.add_theme_stylebox_override("panel", _card_style(selected))
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_toggle_candidate(cid))
	_cards_grid.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)

	# Верх: портрет + имя/происхождение/описание + кнопка выбора.
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 7)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(hb)
	var ph: Control = Control.new()
	ph.custom_minimum_size = Vector2(54, 60)
	# Жёсткий клип контейнера аватара + вписанный масштаб: портрет-камея целиком
	# внутри 54×60, с одинаковыми полями со всех сторон (не выходит за рамку карточки).
	ph.clip_contents = true
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(ph)
	var portrait: Control = ColonistPortrait.new()
	portrait.custom_minimum_size = Vector2(78, 88)
	portrait.scale = Vector2(0.64, 0.64)
	portrait.position = Vector2(2.05, 1.85)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ph.add_child(portrait)
	portrait.call("set_unit", _make_temp_unit(c, index))
	portrait.set_process(false)
	var inf: VBoxContainer = VBoxContainer.new()
	inf.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inf.add_theme_constant_override("separation", 0)
	inf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(inf)
	var title: Label = UiTheme.label(String(c.get("title", "%s, %d" % [String(c.get("name", "Колонист")), int(c.get("age", 25))])), 15, UiTheme.TEXT_HOT)
	title.add_theme_font_override("font", UiTheme.serif_font(700))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.clip_text = true
	inf.add_child(title)
	var origin_lbl: Label = UiTheme.label(String(c.get("origin_title", "Поселенец")), 11, HudFx.C_MINT)
	origin_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	origin_lbl.clip_text = true
	inf.add_child(origin_lbl)
	var sel_btn: Button = Button.new()
	sel_btn.text = "✓ Выбран" if selected else "Выбрать"
	sel_btn.toggle_mode = true
	sel_btn.button_pressed = selected
	sel_btn.focus_mode = Control.FOCUS_NONE
	sel_btn.custom_minimum_size = Vector2(86, 28)
	sel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sel_btn.add_theme_font_size_override("font_size", 11)
	sel_btn.tooltip_text = "Выбрать колониста в стартовую тройку" if not selected else "Убрать из выбранных"
	if selected:
		HudFx.accent_button(sel_btn, 11)
	else:
		HudFx.outline_button(sel_btn, 11)
	HudFx.wire_button(sel_btn)
	sel_btn.pressed.connect(func() -> void:
		# Клик (в т.ч. синтетический pressed.emit()) инвертирует выбор; визуал
		# кнопки пересобирается из _selected, поэтому состояние всегда согласовано.
		_toggle_candidate(cid))
	hb.add_child(sel_btn)

	# Происхождение — отдельной строкой во всю ширину карточки (не обрезается).
	var desc_lbl: Label = UiTheme.label(String(c.get("origin_desc", c.get("description", ""))), 10, HudFx.C_DIM)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.max_lines_visible = 2
	desc_lbl.custom_minimum_size = Vector2(0, 0)
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(desc_lbl)

	# Бонусы (зелёные) и дебаффы (красные).
	var bonus_arr: Array = c.get("bonuses", []) as Array
	var penalty_arr: Array = c.get("penalties", []) as Array
	var bonuses_text: String = _short_trait_list(bonus_arr) if not bonus_arr.is_empty() else "нет"
	var penalties_text: String = _short_trait_list(penalty_arr) if not penalty_arr.is_empty() else "нет"
	var tip: String = _traits_tooltip(c)
	var bl: Label = UiTheme.label("＋ " + bonuses_text, 11, Color("#b3c184"))
	bl.clip_text = true
	bl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	bl.tooltip_text = tip
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bl)
	var pl: Label = UiTheme.label("－ " + penalties_text, 11, Color("#d98c78"))
	pl.clip_text = true
	pl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pl.tooltip_text = tip
	pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(pl)

	# Навыки: 12 в две колонки; +/− только для выбранных, в пределах free_points.
	var sk_grid: GridContainer = GridContainer.new()
	sk_grid.columns = 2
	sk_grid.add_theme_constant_override("h_separation", 6)
	sk_grid.add_theme_constant_override("v_separation", 0)
	sk_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sk_grid)
	var sk: Dictionary = (c.get("skills", {}) as Dictionary)
	var alloc: Dictionary = _alloc.get(cid, {}) as Dictionary
	var skill_buttons: Dictionary = {}
	for sid: Variant in _skill_ids():
		var skill_id: String = String(sid)
		var base_v: int = int(sk.get(skill_id, 0))
		var add_v: int = int(alloc.get(skill_id, 0))
		var cell: HBoxContainer = HBoxContainer.new()
		cell.add_theme_constant_override("separation", 1)
		cell.custom_minimum_size = Vector2(0, 17)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sk_grid.add_child(cell)
		var nm: Label = UiTheme.label(String(SKILL_SHORT.get(skill_id, String(data.skill_entry(skill_id).get("title", skill_id)) if data != null else skill_id)), 11, Color("#cdbfa2"))
		nm.custom_minimum_size = Vector2(78, 0)
		nm.clip_text = true
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(nm)
		var val: Label = UiTheme.label(str(base_v + add_v), 11, UiTheme.ACCENT_HOT if add_v > 0 else UiTheme.TEXT)
		val.custom_minimum_size = Vector2(18, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(val)
		var minus: Button = _skill_button("−", "Убрать 1 очко из «%s»" % String(SKILL_SHORT.get(skill_id, skill_id)))
		minus.disabled = not selected or add_v <= 0
		minus.pressed.connect(func() -> void: _adjust_skill(cid, skill_id, -1))
		cell.add_child(minus)
		var plus: Button = _skill_button("+", "Вложить 1 очко в «%s»" % String(SKILL_SHORT.get(skill_id, skill_id)))
		plus.disabled = not selected or _points_spent(cid) >= int(c.get("free_points", 0))
		plus.pressed.connect(func() -> void: _adjust_skill(cid, skill_id, 1))
		cell.add_child(plus)
		skill_buttons[skill_id] = {"minus": minus, "plus": plus, "value": val}

	# Низ: очки и сброс.
	var low: HBoxContainer = HBoxContainer.new()
	low.add_theme_constant_override("separation", 6)
	low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(low)
	var pts: Label = UiTheme.label("", 11, HudFx.C_DIM)
	pts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	low.add_child(pts)
	var reset_btn: Button = _small_button("Сброс", 62.0, "Сбросить распределённые очки этого кандидата")
	reset_btn.disabled = not selected
	reset_btn.pressed.connect(func() -> void:
		_alloc[cid] = {}
		_rebuild_cards())
	low.add_child(reset_btn)
	_cards[cid] = {"panel": panel, "btn_select": sel_btn, "points": pts, "reset": reset_btn, "skills": skill_buttons, "free": int(c.get("free_points", 0))}


## Короткие подписи бонусов/дебаффов для карточки: только название черты до « — »
## (полное описание и эффекты — в tooltip и в блоке «Черты»).
func _short_trait_list(arr: Array) -> String:
	var out: PackedStringArray = PackedStringArray()
	for item: Variant in arr:
		var s: String = String(item)
		var cut: int = s.find(" — ")
		if cut > 0:
			s = s.substr(0, cut)
		out.append(s)
	return ", ".join(out)


func _skill_button(text_value: String, tip: String) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(18, 17)
	b.add_theme_font_size_override("font_size", 12)
	for st: String in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color(0.086, 0.067, 0.05, 0.95) if st == "normal" else (Color("#3a2a1c") if st == "hover" else Color("#8f2f25"))
		if st == "disabled":
			sb.bg_color = Color(0.055, 0.045, 0.035, 0.6)
		sb.border_color = Color(0.784, 0.639, 0.353, 0.42) if st != "disabled" else Color(0.784, 0.639, 0.353, 0.10)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 0.0
		sb.content_margin_right = 0.0
		sb.content_margin_top = 0.0
		sb.content_margin_bottom = 0.0
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", HudFx.C_TEXT)
	b.add_theme_color_override("font_hover_color", UiTheme.ACCENT_HOT)
	b.add_theme_color_override("font_pressed_color", UiTheme.IVORY)
	b.add_theme_color_override("font_hover_pressed_color", UiTheme.IVORY)
	b.add_theme_color_override("font_disabled_color", Color(UiTheme.TEXT_MUTED, 0.55))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _traits_tooltip(c: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var origin_title: String = String(c.get("origin_title", ""))
	if origin_title != "":
		lines.append("Происхождение: %s" % origin_title)
		var od: String = String(c.get("origin_desc", ""))
		if od != "":
			lines.append(od)
	var traits: Array = c.get("traits", []) as Array
	if not traits.is_empty():
		lines.append("")
		lines.append("Черты:")
		for tr: Variant in traits:
			if tr is Dictionary:
				var td: Dictionary = tr as Dictionary
				var line: String = "• %s — %s" % [String(td.get("title", "")), String(td.get("description", ""))]
				var eff: Dictionary = td.get("effects", {}) as Dictionary
				if not eff.is_empty():
					var bits: PackedStringArray = PackedStringArray()
					for k: Variant in eff.keys():
						var v: Variant = eff[k]
						if v is Dictionary:
							var inner: PackedStringArray = PackedStringArray()
							for ik: Variant in (v as Dictionary).keys():
								inner.append("%s %s" % [String(ik), str((v as Dictionary)[ik])])
							bits.append("%s: %s" % [String(k), ", ".join(inner)])
						else:
							bits.append("%s: %s" % [String(k), str(v)])
					line += " (эффекты: %s)" % ", ".join(bits)
				lines.append(line)
	var bonuses: Array = c.get("bonuses", []) as Array
	var penalties: Array = c.get("penalties", []) as Array
	if not bonuses.is_empty():
		lines.append("")
		lines.append("Бонусы: " + ", ".join(PackedStringArray(bonuses)))
	if not penalties.is_empty():
		lines.append("Дебаффы: " + ", ".join(PackedStringArray(penalties)))
	var sb: Dictionary = c.get("starting_bonus", {}) as Dictionary
	if not sb.is_empty():
		lines.append("")
		lines.append("Стартовый бонус: +%d свободных очков" % int(sb.get("free_points", 0)))
		var eq_raw: Variant = sb.get("equipment", [])
		var eq: Array = []
		if eq_raw is Array:
			eq = eq_raw as Array
		elif eq_raw is Dictionary:
			eq = (eq_raw as Dictionary).keys()
		if not eq.is_empty():
			lines.append("Снаряжение: " + ", ".join(PackedStringArray(eq)))
	return "\n".join(lines)


func _points_spent(cid: String) -> int:
	var a: Dictionary = _alloc.get(cid, {}) as Dictionary
	var total: int = 0
	for k: Variant in a.keys():
		total += int(a[k])
	return total


func _free_points_of(cid: String) -> int:
	for c: Dictionary in _candidates:
		if String(c.get("id", "")) == cid:
			return int(c.get("free_points", 0))
	return 0


func _toggle_candidate(cid: String) -> void:
	_set_candidate(cid, not _selected.has(cid))


func _set_candidate(cid: String, on: bool) -> void:
	if on:
		if _selected.has(cid):
			return
		if _selected.size() >= 3:
			_error2.text = "Можно выбрать только 3 колонистов. Снимите выбор с одного из выбранных."
			# Вернуть кнопку в исходное состояние.
			_rebuild_cards.call_deferred()
			return
		_selected.append(cid)
		if not _alloc.has(cid):
			_alloc[cid] = {}
		_error2.text = ""
	else:
		_selected.erase(cid)
		_error2.text = ""
	_rebuild_cards()


func _adjust_skill(cid: String, skill: String, delta: int) -> void:
	if not _selected.has(cid):
		return
	var a: Dictionary = (_alloc.get(cid, {}) as Dictionary).duplicate(true)
	var cur: int = int(a.get(skill, 0))
	if delta < 0:
		if cur <= 0:
			return
		a[skill] = cur - 1
		if int(a[skill]) == 0:
			a.erase(skill)
	elif delta > 0:
		if _points_spent(cid) >= _free_points_of(cid):
			return
		a[skill] = cur + 1
	_alloc[cid] = a
	_error2.text = ""
	_rebuild_cards()


func _update_selection_ui() -> void:
	var remaining: int = 0
	for cid: String in _selected:
		if _cards.has(cid):
			var free: int = int((_cards[cid] as Dictionary).get("free", 0))
			var spent: int = _points_spent(cid)
			remaining += maxi(0, free - spent)
			var pts: Label = ((_cards[cid] as Dictionary).get("points") as Label)
			if pts != null:
				pts.text = "Очки: %d / %d" % [spent, free]
				pts.add_theme_color_override("font_color", HudFx.C_MINT if spent >= free else UiTheme.ACCENT_HOT)
	for cid2: Variant in _cards.keys():
		if _selected.has(String(cid2)):
			continue
		var pc: Dictionary = _cards[cid2] as Dictionary
		var pts2: Label = pc.get("points") as Label
		if pts2 != null:
			pts2.text = "Очки: %d / %d (не выбран)" % [_points_spent(String(cid2)), int(pc.get("free", 0))]
			pts2.add_theme_color_override("font_color", Color(HudFx.C_DIM, 0.8))
			var rb: Button = pc.get("reset") as Button
			if rb != null:
				rb.disabled = true
	if _counter_label != null:
		_counter_label.text = "Выбрано: %d / 3" % _selected.size()
		_counter_label.add_theme_color_override("font_color", UiTheme.ACCENT_HOT if _selected.size() == 3 else HudFx.C_TEXT)
	if _points_label != null:
		_points_label.text = "Осталось очков: %d" % remaining
		_points_label.add_theme_color_override("font_color", UiTheme.ACCENT_HOT if remaining > 0 else UiTheme.MOSS_HOT)
	var err: String = _validate_selection_text()
	if _start_btn != null:
		_start_btn.disabled = err != ""
	if _error2 != null:
		_error2.text = err
	if _step2_hint != null:
		_step2_hint.text = ("Отряд собран · можно выступать" if err == "" else "")


func _validate_selection_text() -> String:
	if _selected.size() != 3:
		return "Выберите ровно 3 колонистов (сейчас %d)." % _selected.size()
	var remain: int = 0
	for cid: String in _selected:
		remain += maxi(0, _free_points_of(cid) - _points_spent(cid))
	if remain > 0:
		return "Распределите все свободные очки навыков у выбранных: осталось %d." % remain
	return ""


func get_selection() -> Dictionary:
	var picks: Array = []
	for cid: String in _selected:
		picks.append({"id": cid, "alloc": (_alloc.get(cid, {}) as Dictionary).duplicate(true)})
	return {"seed": int(_settings.world_seed) if _settings != null else 0, "save_name": _name_edit.text.strip_edges() if _name_edit != null else "", "settings": _read_settings().to_dict(), "picks": picks}


func _validate_selection() -> Dictionary:
	var sel: Dictionary = get_selection()
	if _roster_script != null and _roster_script.has_method("validate"):
		var res: Variant = _roster_script.call("validate", sel, data)
		if res is Dictionary:
			return res as Dictionary
	return {"ok": _validate_selection_text() == "", "reason": _validate_selection_text()}


func _build_setup_from_fallback(sel: Dictionary) -> Dictionary:
	var cols: Array = []
	for pick: Dictionary in (sel.get("picks", []) as Array):
		var cid: String = String(pick.get("id", ""))
		var alloc: Dictionary = (pick.get("alloc", {}) as Dictionary).duplicate(true)
		for c: Dictionary in _candidates:
			if String(c.get("id", "")) == cid:
				var cc: Dictionary = c.duplicate(true)
				var sk: Dictionary = (cc.get("skills", {}) as Dictionary).duplicate(true)
				for k: Variant in alloc.keys():
					sk[String(k)] = int(sk.get(String(k), 0)) + int(alloc[k])
				cc["skills"] = sk
				cc["alloc"] = alloc
				cols.append(cc)
				break
	return {"save_name": String(sel.get("save_name", "")), "seed": int(sel.get("seed", 0)), "settings": (sel.get("settings", {}) as Dictionary).duplicate(true), "colonists": cols}


func _on_start_pressed() -> void:
	# Вкладки можно переключать без заполнения имени — тогда ошибка шага 1
	# показывается только здесь, при попытке начать игру.
	var err1: String = _validate_step1()
	_error1.text = err1
	if err1 != "":
		_error2.text = err1
		return
	var err: String = _validate_selection_text()
	if err != "":
		_error2.text = err
		return
	var sel: Dictionary = get_selection()
	var setup: Dictionary = {}
	if _roster_script != null and _roster_script.has_method("to_setup"):
		var v: Dictionary = _validate_selection()
		if not bool(v.get("ok", false)):
			_error2.text = "Не удалось собрать стартовую тройку: " + String(v.get("reason", "проверьте выбор"))
			return
		var res: Variant = _roster_script.call("to_setup", sel, data)
		if res is Dictionary:
			setup = (res as Dictionary).duplicate(true)
	if setup.is_empty():
		setup = _build_setup_from_fallback(sel)
	if setup.is_empty():
		_error2.text = "Не удалось собрать данные старта. Попробуйте перегенерировать кандидатов."
		return
	setup["save_name"] = String(sel.get("save_name", ""))
	setup["seed"] = int(sel.get("seed", 0))
	setup["settings"] = (sel.get("settings", {}) as Dictionary).duplicate(true)
	_start_btn.disabled = true
	_start_btn.text = "Создаём колонию…"
	start_requested.emit(setup)


# ---------------------------------------------------------------- Мелкие виджеты

func _spin(lo: float, hi: float, step: float, decimals: int) -> SpinBox:
	var sp: SpinBox = SpinBox.new()
	sp.min_value = lo
	sp.max_value = hi
	sp.step = step
	sp.rounded = decimals == 0
	sp.custom_minimum_size = Vector2(120, 30)
	sp.add_theme_font_size_override("font_size", 13)
	sp.add_theme_icon_override("updown", UiTheme.spin_arrows_icon())
	return sp


func _grid_spin(grid: GridContainer, title: String, value: float, lo: float, hi: float, step: float, decimals: int, tip: String) -> SpinBox:
	var l: Label = UiTheme.label(title, 12, HudFx.C_TEXT)
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(l)
	var sp: SpinBox = _spin(lo, hi, step, decimals)
	sp.value = value
	sp.tooltip_text = tip
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(sp)
	return sp


func _small_button(text_value: String, width: float, tip: String = "") -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 30)
	b.add_theme_font_size_override("font_size", 12)
	HudFx.outline_button(b, 12)
	HudFx.wire_button(b)
	return b


func _footer_button(text_value: String, width: float, accent: bool) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 42)
	b.add_theme_font_size_override("font_size", 14)
	if accent:
		HudFx.accent_button(b, 14)
	else:
		HudFx.outline_button(b, 14)
	HudFx.wire_button(b)
	return b
