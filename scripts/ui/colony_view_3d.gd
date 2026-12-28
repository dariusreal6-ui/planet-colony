extends SubViewport
## Истинный 3D-вид поселения: гексы-колонны по высотам terrain.json, постройки
## колонии и юниты-меши. Позиции юнитов берутся из симуляции (WorldState.units +
## дробная позиция из game_screen._unit_screen_pos), поэтому голод, навыки и
## приказы остаются в основной симуляции — вид только отображает состояние.

const R: float = 1.0
const HEXW: float = 1.7320508
const STEP: float = 0.55
const BOTTOM: float = -0.3
## Этап В2: единый уровень воды и береговой линии. Прибрежные рёбра/вершины
## суши плавно уходят под воду (WATER_Y), море чуть ниже — без щелей и ступенек.
const WATER_Y: float = -0.18
const SEA_Y: float = -0.20
const SAND_COLOR: Color = Color("b8a97c")
## Процедурные модели зданий/колонистов (scripts/ui/colony_models.gd). Ссылаемся
## через preload, а не на глобальное имя класса: так вид работает и без перескана
## кэша class_name (headless-тесты, свежий клон).
const ColonyArt = preload("res://scripts/ui/colony_models.gd")
## Атмосфера вида: свет/тени по суткам, погода (дождь/снег/туман), облака при отдалении.
const WorldAtmosphereScript = preload("res://scripts/ui/world_atmosphere.gd")
## Процедурные материалы/текстуры гекс-плиток, вода и мелкие детали поверхности.
const PlanetTiles = preload("res://scripts/ui/planet_tiles.gd")
## Кастомный курсор (оверлей поверх всего) и СКМ-орбита камеры.
const GameCursorScript = preload("res://scripts/ui/game_cursor.gd")
const GameCameraInputScript = preload("res://scripts/ui/game_camera_input.gd")

## Орбита камеры: наклон по умолчанию (~35°) и допустимые пределы СКМ-драга.
const CAM_ELEV_DEFAULT: float = 0.61548
const CAM_ELEV_MIN: float = 0.42
const CAM_ELEV_MAX: float = 1.02
## Плоская надпись руды: базовый размер и безопасная ширина квада в мире.
## Гекс шириной 1.73 (апофема 0.866); надпись сдвинута к переднему краю на 0.49,
## поэтому ширина строки ограничена 0.80 — даже угол с учётом высоты строки и
## обводки остаётся внутри вписанной окружности гекса (радиус ≤ ~0.86).
const RES_LABEL_FONT: int = 64
const RES_LABEL_PIXEL: float = 0.0050
const RES_LABEL_MAX_W: float = 0.80
const RES_LABEL_FRONT_OFFSET: float = 0.49

## Тона хвои для трёх ярусов деревьев (нижний тёмный → светлая макушка).
const TREE_TONES: Array = [
	{"dark": Color("111f17"), "mid": Color("192b1e"), "top": Color("263a28")},
	{"dark": Color("14231a"), "mid": Color("1d3022"), "top": Color("2a3f2b")},
	{"dark": Color("0f1e18"), "mid": Color("172920"), "top": Color("223629")},
	]
const ROCK_TONES: Array[Color] = [Color("54585e"), Color("484c52")]
## Явные визуальные образы рудных гексов: порода + цветные кристаллы/вкрапления +
## подпись, чтобы железо/металлы/уголь нельзя было спутать с обычной землёй.
static var RESOURCE_LOOKS: Dictionary = {
	"iron": {
		"title": "Железо", "label_title": "Железо", "rock": Color("40332d"),
		"gem": Color("6e3926"), "gem_hi": Color("a85a38"),
		"label": Color("ead8b6"), "label_outline": Color("1a130d"),
		"gems": 4, "tall": 0.92, "rough": 0.38, "metal": 0.52,
	},
	"metal": {
		# На плите — короткое «Металл»: длинное «Металлы» не влезало в безопасную
		# ширину гекса; HUD/подсказки по-прежнему используют title «Металлы».
		"title": "Металлы", "label_title": "Металл", "rock": Color("4a463d"),
		"gem": Color("8f7a3f"), "gem_hi": Color("c4ab62"),
		"label": Color("ead9b0"), "label_outline": Color("1a130d"),
		"gems": 3, "tall": 1.12, "rough": 0.28, "metal": 0.72,
	},
	"coal": {
		"title": "Уголь", "label_title": "Уголь", "rock": Color("222326"),
		"gem": Color("0d0e11"), "gem_hi": Color("3b4048"),
		"label": Color("d8d1c0"), "label_outline": Color("080605"),
		"gems": 5, "tall": 0.72, "rough": 0.22, "metal": 0.42,
	},
	"gold": {
		"title": "Золото", "label_title": "Золото", "rock": Color("463d2c"),
		"gem": Color("a47c30"), "gem_hi": Color("d9b35a"),
		"label": Color("ecd49a"), "label_outline": Color("1a130d"),
		"gems": 4, "tall": 0.95, "rough": 0.22, "metal": 0.78,
	},
}

var _cam: Camera3D = null
var _env: Environment = null
var _sun: DirectionalLight3D = null
## Мягкий холодный заполняющий свет (без теней) — тёплый свет / холодные тени.
var _fill: DirectionalLight3D = null
var _atmosphere = null
## Радиус острова в мировых координатах вида (для облаков/осадков).
var _island_radius: float = 10.0
## Радиус только текущего острова (без соседних): для стартового зума.
var _island_radius_cur: float = 10.0
## Экран-владелец (только чтобы читать его GameSettings; мир не трогаем).
var _screen_ref = null
var _terrain_root: Node3D = null
var _struct_root: Node3D = null
var _unit_root: Node3D = null
var _unit_nodes: Dictionary = {}
var _disp_pos: Dictionary = {}
var _sel_ring: MeshInstance3D = null
## Этап D: по кольцу на каждого выбранного колониста (групповое выделение).
var _sel_rings: Array[MeshInstance3D] = []
## Этап D: полупрозрачный призрак здания под курсором в режиме стройки.
var _build_ghost: Node3D = null
var _ghost_key: String = ""
## Геометрия призрака (тип+valid+клетки footprint): при смене клеток/footprint
## пересобираем модель/основание; _ghost_key остаётся "type:ok/bad" (тесты).
var _ghost_geom_key: String = ""
var _ghost_anchor: Vector3 = Vector3.ZERO
## 3D-подсветка гексов СНИЗУ (на земле/платформе, под моделями): заливка + контур
## по внешней границе footprint, без точек на углах. Пересобирается только при
## смене cells/kind/valid.
var _ground_hl: MeshInstance3D = null
var _ground_hl_key: String = ""
var _ground_hl_kind: String = ""
var _ground_hl_mat: StandardMaterial3D = null
## v17: 3D-туман войны — один ArrayMesh на видимые сектора (плотный для
## неразведанных, полупрозрачный для разведанных-не-видимых). Пересборка только
## при смене видимости/сектора; видимые клетки не закрываются.
var _fog_mesh: MeshInstance3D = null
var _fog_mat: StandardMaterial3D = null
## Мягкие клочья тумана (2 слоя плоскостей с радиальным градиентом alpha) —
## один дополнительный draw-call, пересобираются вместе с мешем тумана.
var _fog_wisp_mesh: MeshInstance3D = null
var _fog_wisp_mat: StandardMaterial3D = null
var _fog_wisps: int = 0
var _fog_key: String = ""
var _fog_states: Dictionary = {}     # "sid:x:y" -> 0 hidden / 1 explored-memory / 2 visible
var _fog_summary: Dictionary = {}
var _fog_dirty: bool = false
var _fog_enabled: bool = true
var _fog_last_ms: int = 0
## Этап Б: тяжёлые синки (структуры/ресурсы/дичь/анимации/атмосфера) — по
## накопленному delta ~9 Гц (0.11 с); юниты, кольца, выделение, туман (свой
## 120 мс throttle), пикинг — как раньше. Первый вызов после rebuild — сразу.
const SLOW_SYNC_INTERVAL: float = 0.11
var _slow_acc: float = 0.0
var _slow_synced_once: bool = false
var _building_ring: MeshInstance3D = null
## Этап R: плавающие подписи прогресса 1–100% над зданиями (building_id -> Label3D).
var _progress_labels: Dictionary = {}
## 2D-полосы прогресса из GameScreen заменяют Label3D; GameScreen выставляет false.
var show_progress_labels: bool = true
## Названия жил (Label3D "ResourceLabel"): можно скрыть из настроек отображения HUD.
var resource_labels_visible: bool = true
var _resource_labels: Array[Label3D] = []
## Стартовый zoom подстраивается в rebuild по радиусу острова (16x16 было 13.5;
## для 19x19/271 гекса — чуть дальше, чтобы остров хорошо читался).
var _zoom: float = 15.0
var _az: float = 0.7853982
## Наклон камеры (рад от горизонта); меняется СКМ-драгом по вертикали.
var _elev: float = CAM_ELEV_DEFAULT
var _mid: Vector3 = Vector3.ZERO
var _built_sid: int = -1
var _built_data: GameData = null
## Последний мир из rebuild()/sync_units(): только для визуального сдвига фигурок
## с клеток ресурсов (чтобы дерево/камень не прятали колониста). Не изменяется.
var _world_ref: WorldState = null
var _pick_sector: Sector = null
var _struct_sig: Vector3i = Vector3i(-1, -1, -1)
## Доп. сигнатура построек: тип/complete/footprint/cells — пересборка модели
## при достройке/апгрейде/смене footprint, даже если число зданий не изменилось.
var _struct_sig_extra: String = ""
var _geo_cache: Dictionary = {}
var _unit_mat: StandardMaterial3D = null
var _head_mat: StandardMaterial3D = null
## Клетки зданий видимых секторов: "sid:x:y" -> type_id (или "__colony" для ратуши).
## Нужны только для визуального сдвига колониста ко входу, симуляцию не трогаем.
var _building_cells: Dictionary = {}
## Вращающиеся части зданий (мельница, шкив копра) и дым трубы.
var _struct_rotors: Array[Node3D] = []
var _struct_smoke: Array[Dictionary] = []
## Короткий «хвост» подсветки боя по id юнита: in_combat ставится по тикам и может мигать.
var _combat_flash: Dictionary = {}
## Накопленные детали поверхности (травинки/цветы/камешки) для MultiMesh.
var _detail_items: Dictionary = {}
## MultiMesh-узлы травы/цветов/камешков: LOD — скрываем на среднем/дальнем зуме.
var _detail_nodes: Array[Node3D] = []
## Центры клеток суши (текущий сектор + соседние острова) в координатах вида:
## по ним атмосфера ставит облака и не даёт им свисать над водой/краем.
var _land_tiles: Array[Vector3] = []
## Этап В: ячейки для единого сглаженного меша суши (центр/углы/цвет) и вода
## (нужна только для усреднения высот углов на берегу).
var _smooth_cells: Dictionary = {}
var _smooth_waters: Array[Dictionary] = []
## Угол -> сглаженная высота (для 3D-сетки на поверхности и воды).
var _smooth_corner_h: Dictionary = {}
## 3D-сетка гексов (этап В2): все клетки — в режиме стройки/цели; одна клетка —
## при наведении. Строится один раз за rebuild (сетка всех клеток) и по ключу
## наведения (одна клетка), а не в 2D-оверлее.
var _grid_all: MeshInstance3D = null
var _grid_hover: MeshInstance3D = null
var _grid_hover_key: String = ""
var _grid_show_all: bool = false
var _grid_visible_key: String = ""
var _grid_mat: StandardMaterial3D = null
## Контактные тени одним MultiMesh (деревья — один раз при rebuild; юниты — каждый
## кадр обновляются трансформы, без создания MeshInstance3D на каждого).
var _tree_shadow_mm: MultiMeshInstance3D = null
var _unit_shadow_mm: MultiMeshInstance3D = null
var _unit_shadow_cap: int = 0
var _unit_shadow_used: int = 0
var _tree_shadow_xf: Array[Transform3D] = []
var _low_quality: bool = false
## Кэш материалов и мешей ресурсов (деревья/камни/золото) — не плодим по экземпляру.
var _res_mats: Dictionary = {}
var _res_meshes: Dictionary = {}
## Дикая природа и истощённый лес (визуал): зайцы, норы, ягодные кусты, пни.
var _animal_root: Node3D = null
var _animal_nodes: Dictionary = {}
var _animal_disp: Dictionary = {}
## Толпа >24 юнитов в клетке: детальные модели скрываются, рисуется один
## MultiMesh из простых «плащей» (1 draw-call на всю клетку); выбранные юниты
## остаются детальными, кольца/HP-полосы HUD работают по позициям симуляции.
var _crowd_root: Node3D = null
var _crowd_pool: Array[MeshInstance3D] = []
var _crowd_cap_mesh: CapsuleMesh = null
var _crowd_mats: Dictionary = {}
var _crowd_slots: Array[Dictionary] = []
var _selected_ids: Dictionary = {}
## Клетка ("sid:x:y") -> {group, stump, sid, cell, w, top_y, v} для дерево↔пень.
var _wood_vis: Dictionary = {}
## Клетка -> {group, berries: Array, shown, sid, cell} для кустов (amount → ягоды).
var _berry_vis: Dictionary = {}
## Клетка ("sid:x:y") -> Node3D ресурса (дерево/пень/куст/руда/камень/золото):
## прячем на клетках footprint здания.
var _res_groups: Dictionary = {}
## Клетка -> Node3D норы (скрываем на footprint).
var _den_nodes: Dictionary = {}
## Клетка footprint -> {anchor: Vector2i, size: int, type: String}.
var _footprint_info: Dictionary = {}
## Кэш материалов основания footprint: вид (stone/wood), верх/бок, вариант.
var _footprint_mats: Dictionary = {}
var _auto_zoom_done: bool = false

func _ready() -> void:
	own_world_3d = true
	add_to_group("graphics_listeners")
	gui_disable_input = true
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.075, 0.17, 0.25)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.70, 0.92)
	env.fog_enabled = true
	env.fog_light_color = Color(0.34, 0.50, 0.62)
	env.fog_density = 0.0042
	env.ambient_light_energy = 0.34
	env_node.environment = env
	add_child(env_node)
	_env = env
	var sun := DirectionalLight3D.new()
	# Направление/цвет/энергия солнца каждый кадр считаются в WorldAtmosphere по
	# GameCalendar (утро → полдень → закат → ночь). Здесь — только старт «полдень».
	sun.rotation_degrees = Vector3(-52.0, 23.0, 0.0)
	sun.light_energy = 1.31
	sun.light_color = Color(1.0, 0.945, 0.84)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.5
	add_child(sun)
	_sun = sun
	# Холодный заполняющий свет с противоположной стороны: не даёт теневым
	# сторонам провалиться в чёрное и добавляет тёплый свет / холодные тени.
	# Теней не отбрасывает. Направление и энергия обновляются атмосферой.
	var fill := DirectionalLight3D.new()
	fill.name = "SkyFill"
	fill.rotation_degrees = Vector3(-26.0, 168.0, 0.0)
	fill.light_energy = 0.15
	fill.light_color = Color(0.56, 0.72, 1.0)
	fill.light_specular = 0.2
	fill.shadow_enabled = false
	add_child(fill)
	_fill = fill
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(500.0, 500.0)
	sea.mesh = plane
	sea.material_override = PlanetTiles.sea_material()
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position.y = SEA_Y
	add_child(sea)
	_terrain_root = Node3D.new()
	add_child(_terrain_root)
	_struct_root = Node3D.new()
	add_child(_struct_root)
	_unit_root = Node3D.new()
	add_child(_unit_root)
	_animal_root = Node3D.new()
	_animal_root.name = "Wildlife"
	add_child(_animal_root)
	_crowd_root = Node3D.new()
	_crowd_root.name = "CrowdProxies"
	add_child(_crowd_root)
	_crowd_cap_mesh = CapsuleMesh.new()
	_crowd_cap_mesh.radius = 0.068
	_crowd_cap_mesh.height = 0.47
	_crowd_cap_mesh.radial_segments = 6
	_crowd_cap_mesh.rings = 3
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = _zoom
	# ВАЖНО (GL Compatibility): для ортографической камеры PSSM берёт за максимум
	# теней z_far камеры, а не directional_shadow_max_distance. При стандартном
	# far=4000 первый каскад растягивается на сотни юнитов, тень становится
	# грубой и маленькие объекты (деревья, колонисты) её не дают. far=120
	# покрывает остров с запасом и даёт мягкие читаемые тени от зданий/юнитов/деревьев.
	_cam.far = 120.0
	_cam.current = true
	add_child(_cam)
	_atmosphere = WorldAtmosphereScript.new()
	_atmosphere.name = "WorldAtmosphere"
	add_child(_atmosphere)
	_atmosphere.setup(env, sun, _cam, fill)
	_unit_mat = StandardMaterial3D.new()
	_unit_mat.albedo_color = Color("3f6fae")
	_unit_mat.roughness = 0.6
	_head_mat = StandardMaterial3D.new()
	_head_mat.albedo_color = Color("e8c39a")
	_head_mat.roughness = 0.7
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.34
	ring_mesh.outer_radius = 0.44
	_sel_ring = MeshInstance3D.new()
	_sel_ring.mesh = ring_mesh
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color("ffd98a")
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sel_ring.material_override = ring_mat
	_sel_ring.visible = false
	add_child(_sel_ring)
	_sel_rings.append(_sel_ring)
	_build_ghost = Node3D.new()
	_build_ghost.visible = false
	add_child(_build_ghost)
	var br_mesh := TorusMesh.new()
	br_mesh.inner_radius = 0.46
	br_mesh.outer_radius = 0.57
	_building_ring = MeshInstance3D.new()
	_building_ring.mesh = br_mesh
	var br_mat := StandardMaterial3D.new()
	br_mat.albedo_color = Color("7de3ff")
	br_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_building_ring.material_override = br_mat
	_building_ring.visible = false
	add_child(_building_ring)
	_ground_hl = MeshInstance3D.new()
	_ground_hl.name = "GroundHighlight"
	_ground_hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ground_hl.visible = false
	add_child(_ground_hl)
	_ground_hl_mat = StandardMaterial3D.new()
	_ground_hl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ground_hl_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ground_hl_mat.vertex_color_use_as_albedo = true
	_ground_hl_mat.vertex_color_is_srgb = true
	_ground_hl_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ground_hl_mat.disable_fog = true
	_ground_hl_mat.render_priority = 2
	_ground_hl.material_override = _ground_hl_mat
	_fog_mesh = MeshInstance3D.new()
	_fog_mesh.name = "FogOfWar"
	_fog_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fog_mesh.visible = false
	add_child(_fog_mesh)
	_fog_mat = StandardMaterial3D.new()
	_fog_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fog_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fog_mat.vertex_color_use_as_albedo = true
	_fog_mat.vertex_color_is_srgb = true
	_fog_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fog_mat.disable_fog = true
	_fog_mat.render_priority = 0
	_fog_mesh.material_override = _fog_mat
	_fog_wisp_mesh = MeshInstance3D.new()
	_fog_wisp_mesh.name = "FogWisps"
	_fog_wisp_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fog_wisp_mesh.visible = false
	add_child(_fog_wisp_mesh)
	_fog_wisp_mat = StandardMaterial3D.new()
	_fog_wisp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fog_wisp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fog_wisp_mat.vertex_color_use_as_albedo = true
	_fog_wisp_mat.vertex_color_is_srgb = true
	_fog_wisp_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fog_wisp_mat.disable_fog = true
	_fog_wisp_mat.render_priority = 1
	_fog_wisp_mesh.material_override = _fog_wisp_mat
	_ensure_cursor_and_input()


