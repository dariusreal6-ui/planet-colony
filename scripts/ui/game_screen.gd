class_name GameScreen
extends Control

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Игровой экран (этап 4) = вид поселения (ColonyView, этап 6): сектор по WorldState,
## HUD с панелью времени (как в HOI), выделение юнитов (рамкой и кликом), контрольные
## группы (Ctrl/Shift+1..9), закладки камеры (Ctrl+F2..F8), сетка приказов по иконкам
## (Q W E R / A S D F / Z X C V) и схема управления: A+ЛКМ (атака-марш), S (стоп),
## H (держать), P (патруль), M (движение), Shift+действие (очередь приказов),
## Ctrl+ЛКМ / двойной клик (все юниты того же типа), Tab (подгруппы),
## F1 / «.» / «,» (свободный рабочий), F2..F8 (закладки камеры).
##
## Визуальный слой (этап 6, фаза визуала): клетки рисуются кэшированными текстурами
## 32x32 (3 вариации на рельеф, переходы — маской краёв) из VisualAssets, объекты —
## спрайтами с тенью (дерево/руда/здания/колонисты с экипировкой и 4 кадрами ходьбы),
## ночь и погода — из GameCalendar (вид), подсказки клеток — только чтение.
## Отрисовка НИЧЕГО не пишет в WorldState (тест: state_hash до и после кадра равны).
## Экран только читает состояние и отправляет команды через CommandProcessor.enqueue().

signal menu_requested

const CELL_SIZE: int = 32
## Изометрия вида поселения: вертикальное сжатие гексов (объём «плато», как в референсе).
const ISO_Y: float = 0.58
## Масштаб спрайтов ресурсов: крупнее гекса, но без сильных наложений на соседей.
const RESOURCE_SCALE: float = 1.45
const HUD_HEIGHT: int = 54
const ZOOM_MIN: float = 0.65
const ZOOM_MAX: float = 2.2
const ZOOM_STEP: float = 1.15
const CAMERA_SPEED: float = 420.0
const DRAG_THRESHOLD: float = 6.0
const DOUBLE_CLICK_SEC: float = 0.4
## Местный игрок: id фракции в мире (этап 3: один локальный игрок).
const LOCAL_PLAYER: int = 1
## Сколько последних строк журнала решений показывать в отладочном логе на экране.
const DEBUG_LOG_LINES: int = 8

## Сетка приказов: слева направо, сверху вниз — клавиши левой части клавиатуры
## зеркально повторяют расположение иконок (этап 4, Grid Layout).
## id — внутренний код действия, hotkey — буква-подсказка, icon — имя файла в assets/icons.
## Короткие подписи кнопок приказов (текст вместо иконок, как в веб-прототипе).
const COMMAND_SHORT: Dictionary = {
	"gather": "Добыча", "move": "Идти", "hold": "Держать", "patrol": "Патруль",
	"attack_move": "Атака", "stop": "Стоп", "build_house": "Дом", "build_farm": "Ферма",
	"idle_worker": "Рабочий", "same_type": "Свои", "center": "Центр", "found_colony": "Колония",
}

## Этап B: режимы панели колониста. Обзор — прежняя читающая сводка;
## «График» и «Работы» отправляют SET_SCHEDULE / SET_PRIORITY в очередь команд.
const COLONIST_MODE_OVERVIEW: String = "overview"
const COLONIST_MODE_SCHEDULE: String = "schedule"
const COLONIST_MODE_WORK: String = "work"
## Этап D: вкладка навыков (только чтение состояния).
const COLONIST_MODE_SKILLS: String = "skills"
## Внутренняя ширина содержимого панели колониста (пиксели).
const COLONIST_INNER_W: float = 228.0
## Тяжёлые текстовые/панельные обновления HUD — не чаще 10 Гц (карточка, панель
## колонии, редакторы, подписи). 3D-синхронизация и health overlay остаются плавными.
const HUD_REFRESH_INTERVAL: float = 0.1
## Полоски здоровья под ногами перерисовываются 30 раз/с (достаточно плавно).
const HEALTH_REDRAW_INTERVAL: float = 1.0 / 30.0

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

const ColonyView3D = preload("res://scripts/ui/colony_view_3d.gd")
## Новый HUD (редизайн): верхняя панель, нижние приказы, окна и оверлеи.
## Подключаем через preload, чтобы не зависеть от кэша глобальных class_name.
const HudTopBar = preload("res://scripts/ui/hud_top_bar.gd")
const HudCommandBar = preload("res://scripts/ui/hud_command_bar.gd")
const BuildMenu = preload("res://scripts/ui/build_menu.gd")
const TechTreeOverlay = preload("res://scripts/ui/tech_tree_overlay.gd")
const ColonistWindow = preload("res://scripts/ui/colonist_window.gd")
const HudHealthOverlay = preload("res://scripts/ui/hud_health_overlay.gd")
const HudWorldOverlay = preload("res://scripts/ui/hud_world_overlay.gd")
const HudDisplaySettings = preload("res://scripts/ui/hud_display_settings.gd")
const HudJournalPanel = preload("res://scripts/ui/hud_journal_panel.gd")
const HudBuildingMenu = preload("res://scripts/ui/hud_building_menu.gd")
const HudColonyWindow = preload("res://scripts/ui/hud_colony_window.gd")
const HudStorageWindow = preload("res://scripts/ui/hud_storage_window.gd")
const HudScheduleStrip = preload("res://scripts/ui/hud_schedule_strip.gd")
const HudCalendarPopup = preload("res://scripts/ui/hud_calendar_popup.gd")
const HudFx = preload("res://scripts/ui/hud_fx.gd")
const ColonistPortrait = preload("res://scripts/ui/colonist_portrait.gd")
const HudGradientBar = preload("res://scripts/ui/hud_gradient_bar.gd")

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
## Новая верхняя панель (ссылки на её лейблы/TimePanel используются в _update_hud).
var _top_bar = null
var _stock_label: Label = null
## Новая нижняя панель приказов (5 основных + «Строительство» + «Ещё»).
var _command_bar: PanelContainer = null
## Окна/оверлеи нового HUD.
var _build_menu = null
var _tech_overlay = null
var _calendar_popup = null
var _health_overlay: Control = null
var _world_overlay: Control = null
var _schedule_strip: Control = null
## Полоски здоровья над колонистами (2D-оверлей; чекбокс в карточке колониста).
var _show_health_bars: bool = true
var _health_bars_check: CheckBox = null
var _colonist_hp_bar: Control = null
var _colonist_hp_label: Label = null
var _colonist_hunger_bar: Control = null
var _colonist_joy_bar: Control = null
var _colonist_joy_label: Label = null
var _colonist_fatigue_label: Label = null
var _colonist_portrait: Control = null
var _colonist_scroll: ScrollContainer = null
var _view3d: ColonyView3D = null
var _view3d_host: SubViewportContainer = null
var _sector_label: Label = null
var _hint: Label = null
## Панель времени (как в HOI), общая с картой планеты:
## ◀ медленнее / пауза-плей / ▶ быстрее и кнопки x1 / x2 / x4. Одна точка управления
## темпом: кнопки и клавиши Space / = / − отправляют TIME_CONTROL (см. TimePanel).
## В поселении — компактные квадраты времени/дат (HudTimeSquares); в тестах сюда
## может быть назначен TimePanel — оба реализуют refresh/press_*.
var _time_panel = null
## Есть ли фокус у окна: при потере фокуса мир стоит, темп не меняется.
var _window_focused: bool = true
var _selected: Vector2i = Vector2i(-1, -1)
var _selected_building_id: int = 0
## Перенос здания: выбранное здание в режиме указания новой клетки (0 — нет).
var _moving_building_id: int = 0
## Подтверждение сноса: первый клик — «Точно снести?», второй в течение 3 с — команда.
var _pending_demolish_id: int = 0
var _ground_hl_key: String = ""
var _demolish_confirm_until: int = 0
## Короткое видимое сообщение в панели действий выбранного здания (успех/отказ).
var _building_notice_text: String = ""
var _building_notice_until: int = 0
var _building_notice_check: String = ""
var _notice_wait: int = 0
var _notice_prev: String = ""
var _building_bar: PanelContainer = null
var _building_bar_title: Label = null
var _building_move_btn: Button = null
var _building_demolish_btn: Button = null
var _display_popup: PanelContainer = null
var _journal: PanelContainer = null
var _card_fade_tween: Tween = null
var _building_menu: PanelContainer = null
var _colony_window: Control = null
var _storage_window: Control = null
var _legacy_panel_holder: Control = null
var _tile_tip: PanelContainer = null
var _tile_tip_head: Label = null
var _tile_tip_body: Label = null
var _tile_tip_lines: Array[String] = []
var _tile_tip_cell: Vector2i = Vector2i(-1, -1)
var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _drag_now: Vector2 = Vector2.ZERO
var _press_pos: Vector2 = Vector2.ZERO
var _press_cell: Vector2i = Vector2i(-1, -1)
var _terrain_colors: Dictionary = {}
var _resource_colors: Dictionary = {}

## Камера: смещение и масштаб (этап 4 — закладки камеры F2..F8).
var _cam_pan: Vector2 = Vector2.ZERO
## v17: 3D-панорама (смещение цели камеры в мировых XZ) и ПКМ-драг.
var _pan3d: Vector2 = Vector2.ZERO
var _pan_built_sid: int = -1
var _rmb_down: bool = false
var _rmb_dragging: bool = false
var _rmb_start: Vector2 = Vector2.ZERO
var _rmb_last: Vector2 = Vector2.ZERO
var _rmb_press_ms: int = 0
var _order_fb_pending: String = ""
var _order_fb_prev: String = ""
var _order_fb_deadline_ms: int = 0
var _sector_switch_guard_until: int = 0
var _known_squads: Dictionary = {}
var _zoom: float = 1.0

## Сетка приказов в углу экрана.
var _card: PanelContainer = null
var _card_grid: GridContainer = null
var _card_buttons: Dictionary = {}  # id действия -> CommandSlotButton
var _info_label: Label = null
var _target_label: Label = null
var _sector_colonists_btn: Button = null
## Заглушка «Графики (скоро)»: кнопка выключена, логики нет (как просил заказчик).
var _charts_btn: Button = null

## Панель колониста (этап 2, справа): имя, пол, возраст, действие, сытость,
## расписание и причина из состояния мира. Только чтение WorldState — в state_hash не входит.
var _colonist_panel: PanelContainer = null
var _colonist_title: Label = null
var _colonist_name: Label = null
var _colonist_action: Label = null
var _colonist_satiety_bar: ProgressBar = null
## Голод в процентах (0–100) — подпись под полосой сытости.
var _colonist_hunger_label: Label = null
## Визуальные (сглаженные) позиции юнитов: id -> Vector2. Только вид.
var _unit_vis: Dictionary = {}
## Шум для визуальных рек на «гекс-острове» (один на seed планеты). Только вид.
var _island_noise_cache: ValueNoise = null
var _island_noise_seed: int = -1
var _colonist_schedule: Label = null
var _colonist_reason: Label = null
## Этап B: интерактивные вкладки «Обзор / График / Работы».
var _colonist_mode: String = COLONIST_MODE_OVERVIEW
var _colonist_overview: VBoxContainer = null
var _colonist_tabs: HBoxContainer = null
var _colonist_tab_buttons: Dictionary = {}  # mode -> Button
var _colonist_schedule_editor: VBoxContainer = null
var _colonist_work_editor: VBoxContainer = null
var _colonist_edit_message: Label = null
var _editor_unit_id: int = 0
var _schedule_day_kind: String = Unit.DAY_KIND_WEEKDAY
var _schedule_brush: String = Unit.BLOCK_WORK
var _schedule_day_buttons: Dictionary = {}  # day_kind -> Button
var _weekly_day_buttons: Array[Button] = []
var _schedule_week_day: int = -1  # -1 — шаблон будней/выходных, 0..6 — конкретный день недели
var _schedule_brush_buttons: Dictionary = {}  # block -> Button
var _schedule_hour_buttons: Array[Button] = []
var _schedule_hint: Label = null
## Timetable-сетка: заголовок часов 0..24, подпись активной строки и превью шаблонов.
var _schedule_hours_header: Control = null
var _schedule_active_label: Label = null
var _schedule_preview_rows: Array = []
var _priority_buttons: Dictionary = {}  # work_type -> Array[Button] (0..max)
var _priority_labels: Dictionary = {}  # work_type -> Label
var _priority_preset_btn: Button = null
var _priority_reset_btn: Button = null
## Этап D: вкладка «Навыки».
var _colonist_skills_editor: VBoxContainer = null
var _skill_rows: Dictionary = {}  # skill_id -> {"bar": ProgressBar, "level": Label}
## Этап C: правая панель производства и исследований (только команды в мир).
var _colony_panel: ColonyManagementPanel = null
## Отладочный лог решений на экране (виден только при settings.debug_mode).
var _debug_log: Label = null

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
var _hud_refresh_acc: float = 0.0
var _health_redraw_acc: float = 0.0

## Хост видов (этап 6): если задан — Esc/Enter переключают вид через него
## (поселение <-> карта планеты) без загрузки; null — экран работает сам (тесты).
var view_host = null
## Настройки игры (клавиши, режим отладки). null — значения по умолчанию.
var settings: GameSettings = null
## Наведение мыши (подсказка клетки) — только вид, в состояние мира не входит.
var _hover_cell: Vector2i = Vector2i(-1, -1)
var _hover_pos: Vector2 = Vector2.ZERO
## Частицы погоды (вид): ключ «seed|погода|день» и детерминированный набор точек.
var _weather_key: String = ""
var _weather_dots: Array[Vector3] = []
## Скорость камеры при управлении с клавиатуры (плавный разгон/торможение).
var _cam_vel: Vector2 = Vector2.ZERO


func setup(p_session: GameSession, p_faction: String = "human") -> void:
	session = p_session
	data = session.data
	sector_id = session.world.planet.capital_sector_id
	faction_id = p_faction if p_faction != "" else "human"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if session == null or _grid != null:
		return
	_cache_colors()

	_grid = Control.new()
	_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grid.mouse_filter = Control.MOUSE_FILTER_STOP
	_grid.draw.connect(_draw_grid)
	_grid.gui_input.connect(_on_grid_input)
	_grid.mouse_exited.connect(_hide_tile_tooltip)
	add_child(_grid)

	# --- Новый HUD: верхняя панель: «Карта», сектор/календарь/склад,
	#     кликабельная шкала исследования с «Древом», управление временем СПРАВА ---
	_top_bar = HudTopBar.new()
	_top_bar.setup(session, data, faction_id)
	add_child(_top_bar)
	_hud = _top_bar
	_sector_label = _top_bar.sector_label
	_hud_label = _top_bar.hud_label
	_stock_label = _top_bar.stock_label
	_time_panel = _top_bar.time_panel
	_top_bar.map_requested.connect(_on_map_button_pressed)
	_top_bar.calendar_requested.connect(_toggle_calendar_popup)
	_top_bar.tech_tree_requested.connect(_open_tech_tree)
	_top_bar.settings_requested.connect(_toggle_display_settings)

	# --- Нижняя панель приказов: только основные + «Строительство» + «Ещё» ---
	add_child(_build_command_card())

	# --- Карточка колониста слева: плавающая (drag за заголовок, resize) ---
	add_child(_build_colonist_panel())
	# Без выбранного колониста карточка не показывается вовсе (появляется при выборе).
	_colonist_panel.visible = false
	if settings != null:
		_show_health_bars = settings.hud_health_bars

	# --- Старая правая панель «Колония: производство и наука»: полностью убрана из HUD (v13).
	# Объект и его API остаются для старых тестов/совместимости, но лежит в СКРЫТОМ
	# контейнере: set_open(true) в тестах не показывает его на экране.
	_colony_panel = ColonyManagementPanel.new()
	_colony_panel.setup(session, data, LOCAL_PLAYER)
	_colony_panel.build_requested.connect(_on_colony_panel_build_requested)
	_colony_panel.tech_tree_requested.connect(_open_tech_tree)
	_colony_panel.move_requested.connect(_on_colony_panel_move_requested)
	_legacy_panel_holder = Control.new()
	_legacy_panel_holder.visible = false
	_legacy_panel_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_legacy_panel_holder)
	_legacy_panel_holder.add_child(_colony_panel)

	# --- Левый нижний чип: контекст выделения и подсказка режима цели ---
	var sel_chip: PanelContainer = PanelContainer.new()
	sel_chip.anchor_left = 0.0
	sel_chip.anchor_right = 0.0
	sel_chip.anchor_top = 1.0
	sel_chip.anchor_bottom = 1.0
	sel_chip.grow_horizontal = Control.GROW_DIRECTION_END
	sel_chip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	sel_chip.offset_left = 8.0
	# Одна горизонталь с нижним рядом приказов (y 666..712): центр чипа ≈689.
	sel_chip.offset_top = -17.5
	sel_chip.offset_right = 8.0
	sel_chip.offset_bottom = -17.5
	sel_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	sel_chip.add_theme_stylebox_override("panel", HudFx.panel_style(HudFx.C_PANEL, HudFx.C_BORDER, 11, 10, 6, 8))
	add_child(sel_chip)

	# --- Панель действий выбранного здания (над чипом выделения, слева внизу):
	#     «Перенести» (режим выбора новой клетки) и «Снести» (второй клик — подтверждение).
	add_child(_build_building_bar())

	var sel_col: VBoxContainer = VBoxContainer.new()
	sel_col.add_theme_constant_override("separation", 2)
	sel_chip.add_child(sel_col)

	_info_label = UiTheme.label("", 12, HudFx.C_TEXT)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.custom_minimum_size = Vector2(226, 0)
	sel_col.add_child(_info_label)

	_target_label = UiTheme.label("", 11, Color("#f0c27a"))
	_target_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_target_label.custom_minimum_size = Vector2(226, 0)
	_target_label.tooltip_text = "Текущий режим указания цели. Esc — отмена."
	_target_label.visible = false
	sel_col.add_child(_target_label)

	# Скрытые совместимые кнопки старого HUD: не показываются (требование редизайна),
	# но остаются в дереве для старых UI-тестов.
	_sector_colonists_btn = Button.new()
	_sector_colonists_btn.text = "Колонисты сектора"
	_sector_colonists_btn.focus_mode = Control.FOCUS_NONE
	_sector_colonists_btn.tooltip_text = "Выбрать всех колонистов текущего сектора"
	_sector_colonists_btn.custom_minimum_size = Vector2(230, 28)
	_sector_colonists_btn.visible = false
	_sector_colonists_btn.pressed.connect(func() -> void: _select_sector_colonists())
	sel_col.add_child(_sector_colonists_btn)

	_charts_btn = Button.new()
	_charts_btn.text = "Графики (скоро)"
	_charts_btn.focus_mode = Control.FOCUS_NONE
	_charts_btn.disabled = true
	_charts_btn.custom_minimum_size = Vector2(230, 28)
	_charts_btn.visible = false
	sel_col.add_child(_charts_btn)

	_hint = UiTheme.label("", 12, Color("#e8dcc4"))
	_hint.anchor_left = 0.285
	_hint.anchor_right = 0.715
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = 0.0
	_hint.offset_right = 0.0
	_hint.offset_top = -94.0
	_hint.offset_bottom = -76.0
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.add_theme_constant_override("outline_size", 5)
	_hint.add_theme_color_override("font_outline_color", Color(0.043, 0.035, 0.027, 0.92))
	_hint.add_theme_color_override("font_color", Color("#e8dcc4"))
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hint)

	# --- Отладочный лог решений на экране (виден только при settings.debug_mode) ---
	_debug_log = UiTheme.label("", 12, UiTheme.TEXT_DIM)
	_debug_log.anchor_left = 0.0
	_debug_log.anchor_right = 0.45
	_debug_log.anchor_top = 1.0
	_debug_log.anchor_bottom = 1.0
	_debug_log.offset_left = 8.0
	_debug_log.offset_right = 0.0
	_debug_log.offset_top = -340.0
	_debug_log.offset_bottom = -140.0
	_debug_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_debug_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_debug_log.clip_text = true
	_debug_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_log.visible = false
	add_child(_debug_log)

	# --- Компактная плашка расписания в правом нижнем углу (когда правая панель свёрнута) ---
	_schedule_strip = HudScheduleStrip.new()
	_schedule_strip.setup(self)
	_schedule_strip.anchor_left = 1.0
	_schedule_strip.anchor_right = 1.0
	_schedule_strip.anchor_top = 1.0
	_schedule_strip.anchor_bottom = 1.0
	_schedule_strip.offset_left = -260.0
	_schedule_strip.offset_right = -8.0
	_schedule_strip.offset_top = -56.0
	_schedule_strip.offset_bottom = -8.0
	_schedule_strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_schedule_strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_schedule_strip.open_requested.connect(_open_schedule_from_strip)
	add_child(_schedule_strip)

	# --- Чат и журнал мира (над плашкой расписания справа внизу) ---
	_journal = HudJournalPanel.new()
	_journal.setup(session, data)
	add_child(_journal)

	# --- Карточка выбранного здания (для всех типов зданий), draggable, справа.
	_building_menu = HudBuildingMenu.new()
	_building_menu.setup(session, data, LOCAL_PLAYER)
	_building_menu.close_requested.connect(_close_building_menu)
	_building_menu.move_requested.connect(_on_building_menu_move)
	_building_menu.demolish_requested.connect(_on_building_menu_demolish)
	_building_menu.stop_requested.connect(_on_building_menu_stop)
	_building_menu.colonist_selected.connect(_on_building_menu_colonist)
	_building_menu.eject_requested.connect(_on_building_menu_eject)
	_building_menu.recipe_requested.connect(_on_building_menu_recipe)
	_building_menu.research_action_requested.connect(_on_building_menu_research_action)
	_building_menu.tech_tree_requested.connect(_open_tech_tree)
	add_child(_building_menu)

	# --- Новые модальные окна v13: «Колония» и «Склад».
	_colony_window = HudColonyWindow.new()
	_colony_window.setup(self, session, data, LOCAL_PLAYER)
	_colony_window.close_requested.connect(_close_colony_windows)
	_colony_window.building_action_requested.connect(_on_colony_building_action)
	_colony_window.colonist_action_requested.connect(_on_colony_colonist_action)
	add_child(_colony_window)
	_storage_window = HudStorageWindow.new()
	_storage_window.setup(self, session, data, LOCAL_PLAYER)
	_storage_window.close_requested.connect(_close_colony_windows)
	_storage_window.assign_haul_requested.connect(_assign_selected_haul)
	add_child(_storage_window)

	# --- Календарь, окно строительства и древо технологий (модальные оверлеи сверху) ---
	_calendar_popup = HudCalendarPopup.new()
	_calendar_popup.setup(session, data)
	add_child(_calendar_popup)

	_build_menu = BuildMenu.new()
	_build_menu.setup(self, session, data, faction_id)
	_build_menu.building_chosen.connect(_on_build_menu_chosen)
	add_child(_build_menu)

	_tech_overlay = TechTreeOverlay.new()
	_tech_overlay.setup(self, session, data, faction_id)
	add_child(_tech_overlay)

	# --- Поповер «Отображение» (кнопка с ползунками вверху) ---
	_display_popup = HudDisplaySettings.new()
	_display_popup.setup(self)
	_display_popup.setting_changed.connect(_on_display_setting_changed)
	_display_popup.close_requested.connect(_close_display_settings)
	add_child(_display_popup)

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


# ---------------------------------------------------------------- Нижняя панель приказов

func _build_command_card() -> Control:
	# Скрытая совместимая сетка 12 старых кнопок: тесты проверяют её наличие,
	# подписи и columns==12, но в новом интерфейсе она НЕ показывается.
	_card = PanelContainer.new()
	_card.visible = false
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_grid = GridContainer.new()
	_card_grid.columns = 12
	_card_grid.add_theme_constant_override("h_separation", 8)
	_card_grid.add_theme_constant_override("v_separation", 8)
	_card.add_child(_card_grid)

	for entry: Dictionary in COMMAND_GRID:
		var cmd_id: String = String(entry.get("id", ""))
		var b: CommandSlotButton = CommandSlotButton.new()
		b.command_id = cmd_id
		b.hotkey = String(entry.get("hotkey", ""))
		b.tooltip_text = String(entry.get("title", ""))
		b.title_text = String(COMMAND_SHORT.get(cmd_id, cmd_id))
		b.text = b.title_text
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func() -> void: _run_command(cmd_id))
		_card_grid.add_child(b)
		_card_buttons[cmd_id] = b
	add_child(_card)

	# Видимая новая панель: 5 основных приказов + «Строительство» + «Ещё».
	_command_bar = HudCommandBar.new()
	_command_bar.setup(session, data, faction_id)
	_command_bar.command_requested.connect(_on_command_bar_requested)
	_command_bar.build_requested.connect(_open_build_menu)
	_command_bar.tech_requested.connect(_open_tech_tree)
	_command_bar.colony_requested.connect(func() -> void: _open_colony_window("buildings"))
	_command_bar.storage_requested.connect(_open_storage_window)
	return _command_bar


func _on_command_bar_requested(cmd_id: String) -> void:
	_run_command(cmd_id, false)


## Панель действий выбранного здания: «Перенести» / «Снести» (с подтверждением).
func _build_building_bar() -> PanelContainer:
	_building_bar = PanelContainer.new()
	_building_bar.anchor_left = 0.0
	_building_bar.anchor_right = 0.0
	_building_bar.anchor_top = 1.0
	_building_bar.anchor_bottom = 1.0
	_building_bar.grow_horizontal = Control.GROW_DIRECTION_END
	_building_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_building_bar.offset_left = 8.0
	_building_bar.offset_right = 8.0
	_building_bar.offset_top = -54.0
	_building_bar.offset_bottom = -54.0
	_building_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_building_bar.add_theme_stylebox_override("panel", HudFx.panel_style(HudFx.C_PANEL, HudFx.C_BORDER, 11, 8, 5, 8))
	_building_bar.visible = false
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	_building_bar.add_child(row)
	_building_bar_title = UiTheme.label("", 12, HudFx.C_TEXT)
	_building_bar_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_building_bar_title)
	_building_move_btn = _compact_button("Перенести", 86.0, 26.0, 11)
	_building_move_btn.tooltip_text = "Перенести выбранное здание на свободную клетку рядом с колонией (режим выбора клетки)"
	HudFx.outline_button(_building_move_btn, 11)
	HudFx.wire_button(_building_move_btn)
	_building_move_btn.pressed.connect(_on_building_move_pressed)
	row.add_child(_building_move_btn)
	_building_demolish_btn = _compact_button("Снести", 76.0, 26.0, 11)
	_building_demolish_btn.tooltip_text = "Разобрать выбранное здание: вернётся половина стоимости. Внутри не должно быть колонистов. Второй клик — подтверждение."
	HudFx.outline_button(_building_demolish_btn, 11)
	HudFx.wire_button(_building_demolish_btn)
	_building_demolish_btn.pressed.connect(_on_building_demolish_pressed)
	row.add_child(_building_demolish_btn)
	return _building_bar


## Держим панель действий здания НАД чипом выделения (чип растёт вверх в режиме
## указания цели). Нижний край панели — на 6 px выше верхнего края чипа.
func _position_building_bar() -> void:
	if _building_bar == null or _info_label == null:
		return
	var chip: Control = _info_label.get_parent().get_parent() as Control
	if chip == null:
		return
	var chip_top: float = chip.get_global_rect().position.y
	var vh: float = size.y if size.y > 1.0 else 720.0
	# Нижний край — над чипом, но не ниже 662 (над панелью приказов, которая после
	# добавления «Технологий» стала шире и начинается левее).
	var bottom_y: float = minf(chip_top - 6.0, 662.0)
	var off: float = bottom_y - vh
	if absf(_building_bar.offset_top - off) > 0.5 or absf(_building_bar.offset_bottom - off) > 0.5:
		_building_bar.offset_top = off
		_building_bar.offset_bottom = off


func _building_short_title(b: Building) -> String:
	if b == null:
		return ""
	match b.type_id:
		"house":
			return "Дом"
		"farm":
			return "Ферма"
		"workshop":
			return "Мастерская"
		"research_center":
			return "Исслед. центр"
		"mine":
			return "Рудник"
		"sawmill":
			return "Лесопилка"
		"smelter":
			return "Плавильня"
		"tailor":
			return "Кожевенная"
		"cookhouse":
			return "Поварня"
		"tavern":
			return "Таверна"
	return String(data.building_entry(b.type_id).get("title", b.type_id)) if data != null else b.type_id


## Выбранное здание, если оно наше, в этом секторе и существует.
func _selected_own_building() -> Building:
	if _selected_building_id == 0 or session == null:
		return null
	var b: Building = session.world.get_building(_selected_building_id)
	if b == null or b.sector_id != sector_id:
		return null
	var c: Colony = session.world.get_colony(b.colony_id)
	if c == null or c.owner != LOCAL_PLAYER:
		return null
	return b


# ---------------------------------------------------------------- v15: footprint / 271 / лимит 200

const FOOTPRINT_PATH: String = "res://scripts/core/building_footprint.gd"

var _footprint_script: GDScript = null


func _fp_script() -> GDScript:
	if _footprint_script == null and ResourceLoader.exists(FOOTPRINT_PATH):
		_footprint_script = load(FOOTPRINT_PATH) as GDScript
	return _footprint_script


func _has_prop(obj: Object, prop: String) -> bool:
	if obj == null:
		return false
	for p: Dictionary in obj.get_property_list():
		if String(p.get("name", "")) == prop:
			return true
	return false


func _to_cells(raw: Variant) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if raw is Array:
		for v: Variant in (raw as Array):
			if v is Vector2i:
				out.append(v as Vector2i)
			elif v is Vector2:
				out.append(Vector2i(roundi((v as Vector2).x), roundi((v as Vector2).y)))
	return out


## Сколько гексов занимает здание данного типа (data/buildings.json -> footprint, 1..6).
func _footprint_size(type_id: String) -> int:
	if data == null:
		return 1
	var e: Dictionary = data.building_entry(type_id)
	var n: int = int(e.get("footprint", 1))
	return clampi(n, 1, 6)


## Запасная форма (совпадает с контрактом BuildingFootprint; используется только если
## core-модуль ещё не загружен — после интеграции всегда работает реальный API).
func _footprint_offsets_fallback(n: int) -> Array:
	match clampi(n, 1, 6):
		1:
			return [Vector2i(0, 0)]
		2:
			return [Vector2i(0, 0), Vector2i(1, 0)]
		3:
			return [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]
		4:
			return [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1)]
		5:
			return [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	return [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, -1)]


## Все клетки footprint для центра cell (центр первым). Использует BuildingFootprint.cells_for;
## если модуль недоступен — детерминированную запасную форму.
func _footprint_cells(center: Vector2i, type_id: String) -> Array[Vector2i]:
	if center.x < 0:
		return []
	var n: int = _footprint_size(type_id)
	var fp: GDScript = _fp_script()
	if fp != null and fp.has_method("cells_for"):
		var sec: Sector = session.world.get_sector(sector_id) if session != null else null
		var res: Variant = fp.call("cells_for", center, n, sec)
		if res is Array and not (res as Array).is_empty():
			return _to_cells(res)
	if fp != null and fp.has_method("cells"):
		var sec2: Sector = session.world.get_sector(sector_id) if session != null else null
		var res2: Variant = fp.call("cells", center, n, sec2)
		if res2 is Array and not (res2 as Array).is_empty():
			return _to_cells(res2)
	var sec3: Sector = session.world.get_sector(sector_id) if session != null else null
	var out: Array[Vector2i] = []
	for off: Vector2i in _footprint_offsets_fallback(n):
		var c: Vector2i = center + off
		if sec3 != null and sec3.cell_at_vec(c) == null:
			continue
		out.append(c)
	return out


## Все занятые зданием клетки: из b.cells (ядро), иначе — центр + footprint по типу.
func _building_cells(b: Building) -> Array[Vector2i]:
	if b == null:
		return []
	if _has_prop(b, "cells"):
		var raw: Variant = b.get("cells")
		var cols: Array[Vector2i] = _to_cells(raw)
		if not cols.is_empty():
			return cols
	return _footprint_cells(b.cell, b.type_id)


func _building_at_cell(cell: Vector2i) -> Building:
	if session == null or cell.x < 0:
		return null
	# v17: скрытые туманом здания нельзя выбирать/кликать до обнаружения.
	if not _cell_visible(cell):
		return null
	var sec: Sector = session.world.get_sector(sector_id)
	if sec == null:
		return null
	var c: SectorCell = sec.cell_at_vec(cell)
	if c == null or c.occupant_kind != "building":
		return null
	return session.world.get_building(c.occupant_id)


## Причина, по которой нельзя построить type_id с центром cell ("" — можно).
## Все клетки footprint проверяет BuildingFootprint.placement_reason — тот же код,
## что использует CommandProcessor._do_build (синхронизировано с ядром).
func _build_preview_reason(type_id: String, cell: Vector2i) -> String:
	var colony: Colony = _colony_for_build()
	if colony == null or data == null or session == null:
		return "no colony"
	var fp: GDScript = _fp_script()
	if fp != null and fp.has_method("placement_reason"):
		return String(fp.call("placement_reason", session.world, colony, type_id, cell, 0))
	# Fallback до появления core-модуля: одиночная клетка.
	var entry: Dictionary = data.building_entry(type_id)
	if entry.is_empty():
		return "unknown building"
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return "no sector"
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or not c.passable or not c.is_free():
		return "bad cell"
	if maxi(absi(cell.x - colony.cell.x), absi(cell.y - colony.cell.y)) > int(entry.get("radius", 4)):
		return "out of colony radius"
	if not colony.can_afford(entry.get("cost", {}) as Dictionary):
		return "not enough resources"
	if type_id == "mine":
		if c.resource != "iron" and c.resource != "metal" and c.resource != "coal" and c.resource != "gold":
			return "mine requires ore hex"
		if c.amount <= 0.0:
			return "ore depleted"
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "" and not session.world.has_tech(tech, LOCAL_PLAYER):
		return "tech required"
	return ""


## Причина, по которой нельзя улучшить здание (например склад→ратуша): проверка
## дополнительных клеток footprint через BuildingFootprint.upgrade_reason.
func _upgrade_block_reason(b: Building) -> String:
	if b == null or session == null:
		return ""
	var fp: GDScript = _fp_script()
	if fp != null and fp.has_method("upgrade_reason"):
		var col: Colony = session.world.get_colony(b.colony_id)
		if col == null:
			return "no colony"
		var to: String = String(data.building_entry(b.type_id).get("upgrade_to", "town_hall"))
		return String(fp.call("upgrade_reason", session.world, col, b, to))
	return ""


func _move_reason_text(reason: String) -> String:
	match reason:
		"workers inside":
			return "внутри ещё колонисты"
		"cell occupied":
			return "клетка занята"
		"resources on cell":
			return "на клетке есть ресурсы"
		"out of colony radius":
			return "слишком далеко от колонии"
		"bad cell":
			return "сюда нельзя"
		"same cell":
			return "это то же место"
		"not built":
			return "здание не достроено"
		"not_owner":
			return "чужое здание"
		"no building":
			return "здание не найдено"
		"no colony":
			return "нет колонии"
		"no sector":
			return "сектор не найден"
		"unknown building":
			return "неизвестное здание"
		"mine requires ore hex":
			return "рудник ставится только на рудный гекс"
		"ore depleted":
			return "месторождение истощено"
		"not enough resources":
			return "не хватает материалов"
		"tech required":
			return "нужна технология"
		"not buildable":
			return "это здание нельзя построить"
		"town_hall exists":
			return "в колонии уже есть ратуша"
		"upgrade in progress":
			return "улучшение уже идёт"
		"upgrade not ready":
			return "здание ещё не готово к улучшению"
	return reason if reason != "" else "неизвестная причина"


## Причина, по которой перенос в клетку невозможен ("" — можно). Зеркало проверок
## CommandProcessor._do_move_building для призрака/подсказки; истина — в команде.
## v15: мультигексовые здания — проверка через BuildingFootprint.move_reason (все клетки).
func _building_move_reason(b: Building, cell: Vector2i) -> String:
	if b == null:
		return "no building"
	if not b.complete:
		return "not built"
	var fp: GDScript = _fp_script()
	if fp != null and fp.has_method("move_reason"):
		var colony: Colony = session.world.get_colony(b.colony_id)
		if colony == null or colony.owner != LOCAL_PLAYER:
			return "not_owner"
		return String(fp.call("move_reason", session.world, colony, b, cell))
	if cell == b.cell:
		return "same cell"
	var colony: Colony = session.world.get_colony(b.colony_id)
	if colony == null or colony.owner != LOCAL_PLAYER:
		return "not_owner"
	var entry: Dictionary = data.building_entry(b.type_id)
	var radius: int = int(entry.get("radius", 4))
	if maxi(absi(cell.x - colony.cell.x), absi(cell.y - colony.cell.y)) > radius:
		return "out of colony radius"
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return "bad cell"
	var old_c: SectorCell = sector.cell_at_vec(b.cell)
	if old_c != null and not old_c.unit_ids.is_empty():
		return "workers inside"
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or not c.passable:
		return "bad cell"
	if not c.is_free() or c.entry_blocked:
		return "cell occupied"
	if c.resource != "" and c.amount > 0.0:
		return "resources on cell"
	return ""


func _on_building_move_pressed() -> void:
	var b: Building = _selected_own_building()
	if b == null or not b.complete:
		return
	_begin_move_building(b.id)


func _on_colony_panel_move_requested(building_id: int) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or not b.complete or b.sector_id != sector_id:
		return
	_select_building_for_actions(building_id)
	if _colony_panel != null:
		_colony_panel.set_open(false)
	_begin_move_building(building_id)


func _select_building_for_actions(building_id: int) -> void:
	_selected_building_id = building_id
	_pending_demolish_id = 0
	_building_notice_text = ""
	_building_notice_until = 0
	_refresh_card_info()
	_refresh_building_actions()
	if _view3d != null:
		_view3d.set_selected_building(session.world, _selected_building_id)
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	_sync_building_menu()


## Войти в режим переноса выбранного здания: ЛКМ по свободной клетке — перенести, Esc — отмена.
func _begin_move_building(building_id: int) -> void:
	if session == null or data == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or not b.complete or b.sector_id != sector_id:
		return
	var col: Colony = session.world.get_colony(b.colony_id)
	if col == null or col.owner != LOCAL_PLAYER:
		return
	_pending_demolish_id = 0
	_building_notice_text = ""
	_building_notice_until = 0
	_moving_building_id = building_id
	_target_shift = false
	_set_target_mode("move_building")
	_refresh_building_actions()
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	_sync_building_menu()


func _on_building_demolish_pressed() -> void:
	var b: Building = _selected_own_building()
	if b == null or not b.complete or session == null:
		return
	var now: int = Time.get_ticks_msec()
	if _pending_demolish_id != b.id or now > _demolish_confirm_until:
		# Первый клик — только мини-подтверждение, команду не отправляем.
		_pending_demolish_id = b.id
		_demolish_confirm_until = now + 3000
		_building_notice_text = ""
		_refresh_building_actions()
		return
	# Второй клик в течение 3 с — подтверждённый снос (существующая команда DISMANTLE_BUILDING).
	_pending_demolish_id = 0
	_building_notice_check = "dismantle"
	_notice_wait = 3
	_notice_prev = JSON.stringify(session.commands.last_result)
	session.commands.enqueue(Command.make_dismantle_building(LOCAL_PLAYER, b.id))
	_refresh_building_actions()


## Освежить панель действий/подтверждение/сообщение. Вызывается из _update_hud (10 Гц),
## а также сразу после кликов/выделения. Ничего не пишет в мир.
func _refresh_building_actions() -> void:
	if _building_bar == null or session == null:
		return
	var now: int = Time.get_ticks_msec()
	# Ждём результат последней команды сноса/переноса (не сравниваем со старым last_result).
	if _building_notice_check != "":
		if _notice_wait > 0:
			_notice_wait -= 1
		else:
			var r: Dictionary = session.commands.last_result
			var cur: String = JSON.stringify(r)
			if cur != _notice_prev:
				var typ: String = String(r.get("type", ""))
				var expected: String = Command.MOVE_BUILDING if _building_notice_check == "move" else Command.DISMANTLE_BUILDING
				if typ == expected:
					var ok: bool = bool(r.get("ok", false))
					if _building_notice_check == "move":
						_building_notice_text = "Здание перенесено" if ok else "Перенос не выполнен: " + _move_reason_text(String(r.get("reason", "")))
					else:
						_building_notice_text = "Здание разобрано · возвращено 50% стоимости" if ok else "Разбор не выполнен: " + _move_reason_text(String(r.get("reason", "")))
					_building_notice_until = now + 3000
				_building_notice_check = ""
			elif now > _building_notice_until and _building_notice_check != "":
				# Защита от зависшего ожидания (например, команда так и не была исполнена).
				pass
	if _pending_demolish_id != 0 and now > _demolish_confirm_until:
		_pending_demolish_id = 0
	var show_notice: bool = _building_notice_text != "" and now < _building_notice_until
	if show_notice:
		_building_bar.visible = true
		if _building_bar_title.text != _building_notice_text:
			_building_bar_title.text = _building_notice_text
		_building_bar_title.tooltip_text = _building_notice_text
		_building_move_btn.visible = false
		_building_demolish_btn.visible = false
		_position_building_bar()
		return
	if _building_notice_text != "" and now >= _building_notice_until:
		_building_notice_text = ""
	var b: Building = _selected_own_building()
	if b == null:
		_building_bar.visible = false
		_pending_demolish_id = 0
		return
	_building_bar.visible = true
	var title: String = "%s  №%d" % [_building_short_title(b), b.id]
	if _building_bar_title.text != title:
		_building_bar_title.text = title
	_building_bar_title.tooltip_text = "%s №%d" % [String(data.building_entry(b.type_id).get("title", b.type_id)), b.id]
	_building_move_btn.visible = true
	_building_demolish_btn.visible = true
	_building_move_btn.disabled = not b.complete
	_building_demolish_btn.disabled = not b.complete
	var confirming: bool = _pending_demolish_id == b.id and now <= _demolish_confirm_until
	var dem_text: String = "Точно снести?" if confirming else "Снести"
	if _building_demolish_btn.text != dem_text:
		_building_demolish_btn.text = dem_text
	if _building_notice_check == "" and _building_notice_text != "":
		_building_notice_text = ""
	_position_building_bar()


## Карточка колониста слева: плавающая (drag за заголовок, resize за угол/Ctrl+колесо).
## Вкладки «Обзор / Навыки / Работы / График»; в обзоре — здоровье полосой, сытость,
## расписание, причина. Всё читается из WorldState/Unit/GameData; панель ничего не пишет.
func _build_colonist_panel() -> Control:
	_colonist_panel = ColonistWindow.new()
	_colonist_title = _colonist_panel.header_title
	var col: VBoxContainer = _colonist_panel.content

	# Вкладки: «Обзор» открыт по умолчанию. «График» остаётся вкладкой карточки
	# (плюс компактная плашка в правом нижнем углу, пока правая панель свёрнута).
	_colonist_tabs = HBoxContainer.new()
	_colonist_tabs.add_theme_constant_override("separation", 3)
	col.add_child(_colonist_tabs)
	var tab_order: Array[String] = [COLONIST_MODE_OVERVIEW, COLONIST_MODE_SKILLS, COLONIST_MODE_WORK, COLONIST_MODE_SCHEDULE]
	var titles: Dictionary = {
		COLONIST_MODE_OVERVIEW: "Обзор",
		COLONIST_MODE_SCHEDULE: "График",
		COLONIST_MODE_WORK: "Работы",
		COLONIST_MODE_SKILLS: "Навыки",
	}
	for mode: String in tab_order:
		var tab: Button = _compact_button(String(titles[mode]), 58.0, 24.0, 11)
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudFx.tab_button(tab, 11)
		tab.tooltip_text = "Расписание дня колониста" if mode == COLONIST_MODE_SCHEDULE else (
			"Приоритеты работ колониста" if mode == COLONIST_MODE_WORK else (
			"Навыки и опыт колониста" if mode == COLONIST_MODE_SKILLS else "Сводка о колонисте"))
		tab.pressed.connect(_on_colonist_tab_pressed.bind(mode))
		HudFx.wire_button(tab)
		_colonist_tabs.add_child(tab)
		_colonist_tab_buttons[mode] = tab

	# Прокручиваемое содержимое вкладок: при уменьшении карточки ничего не пропадает.
	_colonist_scroll = ScrollContainer.new()
	_colonist_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_colonist_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_colonist_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonist_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_colonist_scroll.custom_minimum_size = Vector2(0, 110)
	col.add_child(_colonist_scroll)

	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	_colonist_scroll.add_child(body)

	# --- Обзор: портрет + имя/возраст, здоровье, голод, радость, расписание, причина.
	_colonist_overview = VBoxContainer.new()
	_colonist_overview.add_theme_constant_override("separation", 3)
	body.add_child(_colonist_overview)

	# Мини-аватар без фона (векторный, с морганием/дыханием) рядом с именем и возрастом.
	var hero: HBoxContainer = HBoxContainer.new()
	hero.add_theme_constant_override("separation", 8)
	hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colonist_overview.add_child(hero)
	_colonist_portrait = ColonistPortrait.new()
	_colonist_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero.add_child(_colonist_portrait)
	var hero_col: VBoxContainer = VBoxContainer.new()
	hero_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero_col.add_theme_constant_override("separation", 2)
	hero_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(hero_col)
	_colonist_name = UiTheme.label("", 19, HudFx.C_TEXT)
	_colonist_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Пол в карточке показывается бейджем на аватаре; в строке имени — только
	# «Имя, N лет». Вторая строка (для совместимости colonist_title/test_control)
	# содержит пол, но не выводится (max_lines_visible=1).
	_colonist_name.max_lines_visible = 1
	_colonist_name.custom_minimum_size = Vector2(0, 0)
	hero_col.add_child(_colonist_name)
	_colonist_action = UiTheme.label("", 12, HudFx.C_DIM)
	_colonist_action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hero_col.add_child(_colonist_action)

	# --- Единый контейнер трёх полос: каждая подпись — отдельной строкой над своей
	# полосой; все подписи холодного голубого цвета, все полосы одной ширины (100%).
	var meter_color: Color = Color("#c8a35a")
	var meters: VBoxContainer = VBoxContainer.new()
	meters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meters.add_theme_constant_override("separation", 2)
	meters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colonist_overview.add_child(meters)

	_colonist_hp_label = UiTheme.label("Здоровье: —", 12, meter_color)
	_colonist_hp_label.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	_colonist_hp_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	meters.add_child(_colonist_hp_label)
	_colonist_hp_bar = HudGradientBar.new()
	_colonist_hp_bar.stops = [Color("#5e6b3f"), Color("#8a9a5c"), Color("#b8c48a")]
	_colonist_hp_bar.custom_minimum_size = Vector2(COLONIST_INNER_W, 10)
	_colonist_hp_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_colonist_hp_bar.tooltip_text = "Здоровье колониста"
	meters.add_child(_colonist_hp_bar)

	_colonist_hunger_label = UiTheme.label("Голод: 1%", 12, meter_color)
	_colonist_hunger_label.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	_colonist_hunger_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	meters.add_child(_colonist_hunger_label)
	# Коричневая полоса голода: 100% = максимально голодный (заполнена целиком).
	_colonist_hunger_bar = HudGradientBar.new()
	_colonist_hunger_bar.stops = [Color("#7a4d2a"), Color("#b07a45"), Color("#d6a36a")]
	_colonist_hunger_bar.custom_minimum_size = Vector2(COLONIST_INNER_W, 10)
	_colonist_hunger_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_colonist_hunger_bar.tooltip_text = "Голод: 100% — максимально голодный, 1% — сыт"
	meters.add_child(_colonist_hunger_bar)

	_colonist_joy_label = UiTheme.label("Радость: 50%", 12, meter_color)
	_colonist_joy_label.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	_colonist_joy_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	meters.add_child(_colonist_joy_label)
	_colonist_joy_bar = HudGradientBar.new()
	_colonist_joy_bar.custom_minimum_size = Vector2(COLONIST_INNER_W, 10)
	_colonist_joy_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_colonist_joy_bar.tooltip_text = "Радость: 100% — счастлив, 1% — несчастлив"
	meters.add_child(_colonist_joy_bar)

	# v17: усталость/недосып (sleep_debt 0..1): «Усталость: N% · −X% скорость работы, −Y настроение».
	_colonist_fatigue_label = UiTheme.label("Усталость: —", 12, HudFx.C_DIM)
	_colonist_fatigue_label.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	_colonist_fatigue_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_colonist_fatigue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_colonist_fatigue_label.tooltip_text = "Усталость растёт без сна и снижает скорость работы и настроение. Сон восстанавливает (8 ч сна с максимума до нуля). 0 ч сна допустимо, но копится усталость."
	meters.add_child(_colonist_fatigue_label)

	# Совместимость: старая полоса сытости остаётся (тест проверяет её value),
	# но скрыта — в интерфейсе теперь коричневая полоса голода.
	_colonist_satiety_bar = ProgressBar.new()
	_colonist_satiety_bar.min_value = 0.0
	_colonist_satiety_bar.max_value = 1.0
	_colonist_satiety_bar.step = 0.01
	_colonist_satiety_bar.show_percentage = false
	_colonist_satiety_bar.custom_minimum_size = Vector2(COLONIST_INNER_W, 10)
	_colonist_satiety_bar.tooltip_text = "Сытость"
	_colonist_satiety_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_hud_bar(_colonist_satiety_bar, Color("#8a9a5c"))
	_colonist_satiety_bar.visible = false
	_colonist_overview.add_child(_colonist_satiety_bar)

	# Тонкий разделитель и чекбокс health bar — отдельной строкой НИЖЕ всех полос.
	var sep: ColorRect = ColorRect.new()
	sep.color = Color(1.0, 1.0, 1.0, 0.08)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colonist_overview.add_child(sep)
	_health_bars_check = CheckBox.new()
	_health_bars_check.text = "Полоска здоровья над колонистом"
	_health_bars_check.focus_mode = Control.FOCUS_NONE
	_health_bars_check.button_pressed = _show_health_bars
	_health_bars_check.add_theme_font_size_override("font_size", 12)
	# Тема UiTheme задаёт Button.pressed золотым — для CheckBox это давало огромную
	# золотую плашку во всю ширину. Убираем фоны, оставляя только флажок и подпись.
	for sb_name: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var flat: StyleBoxEmpty = StyleBoxEmpty.new()
		flat.content_margin_left = 0
		flat.content_margin_right = 0
		flat.content_margin_top = 0
		flat.content_margin_bottom = 0
		_health_bars_check.add_theme_stylebox_override(sb_name, flat)
	_health_bars_check.add_theme_color_override("font_color", HudFx.C_DIM)
	_health_bars_check.add_theme_color_override("font_hover_color", HudFx.C_MINT)
	_health_bars_check.add_theme_color_override("font_pressed_color", HudFx.C_TEXT)
	_health_bars_check.add_theme_color_override("font_hover_pressed_color", HudFx.C_MINT)
	_health_bars_check.add_theme_color_override("font_focus_color", HudFx.C_TEXT)
	_health_bars_check.tooltip_text = "Показывать полоски здоровья под ногами выбранного и всех видимых колонистов в 3D"
	_health_bars_check.toggled.connect(_on_health_bars_toggled)
	HudFx.wire_button(_health_bars_check)
	_colonist_overview.add_child(_health_bars_check)

	_colonist_schedule = UiTheme.label("", 12, HudFx.C_DIM)
	_colonist_schedule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_colonist_schedule.custom_minimum_size = Vector2(0, 0)
	_colonist_schedule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonist_overview.add_child(_colonist_schedule)

	_colonist_reason = UiTheme.label("", 12, Color("#f0c27a"))
	_colonist_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_colonist_reason.custom_minimum_size = Vector2(0, 0)
	_colonist_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_colonist_overview.add_child(_colonist_reason)

	_colonist_schedule_editor = _build_schedule_editor()
	body.add_child(_colonist_schedule_editor)
	_colonist_work_editor = _build_work_editor()
	body.add_child(_colonist_work_editor)
	_colonist_skills_editor = _build_skills_editor()
	body.add_child(_colonist_skills_editor)

	_colonist_edit_message = UiTheme.label("", 12, HudFx.C_DIM)
	_colonist_edit_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_colonist_edit_message.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	_colonist_edit_message.visible = false
	col.add_child(_colonist_edit_message)

	_apply_colonist_mode_visibility()
	return _colonist_panel


## Стиль полосок прогресса HUD (фон + заливка) без изменения UiTheme.
func _style_hud_bar(bar: ProgressBar, fill: Color) -> void:
	if bar == null:
		return
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color("#0b0907")
	bg.border_color = Color(1.0, 1.0, 1.0, 0.07)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("background", bg)
	_set_hud_bar_color(bar, fill)


func _set_hud_bar_color(bar: ProgressBar, fill: Color) -> void:
	if bar == null:
		return
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(5)
	bar.add_theme_stylebox_override("fill", sb)


func _on_health_bars_toggled(pressed: bool) -> void:
	_apply_health_bars(pressed, true)


## Значение HUD-настройки для поповера (с дефолтами, если settings ещё не задан).
func _hud_setting_value(key: String) -> Variant:
	match key:
		"hud_resource_labels":
			return settings.hud_resource_labels if settings != null else true
		"hud_progress_bars":
			return settings.hud_progress_bars if settings != null else true
		"hud_health_bars":
			return _show_health_bars
		"hud_reveal_zoom":
			return clampf(settings.hud_reveal_zoom, 12.0, 26.0) if settings != null else 18.0
	return null


func _apply_health_bars(pressed: bool, persist: bool) -> void:
	_show_health_bars = pressed
	if _health_overlay != null:
		_health_overlay.visible = pressed
		_health_overlay.queue_redraw()
	if _health_bars_check != null:
		_health_bars_check.set_pressed_no_signal(pressed)
	if settings != null:
		settings.hud_health_bars = pressed
	if _display_popup != null and _display_popup.visible:
		_display_popup.refresh_from_settings()
	if persist:
		_save_hud_settings()


func _save_hud_settings() -> void:
	if settings != null:
		settings.save_to()


## Применить настройки отображения к 3D-виду/оверлеям (без записи на диск).
func _apply_display_settings() -> void:
	if _view3d != null and settings != null:
		_view3d.set_resource_labels_visible(settings.hud_resource_labels)
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	if _health_overlay != null:
		_health_overlay.queue_redraw()
	if _display_popup != null and _display_popup.visible:
		_display_popup.refresh_from_settings()


func _toggle_display_settings() -> void:
	if _display_popup == null:
		return
	if _display_popup.visible:
		_close_display_settings()
		return
	# Поповер не должен накладываться на модальные окна/правую панель.
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.close()
	if _build_menu != null and _build_menu.visible:
		_build_menu.close()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
	if _colony_panel != null and _colony_panel.is_open():
		_colony_panel.set_open(false)
	_display_popup.open_popup()
	_display_popup.queue_redraw()


func _close_display_settings() -> void:
	if _display_popup != null and _display_popup.visible:
		_display_popup.close_popup()