## Кастомный курсор и обработчик СКМ-орбиты живут в корне дерева: SubViewport
## не получает ввод напрямую, а курсор должен быть виден поверх всего (в т.ч.
## в меню/на карте после первого входа в поселение). В headless не создаём.
func _ensure_cursor_and_input() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var root_node: Window = tree.root
	if root_node.get_node_or_null("GameCursorLayer") == null:
		var layer: CanvasLayer = CanvasLayer.new()
		layer.name = "GameCursorLayer"
		layer.layer = 128
		root_node.add_child(layer)
		var cursor: Control = GameCursorScript.new()
		cursor.name = "GameCursor"
		layer.add_child(cursor)
	var input_node: Node = root_node.get_node_or_null("GameCameraInput")
	if input_node == null:
		input_node = GameCameraInputScript.new()
		input_node.name = "GameCameraInput"
		root_node.add_child(input_node)
	if input_node.has_method("bind"):
		input_node.call("bind", self)

static func _in_island(sector: Sector, x: int, y: int) -> bool:
	var radius: int = mini(sector.width, sector.height) / 2
	var center: Vector2i = HexGrid.offset_to_axial((sector.width - 1) / 2, (sector.height - 1) / 2)
	return HexGrid.distance(HexGrid.offset_to_axial(x, y), center) <= radius

static func _is_water(t: String) -> bool:
	return t.find("water") >= 0 or t.find("river") >= 0 or t.find("lake") >= 0

static func _h2(x: int, y: int) -> float:
	var n: int = x * 374761393 + y * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return float(absi(n ^ (n >> 16)) % 1000) / 1000.0

static func _vary(base: Color, v: float, amt: float) -> Color:
	var t: float = absf(v - 0.5) * 2.0
	return base.lerp(Color.WHITE if v > 0.5 else Color.BLACK, t * amt)

func _column_h(sector: Sector, x: int, y: int, data: GameData) -> float:
	if x < 0 or y < 0 or x >= sector.width or y >= sector.height:
		return -0.6
	var c: SectorCell = sector.cell_at(x, y)
	if c == null or not _in_island(sector, x, y):
		return -0.6
	if _is_water(c.terrain):
		return 0.0
	if data == null:
		return 1.0
	var te: Dictionary = data.terrain_entry(c.terrain)
	return 1.0 + float(int(te.get("height", 0)))

static func _world_of(x: float, y: float) -> Vector3:
	return Vector3(HEXW * (x + 0.5 * float(int(absi(roundi(y))) & 1)), 0.0, 1.5 * R * y)

func _hex_mesh(hgt: float) -> CylinderMesh:
	var key: int = int(round(hgt * 40.0))
	if _geo_cache.has(key):
		return _geo_cache[key] as CylinderMesh
	var m := CylinderMesh.new()
	m.top_radius = 1.0
	m.bottom_radius = 1.0
	m.height = hgt
	m.radial_segments = 6
	_geo_cache[key] = m
	return m

func rebuild(session: GameSession, sid: int, data: GameData) -> void:
	var sector: Sector = session.world.get_sector(sid)
	if sector == null:
		return
	_built_sid = sid
	_built_data = data
	_world_ref = session.world
	_pick_sector = sector
	for c: Node in _terrain_root.get_children():
		c.queue_free()
	_detail_items = {"blade": [], "flower": [], "pebble": []}
	_detail_nodes.clear()
	_land_tiles.clear()
	_smooth_cells.clear()
	_smooth_waters.clear()
	_smooth_corner_h.clear()
	_grid_all = null
	_grid_hover = null
	_grid_hover_key = ""
	_grid_visible_key = ""
	_tree_shadow_mm = null
	_tree_shadow_xf.clear()
	_resource_labels.clear()
	_wood_vis.clear()
	_berry_vis.clear()
	_res_groups.clear()
	_den_nodes.clear()
	_footprint_info.clear()
	clear_ground_highlight()
	_fog_key = ""
	_fog_states.clear()
	_fog_summary.clear()
	_fog_last_ms = 0
	_fog_dirty = false
	_slow_acc = 0.0
	_slow_synced_once = false
	if _fog_mesh != null:
		_fog_mesh.visible = false
		_fog_mesh.mesh = null
	if _fog_wisp_mesh != null:
		_fog_wisp_mesh.visible = false
		_fog_wisp_mesh.mesh = null
	var n_island: int = 0
	var acc: Vector3 = Vector3.ZERO
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if _in_island(sector, x, y) and sector.cell_at(x, y) != null:
				acc += _world_of(float(x), float(y))
				n_island += 1
	_mid = (acc / float(maxi(n_island, 1)))
	_mid.y = 0.0
	_island_radius = 0.0
	_island_radius_cur = 0.0
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if not _in_island(sector, x, y):
				continue
			var c: SectorCell = sector.cell_at(x, y)
			if c == null:
				continue
			var cw: Vector3 = _world_of(float(x), float(y)) - _mid
			_island_radius = maxf(_island_radius, Vector2(cw.x, cw.z).length())
			_add_column(x, y, c, cw, data, sid)
	_island_radius_cur = _island_radius
	# Этап F: единый рендер соседних гексов в мировых координатах.
	# Смещение центра соседа = (hex_pos соседа - hex_pos текущего) * SPAN, в пикселях гекс-сетки.
	for nb_id: int in sector.neighbors:
		var nb: Sector = session.world.get_sector(nb_id)
		if nb == null:
			continue
		var off_px: Vector2 = HexGrid.to_pixel((nb.hex_pos - sector.hex_pos) * WorldCoords.SPAN, 1.0)
		var shift: Vector3 = Vector3(off_px.x, 0.0, off_px.y)
		for ny: int in range(nb.height):
			for nx: int in range(nb.width):
				if not _in_island(nb, nx, ny):
					continue
				var nc: SectorCell = nb.cell_at(nx, ny)
				if nc == null:
					continue
				var nw: Vector3 = _world_of(float(nx), float(ny)) - _mid + shift
				_island_radius = maxf(_island_radius, Vector2(nw.x, nw.z).length())
				_add_column(nx, ny, nc, nw, data, nb.id)
	# Норы зайцев — на текущем острове (на соседних — только рельеф/деревья, чтобы
	# не плодить сотни мелких объектов и держать FPS на 19x19).
	for den: Dictionary in sector.dens:
		_add_den(sector, den, Vector3.ZERO)
	# Стартовый зум по размеру острова: 16x16 (радиус ~11–12) остаётся ~13.5,
	# 19x19/271 гекс — чуть дальше, чтобы остров читался целиком по высоте.
	if not _auto_zoom_done and _island_radius_cur > 0.0:
		# Только текущий остров (соседи дают _island_radius ~41). Для 271 гекса
		# радиус ~15.5 → зум ~14.3–15: остров виден по высоте, детали читаемы.
		_zoom = clampf(maxf(13.5, _island_radius_cur * 0.92), 13.5, 16.0)
		_auto_zoom_done = true
	_build_ground_details()
	_build_smooth_land()
	_place_camera()
	if _atmosphere != null:
		_atmosphere.set_world(_mid, _island_radius, _land_tiles)
	_sync_fog(session.world, sid)
	_struct_sig = Vector3i(-1, -1, -1)
	_sync_structures(session.world, sid)
	_apply_fog_visibility(session.world)

func _add_column(x: int, y: int, c: SectorCell, w: Vector3, data: GameData, cell_sid: int = -1) -> void:
	var h: float = _column_h_at(x, y, c, data)
	var top_y: float = h * STEP
	var hgt: float = top_y - BOTTOM
	if hgt <= 0.02:
		return
	var v: float = _h2(x, y)
	var water: bool = _is_water(c.terrain)
	var cell_key_s: String = "%d:%d:%d" % [(cell_sid if cell_sid >= 0 else _built_sid), x, y]
	if water:
		# Этап В2: вода — часть единой триангуляции острова (см. _build_smooth_land):
		# плоские клетки на WATER_Y, общие углы с сушей, без отдельных колонн-призм.
		_smooth_waters.append({"w": w, "top": WATER_Y})
	else:
		# y — высота верхушки плитки: нужна атмосфере, чтобы облако на экране
		# оставалось над самой плиткой (а не над её основанием у воды).
		_land_tiles.append(Vector3(w.x, top_y, w.z))
		var tv: int = int(floor(_h2(x + 91, y + 37) * 3.0)) % 3
		var ore_kind: String = _resource_kind(c.resource) if c.resource != "" and c.amount > 0.0 else ""
		# Этап В: вместо отдельной «картонной» колонны с тёмным бевелом клетка
		# попадает в единый сглаженный меш суши (см. _build_smooth_land): высоты
		# углов усредняются по соседям, цвета биомов плавно смешиваются.
		_smooth_cells[cell_key_s] = {
			"w": w, "top": top_y, "x": x, "y": y,
			# Этап В2: руда больше НЕ красит весь гекс в серую «лепёшку» — цвет
			# биома обычный, а жилу показывают компактные кристаллы/скалы (см. _add_ore_cluster).
			"color": PlanetTiles.smooth_base_color(c.terrain),
			"vary": 0.94 + 0.12 * _h2(x * 3 + 17, y * 5 + 11),
		}
		# Рудные клетки — порода/кристаллы: траву и цветы на них не растим.
		# На соседних островах (не текущий сектор) мелкую траву не плодим — экономия
		# геометрии при 19x19 и сохранение бесшовного силуэта.
		if ore_kind == "" and cell_sid == _built_sid:
			_queue_ground_details(c, w, top_y, tv)
	# Берри и лес рисуем и при amount<=0: пустой куст/пень (см. _add_resource).
	# На соседних островах — только деревья (лес): руды/ягоды/камни/золото и их
	# подписи есть на текущем 271-гексном острове; соседи остаются бесшовным
	# фоном без лишних draw-call'ов.
	var allow_res: bool = (cell_sid == _built_sid) or c.resource.find("wood") >= 0
	if allow_res and c.resource != "" and (c.amount > 0.0 or c.resource.find("wood") >= 0 or c.resource.find("berries") >= 0):
		_add_resource(c, w, top_y, v, "%d:%d:%d" % [(cell_sid if cell_sid >= 0 else _built_sid), x, y])

## Этап В: единый сглаженный меш суши.
##  • вершины — центры гексов (своя высота) и общие углы (среднее высот трёх
##    соседних гексов; вода/край острова тянут угол к уровню моря) — рельеф
##    становится плавным, без вертикальных ступенек;
##  • нормали считаются по общим вершинам (гладкое освещение склонов);
##  • UV = (world_pos.x, world_pos.z), albedo = вершинный цвет (усреднённый по
##    соседним биомам на углах) × бесшовная нейтральная фактура;
##  • на границе с водой/морем — короткий земляной откос, закрывающий стык.
## Этап В2: единая бесшовная триангуляция острова (суша + вода).
##  • общие угловые вершины для ВСЕХ клеток острова (суши и воды) — треугольных
##    дыр между тройками соседних гексов больше нет;
##  • у внутреннего угла трёх сухопутных гексов высота = среднее их высот; если
##    среди соседей есть вода/край острова — угол плавно уходит на WATER_Y (-0.18);
##  • нормали гладкие (по общим вершинам), UV = world_pos.xz, цвет = смесь биомов
##    с песочным переходом у берега;
##  • вода — вторая поверхность того же меша: плоские клетки на WATER_Y по тем же
##    угловым координатам, шейдер воды работает в мировых координатах.
func _build_smooth_land() -> void:
	if _smooth_cells.is_empty() and _smooth_waters.is_empty():
		return
	# 1) Угол -> соседи (суша/вода), сумма высот/цветов.
	var corner: Dictionary = {}
	for key0: Variant in _smooth_cells.keys():
		var ci: Dictionary = _smooth_cells[key0] as Dictionary
		var w: Vector3 = ci["w"] as Vector3
		var top: float = float(ci["top"])
		var col: Color = (ci["color"] as Color) * float(ci["vary"])
		for k: int in range(6):
			var a: float = deg_to_rad(90.0 - 60.0 * float(k))
			var ck: String = "%d:%d" % [roundi((w.x + cos(a)) * 1000.0), roundi((w.z + sin(a)) * 1000.0)]
			var e: Dictionary = corner.get(ck, {}) as Dictionary
			if e.is_empty():
				e = {"sum": 0.0, "col": Color(0, 0, 0, 0), "land": 0, "total": 0, "water": false, "ids": []}
				corner[ck] = e
			e["sum"] = float(e["sum"]) + top
			e["col"] = (e["col"] as Color) + col
			e["land"] = int(e["land"]) + 1
			e["total"] = int(e["total"]) + 1
			(e["ids"] as Array).append(String(key0))
	var wi_i: int = 0
	for wi: Dictionary in _smooth_waters:
		var ww: Vector3 = wi["w"] as Vector3
		for k2: int in range(6):
			var a2: float = deg_to_rad(90.0 - 60.0 * float(k2))
			var wk: String = "%d:%d" % [roundi((ww.x + cos(a2)) * 1000.0), roundi((ww.z + sin(a2)) * 1000.0)]
			var we: Dictionary = corner.get(wk, {}) as Dictionary
			if we.is_empty():
				we = {"sum": 0.0, "col": Color(0, 0, 0, 0), "land": 0, "total": 0, "water": false, "ids": []}
				corner[wk] = we
			we["water"] = true
			we["total"] = int(we["total"]) + 1
			(we["ids"] as Array).append("w:%d" % wi_i)
		wi_i += 1
	# 2) Высоты/цвета углов; прибрежные клетки получают песочный тон.
	var corner_h: Dictionary = {}
	var corner_col: Dictionary = {}
	var corner_coast: Dictionary = {}
	var coastal: Dictionary = {}
	for ck2: Variant in corner.keys():
		var ce: Dictionary = corner[ck2] as Dictionary
		var coast_c: bool = bool(ce["water"]) or int(ce["total"]) < 3
		corner_coast[ck2] = coast_c
		if coast_c:
			corner_h[ck2] = WATER_Y
			for cid: Variant in ce["ids"]:
				if not String(cid).begins_with("w:"):
					coastal[String(cid)] = true
		else:
			corner_h[ck2] = clampf(float(ce["sum"]) / float(maxi(1, int(ce["land"]))), WATER_Y, 80.0)
		var lc: int = maxi(1, int(ce["land"]))
		corner_col[ck2] = ((ce["col"] as Color) / float(lc)) if int(ce["land"]) > 0 else SAND_COLOR
	var corner_sandy: Dictionary = {}
	for ck3: Variant in corner.keys():
		var ne: Dictionary = corner[ck3] as Dictionary
		var sandy: bool = false
		for cid2: Variant in ne["ids"]:
			var s2: String = String(cid2)
			if not s2.begins_with("w:") and coastal.has(s2):
				sandy = true
				break
		corner_sandy[ck3] = sandy
	_smooth_corner_h = corner_h
	# 3) Поверхность суши.
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var idx: PackedInt32Array = PackedInt32Array()
	var vidx: Dictionary = {}
	for key1: Variant in _smooth_cells.keys():
		var cell: Dictionary = _smooth_cells[key1] as Dictionary
		var cw: Vector3 = cell["w"] as Vector3
		var ctop: float = float(cell["top"])
		var ccol: Color = (cell["color"] as Color) * float(cell["vary"])
		if coastal.has(String(key1)):
			ccol = ccol.lerp(SAND_COLOR, 0.5)
		var center_i: int = verts.size()
		verts.append(Vector3(cw.x, ctop, cw.z))
		cols.append(ccol)
		uvs.append(Vector2(cw.x, cw.z))
		var ring: Array[int] = []
		for k3: int in range(6):
			var a3: float = deg_to_rad(90.0 - 60.0 * float(k3))
			var px: float = cw.x + cos(a3)
			var pz: float = cw.z + sin(a3)
			var pk: String = "%d:%d" % [roundi(px * 1000.0), roundi(pz * 1000.0)]
			if not vidx.has(pk):
				var vcol: Color = corner_col.get(pk, SAND_COLOR) as Color
				if bool(corner_coast.get(pk, false)):
					vcol = vcol.lerp(SAND_COLOR, 0.88)
				elif bool(corner_sandy.get(pk, false)):
					vcol = vcol.lerp(SAND_COLOR, 0.36)
				vidx[pk] = verts.size()
				verts.append(Vector3(px, float(corner_h.get(pk, WATER_Y)), pz))
				cols.append(vcol)
				uvs.append(Vector2(px, pz))
			ring.append(int(vidx[pk]))
		for k4: int in range(6):
			idx.append(center_i)
			idx.append(ring[(k4 + 1) % 6])
			idx.append(ring[k4])
	# 4) Гладкие нормали по общим вершинам (фронтальная грань — по часовой).
	var nrm: PackedVector3Array = PackedVector3Array()
	nrm.resize(verts.size())
	for t: int in range(0, idx.size(), 3):
		var ia: int = idx[t]
		var ib: int = idx[t + 1]
		var ic: int = idx[t + 2]
		var fn: Vector3 = (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
		nrm[ia] = nrm[ia] + fn
		nrm[ib] = nrm[ib] + fn
		nrm[ic] = nrm[ic] + fn
	for ni: int in range(nrm.size()):
		if nrm[ni].length_squared() > 0.0000001:
			nrm[ni] = nrm[ni].normalized()
		else:
			nrm[ni] = Vector3.UP
	var mesh: ArrayMesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, PlanetTiles.smooth_material())
	# 5) Вода: плоские клетки на WATER_Y по тем же угловым координатам.
	if not _smooth_waters.is_empty():
		var wv: PackedVector3Array = PackedVector3Array()
		var wn: PackedVector3Array = PackedVector3Array()
		var wuv: PackedVector2Array = PackedVector2Array()
		var widx: PackedInt32Array = PackedInt32Array()
		for wi2: Dictionary in _smooth_waters:
			var ww2: Vector3 = wi2["w"] as Vector3
			var wci: int = wv.size()
			wv.append(Vector3(ww2.x, WATER_Y, ww2.z))
			wn.append(Vector3.UP)
			wuv.append(Vector2(ww2.x, ww2.z))
			var wring: Array[int] = []
			for k5: int in range(6):
				var a5: float = deg_to_rad(90.0 - 60.0 * float(k5))
				var wx: float = ww2.x + cos(a5)
				var wz: float = ww2.z + sin(a5)
				wring.append(wv.size())
				wv.append(Vector3(wx, WATER_Y, wz))
				wn.append(Vector3.UP)
				wuv.append(Vector2(wx, wz))
			for k6: int in range(6):
				widx.append(wci)
				widx.append(wring[(k6 + 1) % 6])
				widx.append(wring[k6])
		var warr: Array = []
		warr.resize(Mesh.ARRAY_MAX)
		warr[Mesh.ARRAY_VERTEX] = wv
		warr[Mesh.ARRAY_NORMAL] = wn
		warr[Mesh.ARRAY_TEX_UV] = wuv
		warr[Mesh.ARRAY_INDEX] = widx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warr)
		mesh.surface_set_material(1, PlanetTiles.water_material())
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "SmoothLand"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_terrain_root.add_child(mi)
	# 6) 3D-сетка гексов и контактные тени деревьев (MultiMesh).
	_build_hex_grid_all()
	_build_tree_shadows()

# ---------------------------------------------------------------- Этап В2: 3D-сетка гексов и тени-MultiMesh

func _grid_material() -> StandardMaterial3D:
	if _grid_mat != null:
		return _grid_mat
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_fog = true
	m.render_priority = 2
	_grid_mat = m
	return _grid_mat