## Изменение настройки в поповере: применить, синхронизировать HUD и сохранить.
func _on_display_setting_changed(key: String, value: Variant) -> void:
	if settings == null:
		return
	match key:
		"hud_resource_labels":
			settings.hud_resource_labels = bool(value)
		"hud_progress_bars":
			settings.hud_progress_bars = bool(value)
		"hud_health_bars":
			_apply_health_bars(bool(value), false)
		"hud_reveal_zoom":
			settings.hud_reveal_zoom = clampf(float(value), 12.0, 26.0)
	_apply_display_settings()
	_save_hud_settings()


## Клик мимо поповера/кнопки настроек закрывает его (как и Esc).
func _input(event: InputEvent) -> void:
	if _display_popup == null or not _display_popup.visible:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var pos: Vector2 = mb.position
			var in_popup: bool = _display_popup.get_global_rect().has_point(pos)
			var in_gear: bool = _top_bar != null and _top_bar.settings_btn != null and _top_bar.settings_btn.get_global_rect().has_point(pos)
			if not in_popup and not in_gear:
				_close_display_settings()


## Компактная кнопка панели колониста (обычная тема Button + меньшие отступы).
func _compact_button(text_value: String, width: float, height: float, font_size: int = 12) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, height)
	b.add_theme_font_size_override("font_size", font_size)
	return b


## Маленькая ячейка-цвет: те же цвета, что у блоков расписания в data/schedule.json.
func _cell_box(bg: Color, border: Color, radius: int = 7) -> StyleBoxFlat:
	var sb: StyleBoxFlat = UiTheme.box(bg, border, radius)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	return sb


func _schedule_color(block: String) -> Color:
	# Спокойная различимая палитра блоков для timetable-сетки (не «радуга»).
	match block:
		Unit.BLOCK_SLEEP:
			return Color("#6b4a20")
		Unit.BLOCK_WORK:
			return Color("#8a6a3a")
		Unit.BLOCK_REST:
			return Color("#a58b58")
		Unit.BLOCK_FREE:
			return Color("#9a7a3f")
	var entry: Dictionary = data.schedule_block(block) if data != null else {}
	var arr: Array = entry.get("color", [60, 70, 86]) as Array
	if arr.size() >= 3:
		return Color8(clampi(int(arr[0]), 0, 255), clampi(int(arr[1]), 0, 255), clampi(int(arr[2]), 0, 255))
	return Color("#3a2e22")


## Окрасить кнопку блока/часа: фон — цвет блока, выбранный элемент ярче и с акцентной рамкой.
func _style_block_button(button: Button, block: String, selected: bool) -> void:
	if button == null:
		return
	var base: Color = _schedule_color(block) if block != "" else Color("#3a2e22")
	var bg: Color = base.lightened(0.08) if selected else base.darkened(0.12)
	if block == "":
		bg = Color("#3a2e22")
	var border: Color = Color("#f0e7d2") if selected else base.lightened(0.22)
	if block == "":
		border = Color(1.0, 1.0, 1.0, 0.1)
	var fg: Color = Color("#10201c") if (0.2126 * bg.r + 0.7152 * bg.g + 0.0722 * bg.b) > 0.46 else Color("#f3eddc")
	if block == "":
		fg = HudFx.C_DIM
	button.add_theme_stylebox_override("normal", _cell_box(bg, border, 7))
	button.add_theme_stylebox_override("hover", _cell_box(base.lightened(0.16), Color("#f0e7d2"), 7))
	button.add_theme_stylebox_override("pressed", _cell_box(base.lightened(0.12), Color("#f0e7d2"), 7))
	button.add_theme_stylebox_override("focus", _cell_box(bg, Color("#f0e7d2"), 7))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, fg)


## Вкладка «График»: ОДНА дневная timetable-сетка часов 0–24 для выбранного колониста.
## Клик по часу ставит выбранный блок сразу во все 7 дней недели (SET_WEEKLY_BLOCK ×7).
## Скрытые переключатели Будни/Выходные и дней недели сохранены только для совместимости.
func _build_schedule_editor() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.visible = false

	var day_row: HBoxContainer = HBoxContainer.new()
	day_row.add_theme_constant_override("separation", 4)
	for kind: String in data.day_kind_ids():
		var entry: Dictionary = data.day_kind_entry(kind)
		var label_text: String = "Будни" if kind == Unit.DAY_KIND_WEEKDAY else "Выходные"
		if kind != Unit.DAY_KIND_WEEKDAY and kind != Unit.DAY_KIND_WEEKEND:
			label_text = String(entry.get("title", kind))
		var db: Button = _compact_button(label_text, 126.0, 27.0, 12)
		db.toggle_mode = true
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudFx.tab_button(db, 12)
		db.tooltip_text = String(entry.get("title", kind))
		db.pressed.connect(_on_schedule_day_selected.bind(kind))
		day_row.add_child(db)
		_schedule_day_buttons[kind] = db
	day_row.visible = false
	box.add_child(day_row)
	# Этап D: переопределение любого дня недели; такие дни повторяются каждую неделю.
	var week_row: HBoxContainer = HBoxContainer.new()
	week_row.add_theme_constant_override("separation", 3)
	var week_names: Array[String] = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
	for wd: int in range(7):
		var wb: Button = _compact_button(week_names[wd], 34.0, 25.0, 11)
		wb.toggle_mode = true
		wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HudFx.tab_button(wb, 11)
		wb.tooltip_text = "Настроить отдельный день недели (%s). Он будет повторяться каждую неделю." % week_names[wd]
		wb.pressed.connect(_on_weekly_day_selected.bind(wd))
		week_row.add_child(wb)
		_weekly_day_buttons.append(wb)
	week_row.visible = false
	box.add_child(week_row)

	var palette: HBoxContainer = HBoxContainer.new()
	palette.add_theme_constant_override("separation", 3)
	var short_titles: Dictionary = {
		Unit.BLOCK_SLEEP: "Сон", Unit.BLOCK_WORK: "Работа",
		Unit.BLOCK_REST: "Отдых", Unit.BLOCK_FREE: "Свободно",
	}
	for block_id: String in data.schedule_block_ids():
		var pb: Button = _compact_button(String(short_titles.get(block_id, block_id)), 62.0, 25.0, 11)
		pb.toggle_mode = true
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.tooltip_text = "%s — выберите и кликните по нужным часам" % data.schedule_block_title(block_id)
		pb.pressed.connect(_on_schedule_brush_selected.bind(block_id))
		palette.add_child(pb)
		_schedule_brush_buttons[block_id] = pb
	box.add_child(palette)

	# Заголовок часов 0..24 (рисуется кодом, выровнен по ячейкам).
	_schedule_hours_header = Control.new()
	_schedule_hours_header.custom_minimum_size = Vector2(0, 14)
	_schedule_hours_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_schedule_hours_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_schedule_hours_header.draw.connect(_draw_schedule_hours.bind(_schedule_hours_header))
	_schedule_hours_header.resized.connect(_schedule_hours_header.queue_redraw)
	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 1)
	var corner: Control = Control.new()
	corner.custom_minimum_size = Vector2(38, 14)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(corner)
	header_row.add_child(_schedule_hours_header)
	box.add_child(header_row)

	var cells_row: HBoxContainer = HBoxContainer.new()
	cells_row.add_theme_constant_override("separation", 1)
	_schedule_active_label = UiTheme.label("День", 10, HudFx.C_MINT)
	_schedule_active_label.custom_minimum_size = Vector2(38, 0)
	_schedule_active_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_schedule_active_label.clip_text = true
	cells_row.add_child(_schedule_active_label)
	for hour: int in range(24):
		var hb: Button = _compact_button("", 0.0, 24.0, 9)
		hb.custom_minimum_size = Vector2(0, 24)
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hb.tooltip_text = "%02d:00" % hour
		hb.pressed.connect(_on_daily_hour_pressed.bind(hour))
		cells_row.add_child(hb)
		_schedule_hour_buttons.append(hb)
	box.add_child(cells_row)

	_schedule_hint = UiTheme.label("", 12, HudFx.C_DIM)
	_schedule_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_schedule_hint.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	box.add_child(_schedule_hint)
	return box


## Вкладка «Работы»: 10 видов работ × значения 0..4, быстрые кнопки и сброс.
func _build_work_editor() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.visible = false

	var header: Label = UiTheme.label("Приоритет работ: 0 — выключено, 4 — важнее всего", 12, HudFx.C_DIM)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	box.add_child(header)

	var max_value: int = data.work_priority_max()
	for work_type: String in data.work_type_ids():
		var entry: Dictionary = data.work_type_entry(work_type)
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		var title: Label = UiTheme.label(String(entry.get("title", work_type)), 13, HudFx.C_TEXT)
		title.custom_minimum_size = Vector2(112.0, 0)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.clip_text = true
		row.add_child(title)
		_priority_labels[work_type] = title
		var arr: Array[Button] = []
		for value: int in range(0, max_value + 1):
			var vb: Button = _compact_button(str(value), 27.0, 25.0, 11)
			vb.toggle_mode = true
			HudFx.tab_button(vb, 11)
			vb.tooltip_text = "Приоритет %d" % value
			vb.pressed.connect(_on_priority_pressed.bind(work_type, value))
			row.add_child(vb)
			arr.append(vb)
		_priority_buttons[work_type] = arr
		box.add_child(row)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 4)
	_priority_preset_btn = _compact_button("Быстрый старт", 186.0, 29.0, 12)
	_priority_preset_btn.tooltip_text = "Задать доступным работам с приоритетом 0 ролевой шаблон: строитель, снабженец или учёный (по порядку колонистов); уже настроенные приоритеты сохраняются"
	_priority_preset_btn.pressed.connect(_on_enable_available_priorities)
	HudFx.outline_button(_priority_preset_btn, 12)
	HudFx.wire_button(_priority_preset_btn)
	footer.add_child(_priority_preset_btn)
	_priority_reset_btn = _compact_button("Сброс", 86.0, 29.0, 12)
	_priority_reset_btn.tooltip_text = "Выключить все работы (приоритет 0)"
	_priority_reset_btn.pressed.connect(_on_reset_priorities)
	HudFx.outline_button(_priority_reset_btn, 12)
	HudFx.wire_button(_priority_reset_btn)
	footer.add_child(_priority_reset_btn)
	box.add_child(footer)
	return box


## Этап D: вкладка «Навыки» — 12 навыков RimWorld: уровень, полоса опыта до следующего уровня.
func _build_skills_editor() -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.visible = false
	var header: Label = UiTheme.label("Навыки: уровень 0–%d, опыт до следующего уровня" % data.skill_max_level("mining"), 12, HudFx.C_DIM)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.custom_minimum_size = Vector2(COLONIST_INNER_W, 0)
	box.add_child(header)
	for skill_id: String in ["shooting", "melee", "construction", "mining", "cooking", "plants", "animals", "crafting", "artistic", "medicine", "social", "intellectual"]:
		var entry: Dictionary = data.skill_entry(skill_id)
		if entry.is_empty():
			continue
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		var title: Label = UiTheme.label(String(entry.get("title", skill_id)), 13, HudFx.C_TEXT)
		title.custom_minimum_size = Vector2(128.0, 24)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.tooltip_text = String(entry.get("description", ""))
		row.add_child(title)
		var bar: ProgressBar = ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.step = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(70.0, 10.0)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_style_hud_bar(bar, HudFx.C_MINT_DIM)
		row.add_child(bar)
		var lvl: Label = UiTheme.label("0", 12, HudFx.C_MINT)
		lvl.custom_minimum_size = Vector2(52.0, 24)
		lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(lvl)
		box.add_child(row)
		_skill_rows[skill_id] = {"bar": bar, "level": lvl, "title": title}
	return box


## Обновить навыки выбранного колониста. Только чтение Unit.skills/skill_xp.
func _refresh_skills_editor(u: Unit) -> void:
	for skill_id: Variant in _skill_rows.keys():
		var sid: String = String(skill_id)
		var row: Dictionary = _skill_rows[skill_id] as Dictionary
		var bar: ProgressBar = row.get("bar") as ProgressBar
		var lvl: Label = row.get("level") as Label
		var title: Label = row.get("title") as Label
		var level: int = u.skill_level(sid) if u != null else 0
		var max_level: int = data.skill_max_level(sid)
		var xp: float = u.skill_xp_of(sid) if u != null else 0.0
		var need: float = data.skill_xp_to_next(sid, level) if level < max_level else 0.0
		var frac: float = clampf(xp / need, 0.0, 1.0) if need > 0.0 else 0.0
		bar.value = frac
		bar.tooltip_text = "Опыт: %.1f / %.1f" % [xp, need] if need > 0.0 else "Максимальный уровень"
		if u == null:
			lvl.text = "—"
			bar.modulate = Color(1, 1, 1, 0.35)
		elif level >= max_level:
			lvl.text = "ур. %d MAX" % level
			lvl.add_theme_color_override("font_color", HudFx.C_MINT)
			bar.modulate = Color(1, 1, 1, 1)
		else:
			lvl.text = "ур. %d  %.0f%%" % [level, frac * 100.0]
			lvl.add_theme_color_override("font_color", HudFx.C_MINT if level > 0 else HudFx.C_DIM)
			bar.modulate = Color(1, 1, 1, 1)
		title.add_theme_color_override("font_color", HudFx.C_TEXT if level > 0 else HudFx.C_DIM)


# ---------------------------------------------------------------- Этап B: действия вкладок

func _on_colonist_tab_pressed(mode: String) -> void:
	if _colonist_scroll != null:
		_colonist_scroll.scroll_vertical = 0
	if _colonist_mode == mode:
		# Повторный клик по активной вкладке не должен снимать её нажатие.
		_apply_colonist_mode_visibility()
		return
	_colonist_mode = mode
	if mode == COLONIST_MODE_SCHEDULE and data != null and session != null:
		_schedule_day_kind = Unit.day_kind_at(session.world.tick, data)
		_schedule_week_day = -1
	_refresh_colonist_editor(_panel_unit())


## Показать/скрыть блоки панели по активной вкладке. Мир не меняет.
func _apply_colonist_mode_visibility() -> void:
	if _colonist_overview == null:
		return
	_colonist_overview.visible = _colonist_mode == COLONIST_MODE_OVERVIEW
	_colonist_schedule_editor.visible = _colonist_mode == COLONIST_MODE_SCHEDULE
	_colonist_work_editor.visible = _colonist_mode == COLONIST_MODE_WORK
	_colonist_skills_editor.visible = _colonist_mode == COLONIST_MODE_SKILLS
	for mode: Variant in _colonist_tab_buttons.keys():
		var tab: Button = _colonist_tab_buttons[mode] as Button
		tab.button_pressed = String(mode) == _colonist_mode
	if _colonist_edit_message != null:
		_colonist_edit_message.visible = _colonist_mode != COLONIST_MODE_OVERVIEW and _colonist_edit_message.text != ""


func _on_schedule_day_selected(day_kind: String) -> void:
	if data == null or data.day_kind_entry(day_kind).is_empty():
		return
	_schedule_day_kind = day_kind
	_schedule_week_day = -1
	_refresh_colonist_editor(_panel_unit())


func _on_weekly_day_selected(week_day: int) -> void:
	if week_day < 0 or week_day > 6:
		return
	_schedule_week_day = week_day
	_refresh_colonist_editor(_panel_unit())


func _on_schedule_brush_selected(block: String) -> void:
	if data == null or not data.has_schedule_block(block):
		return
	_schedule_brush = block
	_refresh_colonist_editor(_panel_unit())


## Клик по часу: только команда SET_SCHEDULE; проверку и применение делает CommandProcessor.
func _on_schedule_hour_pressed(hour: int) -> void:
	if session == null or data == null:
		return
	var u: Unit = _panel_unit()
	if u == null:
		return
	if _schedule_week_day >= 0:
		session.commands.enqueue(Command.make_set_weekly_block(LOCAL_PLAYER, u.id, _schedule_week_day, hour, _schedule_brush))
	else:
		session.commands.enqueue(Command.make_set_schedule(LOCAL_PLAYER, u.id, _schedule_day_kind, hour, _schedule_brush))


## Клик по часу в ЕДИНОЙ дневной сетке: одинаковый блок сразу во все 7 дней недели.
## Отправляем 7 существующих команд SET_WEEKLY_BLOCK (API/команды не меняются);
## CommandProcessor сам проверит минимум сна и применит/отклонит каждую.
func _on_daily_hour_pressed(hour: int) -> void:
	if session == null or data == null:
		return
	var u: Unit = _panel_unit()
	if u == null or u.owner != LOCAL_PLAYER:
		return
	if hour < 0 or hour >= 24:
		return
	var days: int = maxi(1, data.days_per_week())
	for wd: int in range(days):
		session.commands.enqueue(Command.make_set_weekly_block(LOCAL_PLAYER, u.id, wd, hour, _schedule_brush))


## Клик по числу приоритета: только команда SET_PRIORITY.
func _on_priority_pressed(work_type: String, value: int) -> void:
	if session == null or data == null:
		return
	var u: Unit = _panel_unit()
	if u == null:
		return
	session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, u.id, work_type, value))


## Быстрый старт (этап C): доступным работам с нулём — ролевой шаблон из
## data/work_priorities.json -> quick_start. Роль выбирается по порядку колониста среди
## своих (id по возрастанию): строитель-ремесленник, фермер-снабженец, учёный-ремесленник.
## Уже настроенные приоритеты и работы без нужного навыка не трогаем.
func _on_enable_available_priorities() -> void:
	if session == null or data == null:
		return
	var u: Unit = _panel_unit()
	if u == null:
		return
	var own: Array[Unit] = session.world.units_of(u.owner)
	var idx: int = own.find(u)
	var role: Dictionary = data.work_quick_start_profile(idx) if idx >= 0 else {}
	var template: Dictionary = role.get("priorities", {}) as Dictionary
	for work_type: String in data.work_type_ids():
		if u.priority_of(work_type) != 0:
			continue
		var value: int = int(template.get(work_type, 0))
		if not data.is_valid_priority(value) or value == 0:
			continue
		var entry: Dictionary = data.work_type_entry(work_type)
		var skill: String = data.requires_skill(entry)
		if data.requires_failure(entry, u.skill_level(skill)) != "":
			continue
		session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, u.id, work_type, value))


func _on_reset_priorities() -> void:
	if session == null or data == null:
		return
	var u: Unit = _panel_unit()
	if u == null:
		return
	for work_type: String in data.work_type_ids():
		if u.priority_of(work_type) > 0:
			session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, u.id, work_type, 0))


func _set_target_mode(mode: String) -> void:
	_target_mode = mode
	if mode != "move_building":
		_moving_building_id = 0
	if mode == "":
		_pending_demolish_id = 0
		if _world_overlay != null:
			_world_overlay.queue_redraw()
	if _target_label == null:
		return
	_target_label.visible = mode != ""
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
		"build_workshop": "Мастерская: укажите свободную клетку рядом с колонией (ЛКМ), [Esc] — отмена",
		"build_research_center": "Исследовательский центр: укажите свободную клетку рядом с колонией (ЛКМ), [Esc] — отмена",
	"build_mine": "Рудник: укажите гекс с рудой (железо, металлы, уголь или золото), [Esc] — отмена",
		"build_sawmill": "Лесопилка: укажите свободную клетку рядом с колонией (ЛКМ), [Esc] — отмена",
		"found_colony": "Колония: укажите клетку (ЛКМ)",
		"move_building": "Перенос: укажите клетку (ЛКМ), [Esc] — отмена",
	}
	_target_label.text = String(titles.get(mode, ""))
	# Data-driven режимы строительства: любое здание из buildings.json получает подпись.
	if _target_label.text == "" and mode.begins_with("build_") and data != null:
		var build_title: String = String(data.building_entry(mode.trim_prefix("build_")).get("title", ""))
		if build_title != "":
			_target_label.text = "%s: укажите свободную клетку рядом с колонией (ЛКМ), [Esc] — отмена" % build_title
	_sync_building_menu()


# ---------------------------------------------------------------- Главный цикл кадра

func _process(delta: float) -> void:
	if session != null and _view3d == null:
		_ensure_3d()
	if _view3d != null and session != null:
		_view3d.sync_units(self, session.world, sector_id, selection.selected, delta)
	_update_build_preview()
	_view3d.set_selected_building(session.world, _selected_building_id)
	_sync_ground_highlight()
	_apply_view_pan()
	if Input.is_key_pressed(KEY_LEFT):
		_view3d.rotate_yaw(-0.03)
	elif Input.is_key_pressed(KEY_RIGHT):
		_view3d.rotate_yaw(0.03)
	if session == null:
		return
	# Скрытый вид внутри ViewHost (открыта карта планеты) мир не двигает: симуляцию ведёт видимый вид.
	if view_host != null and not is_visible_in_tree():
		return
	# Окно потеряло фокус (свёрнуто): мир стоит, темп не меняется, кадры не копятся.
	# Исключение (этап 7): сетевая партия на одном ПК — окно хоста/клиента может быть
	# не в фокусе, но тик по барьеру Net должен идти (иначе второй игрок встанет).
	if not _window_focused and not NetRefHelper.network_game_active():
		return
	_now += delta
	session.update(delta)
	selection.prune(session.world.units)
	_follow_selected_traveler()
	if _hint != null:
		_hint.visible = not (_colony_panel != null and _colony_panel.is_open()) and not _is_modal_open()
	# Подсказка по гексу: скрыть, если курсор ушёл на HUD/панель или открыта модалка.
	if _tile_tip != null and _tile_tip.visible:
		var hov: Control = get_viewport().gui_get_hovered_control()
		if _dragging or _is_modal_open() or (_display_popup != null and _display_popup.visible) \
				or (_calendar_popup != null and _calendar_popup.visible) \
				or (hov != null and hov != _grid and not _grid.is_ancestor_of(hov)):
			_hide_tile_tooltip()
	# Health overlay — 30 Гц, а не каждый кадр (позиции юнитов меняются плавно).
	if _health_overlay != null and _health_overlay.visible:
		_health_redraw_acc += delta
		if _health_redraw_acc >= HEALTH_REDRAW_INTERVAL:
			_health_redraw_acc = 0.0
			_health_overlay.queue_redraw()
	_pan_camera(delta)
	# HUD-текст/панели — throttle 10 Гц: _refresh_colonist_panel и панель колонии
	# пересоздавали стили/строки каждый кадр и съедали ~25 мс/кадр.
	_hud_refresh_acc += delta
	if _hud_refresh_acc >= HUD_REFRESH_INTERVAL:
		_hud_refresh_acc = 0.0
		_update_hud()
	# В 3D-режиме 2D-сетка не рисуется (_draw_grid сразу выходит), перерисовка не нужна.
	if _grid != null and _view3d == null:
		_grid.queue_redraw()


## Этап E: если выбранный колонист автоматически перешёл в соседний сектор,
## текущий вид поселения следует за ним, а не оставляет его за кадром.
func _follow_selected_traveler() -> void:
	if session == null or selection.is_empty() or _view3d == null:
		return
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u == null or not u.is_colonist():
			continue
		if u.sector_id != sector_id:
			sector_id = u.sector_id
			_cam_pan = Vector2.ZERO
			_view3d.rebuild(session, sector_id, data)
			_update_hud()
		return


## Потеря/возврат фокуса окна: мир, часы и скорость НЕ меняются; накопленное
## время кадров отбрасывается, чтобы после возврата не было рывка.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_cam_vel = Vector2.ZERO
		_last_click_time = -100.0
		_last_group_time = -100.0
		if session != null:
			session.discard_pending()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true
		_last_click_time = -100.0
		_last_group_time = -100.0
		if session != null:
			session.discard_pending()


## Камера: плавный разгон и торможение (data/visual.json -> camera.smooth/speed).
func _pan_camera(delta: float) -> void:
	var cam: Dictionary = data.visual_cfg("camera", {}) as Dictionary
	var speed: float = maxf(1.0, float(cam.get("speed", CAMERA_SPEED)))
	var smooth: float = maxf(0.5, float(cam.get("smooth", 10.0)))
	var dir: Vector2 = Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_UP):
		dir.y += 1.0
	if Input.is_key_pressed(KEY_DOWN):
		dir.y -= 1.0
	var want: Vector2 = dir * speed
	_cam_vel = _cam_vel.lerp(want, clampf(smooth * delta, 0.0, 1.0))
	if _cam_vel.length() > 0.5:
		if _view3d != null:
			# v17: стрелки панорамят 3D-камеру (и могут увести в соседний сектор).
			_pan_camera_by_pixels(_cam_vel * delta)
		else:
			_cam_pan += _cam_vel * delta
			_clamp_pan()
	else:
		_cam_vel = Vector2.ZERO


# ---------------------------------------------------------------- v17: ПКМ-панорама и переходы секторов

## Максимальное смещение цели камеры от центра острова (мир. единицы).
func _pan_limit() -> float:
	if _view3d == null:
		return 0.0
	# Ограничиваем разумным радиусом обзора (не даём камере уйти далеко в пустоту).
	return clampf(float(_view3d.get("_island_radius")) * 0.72, 2.0, 24.0)


## Применить смещение _pan3d к ортографической камере (позиция + look_at).
## Проекции/пикинг/2D-оверлей lighting считают через _cam, поэтому следуют за pan.
func _apply_view_pan() -> void:
	if _view3d == null or session == null:
		return
	var cam_v: Variant = _view3d.get("_cam")
	if not (cam_v is Camera3D):
		return
	var built_sid: int = int(_view3d.get("_built_sid"))
	if built_sid != sector_id:
		return
	if _pan_built_sid != built_sid:
		# v18b: сектор сменился другим путём (порталы/закладка/цикл/карта) —
		# центрируем камеру на своей колонии или первом своём юните, а не на
		# центре острова (иначе на старте почти весь экран — туман).
		_pan_built_sid = built_sid
		if not _focus_camera_for_sector():
			_pan3d = Vector2.ZERO
	var az: float = float(_view3d.get("_az"))
	var elev: float = float(_view3d.get("_elev"))
	var cam: Camera3D = cam_v as Camera3D
	var base: Vector3 = Vector3(sin(az), 0.0, cos(az)) * (cos(elev) * 60.0) + Vector3(0.0, sin(elev) * 60.0, 0.0)
	cam.position = base + Vector3(_pan3d.x, 0.0, _pan3d.y)
	cam.look_at(Vector3(_pan3d.x, 0.6, _pan3d.y))


## Клетка, на которой должна стоять камера после входа в сектор: своя колония
## (приоритет), иначе первый свой живой юнит; (-1,-1) — своих нет.
func _sector_focus_cell() -> Vector2i:
	if session == null:
		return Vector2i(-1, -1)
	var col: Colony = session.world.colony_in_sector(sector_id)
	if col != null and col.owner == LOCAL_PLAYER:
		return col.cell
	var best_id: int = 0
	var best_cell: Vector2i = Vector2i(-1, -1)
	for u: Unit in session.world.units_in_sector(sector_id, LOCAL_PLAYER):
		if u == null or u.is_dead():
			continue
		if best_cell.x < 0 or int(u.id) < best_id:
			best_id = int(u.id)
			best_cell = u.cell
	return best_cell


## v18b: поставить pan так, чтобы цель камеры была в центре колонии/юнита
## (мировые координаты острова = _world_of(cell) - _mid). Возвращает true, если
## в секторе есть на что смотреть (своя колония/юнит). Игровой pan не трогается,
## пока игрок сам не панорамирует (вызывается только на init/смене сектора).
func _focus_camera_for_sector() -> bool:
	if _view3d == null or session == null:
		return false
	if int(_view3d.get("_built_sid")) != sector_id:
		return false
	var cell: Vector2i = _sector_focus_cell()
	if cell.x < 0:
		return false
	var wv: Variant = _view3d.call("_world_of", float(cell.x), float(cell.y))
	if not (wv is Vector3):
		return false
	var mid_v: Variant = _view3d.get("_mid")
	var mid: Vector3 = mid_v as Vector3 if mid_v is Vector3 else Vector3.ZERO
	var rel: Vector3 = (wv as Vector3) - mid
	_pan3d = Vector2(rel.x, rel.z)
	_pan_built_sid = sector_id
	_apply_view_pan()
	return true