## Полоски-рёбра гексов прямо в 3D-пространстве: на поверхности суши (высота
## общего угла + 0.02) или на уровне воды. Никакой 2D-отрисовки и зависимости
## от масштаба экранного зума.
func _grid_mesh_for_cells(cells: Array, alpha: float, half_w: float) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var idx: PackedInt32Array = PackedInt32Array()
	if _pick_sector != null:
		for cv: Variant in cells:
			if not (cv is Vector2i):
				continue
			var cell: Vector2i = cv as Vector2i
			var sc: SectorCell = _pick_sector.cell_at_vec(cell)
			if sc == null:
				continue
			var is_water: bool = _is_water(sc.terrain)
			var w: Vector3 = _world_of(float(cell.x), float(cell.y)) - _mid
			var ring: Array[Vector3] = []
			for k: int in range(6):
				var a: float = deg_to_rad(90.0 - 60.0 * float(k))
				var px: float = w.x + cos(a)
				var pz: float = w.z + sin(a)
				var pk: String = "%d:%d" % [roundi(px * 1000.0), roundi(pz * 1000.0)]
				var h: float = WATER_Y if is_water else float(_smooth_corner_h.get(pk, WATER_Y))
				ring.append(Vector3(px, h + 0.02, pz))
			for k2: int in range(6):
				var pa: Vector3 = ring[k2]
				var pb: Vector3 = ring[(k2 + 1) % 6]
				var dx: float = pb.x - pa.x
				var dz: float = pb.z - pa.z
				var dl: float = sqrt(dx * dx + dz * dz)
				if dl < 0.0001:
					continue
				var nx: float = -dz / dl * half_w
				var nz: float = dx / dl * half_w
				var base: int = verts.size()
				verts.append(Vector3(pa.x + nx, pa.y, pa.z + nz))
				verts.append(Vector3(pa.x - nx, pa.y, pa.z - nz))
				verts.append(Vector3(pb.x + nx, pb.y, pb.z + nz))
				verts.append(Vector3(pb.x - nx, pb.y, pb.z - nz))
				var gcol: Color = Color(0.94, 0.90, 0.78, alpha)
				for q: int in range(4):
					cols.append(gcol)
				idx.append(base)
				idx.append(base + 2)
				idx.append(base + 1)
				idx.append(base + 1)
				idx.append(base + 2)
				idx.append(base + 3)
	var mesh: ArrayMesh = ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_hex_grid_all() -> void:
	if _pick_sector == null:
		return
	var cells: Array[Vector2i] = []
	for y: int in range(_pick_sector.height):
		for x: int in range(_pick_sector.width):
			if not _in_island(_pick_sector, x, y):
				continue
			if _pick_sector.cell_at(x, y) == null:
				continue
			cells.append(Vector2i(x, y))
	var mesh: ArrayMesh = _grid_mesh_for_cells(cells, 0.30, 0.018)
	_grid_all = MeshInstance3D.new()
	_grid_all.name = "HexGridAll"
	_grid_all.mesh = mesh
	_grid_all.material_override = _grid_material()
	_grid_all.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grid_all.visible = false
	_terrain_root.add_child(_grid_all)


## API из GameScreen: показывать сетку всех клеток (стройка B / режим цели) или
## только гекс под курсором. Кэшируется по ключу — без перестройки меша в _process.
func set_hex_grid(show_all_grid: bool, hover_cell: Vector2i, hover_enabled: bool = true) -> void:
	var hov: bool = hover_enabled and not show_all_grid and hover_cell.x >= 0 and hover_cell.y >= 0
	var key: String = "%s|%s|%s" % ["1" if show_all_grid else "0", str(hover_cell) if hov else "", "1" if hover_enabled else "0"]
	if key == _grid_visible_key:
		return
	_grid_visible_key = key
	if _grid_all != null:
		_grid_all.visible = show_all_grid
	if _grid_hover == null and hov and _pick_sector != null:
		_grid_hover = MeshInstance3D.new()
		_grid_hover.name = "HexGridHover"
		_grid_hover.material_override = _grid_material()
		_grid_hover.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_terrain_root.add_child(_grid_hover)
	if _grid_hover != null:
		if hov:
			var hk: String = "%d:%d" % [hover_cell.x, hover_cell.y]
			if hk != _grid_hover_key:
				_grid_hover_key = hk
				_grid_hover.mesh = _grid_mesh_for_cells([hover_cell], 0.75, 0.028)
			_grid_hover.visible = true
		else:
			_grid_hover.visible = false


## Все контактные тени деревьев — один MultiMeshInstance3D (вместо сотен
## MeshInstance3D-детей). Собирается после того, как известны позиции/масштабы.
func _build_tree_shadows() -> void:
	if _tree_shadow_xf.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = PlanetTiles.blob_shadow_mesh()
	mm.instance_count = _tree_shadow_xf.size()
	for i: int in range(_tree_shadow_xf.size()):
		mm.set_instance_transform(i, _tree_shadow_xf[i])
	_tree_shadow_mm = MultiMeshInstance3D.new()
	_tree_shadow_mm.name = "TreeContactShadows"
	_tree_shadow_mm.multimesh = mm
	_tree_shadow_mm.material_override = PlanetTiles.blob_shadow_material()
	_tree_shadow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tree_shadow_mm.visible = not _low_quality
	_terrain_root.add_child(_tree_shadow_mm)

func _column_h_at(x: int, y: int, c: SectorCell, data: GameData) -> float:
	if _is_water(c.terrain):
		return 0.0
	if data == null:
		return 1.0
	var te: Dictionary = data.terrain_entry(c.terrain)
	return 1.0 + float(int(te.get("height", 0)))

func _add_resource(c: SectorCell, w: Vector3, top_y: float, v: float, cell_key: String = "") -> void:
	var g := Node3D.new()
	if c.resource.find("wood") >= 0 or c.resource.find("tree") >= 0:
		if c.amount <= 0.0:
			# Истощённая лесная клетка: пень с порослью вместо живого дерева.
			g.add_child(ColonyArt.build_stump())
			g.position = Vector3(w.x, top_y, w.z)
			_terrain_root.add_child(g)
			_res_groups[cell_key] = g
			_wood_vis[cell_key] = {"group": g, "stump": true, "sid": _sid_from_key(cell_key), "cell": Vector2i(c.x, c.y), "w": w, "top_y": top_y, "v": v}
			return
		# Хвоя: три яруса (тёмный низ → светлая макушка) из кэшированных мешей/материалов.
		var tone: int = int(floor(v * 3.0)) % TREE_TONES.size()
		var trunk := MeshInstance3D.new()
		trunk.mesh = _res_tree_trunk()
		trunk.material_override = _res_mat("trunk", Color("3d2c1c"), 0.95)
		trunk.position.y = 0.15
		g.add_child(trunk)
		var tone_d: Dictionary = TREE_TONES[tone] as Dictionary
		for ti: int in range(3):
			var cone := MeshInstance3D.new()
			cone.mesh = _res_tree_cone(ti)
			var mat_key: String = "tree_%s_%d" % [["dark", "mid", "top"][ti], tone]
			cone.material_override = _res_mat(mat_key, tone_d[["dark", "mid", "top"][ti]] as Color, 0.94)
			cone.position.y = [0.48, 0.80, 1.08][ti]
			g.add_child(cone)
		# Разброс размера дерева по клетке (0.88..1.16) — лес не выглядит строем.
		var ts: float = 0.88 + 0.28 * _h2(int(round(w.x * 31.0)), int(round(w.z * 29.0)))
		g.scale = Vector3(ts, ts, ts)
		# Этап В2: тень — в общем MultiMesh (_build_tree_shadows), а не отдельным узлом.
		_tree_shadow_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.86 * ts, 1.0, 0.86 * ts)),
			Vector3(w.x, top_y + 0.012, w.z)))
		_wood_vis[cell_key] = {"group": g, "stump": false, "sid": _sid_from_key(cell_key), "cell": Vector2i(c.x, c.y), "w": w, "top_y": top_y, "v": v}
	elif c.resource.find("berries") >= 0:
		# Ягодный куст: 10 ягод, видимость масштабируется по amount/max_amount.
		_build_berry_into(g, c, cell_key)
		g.position = Vector3(w.x, top_y, w.z)
		_terrain_root.add_child(g)
		_res_groups[cell_key] = g
		return
	elif _resource_kind(c.resource) != "":
		# Железо / металлы / уголь: цветные кристаллические вкрапления + подпись.
		_add_ore_cluster(g, _resource_kind(c.resource), c, v, cell_key)
	elif c.resource.find("iron") >= 0 or c.resource.find("stone") >= 0 or c.resource.find("ore") >= 0:
		var rtone: int = int(floor(v * 2.0)) % ROCK_TONES.size()
		var rock := MeshInstance3D.new()
		rock.mesh = _res_rock_mesh()
		rock.material_override = _res_mat("rock_%d" % rtone, ROCK_TONES[rtone], 0.98)
		rock.position.y = 0.15
		rock.rotation.y = v * TAU
		# Этап В2: аккуратный скальный выход внутри гекса — радиус ~0.24–0.29.
		rock.scale = Vector3(0.9 + 0.12 * _h2(int(round(w.x * 7.0)), 3), 0.9 + 0.14 * v, 0.9 + 0.1 * _h2(5, int(round(w.z * 9.0))))
		g.add_child(rock)
		# Второй камень поменьше — жила выглядит естественнее, чем один шар.
		var rock2 := MeshInstance3D.new()
		rock2.mesh = _res_rock_mesh()
		rock2.material_override = rock.material_override
		rock2.position = Vector3(0.16 + 0.04 * v, 0.07, 0.08 - 0.08 * v)
		rock2.rotation.y = v * 7.0
		rock2.scale = Vector3(0.46, 0.42 + 0.08 * v, 0.5)
		g.add_child(rock2)
		# Снежная шапка на камнях холмов и гор — как в html-примере.
		if c.terrain.find("hill") >= 0 or c.terrain.find("mountain") >= 0:
			var snow := MeshInstance3D.new()
			snow.mesh = _res_snow_mesh()
			snow.material_override = _res_mat("snow", Color("aeb6b9"), 0.8)
			snow.position = Vector3(0.0, 0.31, 0.0)
			g.add_child(snow)
	else:
		# Прочие ресурсы — золотая жила (октаэдр-стиль: приплюснутый золотой кристалл).
		var nugget := MeshInstance3D.new()
		nugget.mesh = _res_gold_mesh()
		nugget.material_override = _res_mat("gold", Color("bd933a"), 0.4, 0.6)
		nugget.position.y = 0.16
		g.add_child(nugget)
	g.position = Vector3(w.x, top_y, w.z)
	_terrain_root.add_child(g)
	_res_groups[cell_key] = g


func _sid_from_key(key: String) -> int:
	var parts: PackedStringArray = key.split(":")
	return int(parts[0]) if parts.size() >= 1 and parts[0].is_valid_int() else _built_sid


func _build_berry_into(g: Node3D, c: SectorCell, cell_key: String) -> void:
	var bush: Node3D = ColonyArt.build_berry_bush()
	g.add_child(bush)
	var berries: Array = []
	for ch: Node in bush.get_children():
		if String(ch.name).begins_with("Berry_"):
			berries.append(ch)
	var info: Dictionary = {"group": g, "berries": berries, "shown": -1, "sid": _sid_from_key(cell_key), "cell": Vector2i(c.x, c.y)}
	_berry_vis[cell_key] = info
	_apply_berry_ratio(info, c)


## amount/max_amount → сколько ягод на кусте видно (0 — пустой куст).
func _apply_berry_ratio(info: Dictionary, cell: SectorCell) -> void:
	var berries: Array = info.get("berries", []) as Array
	var ratio: float = 0.0
	if cell != null and cell.max_amount > 0.0:
		ratio = clampf(cell.amount / cell.max_amount, 0.0, 1.0)
	var n: int = int(ceil(ratio * float(berries.size()))) if ratio > 0.0 else 0
	if n == int(info.get("shown", -1)):
		return
	info["shown"] = n
	for i: int in range(berries.size()):
		var b: Node3D = berries[i] as Node3D
		if b != null and is_instance_valid(b):
			b.visible = i < n
			var s: float = 0.8 + 0.35 * ratio
			b.scale = Vector3(s, s, s)


## Точечная синхронизация визуала ресурсов с симуляцией: дерево→пень при amount<=0,
## пень→дерево при восстановлении; число ягод на кустах. Ничего не пишет в мир.
func _sync_resource_visuals(world: WorldState) -> void:
	for key: String in _wood_vis.keys():
		var info: Dictionary = _wood_vis[key] as Dictionary
		var sec: Sector = world.get_sector(int(info.get("sid", -1)))
		var cell: SectorCell = sec.cell_at_vec(info.get("cell", Vector2i(-1, -1))) if sec != null else null
		var depleted: bool = cell == null or cell.resource.find("wood") < 0 or cell.amount <= 0.0
		if depleted == bool(info.get("stump", false)):
			continue
		var old_g: Node3D = _live_node(info.get("group"))
		if old_g != null:
			old_g.queue_free()
		# ВАЖНО: _res_groups[key] раньше продолжал ссылаться на freed-группу —
		# именно это давало 28594× "Trying to cast a freed object" в _sync_structures.
		_res_groups.erase(key)
		if depleted:
			var st: Node3D = Node3D.new()
			st.add_child(ColonyArt.build_stump())
			var w0: Vector3 = info.get("w") as Vector3
			st.position = Vector3(w0.x, float(info.get("top_y", 0.0)), w0.z)
			_terrain_root.add_child(st)
			info["group"] = st
			info["stump"] = true
			_res_groups[key] = st
		else:
			info["stump"] = false
			info["group"] = null
			if cell != null:
				_add_resource(cell, info.get("w") as Vector3, float(info.get("top_y", 0.0)), float(info.get("v", 0.5)), key)
	for key2: String in _berry_vis.keys():
		var binfo: Dictionary = _berry_vis[key2] as Dictionary
		var bsec: Sector = world.get_sector(int(binfo.get("sid", -1)))
		var bcell: SectorCell = bsec.cell_at_vec(binfo.get("cell", Vector2i(-1, -1))) if bsec != null else null
		var bg: Node3D = _live_node(binfo.get("group"))
		if bcell == null:
			if bg != null:
				bg.visible = false
			continue
		if bg != null:
			bg.visible = true
		_apply_berry_ratio(binfo, bcell)
	# Ресурсы на клетках footprint зданий всегда скрыты (в т.ч. после tree↔stump
	# или обновления ягод): платформа/модель занимают весь контур.
	for wk: String in _wood_vis.keys():
		var wg: Node3D = _live_node((_wood_vis[wk] as Dictionary).get("group"))
		if wg != null:
			# Лес/пни остаются тёмными силуэтами под туманом (не ресурс-подсказка).
			wg.visible = not _building_cells.has(wk)
	for bk: String in _berry_vis.keys():
		var bg2: Node3D = _live_node((_berry_vis[bk] as Dictionary).get("group"))
		if bg2 != null:
			bg2.visible = not _building_cells.has(bk) and _fog_allows_resource(bk)


## Нора: low-poly холмик с тёмным входом; вход повёрнут к камере.
func _add_den(sec: Sector, den: Dictionary, shift: Vector3) -> void:
	var cell: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
	if cell.x < 0 or cell.y < 0 or cell.x >= sec.width or cell.y >= sec.height:
		return
	var c: SectorCell = sec.cell_at_vec(cell)
	if c == null:
		return
	var wp: Vector3 = _world_of(float(cell.x), float(cell.y)) - _mid + shift
	var ty: float = _column_h(sec, cell.x, cell.y, _built_data) * STEP
	var g: Node3D = ColonyArt.build_den()
	g.position = Vector3(wp.x, ty + PlanetTiles.CAP_TOP_OFFSET, wp.z)
	g.rotation.y = _az
	_terrain_root.add_child(g)
	_den_nodes["%d:%d:%d" % [sec.id, cell.x, cell.y]] = g


## Зайцы: sync по world.animals (id/cell/sector/hp/state), плавное перемещение
## между клетками + подпрыгивание; узлы переиспользуются по id, лишние удаляются.
func _sync_wildlife(world: WorldState, sid: int, delta: float) -> void:
	var t: float = float(Time.get_ticks_msec()) * 0.001
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	var seen: Dictionary = {}
	# Зайцы — только текущий сектор (соседние острова без мелкой фауны: FPS 19x19).
	var sids: Array[int] = [sid]
	for vsid: int in sids:
		var vs: Sector = world.get_sector(vsid)
		if vs == null:
			continue
		var shift: Vector3 = _sector_shift(world, vsid)
		for av: Variant in world.animals_in_sector(vsid):
			var a: Dictionary = av as Dictionary
			var aid: int = int(a.get("id", 0))
			if aid <= 0 or float(a.get("hp", 1.0)) <= 0.0 or String(a.get("species", "hare")) != "hare":
				continue
			var acell: Vector2i = a.get("cell", Vector2i(-1, -1)) as Vector2i
			var wp: Vector3 = _world_of(float(acell.x), float(acell.y)) - _mid + shift
			var ty: float = _column_h(vs, acell.x, acell.y, _built_data) * STEP
			seen[aid] = true
			var node: Node3D = _live_node(_animal_nodes.get(aid))
			if node == null:
				node = ColonyArt.build_hare()
				_animal_root.add_child(node)
				_animal_nodes[aid] = node
				_animal_disp[aid] = Vector2(wp.x, wp.z)
			var curp: Vector2 = _animal_disp.get(aid, Vector2(wp.x, wp.z)) as Vector2
			curp = curp.lerp(Vector2(wp.x, wp.z), clampf(delta * 6.0, 0.0, 1.0))
			_animal_disp[aid] = curp
			var fleeing: bool = String(a.get("state", "idle")) == "flee"
			var hop: float = absf(sin(t * (6.0 if fleeing else 3.3) + float(aid) * 1.7))
			node.position = Vector3(curp.x, ty + PlanetTiles.CAP_TOP_OFFSET + 0.015 + hop * (0.10 if fleeing else 0.055), curp.y)
			node.rotation = Vector3(-0.10 * hop, _az + 0.35 + float(aid) * 0.7, 0.0)
			node.scale = Vector3(1.12, 1.12, 1.12)
			node.set_meta("fog_sid", vsid)
			node.set_meta("fog_cell", acell)
			# Зайцы — только на видимых клетках (в памяти/неразведанном скрыты).
			node.visible = _fog_cell_now_visible(vsid, acell)
	var dead: Array = []
	for id: Variant in _animal_nodes.keys():
		if not seen.has(id):
			dead.append(id)
	for id2: int in dead:
		var n: Node3D = _live_node(_animal_nodes.get(id2))
		if n != null:
			n.queue_free()
		_animal_nodes.erase(id2)
		_animal_disp.erase(id2)


## Кэш материала ресурса: один StandardMaterial3D на ключ (а не на каждый гекс).
func _res_mat(key: String, color: Color, roughness: float = 0.95, metallic: float = 0.0) -> StandardMaterial3D:
	if _res_mats.has(key):
		return _res_mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	_res_mats[key] = m
	return m

## Кэш меша ресурса (строится один раз).
func _res_tree_trunk() -> Mesh:
	if _res_meshes.has("tree_trunk"):
		return _res_meshes["tree_trunk"] as Mesh
	var tm: CylinderMesh = CylinderMesh.new()
	tm.top_radius = 0.045
	tm.bottom_radius = 0.08
	tm.height = 0.34
	tm.radial_segments = 6
	tm.rings = 1
	_res_meshes["tree_trunk"] = tm
	return tm

func _res_tree_cone(tier: int) -> Mesh:
	var key: String = "tree_cone_%d" % tier
	if _res_meshes.has(key):
		return _res_meshes[key] as Mesh
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.002
	cm.radial_segments = 7
	cm.rings = 1
	match tier:
		0:
			cm.bottom_radius = 0.37
			cm.height = 0.56
		1:
			cm.bottom_radius = 0.29
			cm.height = 0.50
		_:
			cm.bottom_radius = 0.20
			cm.height = 0.42
	_res_meshes[key] = cm
	return cm