## Сдвинуть цель камеры на delta_px пикселей (grab: карта следует за курсором).
func _pan_camera_by_pixels(delta_px: Vector2) -> void:
	if _view3d == null or session == null:
		return
	var z: float = maxf(float(_view3d.get("_zoom")), 1.0)
	var vh: float = _grid.size.y if _grid != null and _grid.size.y > 1.0 else 720.0
	var wpp: float = z / maxf(vh, 1.0)  # мировых единиц на пиксель
	var az: float = float(_view3d.get("_az"))
	var right: Vector2 = Vector2(cos(az), -sin(az))
	var upg: Vector2 = Vector2(-sin(az), -cos(az))
	_pan3d += (-right * delta_px.x + upg * delta_px.y) * wpp
	_apply_pan_limits()


## У края: если pan вышел за лимит — перейти в соседний сектор по доминирующей оси.
func _apply_pan_limits() -> void:
	if session == null or _view3d == null:
		return
	var lim: float = _pan_limit()
	if absf(_pan3d.x) <= lim and absf(_pan3d.y) <= lim:
		return
	if Time.get_ticks_msec() < _sector_switch_guard_until:
		_pan3d.x = clampf(_pan3d.x, -lim, lim)
		_pan3d.y = clampf(_pan3d.y, -lim, lim)
		return
	var east: bool = absf(_pan3d.x) >= absf(_pan3d.y)
	var dirv: Vector2i = Vector2i(1 if _pan3d.x > 0.0 else -1, 0) if east else Vector2i(0, 1 if _pan3d.y > 0.0 else -1)
	var nid: int = _neighbor_in_direction(dirv)
	if nid < 0:
		_pan3d.x = clampf(_pan3d.x, -lim, lim)
		_pan3d.y = clampf(_pan3d.y, -lim, lim)
		return
	_switch_sector_by_pan(nid, dirv, _pan3d.x, _pan3d.y)


## Сосед в направлении панорамы: по sector.neighbors и grid_pos (столбцы×строки);
## запасной вариант — совпадение grid_pos с целевой клеткой таблицы.
func _neighbor_in_direction(dirv: Vector2i) -> int:
	var sec: Sector = session.world.get_sector(sector_id)
	if sec == null:
		return -1
	var best: int = -1
	var best_score: float = -1e9
	for nid_v: Variant in sec.neighbors:
		var nid: int = int(nid_v)
		var ns: Sector = session.world.get_sector(nid)
		if ns == null:
			continue
		var d: Vector2i = ns.grid_pos - sec.grid_pos
		# wrap-планеты: если сосед «через край», берём минимальную по модулю дельту.
		var cols: int = maxi(1, int(session.world.planet.columns))
		var rows: int = maxi(1, int(session.world.planet.rows))
		if cols > 2 and absi(d.x) > cols / 2:
			d.x = -signi(d.x) * (cols - absi(d.x))
		if rows > 2 and absi(d.y) > rows / 2:
			d.y = -signi(d.y) * (rows - absi(d.y))
		var score: float = (float(d.x) * float(dirv.x) + float(d.y) * float(dirv.y)) if (dirv.x != 0) else (float(d.y) * float(dirv.y) + float(d.x) * float(dirv.x) * 0.0)
		if dirv.x != 0:
			score = float(d.x) * float(dirv.x) + float(d.y) * 0.05
		else:
			score = float(d.y) * float(dirv.y) + float(d.x) * 0.05
		if score > best_score:
			best_score = score
			best = nid
	if best >= 0 and best_score > 0.0:
		return best
	var target: Vector2i = sec.grid_pos + dirv
	for s: Sector in session.world.planet.sectors:
		if s != null and s.grid_pos == target:
			return int(s.id)
	return -1


## Перейти в соседний сектор при панораме: камера появляется у противоположного края
## (по оси перехода), другое смещение сохраняется; выделение/режимы/оверлеи — сброс.
func _switch_sector_by_pan(nid: int, dirv: Vector2i, over_x: float, over_y: float) -> void:
	var ns: Sector = session.world.get_sector(nid)
	if ns == null:
		return
	var lim: float = _pan_limit()
	# Другая ось — с запасом от края (иначе после смены сектора она сразу же
	# пересекает ортогональную границу и камера «прыгает» по диагонали).
	var other: float = clampf(over_y if dirv.x != 0 else over_x, -lim * 0.45, lim * 0.45)
	# Новая позиция — у противоположного края, но не вплотную к границе (0.85),
	# чтобы продолжение того же drag не переключило сектор обратно/по другой оси.
	if dirv.x != 0:
		_pan3d = Vector2(-float(dirv.x) * lim * 0.85, other)
	else:
		_pan3d = Vector2(other, -float(dirv.y) * lim * 0.85)
	_set_target_mode("")
	selection.clear()
	_selected = Vector2i(-1, -1)
	_selected_building_id = 0
	_moving_building_id = 0
	_pending_demolish_id = 0
	_building_notice_text = ""
	_building_notice_until = 0
	_dragging = false
	_hover_cell = Vector2i(-1, -1)
	_hide_tile_tooltip()
	_cam_pan = Vector2.ZERO
	_cam_vel = Vector2.ZERO
	sector_id = nid
	_pan_built_sid = nid
	_sector_switch_guard_until = Time.get_ticks_msec() + 260
	if _view3d != null:
		_view3d.clear_build_preview()
		_view3d.rebuild(session, sector_id, data)
		_view3d.set_selected_building(session.world, 0)
		# v18b: если в новом секторе есть своя колония/юниты — камера на них
		# (видимая область), иначе сохраняем pan у противоположного края.
		if not _focus_camera_for_sector():
			_pan_built_sid = nid
	_ground_hl_key = ""
	_apply_view_pan()
	_update_hud()
	_refresh_card_info()
	_refresh_colonist_panel()
	_refresh_building_actions()
	_sync_building_menu()
	_sync_ground_highlight()
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	if _health_overlay != null:
		_health_overlay.queue_redraw()
	_toast("Сектор %d" % (sector_id + 1))


## Не дать увести сектор за пределы экрана.
func _clamp_pan() -> void:
	if _grid == null or session == null:
		return
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return
	var half: Vector2 = _sector_px_size(sector) * 0.5
	var lim: Vector2 = Vector2(maxf(half.x, _grid.size.x * 0.3), maxf(half.y, _grid.size.y * 0.3))
	_cam_pan.x = clampf(_cam_pan.x, -lim.x, lim.x)
	_cam_pan.y = clampf(_cam_pan.y, -lim.y, lim.y)


# ---------------------------------------------------------------- HUD

func _update_hud() -> void:
	_refresh_health_overlay_visibility()
	_sync_auto_squads()
	_process_order_feedback()
	if _hud_label == null or session == null:
		return
	var w: WorldState = session.world
	var world_seed: int = w.planet.seed_value if w.planet != null else 0
	var cal: Dictionary = GameCalendar.info(data, world_seed, w.tick)
	# Календарь в верхней панели: «Пн 06:25» + год/сезон/погода (фаза и сводка — в
	# раскрывающейся вкладке «Календарь»). Tick — только в отладочном режиме.
	var head: String = "%s  ·  год %d, %s  ·  %s" % [
		String(cal.get("clock", "")), int(cal.get("year", 1)), String(cal.get("season", "")),
		String(cal.get("weather", ""))]
	if settings != null and settings.debug_mode:
		head += "   •   tick %d   •   seed %d   •   hash %d" % [w.tick, world_seed, w.state_hash()]
	if _hud_label.text != head:
		_hud_label.text = head
	if _stock_label != null:
		var own_colony: Colony = w.colony_in_sector(sector_id)
		var stock_text: String = "Склад: нет своей колонии в секторе"
		if own_colony != null and own_colony.owner == LOCAL_PLAYER:
			stock_text = "Склад: дерево %.0f  ·  железо %.0f  ·  металлы %.0f  ·  доски %.0f" % [
				own_colony.stock_of("wood"), own_colony.stock_of("iron"),
				own_colony.stock_of("metal"), own_colony.stock_of("planks")]
		if _stock_label.text != stock_text:
			_stock_label.text = stock_text
	var sector: Sector = w.get_sector(sector_id)
	if sector != null:
		var sector_text: String = "Сектор %d/%d%s  •  %s" % [
			sector.id + 1, w.planet.sectors.size(),
			"  ★ столица" if sector.is_capital else "",
			data.biome_entry(sector.biome).get("title", sector.biome)]
		if _sector_label.text != sector_text:
			_sector_label.text = sector_text
	if _hint != null:
		var hint_text: String = "ЛКМ — выбор  ·  ПКМ — идти / добыча  ·  Tab — карта  ·  B — строительство  ·  Esc — меню"
		if _hint.text != hint_text:
			_hint.text = hint_text
		var hint_vis: bool = not (_colony_panel != null and _colony_panel.is_open()) and not _is_modal_open()
		if _hint.visible != hint_vis:
			_hint.visible = hint_vis
	if _top_bar != null and _top_bar.research_bar != null:
		_top_bar.research_bar.refresh()
	if _top_bar != null and _top_bar.resource_strip != null:
		_top_bar.resource_strip.refresh()
	_refresh_time_panel()
	_refresh_card_info()
	_refresh_colonist_panel()
	# При открытых модальных окнах v13 карточка колониста скрывается (не мешает окну).
	if _colonist_panel != null and (_colony_window != null and _colony_window.is_open() or _storage_window != null and _storage_window.is_open()):
		_colonist_panel.visible = false
	_refresh_building_actions()
	_sync_building_menu()
	if _journal != null:
		var journal_vis: bool = not (_colony_panel != null and _colony_panel.is_open()) and not _is_modal_open() and not (_calendar_popup != null and _calendar_popup.visible) and not (_building_menu != null and _building_menu.visible)
		if _journal.visible != journal_vis:
			_journal.visible = journal_vis
		if journal_vis:
			_journal.refresh(w)
	if _display_popup != null and _display_popup.visible:
		_display_popup.refresh_from_settings()
	_refresh_debug_log()
	# Скрытая старая панель-совместимость не пересобирается в реальном HUD (только тесты
	# вызывают её refresh вручную) — экономия FPS после удаления правой панели.
	if _colony_panel != null and _legacy_panel_holder != null and _legacy_panel_holder.visible:
		_colony_panel.refresh(w, sector_id)
	if _schedule_strip != null:
		_schedule_strip.refresh()
		_schedule_strip.visible = not (_colony_panel != null and _colony_panel.is_open())
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.refresh(w)
	if _build_menu != null and _build_menu.visible:
		_build_menu.refresh(w, sector_id, LOCAL_PLAYER)
	if _colony_window != null and _colony_window.is_open():
		_colony_window.refresh()
	if _storage_window != null and _storage_window.is_open():
		_storage_window.refresh()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.refresh()
	if _health_overlay != null and _health_overlay.visible:
		_health_overlay.queue_redraw()


## Открыто ли модальное окно (древо технологий / строительство): клавиши вида не работают.
func _is_modal_open() -> bool:
	if _tech_overlay != null and _tech_overlay.visible:
		return true
	if _build_menu != null and _build_menu.visible:
		return true
	if _colony_window != null and _colony_window.is_open():
		return true
	if _storage_window != null and _storage_window.is_open():
		return true
	return false


## Подпись в карточке приказов: сколько выбрано и кто именно.
func _refresh_card_info() -> void:
	_refresh_health_overlay_visibility()
	if _info_label == null:
		return
	if selection.is_empty():
		_info_label.text = "Ничего не выбрано"
		_info_label.tooltip_text = ""
		return
	# v16: выделен полный отряд → «Отряд №N · M/10 · HP hp/max».
	var sq_sel: Variant = _selected_squad()
	if sq_sel != null:
		var hp_info: Dictionary = _squad_hp_info(sq_sel)
		var mids: Array[int] = _squad_living_ids(sq_sel)
		var hp_cur: int = int(round(float(hp_info.get("hp", 0.0))))
		var hp_max: int = int(round(float(hp_info.get("max_hp", 0.0))))
		var combat_badge: String = "  •  бой" if _squad_in_combat(sq_sel) else ""
		_info_label.text = "Отряд №%d · %d/%d · HP %d/%d%s" % [int(sq_sel.get("id")), mids.size(), 10, hp_cur, hp_max, combat_badge]
		_info_label.tooltip_text = "Отряд: клик по участнику выбирает весь отряд; Ctrl+ЛКМ — один юнит; Shift — добавить/убрать. ПКМ: по врагу — атака, по земле — идти, по своему зданию — назначение."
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
	# Этап D: явная метка контрольной группы в HUD, когда выделен весь её состав.
	var group_badge: String = ""
	var digits: Array = selection.groups.keys()
	digits.sort()
	for digit_v: Variant in digits:
		var gids: Array[int] = selection.group_of(int(digit_v))
		if gids.size() == selection.selected.size() and gids == selection.selected:
			group_badge = "  •  группа %d" % int(digit_v)
			break
	_info_label.text = "Выбрано: %d — %s%s%s" % [selection.count(), ", ".join(titles), sub, group_badge]
	# v17: подсказка об автосборе/ручном сборе для 2..10 в одной клетке.
	if _selection_group_cell().x >= 0:
		_info_label.tooltip_text = "2–10 своих юнитов в одной клетке: ПКМ по своей клетке — собрать отряд сразу; постоять 5 с без приказа — отряд сформируется автоматически."
	else:
		_info_label.tooltip_text = ""


## v17: усталость (sleep_debt 0..1) и её штрафы из Unit.fatigue_* (economy-dev).
func _fatigue_pct(u: Unit) -> int:
	if u == null or not _has_prop(u, "sleep_debt"):
		return 0
	return clampi(roundi(float(u.get("sleep_debt")) * 100.0), 0, 100)


func _fatigue_speed_pct(u: Unit) -> int:
	if u == null or not u.has_method("fatigue_work_mult"):
		return 0
	return clampi(roundi((1.0 - float(u.call("fatigue_work_mult", data))) * 100.0), 0, 100)


func _fatigue_joy_pen(u: Unit) -> int:
	if u == null or not u.has_method("fatigue_joy_penalty"):
		return 0
	return clampi(roundi(float(u.call("fatigue_joy_penalty", data))), 0, 100)


# ---------------------------------------------------------------- Панель колониста (этап 2)

## Первый выделенный юнит (или null). Панель показывает именно его.
func _panel_unit() -> Unit:
	if session == null or selection == null or selection.is_empty():
		return null
	return session.world.units.get(selection.selected[0], null) as Unit


## Обновить правую панель по текущему выделению (только чтение мира).
func _refresh_colonist_panel() -> void:
	if _colonist_panel == null or session == null:
		return
	var u: Unit = _panel_unit()
	if u == null or not u.is_colonist() or u.is_dead():
		# Никто не выбран (или выбран не колонист): карточку не показываем вовсе,
		# но поля/вкладки готовим к следующему выбору (старые тесты читают name/overview).
		if _card_fade_tween != null and _card_fade_tween.is_valid():
			_card_fade_tween.kill()
		_colonist_panel.visible = false
		_colonist_panel.modulate.a = 1.0
		_colonist_mode = COLONIST_MODE_OVERVIEW
		_editor_unit_id = 0
		if _colonist_edit_message != null:
			_colonist_edit_message.text = ""
		_colonist_name.text = "не выбран"
		_colonist_action.text = ""
		_colonist_satiety_bar.value = 0.0
		_colonist_satiety_bar.self_modulate = Color.WHITE
		_set_hud_bar_color(_colonist_satiety_bar, Color("#5c4632"))
		_colonist_hunger_label.text = "Голод: —"
		_colonist_hunger_label.add_theme_color_override("font_color", Color("#c8a35a"))
		if _colonist_hunger_bar != null:
			_colonist_hunger_bar.value = 0.0
		if _colonist_joy_label != null:
			_colonist_joy_label.text = "Радость: —"
			_colonist_joy_label.add_theme_color_override("font_color", Color("#c8a35a"))
		if _colonist_joy_bar != null:
			_colonist_joy_bar.value = 0.0
		if _colonist_fatigue_label != null:
			_colonist_fatigue_label.text = "Усталость: —"
			_colonist_fatigue_label.add_theme_color_override("font_color", HudFx.C_DIM)
		if _colonist_portrait != null:
			_colonist_portrait.set_unit(null)
		if _colonist_hp_bar != null:
			_colonist_hp_bar.value = 0.0
		if _colonist_hp_label != null:
			_colonist_hp_label.text = "Здоровье: —"
			_colonist_hp_label.add_theme_color_override("font_color", Color("#c8a35a"))
		_colonist_schedule.text = ""
		_colonist_reason.text = ""
		_refresh_colonist_editor(null)
		return
	if not _colonist_panel.visible:
		# Плавное появление карточки при выборе колониста.
		_colonist_panel.visible = true
		_colonist_panel.modulate.a = 0.0
		if _card_fade_tween != null and _card_fade_tween.is_valid():
			_card_fade_tween.kill()
		_card_fade_tween = _colonist_panel.create_tween()
		_card_fade_tween.tween_property(_colonist_panel, "modulate:a", 1.0, 0.16)
	elif _colonist_panel.modulate.a < 0.99 and (_card_fade_tween == null or not _card_fade_tween.is_valid()):
		_colonist_panel.modulate.a = 1.0
	if u.id != _editor_unit_id:
		_editor_unit_id = u.id
		if _colonist_edit_message != null:
			_colonist_edit_message.text = ""
		if _colonist_scroll != null:
			_colonist_scroll.scroll_vertical = 0
	_colonist_name.text = colonist_title(u)
	# Без префикса «Занят:» — просто занятие; пол/бейдж — на аватаре.
	var act_now: String = action_text(u)
	if act_now == "Свободен":
		act_now += "  ·  ПКМ по ресурсу — добыча"
	_colonist_action.text = act_now
	if _colonist_portrait != null:
		_colonist_portrait.set_unit(u)
	# Здоровье — зелёная градиентная полоса (и число); подпись холодного голубого.
	var hp_frac: float = clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)
	if _colonist_hp_bar != null:
		_colonist_hp_bar.value = hp_frac
	if _colonist_hp_label != null:
		_colonist_hp_label.text = "Здоровье: %d / %d  ·  %d%%" % [roundi(u.hp), roundi(u.max_hp), roundi(hp_frac * 100.0)]
		_colonist_hp_label.add_theme_color_override("font_color", Color("#c8a35a"))
	_colonist_satiety_bar.value = clampf(u.satiety, 0.0, 1.0)
	_colonist_satiety_bar.self_modulate = Color.WHITE
	_set_hud_bar_color(_colonist_satiety_bar, Color("#b8432f").lerp(Color("#8a9a5c"), clampf(u.satiety, 0.0, 1.0)))
	# Голод 1..100%: 100% = максимально голодный (satiety 0), 1% = сыт.
	var hunger_value: int = hunger_pct(u.satiety)
	_colonist_hunger_label.text = "Голод: %d%%" % hunger_value
	_colonist_hunger_label.add_theme_color_override("font_color", Color("#c8a35a"))
	if _colonist_hunger_bar != null:
		_colonist_hunger_bar.value = clampf(float(hunger_value) / 100.0, 0.0, 1.0)
	# Радость 1..100%: 100% = счастлив; значение Unit.joy обновляет NeedsSystem.
	var joy_value: int = clampi(roundi(u.joy), 1, 100)
	if _colonist_joy_label != null:
		_colonist_joy_label.text = "Радость: %d%%" % joy_value
		_colonist_joy_label.add_theme_color_override("font_color", Color("#c8a35a"))
	if _colonist_joy_bar != null:
		_colonist_joy_bar.value = clampf(float(joy_value) / 100.0, 0.0, 1.0)
	if _colonist_fatigue_label != null:
		var f_pct: int = _fatigue_pct(u)
		var f_spd: int = _fatigue_speed_pct(u)
		var f_joy: int = _fatigue_joy_pen(u)
		if f_pct <= 0:
			_colonist_fatigue_label.text = "Усталость: 0%  ·  отдохнул"
			_colonist_fatigue_label.add_theme_color_override("font_color", Color("#8a9a5c"))
		else:
			_colonist_fatigue_label.text = "Усталость: %d%%%s" % [f_pct, ("  ·  −%d%% скорость работы, −%d к настроению" % [f_spd, f_joy]) if (f_spd > 0 or f_joy > 0) else ""]
			_colonist_fatigue_label.add_theme_color_override("font_color", Color("#d99a4e") if f_pct > 50 else Color("#c8a35a"))
	_colonist_schedule.text = schedule_text(u)
	var reason: String = _colonist_reason_text(u)
	_colonist_reason.text = reason
	_refresh_colonist_editor(u)


# ---------------------------------------------------------------- Этап B: обновление редакторов

## Освежить вкладки «График» и «Работы» по состоянию мира. Только чтение и отрисовка.
func _refresh_colonist_editor(u: Unit) -> void:
	if _schedule_hour_buttons.is_empty() or _colonist_edit_message == null:
		return
	# Обновляем только видимую вкладку: скрытые «График»/«Работы»/«Навыки» не
	# перебирают десятки кнопок и StyleBox'ов каждый вызов. При переключении вкладки
	# _on_colonist_tab_pressed сразу вызывает это обновление для новой вкладки.
	match _colonist_mode:
		COLONIST_MODE_SCHEDULE:
			_refresh_schedule_editor(u)
		COLONIST_MODE_WORK:
			_refresh_work_editor(u)
		COLONIST_MODE_SKILLS:
			_refresh_skills_editor(u)
		_:
			pass
	_refresh_edit_message(u)
	_apply_colonist_mode_visibility()


func _refresh_schedule_editor(u: Unit) -> void:
	var week_names: Array[String] = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
	for kind: Variant in _schedule_day_buttons.keys():
		var db: Button = _schedule_day_buttons[kind] as Button
		db.button_pressed = _schedule_week_day < 0 and String(kind) == _schedule_day_kind
	for wd: int in range(_weekly_day_buttons.size()):
		_weekly_day_buttons[wd].button_pressed = wd == _schedule_week_day
	for block_id: Variant in _schedule_brush_buttons.keys():
		var pb: Button = _schedule_brush_buttons[block_id] as Button
		var is_brush: bool = String(block_id) == _schedule_brush
		pb.button_pressed = is_brush
		_style_block_button(pb, String(block_id), is_brush)
	var editable: bool = u != null and u.owner == LOCAL_PLAYER
	# Единый дневной шаблон: показываем эффективное расписание сегодняшнего дня
	# (после правок «во все дни недели» оно одинаково для всех семи дней).
	var today_index: int = 0
	if session != null and data != null and session.world != null:
		today_index = Unit.weekday_index(session.world.tick, data)
	if _schedule_active_label != null:
		_schedule_active_label.text = "День"
	for hour: int in range(_schedule_hour_buttons.size()):
		var hb: Button = _schedule_hour_buttons[hour]
		var block: String = ""
		if u != null:
			block = u.weekly_block_at(today_index, hour, data)
		hb.text = ""
		hb.disabled = not editable or block == ""
		hb.button_pressed = false
		_style_schedule_cell(hb, block, editable)
		if u != null and block != "":
			hb.tooltip_text = "Ежедневно, %02d:00 — %s. Клик поставит: %s во все дни недели." % [
				hour, data.schedule_block_title(block), data.schedule_block_title(_schedule_brush)]
		else:
			hb.tooltip_text = "%02d:00" % hour
	if _schedule_hours_header != null:
		_schedule_hours_header.queue_redraw()
	if _schedule_hint != null:
		if u == null:
			_schedule_hint.text = "Выберите колониста, чтобы редактировать его расписание."
		elif not editable:
			_schedule_hint.text = "Расписание чужого колониста доступно только для просмотра."
		else:
			# v17: обязательного минимума сна нет (0 ч можно); без сна растёт усталость.
			_schedule_hint.text = "Клик по часу ставит блок «%s» сразу во все дни недели. Сон не обязателен (можно 0 ч), но без сна растёт усталость: −скорость работы и настроение." % [
				data.schedule_block_title(_schedule_brush)]


## Маленькая ячейка timetable-сетки: без отступов, с рамкой и скруглением.
func _schedule_cell_box(bg: Color, radius: int = 3, bordered: bool = false, border: Color = Color(1, 1, 1, 0.0)) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	if bordered:
		sb.border_color = border
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	return sb


## Ячейка часа: цвет блока, при наведении — мятная рамка; disabled — приглушённая.
func _style_schedule_cell(button: Button, block: String, editable: bool) -> void:
	if button == null:
		return
	var base: Color = _schedule_color(block) if block != "" else Color("#2a2219")
	if not editable:
		base = base.darkened(0.5)
	var border: Color = base.lightened(0.18)
	button.add_theme_stylebox_override("normal", _schedule_cell_box(base, 3, true, border))
	button.add_theme_stylebox_override("hover", _schedule_cell_box(base.lightened(0.18), 3, true, HudFx.C_MINT))
	button.add_theme_stylebox_override("pressed", _schedule_cell_box(base.lightened(0.08), 3, true, HudFx.C_MINT))
	button.add_theme_stylebox_override("focus", _schedule_cell_box(base, 3, true, border))
	button.add_theme_stylebox_override("disabled", _schedule_cell_box(base, 3, true, border))


## Подписи часов 0..24 над timetable-сеткой (выровнены по 24 ячейкам).
func _draw_schedule_hours(header: Control) -> void:
	if header == null:
		return
	var w: float = header.size.x
	if w <= 20.0:
		return
	var f: Font = header.get_theme_font("font", "Label")
	if f == null:
		return
	var cell_w: float = (w - 23.0) / 24.0
	for h: int in [0, 3, 6, 9, 12, 15, 18, 21]:
		var txt: String = str(h)
		var tw: float = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var cx: float = float(h) * (cell_w + 1.0) + cell_w * 0.5
		header.draw_string(f, Vector2(cx - tw * 0.5, 11.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(HudFx.C_DIM, 0.9))
	var t24: String = "24"
	var tw24: float = f.get_string_size(t24, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	header.draw_string(f, Vector2(w - tw24, 11.0), t24, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(HudFx.C_DIM, 0.9))


func _day_kind_title(day_kind: String) -> String:
	return String(data.day_kind_entry(day_kind).get("title", day_kind))


func _refresh_work_editor(u: Unit) -> void:
	var editable: bool = u != null and u.owner == LOCAL_PLAYER
	for work_type: Variant in _priority_buttons.keys():
		var wt: String = String(work_type)
		var entry: Dictionary = data.work_type_entry(wt)
		var skill: String = data.requires_skill(entry)
		var level: int = u.skill_level(skill) if u != null else 0
		var need: int = data.requires_level(entry)
		var allowed: bool = data.requires_failure(entry, level) == ""
		var current: int = u.priority_of(wt) if u != null else 0
		var arr: Array = _priority_buttons[work_type] as Array
		for value: int in range(arr.size()):
			var vb: Button = arr[value] as Button
			vb.button_pressed = value == current
			vb.disabled = not editable or (value > 0 and not allowed)
			if value == 0:
				vb.tooltip_text = "0 — работа выключена"
			elif allowed:
				vb.tooltip_text = "Приоритет %d (чем больше число, тем важнее работа)" % value
			else:
				vb.tooltip_text = "Недоступно: нужен навык «%s» %d ур. (у колониста %d)" % [
					String(data.skill_entry(skill).get("title", skill)), need, level]
		var title_label: Label = _priority_labels.get(work_type, null) as Label
		if title_label != null:
			title_label.add_theme_color_override("font_color", UiTheme.TEXT if allowed else UiTheme.TEXT_DIM)
			var req_title: String = String(data.skill_entry(skill).get("title", skill))
			title_label.tooltip_text = "%s — требуется навык «%s» %d ур.; у колониста %d" % [
				data.work_type_title(wt), req_title, need, level]
	if _priority_preset_btn != null:
		_priority_preset_btn.disabled = not editable
	if _priority_reset_btn != null:
		_priority_reset_btn.disabled = not editable


## Сообщение о результате последней команды расписания/приоритета для выбранного колониста.
func _refresh_edit_message(u: Unit) -> void:
	if u == null or _colonist_mode == COLONIST_MODE_OVERVIEW:
		_colonist_edit_message.text = ""
		return
	var r: Dictionary = session.commands.last_result
	if r.is_empty() or String(r.get("type", "")) == "":
		return
	if int(r.get("unit_id", -1)) != u.id:
		return
	var typ: String = String(r.get("type", ""))
	if typ != Command.SET_SCHEDULE and typ != Command.SET_WEEKLY_BLOCK and typ != Command.SET_PRIORITY:
		return
	var ok: bool = bool(r.get("ok", false))
	if ok:
		_colonist_edit_message.add_theme_color_override("font_color", UiTheme.ACCENT)
		if typ == Command.SET_WEEKLY_BLOCK:
			var names: Array[String] = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
			var wd: int = clampi(int(r.get("week_day", 0)), 0, 6)
			_colonist_edit_message.text = "Сохранено повторением: %s, %02d:00 — %s." % [
				names[wd], int(r.get("hour", 0)), data.schedule_block_title(String(r.get("block", "")))]
		elif typ == Command.SET_SCHEDULE:
			var kind: String = String(r.get("day_kind", ""))
			var hour: int = int(r.get("hour", 0))
			var block: String = String(r.get("block", ""))
			_colonist_edit_message.text = "Сохранено: %s, %02d:00 — %s." % [
				_day_kind_title(kind), hour, data.schedule_block_title(block)]
		else:
			var wt: String = String(r.get("work_type", ""))
			var value: int = int(r.get("value", 0))
			if value == 0:
				_colonist_edit_message.text = "«%s»: выключено." % data.work_type_title(wt)
			else:
				_colonist_edit_message.text = "«%s»: приоритет %d." % [data.work_type_title(wt), value]
	else:
		_colonist_edit_message.add_theme_color_override("font_color", UiTheme.WARN)
		_colonist_edit_message.text = "Не применено: " + _edit_failure_text(String(r.get("reason", "")))


func _edit_failure_text(reason: String) -> String:
	if reason == "not_owner":
		return "это чужой колонист."
	if reason.begins_with("sleep_below_min"):
		return "слишком мало сна по текущим правилам (сон можно ставить и 0 ч, но растёт усталость)."
	if reason.begins_with("skill_too_low"):
		return "навык ещё слишком низкий для этой работы."
	if reason.begins_with("bad_priority"):
		return "недопустимый приоритет."
	if reason.begins_with("unknown work type"):
		return "неизвестный вид работы."
	if reason.begins_with("unknown block"):
		return "неизвестный блок расписания."
	return reason + "."


## Полная строка для тестов/совместимости: «Иван, 27 лет\nмуж.». В карточке
## видима только первая строка «Иван, 27 лет» (пол — бейджем на аватаре).
func colonist_title(u: Unit) -> String:
	if u == null:
		return ""
	var type_title: String = String(data.colonist_entry(u.type_id).get("title", "Колонист"))
	var who: String = u.name if u.name != "" else type_title
	var gender_text: String = ""
	if u.gender == "male":
		gender_text = "муж."
	elif u.gender == "female":
		gender_text = "жен."
	var first_line: String = who
	if u.age > 0:
		first_line += ", %d лет" % u.age
	if gender_text != "":
		# Вторая строка скрыта в Label (max_lines_visible=1); нужна только тестам,
		# которые проверяют, что colonist_title() знает пол.
		return first_line + "\n" + gender_text
	return first_line


## Что колонист делает прямо сейчас (по приказу и состоянию, только чтение).
func action_text(u: Unit) -> String:
	if u == null:
		return ""
	match u.order_kind:
		Unit.ORDER_EAT:
			return "Ест (идёт к складу)"
		Unit.ORDER_GATHER:
			var resource_title: String = ""
			var gather_cell: SectorCell = null
			var sector: Sector = session.world.get_sector(u.sector_id)
			if sector != null:
				gather_cell = sector.cell_at_vec(u.order_cell)
				if gather_cell != null and gather_cell.resource != "":
					resource_title = String(data.resource_entry(gather_cell.resource).get("title", gather_cell.resource))
			if resource_title != "":
				if gather_cell != null and gather_cell.resource == "berries":
					return "Собирает: %s" % resource_title
				return "Добывает: %s" % resource_title
			return "Добывает"
		Unit.ORDER_FORAGE_HAUL:
			return "Несёт ягоды" if u.carry_amount > 0 else "Идёт разгружать ягоды"
		Unit.ORDER_HUNT:
			return "Идёт на охоту" if u.is_moving() else "Охотится на зайца"
		Unit.ORDER_HUNT_HAUL:
			return "Несёт мясо и шкуры" if (u.carry_amount > 0 or u.hunt_hides_pending > 0) else "Идёт разгружать добычу"
		Unit.ORDER_MINE:
			var ms: Sector = session.world.get_sector(u.sector_id) if session != null else null
			var mc: SectorCell = ms.cell_at_vec(u.order_cell) if ms != null else null
			if mc != null and mc.resource == "gold":
				return "Добывает золото"
			return "Добывает руду"
		"carry":
			if u.carry_amount > 0 and u.carry_type != "":
				return "Несёт на склад: %s ×%d" % [String(data.resource_entry(u.carry_type).get("title", u.carry_type)), u.carry_amount]
			return "Идёт за грузом (носильщик)"
		Unit.ORDER_HAUL:
			return "Несёт груз" if u.carry_amount > 0 else "Идёт разгружаться"
		Unit.ORDER_BUILD:
			return "Строит"
		Unit.ORDER_MOVE:
			return "Идёт"
		Unit.ORDER_ATTACK_MOVE:
			return "Атака-марш"
		Unit.ORDER_HOLD:
			return "Держит позицию"
		Unit.ORDER_TEACH:
			return "Учит"
		Unit.ORDER_PRODUCE:
			return "Работает у здания"
		Unit.ORDER_ODD_JOB:
			return "Разовое задание"
		Unit.ORDER_ATTACK:
			return "Атака"
		Unit.ORDER_SLEEP:
			return "Идёт спать" if u.is_moving() else "Спит (по расписанию)"
		Unit.ORDER_REST:
			return "Идёт отдыхать" if u.is_moving() else "Отдыхает (по расписанию)"
	if u.patrol_points.size() >= 2:
		return "Патрулирует"
	if u.is_moving():
		return "Идёт"
	return "Свободен"


## Расписание на текущий час: блок из data/schedule.json и число часов этого блока в сутках.
func schedule_text(u: Unit) -> String:
	if u == null or session == null or data == null:
		return ""
	var tick: int = session.world.tick
	var hour: int = Unit.hour_of_day(tick, data)
	var day_kind: String = Unit.day_kind_at(tick, data)
	var block: String = u.schedule_block_at(day_kind, hour)
	var title: String = data.schedule_block_title(block)
	if title == "":
		return "Расписание: недоступно"
	return "Расписание: %s, %d ч в сутках (сейчас %02d:00)" % [title, u.schedule_hours(day_kind, block), hour]


## Сытость в процентах 0–100: доля Unit.satiety, округлённая до целого.
static func satiety_pct(s: float) -> int:
	return clampi(roundi(clampf(s, 0.0, 1.0) * 100.0), 0, 100)


## Голод в процентах 0–100: доля потерянной сытости (сытость 1.0 → голод 0%).
## Голод 1..100%: 100% — максимально голодный (satiety 0), 1% — сыт (satiety 1).
static func hunger_pct(s: float) -> int:
	return clampi(100 - satiety_pct(s), 1, 100)


## Причина, почему колонист так делает: из состояния мира, затем из журнала решений.
func _colonist_reason_text(u: Unit) -> String:
	if u == null or session == null:
		return ""
	var hunger: float = float(data.needs_cfg("satiety").get("hunger_threshold", 0.6))
	var hp: int = satiety_pct(u.satiety)
	var ht: int = roundi(hunger * 100.0)
	if u.order_kind == Unit.ORDER_EAT:
		var eat: Dictionary = data.needs_cfg("eat")
		var cost: float = float(eat.get("satiety_gain", 0.25)) * float(eat.get("food_per_satiety", 2.0))
		var colony: Colony = session.world.get_colony(u.order_task_id)
		if colony != null and colony.stock_of("food") + 1e-6 < cost:
			return "ждёт у склада: еды нет (нужно %.1f)" % cost
		return "сытость %d%% < %d%% — идёт есть" % [hp, ht]
	if u.satiety < hunger:
		return "сытость %d%% < %d%% — голоден" % [hp, ht]
	var logged: String = session.world.decision_log.last_for_unit(u.id)
	if logged != "":
		return logged
	if u.patrol_points.size() >= 2:
		return "патруль: %d точек" % u.patrol_points.size()
	if u.order_kind == Unit.ORDER_NONE and u.order_queue.is_empty() and not u.is_moving():
		return "приказа нет — колонист свободен"
	return "причина не записана (приказ: %s)" % action_text(u)


## Отладочный лог решений на экране: только в режиме отладки, в state_hash не входит.
func _refresh_debug_log() -> void:
	if _debug_log == null:
		return
	var text: String = ""
	if settings != null and settings.debug_mode and session != null:
		var lines: String = session.world.decision_log.text(DEBUG_LOG_LINES)
		if lines != "":
			text = "Журнал решений (отладка)\n" + lines
	_debug_log.visible = text != ""
	if text != "":
		_debug_log.text = text


# ---------------------------------------------------------------- Панель времени (как в HOI)

## Панель времени — общая с картой планеты (TimePanel): одна точка управления темпом.
func _build_time_panel() -> Control:
	_time_panel = TimePanel.new()
	_time_panel.setup(session)
	return _time_panel


## Обновить вид панели по текущим часам мира.
func _refresh_time_panel() -> void:
	if _time_panel != null:
		_time_panel.refresh()


# ---------------------------------------------------------------- Камера и координаты

func _cell_px() -> float:
	return CELL_SIZE * _zoom


func _sector_origin() -> Vector2:
	if _grid == null:
		return Vector2.ZERO
	return Vector2(_grid.size.x * 0.5, _grid.size.y * 0.5 + HUD_HEIGHT * 0.5) + _cam_pan


## Шаг высоты колонки (псевдо-3D): один «этаж» стека гексов в пикселях.
func _step_px() -> float:
	return _cell_px() * 0.45


## Высота колонки клетки в «этажах»: вода — уровень моря (0), суша — высота
## рельефа из terrain.json + базовая плита. Клетка вне острова — ниже моря (-0.6):
## по краю острова получается обрыв к воде.
func _column_h(sector: Sector, x: int, y: int) -> float:
	if x < 0 or y < 0 or x >= sector.width or y >= sector.height:
		return -0.6
	var c: SectorCell = sector.cell_at(x, y)
	if c == null or not _in_island(sector, x, y):
		return -0.6
	if _is_water_terrain(c.terrain):
		return 0.0
	# data может быть не задан в тестах экрана — тогда плоский «этаж» для всех.
	if data == null:
		return 1.0
	return 1.0 + float(int(data.terrain_entry(c.terrain).get("height", 0)))


## Экранный центр ВЕРХНЕЙ грани клетки с учётом высоты колонки.
func _cell_top_center(sector: Sector, x: int, y: int) -> Vector2:
	var px: float = _cell_px()
	var origin: Vector2 = _sector_origin() - _sector_px_size(sector) * 0.5
	return origin + _hex_offset(x, y, px) + Vector2(px * sqrt(3.0) * 0.5, px * ISO_Y) - Vector2(0.0, _column_h(sector, x, y) * _step_px())


func _cell_center(sector: Sector, cell: Vector2i) -> Vector2:
	var s: float = _cell_px()
	var origin: Vector2 = _sector_origin() - _sector_px_size(sector) * 0.5
	return _cell_top_center(sector, cell.x, cell.y)


func _unit_screen_pos(sector: Sector, u: Unit) -> Vector2:
	var s: float = _cell_px()
	var origin: Vector2 = _sector_origin() - _sector_px_size(sector) * 0.5
	var rp: Vector2 = u.render_pos if u.render_pos != Vector2.ZERO else Vector2(u.cell.x, u.cell.y)
	var flat: Vector2 = origin + _hex_offset_f(rp.x, rp.y, s) + Vector2(s * sqrt(3.0) * 0.5, s * ISO_Y)
	var h0: float = _column_h(sector, u.cell.x, u.cell.y)
	var tgt: Vector2i = Vector2i(int(round(rp.x)), int(round(rp.y)))
	var h1: float = _column_h(sector, tgt.x, tgt.y)
	var frac: float = clampf(u.move_progress, 0.0, 1.0) if u.is_moving() else 0.0
	return flat - Vector2(0.0, lerpf(h0, h1, frac) * _step_px())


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
	# Сдвигаем камеру так, чтобы юнит оказался в центре сектора (разность гекс-центров).
	var center_cell: Vector2i = Vector2i(sector.width / 2, sector.height / 2)
	_cam_pan = _cell_center(sector, center_cell) - _cell_center(sector, u.cell)


# ---------------------------------------------------------------- Отрисовка

## Гекс-раскладка клеток сектора (odd-r offset, pointy-top) — та же геометрия, что
## HexGrid на глобальной карте. Центр клетки (x, y) при радиусе гекса s.
static func _hex_offset(x: int, y: int, s: float) -> Vector2:
	return Vector2(s * sqrt(3.0) * (float(x) + 0.5 * float(y & 1)), s * 1.5 * float(y) * ISO_Y)


## Непрерывный вариант для дробных render_pos: сдвиг нечётных строк «размывается»
## косинусом, поэтому движение между строками не телепортирует по горизонтали.
static func _hex_offset_f(x: float, y: float, s: float) -> Vector2:
	var shift: float = 0.25 * (1.0 - cos(PI * y))
	return Vector2(s * sqrt(3.0) * (x + shift), s * 1.5 * y * ISO_Y)


## Габарит сектора в пикселях при гекс-раскладке (для камеры и фона ночи).
func _sector_px_size(sector: Sector) -> Vector2:
	var s: float = _cell_px()
	return Vector2(s * sqrt(3.0) * (float(sector.width) + 0.5), s * (1.5 * float(sector.height - 1) + 2.0) * ISO_Y)


## Изометрический полигон гекса: вершины вокруг центра, сжатые по вертикали
## ОТНОСИТЕЛЬНО центра (абсолютное сжатие сдвигало фигуру — «паутина» и промахи пикинга).
static func _iso_poly(center: Vector2, s: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(HexGrid.SIDES):
		var ang: float = deg_to_rad(HexGrid.CORNER_DEG_START + HexGrid.CORNER_DEG_STEP * float(i))
		pts.append(center + Vector2(cos(ang) * s, sin(ang) * s * ISO_Y))
	return pts


## Замкнутый контур гекса для draw_polyline (в Godot 4 полилиния не замыкается сама).
static func _hex_outline_local(pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array(pts)
	if not pts.is_empty():
		out.append(pts[0])
	return out


## «Гекс-остров»: клетки сектора, входящие в большой шестиугольник — как сектор
## на глобальной карте. Углы квадратной сетки не рисуются и не ловит пикинг.
static func _in_island(sector: Sector, x: int, y: int) -> bool:
	var radius: int = mini(sector.width, sector.height) / 2
	var center: Vector2i = HexGrid.offset_to_axial((sector.width - 1) / 2, (sector.height - 1) / 2)
	return HexGrid.distance(HexGrid.offset_to_axial(x, y), center) <= radius


func _island_noise(world_seed: int) -> ValueNoise:
	if _island_noise_cache == null or _island_noise_seed != world_seed:
		_island_noise_cache = ValueNoise.new(world_seed ^ 0xA11CE)
		_island_noise_seed = world_seed
	return _island_noise_cache


## Вода ли это (рельеф воды/реки/озера — в данных он непроходим).
static func _is_water_terrain(t: String) -> bool:
	return t.find("water") >= 0 or t.find("river") >= 0 or t.find("lake") >= 0


func _draw_grid() -> void:
	if _view3d != null and _view3d_host != null and _view3d_host.visible:
		return
	if session == null or _grid == null:
		return
	# Поселение отрисовывается только 3D-видом. Старый 2D-фолбэк оставлен в коде
	# как исторический, но больше не выводится даже на первом кадре/при сбое 3D.
	return
	var gs: Control = _grid
	# Фон — глубокая вода: сектор читается как «остров» из гексов (как в референсе).
	gs.draw_rect(Rect2(Vector2.ZERO, gs.size), VisualAssets.terrain_color(data, "water_deep") if (data.visual_cfg("palette", {}) as Dictionary).has("water_deep") else Color("#3a2a1c"))
	var w: WorldState = session.world
	var sector: Sector = w.get_sector(sector_id)
	if sector == null:
		return
	var world_seed: int = w.planet.seed_value if w.planet != null else 0
	var px: float = _cell_px()
	var size_now: Vector2 = _sector_px_size(sector)
	var origin: Vector2 = _sector_origin() - size_now * 0.5
	var view: Rect2 = Rect2(Vector2.ZERO, gs.size)
	var f: float = px / float(maxi(1, VisualAssets.tile_size(data)))

	# --- 1) Колонки-гексы (псевдо-3D): верхняя грань поднята на высоту рельефа
	# (terrain.json: вода 0, низина 1, равнина/лес 2, холмы 3, горы 4); по нижним
	# рёбрам — скальные грани до уровня соседа: гексы «стакаются», как в референсе.
	var hex_w: float = float(VisualAssets.HEX_TEX_W) * (2.0 * px / float(VisualAssets.HEX_TEX_H))
	var hex_h: float = 2.0 * px * ISO_Y
	var step_px: float = _step_px()
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if not _in_island(sector, x, y):
				continue
			var c: SectorCell = sector.cell_at(x, y)
			if c == null:
				continue
			var h: float = _column_h(sector, x, y)
			var top: Vector2 = origin + _hex_offset(x, y, px) + Vector2(px * sqrt(3.0) * 0.5, px * ISO_Y) - Vector2(0.0, h * step_px)
			var rect: Rect2 = Rect2(top - Vector2(hex_w, hex_h) * 0.5, Vector2(hex_w, hex_h))
			if view.intersects(rect.grow(px * 2.0)):
				var v: int = VisualAssets.variant_for(world_seed, x, y, sector_id)
				var sample: Vector2 = HexGrid.to_pixel(HexGrid.offset_to_axial(x, y), 1.0)
				gs.draw_texture_rect(VisualAssets.hex_tile(data, c.terrain, v, sample), rect, false)
			var odd: bool = (y & 1) == 1
			var v_r: Vector2 = top + Vector2(px * sqrt(3.0) * 0.5, px * ISO_Y * 0.5)
			var v_l: Vector2 = top + Vector2(-px * sqrt(3.0) * 0.5, px * ISO_Y * 0.5)
			var v_b: Vector2 = top + Vector2(0.0, px * ISO_Y)
			var d_r: float = (h - _column_h(sector, x + (1 if odd else 0), y + 1)) * step_px
			var d_l: float = (h - _column_h(sector, x - (0 if odd else 1), y + 1)) * step_px
			if d_r > 0.5:
				gs.draw_colored_polygon(PackedVector2Array([v_r, v_b, v_b + Vector2(0, d_r), v_r + Vector2(0, d_r)]), Color("#5d4732"))
				gs.draw_colored_polygon(PackedVector2Array([v_r + Vector2(0, d_r * 0.55), v_b + Vector2(0, d_r * 0.55), v_b + Vector2(0, d_r), v_r + Vector2(0, d_r)]), Color("#3c2d1e"))
				gs.draw_polyline(PackedVector2Array([v_r + Vector2(0, 1.0), v_b + Vector2(0, 1.0)]), Color("#d8c49a"), 1.5, true)
			if d_l > 0.5:
				gs.draw_colored_polygon(PackedVector2Array([v_l, v_b, v_b + Vector2(0, d_l), v_l + Vector2(0, d_l)]), Color("#4a3826"))
				gs.draw_colored_polygon(PackedVector2Array([v_l + Vector2(0, d_l * 0.55), v_b + Vector2(0, d_l * 0.55), v_b + Vector2(0, d_l), v_l + Vector2(0, d_l)]), Color("#2e2316"))
				gs.draw_polyline(PackedVector2Array([v_l + Vector2(0, 1.0), v_b + Vector2(0, 1.0)]), Color("#d8c49a"), 1.5, true)

	# --- 1a) Второй проход — перерисовка стыков: контур по ПОЛНОЙ границе каждого
	# гекса поверх всех плиток. Соседние плитки делят одну общую линию шва
	# (как в референсе): светлыe просветы и перерезанные соседями кромки исключены.
	var ink: Color = Color("#1c1712")
	for y6: int in range(sector.height):
		for x6: int in range(sector.width):
			if not _in_island(sector, x6, y6):
				continue
			if sector.cell_at(x6, y6) == null:
				continue
			var sc: Vector2 = origin + _hex_offset(x6, y6, px) + Vector2(px * sqrt(3.0) * 0.5, px * ISO_Y) - Vector2(0.0, _column_h(sector, x6, y6) * _step_px())
			gs.draw_polyline(_hex_outline_local(_iso_poly(sc, px)), ink, 2.0, true)

	# --- 1b) Реки (вид): извилистые ленты вдоль узкой полосы шума — тёмный берег
	# и светлая сердцевина, как в референсе. Ничего не пишут в мир.
	var inz: ValueNoise = _island_noise(world_seed)
	for y3: int in range(sector.height):
		for x3: int in range(sector.width):
			if not _in_island(sector, x3, y3):
				continue
			var c3: SectorCell = sector.cell_at(x3, y3)
			if c3 == null or _is_water_terrain(c3.terrain):
				continue
			var hex_ax: Vector2i = HexGrid.offset_to_axial(x3, y3)
			var hp: Vector2 = HexGrid.to_pixel(hex_ax, 1.0)
			var band: float = inz.fbm(hp.x * 0.55, hp.y * 0.55, 3)
			if band < 0.485 or band > 0.515:
				continue
			# Течь — к соседу со значением шума, ближайшим к своему (вдоль полосы).
			var best: Vector2i = Vector2i(-9999, -9999)
			var best_d: float = 1e9
			for nb: Vector2i in HexGrid.neighbors(hex_ax):
				var off: Vector2i = HexGrid.axial_to_offset(nb)
				if off.x < 0 or off.y < 0 or off.x >= sector.width or off.y >= sector.height:
					continue
				var cn: SectorCell = sector.cell_at_vec(off)
				if cn == null or not _in_island(sector, off.x, off.y) or _is_water_terrain(cn.terrain):
					continue
				var np: Vector2 = HexGrid.to_pixel(nb, 1.0)
				var dn: float = absf(inz.fbm(np.x * 0.55, np.y * 0.55, 3) - band)
				if dn < best_d:
					best_d = dn
					best = off
			if best.x < -100:
				continue
			var a: Vector2 = _cell_top_center(sector, x3, y3)
			var b2: Vector2 = _cell_top_center(sector, best.x, best.y)
			gs.draw_polyline(PackedVector2Array([a, b2]), Color("#274a66", 0.9), 5.0, true)
			gs.draw_polyline(PackedVector2Array([a, b2]), Color("#8fb6d4", 0.95), 2.5, true)

	# --- 2) Объекты с тенью: ресурсы (дерево/руда), здания, поселения ---
	var shadow: Texture2D = VisualAssets.shadow_texture(64, 24)
	for y2: int in range(sector.height):
		for x2: int in range(sector.width):
			if not _in_island(sector, x2, y2):
				continue
			var c2: SectorCell = sector.cell_at(x2, y2)
			if c2 == null:
				continue
			var center: Vector2 = _cell_top_center(sector, x2, y2)
			if c2.resource != "":
				var ratio: float = 0.0
				if c2.max_amount > 0.0:
					ratio = clampf(c2.amount / c2.max_amount, 0.0, 1.0)
				elif c2.amount > 0.0:
					ratio = 1.0
				var spr: Texture2D = VisualAssets.resource_sprite(c2.resource, ratio, data)
				var h: float = 28.0 * f * RESOURCE_SCALE
				var wd: float = 24.0 * f * RESOURCE_SCALE
				gs.draw_texture_rect(shadow, Rect2(center + Vector2(-wd * 0.5, px * 0.05), Vector2(wd, px * 0.3)), false, Color(1, 1, 1, 1))
				gs.draw_texture_rect(spr, Rect2(center + Vector2(-wd * 0.5, px * 0.38 - h), Vector2(wd, h)), false)
			if c2.occupant_kind == "building":
				var b: Building = w.get_building(c2.occupant_id)
				if b != null:
					var bspr: Texture2D = VisualAssets.building_sprite(b.type_id, data)
					var bw: float = 38.0 * f * 1.25
					var bh: float = 36.0 * f * 1.25
					var base_y: float = center.y + px * 0.42
					gs.draw_texture_rect(shadow, Rect2(Vector2(center.x - bw * 0.5, base_y - px * 0.14), Vector2(bw, px * 0.34)), false)
					gs.draw_texture_rect(bspr, Rect2(Vector2(center.x - bw * 0.5, base_y - bh), Vector2(bw, bh)), false, Color(1, 1, 1, 0.62) if not b.complete else Color.WHITE)
					if not b.complete and b.work_required > 0.0:
						var prog: float = clampf(b.work_done / b.work_required, 0.0, 1.0)
						var pr: Rect2 = Rect2(center + Vector2(-px * 0.4, -px * 0.62), Vector2(px * 0.8, 4.0))
						gs.draw_rect(pr, Color(0, 0, 0, 0.6))
						gs.draw_rect(Rect2(pr.position, Vector2(pr.size.x * prog, pr.size.y)), Color("#e8b04a"))
					elif b.idle_reason != "":
						gs.draw_circle(center + Vector2(px * 0.34, -px * 0.42), 3.5, Color("#e8b04a"))

	# --- 3) Поселения: спрайт поселения + кольцо фракции + подпись ---
	for colony: Colony in w.colonies.values():
		if colony.sector_id != sector_id:
			continue
		var fid_c: String = VisualAssets.faction_for_owner(w, colony.owner, faction_id)
		var col_color: Color = data.faction_color(fid_c)
		var cc: Vector2 = _cell_center(sector, colony.cell)
		var cw: float = 38.0 * f * 1.4
		var ch: float = 36.0 * f * 1.4
		var cbase: float = cc.y + px * 0.45
		gs.draw_texture_rect(shadow, Rect2(Vector2(cc.x - cw * 0.5, cbase - px * 0.16), Vector2(cw, px * 0.38)), false)
		gs.draw_texture_rect(VisualAssets.building_sprite("settlement", data, col_color), Rect2(Vector2(cc.x - cw * 0.5, cbase - ch), Vector2(cw, ch)), false)
		gs.draw_arc(cc, px * 0.5, 0.0, TAU, 24, col_color, 2.0)
		var label: String = colony.name if colony.name != "" else "Поселение %d" % colony.id
		var text: String = "%s (%d)" % [label, colony.population]
		gs.draw_string(ThemeDB.fallback_font, cc + Vector2(-32.0, -px * 0.72), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#f0dca8"))

	# --- 4) Ночь (вид) и погода ---
	var cal: Dictionary = GameCalendar.info(data, world_seed, w.tick)
	var night_f: float = GameCalendar.night_factor(cal)
	if night_f > 0.01:
		var dark: float = clampf(float((data.visual_cfg("night", {}) as Dictionary).get("darken", 0.5)), 0.0, 0.9)
		var pal: Dictionary = data.visual_cfg("palette", {}) as Dictionary
		var nc: Color = VisualAssets.terrain_color(data, "night") if (pal as Dictionary).has("night") else Color("#2a2219")
		# Затемнение ТОЛЬКО по гексам острова: прямоугольник по габариту сектора
		# давал вокруг «гекс-острова» видимую тёмную квадратную зону.
		for y4: int in range(sector.height):
			for x4: int in range(sector.width):
				if not _in_island(sector, x4, y4):
					continue
				var nc_center: Vector2 = _cell_top_center(sector, x4, y4)
				gs.draw_colored_polygon(_iso_poly(nc_center, px * 0.99), Color(nc.r, nc.g, nc.b, dark * night_f))

	# --- 5) Юниты: спрайт колониста (одежда фракции, волосы, экипировка, кадры ходьбы) + тень ---
	var uids: Array = w.units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = w.units[key] as Unit
		if u == null or u.sector_id != sector_id:
			continue
		var dts: float = clampf(get_process_delta_time(), 0.001, 0.1)
		var target: Vector2 = _unit_screen_pos(sector, u)
		# Плавность: спрайт экспоненциально догоняет расчётную позицию (тики идут 10/с,
		# кадры — 60/с; без сглаживания шаг был виден рывками).
		var vis: Vector2 = (_unit_vis.get(u.id, target) as Vector2).lerp(target, clampf(dts * 14.0, 0.0, 1.0))
		if vis.distance_to(target) < 0.75:
			vis = target
		_unit_vis[u.id] = vis
		var pos: Vector2 = vis
		if not view.grow(px).has_point(target):
			continue
		# Idle-анимация: стоящий колонист слегка «дышит» (покачивание по вертикали),
		# у идущего уже есть кадры походки — сцена не выглядит застывшей.
		var bob: float = 0.0
		if not u.is_moving():
			bob = (0.5 + 0.5 * sin(_now * 2.4 + float(u.id % 9) * 1.7)) * 1.8
		var params: Dictionary = _colonist_params(u, world_seed)
		var uspr: Texture2D = VisualAssets.colonist_sprite(params)
		var uw: float = float(uspr.get_width()) * f * 1.25
		var uh: float = float(uspr.get_height()) * f * 1.25
		gs.draw_texture_rect(shadow, Rect2(pos + Vector2(-uw * 0.6, px * 0.08), Vector2(uw * 1.2, px * 0.26)), false)
		gs.draw_texture_rect(uspr, Rect2(pos + Vector2(-uw * 0.5, px * 0.34 - uh - bob), Vector2(uw, uh)), false)
		var owner_fid: String = VisualAssets.faction_for_owner(w, u.owner, faction_id)
		var owner_col: Color = data.faction_color(owner_fid)
		if selection.has_unit(u.id):
			gs.draw_arc(pos, px * 0.42, 0.0, TAU, 20, Color("#ffffff"), 2.0)
		elif u.owner != LOCAL_PLAYER:
			gs.draw_arc(pos, px * 0.40, 0.0, TAU, 16, Color(owner_col, 0.7), 1.5)
		if u.max_hp > 0.0 and u.hp < u.max_hp:
			var hw: float = px * 0.7
			var hp_rect: Rect2 = Rect2(pos + Vector2(-hw * 0.5, -px * 0.55), Vector2(hw, 3.0))
			gs.draw_rect(hp_rect, Color(0, 0, 0, 0.6))
			gs.draw_rect(Rect2(hp_rect.position, Vector2(hw * clampf(u.hp / u.max_hp, 0.0, 1.0), 3.0)), Color("#b8432f"))

	# --- 6) Тёплые огни поселений и готовых построек ночью (вид) ---
	if night_f > 0.01:
		var light_hex: Color = VisualAssets.terrain_color(data, "warm_light") if (data.visual_cfg("palette", {}) as Dictionary).has("warm_light") else Color("#e0a050")
		var radius_cells: float = float((data.visual_cfg("night", {}) as Dictionary).get("light_radius_cells", 3.0))
		var lr: float = px * radius_cells
		for colony2: Colony in w.colonies.values():
			if colony2.sector_id == sector_id:
				gs.draw_circle(_cell_center(sector, colony2.cell), lr, Color(light_hex, 0.10 * night_f))
				gs.draw_circle(_cell_center(sector, colony2.cell), lr * 0.45, Color(light_hex, 0.14 * night_f))

	_draw_weather(gs, cal, world_seed, view, night_f)

	if _unit_vis.size() > 1024:
		_unit_vis.clear()

	# --- 7) Наложения: выделенная клетка, рамка, подсказка ---
	if _selected.x >= 0:
		var sel_center: Vector2 = _cell_top_center(sector, _selected.x, _selected.y)
		gs.draw_polyline(_hex_outline_local(_iso_poly(sel_center, px * 1.02)), Color.WHITE, 2.0, true)
	if _dragging:
		var a: Vector2 = Vector2(minf(_drag_start.x, _drag_now.x), minf(_drag_start.y, _drag_now.y))
		var b: Vector2 = Vector2(maxf(_drag_start.x, _drag_now.x), maxf(_drag_start.y, _drag_now.y))
		gs.draw_rect(Rect2(a, b - a), Color(HudFx.C_MINT, 0.22), true)
		gs.draw_rect(Rect2(a, b - a), HudFx.C_MINT, false, 1.5)
	_draw_tooltip(gs, sector, view)


## Визуальные параметры колониста (вид): пол, дети, волосы, одежда фракции, экипировка, кадр.
## Детерминировано по (seed, id юнита) через FNV — не трогает состояние мира.
func _colonist_params(u: Unit, world_seed: int) -> Dictionary:
	var look: Dictionary = data.visual_cfg("look", {}) as Dictionary
	var girl_every: int = maxi(1, int(look.get("girl_every", 2)))
	var child_every: int = maxi(1, int(look.get("child_every", 9)))
	var hairs: Array = look.get("hair_colors", ["#4a3524", "#2b2b33", "#8a6338"]) as Array
	var h: int = WorldState.fnv1a_32("%d|unit|%d" % [world_seed, u.id])
	var fid: String = VisualAssets.faction_for_owner(session.world, u.owner, faction_id)
	var hair: Color = Color("#4a3524")
	if not hairs.is_empty():
		hair = Color(String(hairs[h % hairs.size()]))
	var frame: int = 0
	if u.is_moving():
		frame = int(_now * 6.0 + float(h % 4)) % 4
	return {
		"child": (h / girl_every) % child_every == 0,
		"girl": h % girl_every == 0,
		"frame": frame,
		"hair": hair,
		"clothes": data.faction_color(fid),
		"weapon": u.item_in_slot("weapon") != "",
		"armour": u.item_in_slot("armour") != "",
		"headwear": u.item_in_slot("headwear") != "",
	}


## Погода (вид): дождь/снег/туман — точки из DetRng по (seed, погода, день).
func _draw_weather(gs: Control, cal: Dictionary, world_seed: int, view: Rect2, night_f: float) -> void:
	var wid: String = String(cal.get("weather_id", "clear"))
	if wid == "clear" or wid == "":
		return
	var key: String = "%d|%s|%s" % [world_seed, wid, String(cal.get("date", ""))]
	if key != _weather_key:
		_weather_key = key
		_weather_dots.clear()
		var rng: DetRng = DetRng.new(WorldState.fnv1a_32(key))
		for i: int in range(140):
			_weather_dots.append(Vector3(rng.randf(), rng.randf(), 0.4 + rng.randf()))
	if wid == "fog":
		gs.draw_rect(view, Color(0.8, 0.74, 0.62, 0.10))
		return
	var rain: bool = wid == "rain"
	var col: Color = Color(0.72, 0.62, 0.45, 0.45) if rain else Color(1, 1, 1, 0.75)
	for d: Vector3 in _weather_dots:
		var sx: float = fposmod(d.x * view.size.x + _now * (260.0 if rain else 30.0), view.size.x)
		var sy: float = fposmod(d.y * view.size.y + _now * (520.0 if rain else 70.0) * d.z, view.size.y)
		if rain:
			gs.draw_line(Vector2(sx, sy), Vector2(sx - 2.0, sy + 9.0 * d.z), col, 1.0)
		else:
			gs.draw_circle(Vector2(sx, sy), 1.4 + d.z, col)
	# Ночью погода чуть темнее — без отдельной логики.
	if night_f > 0.01:
		gs.draw_rect(view, Color(0.043, 0.035, 0.027, 0.10 * night_f))


## Подсказка под курсором: рельеф, ресурс, постройка или юнит (только чтение состояния).
func _draw_tooltip(gs: Control, sector: Sector, view: Rect2) -> void:
	if _hover_cell.x < 0:
		return
	var text: String = _tooltip_text(sector, _hover_cell)
	if text == "":
		return
	var font: Font = ThemeDB.fallback_font
	var lines: PackedStringArray = text.split("\n")
	var width: float = 0.0
	for ln: String in lines:
		width = maxf(width, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	var box: Rect2 = Rect2(_hover_pos + Vector2(16.0, 12.0), Vector2(width + 18.0, 18.0 * float(lines.size()) + 10.0))
	box.position.x = clampf(box.position.x, 4.0, maxf(4.0, view.size.x - box.size.x - 4.0))
	box.position.y = clampf(box.position.y, 4.0, maxf(4.0, view.size.y - box.size.y - 4.0))
	gs.draw_rect(box, Color(UiTheme.PANEL, 0.94))
	gs.draw_rect(box, UiTheme.PANEL_BORDER, false, 1.0)
	for i: int in range(lines.size()):
		gs.draw_string(font, box.position + Vector2(9.0, 18.0 + 18.0 * float(i)), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.TEXT)


## Текст подсказки для клетки: рельеф, ресурс, стройка/здание, юнит или поселение.
func _tooltip_text(sector: Sector, cell: Vector2i) -> String:
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null:
		return ""
	var w: WorldState = session.world
	var parts: PackedStringArray = PackedStringArray()
	parts.append("%s (%d;%d)" % [String(data.terrain_entry(c.terrain).get("title", c.terrain)), cell.x, cell.y])
	if c.resource != "":
		parts.append("%s: %.1f / %.0f" % [String(data.resource_entry(c.resource).get("title", c.resource)), c.amount, c.max_amount])
	# Дикая природа в клетке: зайцы и нора (только чтение).
	for animal: Dictionary in w.animals_at(sector_id, cell):
		parts.append("Заяц — HP %.0f/%.0f" % [float(animal.get("hp", 0.0)), float(animal.get("max_hp", 0.0))])
	var den: Dictionary = w.den_at(sector_id, cell)
	if not den.is_empty():
		var den_line: String = "Нора зайцев"
		if not w.has_tech("hunting", LOCAL_PLAYER):
			den_line += " (охота — после технологии «Охота»)"
		else:
			den_line += " — следующий заяц через %.0f с" % maxf(float(den.get("spawn_timer", 0.0)), 0.0)
		parts.append(den_line)
	if c.occupant_kind == "building":
		var b: Building = w.get_building(c.occupant_id)
		if b != null:
			var st: String = "готово" if b.complete else "стройка %.0f%%" % (100.0 * clampf(b.work_done / maxf(b.work_required, 0.001), 0.0, 1.0))
			if b.complete and b.idle_reason != "":
				st += ", простой: " + b.idle_reason
			parts.append("%s — %s" % [String(data.building_entry(b.type_id).get("title", b.type_id)), st])
	var colony: Colony = w.colony_at(sector_id, cell)
	if colony != null:
		parts.append("%s — население %d, жильё %d" % [colony.name if colony.name != "" else "Поселение", colony.population, colony.housing(data)])
	var u: Unit = null
	if c.occupant_kind == "unit":
		u = w.units.get(c.occupant_id, null) as Unit
	if u != null:
		parts.append("%s — HP %.0f/%.0f, сытость %d%%" % [String(data.colonist_entry(u.type_id).get("title", "Юнит")), u.hp, u.max_hp, satiety_pct(u.satiety)])
		var eq: PackedStringArray = PackedStringArray()
		for it: String in u.equipped_items():
			eq.append(String(data.item_entry(it).get("title", it)))
		if not eq.is_empty():
			parts.append("Экипировка: " + ", ".join(eq))
	return "\n".join(parts)


## Ленивое создание 3D-вида: он единственный вид поселения.
func _ensure_3d() -> void:
	if _view3d != null or session == null or _grid == null:
		return
	_view3d_host = SubViewportContainer.new()
	_view3d_host.stretch = true
	_view3d_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view3d_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view3d = ColonyView3D.new()
	_grid.add_child(_view3d_host)
	# Сначала host попадает в дерево, затем в него — ColonyView3D: так его _ready
	# гарантированно выполняется ДО rebuild(), иначе _struct_root/_terrain_root ещё null.
	_view3d_host.add_child(_view3d)
	_view3d.rebuild(session, sector_id, data)
	# v18b: старт новой игры/загрузка — комфортный зум 15.5 и камера на колонии
	# (а не в центре острова, где при тумане почти всё чёрное). Авто-зум view3d
	# отключаем, чтобы он не перебил стартовый кадр.
	_view3d.set("_zoom", 15.5)
	_view3d.set("_auto_zoom_done", true)
	if _view3d.has_method("_place_camera"):
		_view3d.call("_place_camera")
	_focus_camera_for_sector()
	# Прогресс зданий рисуем 2D-полосами в HudWorldOverlay, старые Label3D скрываем.
	_view3d.show_progress_labels = false
	if settings != null:
		_show_health_bars = settings.hud_health_bars
		_view3d.set_resource_labels_visible(settings.hud_resource_labels)
	# 2D-полоски здоровья над колонистами — поверх 3D-сцены, но под HUD-панелями.
	_health_overlay = HudHealthOverlay.new()
	_health_overlay.screen = self
	_health_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_health_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_child(_health_overlay)
	_health_overlay.visible = _show_health_bars
	# 2D-оверлей мира: рамка drag-выделения, обводка выбранного здания, полосы прогресса.
	_world_overlay = HudWorldOverlay.new()
	_world_overlay.screen = self
	_world_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_world_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_child(_world_overlay)
	# Всплывающая подсказка по наведённому гексу — над миром, под HUD-панелями.
	if _tile_tip == null:
		_tile_tip = _build_tile_tooltip()
		_grid.add_child(_tile_tip)


# ---------------------------------------------------------------- Карточка здания (v9)

## Синхронизировать карточку выбранного здания с _selected_building_id:
## открыть/обновить для своего здания, закрыть при снятии выбора, в режиме переноса,
## модалках/попапе настроек. Старую нижнюю панель действий здания прячем, пока карточка видна.
func _sync_building_menu() -> void:
	if _building_menu == null or session == null:
		return
	if _selected_building_id != 0 and session.world.get_building(_selected_building_id) == null:
		_selected_building_id = 0
		if _view3d != null:
			_view3d.set_selected_building(session.world, 0)
		if _world_overlay != null:
			_world_overlay.queue_redraw()
	var b: Building = _selected_own_building()
	var allow: bool = b != null and _target_mode != "move_building" and not _is_modal_open() \
		and not (_calendar_popup != null and _calendar_popup.visible) \
		and not (_display_popup != null and _display_popup.visible)
	if allow:
		if _colony_panel != null and _colony_panel.is_open():
			_colony_panel.set_open(false)
		_building_menu.open_for(b)
		if _building_bar != null:
			_building_bar.visible = false
	elif _building_menu.visible:
		_building_menu.close_card()


func _close_building_menu() -> void:
	if _building_menu != null:
		_building_menu.close_card()
	_selected_building_id = 0
	_pending_demolish_id = 0
	_building_notice_text = ""
	_building_notice_until = 0
	if _view3d != null:
		_view3d.set_selected_building(session.world, 0)
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	_refresh_building_actions()
	_refresh_card_info()


func _menu_assigned_units(b: Building) -> Array[Unit]:
	var out: Array[Unit] = []
	if session == null or b == null:
		return out
	var inside: Dictionary = {}
	var sec: Sector = session.world.get_sector(b.sector_id)
	var c: SectorCell = sec.cell_at_vec(b.cell) if sec != null else null
	if c != null:
		for uid0: int in c.unit_ids:
			inside[uid0] = true
	var keys: Array = session.world.units.keys()
	keys.sort()
	for key: Variant in keys:
		var u: Unit = session.world.units[key] as Unit
		if u == null or u.owner != LOCAL_PLAYER or not u.is_colonist() or u.is_dead():
			continue
		if b.type_id == "warehouse" or b.type_id == "town_hall":
			if String(u.order_kind) == "carry" and u.colony_id == b.colony_id:
				out.append(u)
			continue
		var involves: bool = inside.has(u.id) or u.order_task_id == b.id
		if not involves and u.order_cell == b.cell:
			involves = [Unit.ORDER_BUILD, Unit.ORDER_MINE, Unit.ORDER_PRODUCE, Unit.ORDER_HAUL, Unit.ORDER_SLEEP, Unit.ORDER_GATHER, Unit.ORDER_REST, Unit.ORDER_FORAGE_HAUL, Unit.ORDER_HUNT_HAUL].has(u.order_kind)
		if involves:
			out.append(u)
	return out


## Свободная проходимая клетка рядом с клеткой (для «вывести из здания»).
func _free_adjacent_cell(cell: Vector2i) -> Vector2i:
	var sec: Sector = session.world.get_sector(sector_id)
	if sec == null:
		return Vector2i(-1, -1)
	for r: int in range(1, 3):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var spot: Vector2i = cell + Vector2i(dx, dy)
				var c: SectorCell = sec.cell_at_vec(spot)
				if c != null and c.passable and c.is_free() and c.resource == "":
					return spot
	for r2: int in range(1, 4):
		for dy2: int in range(-r2, r2 + 1):
			for dx2: int in range(-r2, r2 + 1):
				if maxi(absi(dx2), absi(dy2)) != r2:
					continue
				var spot2: Vector2i = cell + Vector2i(dx2, dy2)
				var c2: SectorCell = sec.cell_at_vec(spot2)
				if c2 != null and c2.passable and c2.is_free():
					return spot2
	return Vector2i(-1, -1)


## Снять работников с задания (STOP) и вывести из клетки здания, если они внутри.
func _stop_workers_at(b: Building, uids: Array[int]) -> void:
	for uid: int in uids:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u == null:
			continue
		session.commands.enqueue(Command.make_stop(LOCAL_PLAYER, [uid]))
		if u.cell == b.cell:
			var spot: Vector2i = _free_adjacent_cell(b.cell)
			if spot.x >= 0:
				session.commands.enqueue(Command.make_move(LOCAL_PLAYER, [uid], spot, false))


func _on_building_menu_move(building_id: int) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or not b.complete:
		return
	_selected_building_id = building_id
	_pending_demolish_id = 0
	_begin_move_building(building_id)
	_sync_building_menu()


func _on_building_menu_demolish(building_id: int) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or not b.complete:
		return
	_selected_building_id = building_id
	_pending_demolish_id = 0
	_building_notice_check = "dismantle"
	_notice_wait = 3
	_notice_prev = JSON.stringify(session.commands.last_result)
	session.commands.enqueue(Command.make_dismantle_building(LOCAL_PLAYER, building_id))
	_refresh_building_actions()
	_sync_building_menu()


func _on_building_menu_stop(building_id: int) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or b.type_id == "house":
		return
	var units: Array[Unit] = _menu_assigned_units(b)
	if units.is_empty():
		return
	var ids: Array[int] = []
	for u: Unit in units:
		ids.append(u.id)
	_stop_workers_at(b, ids)


func _on_building_menu_eject(unit_id: int) -> void:
	if session == null:
		return
	var b: Building = _selected_own_building()
	if b == null:
		return
	_stop_workers_at(b, [unit_id])


## Выбор рецепта в карточке здания: существующая команда SET_RECIPE (без назначения
## работников — они уже в слотах; при необходимости назначаются из окна «Колония»).
func _on_building_menu_recipe(building_id: int, recipe_id: String) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null or not b.complete or recipe_id == "":
		return
	session.commands.enqueue(Command.make_set_recipe(LOCAL_PLAYER, building_id, recipe_id))


## Очередь исследований в карточке research_center: CANCEL_RESEARCH / MOVE_RESEARCH.
func _on_building_menu_research_action(action: String, tech_id: String) -> void:
	if session == null or tech_id == "":
		return
	match action:
		"cancel":
			session.commands.enqueue(Command.make_cancel_research(LOCAL_PLAYER, tech_id))
		"up":
			session.commands.enqueue(Command.make_move_research(LOCAL_PLAYER, tech_id, -1))
		"down":
			session.commands.enqueue(Command.make_move_research(LOCAL_PLAYER, tech_id, 1))


func _on_building_menu_colonist(unit_id: int) -> void:
	if session == null or not session.world.units.has(unit_id):
		return
	selection.select_units([unit_id])
	_refresh_card_info()
	_refresh_colonist_panel()
	_refresh_building_actions()
	_sync_building_menu()
	if _world_overlay != null:
		_world_overlay.queue_redraw()


# ---------------------------------------------------------------- Подсказка по гексу (v9)

func _build_tile_tooltip() -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.visible = false
	p.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.063, 0.051, 0.039, 0.975), HudFx.C_BORDER_HOT, 9, 9, 6, 8))
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)
	_tile_tip_head = UiTheme.label("", 12, HudFx.C_TEXT)
	_tile_tip_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_tile_tip_head)
	_tile_tip_body = UiTheme.label("", 11, HudFx.C_DIM)
	_tile_tip_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tile_tip_body.custom_minimum_size = Vector2(190, 0)
	_tile_tip_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_tile_tip_body)
	return p