func _res_rock_mesh() -> Mesh:
	if _res_meshes.has("rock"):
		return _res_meshes["rock"] as Mesh
	var rm: SphereMesh = SphereMesh.new()
	# Этап В2: компактный скальный выход (радиус ~0.25 тайла, нормальная высота).
	rm.radius = 0.25
	rm.height = 0.46
	rm.radial_segments = 8
	rm.rings = 5
	_res_meshes["rock"] = rm
	return rm

func _res_snow_mesh() -> Mesh:
	if _res_meshes.has("snow"):
		return _res_meshes["snow"] as Mesh
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.2
	sm.radial_segments = 8
	sm.rings = 4
	_res_meshes["snow"] = sm
	return sm

func _res_gold_mesh() -> Mesh:
	if _res_meshes.has("gold"):
		return _res_meshes["gold"] as Mesh
	var nm: SphereMesh = SphereMesh.new()
	nm.radius = 0.14
	nm.height = 0.22
	nm.radial_segments = 8
	nm.rings = 4
	_res_meshes["gold"] = nm
	return nm

## Рудный гекс: порода + цветные кристаллы/вкрапления + подпись над жилой.
## Материалы и меши кристаллов кэшируются по типу ресурса; на клетку —
## 1–2 камня, 4–6 кристаллов и один Label3D. Визуал только отображения.
func _add_ore_cluster(g: Node3D, kind: String, c: SectorCell, v: float, cell_key: String = "") -> void:
	var look: Dictionary = RESOURCE_LOOKS.get(kind, RESOURCE_LOOKS["iron"]) as Dictionary
	var rock_col: Color = look["rock"] as Color
	# Компактный кластер: все объекты детерминированно разнесены вокруг центра
	# и укладываются в радиус ~0.45 (апофема гекса 0.866) — даже соседние рудные
	# гексы не перекрывают друг друга и не выходят за свой контур.
	var rock := MeshInstance3D.new()
	rock.mesh = _res_rock_mesh()
	rock.material_override = _res_mat("ore_rock|" + kind, rock_col, 0.96)
	rock.position = Vector3(0.02, 0.15, -0.02)
	rock.rotation.y = v * TAU
	rock.scale = Vector3(0.94 + 0.08 * _h2(int(round(v * 977.0)), 3), 0.88 + 0.1 * v, 0.92 + 0.08 * _h2(7, int(round(v * 613.0))))
	g.add_child(rock)
	# второй камень поменьше — сбоку, но внутри контура
	var rock2 := MeshInstance3D.new()
	rock2.mesh = _res_rock_mesh()
	rock2.material_override = rock.material_override
	rock2.position = Vector3(-0.14 + 0.04 * v, 0.075, 0.11 - 0.06 * v)
	rock2.rotation.y = v * 7.0
	rock2.scale = Vector3(0.5, 0.44 + 0.06 * v, 0.52)
	g.add_child(rock2)
	# компактные кристаллы/вкрапления по кольцу вокруг камня (4–5 шт.)
	var n_gems: int = int(look.get("gems", 4))
	var tall: float = float(look.get("tall", 1.0))
	var rough: float = float(look.get("rough", 0.42))
	var metal: float = float(look.get("metal", 0.35))
	var gem_col: Color = look["gem"] as Color
	var gem_hi: Color = look["gem_hi"] as Color
	for i: int in range(n_gems):
		var ang: float = TAU * float(i) / float(maxi(n_gems, 1)) + (v - 0.5) * 1.6
		var rad: float = 0.13 + 0.13 * _h2(i * 37 + 11, int(round(v * 100.0)) + 5)
		var geo_i: int = i % 3
		var gem := MeshInstance3D.new()
		gem.mesh = _res_gem_mesh(geo_i == 0, geo_i == 1)
		gem.material_override = _res_mat("ore_gem|%s|%d" % [kind, i % 2], gem_col if i % 2 == 0 else gem_hi, rough, metal)
		var sc: float = 0.62 + 0.3 * _h2(i * 53 + 7, int(round(v * 100.0)) + 3)
		gem.scale = Vector3(sc, sc * tall * (0.85 + 0.28 * _h2(i * 17 + 2, 9)), sc)
		gem.position = Vector3(cos(ang) * rad, 0.22 + 0.05 * _h2(i + 4, 17), sin(ang) * rad)
		gem.rotation = Vector3((_h2(i + 23, 5) - 0.5) * 0.36, ang + v * 2.1, (_h2(i + 31, 11) - 0.5) * 0.36)
		g.add_child(gem)
	# Этап В: мелкие белые Label3D-надписи на земле убраны (они дублировали
	# подписи и мешали читать ландшафт). Названия жил теперь рисует 2D-оверлей
	# (HudWorldOverlay._draw_resource_tags) и скрывает их при отдалении камеры.


## Динамически вписать строку в безопасную ширину гекса: измеряем её шрифтом
## Label3D (font.get_string_size) и, если ширина в мире > RES_LABEL_MAX_W,
## пропорционально уменьшаем pixel_size (высота/обводка масштабируются вместе).
## Так «Железо»/«Металл»/«Уголь» гарантированно не выходят за край плитки.
func _fit_resource_label_width(lbl: Label3D) -> void:
	if lbl == null:
		return
	lbl.pixel_size = RES_LABEL_PIXEL
	var f: Font = lbl.font
	if f == null:
		f = ThemeDB.fallback_font
	if f == null:
		return
	var px: Vector2 = f.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, lbl.font_size)
	var w_world: float = px.x * lbl.pixel_size
	if w_world > RES_LABEL_MAX_W and w_world > 0.001:
		lbl.pixel_size *= RES_LABEL_MAX_W / w_world


## Плоская надпись на плитке: локальная плоскость XY → горизонтальная XZ
## (поворот X на -90°), затем доворот вокруг Y на азимут камеры, чтобы строка
## шла слева направо на экране; сдвиг к переднему (ближнему к камере) краю.
## Не зеркалится: +X текста → screen-right, +Y текста → screen-up по земле.
func _orient_resource_label(lbl: Label3D) -> void:
	if lbl == null or not is_instance_valid(lbl):
		return
	lbl.rotation = Vector3(-PI * 0.5, _az, 0.0)
	lbl.position = Vector3(sin(_az) * RES_LABEL_FRONT_OFFSET, 0.055, cos(_az) * RES_LABEL_FRONT_OFFSET)


func _orient_resource_labels() -> void:
	for lbl: Label3D in _resource_labels:
		_orient_resource_label(lbl)


## Актуальная видимость надписей: настройка + не занята ли клетка рудником
## (occupant_kind == "building"/"unit") + не истощён ли ресурс. Вызывается из
## _sync_structures (каждый кадр, но это лишь 40–50 Label3D) и из сеттера.
## ---------------------------------------------------------------- v17: 3D-туман войны
## Публичный API для HUD/тестов/harness.
func set_fog_visible(flag: bool) -> void:
	_fog_enabled = flag
	_fog_key = ""
	_fog_dirty = true
	_fog_last_ms = 0


## Принудительно пересчитать туман (после ручного update_visibility/телепорта в harness).
func refresh_fog() -> void:
	_fog_key = ""
	_fog_last_ms = 0


func get_fog_summary() -> Dictionary:
	var out: Dictionary = _fog_summary.duplicate()
	out["enabled"] = _fog_enabled
	out["fog_mesh"] = _fog_mesh != null and _fog_mesh.visible
	out["fog_surface"] = _fog_mesh.mesh != null if _fog_mesh != null else false
	out["wisps"] = _fog_wisps
	out["sector_id"] = _built_sid
	return out


func get_fog_state(cell: Vector2i) -> int:
	return int(_fog_states.get("%d:%d:%d" % [_built_sid, cell.x, cell.y], 2))


func _fog_allows_resource(key: String) -> bool:
	if not _fog_enabled:
		return true
	return int(_fog_states.get(key, 2)) == 2


func _fog_cell_now_visible(p_sid: int, cell: Vector2i) -> bool:
	if not _fog_enabled:
		return true
	return int(_fog_states.get("%d:%d:%d" % [p_sid, cell.x, cell.y], 2)) == 2


## Пересчитать видимость текущего сектора и соседей (клеточно), собрать один
## ArrayMesh-туман (плотный для неразведанных, полупрозрачный для памяти).
## Дёшево: не чаще ~20 Гц и только при изменении сигнатуры видимости.
func _sync_fog(world: WorldState, sid: int) -> void:
	if _fog_mesh == null or world == null or _pick_sector == null:
		return
	var now: int = Time.get_ticks_msec()
	# Скан видимости — не чаще ~8 Гц: при 1355 клетках чаще дорого, а задержка
	# 0.12 c визуально незаметна. Меш пересобирается только при смене сигнатуры.
	if _fog_key != "" and now - _fog_last_ms < 120:
		return
	_fog_last_ms = now
	var sec: Sector = world.get_sector(sid)
	if sec == null:
		return
	var lp: int = 1
	# Свои юниты/колонии/здания видны всегда (страховка поверх API видимости).
	var own: Dictionary = {}
	var cids: Array = world.colonies.keys()
	for cid: Variant in cids:
		var col: Colony = world.colonies[cid] as Colony
		if col == null or col.owner != lp:
			continue
		own["%d:%d:%d" % [col.sector_id, col.cell.x, col.cell.y]] = true
		for b: Building in col.buildings:
			for bc: Vector2i in b.footprint_cells():
				own["%d:%d:%d" % [b.sector_id, bc.x, bc.y]] = true
	var uids: Array = world.units.keys()
	for uid: Variant in uids:
		var u: Unit = world.units[uid] as Unit
		if u == null or u.owner != lp or u.is_dead():
			continue
		own["%d:%d:%d" % [u.sector_id, u.cell.x, u.cell.y]] = true
		if u.is_moving():
			var nc: Vector2i = u.next_cell()
			own["%d:%d:%d" % [u.sector_id, nc.x, nc.y]] = true
	var sectors: Array[int] = [sid]
	for nb: int in sec.neighbors:
		sectors.append(nb)
	var states: Dictionary = {}
	var sig: String = ""
	var vis_cnt: int = 0
	var mem_cnt: int = 0
	var hid_cnt: int = 0
	var total_cur: int = 0
	for vsid: int in sectors:
		var vs: Sector = world.get_sector(vsid)
		if vs == null:
			continue
		for y: int in range(vs.height):
			for x: int in range(vs.width):
				if not _in_island(vs, x, y):
					continue
				var c: SectorCell = vs.cell_at(x, y)
				if c == null:
					continue
				var k: String = "%d:%d:%d" % [vsid, x, y]
				var st: int = 2
				# Прямые поля SectorCell (visible_by/explored_by) — без вызовов
				# is_cell_visible/is_cell_explored на каждую клетку: в разы дешевле.
				if _fog_enabled and not own.has(k):
					if c.visible_by.has(lp):
						st = 2
					elif c.explored_by.has(lp):
						st = 1
					else:
						st = 0
				states[k] = st
				sig += str(st)
				if vsid == sid:
					total_cur += 1
					if st == 2:
						vis_cnt += 1
					elif st == 1:
						mem_cnt += 1
					else:
						hid_cnt += 1
	var new_key: String = "%d|%s|%s" % [sid, str(_fog_enabled), sig]
	if new_key == _fog_key:
		return
	_fog_key = new_key
	_fog_states = states
	_fog_summary = {
		"sector_id": sid, "visible": vis_cnt, "explored": mem_cnt, "hidden": hid_cnt,
		"total": total_cur, "fog_cells": total_cur - vis_cnt,
	}
	_build_fog_mesh(world, states)
	_fog_dirty = true


func _build_fog_mesh(world: WorldState, states: Dictionary) -> void:
	var n_fog: int = 0
	for kk: String in states.keys():
		if int(states[kk]) < 2:
			n_fog += 1
	if n_fog == 0:
		_fog_mesh.mesh = null
		_fog_mesh.visible = false
		_fog_wisp_mesh.mesh = null
		_fog_wisp_mesh.visible = false
		_fog_wisps = 0
		return
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var idx: PackedInt32Array = PackedInt32Array()
	var angs: Array[float] = [PI * 0.5, PI * 5.0 / 6.0, PI * 7.0 / 6.0, PI * 3.0 / 2.0, PI * 11.0 / 6.0, PI / 6.0]
	# Этап В2: мягкая вершинная интерполяция тумана. Клетки делят угловые вершины:
	# alpha в углу = среднее alpha соседних клеток, поэтому граница обзора —
	# плавный градиент, а не резкая гексагональная «ступенька».
	var fog_col: Color = Color(0.070, 0.090, 0.115, 1.0)
	var corner_acc: Dictionary = {}
	var fog_cells: Dictionary = {}
	for kk2: String in states.keys():
		var st: int = int(states[kk2])
		var kp: PackedStringArray = kk2.split(":")
		var vsid: int = int(kp[0])
		var x: int = int(kp[1])
		var y: int = int(kp[2])
		var vs: Sector = world.get_sector(vsid)
		if vs == null:
			continue
		var shift: Vector3 = _sector_shift(world, vsid)
		var wp: Vector3 = _world_of(float(x), float(y)) - _mid + shift
		var top_y: float = _column_h(vs, x, y, _built_data) * STEP
		var py: float = top_y + 0.24
		var a: float = 0.0 if st >= 2 else (0.68 if st == 0 else 0.36)
		var cks: Array[String] = []
		for ai: int in range(6):
			var px: float = wp.x + cos(angs[ai]) * 1.006
			var pz: float = wp.z + sin(angs[ai]) * 1.006
			var ck: String = "%d:%d" % [roundi(px * 1000.0), roundi(pz * 1000.0)]
			cks.append(ck)
			var acc: Array = corner_acc.get(ck, []) as Array
			if acc.is_empty():
				acc = [0.0, 0, 0.0]
				corner_acc[ck] = acc
			acc[0] = float(acc[0]) + a
			acc[1] = int(acc[1]) + 1
			acc[2] = float(acc[2]) + py
		fog_cells[kk2] = {"w": wp, "py": py, "a": a, "cks": cks}
	for kk4: String in fog_cells.keys():
		var fc: Dictionary = fog_cells[kk4] as Dictionary
		var fw: Vector3 = fc["w"] as Vector3
		var fa: float = float(fc["a"])
		var fpy: float = float(fc["py"])
		var fcks: Array = fc["cks"] as Array
		var max_a: float = fa
		for ck2: Variant in fcks:
			var acc2: Array = corner_acc[ck2] as Array
			max_a = maxf(max_a, float(acc2[0]) / float(maxi(1, int(acc2[1]))))
		if max_a <= 0.004:
			continue
		var ci: int = verts.size()
		verts.append(Vector3(fw.x, fpy, fw.z))
		cols.append(Color(fog_col.r, fog_col.g, fog_col.b, fa))
		for ai2: int in range(6):
			var ck3: String = String(fcks[ai2])
			var acc3: Array = corner_acc[ck3] as Array
			var ca: float = float(acc3[0]) / float(maxi(1, int(acc3[1])))
			var cpy: float = float(acc3[2]) / float(maxi(1, int(acc3[1])))
			verts.append(Vector3(fw.x + cos(angs[ai2]) * 1.006, cpy, fw.z + sin(angs[ai2]) * 1.006))
			cols.append(Color(fog_col.r, fog_col.g, fog_col.b, ca))
		for ai3: int in range(6):
			idx.append(ci)
			idx.append(ci + 1 + ai3)
			idx.append(ci + 1 + (ai3 + 1) % 6)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_fog_mesh.mesh = mesh
	_fog_mesh.visible = true
	# ---- мягкие клочья тумана: 2 слоя радиально-затухающих «дымок» (один меш,
	# один draw-call, без пересборки по кадрам). Низкая alpha, холодный серо-синий.
	var wv: PackedVector3Array = PackedVector3Array()
	var wc: PackedColorArray = PackedColorArray()
	var wi: PackedInt32Array = PackedInt32Array()
	var wisp_n: int = 0
	var wseg: int = 7
	var wangs: Array[float] = []
	for qi: int in range(wseg):
		wangs.append(TAU * float(qi) / float(wseg))
	for kk3: String in states.keys():
		var st3: int = int(states[kk3])
		if st3 >= 2:
			continue
		var kp3: PackedStringArray = kk3.split(":")
		var vs3: int = int(kp3[0])
		var x3: int = int(kp3[1])
		var y3: int = int(kp3[2])
		# детерминированный отбор ~1/3 клеток, чтобы дымка не была равномерной
		var hsel: int = (x3 * 7 + y3 * 13 + vs3 * 5) % 4
		if hsel != 0:
			continue
		var vs43: Sector = world.get_sector(vs3)
		if vs43 == null:
			continue
		var shift3: Vector3 = _sector_shift(world, vs3)
		var wp3: Vector3 = _world_of(float(x3), float(y3)) - _mid + shift3
		var ty3: float = _column_h(vs43, x3, y3, _built_data) * STEP
		var h1: float = fposmod(sin(float(x3 * 31 + y3 * 17 + vs3 * 11)) * 43758.5453, 1.0)
		var h2: float = fposmod(sin(float(x3 * 13 + y3 * 29 + vs3 * 7)) * 24634.6345, 1.0)
		var wcx: float = wp3.x + (h1 - 0.5) * 1.6
		var wcz: float = wp3.z + (h2 - 0.5) * 1.6
		var wrad: float = 1.35 + 0.75 * h1
		for layer: int in range(2):
			var wy: float = ty3 + 0.33 + 0.08 * float(layer)
			var wa: float = (0.075 if layer == 0 else 0.045) if st3 == 0 else (0.045 if layer == 0 else 0.028)
			var wcol_center: Color = Color(0.42, 0.48, 0.54, wa)
			var wcol_edge: Color = Color(0.42, 0.48, 0.54, 0.0)
			var cidx: int = wv.size()
			wv.append(Vector3(wcx, wy, wcz))
			wc.append(wcol_center)
			for qj: int in range(wseg):
				var rr: float = wrad * (0.82 + 0.18 * h2)
				wv.append(Vector3(wcx + cos(wangs[qj]) * rr, wy, wcz + sin(wangs[qj]) * rr))
				wc.append(wcol_edge)
			for qj2: int in range(wseg):
				wi.append(cidx)
				wi.append(cidx + 1 + qj2)
				wi.append(cidx + 1 + (qj2 + 1) % wseg)
			wisp_n += 1
	_fog_wisps = wisp_n
	if wisp_n > 0:
		var warrays: Array = []
		warrays.resize(Mesh.ARRAY_MAX)
		warrays[Mesh.ARRAY_VERTEX] = wv
		warrays[Mesh.ARRAY_COLOR] = wc
		warrays[Mesh.ARRAY_INDEX] = wi
		var wmesh: ArrayMesh = ArrayMesh.new()
		wmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warrays)
		_fog_wisp_mesh.mesh = wmesh
		_fog_wisp_mesh.visible = true
	else:
		_fog_wisp_mesh.mesh = null
		_fog_wisp_mesh.visible = false