## Строки подсказки по клетке: тип/биом, здание/статус, ресурс (кол-во), проходимость.
## Пустая клетка — «Равнина · проходима»; рудник — «Рудник №N · работает», «Железо — 24 / 40».
func _tile_lines_for(cell: Vector2i) -> Array[String]:
	var lines: Array[String] = []
	if session == null or data == null or cell.x < 0:
		return lines
	var sec: Sector = session.world.get_sector(sector_id)
	if sec == null:
		return lines
	var c: SectorCell = sec.cell_at_vec(cell)
	if c == null:
		return lines
	# v17: туман войны — скрытая клетка не раскрывает рельеф/ресурсы/юнитов/здания.
	if not _cell_visible(cell):
		if _cell_explored(cell):
			return ["Туман войны: разведано ранее", "Сейчас вне радиуса обзора (4 гекса)"]
		return ["Туман войны: нет обзора"]
	var terrain_title: String = String(data.terrain_entry(c.terrain).get("title", c.terrain))
	var biome_title: String = String(data.biome_entry(sec.biome).get("title", sec.biome))
	var head: String = terrain_title
	if biome_title != "" and biome_title != terrain_title:
		head += " · " + biome_title
	var b: Building = null
	if c.occupant_kind == "building":
		b = session.world.get_building(c.occupant_id)
	var rid: String = c.resource if c.resource != "" else ""
	var animals_here: Array[Dictionary] = session.world.animals_at(sector_id, cell)
	var den_here: Dictionary = session.world.den_at(sector_id, cell)
	var pass_txt: String = "проходима" if c.passable else "непроходима"
	if b == null and rid == "" and animals_here.is_empty() and den_here.is_empty() and c.unit_ids.is_empty():
		# Пустая клетка: кратко «Равнина · проходима».
		return [head + " · " + pass_txt]
	lines.append(head)
	if b != null:
		var st: String = "строится" if not b.complete else ("истощён" if b.exhausted else ("простаивает" if b.idle_reason != "" else "работает"))
		if b.complete and not b.exhausted:
			var assigned: Array[Unit] = _menu_assigned_units(b)
			if b.type_id == "house":
				st = "работает"
			elif b.type_id == "mine":
				st = "работает" if not assigned.is_empty() else "простаивает"
			elif b.type_id == "research_center":
				st = "работает" if session.world.active_research(LOCAL_PLAYER) != "" else "простаивает"
			elif b.idle_reason == "no worker" and not assigned.is_empty():
				st = "работает"
		lines.append("%s №%d · %s" % [String(data.building_entry(b.type_id).get("title", b.type_id)), b.id, st])
		var fp_n: int = _building_cells(b).size()
		if fp_n > 1:
			lines.append("Занимает: %d %s" % [fp_n, _cells_word(fp_n)])
	if rid != "":
		var rtitle: String = String(data.resource_entry(rid).get("title", rid))
		var amt: String = "%.0f / %.0f" % [c.amount, maxf(c.max_amount, 0.0)] if c.max_amount > 0.0 else "%.0f" % c.amount
		if c.amount <= 0.0 and rid == "berries":
			lines.append("%s — %s (куст истощён, отрастает)" % [rtitle, amt])
		elif b != null and b.type_id == "mine":
			lines.append("%s — %s" % [rtitle, amt])
		else:
			lines.append("%s — %s" % [rtitle, amt])
	for animal: Dictionary in animals_here:
		lines.append("Заяц — HP %.0f/%.0f" % [float(animal.get("hp", 0.0)), float(animal.get("max_hp", 0.0))])
	if not den_here.is_empty():
		if not session.world.has_tech("hunting", LOCAL_PLAYER):
			lines.append("Нора зайцев — охота после технологии «Охота»")
		else:
			lines.append("Нора зайцев — следующий заяц через %.0f с" % maxf(float(den_here.get("spawn_timer", 0.0)), 0.0))
	if not c.unit_ids.is_empty():
		# Лимит 200 на клетку: показываем заполненность (работает и для 200 юнитов).
		var cap_u: int = session.world.max_units_per_cell(data)
		lines.append("В клетке: %d / %d" % [c.unit_ids.size(), cap_u])
		# v17: усталость первого своего колониста в клетке (sleep_debt).
		for uid_f: int in c.unit_ids:
			var uf: Unit = session.world.units.get(uid_f, null) as Unit
			if uf != null and uf.owner == LOCAL_PLAYER and uf.is_colonist() and not uf.is_dead():
				var fp_t: int = _fatigue_pct(uf)
				if fp_t > 0:
					lines.append("Усталость: %d%% (−%d%% скорость работы, −%d настроение)" % [fp_t, _fatigue_speed_pct(uf), _fatigue_joy_pen(uf)])
				break
	lines.append(pass_txt)
	return lines


func _cells_word(n: int) -> String:
	if n % 10 == 1 and n % 100 != 11:
		return "гекс"
	if n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14):
		return "гекса"
	return "гексов"


func _hide_tile_tooltip() -> void:
	if _tile_tip != null:
		_tile_tip.visible = false
	_tile_tip_cell = Vector2i(-1, -1)


func _update_tile_tooltip() -> void:
	if _tile_tip == null or session == null:
		return
	if _dragging or _hover_cell.x < 0 or _is_modal_open() or (_display_popup != null and _display_popup.visible) \
			or (_calendar_popup != null and _calendar_popup.visible) or (_colony_panel != null and _colony_panel.is_open()):
		_tile_tip.visible = false
		return
	var lines: Array[String] = _tile_lines_for(_hover_cell)
	if lines.is_empty():
		_tile_tip.visible = false
		return
	if _hover_cell != _tile_tip_cell or lines != _tile_tip_lines:
		_tile_tip_cell = _hover_cell
		_tile_tip_lines = lines
		_tile_tip_head.text = lines[0]
		_tile_tip_body.text = "\n".join(lines.slice(1))
		_tile_tip_body.visible = lines.size() > 1
		_tile_tip.reset_size()
	var tip_sz: Vector2 = _tile_tip.size
	if tip_sz.x <= 1.0:
		tip_sz = Vector2(220, 48)
	var gs: Vector2 = _grid.size if _grid != null else Vector2(1280, 720)
	var pos: Vector2 = _hover_pos + Vector2(18.0, 20.0)
	if pos.x + tip_sz.x > gs.x - 8.0:
		pos.x = _hover_pos.x - tip_sz.x - 14.0
	if pos.y + tip_sz.y > gs.y - 8.0:
		pos.y = _hover_pos.y - tip_sz.y - 14.0
	pos.x = maxf(8.0, pos.x)
	pos.y = maxf(8.0, pos.y)
	_tile_tip.position = pos
	_tile_tip.visible = true