## Применить видимость к 3D-объектам: на невидимых клетках скрываем ресурсы/лес/
## ягоды/норы/зайцев/вражеские здания/подписи; свои здания/юниты видны всегда.
func _apply_fog_visibility(world: WorldState) -> void:
	for rk: String in _res_groups.keys():
		var rg: Node3D = _live_node(_res_groups.get(rk))
		if rg == null:
			_res_groups.erase(rk)
			continue
		rg.visible = not _building_cells.has(rk) and (_wood_vis.has(rk) or _fog_allows_resource(rk))
	for dk: String in _den_nodes.keys():
		var dn: Node3D = _live_node(_den_nodes.get(dk))
		if dn == null:
			_den_nodes.erase(dk)
			continue
		dn.visible = not _building_cells.has(dk) and _fog_allows_resource(dk)
	for wk: String in _wood_vis.keys():
		var wg: Node3D = _live_node((_wood_vis[wk] as Dictionary).get("group"))
		if wg != null:
			wg.visible = not _building_cells.has(wk)
	for bk: String in _berry_vis.keys():
		var bg: Node3D = _live_node((_berry_vis[bk] as Dictionary).get("group"))
		if bg != null:
			bg.visible = not _building_cells.has(bk) and _fog_allows_resource(bk)
	for aid: Variant in _animal_nodes.keys():
		var an: Node3D = _live_node(_animal_nodes.get(aid))
		if an == null:
			_animal_nodes.erase(aid)
			continue
		var asid: int = int(an.get_meta("fog_sid", _built_sid))
		var acell: Vector2i = an.get_meta("fog_cell", Vector2i(-1, -1)) as Vector2i
		an.visible = _fog_cell_now_visible(asid, acell)
	for ch: Node in _struct_root.get_children():
		if not is_instance_valid(ch):
			continue
		if not ch.has_meta("fog_owner") or not ch.has_meta("model"):
			continue
		var ok: bool = int(ch.get_meta("fog_owner")) == 1
		if not ok:
			ok = _fog_cell_now_visible(int(ch.get_meta("fog_sid", _built_sid)), ch.get_meta("fog_cell", Vector2i(-1, -1)) as Vector2i)
		var chn: Node3D = _live_node(ch)
		if chn != null:
			chn.visible = ok
	_update_progress_labels(world)
	_refresh_resource_labels(world)


## Безопасное получение живого Node3D из Variant: is_instance_valid ДО каста.
## Freed-объекты (queue_free после рубки/перестройки/смены сектора) не должны
## ронять каст `as Node3D` (краш play-v17: _res_groups -> freed group).
func _live_node(v: Variant) -> Node3D:
	if v == null or not is_instance_valid(v):
		return null
	return v as Node3D


func _refresh_resource_labels(world: WorldState = null) -> void:
	for i: int in range(_resource_labels.size() - 1, -1, -1):
		var lv: Variant = _resource_labels[i]
		if not is_instance_valid(lv):
			_resource_labels.remove_at(i)
			continue
		var lbl: Label3D = lv as Label3D
		var vis: bool = resource_labels_visible
		if vis and world != null:
			var key: String = String(lbl.get_meta("res_cell", ""))
			var parts: PackedStringArray = key.split(":")
			if parts.size() == 3:
				var sec: Sector = world.get_sector(int(parts[0]))
				var cell: SectorCell = sec.cell_at(int(parts[1]), int(parts[2])) if sec != null else null
				if cell == null or cell.occupant_kind == "building" or _building_cells.has(key) or cell.resource == "" or cell.amount <= 0.0 or not _fog_cell_now_visible(int(parts[0]), Vector2i(int(parts[1]), int(parts[2]))):
					vis = false
		if lbl.visible != vis:
			lbl.visible = vis


## Тип рудного ресурса для визуала ("iron"/"metal"/"coal") или "" для прочих.
func _resource_kind(rid: String) -> String:
	var r: String = rid.to_lower()
	if r.find("coal") >= 0:
		return "coal"
	if r.find("gold") >= 0:
		return "gold"
	if r.find("metal") >= 0:
		return "metal"
	if r.find("iron") >= 0:
		return "iron"
	return ""


## Кристалл-вкрапление: низкополигональный шип (5 граней) двух-трёх форм.
func _res_gem_mesh(tall: bool, wide: bool = false) -> Mesh:
	var key: String = "gem|%s|%s" % [str(tall), str(wide)]
	if _res_meshes.has(key):
		return _res_meshes[key] as Mesh
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.0
	cm.radial_segments = 5
	cm.rings = 1
	if tall:
		cm.bottom_radius = 0.085
		cm.height = 0.42
	elif wide:
		cm.bottom_radius = 0.13
		cm.height = 0.25
	else:
		cm.bottom_radius = 0.105
		cm.height = 0.30
	_res_meshes[key] = cm
	return cm

# ---------------------------------------------------------------- детали поверхности

## Накопить «садик» на крышке гекса: травинки, цветы, камешки. В конце rebuild
## всё собирается в 3 MultiMesh — сотни клеток и соседние острова дёшевы.
func _queue_ground_details(c: SectorCell, w: Vector3, top_y: float, tv: int) -> void:
	var fam: String = PlanetTiles.terrain_family(c.terrain)
	if fam == "" or fam == "water":
		return
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("ground|%s|%d|%d" % [c.terrain, int(round(w.x * 16.0)), int(round(w.z * 16.0))]))
	var gy: float = top_y + PlanetTiles.CAP_TOP_OFFSET
	var pal: Dictionary = PlanetTiles.PALETTES.get(fam, PlanetTiles.PALETTES["land"]) as Dictionary
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var warm: Color = pal["warm"] as Color
	var base: Color = pal["base"] as Color
	# --- травяные пучки (каждый — несколько отдельных травинок-конусов)
	var tufts: int = 0
	match fam:
		"land":
			tufts = 2 + int(rng.randf() * 2.0)
		"lowland":
			tufts = 3 + int(rng.randf() * 2.0)
		"forest":
			tufts = 2 + int(rng.randf() * 2.0)
		"hills":
			tufts = 2 + int(rng.randf() * 2.0)
		"sand":
			tufts = 1 if rng.randf() < 0.35 else 0
	for _t: int in range(tufts):
		var ang: float = rng.randf() * TAU
		var rad: float = 0.16 + sqrt(rng.randf()) * 0.68
		var cx: float = w.x + cos(ang) * rad
		var cz: float = w.z + sin(ang) * rad
		var blades: int = 3 + int(rng.randf() * 2.99)
		for _b: int in range(blades):
			var col: Color = light.lerp(base, rng.randf() * 0.55).lerp(warm, rng.randf() * 0.35).lerp(dark, rng.randf() * 0.18)
			if fam == "forest":
				col = light.lerp(dark, 0.12 + rng.randf() * 0.4)
			_detail_items["blade"].append({
				"pos": Vector3(cx + (rng.randf() - 0.5) * 0.16, gy - 0.004, cz + (rng.randf() - 0.5) * 0.16),
				"yaw": rng.randf() * TAU,
				"lean": Vector2((rng.randf() - 0.5) * 0.85, (rng.randf() - 0.5) * 0.85),
				"scale": (0.62 + rng.randf() * 0.62) * (0.9 if fam == "hills" else 1.0),
				"color": col,
			})
	# --- цветы
	var fchance: float = 0.0
	match fam:
		"lowland":
			fchance = 0.62
		"land":
			fchance = 0.4
		"forest":
			fchance = 0.1
		"hills":
			fchance = 0.1
	if rng.randf() < fchance:
		var fcnt: int = 1 + int(rng.randf() * 2.0)
		for _f: int in range(fcnt):
			var angf: float = rng.randf() * TAU
			var radf: float = 0.2 + sqrt(rng.randf()) * 0.62
			var colf: Color = Color("f4ecc9")
			var fr: float = rng.randf()
			if fr > 0.55:
				colf = Color("f6d66a") if fr > 0.78 else Color("d8c4ef")
			if fam == "hills":
				colf = Color("f0e2ac") if rng.randf() < 0.6 else Color("efe6d2")
			_detail_items["flower"].append({
				"pos": Vector3(w.x + cos(angf) * radf, gy + 0.062, w.z + sin(angf) * radf),
				"scale": 0.7 + rng.randf() * 0.55,
				"color": colf,
			})
	# --- камешки
	var pchance: float = 0.0
	match fam:
		"hills":
			pchance = 0.85
		"mountain":
			pchance = 0.9
		"land":
			pchance = 0.16
		"lowland":
			pchance = 0.1
		"sand":
			pchance = 0.3
		"forest":
			pchance = 0.22
	if rng.randf() < pchance:
		var pcnt: int = 1 + int(rng.randf() * 2.0)
		for _p: int in range(pcnt):
			var angp: float = rng.randf() * TAU
			var radp: float = 0.22 + sqrt(rng.randf()) * 0.6
			var grey: Color = Color("9a968c").lerp(Color("6f6b63"), rng.randf() * 0.7)
			if fam == "mountain":
				grey = Color("a9adb4").lerp(Color("70747d"), rng.randf() * 0.7)
			elif fam == "hills":
				grey = Color("b7a98c").lerp(Color("7e725d"), rng.randf() * 0.65)
			_detail_items["pebble"].append({
				"pos": Vector3(w.x + cos(angp) * radp, gy + 0.03, w.z + sin(angp) * radp),
				"yaw": rng.randf() * TAU,
				"scale": 0.55 + rng.randf() * 0.9,
				"color": grey,
			})

func _build_ground_details() -> void:
	for kind: String in ["blade", "flower", "pebble"]:
		var items: Array = _detail_items.get(kind, []) as Array
		if items.is_empty():
			continue
		var mesh: Mesh = PlanetTiles.detail_mesh(kind)
		var mat: StandardMaterial3D = PlanetTiles.detail_material(kind)
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = items.size()
		for i: int in range(items.size()):
			var it: Dictionary = items[i] as Dictionary
			var pos: Vector3 = it["pos"] as Vector3
			var sc: float = float(it.get("scale", 1.0))
			var basis: Basis
			if kind == "blade":
				var lean: Vector2 = it.get("lean", Vector2.ZERO) as Vector2
				var rot: Basis = Basis.from_euler(Vector3(lean.x, float(it.get("yaw", 0.0)), lean.y))
				basis = rot.scaled(Vector3(1.0, sc, 1.0))
				pos += rot * Vector3(0.0, 0.08 * sc, 0.0)
			elif kind == "flower":
				basis = Basis.IDENTITY.scaled(Vector3(sc, sc, sc))
			else:
				basis = Basis(Vector3.UP, float(it.get("yaw", 0.0))).scaled(Vector3(sc * 1.25, sc * 0.75, sc * 1.05))
			mm.set_instance_transform(i, Transform3D(basis, pos))
			mm.set_instance_color(i, it["color"] as Color)
		var inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
		inst.name = "GroundDetails_" + kind
		inst.multimesh = mm
		inst.material_override = mat
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_terrain_root.add_child(inst)
		_detail_nodes.append(inst)


## LOD мелкой травы: при zoom > 11.5 (обычный/дальний вид 19x19) миллионы
## травинок не рисуем — остаются текстура плитки, деревья, тени. Вблизи — видны.
func _update_detail_lod() -> void:
	var show_small: bool = _zoom <= 11.5 and not _low_quality
	for n: Node3D in _detail_nodes:
		if n != null and is_instance_valid(n):
			n.visible = show_small

func _place_camera() -> void:
	var d: float = 60.0
	var elev: float = _elev
	var az: float = _az
	_cam.size = _zoom
	_cam.position = Vector3(sin(az), 0.0, cos(az)) * (cos(elev) * d) + Vector3(0.0, sin(elev) * d, 0.0)
	_cam.look_at(Vector3(0.0, 0.6, 0.0))
	_update_detail_lod()
	# Плоские надписи рудных плиток всегда лежат в плоскости гекса и читаются
	# слева направо относительно текущего азимута камеры (см. _orient_resource_label).
	_orient_resource_labels()

## Поворот камеры вокруг острова (стрелки влево/вправо).
func rotate_yaw(delta_rad: float) -> void:
	_az = wrapf(_az + delta_rad, 0.0, TAU)
	if _cam != null:
		_place_camera()

## СКМ-орбита: dyaw — поворот вокруг острова, delev — изменение наклона камеры.
## Вызывается из GameCameraInput (плавно, мелкими шагами); пределы наклона
## не дают камере уйти под землю или в «вид сверху». pick_cell/кольца не ломаются:
## камера остаётся ортографической и смотрит в ту же точку, far=120 не меняется.
func orbit_by(dyaw: float, delev: float) -> void:
	_az = wrapf(_az + dyaw, 0.0, TAU)
	_elev = clampf(_elev + delev, CAM_ELEV_MIN, CAM_ELEV_MAX)
	if _cam != null:
		_place_camera()


func zoom_step(zoom_in: bool) -> void:
	# 19x19/271 гекс: дальний обзор до 32 (весь остров в кадре), приближение до 4.
	_zoom = clampf(_zoom * (0.88 if zoom_in else 1.14), 4.0, 32.0)
	if _cam != null:
		_cam.size = _zoom
	_update_detail_lod()

func _sync_structures(world: WorldState, sid: int) -> void:
	var visible_sectors: Array[int] = [sid]
	var cur_sec: Sector = world.get_sector(sid)
	if cur_sec != null:
		for nb_id: int in cur_sec.neighbors:
			visible_sectors.append(nb_id)
	var n_colonies: int = 0
	var n_buildings: int = 0
	var n_exhausted: int = 0
	# Карта клеток зданий для визуального сдвига колонистов (вход в рудник/ратушу).
	# Пересобираем каждый вызов: это дёшево и не зависит от сигнатуры перестройки.
	_building_cells.clear()
	_footprint_info.clear()
	var sig_parts: PackedStringArray = PackedStringArray()
	for cid: int in world.colonies:
		var col0: Colony = world.colonies[cid] as Colony
		if col0 != null and visible_sectors.has(col0.sector_id):
			n_colonies += 1
			n_buildings += col0.buildings.size()
			for eb: Building in col0.buildings:
				if eb != null and eb.exhausted:
					n_exhausted += 1
			for eb2: Building in col0.buildings:
				if eb2 == null:
					continue
				var fc2: Array[Vector2i] = eb2.footprint_cells()
				if fc2.is_empty():
					fc2.append(eb2.cell)
				var fsize2: int = maxi(1, maxi(int(eb2.get("footprint")), fc2.size()))
				sig_parts.append("%d/%s/%s/%d/%s" % [eb2.id, eb2.type_id, str(eb2.complete), fsize2, str(fc2)])
				for fk: Vector2i in fc2:
					var fkey: String = "%d:%d:%d" % [eb2.sector_id, fk.x, fk.y]
					_building_cells[fkey] = eb2.type_id
					_footprint_info[fkey] = {"anchor": eb2.cell, "size": fsize2, "type": eb2.type_id}
				if eb2.sector_id == col0.sector_id and not _building_cells.has("%d:%d:%d" % [eb2.sector_id, eb2.cell.x, eb2.cell.y]):
					_building_cells["%d:%d:%d" % [eb2.sector_id, eb2.cell.x, eb2.cell.y]] = eb2.type_id
			var ckey: String = "%d:%d:%d" % [col0.sector_id, col0.cell.x, col0.cell.y]
			if not _building_cells.has(ckey):
				_building_cells[ckey] = "__colony"
	# Ресурсы/ягоды/норы на ВСЕХ клетках footprint скрываем (платформа/модель
	# занимают весь контур; ничего не торчит сквозь основание).
	for rk: String in _res_groups.keys():
		var rg: Node3D = _live_node(_res_groups.get(rk))
		if rg == null:
			_res_groups.erase(rk)
			continue
		var show_r: bool = not _building_cells.has(rk) and (_wood_vis.has(rk) or _fog_allows_resource(rk))
		if rg.visible != show_r:
			rg.visible = show_r
	for dk: String in _den_nodes.keys():
		var dn: Node3D = _live_node(_den_nodes.get(dk))
		if dn == null:
			_den_nodes.erase(dk)
			continue
		var show_d: bool = not _building_cells.has(dk) and _fog_allows_resource(dk)
		if dn.visible != show_d:
			dn.visible = show_d
	# Надписи руд исчезают, когда на гексе стоит здание (в т.ч. рудник) или
	# ресурс истощён; при снятии/восстановлении — возвращаются.
	_refresh_resource_labels(world)
	var sig := Vector3i(n_colonies, n_buildings, n_exhausted)
	var sig_extra: String = "|".join(sig_parts)
	if sig == _struct_sig and sig_extra == _struct_sig_extra:
		_update_progress_labels(world)
		return
	_struct_sig = sig
	_struct_sig_extra = sig_extra
	_progress_labels.clear()
	_struct_rotors.clear()
	_struct_smoke.clear()
	for c: Node in _struct_root.get_children():
		c.queue_free()
	for cid2: int in world.colonies:
		var col: Colony = world.colonies[cid2] as Colony
		if col == null or not visible_sectors.has(col.sector_id):
			continue
		var cs: Sector = world.get_sector(col.sector_id)
		for b: Building in col.buildings:
			if b == null or b.sector_id != col.sector_id:
				continue
			var cells: Array[Vector2i] = b.footprint_cells()
			if cells.is_empty():
				cells.append(b.cell)
			var wrap: Node3D = _compose_footprint_building(world, cs, b.sector_id, b.type_id, cells, b.cell, b.complete, b.exhausted, false)
			_struct_root.add_child(wrap)
			var b_owner: int = col.owner
			wrap.set_meta("fog_owner", b_owner)
			wrap.set_meta("fog_sid", b.sector_id)
			wrap.set_meta("fog_cell", b.cell)
			wrap.visible = b_owner == 1 or _fog_cell_now_visible(b.sector_id, b.cell)
			var bm: Node3D = wrap.get_meta("model", null) as Node3D
			if bm != null:
				_collect_struct_fx(bm)
			# Этап R + P2-4: подписи прогресса крупнее (~1.8x), выше крыш и флагов,
			# с плотной тёмной обводкой, чтобы не сливаться с моделью.
			var cw: Vector3 = wrap.get_meta("center_world", Vector3.ZERO) as Vector3
			var base_y: float = float(wrap.get_meta("base_y", cw.y))
			var scf: float = float(wrap.get_meta("model_scale", 1.0))
			var lbl: Label3D = Label3D.new()
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.no_depth_test = true
			lbl.font_size = 56
			lbl.pixel_size = 0.0059
			lbl.outline_size = 16
			lbl.outline_modulate = Color("0c1620")
			lbl.modulate = Color("ffe28a")
			lbl.render_priority = 8
			lbl.position = Vector3(cw.x, base_y + ColonyArt.label_lift(b.type_id) * scf, cw.z)
			lbl.set_meta("fog_owner", b_owner)
			lbl.set_meta("fog_sid", b.sector_id)
			lbl.set_meta("fog_cell", b.cell)
			_struct_root.add_child(lbl)
			_progress_labels[b.id] = lbl
	_update_progress_labels(world)


## Масштаб модели по числу клеток footprint (1→1.0 … 6→1.72).
func _footprint_scale(size: int) -> float:
	match clampi(size, 1, 6):
		2: return 1.18
		3: return 1.32
		4: return 1.45
		5: return 1.56
		6: return 1.72
	return 1.0


func _is_wood_footprint(type_id: String) -> bool:
	for k: String in ["farm", "sawmill", "tailor", "cookhouse", "tavern", "warehouse", "hunter"]:
		if type_id.find(k) >= 0:
			return true
	return false


## Материал основания footprint: каменная/деревянная площадка с лёгким
## шахматным оттенком по клеткам; верх использует вершинные цвета column_mesh.
func _footprint_material(kind: String, top: bool, variant: int = 0) -> StandardMaterial3D:
	var key: String = "fp|%s|%s|%d" % [kind, "top" if top else "side", variant if top else 0]
	if _footprint_mats.has(key):
		return _footprint_mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	if kind == "wood":
		m.albedo_color = Color("6e5738") if variant == 0 else Color("614b30")
		if not top:
			m.albedo_color = Color("3d2e20")
		m.roughness = 0.9
	else:
		m.albedo_color = Color("7b7663") if variant == 0 else Color("6d6958")
		if not top:
			m.albedo_color = Color("494d4f")
		m.roughness = 0.94
	m.metallic = 0.0
	if top:
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	_footprint_mats[key] = m
	return m


## Собрать визуал здания на footprint: 
##  - для footprint>1: площадка из настоящих hex-колонн PlanetTiles по ВСЕМ клеткам
##    на единой высоте (max верх + 0.045) — без дыр, с бортиком-скосами; под
##    низкими клетками — каменный/деревянный цоколь до рельефа;
##  - модель по центроиду клеток, масштабирована по размеру footprint (1→1.0 … 6→1.72);
##  - для footprint=1 — как раньше (модель на клетке, без площадки).
## ghost=true — обёртка ставится в позицию для _build_ghost (y = base+0.035),
## дети смещены относительно неё (тесты ждут _build_ghost.position у клетки).
func _compose_footprint_building(world: WorldState, cs: Sector, sid: int, type_id: String, cells: Array[Vector2i], anchor_cell: Vector2i, complete: bool, exhausted: bool, ghost: bool) -> Node3D:
	var wrap: Node3D = Node3D.new()
	wrap.name = "BuildingRoot"
	var shift: Vector3 = _sector_shift(world, sid)
	var pts: Array[Vector3] = []
	var tops: Array[float] = []
	var sum: Vector3 = Vector3.ZERO
	for cc: Vector2i in cells:
		var cp: Vector3 = _world_of(float(cc.x), float(cc.y)) - _mid + shift
		var ty: float = 0.0
		if cs != null and cc.x >= 0 and cc.y >= 0 and cc.x < cs.width and cc.y < cs.height:
			ty = _column_h(cs, cc.x, cc.y, _built_data) * STEP
		pts.append(cp)
		tops.append(ty)
		sum += cp
	var n: int = maxi(pts.size(), 1)
	var centroid: Vector3 = Vector3(sum.x / float(n), 0.0, sum.z / float(n))
	var max_top: float = 0.0
	var min_top: float = 1e9
	for ty2: float in tops:
		max_top = maxf(max_top, ty2)
		min_top = minf(min_top, ty2)
	var size: int = maxi(cells.size(), 1)
	var scf: float = _footprint_scale(size)
	var plat_top: float = max_top + 0.045
	var base_y: float = plat_top if size > 1 else max_top
	var anchor_world: Vector3 = Vector3(centroid.x, (base_y + 0.035) if ghost else 0.0, centroid.z)
	wrap.position = anchor_world
	if size > 1:
		var kind: String = "wood" if _is_wood_footprint(type_id) else "stone"
		var top_mesh_y: float = plat_top - PlanetTiles.CAP_TOP_OFFSET
		for i: int in range(pts.size()):
			var cp2: Vector3 = pts[i]
			var tile_top: float = tops[i]
			var bot: float = minf(tile_top - 0.05, top_mesh_y - 0.06)
			var pm := MeshInstance3D.new()
			pm.mesh = PlanetTiles.column_mesh(top_mesh_y, bot)
			var vvar: int = (abs(int(cells[i].x) + int(cells[i].y)) + i) % 2
			pm.set_surface_override_material(0, _footprint_material(kind, true, vvar))
			pm.set_surface_override_material(1, _footprint_material(kind, false, 0))
			pm.position = Vector3(cp2.x - anchor_world.x, 0.0, cp2.z - anchor_world.z)
			wrap.add_child(pm)
		# низкие декоративные столбики-ограничители по углам двора (2 шт.) — читается
		# как обжитой двор, а не «висящая» плита. Не перекрывают модель.
		var edge_a: Vector3 = pts[0] + Vector3(-0.62, 0.0, 0.42)
		for pi: int in range(mini(2, pts.size())):
			var bp: Vector3 = pts[(pi + 1) % pts.size()]
			var post_p: Vector3 = Vector3((pts[0].x + bp.x) * 0.5, 0.0, (pts[0].z + bp.z) * 0.5)
			var post := MeshInstance3D.new()
			post.mesh = _res_post_mesh()
			post.material_override = _footprint_material(kind, false, 0)
			post.position = Vector3(post_p.x - anchor_world.x, plat_top - anchor_world.y, post_p.z - anchor_world.z)
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			wrap.add_child(post)
	var bm: Node3D = _make_building_mesh(type_id, complete)
	bm.scale = Vector3.ONE * scf
	bm.position = Vector3(0.0, base_y - anchor_world.y + 0.004, 0.0)
	wrap.add_child(bm)
	if exhausted:
		_tint_exhausted(bm)
	wrap.set_meta("model", bm)
	wrap.set_meta("model_scale", scf)
	wrap.set_meta("base_y", base_y)
	wrap.set_meta("center_world", Vector3(centroid.x, base_y, centroid.z))
	wrap.set_meta("footprint_cells", cells)
	return wrap


func _res_post_mesh() -> Mesh:
	if _res_meshes.has("fp_post"):
		return _res_meshes["fp_post"] as Mesh
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.045
	cm.height = 0.20
	cm.radial_segments = 6
	cm.rings = 1
	_res_meshes["fp_post"] = cm
	return cm


## Собрать ссылки на анимируемые части только что созданного здания.
func _collect_struct_fx(bm: Node3D) -> void:
	var mill: Node3D = bm.get_node_or_null("RotorMount/Rotor") as Node3D
	if mill != null:
		_struct_rotors.append(mill)
	var sheave: Node3D = bm.get_node_or_null("SheaveMount/Rotor") as Node3D
	if sheave != null:
		_struct_rotors.append(sheave)
	for i: int in range(1, 4):
		var s: Node3D = bm.get_node_or_null("Smoke%d" % i) as Node3D
		if s != null:
			_struct_smoke.append({"node": s, "x": s.position.x, "y": s.position.y, "phase": float(i) * 1.6})


## Лёгкая визуальная анимация зданий: ветряк и шкив копра крутятся, дым покачивается.
## Никакой физики и изменений мира — только transform мешей.
func _animate_structures() -> void:
	if _struct_rotors.is_empty() and _struct_smoke.is_empty():
		return
	var t: float = float(Time.get_ticks_msec()) * 0.001
	for r: Node3D in _struct_rotors:
		if is_instance_valid(r):
			r.rotation.z = t * 0.72
	for s: Dictionary in _struct_smoke:
		var n: Node3D = s.get("node") as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var ph: float = float(s.get("phase", 0.0))
		n.position.y = float(s.get("y", 0.0)) + sin(t * 1.25 + ph) * 0.022
		n.position.x = float(s.get("x", 0.0)) + sin(t * 0.85 + ph * 0.7) * 0.018


## Этап R: текст и видимость шкал 1–100% над зданиями.
func _update_progress_labels(world: WorldState) -> void:
	if not show_progress_labels:
		for key0: Variant in _progress_labels.keys():
			var lv0: Variant = _progress_labels.get(key0)
			if not is_instance_valid(lv0):
				_progress_labels.erase(key0)
				continue
			var lbl0: Label3D = lv0 as Label3D
			if lbl0 != null:
				lbl0.visible = false
		return
	for key: Variant in _progress_labels.keys():
		var lblv: Variant = _progress_labels.get(key)
		if not is_instance_valid(lblv):
			_progress_labels.erase(key)
			continue
		var lbl: Label3D = lblv as Label3D
		var b: Building = world.get_building(int(key))
		if b == null:
			lbl.visible = false
			continue
		if int(lbl.get_meta("fog_owner", 1)) != 1 and not _fog_cell_now_visible(int(lbl.get_meta("fog_sid", _built_sid)), lbl.get_meta("fog_cell", Vector2i(-1, -1)) as Vector2i):
			lbl.visible = false
			continue
		if not b.complete:
			var pct_c: int = clampi(int(round(b.work_done / maxf(b.work_required, 0.001) * 100.0)), 1, 100)
			lbl.visible = true
			lbl.text = "Стройка %d%%" % pct_c
			lbl.modulate = Color("9fe3ff")
		elif b.exhausted:
			lbl.visible = true
			lbl.text = "Истощён"
			lbl.modulate = Color("b8a898")
		elif b.type_id == "mine":
			var pct_m: int = clampi(int(round(clampf(b.recipe_progress, 0.0, 0.999) * 100.0)), 1, 100)
			lbl.visible = true
			lbl.text = "Руда %d%%" % pct_m
			lbl.modulate = Color("ffd36b")
		else:
			var recipe: Dictionary = _built_data.recipe_entry(b.recipe_id) if _built_data != null else {}
			if b.complete and not recipe.is_empty() and b.recipe_progress > 0.0:
				var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
				var pct_p: int = clampi(int(round(b.recipe_progress / need * 100.0)), 1, 100)
				lbl.visible = true
				lbl.text = "%d%%" % pct_p
				lbl.modulate = Color("b8f59a")
			else:
				lbl.visible = false


## Этап F: смещение локального мира соседнего сектора относительно текущего вида.
func _sector_shift(world: WorldState, target_sid: int) -> Vector3:
	if target_sid == _built_sid or world == null:
		return Vector3.ZERO
	var a: Sector = world.get_sector(_built_sid)
	var b: Sector = world.get_sector(target_sid)
	if a == null or b == null:
		return Vector3.ZERO
	var o: Vector2 = HexGrid.to_pixel((b.hex_pos - a.hex_pos) * WorldCoords.SPAN, 1.0)
	return Vector3(o.x, 0.0, o.y)


## Этап R: истощённое добывающее здание темнеет и становится серо-бурым.
func _tint_exhausted(node: Node) -> void:
	for ch: Node in node.get_children():
		var mi: MeshInstance3D = ch as MeshInstance3D
		if mi != null:
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.albedo_color = Color("4d4740")
			mat.roughness = 0.95
			mi.material_override = mat
		_tint_exhausted(ch)

func _column_h_member(cell: Vector2i) -> float:
	if _pick_sector == null:
		return 1.0
	return maxf(_column_h(_pick_sector, cell.x, cell.y, _built_data), 0.0)

func _make_colony_mesh() -> Node3D:
	# Ратуша-звонница поселения: фахверк, крыша, колокол, шпиль с флагом, крыльцо.
	return ColonyArt.build_colony_hall()

func _make_building_mesh(type_id: String, complete: bool) -> Node3D:
	# Уникальные модели по type_id: house, farm, workshop, research_center, mine.
	# complete=false — стройплощадка; для призрака стройки берём полную модель
	# (set_build_preview) и тонируем её _tint_ghost, чтобы читался силуэт здания.
	return ColonyArt.build_building(type_id, complete)

func _make_unit_node() -> Node3D:
	# Базовая фигурка; роль/экипировка/груз донастраиваются в _place_unit.
	var g := Node3D.new()
	ColonyArt.populate_colonist(g, "settler", 0, {})
	return g


## Этап В2: все контактные тени колонистов — один MultiMeshInstance3D.
## Трансформы обновляются каждый кадр (без создания MeshInstance3D на юнита).
func _setup_unit_shadow_mm() -> void:
	if _unit_shadow_mm != null:
		return
	var cap: int = 512
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = PlanetTiles.blob_shadow_mesh()
	mm.instance_count = cap
	for i: int in range(cap):
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	_unit_shadow_mm = MultiMeshInstance3D.new()
	_unit_shadow_mm.name = "UnitContactShadows"
	_unit_shadow_mm.multimesh = mm
	_unit_shadow_mm.material_override = PlanetTiles.blob_shadow_material()
	_unit_shadow_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_unit_shadow_mm.custom_aabb = AABB(Vector3(-300.0, -60.0, -300.0), Vector3(600.0, 160.0, 600.0))
	_unit_shadow_mm.visible = not _low_quality
	add_child(_unit_shadow_mm)
	_unit_shadow_cap = cap
	_unit_shadow_used = 0