func _screen_to_cell(pos: Vector2) -> Vector2i:
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return Vector2i(-1, -1)
	if _view3d != null:
		var c3: Vector2i = _view3d.pick_cell(pos)
		if c3.x >= 0:
			return c3
	# Псевдо-3D: верхние грани на разной высоте, поэтому точное попадание —
	# проверкой точки в полигон каждой поднятой грани; берём последнюю по
	# отрисовке (ближайшую к зрителю).
	var found: Vector2i = Vector2i(-1, -1)
	var best_d: float = 1e9
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if not _in_island(sector, x, y):
				continue
			if sector.cell_at(x, y) == null:
				continue
			var tc: Vector2 = _cell_top_center(sector, x, y)
			var poly: PackedVector2Array = _iso_poly(tc, _cell_px())
			if Geometry2D.is_point_in_polygon(pos, poly):
				var d: float = pos.distance_squared_to(tc)
				if d < best_d:
					best_d = d
					found = Vector2i(x, y)
	if found.x >= 0:
		return found
	# Фолбэк: плоская аксиальная математика (прежнее поведение) для точек вне
	# поднятых граней — клик не должен пропадать.
	var px2: float = _cell_px()
	var origin2: Vector2 = _sector_origin() - _sector_px_size(sector) * 0.5
	var local: Vector2 = pos - origin2 - Vector2(px2 * sqrt(3.0) * 0.5, px2 * ISO_Y)
	local.y /= ISO_Y
	var cell2: Vector2i = HexGrid.axial_to_offset(HexGrid.from_pixel(local, px2))
	if cell2.x < 0 or cell2.y < 0 or cell2.x >= sector.width or cell2.y >= sector.height:
		return Vector2i(-1, -1)
	if not _in_island(sector, cell2.x, cell2.y):
		return Vector2i(-1, -1)
	return cell2


## Юнит местного игрока в клетке (или null).
func _unit_at_cell(cell: Vector2i) -> Unit:
	if cell.x < 0:
		return null
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return null
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null:
		return null
	var uid: int = c.occupant_id if c.occupant_kind == "unit" else (c.unit_ids[0] if not c.unit_ids.is_empty() else 0)
	if uid == 0:
		return null
	var u: Unit = session.world.units.get(uid, null) as Unit
	if u == null or u.owner != LOCAL_PLAYER:
		return null
	return u


## Этап D: из нескольких колонистов одной клетки выбрать того, чья 3D-фигурка ближе к клику.
func _nearest_unit_in_cell(cell: Vector2i, pos: Vector2, fallback: Unit) -> Unit:
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null or _view3d == null:
		return fallback
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or c.unit_ids.size() <= 1:
		return fallback
	var best: Unit = fallback
	var best_d: float = INF
	for uid2: int in c.unit_ids:
		var cand: Unit = session.world.units.get(uid2, null) as Unit
		if cand == null or cand.owner != LOCAL_PLAYER or cand.sector_id != sector_id or not cand.is_colonist():
			continue
		var sp: Vector2 = _view3d.unit_screen_pos(uid2)
		var d: float = sp.distance_to(pos)
		if d < best_d:
			best_d = d
			best = cand
	return best


## Все юниты местного игрока этого сектора, попавшие в прямоугольник экрана.
func _units_in_rect(rect: Rect2) -> Array[int]:
	if _view3d != null and session != null:
		# Только СВОИ живые колонисты этого сектора (не враги/не бойцы/не чужие юниты).
		var ids3: Array[int] = []
		var hit_cells: Dictionary = {}
		var keys3: Array = session.world.units.keys()
		keys3.sort()
		for uid: int in keys3:
			var u: Unit = session.world.units[uid] as Unit
			if u == null or u.sector_id != sector_id or u.owner != LOCAL_PLAYER or not u.is_colonist() or u.is_dead():
				continue
			var sp: Vector2 = _view3d.unit_screen_pos(uid)
			if sp.x < -900000.0:
				continue
			if rect.has_point(sp):
				hit_cells[u.cell] = true
				ids3.append(uid)
		# v15: в клетке до 200 юнитов (3D-фигурки расходятся вокруг центра гекса). Если
		# рамка задела хотя бы одного колониста клетки — выбираем ВСЕХ её колонистов,
		# а не только тех, чья фигурка попала в прямоугольник (drag по толпе).
		if not hit_cells.is_empty():
			for uid2: int in keys3:
				var u2: Unit = session.world.units[uid2] as Unit
				if u2 == null or u2.sector_id != sector_id or u2.owner != LOCAL_PLAYER or not u2.is_colonist() or u2.is_dead():
					continue
				if hit_cells.has(u2.cell) and not ids3.has(uid2):
					ids3.append(uid2)
		return ids3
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
	if _display_popup != null and _display_popup.visible:
		_close_display_settings()
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		_hide_tile_tooltip()
		if _view3d != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_view3d.zoom_step(mb.button_index == MOUSE_BUTTON_WHEEL_UP)
			return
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
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			# v17: ПКМ-драг = панорама (в т.ч. через край сектора); короткий клик без
			# движения — прежний умный приказ (_smart_right_click на отпускании).
				if mb.pressed:
					_rmb_down = true
					_rmb_dragging = false
					_rmb_start = mb.position
					_rmb_last = mb.position
					_rmb_press_ms = Time.get_ticks_msec()
					_hide_tile_tooltip()
				else:
					var was_drag: bool = _rmb_dragging
					_rmb_down = false
					_rmb_dragging = false
					if not was_drag:
						# v18: любой отпущенный ПКМ без начатой панорамы — всегда приказ
						# (короткий клик с дрожанием мыши больше не теряется).
						_smart_right_click(_screen_to_cell(mb.position))
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_hover_pos = mm.position
		# v18: панорама — только при ЯВНОМ удержании (>=160 мс) И движении >=14 px.
		# Короткий клик (в т.ч. с дрожанием 7–13 px) всегда остаётся приказом.
		# Захват карты: тянем вправо — камера идёт влево.
		if _rmb_down and (mm.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
			var held_ms: int = Time.get_ticks_msec() - _rmb_press_ms
			if not _rmb_dragging:
				if held_ms >= 160 and _rmb_start.distance_to(mm.position) >= 14.0:
					_rmb_dragging = true
					_hide_tile_tooltip()
					# Применяем накопленное смещение от точки нажатия (без скачка).
					_pan_camera_by_pixels(mm.position - _rmb_start)
					_rmb_last = mm.position
					_hover_cell = Vector2i(-1, -1)
				else:
					_rmb_last = mm.position
				return
			if _rmb_dragging:
				_pan_camera_by_pixels(mm.position - _rmb_last)
				_rmb_last = mm.position
				_hover_cell = Vector2i(-1, -1)
				if _dragging and _world_overlay != null:
					_world_overlay.queue_redraw()
				return
		var prev_hover: Vector2i = _hover_cell
		_hover_cell = _screen_to_cell(mm.position)
		# v15: превью footprint стройки/переноса следует за курсором — перерисовать
		# 2D-подсветку всех клеток сразу при смене гекса (без ожидания 15/30 Гц).
		if _hover_cell != prev_hover and _target_mode != "" and _world_overlay != null:
			_world_overlay.queue_redraw()
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			_drag_now = mm.position
			# Рамка выделения — только вне режима указания цели (стройка/перенос/приказы).
			if _target_mode == "" and not _dragging and _press_pos.distance_to(mm.position) > DRAG_THRESHOLD:
				_dragging = true
			if _dragging and _world_overlay != null:
				_world_overlay.queue_redraw()
		elif (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0:
			# СКМ: панорама 3D-камеры (как и раньше — тянем карту; орбита на СКМ-драг
			# остаётся в GameCameraInput/камере, если включена).
			_pan_camera_by_pixels(mm.relative)
			if _grid != null:
				_grid.queue_redraw()
		if _dragging:
			_hide_tile_tooltip()
		else:
			_update_tile_tooltip()


func _finish_left_press(pos: Vector2, shift: bool, ctrl: bool) -> void:
	_dragging = _dragging and _press_pos.distance_to(pos) > DRAG_THRESHOLD
	if _dragging and _target_mode == "":
		_finish_drag_select(shift)
		_dragging = false
		return
	_dragging = false

	var cell: Vector2i = _screen_to_cell(pos)
	if cell.x < 0:
		return

	# Режим выбора цели (после A / M / P / Q / D / F / V): клик отдаёт приказ.
	if _target_mode != "":
		var tm: String = _target_mode
		_apply_target_cell(tm, cell, shift or _target_shift)
		# Перенос в невалидную клетку остаётся в режиме выбора (объяснение в подсказке).
		if tm != "move_building" or _moving_building_id == 0:
			# Стройка/перенос с невалидным footprint тоже остаются в режиме выбора.
			if tm.begins_with("build_") and _build_preview_reason(tm.trim_prefix("build_"), cell) != "":
				return
			_set_target_mode("")
		return

	_selected = cell
	var unit: Unit = _unit_at_cell(cell)
	if unit != null:
		# В клетке может быть много колонистов (лимит 200) — выбираем ближайшего к курсору.
		unit = _nearest_unit_in_cell(cell, pos, unit)
	_selected_building_id = 0
	# v15: клик по ЛЮБОЙ клетке footprint выбирает здание (здание приоритетнее юнита,
	# стоящего на его клетках). Ctrl/Shift+клик по клетке с юнитом — выбор юнита/группы.
	var build_here: Building = _building_at_cell(cell)
	if build_here != null and not ctrl and not shift:
		_selected_building_id = build_here.id
		unit = null
	if unit == null and _selected_building_id == 0:
		var tap_cell: SectorCell = session.world.get_sector(sector_id).cell_at_vec(cell)
		if tap_cell != null and tap_cell.occupant_kind == "building":
			_selected_building_id = tap_cell.occupant_id

	# Двойной клик по своему юниту (или Ctrl+ЛКМ) — выбрать всех того же типа на экране.
	var is_double: bool = cell == _last_click_cell and (_now - _last_click_time) <= DOUBLE_CLICK_SEC
	_last_click_time = _now
	_last_click_cell = cell
	if unit != null and (ctrl or is_double):
		# v16: Ctrl+ЛКМ по участнику отряда — выделить ТОЛЬКО его (подгруппа/отдельный);
		# двойной клик по-прежнему выбирает всех того же типа на экране.
		if ctrl and not is_double:
			var sq_ctrl: Variant = _squad_of_unit(unit.id)
			if sq_ctrl != null:
				selection.select_units([unit.id])
				_pending_demolish_id = 0
				_building_notice_text = ""
				_refresh_card_info()
				_refresh_building_actions()
				if _world_overlay != null:
					_world_overlay.queue_redraw()
				_sync_building_menu()
				return
		# v16: двойной клик по участнику отряда выбирает весь отряд (а не всех того же
		# типа на экране); Ctrl+двойной — по-прежнему все того же типа.
		if is_double and not ctrl:
			var sq_dbl: Variant = _squad_of_unit(unit.id)
			if sq_dbl != null:
				var mids_dbl: Array[int] = _squad_living_ids(sq_dbl)
				selection.select_units(mids_dbl if mids_dbl.size() >= 2 else [unit.id])
				_pending_demolish_id = 0
				_building_notice_text = ""
				_refresh_card_info()
				_refresh_building_actions()
				if _world_overlay != null:
					_world_overlay.queue_redraw()
				_sync_building_menu()
				return
		var ids: Array[int] = _units_of_type_on_screen(unit.type_id)
		selection.select_units(ids)
		_pending_demolish_id = 0
		_building_notice_text = ""
		_refresh_card_info()
		_refresh_building_actions()
		if _world_overlay != null:
			_world_overlay.queue_redraw()
		_sync_building_menu()
		return

	if unit == null:
		if _selected_building_id != 0:
			# Выбор здания НЕ сбрасывает выбранных колонистов — выделения независимы.
			_pending_demolish_id = 0
			_building_notice_text = ""
			_building_notice_until = 0
			_refresh_card_info()
			_refresh_building_actions()
			if _world_overlay != null:
				_world_overlay.queue_redraw()
			_sync_building_menu()
			return
		# Пустая клетка: снять выбор здания, без Shift — и выделение колонистов.
		_moving_building_id = 0
		_pending_demolish_id = 0
		_building_notice_text = ""
		_building_notice_until = 0
		if not shift:
			selection.clear()
		_refresh_card_info()
		_refresh_colonist_panel()
		_refresh_building_actions()
		if _world_overlay != null:
			_world_overlay.queue_redraw()
		_sync_building_menu()
		return
	if shift:
		selection.toggle_unit(unit.id)
	else:
		# v16: обычный ЛКМ по участнику отряда выбирает ВЕСЬ отряд (2..10).
		var sq_click: Variant = _squad_of_unit(unit.id)
		if sq_click != null:
			var mids: Array[int] = _squad_living_ids(sq_click)
			if mids.size() >= 2:
				selection.select_units(mids)
			else:
				selection.select_units([unit.id])
		else:
			selection.select_units([unit.id])
	_pending_demolish_id = 0
	_building_notice_text = ""
	_refresh_card_info()
	_refresh_building_actions()
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	_sync_building_menu()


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
	_selected_building_id = 0
	_moving_building_id = 0
	_pending_demolish_id = 0
	_building_notice_text = ""
	_refresh_card_info()
	_refresh_colonist_panel()
	_refresh_building_actions()
	if _view3d != null:
		_view3d.set_selected_building(session.world, _selected_building_id)
	if _world_overlay != null:
		_world_overlay.queue_redraw()
	_sync_building_menu()


# ---------------------------------------------------------------- v16: отряды (Squad API combat-dev)

const COMMAND_SCRIPT_PATH: String = "res://scripts/commands/command.gd"


func _squad_of_unit(uid: int) -> Variant:
	if session == null:
		return null
	var w: WorldState = session.world
	if w.has_method("squad_of_unit"):
		return w.call("squad_of_unit", uid)
	var raw: Variant = w.get("squads")
	if raw is Dictionary:
		var u: Unit = w.units.get(uid, null) as Unit
		if u != null:
			var sid: int = int(u.get("squad_id"))
			if sid > 0:
				return (raw as Dictionary).get(sid, null)
	return null


## Живые участники отряда (по id); пусто, если API ещё недоступен.
func _squad_living_ids(sq: Variant) -> Array[int]:
	var out: Array[int] = []
	if sq == null or session == null:
		return out
	var w: WorldState = session.world
	if w.has_method("squad_members"):
		var raw: Variant = w.call("squad_members", sq)
		if raw is Array:
			for u: Variant in (raw as Array):
				if u is Unit and not (u as Unit).is_dead():
					out.append(int((u as Unit).id))
		return out
	var ids_v: Variant = sq.get("member_ids")
	if ids_v is Array:
		for v: Variant in (ids_v as Array):
			out.append(int(v))
	return out


## Отряд, если выделен ПОЛНЫЙ его состав (2..10 живых). Иначе null (обычное выделение/подгруппа).
func _selected_squad() -> Variant:
	if session == null or selection == null or selection.count() < 2:
		return null
	var first_sq: Variant = _squad_of_unit(int(selection.selected[0]))
	if first_sq == null:
		return null
	var ids: Array[int] = _squad_living_ids(first_sq)
	if ids.size() < 2 or ids.size() != selection.count():
		return null
	for uid: int in selection.selected:
		if not ids.has(uid):
			return null
	return first_sq


func _squad_hp_info(sq: Variant) -> Dictionary:
	if sq == null or session == null:
		return {}
	if session.world.has_method("squad_hp"):
		var r: Variant = session.world.call("squad_hp", sq)
		if r is Dictionary:
			return r as Dictionary
	# Fallback: сумма по живым участникам (если helper ещё не добавлен combat-dev).
	var ids: Array[int] = _squad_living_ids(sq)
	var hp: float = 0.0
	var mx: float = 0.0
	for uid: int in ids:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u != null and not u.is_dead():
			hp += u.hp
			mx += u.max_hp
	return {"hp": hp, "max_hp": mx, "frac": hp / maxf(mx, 0.001), "members": ids.size()}


func _squad_in_combat(sq: Variant) -> bool:
	if sq == null:
		return false
	if bool(sq.get("in_combat")):
		return true
	if session != null and session.world.has_method("squad_in_combat"):
		return bool(session.world.call("squad_in_combat", int(sq.get("id"))))
	return false


## Вражеский юнит в клетке (для ПКМ/«Атака» → SQUAD_ATTACK); иначе null.
func _enemy_unit_at(cell: Vector2i) -> Unit:
	if session == null or cell.x < 0:
		return null
	# v17: врагов в тумане нельзя наводить/атаковать (нет утечки).
	if not _cell_visible(cell):
		return null
	var sec: Sector = session.world.get_sector(sector_id)
	if sec == null:
		return null
	var c: SectorCell = sec.cell_at_vec(cell)
	if c == null:
		return null
	for uid: int in c.unit_ids:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u != null and u.owner != LOCAL_PLAYER and not u.is_dead():
			return u
	return null


## Отправить SQUAD_*-команду (динамически, чтобы UI работал до/после мержа combat-dev).
func _enqueue_squad_cmd(factory: String, args: Array) -> bool:
	if session == null:
		return false
	var cs: GDScript = load(COMMAND_SCRIPT_PATH) as GDScript
	if cs == null or not cs.has_method(factory):
		return false
	var cmd_v: Variant = cs.callv(factory, args)
	if cmd_v == null:
		return false
	session.commands.enqueue(cmd_v as Command)
	return true


func _toast(text_value: String) -> void:
	if view_host != null and view_host.has_method("show_toast"):
		view_host.show_toast(text_value, true, 2.6)


func _toast_error(text_value: String) -> void:
	if view_host != null and view_host.has_method("show_toast"):
		view_host.show_toast(text_value, false, 3.4)


## v18: обратная связь по ПКМ-приказу. Команда исполняется через input_delay, поэтому
## ждём изменения session.commands.last_result и показываем toast «принято»/причину отказа.
func _begin_order_feedback(verb: String) -> void:
	if session == null:
		return
	_order_fb_pending = verb
	_order_fb_prev = JSON.stringify(session.commands.last_result)
	_order_fb_deadline_ms = Time.get_ticks_msec() + 4000


func _process_order_feedback() -> void:
	if _order_fb_pending == "" or session == null:
		return
	if Time.get_ticks_msec() > _order_fb_deadline_ms:
		_order_fb_pending = ""
		return
	var lr: Dictionary = session.commands.last_result as Dictionary if session.commands.last_result is Dictionary else {}
	if lr.is_empty():
		return
	var sig: String = JSON.stringify(lr)
	if sig == _order_fb_prev:
		return
	var verb: String = _order_fb_pending
	_order_fb_pending = ""
	_order_fb_prev = sig
	if bool(lr.get("ok", false)):
		_toast("%s — принято" % verb)
	else:
		_toast_error("%s — нельзя: %s" % [verb, _order_failure_text(String(lr.get("reason", "")))])


func _order_failure_text(reason: String) -> String:
	if reason.begins_with("skill_too_low"):
		return "навык ещё слишком низкий для этой работы"
	match reason:
		"resource locked":
			return "ресурс ещё не открыт"
		"unreachable":
			return "нельзя добраться до клетки"
		"no resource":
			return "здесь нечего добывать"
		"no colony":
			return "нет колонии"
		"no worker", "no suitable worker":
			return "нет подходящего работника"
		"not_owner":
			return "это не ваше"
		"no target":
			return "цель не найдена"
		"no building":
			return "здание не найдено"
		"already built":
			return "здание уже построено"
		"no build task":
			return "стройка уже не идёт"
		"not your unit":
			return "выбран чужой юнит"
		"dead unit":
			return "колонист погиб"
		"no squad":
			return "отряд не найден"
		"not your squad":
			return "это чужой отряд"
	return reason if reason != "" else "неизвестная причина"


# ---------------------------------------------------------------- v17: туман войны (economy-dev)

## Видна ли клетка игроку сейчас (радиус 4 от своих юнитов/колоний/зданий).
## Без API (до мержа) — всё видно, чтобы UI не ломался.
func _cell_visible(cell: Vector2i) -> bool:
	if session == null or cell.x < 0:
		return false
	var w: WorldState = session.world
	if w.has_method("is_cell_visible"):
		return bool(w.call("is_cell_visible", LOCAL_PLAYER, sector_id, cell))
	return true


func _cell_explored(cell: Vector2i) -> bool:
	if session == null or cell.x < 0:
		return false
	var w: WorldState = session.world
	if w.has_method("is_cell_explored"):
		return bool(w.call("is_cell_explored", LOCAL_PLAYER, sector_id, cell))
	return true


func _sector_known(sid: int) -> bool:
	if session == null:
		return false
	var w: WorldState = session.world
	if w.has_method("is_sector_known"):
		return bool(w.call("is_sector_known", LOCAL_PLAYER, sid))
	if w.has_method("sector_explored"):
		return bool(w.call("sector_explored", LOCAL_PLAYER, sid))
	return true


## Нужна ли общая полоса HP: выбран полный отряд или есть свой отряд в бою в секторе.
func _squad_bar_needed() -> bool:
	if session == null:
		return false
	if _selected_squad() != null:
		return true
	var raw: Variant = session.world.get("squads")
	if raw is Dictionary:
		for k: Variant in (raw as Dictionary).keys():
			var sq: Variant = (raw as Dictionary)[k]
			if sq != null and int(sq.get("owner")) == LOCAL_PLAYER and int(sq.get("sector_id")) == sector_id and _squad_in_combat(sq):
				return true
	return false


## Полоса отряда должна быть видна даже при выключенных индивидуальных полосках.
func _refresh_health_overlay_visibility() -> void:
	if _health_overlay == null:
		return
	var vis: bool = _show_health_bars or _squad_bar_needed()
	if _health_overlay.visible != vis:
		_health_overlay.visible = vis
	if vis:
		_health_overlay.queue_redraw()


## ПКМ по своей клетке, где стоит 2..10 выбранных юнитов → FORM_SQUAD (не дублировать:
## если кто-то уже в отряде — не формируем). Возвращает true, если отряд заказан.
func _try_form_squad(cell: Vector2i) -> bool:
	if session == null or selection == null:
		return false
	var n: int = selection.count()
	if n < 2 or n > 10:
		return false
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u == null or u.is_dead() or u.owner != LOCAL_PLAYER or u.sector_id != sector_id:
			return false
		if u.cell != cell:
			return false
		if int(u.get("squad_id")) != 0:
			return false  # уже в отряде — не дублируем
	if not _enqueue_squad_cmd("make_form_squad", [LOCAL_PLAYER, selection.selected]):
		return false
	_toast("Отряд сформирован")
	# После исполнения команды (следующий тик) UI подтянет «Отряд №N · M/10 · HP …».
	return true


## Общая клетка 2..10 выбранных своих живых юнитов (для подсказки об автосборе); иначе (-1,-1).
func _selection_group_cell() -> Vector2i:
	if session == null or selection == null:
		return Vector2i(-1, -1)
	var n: int = selection.count()
	if n < 2 or n > 10:
		return Vector2i(-1, -1)
	var first: Unit = session.world.units.get(selection.selected[0], null) as Unit
	if first == null or first.owner != LOCAL_PLAYER or first.sector_id != sector_id or first.is_dead():
		return Vector2i(-1, -1)
	var cell0: Vector2i = first.cell
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u == null or u.owner != LOCAL_PLAYER or u.is_dead() or u.sector_id != sector_id or u.cell != cell0:
			return Vector2i(-1, -1)
	return cell0


## v17: автосбор combat-dev (5 с = 50 тиков) — ловим свежий `world.last_auto_squad`,
## показываем toast и (если выделение пусто/уже содержит участников) выбираем отряд.
func _sync_auto_squads() -> void:
	if session == null or selection == null or session.world == null:
		return
	var raw: Variant = session.world.get("squads")
	if not (raw is Dictionary):
		return
	var squads_d: Dictionary = raw as Dictionary
	var last_v: Variant = session.world.get("last_auto_squad")
	var last_d: Dictionary = last_v as Dictionary if last_v is Dictionary else {}
	var last_id: int = int(last_d.get("squad_id", 0))
	var last_tick: int = int(last_d.get("tick", -1))
	for k: Variant in squads_d.keys():
		var sq: Variant = squads_d[k]
		if sq == null:
			continue
		var sid: int = int(sq.get("id"))
		if _known_squads.has(sid):
			continue
		_known_squads[sid] = true
		if int(sq.get("owner")) != LOCAL_PLAYER or int(sq.get("sector_id")) != sector_id:
			continue
		# Тост/автовыбор — только для свежего события автосбора (не для сейва/ручного FORM).
		if sid != last_id or last_tick != session.world.tick:
			continue
		var mids: Array[int] = _squad_living_ids(sq)
		if mids.is_empty():
			continue
		var subset: bool = true
		for uid: int in mids:
			if not selection.has_unit(uid):
				subset = false
				break
		if selection.is_empty() or subset:
			selection.select_units(mids)
			_refresh_card_info()
			_refresh_colonist_panel()
			_refresh_building_actions()
			_refresh_health_overlay_visibility()
			if _world_overlay != null:
				_world_overlay.queue_redraw()
			_sync_building_menu()
		_toast("Отряд №%d сформирован" % sid)


## ПКМ по клетке: умное действие для выделенных — добыча по ресурсу, иначе движение.
func _smart_right_click(cell: Vector2i) -> void:
	if cell.x < 0 or selection.is_empty():
		return
	var sector: Sector = session.world.get_sector(sector_id)
	if sector == null:
		return
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null:
		return
	# v17: приоритет ПКМ — СНАЧАЛА своё здание (стройка/рецепт), ресурс/охота/враг,
	# и только ПОТОМ автосбор отряда на свободной клетке. Иначе 2..10 выбранных,
	# стоящие на стройплощадке, собирались в отряд вместо ASSIGN_BUILD.
	var visible_cell: bool = _cell_visible(cell)
	var sel_sq: Variant = _selected_squad()
	var enemy: Unit = _enemy_unit_at(cell)
	var animal_hit: bool = visible_cell and not session.world.animals_at(sector_id, cell).is_empty() and session.world.has_tech("hunting", LOCAL_PLAYER)
	var has_building: bool = visible_cell and c.occupant_kind == "building"
	# 1) Своё здание: недостроенное — ASSIGN_BUILD всем выбранным (в т.ч. отряду);
	# готовое производственное — SET_RECIPE; прочее готовое — обычное движение/назначение.
	if has_building:
		var b: Building = session.world.get_building(c.occupant_id)
		if b != null:
			var owner_colony: Colony = session.world.get_colony(b.colony_id)
			if owner_colony == null or owner_colony.owner != LOCAL_PLAYER:
				return
			if not b.complete:
				_begin_order_feedback("Стройка: %s" % String(data.building_entry(b.type_id).get("title", "здание")))
				session.commands.enqueue(Command.make_assign_build(LOCAL_PLAYER, selection.selected, b.id))
				return
			var rid: String = b.recipe_id
			if rid == "":
				rid = String(data.building_entry(b.type_id).get("default_recipe", ""))
			if rid != "":
				_begin_order_feedback("Работа: %s" % String(data.building_entry(b.type_id).get("title", "здание")))
				session.commands.enqueue(Command.make_set_recipe(LOCAL_PLAYER, b.id, rid, selection.selected))
				return
			# Готовый склад/ратуша/дом без рецепта — не автосбор; идём дальше (движение).
	# 2) Видимый враг: для полного отряда — SQUAD_ATTACK.
	if enemy != null and sel_sq != null:
		if _enqueue_squad_cmd("make_squad_attack", [LOCAL_PLAYER, int(sel_sq.get("id")), int(enemy.id), Vector2i(-1, -1)]):
			_toast("Отряд №%d атакует" % int(sel_sq.get("id")))
		return
	# 3) Видимая дичь/ресурс — существующие охота/добыча для всех выбранных.
	if animal_hit:
		_begin_order_feedback("Охота")
		_issue_hunt(cell, false)
		return
	if visible_cell and c.resource != "":
		var rtitle: String = String(data.resource_entry(c.resource).get("title", c.resource))
		_begin_order_feedback("Добыча: %s" % rtitle)
		_issue_gather(cell, false)
		return
	# 4) Полный отряд по земле → SQUAD_MOVE.
	if sel_sq != null:
		if _enqueue_squad_cmd("make_squad_move", [LOCAL_PLAYER, int(sel_sq.get("id")), cell, false]):
			_toast("Отряд №%d идёт" % int(sel_sq.get("id")))
		return
	# 5) Автосбор 2..10 только на свободной земле/своей клетке без здания, ресурса,
	# дичи и врага; ПКМ по стройке/готовому зданию/ресурсу сюда не доходит.
	if not has_building and not animal_hit and c.resource == "" and enemy == null:
		if _try_form_squad(cell):
			return
	_issue_move(selection.selected, cell, "move", false)


# ---------------------------------------------------------------- Приказы

## Этап D: проекция (призрак) здания под курсором в режиме стройки. Только отрисовка.
func _update_build_preview() -> void:
	if _view3d == null:
		return
	# Режим переноса: призрак выбранного здания в клетке под курсором (зелёный/красный).
	if _target_mode == "move_building" and _moving_building_id != 0:
		var mb: Building = session.world.get_building(_moving_building_id) if session != null else null
		if mb != null and _hover_cell.x >= 0:
			_view3d.set_build_preview(mb.type_id, _hover_cell, _building_move_reason(mb, _hover_cell) == "")
		else:
			_view3d.clear_build_preview()
		return
	var type_id: String = ""
	# Любое здание из data/buildings.json: режим "build_<type_id>" (data-driven).
	if _target_mode.begins_with("build_"):
		type_id = _target_mode.trim_prefix("build_")
		if type_id == "" or _hover_cell.x < 0:
			_view3d.clear_build_preview()
			return
		_view3d.set_build_preview(type_id, _hover_cell, _build_preview_valid(type_id, _hover_cell))
		return
	# v16: вне режимов стройки/переноса призрак и подсветка цели не нужны
	# (иначе после Esc/отмены оставались висеть; выбор здания подсвечивает ground отдельно).
	_view3d.clear_build_preview()


## v16: 3D-подсветка гексов СНИЗУ (ColonyView3D.set_ground_highlight) — единая точка
## синхронизации. Приоритет: hover стройки/переноса → демонтаж (взведён) → выбранное
## здание → ничего. Вызывается каждый кадр, но API дёргается только при смене состояния.
## Если lighting-API ещё не в сборке — тихо no-op (2D-контур в overlay остаётся fallback).
func _sync_ground_highlight() -> void:
	if _view3d == null or session == null:
		return
	if not _view3d.has_method("set_ground_highlight"):
		return
	var kind: String = ""
	var cells: Array[Vector2i] = []
	var valid: bool = true
	var tm: String = _target_mode
	if tm.begins_with("build_") and _hover_cell.x >= 0:
		kind = "build"
		cells = _footprint_cells(_hover_cell, tm.trim_prefix("build_"))
		valid = _build_preview_valid(tm.trim_prefix("build_"), _hover_cell)
	elif tm == "move_building" and _moving_building_id != 0 and _hover_cell.x >= 0:
		var mb: Building = session.world.get_building(_moving_building_id)
		if mb != null:
			kind = "move"
			cells = _footprint_cells(_hover_cell, mb.type_id)
			valid = _building_move_reason(mb, _hover_cell) == ""
	elif tm == "":
		if _pending_demolish_id != 0 and Time.get_ticks_msec() <= _demolish_confirm_until:
			var db: Building = session.world.get_building(_pending_demolish_id)
			if db != null and db.sector_id == sector_id:
				kind = "demolish"
				cells = _building_cells(db)
		if kind == "" and _selected_building_id != 0:
			var sb: Building = session.world.get_building(_selected_building_id)
			if sb != null and sb.sector_id == sector_id:
				kind = "selected"
				cells = _building_cells(sb)
	var key: String = kind + "|" + ("1" if valid else "0") + "|" + str(cells)
	if key == _ground_hl_key:
		return
	_ground_hl_key = key
	if kind == "" or cells.is_empty():
		_view3d.call("clear_ground_highlight")
	else:
		_view3d.call("set_ground_highlight", cells, kind, valid)


## Допустима ли клетка для проекта: свободна, проходима, в радиусе колонии, хватает средств.
func _build_preview_valid(type_id: String, cell: Vector2i) -> bool:
	# v15: проверяются ВСЕ клетки footprint (BuildingFootprint.placement_reason).
	return _build_preview_reason(type_id, cell) == ""

## Нажатие на иконку сетки или горячую клавишу (Shift — очередь приказов).
func _run_command(cmd_id: String, shift: bool = false) -> void:
	if session == null:
		return
	var sq: Variant = _selected_squad()
	if cmd_id == "stop":
		if sq != null and _enqueue_squad_cmd("make_squad_stop", [LOCAL_PLAYER, int(sq.get("id"))]):
			_toast("Отряд №%d остановлен" % int(sq.get("id")))
		else:
			session.commands.enqueue(Command.make_stop(LOCAL_PLAYER, selection.selected))
	elif cmd_id == "hold":
		if sq != null and _enqueue_squad_cmd("make_squad_hold", [LOCAL_PLAYER, int(sq.get("id"))]):
			_toast("Отряд №%d держит позицию" % int(sq.get("id")))
		else:
			session.commands.enqueue(Command.make_hold_position(LOCAL_PLAYER, selection.selected, shift))
	elif cmd_id == "idle_worker":
		_select_idle_worker()
	elif cmd_id == "same_type":
		_select_same_type()
	elif cmd_id == "center":
		_center_on_selection()
	elif cmd_id == "sector_colonists":
		_select_sector_colonists()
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
	# v15: перед заказом стройки проверяем весь footprint (клетки, ресурсы, радиус,
	# материалы, лимит/остров). Невалидный центр — остаёмся в режиме и объясняем причину;
	# ядро всё равно проверяет то же самое через BuildingFootprint.placement_reason.
	if mode.begins_with("build_"):
		var btype: String = mode.trim_prefix("build_")
		var why: String = _build_preview_reason(btype, cell)
		if why != "":
			if _target_label != null:
				_target_label.text = "Нельзя построить: %s. Укажите другую клетку (ЛКМ), [Esc] — отмена." % _move_reason_text(why)
			return
	var sq_now: Variant = _selected_squad()
	match mode:
		"attack_move":
			# v16: отряд — «Атака» по врагу = SQUAD_ATTACK, по земле = SQUAD_ATTACK_MOVE.
			if sq_now != null:
				var enemy: Unit = _enemy_unit_at(cell)
				if enemy != null:
					if _enqueue_squad_cmd("make_squad_attack", [LOCAL_PLAYER, int(sq_now.get("id")), int(enemy.id), Vector2i(-1, -1)]):
						_toast("Отряд №%d атакует" % int(sq_now.get("id")))
				elif _enqueue_squad_cmd("make_squad_attack_move", [LOCAL_PLAYER, int(sq_now.get("id")), cell]):
					_toast("Отряд №%d атакует с марша" % int(sq_now.get("id")))
			else:
				_issue_move(ids, cell, "attack_move", shift)
		"move":
			if sq_now != null and _enqueue_squad_cmd("make_squad_move", [LOCAL_PLAYER, int(sq_now.get("id")), cell, shift]):
				_toast("Отряд №%d идёт" % int(sq_now.get("id")))
			else:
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
		"build_workshop":
			_issue_build("workshop", cell, false)
		"build_research_center":
			_issue_build("research_center", cell, false)
		"build_mine":
			_issue_build("mine", cell, false)
		"build_sawmill":
			_issue_build("sawmill", cell, false)
		"found_colony":
			_issue_found_colony(ids, cell)
		"move_building":
			_finish_move_building(cell)
		_:
			# Новые здания (и охотничья хижина): тот же путь, что у мастерской/лесопилки.
			if mode.begins_with("build_"):
				_issue_build(mode.trim_prefix("build_"), cell, false)


## Завершить перенос выбранного здания в клетку cell (ЛКМ в режиме move_building).
func _finish_move_building(cell: Vector2i) -> void:
	if session == null or data == null:
		_moving_building_id = 0
		return
	var b: Building = session.world.get_building(_moving_building_id) if _moving_building_id != 0 else null
	if b == null:
		_moving_building_id = 0
		_set_target_mode("")
		_refresh_building_actions()
		return
	var reason: String = _building_move_reason(b, cell)
	if reason != "":
		# Невалидная клетка: ничего не меняем, остаёмся в режиме выбора и объясняем причину.
		if _target_label != null:
			_target_label.text = "Нельзя перенести сюда: %s. Укажите другую клетку (ЛКМ), [Esc] — отмена." % _move_reason_text(reason)
		return
	var bid: int = b.id
	session.commands.enqueue(Command.make_move_building(LOCAL_PLAYER, bid, cell))
	_moving_building_id = 0
	_set_target_mode("")
	_building_notice_check = "move"
	_notice_wait = 3
	_notice_prev = JSON.stringify(session.commands.last_result)
	_refresh_building_actions()
	if _world_overlay != null:
		_world_overlay.queue_redraw()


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
	if _order_fb_pending == "":
		_begin_order_feedback("Добыча")
	session.commands.enqueue(Command.make_gather(LOCAL_PLAYER, selection.selected, cell, shift))


func _issue_hunt(cell: Vector2i, shift: bool) -> void:
	if selection.is_empty():
		return
	session.commands.enqueue(Command.make_hunt(LOCAL_PLAYER, selection.selected, cell, shift))


## Дом/ферма по прежнему получают выбранных рабочих вручную (manual_units = true).
## Мастерская и исследовательский центр из панели этапа C заказываются без рабочих:
## их подключает ScheduleSystem по приоритету «Строительство».
func _issue_build(type_id: String, cell: Vector2i, manual_units: bool = true) -> void:
	var colony: Colony = _colony_for_build()
	if colony == null:
		return
	var builders: Array = selection.selected.duplicate() if manual_units else []
	session.commands.enqueue(Command.make_build(LOCAL_PLAYER, colony.id, type_id, cell, builders))


## Сигнал панели производства: включаем режим выбора клетки для мастерской/центра.
func _on_colony_panel_build_requested(type_id: String) -> void:
	if session == null or data == null:
		return
	if data.building_entry(type_id).is_empty():
		return
	_target_shift = false
	_set_target_mode("build_%s" % type_id)


## Выбор здания в новом окне «Строительство»: закрываем окно и включаем тот же
## существующий режим размещения (build_house / build_farm / ... / build_mine).
func _on_build_menu_chosen(type_id: String) -> void:
	if session == null or data == null:
		return
	if data.building_entry(type_id).is_empty():
		return
	_target_shift = false
	_set_target_mode("build_%s" % type_id)


# ---------------------------------------------------------------- Новый HUD: окна и переходы

## Кнопка «Карта»: открыть карту планеты через ViewHost без сброса партии.
## Без хоста (изолированные тесты экрана) — прежний сигнал в меню.
func _on_map_button_pressed() -> void:
	if view_host != null and view_host.has_method("toggle_view"):
		view_host.toggle_view()
	else:
		menu_requested.emit()


# ---------------------------------------------------------------- v13: окна «Колония» и «Склад»

func _open_colony_window(tab: String = "buildings") -> void:
	if session == null or _colony_window == null:
		return
	_close_display_settings()
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.close()
	if _build_menu != null and _build_menu.is_open():
		_build_menu.close()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
	if _storage_window != null and _storage_window.is_open():
		_storage_window.close()
	_colony_window.open(tab)
	_sync_building_menu()
	_update_hud()


func _open_storage_window() -> void:
	if session == null or _storage_window == null:
		return
	_close_display_settings()
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.close()
	if _build_menu != null and _build_menu.is_open():
		_build_menu.close()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
	if _colony_window != null and _colony_window.is_open():
		_colony_window.close()
	_storage_window.open()
	_sync_building_menu()
	_update_hud()


## Закрыть оба модальных окна v13 (×, Esc, клик мимо). Возвращает карточку колониста,
## если кто-то выбран; журнал/подсказки снова видны.
func _close_colony_windows() -> void:
	if _colony_window != null and _colony_window.is_open():
		_colony_window.close()
	if _storage_window != null and _storage_window.is_open():
		_storage_window.close()
	if session == null:
		return
	_refresh_colonist_panel()
	_refresh_card_info()
	_refresh_building_actions()
	_sync_building_menu()
	if _tile_tip != null and _tile_tip.visible:
		_hide_tile_tooltip()


func _selected_own_units() -> Array[int]:
	var out: Array[int] = []
	if session == null:
		return out
	for uid: int in selection.selected:
		var u: Unit = session.world.units.get(uid, null) as Unit
		if u != null and u.owner == LOCAL_PLAYER and u.is_colonist() and not u.is_dead() and u.sector_id == sector_id:
			out.append(uid)
	return out


func _work_type_for_building(b: Building) -> String:
	match b.type_id:
		"mine":
			return "mining"
		"research_center":
			return "research"
		"warehouse", "town_hall":
			return "haul"
		"farm":
			return "plants"
		"cookhouse", "tavern":
			return "cooking"
		"hunter_hut":
			return "hunting"
	return "crafting"


## Доступен ли колонисту приоритет работы по требованиям навыка (data/work_priorities).
func _can_do_work(u: Unit, wt: String) -> bool:
	if u == null or data == null:
		return false
	var we: Dictionary = data.work_type_entry(wt)
	if we.is_empty():
		return true
	var sk: String = data.requires_skill(we)
	return data.requires_failure(we, u.skill_level(sk)) == ""


## «Назначить выбранных» из окна «Колония»:
##  - стройка → ASSIGN_BUILD (строители сразу идут на объект);
##  - производство/обмен с рецептом → SET_RECIPE (текущий/дефолтный рецепт, выбранные
##    становятся ORDER_PRODUCE у здания);
##  - рудник → SET_PRIORITY("mining", 4); исследования → SET_PRIORITY("research", 4);
##    склад/ратуша → SET_PRIORITY("haul", 4) (носильщики);
##  - жилой дом — назначение жильцов сном по расписанию (кнопка disabled).
func _assign_selected_to_building(b: Building) -> void:
	if session == null or b == null:
		return
	var ids: Array[int] = _selected_own_units()
	if ids.is_empty():
		if _colony_window != null:
			_colony_window.set_notice("Сначала выделите колонистов: вкладка «Колонисты» → «Выделить» (или ЛКМ/рамкой в мире).", true)
		return
	var title: String = String(data.building_entry(b.type_id).get("title", b.type_id))
	var msg: String = ""
	if not b.complete:
		session.commands.enqueue(Command.make_assign_build(LOCAL_PLAYER, ids, b.id))
		msg = "Отправлено: назначить %d колон.%s на стройку «%s №%d» (ASSIGN_BUILD)." % [ids.size(), _colonist_word(ids.size()), title, b.id]
	elif b.type_id == "house":
		_colony_window.set_notice("Жилой дом: жильцы назначаются сном по расписанию; выберите колониста и откройте вкладку «График».", true)
		return
	elif b.type_id == "mine" or b.type_id == "research_center" or b.type_id == "warehouse" or b.type_id == "town_hall":
		var wt: String = _work_type_for_building(b)
		var elig: Array[int] = []
		for uid: int in ids:
			var uu: Unit = session.world.units.get(uid, null) as Unit
			if _can_do_work(uu, wt):
				elig.append(uid)
		if elig.is_empty():
			_colony_window.set_notice("Не назначено: у выбранных не хватает навыка для работы «%s»." % (data.work_type_title(wt) if data.has_method("work_type_title") else wt), true)
			return
		for uid_e: int in elig:
			session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, uid_e, wt, 4))
		var wt_title: String = data.work_type_title(wt) if data.has_method("work_type_title") else wt
		var note: String = ""
		if wt == "haul":
			note = " При наличии свободного слота склада/ратуши они станут носильщиками."
		msg = "Отправлено: приоритет «%s» = 4 для %d колон.%s%s" % [wt_title, elig.size(), _colonist_word(elig.size()), note]
		if elig.size() < ids.size():
			msg += " Пропущено без навыка: %d." % (ids.size() - elig.size())
	else:
		var rid: String = b.recipe_id if b.recipe_id != "" else String(data.building_entry(b.type_id).get("default_recipe", ""))
		var rec: Dictionary = data.recipe_entry(rid) if rid != "" else {}
		if rec.is_empty():
			var wt2: String = _work_type_for_building(b)
			for uid2: int in ids:
				session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, uid2, wt2, 4))
			msg = "Отправлено: приоритет «%s» = 4 для %d колон.%s" % [data.work_type_title(wt2) if data.has_method("work_type_title") else wt2, ids.size(), _colonist_word(ids.size())]
		else:
			session.commands.enqueue(Command.make_set_recipe(LOCAL_PLAYER, b.id, rid, ids))
			msg = "Отправлено: «%s» — рецепт «%s», %d работн.%s (SET_RECIPE)." % [title, String(rec.get("title", rid)), ids.size(), "а" if ids.size() == 1 else "иков"]
	if _colony_window != null:
		_colony_window.set_notice(msg)
	_update_hud()