func _update_unit_shadows() -> void:
	if _unit_shadow_mm == null:
		_setup_unit_shadow_mm()
	if _unit_shadow_mm == null:
		return
	_unit_shadow_mm.visible = not _low_quality
	var mm: MultiMesh = _unit_shadow_mm.multimesh
	if mm == null:
		return
	var i: int = 0
	for uid: Variant in _unit_nodes.keys():
		var n: Node3D = _live_node(_unit_nodes[uid])
		if n == null or not n.visible or not n.is_inside_tree():
			continue
		if i >= _unit_shadow_cap:
			break
		var sc: float = clampf(n.scale.x, 0.5, 1.2) * 0.46
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, 1.0, sc)),
			n.position + Vector3(0.0, 0.014, 0.0)))
		i += 1
	var old_n: int = _unit_shadow_used
	if old_n > i:
		for j: int in range(i, old_n):
			mm.set_instance_transform(j, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	_unit_shadow_used = i

## Погода/свет/облака: только отображение (читает календарь, тик и GameSettings,
## в WorldState ничего не пишет). Вызывается каждый кадр из sync_units.
func _update_atmosphere(delta: float) -> void:
	if _atmosphere == null:
		return
	var cal: Dictionary = {}
	if _world_ref != null and _built_data != null:
		var world_seed: int = _world_ref.planet.seed_value if _world_ref.planet != null else 0
		cal = GameCalendar.info(_built_data, world_seed, _world_ref.tick)
	var gs: GameSettings = null
	if _screen_ref != null and is_instance_valid(_screen_ref):
		gs = _screen_ref.settings
	_atmosphere.update(delta, cal, _zoom, gs)


func sync_units(screen, world: WorldState, sid: int, selected: Array, delta: float = 0.016) -> void:
	_world_ref = world
	_screen_ref = screen
	_selected_ids.clear()
	for sel_v: Variant in selected:
		_selected_ids[int(sel_v)] = true
	if _built_sid != sid:
		rebuild(screen.session, sid, screen.data)
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	_pick_sector = sector
	_sync_fog(world, sid)
	# Сначала здания/метки (и карта клеток зданий), затем фигурки: колонист,
	# стоящий в руднике или у ратуши, сразу получает визуальный сдвиг ко входу.
	# Этап Б: тяжёлые синки — по таймеру ~9 Гц; юниты/кольца/выделение — каждый кадр.
	_slow_acc += maxf(delta, 0.0)
	if _slow_synced_once and _slow_acc < SLOW_SYNC_INTERVAL:
		pass
	else:
		_slow_synced_once = true
		_slow_acc = 0.0
		_sync_structures(world, sid)
		_sync_resource_visuals(world)
		_sync_wildlife(world, sid, maxf(delta, SLOW_SYNC_INTERVAL))
		_animate_structures()
		_update_atmosphere(maxf(delta, SLOW_SYNC_INTERVAL))
	_crowd_slots.clear()
	var seen: Dictionary = {}
	for uid: int in world.units:
		var u: Unit = world.units[uid] as Unit
		if u == null or (u.sector_id != sid and not sector.neighbors.has(u.sector_id)):
			continue
		seen[uid] = true
		var node: Node3D = _live_node(_unit_nodes.get(uid))
		if node == null:
			node = _make_unit_node()
			_unit_nodes[uid] = node
			_unit_root.add_child(node)
		_place_unit(node, u, screen, sector, delta)
	var dead: Array = []
	for uid2: int in _unit_nodes:
		if not seen.has(uid2):
			dead.append(uid2)
	for uid3: int in dead:
		var n2: Node3D = _live_node(_unit_nodes.get(uid3))
		if n2 != null:
			n2.queue_free()
		_unit_nodes.erase(uid3)
		_disp_pos.erase(uid3)
		_combat_flash.erase(uid3)
	for ring: MeshInstance3D in _sel_rings:
		ring.visible = false
	var ring_idx: int = 0
	for sel_id in selected:
		var su: Unit = world.units.get(sel_id) as Unit
		if su == null or su.sector_id != sid:
			continue
		var n3: Node3D = _live_node(_unit_nodes.get(sel_id))
		if n3 != null:
			var ring: MeshInstance3D = _selection_ring_at(ring_idx)
			ring.position = n3.position + Vector3(0.0, 0.06, 0.0)
			ring.visible = true
			ring_idx += 1
	_sel_ring.visible = ring_idx > 0
	_apply_crowd_proxies()
	_update_unit_shadows()
	if _fog_dirty:
		_apply_fog_visibility(world)
		_fog_dirty = false


## Кольцо номер index: первое уже создано в _ready, остальные — его копии для группы.
func _selection_ring_at(index: int) -> MeshInstance3D:
	while _sel_rings.size() <= index:
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.mesh = _sel_ring.mesh
		ring.material_override = _sel_ring.material_override
		ring.visible = false
		add_child(ring)
		_sel_rings.append(ring)
	return _sel_rings[index]

func _place_unit(node: Node3D, u: Unit, screen, sector: Sector, delta: float) -> void:
	var moving: bool = u.is_moving()
	var frac: float = clampf(u.move_progress, 0.0, 1.0) if moving else 0.0
	var world_ref: WorldState = screen.session.world if screen != null and screen.session != null else null
	var us: Sector = world_ref.get_sector(u.sector_id) if world_ref != null else sector
	if us == null:
		us = sector
	var shift: Vector3 = _sector_shift(world_ref, u.sector_id) if world_ref != null else Vector3.ZERO
	var h0: float = _column_h(us, u.cell.x, u.cell.y, _built_data)
	# Этап D: интерполируем МИРОВЫЕ координаты между центром текущего гекса и следующего.
	# Раньше x,z стояли в центре текущего гекса до входа в следующий — фигурка «перескакивала».
	# P2-4: если клетка занята зданием (шахта/ратуша), фигурка визуально становится
	# ко входу, а не внутрь модели. Позиция в симуляции не меняется.
	var off_a: Vector3 = _unit_cell_offset(u.sector_id, u.cell)
	var wa: Vector3 = _world_of(float(u.cell.x), float(u.cell.y)) - _mid + shift
	var target: Vector3 = Vector3(wa.x + off_a.x, h0 * STEP, wa.z + off_a.z)
	var wb: Vector3 = wa
	if moving:
		var nc: Vector2i = u.next_cell()
		wb = _world_of(float(nc.x), float(nc.y)) - _mid + shift
		var off_b: Vector3 = _unit_cell_offset(u.sector_id, nc)
		var h1: float = _column_h(us, nc.x, nc.y, _built_data)
		target = Vector3(lerpf(wa.x + off_a.x, wb.x + off_b.x, frac), lerpf(h0, h1, frac) * STEP, lerpf(wa.z + off_a.z, wb.z + off_b.z, frac))
	# v17: стабильный слот юнита в клетке. Для обычной клетки (≤10, лимит v16)
	# смещение считается ТОЛЬКО из u.id и не зависит от порядка unit_ids/числа
	# соседей — приказ/вход/выход соседа больше не «отбрасывает» фигурку.
	# При >10 (только harness/тесты) — прежняя спираль по индексу; при >24
	# детальные модели скрываются в пользу лёгких «плащей».
	var here: SectorCell = us.cell_at_vec(u.cell)
	var n_here: int = here.unit_ids.size() if here != null else 0
	var crowd_scale: float = 1.0
	if n_here > 1:
		if n_here <= 10:
			var hsh: float = fposmod(sin(float(u.id) * 12.9898 + 4.1414) * 43758.5453, 1.0)
			var ang0: float = fposmod(float(u.id) * 2.39996323 + hsh * 0.9, TAU)
			var rad0: float = 0.18 + 0.24 * hsh
			target.x += cos(ang0) * rad0
			target.z += sin(ang0) * rad0
		else:
			var slot: int = here.unit_ids.find(u.id)
			if slot < 0:
				slot = int(absi(u.id)) % n_here
			var sfrac: float = (float(slot) + 0.5) / float(n_here)
			var rad: float = 0.64 * sqrt(sfrac)
			var ang: float = float(slot) * 2.39996323 + float(absi(u.id) % 7) * 0.11
			target.x += cos(ang) * rad
			target.z += sin(ang) * rad
			crowd_scale = lerpf(1.0, 0.70, clampf((float(n_here) - 8.0) / 192.0, 0.0, 1.0))
	node.scale = Vector3.ONE * crowd_scale
	var crowded: bool = n_here > 24
	var detailed_ok: bool = (not crowded) or _selected_ids.has(u.id)
	var unit_fog_ok: bool = true
	if world_ref != null and u.owner != 1:
		unit_fog_ok = _fog_cell_now_visible(u.sector_id, u.cell)
	node.visible = detailed_ok and unit_fog_ok
	var key: int = u.id
	var cur: Vector3 = target
	if _disp_pos.has(key):
		cur = (_disp_pos[key] as Vector3).lerp(target, clampf(delta * 7.0, 0.0, 1.0))
	_disp_pos[key] = cur
	node.position = cur
	if not unit_fog_ok:
		return
	# Внешность по основной роли/приоритету + экипировке. Пересобираем только при
	# смене роли/экипировки (обычно один раз), а не каждый кадр.
	var quick_index: int = -1
	if world_ref != null:
		var own: Array[Unit] = world_ref.units_of(u.owner)
		quick_index = own.find(u)
	var role: String = ColonyArt.role_for_unit(u, quick_index)
	var eq: Dictionary = u.equipment if u.equipment != null else {}
	var variant: int = int(absi(u.id) * 7 + 3) % 24
	var look_sig: String = "%s|%s|%s|%s|%s|%d" % [role, String(eq.get("weapon", "")), String(eq.get("armour", "")), String(eq.get("tool", "")), String(eq.get("headwear", "")), variant]
	if not detailed_ok:
		# Толпа: детальную модель не показываем; вместо неё — простой «плащ» в
		# общем MultiMesh (1 draw-call на клетку). Выбранный юнит остаётся детальным.
		_crowd_slots.append({"pos": cur, "scale": crowd_scale, "color": _crowd_color(role, variant)})
		return
	if not node.has_meta("colony_look") or String(node.get_meta("colony_look")) != look_sig:
		ColonyArt.populate_colonist(node, role, variant, eq)
		node.set_meta("colony_look", look_sig)
		node.set_meta("colony_cargo", "")
	_refresh_unit_cargo(node, u)
	# Плавный разворот: в движении — по направлению шага, на работе — к цели приказа.
	var want_yaw: float = node.rotation.y
	var sleeping_now: bool = (not moving) and (u.order_kind == Unit.ORDER_SLEEP or u.order_kind == Unit.ORDER_REST)
	if moving:
		var d: Vector3 = wb - wa
		if d.length_squared() > 0.0004:
			want_yaw = atan2(d.x, d.z)
	elif not sleeping_now and u.order_cell.x >= 0 and u.order_cell.y >= 0 and u.order_kind != "":
		var face_w: Vector3 = _world_of(float(u.order_cell.x), float(u.order_cell.y)) - _mid + shift
		var fdir: Vector3 = Vector3(face_w.x - cur.x, 0.0, face_w.z - cur.z)
		if fdir.length_squared() > 0.0025:
			want_yaw = atan2(fdir.x, fdir.z)
	node.rotation.y = lerp_angle(node.rotation.y, want_yaw, clampf(delta * 9.0, 0.0, 1.0))
	# Бой: оранжево-красное кольцо; короткий «хвост» не даёт подсветке мигать по тикам.
	var now_ms: int = Time.get_ticks_msec()
	if u.in_combat:
		_combat_flash[key] = now_ms + 1400
	var flash: bool = _combat_flash.has(key) and now_ms < int(_combat_flash[key])
	var fighting: bool = u.in_combat or flash or u.order_kind == Unit.ORDER_ATTACK or u.order_kind == Unit.ORDER_ATTACK_MOVE
	_animate_unit(node, u, role, moving, sleeping_now, fighting)


## Цвет простого «плаща» толпы по роли (в духе одежды колонистов).
func _crowd_color(role: String, variant: int) -> Color:
	match role:
		"builder":
			return Color("c46a3b")
		"farmer":
			return Color("71864a")
		"scientist":
			return Color("d9d5c3")
		"miner":
			return Color("3b4c65")
		"artisan":
			return Color("a07a4c")
		"porter":
			return Color("8a6a48")
		"cook":
			return Color("b9a67e")
		"healer":
			return Color("b7c6bd")
	return Color("8d7a5e").lerp(Color("b09a72"), float(variant % 5) / 4.0)


## Материал простого «плаща» толпы (кэш по цвету роли).
func _crowd_material(c: Color) -> StandardMaterial3D:
	var key: String = c.to_html(false)
	if _crowd_mats.has(key):
		return _crowd_mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	# Простые «плащи» толпы — unshaded, чтобы 200 фигурок читались силуэтами
	# и не терялись в тенях; цвет — по роли (как одежда колонистов).
	m.albedo_color = c.lightened(0.08)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.roughness = 0.9
	_crowd_mats[key] = m
	return m


## Простые меши для толпы (>24 юнитов в клетке): пул лёгких капсул-«плащей»
## (одна капсула на юнита, без деталей) — до 200 штук; выбранные юниты остаются
## детальными моделями, кольца/HP-полосы HUD не трогаем.
func _apply_crowd_proxies() -> void:
	if _crowd_root == null or _crowd_cap_mesh == null:
		return
	var n: int = mini(_crowd_slots.size(), 256)
	for i: int in range(n):
		var s: Dictionary = _crowd_slots[i]
		var sc: float = float(s.get("scale", 0.64))
		var pos: Vector3 = s.get("pos", Vector3.ZERO) as Vector3
		var mi: MeshInstance3D = null
		if i < _crowd_pool.size():
			mi = _crowd_pool[i]
		else:
			mi = MeshInstance3D.new()
			mi.mesh = _crowd_cap_mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_crowd_root.add_child(mi)
			_crowd_pool.append(mi)
		mi.material_override = _crowd_material(s.get("color", Color("9c8b72")) as Color)
		mi.position = pos + Vector3(0.0, 0.27 * sc, 0.0)
		mi.scale = Vector3.ONE * sc
		mi.visible = true
	for j: int in range(n, _crowd_pool.size()):
		_crowd_pool[j].visible = false


## Визуальный сдвиг колониста на клетке здания (не меняет u.cell/симуляцию).
func _unit_cell_offset(sid: int, cell: Vector2i) -> Vector3:
	if cell.x < 0 or cell.y < 0:
		return Vector3.ZERO
	var k: String = "%d:%d:%d" % [sid, cell.x, cell.y]
	if _building_cells.has(k):
		var t: String = String(_building_cells[k])
		var base_off: Vector3 = ColonyArt.unit_offset(t)
		var info: Dictionary = _footprint_info.get(k, {}) as Dictionary
		var fsize: int = int(info.get("size", 1))
		if fsize > 1:
			# У многоcелочного здания модель крупнее: отодвигаем фигурку ко входу
			# наружу от центра (масштабируем штатный offset), а с крайних клеток —
			# ещё и по направлению от anchor-клетки, чтобы не стоять внутри модели.
			var sc: float = _footprint_scale(fsize)
			var anchored: Vector3 = base_off * (sc * 1.12)
			var anchor: Vector2i = info.get("anchor", cell) as Vector2i
			if anchor != cell:
				var dv: Vector3 = _world_of(float(cell.x), float(cell.y)) - _world_of(float(anchor.x), float(anchor.y))
				var flat: Vector3 = Vector3(dv.x, 0.0, dv.z)
				if flat.length_squared() > 0.0004:
					anchored += flat.normalized() * 0.62
			return anchored
		return base_off
	# Клетка ресурса (дерево/камень/золото): дерево/глыба стоит в центре гекса и
	# перекрывает фигурку. Визуально ставим колониста чуть спереди-справа — так
	# видны и сборщик, и его анимация работы. Симуляция по-прежнему в центре клетки.
	if _world_ref != null:
		var sec: Sector = _world_ref.get_sector(sid)
		if sec != null:
			var c: SectorCell = sec.cell_at_vec(cell)
			if c != null and c.resource != "" and c.amount > 0.0:
				return Vector3(0.34, 0.0, 0.27)
	return Vector3.ZERO


## Цвет груза: из data/resources.json (если доступно), иначе запасной по типу.
func _carry_color(res_id: String) -> Color:
	if _built_data != null and res_id != "":
		var e: Dictionary = _built_data.resource_entry(res_id)
		if e.has("color"):
			var s: String = str(e.get("color", ""))
			if s != "":
				return Color(s)
	return ColonyArt.cargo_color(res_id)


## Пересобрать груз в руках только при смене типа/количества/вместимости.
func _refresh_unit_cargo(node: Node3D, u: Unit) -> void:
	var sig: String = ""
	if u.carry_amount > 0:
		sig = "%s|%d|%d" % [u.carry_type, u.carry_amount, u.carry_capacity]
	if node.has_meta("colony_cargo") and String(node.get_meta("colony_cargo")) == sig:
		return
	ColonyArt.set_cargo(node, u.carry_type if u.carry_amount > 0 else "", u.carry_amount, u.carry_capacity, _carry_color(u.carry_type))
	node.set_meta("colony_cargo", sig)


func _is_work_order(kind: String) -> bool:
	return kind == Unit.ORDER_GATHER or kind == Unit.ORDER_BUILD or kind == Unit.ORDER_PRODUCE or kind == Unit.ORDER_MINE or kind == Unit.ORDER_ODD_JOB or kind == Unit.ORDER_TEACH or kind == Unit.ORDER_HAUL or kind == Unit.ORDER_CARRY


## Процедурная анимация фигурки (без Physics): шаг ногами и покачивание при ходьбе,
## взмахи руками при работе, наклон и «z Z» во сне, боевая стойка и пульсация кольца.
## node.position не трогаем (кольца выделения и попадание мыши остаются на месте).
func _animate_unit(node: Node3D, u: Unit, role: String, moving: bool, sleeping: bool, fighting: bool) -> void:
	var rig: Node3D = node.get_node_or_null("Rig") as Node3D
	if rig == null:
		return
	var leg_l: Node3D = rig.get_node_or_null("LegL") as Node3D
	var leg_r: Node3D = rig.get_node_or_null("LegR") as Node3D
	var arm_l: Node3D = rig.get_node_or_null("ArmL") as Node3D
	var arm_r: Node3D = rig.get_node_or_null("ArmR") as Node3D
	var ring: MeshInstance3D = node.get_node_or_null("CombatRing") as MeshInstance3D
	var zzz: Label3D = node.get_node_or_null("SleepZ") as Label3D
	var t: float = float(Time.get_ticks_msec()) * 0.001
	var phase: float = t * 8.8 + float(int(absi(u.id)) % 13) * 0.73
	var wob: float = float(int(absi(u.id)) % 7) * 0.4
	var has_cargo: bool = u.carry_amount > 0
	var working: bool = (not moving) and (not sleeping) and (not fighting) and _is_work_order(u.order_kind)
	# Сброс прошлого кадра.
	rig.position = Vector3.ZERO
	rig.rotation = Vector3.ZERO
	if leg_l != null:
		leg_l.rotation = Vector3.ZERO
	if leg_r != null:
		leg_r.rotation = Vector3.ZERO
	# Базовая стойка: воин держит меч и щит наготове; с грузом обе руки поддерживают ношу.
	var ax_l: float = 0.0
	var az_l: float = -0.157
	var ax_r: float = 0.0
	var az_r: float = 0.157
	if role == "warrior":
		ax_l = -0.52
		az_l = -0.10
		ax_r = -0.82
		az_r = 0.07
	if has_cargo and not sleeping:
		ax_l = -1.04
		ax_r = -1.04
		az_l = 0.24
		az_r = -0.24
	if moving:
		# Ходьба: шаг ногами, противоход рук, лёгкий крен и подпрыгивание корпуса.
		rig.position.y = absf(sin(phase)) * 0.034
		rig.rotation.x = 0.075
		if leg_l != null:
			leg_l.rotation.x = sin(phase) * 0.58
		if leg_r != null:
			leg_r.rotation.x = -sin(phase) * 0.58
		if has_cargo:
			ax_l += sin(phase * 2.0) * 0.06
			ax_r += sin(phase * 2.0) * 0.06
		elif role == "warrior":
			ax_r += sin(phase) * 0.08
			ax_l -= sin(phase) * 0.05
		else:
			ax_l = -sin(phase) * 0.52
			ax_r = sin(phase) * 0.52
	elif sleeping:
		# Сон/отдых: наклон корпуса, опущенные руки, иконка «z Z».
		rig.rotation.z = 0.34
		rig.rotation.x = -0.05
		rig.position.y = -0.045
		if leg_l != null:
			leg_l.rotation.x = 0.14
		if leg_r != null:
			leg_r.rotation.x = -0.06
		if not has_cargo:
			ax_l = -0.25
			ax_r = -0.25
	elif fighting:
		# Бой: широкая стойка, замах вооружённой руки, пульсирующее кольцо.
		rig.position.y = absf(sin(t * 6.2 + wob)) * 0.014
		rig.rotation.x = 0.055
		if leg_l != null:
			leg_l.rotation.z = -0.14
		if leg_r != null:
			leg_r.rotation.z = 0.14
		if not has_cargo:
			ax_r = -1.50 + sin(t * 7.2 + wob) * 0.55
			ax_l = -1.00 + sin(t * 7.2 + wob + 0.7) * 0.12
			az_r = 0.10
			az_l = -0.12
	elif working:
		# Работа: корпус слегка покачивается, руки делают короткие рабочие движения.
		rig.position.y = 0.008 + sin(t * 5.0 + wob) * 0.014
		rig.rotation.x = 0.06
		rig.rotation.y = sin(t * 2.3 + wob) * 0.09
		if leg_l != null:
			leg_l.rotation.x = 0.10
		if leg_r != null:
			leg_r.rotation.x = -0.10
		if has_cargo:
			ax_l += sin(t * 5.0 + wob) * 0.05
			ax_r += sin(t * 5.0 + wob) * 0.05
		else:
			ax_r = -0.78 + sin(t * 5.8 + wob) * 0.58
			ax_l = -0.42 + sin(t * 5.8 + wob + 0.9) * 0.32
	else:
		# Покой: дыхание и едва заметное покачивание.
		rig.position.y = sin(t * 1.9 + wob) * 0.009
		rig.rotation.y = sin(t * 0.7 + wob) * 0.025
		if not has_cargo:
			ax_l += sin(t * 1.5 + wob) * 0.035
			ax_r += -sin(t * 1.5 + wob) * 0.035
	if arm_l != null:
		arm_l.rotation = Vector3(ax_l, 0.0, az_l)
	if arm_r != null:
		arm_r.rotation = Vector3(ax_r, 0.0, az_r)
	if ring != null:
		ring.visible = fighting
		if fighting:
			var pulse: float = 1.0 + sin(t * 6.0 + phase) * 0.055
			ring.scale = Vector3(pulse, 1.0, pulse)
		else:
			ring.scale = Vector3.ONE
	if zzz != null:
		zzz.visible = sleeping
		if sleeping:
			zzz.position = Vector3(0.20, 0.99 + sin(t * 1.6 + wob) * 0.035, 0.0)

## Этап Б: SubViewport рендерится в физических пикселях окна (× render scale),
## а UI-канвас — в логических (content_scale). unproject даёт пиксели вьюпорта;
## переводим их в логические координаты оверлеев и обратно для пикинга.
func _ui_px_ratio() -> float:
	var p: Control = get_parent() as Control
	if p == null or p.size.x <= 1.0 or size.x <= 0:
		return 1.0
	return float(p.size.x) / float(size.x)


func _to_ui(p: Vector2) -> Vector2:
	return p * _ui_px_ratio()


func _from_ui(p: Vector2) -> Vector2:
	var k: float = _ui_px_ratio()
	return p / k if k > 0.0001 else p


## Применить графические настройки (вызывается GameSettings.apply через группу
## "graphics_listeners"): дальность камеры/теней, качество теней, MSAA, render scale.
func apply_graphics_settings(gs_override = null) -> void:
	var gs: GameSettings = gs_override if gs_override is GameSettings else null
	if gs == null and _screen_ref != null and is_instance_valid(_screen_ref):
		gs = _screen_ref.settings as GameSettings
	if gs == null:
		return
	if _cam != null:
		var dist: float = clampf(float(gs.graphics_draw_distance), 60.0, 120.0)
		if not is_equal_approx(_cam.far, dist):
			_cam.far = dist
	if _atmosphere != null and _atmosphere.has_method("_apply_shadows"):
		_atmosphere.call("_apply_shadows", clampi(int(gs.graphics_shadow_quality), 0, 3))
	# Этап В2: «Низкое» (тени выкл / render scale <= 0.7) — без контактных теней,
	# лишних источников и нормал-мап; детали и тени уходят в лёгкий режим.
	var rs: float = clampf(float(gs.graphics_render_scale), 0.5, 1.0)
	_low_quality = int(gs.graphics_shadow_quality) <= 0 or rs <= 0.70
	scaling_3d_scale = rs
	_apply_quality_profile()
	# Render scale: SubViewport растянут на 100% контейнера (stretch=true), а
	# внутреннее 3D-разрешение масштабируется scaling_3d_scale (см. GameScreen).
	var msaa_i: int = clampi(int(gs.graphics_msaa), 0, 2)
	msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][msaa_i]


## Этап В2: профиль «Низкое» без тяжёлых эффектов. Вызывается при смене настроек
## и после rebuild (новые MultiMesh-тени/детали создаются уже с учётом флага).
func _apply_quality_profile() -> void:
	if _tree_shadow_mm != null:
		_tree_shadow_mm.visible = not _low_quality
	if _unit_shadow_mm != null:
		_unit_shadow_mm.visible = not _low_quality
	if _fill != null:
		_fill.visible = not _low_quality
	for ch: Node in get_children():
		if ch is OmniLight3D or ch is SpotLight3D:
			(ch as Light3D).visible = not _low_quality
	PlanetTiles.set_low_quality(_low_quality)
	_update_detail_lod()


## Экранная позиция фигурки юнита (для рамки выделения в 3D).
func unit_screen_pos(uid: int) -> Vector2:
	var n: Node3D = _live_node(_unit_nodes.get(uid))
	if n == null or _cam == null:
		return Vector2(-1000000.0, -1000000.0)
	return _to_ui(_cam.unproject_position(n.position + Vector3(0.0, 0.35, 0.0)))


## Экранный bounding box здания в координатах вида (для 2D-обводки и полос
## прогресса из GameScreen). Ничего не меняет; Rect2() — если здание не в этом виде.
func building_screen_rect(world: WorldState, b: Building) -> Rect2:
	if b == null or _cam == null or _built_data == null or _pick_sector == null:
		return Rect2()
	if b.sector_id != _built_sid:
		return Rect2()
	var cs: Sector = world.get_sector(b.sector_id)
	if cs == null:
		return Rect2()
	var shift: Vector3 = _sector_shift(world, b.sector_id)
	var bw: Vector3 = _world_of(float(b.cell.x), float(b.cell.y)) - _mid + shift
	var h: float = _column_h(cs, b.cell.x, b.cell.y, _built_data)
	var lift: float = ColonyArt.label_lift(b.type_id)
	var top: Vector2 = _cam.unproject_position(Vector3(bw.x, h * STEP + lift, bw.z))
	var base: Vector2 = _cam.unproject_position(Vector3(bw.x, h * STEP, bw.z))
	var vp: Viewport = _cam.get_viewport()
	var vh: float = float(vp.get_visible_rect().size.y) if vp != null else 720.0
	var ppu: float = maxf(vh, 1.0) / maxf(_zoom, 0.1)
	var half_w: float = 0.60 * ppu
	var top_y: float = top.y + 0.10 * ppu
	var bottom_y: float = base.y - 0.02 * ppu
	var k: float = _ui_px_ratio()
	return Rect2((top.x - half_w) * k, top_y * k, half_w * 2.0 * k, maxf(bottom_y - top_y, 8.0) * k)


## Экранная точка-якорь над зданием (верх рамки), для UI-подсказок.
func building_screen_pos(world: WorldState, b: Building) -> Vector2:
	var r: Rect2 = building_screen_rect(world, b)
	if r.size.x <= 0.0:
		return Vector2(-1000000.0, -1000000.0)
	return Vector2(r.position.x + r.size.x * 0.5, r.position.y)