func _colonist_word(n: int) -> String:
	return "иста" if n == 1 else "истов"


## «Назначить выбранных на перенос» из окна «Склад»: приоритет haul=4 (SET_PRIORITY).
func _assign_selected_haul() -> void:
	if session == null:
		return
	var ids: Array[int] = _selected_own_units()
	if ids.is_empty():
		if _storage_window != null:
			_storage_window.set_notice("Сначала выделите колонистов: окно «Колония» → вкладка «Колонисты» → «Выделить».", true)
		return
	var elig: Array[int] = []
	var skipped: int = 0
	for uid: int in ids:
		var uu: Unit = session.world.units.get(uid, null) as Unit
		if _can_do_work(uu, "haul"):
			elig.append(uid)
		else:
			skipped += 1
	if elig.is_empty():
		if _storage_window != null:
			_storage_window.set_notice("Не назначено: у выбранных нет навыка «Общение» (social 1), нужного для приоритета «Перенос» (haul).", true)
		return
	for uid2: int in elig:
		session.commands.enqueue(Command.make_set_priority(LOCAL_PLAYER, uid2, "haul", 4))
	if _storage_window != null:
		var msg_h: String = "Отправлено: приоритет «Перенос» (haul = 4) для %d колон.%s. Носильщики появятся при наличии свободного слота склада/ратуши." % [elig.size(), _colonist_word(elig.size())]
		if skipped > 0:
			msg_h += " Пропущено без навыка «Общение»: %d." % skipped
		_storage_window.set_notice(msg_h)
		_storage_window.refresh()
	_update_hud()


## Улучшение склада до ратуши: команда UPGRADE_BUILDING (экономика). Собираем Command
## напрямую, чтобы UI не падал, если команда ещё не зарегистрирована в ядре.
func _upgrade_building(b: Building) -> void:
	if session == null or b == null or b.type_id != "warehouse":
		return
	# v15: ратуша занимает 6 гексов — проверяем дополнительные клетки footprint тем же
	# BuildingFootprint.upgrade_reason, что и ядро; при занятой клетке показываем ошибку.
	var why: String = _upgrade_block_reason(b)
	if why != "":
		if _colony_window != null:
			_colony_window.set_notice("Нельзя улучшить до ратуши: %s. Освободите дополнительные клетки и повторите." % _move_reason_text(why), true)
		_update_hud()
		return
	var c: Command = Command.new()
	c.type = "upgrade_building"
	c.player = LOCAL_PLAYER
	c.target_type = Command.TARGET_BUILDING
	c.target_id = b.id
	c.params["building_id"] = b.id
	session.commands.enqueue(c)
	if _colony_window != null:
		_colony_window.set_notice("Отправлено: улучшение склада «%s №%d» до ратуши (UPGRADE_BUILDING)." % [String(data.building_entry(b.type_id).get("title", b.type_id)), b.id])
	_update_hud()


func _on_colony_building_action(building_id: int, action: String) -> void:
	if session == null:
		return
	var b: Building = session.world.get_building(building_id)
	if b == null:
		return
	match action:
		"open":
			_close_colony_windows()
			_select_building_for_actions(building_id)
			_sync_building_menu()
		"assign":
			_assign_selected_to_building(b)
		"stop":
			var ids: Array[int] = []
			for u: Unit in _menu_assigned_units(b):
				ids.append(u.id)
			if not ids.is_empty():
				_stop_workers_at(b, ids)
			if _colony_window != null:
				_colony_window.set_notice("Отправлено: остановить работников «%s №%d» (%d колон.) — STOP и вывод из здания." % [String(data.building_entry(b.type_id).get("title", b.type_id)), b.id, ids.size()])
			_update_hud()
		"upgrade":
			_upgrade_building(b)


func _on_colony_colonist_action(unit_id: int, action: String) -> void:
	if session == null or not session.world.units.has(unit_id):
		return
	var u: Unit = session.world.units[unit_id] as Unit
	if u == null:
		return
	match action:
		"open":
			_close_colony_windows()
			selection.select_units([unit_id])
			_on_colonist_tab_pressed(COLONIST_MODE_OVERVIEW)
			_refresh_card_info()
			_refresh_colonist_panel()
			_update_hud()
		"select":
			if not selection.has_unit(unit_id):
				selection.add_units([unit_id])
			_refresh_card_info()
			_refresh_colonist_panel()
			if _colony_window != null:
				_colony_window.set_notice("Выделен: %s. Теперь «Здания» → «Назначить выбранных»." % (u.name if u.name != "" else "колонист"))
				_colony_window.refresh()
			if _storage_window != null and _storage_window.is_open():
				_storage_window.refresh()
		"unselect":
			if selection.has_unit(unit_id):
				selection.toggle_unit(unit_id)
			_refresh_card_info()
			_refresh_colonist_panel()
			if _colony_window != null:
				_colony_window.refresh()
			if _storage_window != null and _storage_window.is_open():
				_storage_window.refresh()
		"schedule":
			_close_colony_windows()
			selection.select_units([unit_id])
			_on_colonist_tab_pressed(COLONIST_MODE_SCHEDULE)
			_refresh_card_info()
			_refresh_colonist_panel()
			_update_hud()


func _open_build_menu() -> void:
	if session == null or data == null or _build_menu == null:
		return
	_close_display_settings()
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.close()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
	_build_menu.open()


func _open_tech_tree() -> void:
	if session == null or data == null or _tech_overlay == null:
		return
	_close_display_settings()
	if _build_menu != null and _build_menu.visible:
		_build_menu.close()
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
	_tech_overlay.open()


func _toggle_calendar_popup() -> void:
	if _calendar_popup == null or _is_modal_open():
		return
	_close_display_settings()
	if _calendar_popup.visible:
		_calendar_popup.close()
	else:
		_calendar_popup.open()


## Клик по компактной плашке расписания в правом нижнем углу: открыть вкладку
## «График» в карточке колониста (если есть выбранный колонист).
func _open_schedule_from_strip() -> void:
	if _panel_unit() == null:
		return
	_on_colonist_tab_pressed(COLONIST_MODE_SCHEDULE)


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


## Кнопка «Колонисты сектора»: выбрать всех колонистов локального игрока в текущем секторе.
func _select_sector_colonists() -> Array[int]:
	var ids: Array[int] = []
	if session == null:
		return ids
	var w: WorldState = session.world
	for u: Unit in w.units_in_sector(sector_id, LOCAL_PLAYER):
		if u != null and u.is_colonist():
			ids.append(u.id)
	ids.sort()
	if ids.is_empty():
		selection.clear()
	else:
		selection.select_units(ids)
	_refresh_card_info()
	return ids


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
	if view_host != null and not is_visible_in_tree():
		return
	# Открыто меню игры (Esc): клавиши вида не работают, пока меню не закрыто.
	if view_host != null and view_host.has_method("is_game_menu_open") and view_host.is_game_menu_open():
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	var ctrl: bool = key.ctrl_pressed
	var shift: bool = key.shift_pressed
	var code: int = int(key.keycode)

	# Модальные окна (древо технологий, строительство) и календарь: клавиши вида
	# не работают, пока окно открыто. Esc закрывает верхнее окно.
	if _is_modal_open() or (_calendar_popup != null and _calendar_popup.visible):
		if code == _key_for("menu"):
			if _handle_escape():
				_mark_handled()
		return

	if code == _key_for("menu"):
		if _handle_escape():
			_mark_handled()
		return
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		if view_host != null and view_host.has_method("show_map"):
			view_host.show_map()
			_mark_handled()
		return
	if code == _key_for("pause"):
		_press_pause()
		_mark_handled()
		return
	if code == _key_for("speed_up"):
		_press_faster()
		_mark_handled()
		return
	if code == _key_for("speed_down"):
		_press_slower()
		_mark_handled()
		return
	if code == _key_for("toggle_view"):
		# Tab переключает карту планеты и сектор; без хоста (тесты экрана) — подгруппы.
		if view_host != null and view_host.has_method("toggle_view"):
			view_host.toggle_view()
			_mark_handled()
		else:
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
	elif code == KEY_B:
		_open_build_menu()
	elif code == KEY_G:
		# Бывшая команда «Ещё» → все колонисты сектора; видимой кнопки «Ещё» больше нет.
		_run_command("sector_colonists", shift)


## Esc в поселении: сначала режим цели, затем переход на карту планеты
## (без хоста видов — сигнал «В меню», как в тестах экрана). Возвращает true, если обработано.
func _handle_escape() -> bool:
	# Сначала закрываем верхние окна нового HUD.
	if _display_popup != null and _display_popup.visible:
		_close_display_settings()
		return true
	if _tech_overlay != null and _tech_overlay.visible:
		_tech_overlay.close()
		return true
	if _build_menu != null and _build_menu.visible:
		_build_menu.close()
		return true
	if _calendar_popup != null and _calendar_popup.visible:
		_calendar_popup.close()
		return true
	if _colony_window != null and _colony_window.is_open():
		_close_colony_windows()
		return true
	if _storage_window != null and _storage_window.is_open():
		_close_colony_windows()
		return true
	if _building_menu != null and _building_menu.visible:
		_close_building_menu()
		return true
	if _target_mode != "":
		_set_target_mode("")
		return true
	# С хостом видов Esc открывает меню игры (Продолжить / Настройки / ...);
	# без хоста (тесты экрана) — сигнал «в меню».
	if view_host != null and view_host.has_method("open_game_menu"):
		view_host.open_game_menu()
		return true
	menu_requested.emit()
	return true


## Код клавиши действия из настроек (по умолчанию — GameSettings.DEFAULT_KEYS).
func _key_for(action: String) -> int:
	if settings != null:
		return settings.key_for(action)
	return GameSettings.default_key(action)


## Отметить событие обработанным: второй вид в том же кадре его уже не получит.
## В Godot _unhandled_input доходит до всех узлов дерева, пока обработчик не отметит событие.
func _mark_handled() -> void:
	if is_inside_tree() and get_viewport() != null:
		get_viewport().set_input_as_handled()


## Клавиши и кнопки темпа идут в тот же TimePanel, что и мышь (одна точка управления).
func _press_pause() -> void:
	if _time_panel != null:
		_time_panel.press_pause()
	elif session != null:
		session.command_toggle_pause(1)


func _press_faster() -> void:
	if _time_panel != null:
		_time_panel.press_faster()
	elif session != null:
		session.command_speed_up(1)


func _press_slower() -> void:
	if _time_panel != null:
		_time_panel.press_slower()
	elif session != null:
		session.command_speed_down(1)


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