## Экранные 6 вершин верхней грани гекса клетки (pointy-top, R=1) — для обводки
## выбранного здания и ограничения ширины полос прогресса своим гексом.
func cell_hex_screen(world: WorldState, p_sector_id: int, cell: Vector2i) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	if world == null or _cam == null or _built_data == null or _pick_sector == null:
		return out
	if p_sector_id != _built_sid:
		return out
	var cs: Sector = world.get_sector(p_sector_id)
	if cs == null:
		return out
	var shift: Vector3 = _sector_shift(world, p_sector_id)
	var cw: Vector3 = _world_of(float(cell.x), float(cell.y)) - _mid + shift
	var top_y: float = _column_h(cs, cell.x, cell.y, _built_data) * STEP
	for i: int in range(6):
		var ang: float = deg_to_rad(30.0 + 60.0 * float(i))
		var local: Vector3 = Vector3(cos(ang) * R, 0.0, sin(ang) * R)
		out.append(_to_ui(_cam.unproject_position(cw + local + Vector3(0.0, top_y, 0.0))))
	return out


## Показать/скрыть названия жил (Label3D «Железо»/«Уголь»…), не трогая кристаллы.
func set_resource_labels_visible(flag: bool) -> void:
	resource_labels_visible = flag
	# Занятые рудником/истощённые клетки остаются без надписи даже при flag=true.
	_refresh_resource_labels(_world_ref)


## Этап D: показать/скрыть проекцию стройки. valid=false — красный призрак (нельзя ставить).
## Многоcелочные здания: кнопка/HUD могут передать готовые cells (b.cells /
## BuildingFootprint.cells_for) 4-м аргументом; если не переданы — footprint
## берётся из buildings.json (BuildingFootprint.size_of), призрак занимает все
## клетки: основание + модель в масштабе footprint.
func set_build_preview(type_id: String, cell: Vector2i, valid: bool, cells: Array = []) -> void:
	if _build_ghost == null:
		return
	if type_id == "" or cell.x < 0 or _pick_sector == null or _built_data == null:
		_build_ghost.visible = false
		if _ground_hl_kind == "build" or _ground_hl_kind == "build_bad":
			clear_ground_highlight()
		return
	if not _in_island(_pick_sector, cell.x, cell.y) or _pick_sector.cell_at_vec(cell) == null:
		_build_ghost.visible = false
		if _ground_hl_kind == "build" or _ground_hl_kind == "build_bad":
			clear_ground_highlight()
		return
	var fcells: Array[Vector2i] = []
	for v: Variant in cells:
		if v is Vector2i:
			fcells.append(v as Vector2i)
	if fcells.is_empty():
		var fsize: int = BuildingFootprint.size_of(_built_data, type_id)
		fcells = BuildingFootprint.cells_for(cell, fsize, _pick_sector)
		if fcells.is_empty():
			fcells.append(cell)
	# 3D-подсветка снизу: зелёный/красный контур по всем клеткам footprint.
	if _ground_hl_kind == "" or _ground_hl_kind == "selected" or _ground_hl_kind == "build" or _ground_hl_kind == "build_bad":
		set_ground_highlight(fcells, "build", valid)
	var key: String = "%s:%s" % [type_id, "ok" if valid else "bad"]
	var geom_key: String = "%s|%s" % [key, str(fcells)]
	if key != _ghost_key or geom_key != _ghost_geom_key:
		for old: Node in _build_ghost.get_children():
			_build_ghost.remove_child(old)
			old.queue_free()
		# Призрак стройки — полная модель в полупрозрачной зелёной/красной заливке
		# + основание footprint (если клеток > 1), чтобы игрок видел весь контур.
		var preview: Node3D = _compose_footprint_building(_world_ref, _pick_sector, _built_sid, type_id, fcells, cell, true, false, true)
		_ghost_anchor = preview.position
		preview.position = Vector3.ZERO
		_tint_ghost(preview, valid)
		_build_ghost.add_child(preview)
		_ghost_key = key
		_ghost_geom_key = geom_key
	_build_ghost.position = _ghost_anchor
	_build_ghost.visible = true


## Публичный API для HUD-архитектора: призрак многоcелочного здания по готовому
## списку клеток (Building.cells / BuildingFootprint.cells_for). Порядок
## аргументов гибкий: (cells, type_id[, valid]) или (type_id, cells[, valid]).
func set_build_preview_footprint(a: Variant, b: Variant, valid: bool = true) -> void:
	var type_id: String = ""
	var cells_arr: Array = []
	if a is String:
		type_id = String(a)
		if b is Array:
			cells_arr = b as Array
	else:
		if a is Array:
			cells_arr = a as Array
		type_id = String(b)
	var fcells: Array[Vector2i] = []
	for v: Variant in cells_arr:
		if v is Vector2i:
			fcells.append(v as Vector2i)
	var center: Vector2i = fcells[0] if not fcells.is_empty() else Vector2i(-1, -1)
	set_build_preview(type_id, center, valid, fcells)


func clear_build_preview() -> void:
	if _build_ghost != null:
		_build_ghost.visible = false
		_ghost_geom_key = ""
	if _ground_hl_kind == "build" or _ground_hl_kind == "build_bad":
		clear_ground_highlight()


## Этап D: голубое кольцо вокруг выбранного здания (0 — снять выделение).
func set_selected_building(world: WorldState, building_id: int) -> void:
	if _building_ring == null:
		return
	var b: Building = world.get_building(building_id)
	if b == null or b.sector_id != _built_sid or _built_data == null:
		_building_ring.visible = false
		if _ground_hl_kind == "selected":
			clear_ground_highlight()
		return
	var fcells: Array[Vector2i] = b.footprint_cells()
	# 3D-подсветка снизу (fallback, если HUD не зовёт API сам): золотой контур по
	# всем клеткам footprint; не перетирает build/move/demolish-подсветку.
	if _build_ghost == null or not _build_ghost.visible:
		if _ground_hl_kind == "" or _ground_hl_kind == "selected":
			if fcells.is_empty():
				fcells.append(b.cell)
			set_ground_highlight(fcells, "selected", true)
	if fcells.size() > 1:
		# Многоcелочное выделение: HUD/экономика обводят все клетки footprint;
		# маленькое локальное кольцо в центре только путало бы — скрываем его.
		_building_ring.visible = false
		return
	var h: float = _column_h(_pick_sector, b.cell.x, b.cell.y, _built_data) if _pick_sector != null else 1.0
	var w: Vector3 = _world_of(float(b.cell.x), float(b.cell.y)) - _mid
	_building_ring.position = Vector3(w.x, h * STEP + 0.07, w.z)
	_building_ring.visible = true


func _tint_ghost(node: Node, valid: bool) -> void:
	for child: Node in node.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi != null:
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			# Приглушённые «болотно-моховой» / «окровавленный» тона (без неона).
			mat.albedo_color = Color("8fae78") if valid else Color("c05748")
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.58
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = mat
		_tint_ghost(child, valid)


## ---------------------------------------------------------------- подсветка гексов СНИЗУ
## 3D-подложка на земле/платформе footprint: лёгкая тонировка клеток + контур
## ТОЛЬКО по внешней границе набора (без точек на углах), ниже моделей/юнитов/
## ghost. kind: "selected" (старое золото/янтарь), "build"/"move" (мох/зелень,
## valid=false → окровавленно-красный), "demolish" (буро-красный); ""/"cancel" →
## снять. Пересобирает меш только при смене cells/kind/valid.
func set_ground_highlight(cells: Array, kind: String = "selected", valid: bool = true) -> void:
	if _ground_hl == null:
		return
	var k: String = kind.to_lower()
	if k == "" or k == "cancel" or k == "clear" or k == "none":
		clear_ground_highlight()
		return
	var cs: Array[Vector2i] = []
	for v: Variant in cells:
		if v is Vector2i:
			cs.append(v as Vector2i)
	if cs.is_empty() or _pick_sector == null:
		clear_ground_highlight()
		return
	var style: String = "build"
	var line_col: Color = Color("9cbf72")
	var fill_col: Color = Color(0.42, 0.58, 0.30, 0.20)
	var under_col: Color = Color(0.05, 0.08, 0.04, 0.76)
	if k == "selected" or k == "select" or k == "selection":
		style = "selected"
		line_col = Color("e2b45e")
		fill_col = Color(0.86, 0.64, 0.26, 0.17)
		under_col = Color(0.07, 0.05, 0.03, 0.72)
	elif k == "demolish" or k == "destroy" or k == "remove":
		style = "demolish"
		line_col = Color("cf6148")
		fill_col = Color(0.68, 0.22, 0.15, 0.22)
		under_col = Color(0.10, 0.03, 0.02, 0.78)
	elif not valid:
		style = "build_bad"
		line_col = Color("d25f4c")
		fill_col = Color(0.68, 0.20, 0.15, 0.22)
		under_col = Color(0.10, 0.03, 0.03, 0.80)
	var key: String = "%s|%s|%s|%d" % [str(cs), style, str(valid), _built_sid]
	_ground_hl_kind = style
	if key == _ground_hl_key:
		return
	_ground_hl_key = key
	var cell_pts: Array[Dictionary] = []
	var max_top: float = -999.0
	for cc: Vector2i in cs:
		var c: SectorCell = _pick_sector.cell_at_vec(cc)
		if c == null or not _in_island(_pick_sector, cc.x, cc.y):
			continue
		var wp: Vector3 = _world_of(float(cc.x), float(cc.y)) - _mid
		var ty: float = _column_h(_pick_sector, cc.x, cc.y, _built_data) * STEP
		cell_pts.append({"x": wp.x, "z": wp.z, "top": ty, "cell": cc})
		max_top = maxf(max_top, ty)
	if cell_pts.is_empty():
		_ground_hl.visible = false
		_ground_hl_key = ""
		return
	# Многоcелочное здание/призрак: платформа на max_top+0.045 → подсветка на
	# 0.058 (чуть выше платформы, под моделью); одиночная клетка — 0.042 над плиткой.
	var base_y: float = max_top + (0.058 if cell_pts.size() > 1 else 0.042)
	var angles: Array[float] = [PI * 0.5, PI * 5.0 / 6.0, PI * 7.0 / 6.0, PI * 3.0 / 2.0, PI * 11.0 / 6.0, PI / 6.0]
	var nbr_offs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var selected_set: Dictionary = {}
	for cc2: Vector2i in cs:
		selected_set[cc2] = true
	var verts: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var idx: PackedInt32Array = PackedInt32Array()
	for e: Dictionary in cell_pts:
		var cx: float = float(e["x"])
		var cz: float = float(e["z"])
		var cc: Vector2i = e["cell"] as Vector2i
		# лёгкая тонировка клетки (вписана, чтобы не спорить с контуром)
		var ci: int = verts.size()
		verts.append(Vector3(cx, base_y, cz))
		cols.append(fill_col)
		for ai: int in range(6):
			verts.append(Vector3(cx + cos(angles[ai]) * 0.90, base_y, cz + sin(angles[ai]) * 0.90))
			cols.append(fill_col)
		for ai2: int in range(6):
			idx.append(ci)
			idx.append(ci + 1 + ai2)
			idx.append(ci + 1 + (ai2 + 1) % 6)
		# контур только по внешней границе footprint (внутренние рёбра пропускаем)
		for ai3: int in range(6):
			var a0: float = angles[ai3]
			var a1: float = angles[(ai3 + 1) % 6]
			var mid_a: float = atan2(sin(a0) + sin(a1), cos(a0) + cos(a1))
			var nx: float = cos(mid_a)
			var nz: float = sin(mid_a)
			var interior: bool = false
			for ob: Vector2i in nbr_offs:
				var nb: Vector2i = Vector2i(cc.x + ob.x, cc.y + ob.y)
				if not selected_set.has(nb):
					continue
				var nwp: Vector3 = _world_of(float(nb.x), float(nb.y)) - _mid
				var dx: float = nwp.x - cx
				var dz: float = nwp.z - cz
				var ln: float = sqrt(dx * dx + dz * dz)
				if ln > 0.1 and (dx / ln * nx + dz / ln * nz) > 0.82:
					interior = true
					break
			if interior:
				continue
			var p1x: float = cx + cos(a0) * 0.985
			var p1z: float = cz + sin(a0) * 0.985
			var p2x: float = cx + cos(a1) * 0.985
			var p2z: float = cz + sin(a1) * 0.985
			for pass_i: int in range(2):
				var w: float = 0.115 if pass_i == 0 else 0.062
				var col_i: Color = under_col if pass_i == 0 else line_col
				var yy: float = base_y + (0.001 if pass_i == 0 else 0.0025)
				var ox: float = nx * w * 0.5
				var oz: float = nz * w * 0.5
				var bi: int = verts.size()
				verts.append(Vector3(p1x + ox, yy, p1z + oz))
				cols.append(col_i)
				verts.append(Vector3(p2x + ox, yy, p2z + oz))
				cols.append(col_i)
				verts.append(Vector3(p2x - ox, yy, p2z - oz))
				cols.append(col_i)
				verts.append(Vector3(p1x - ox, yy, p1z - oz))
				cols.append(col_i)
				idx.append(bi)
				idx.append(bi + 1)
				idx.append(bi + 2)
				idx.append(bi)
				idx.append(bi + 2)
				idx.append(bi + 3)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_ground_hl.mesh = mesh
	_ground_hl.visible = true


func clear_ground_highlight() -> void:
	_ground_hl_key = ""
	_ground_hl_kind = ""
	if _ground_hl != null:
		_ground_hl.visible = false
		_ground_hl.mesh = null


func pick_cell(pos: Vector2) -> Vector2i:
	if _cam == null or _pick_sector == null:
		return Vector2i(-1, -1)
	var vp_pos: Vector2 = _from_ui(pos)
	var org: Vector3 = _cam.project_ray_origin(vp_pos)
	var dir: Vector3 = _cam.project_ray_normal(vp_pos)
	if absf(dir.y) < 0.000001:
		return Vector2i(-1, -1)
	var best_cell: Vector2i = Vector2i(-1, -1)
	var best_t: float = 1e9
	for y: int in range(_pick_sector.height):
		for x: int in range(_pick_sector.width):
			if not _in_island(_pick_sector, x, y) or _pick_sector.cell_at(x, y) == null:
				continue
			var top_y: float = _column_h(_pick_sector, x, y, _built_data) * STEP
			var t: float = (top_y - org.y) / dir.y
			if t <= 0.0:
				continue
			var p: Vector3 = org + dir * t
			var w: Vector3 = _world_of(float(x), float(y))
			var dx: float = p.x - (w.x - _mid.x)
			var dz: float = p.z - (w.z - _mid.z)
			if dx * dx + dz * dz <= (R * 0.98) * (R * 0.98) and t < best_t:
				best_t = t
				best_cell = Vector2i(x, y)
	return best_cell


## Этап В: мировая точка на плоскости фокуса камеры (y = 0.6) под экранной
## позицией pos (координаты _grid, как у pick_cell). Нужна зуму к курсору.
func ground_point_at(pos: Vector2, plane_y: float = 0.6) -> Vector3:
	if _cam == null:
		return Vector3.ZERO
	var vp_pos: Vector2 = _from_ui(pos)
	var org: Vector3 = _cam.project_ray_origin(vp_pos)
	var dir: Vector3 = _cam.project_ray_normal(vp_pos)
	if absf(dir.y) < 0.000001:
		return org
	var t: float = (plane_y - org.y) / dir.y
	return org + dir * t


func unit_at(pos: Vector2) -> int:
	if _cam == null:
		return -1
	var vp_pos: Vector2 = _from_ui(pos)
	# Этап В2: хит-тест по экранному прямоугольнику «фигурка + маркер HP над
	# головой», а не по расстоянию до центра клетки. Масштабируется от зума:
	# на дальнем зуме юнит маленький, но маркер/фигурка всё равно кликабельны.
	var zs: float = clampf(13.5 / maxf(_zoom, 0.1), 0.6, 1.5)
	var px_k: float = maxf(float(size.y) / 720.0, 0.5)
	var half_w: float = 20.0 * zs * px_k
	var up_h: float = 54.0 * zs * px_k
	var down_h: float = 24.0 * zs * px_k
	var best: int = -1
	var best_d: float = 1e9
	for uid: int in _unit_nodes:
		var n: Node3D = _live_node(_unit_nodes.get(uid))
		if n == null or not n.visible or not n.is_inside_tree():
			continue
		var sp: Vector2 = _cam.unproject_position(n.position + Vector3(0.0, 0.35, 0.0))
		if absf(vp_pos.x - sp.x) > half_w:
			continue
		if vp_pos.y < sp.y - up_h or vp_pos.y > sp.y + down_h:
			continue
		var d: float = vp_pos.distance_squared_to(sp)
		if d < best_d:
			best_d = d
			best = uid
	return best


## ---------------------------------------------------------------- Hover-API для HUD
## Чистое чтение: ничего не выделяет и не меняет мир; можно звать каждый кадр.
## Координаты pos — как у кликов/`pick_cell` (пиксели `_grid` / экран окна).
## `pick_cell(pos)` уже есть и возвращает Vector2i(-1,-1) вне сектора.
func cell_at_screen(pos: Vector2) -> Vector2i:
	return pick_cell(pos)


## Информация о клетке под экранной точкой; {} — если вне сектора/клетки.
## `hovered_cell_info` — псевдоним для HUD-наведения.
func hovered_cell_info(pos: Vector2) -> Dictionary:
	return cell_info_at_screen(pos)


func cell_info_at_screen(pos: Vector2) -> Dictionary:
	return cell_info(pick_cell(pos))


## Информация о клетке текущего сектора (Vector2i в координатах сетки).
## Возвращает: sector_id, cell, terrain, terrain_title, resource, resource_title,
## amount, max_amount, occupant_kind, occupant_id, has_building, building_id,
## building_type ("__colony" для ратуши), passable, water.
func cell_info(cell: Vector2i) -> Dictionary:
	if cell.x < 0 or cell.y < 0 or _built_data == null or _world_ref == null:
		return {}
	var sec: Sector = _pick_sector
	if sec == null:
		sec = _world_ref.get_sector(_built_sid)
	if sec == null:
		return {}
	var c: SectorCell = sec.cell_at_vec(cell)
	if c == null:
		return {}
	var res_id: String = c.resource
	var res_title: String = ""
	if res_id != "":
		res_title = String(_built_data.resource_entry(res_id).get("title", res_id))
	var terrain_title: String = String(_built_data.terrain_entry(c.terrain).get("title", c.terrain))
	var building: Building = null
	var is_colony_cell: bool = false
	for cid: int in _world_ref.colonies:
		var col: Colony = _world_ref.colonies[cid] as Colony
		if col == null or col.sector_id != _built_sid:
			continue
		if col.cell == cell:
			is_colony_cell = true
		for b: Building in col.buildings:
			if b != null and b.sector_id == _built_sid and b.cell == cell:
				building = b
				break
		if building != null:
			break
	var b_type: String = ""
	var b_id: int = 0
	if building != null:
		b_type = building.type_id
		b_id = building.id
	elif is_colony_cell:
		b_type = "__colony"
	var water: bool = _is_water(c.terrain)
	return {
		"sector_id": _built_sid,
		"cell": cell,
		"terrain": c.terrain,
		"terrain_title": terrain_title,
		"resource": res_id,
		"resource_title": res_title,
		"amount": c.amount,
		"max_amount": c.max_amount,
		"occupant_kind": c.occupant_kind,
		"occupant_id": c.occupant_id,
		"has_building": building != null or is_colony_cell,
		"building_id": b_id,
		"building_type": b_type,
		"passable": (not water) and building == null and not is_colony_cell,
		"water": water,
	}
