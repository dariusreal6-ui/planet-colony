extends SubViewport
## Истинный 3D-вид поселения: гексы-колонны по высотам terrain.json, постройки
## колонии и юниты-меши. Позиции юнитов берутся из симуляции (WorldState.units +
## дробная позиция из game_screen._unit_screen_pos), поэтому голод, навыки и
## приказы остаются в основной симуляции — вид только отображает состояние.

const R: float = 1.0
const HEXW: float = 1.7320508
const STEP: float = 0.55
const BOTTOM: float = -0.3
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
	{"dark": Color("1f4529"), "mid": Color("295a31"), "top": Color("3b7339")},
	{"dark": Color("21492a"), "mid": Color("2d6031"), "top": Color("40793b")},
	{"dark": Color("1d4127"), "mid": Color("275432"), "top": Color("356d38")},
]
const ROCK_TONES: Array[Color] = [Color("7f8088"), Color("74767d")]
## Явные визуальные образы рудных гексов: порода + цветные кристаллы/вкрапления +
## подпись, чтобы железо/металлы/уголь нельзя было спутать с обычной землёй.
static var RESOURCE_LOOKS: Dictionary = {
	"iron": {
		"title": "Железо", "label_title": "Железо", "rock": Color("68605d"),
		"gem": Color("b9562f"), "gem_hi": Color("e88a58"),
		"label": Color("ffc49c"), "label_outline": Color("28130b"),
		"gems": 4, "tall": 0.92, "rough": 0.42, "metal": 0.35,
	},
	"metal": {
		# На плите — короткое «Металл»: длинное «Металлы» не влезало в безопасную
		# ширину гекса; HUD/подсказки по-прежнему используют title «Металлы».
		"title": "Металлы", "label_title": "Металл", "rock": Color("7a756c"),
		"gem": Color("e6b23a"), "gem_hi": Color("ffe284"),
		"label": Color("ffe58a"), "label_outline": Color("2a1c05"),
		"gems": 3, "tall": 1.12, "rough": 0.3, "metal": 0.6,
	},
	"coal": {
		"title": "Уголь", "label_title": "Уголь", "rock": Color("3b3a3d"),
		"gem": Color("15171c"), "gem_hi": Color("4d5563"),
		"label": Color("d6ddec"), "label_outline": Color("05080e"),
		"gems": 5, "tall": 0.72, "rough": 0.26, "metal": 0.3,
	},
	"gold": {
		"title": "Золото", "label_title": "Золото", "rock": Color("6e6652"),
		"gem": Color("f0c63c"), "gem_hi": Color("fff0a0"),
		"label": Color("ffe98a"), "label_outline": Color("2c2208"),
		"gems": 4, "tall": 0.95, "rough": 0.24, "metal": 0.72,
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
var _building_ring: MeshInstance3D = null
## Этап R: плавающие подписи прогресса 1–100% над зданиями (building_id -> Label3D).
var _progress_labels: Dictionary = {}
## 2D-полосы прогресса из GameScreen заменяют Label3D; GameScreen выставляет false.
var show_progress_labels: bool = true
## Названия жил (Label3D "ResourceLabel"): можно скрыть из настроек отображения HUD.
var resource_labels_visible: bool = true
var _resource_labels: Array[Label3D] = []
## Этап R: стартовый масштаб крупнее — гексы колонии занимают больше экрана.
var _zoom: float = 13.5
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
## Центры клеток суши (текущий сектор + соседние острова) в координатах вида:
## по ним атмосфера ставит облака и не даёт им свисать над водой/краем.
var _land_tiles: Array[Vector3] = []
## Кэш материалов и мешей ресурсов (деревья/камни/золото) — не плодим по экземпляру.
var _res_mats: Dictionary = {}
var _res_meshes: Dictionary = {}
## Дикая природа и истощённый лес (визуал): зайцы, норы, ягодные кусты, пни.
var _animal_root: Node3D = null
var _animal_nodes: Dictionary = {}
var _animal_disp: Dictionary = {}
## Клетка ("sid:x:y") -> {group, stump, sid, cell, w, top_y, v} для дерево↔пень.
var _wood_vis: Dictionary = {}
## Клетка -> {group, berries: Array, shown, sid, cell} для кустов (amount → ягоды).
var _berry_vis: Dictionary = {}

func _ready() -> void:
	own_world_3d = true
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
	sea.position.y = -0.14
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
	_land_tiles.clear()
	_resource_labels.clear()
	_wood_vis.clear()
	_berry_vis.clear()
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
	# Норы зайцев (low-poly земляные холмики с тёмным входом) — текущий сектор и соседи.
	for vsid: int in [sid] + sector.neighbors:
		var vsec: Sector = session.world.get_sector(vsid)
		if vsec == null:
			continue
		var vshift: Vector3 = _sector_shift(session.world, vsid)
		for den: Dictionary in vsec.dens:
			_add_den(vsec, den, vshift)
	_build_ground_details()
	_place_camera()
	if _atmosphere != null:
		_atmosphere.set_world(_mid, _island_radius, _land_tiles)
	_struct_sig = Vector3i(-1, -1, -1)
	_sync_structures(session.world, sid)

func _add_column(x: int, y: int, c: SectorCell, w: Vector3, data: GameData, cell_sid: int = -1) -> void:
	var h: float = _column_h_at(x, y, c, data)
	var top_y: float = h * STEP
	var hgt: float = top_y - BOTTOM
	if hgt <= 0.02:
		return
	var v: float = _h2(x, y)
	var water: bool = _is_water(c.terrain)
	if water:
		# Анимированная вода: рябь, светлые нити, блики (шейдер в мировых координатах).
		# Тело — тот же hex-контур радиуса 1.0 (pointy-top, как у колонн).
		var wmi := MeshInstance3D.new()
		wmi.mesh = _hex_mesh(hgt)
		wmi.material_override = PlanetTiles.water_material()
		wmi.position = Vector3(w.x, BOTTOM + hgt * 0.5, w.z)
		_terrain_root.add_child(wmi)
	else:
		# y — высота верхушки плитки: нужна атмосфере, чтобы облако на экране
		# оставалось над самой плиткой (а не над её основанием у воды).
		_land_tiles.append(Vector3(w.x, top_y, w.z))
		# ЕДИНАЯ колонна: боковины + бевел-крышка по одним и тем же 6 вершинам
		# полного радиуса 1.0 (без свеса крышки и без щелей на стыках/обрывах).
		var col := MeshInstance3D.new()
		col.mesh = PlanetTiles.column_mesh(top_y, BOTTOM)
		col.position = Vector3(w.x, 0.0, w.z)
		# Верх и боковина — 3 кэшированных оттенка на семейство по хэшу клетки.
		var tv: int = int(floor(_h2(x + 91, y + 37) * 3.0)) % 3
		var sv: int = int(floor(_h2(x + 17, y + 53) * 3.0)) % 3
		var ore_kind: String = _resource_kind(c.resource) if c.resource != "" and c.amount > 0.0 else ""
		if ore_kind != "":
			# Рудный гекс: та же текстура рельефа + тинт/прожилки руды на крышке
			# (и приглушённый тон породы на боковине). Обычные плитки — как раньше.
			col.set_surface_override_material(0, PlanetTiles.ore_top_material(c.terrain, tv, ore_kind))
			col.set_surface_override_material(1, PlanetTiles.ore_side_material(c.terrain, sv, ore_kind))
		else:
			col.set_surface_override_material(0, PlanetTiles.top_material(c.terrain, tv))
			col.set_surface_override_material(1, PlanetTiles.side_material(c.terrain, sv))
		_terrain_root.add_child(col)
		# Рудные клетки — порода/кристаллы: траву и цветы на них не растим.
		if ore_kind == "":
			_queue_ground_details(c, w, top_y, tv)
	# Берри и лес рисуем и при amount<=0: пустой куст/пень (см. _add_resource).
	if c.resource != "" and (c.amount > 0.0 or c.resource.find("wood") >= 0 or c.resource.find("berries") >= 0):
		_add_resource(c, w, top_y, v, "%d:%d:%d" % [(cell_sid if cell_sid >= 0 else _built_sid), x, y])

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
			_wood_vis[cell_key] = {"group": g, "stump": true, "sid": _sid_from_key(cell_key), "cell": Vector2i(c.x, c.y), "w": w, "top_y": top_y, "v": v}
			return
		# Хвоя: три яруса (тёмный низ → светлая макушка) из кэшированных мешей/материалов.
		var tone: int = int(floor(v * 3.0)) % TREE_TONES.size()
		var trunk := MeshInstance3D.new()
		trunk.mesh = _res_tree_trunk()
		trunk.material_override = _res_mat("trunk", Color("5b4226"), 0.95)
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
		_wood_vis[cell_key] = {"group": g, "stump": false, "sid": _sid_from_key(cell_key), "cell": Vector2i(c.x, c.y), "w": w, "top_y": top_y, "v": v}
	elif c.resource.find("berries") >= 0:
		# Ягодный куст: 10 ягод, видимость масштабируется по amount/max_amount.
		_build_berry_into(g, c, cell_key)
		g.position = Vector3(w.x, top_y, w.z)
		_terrain_root.add_child(g)
		return
	elif _resource_kind(c.resource) != "":
		# Железо / металлы / уголь: цветные кристаллические вкрапления + подпись.
		_add_ore_cluster(g, _resource_kind(c.resource), c, v, cell_key)
	elif c.resource.find("iron") >= 0 or c.resource.find("stone") >= 0 or c.resource.find("ore") >= 0:
		var rtone: int = int(floor(v * 2.0)) % ROCK_TONES.size()
		var rock := MeshInstance3D.new()
		rock.mesh = _res_rock_mesh()
		rock.material_override = _res_mat("rock_%d" % rtone, ROCK_TONES[rtone], 0.98)
		rock.position.y = 0.17
		rock.rotation.y = v * TAU
		rock.scale = Vector3(0.92 + 0.16 * _h2(int(round(w.x * 7.0)), 3), 0.94 + 0.16 * v, 0.92 + 0.14 * _h2(5, int(round(w.z * 9.0))))
		g.add_child(rock)
		# Второй камень поменьше — жила выглядит естественнее, чем один шар.
		var rock2 := MeshInstance3D.new()
		rock2.mesh = _res_rock_mesh()
		rock2.material_override = rock.material_override
		rock2.position = Vector3(0.22 + 0.06 * v, 0.075, 0.10 - 0.12 * v)
		rock2.rotation.y = v * 7.0
		rock2.scale = Vector3(0.5, 0.46 + 0.1 * v, 0.56)
		g.add_child(rock2)
		# Снежная шапка на камнях холмов и гор — как в html-примере.
		if c.terrain.find("hill") >= 0 or c.terrain.find("mountain") >= 0:
			var snow := MeshInstance3D.new()
			snow.mesh = _res_snow_mesh()
			snow.material_override = _res_mat("snow", Color("eef2f6"), 0.8)
			snow.position = Vector3(0.0, 0.4, 0.0)
			g.add_child(snow)
	else:
		# Прочие ресурсы — золотая жила (октаэдр-стиль: приплюснутый золотой кристалл).
		var nugget := MeshInstance3D.new()
		nugget.mesh = _res_gold_mesh()
		nugget.material_override = _res_mat("gold", Color("d9a43c"), 0.35, 0.55)
		nugget.position.y = 0.16
		g.add_child(nugget)
	g.position = Vector3(w.x, top_y, w.z)
	_terrain_root.add_child(g)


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
		var old_g: Node3D = info.get("group") as Node3D
		if old_g != null and is_instance_valid(old_g):
			old_g.queue_free()
		if depleted:
			var st: Node3D = Node3D.new()
			st.add_child(ColonyArt.build_stump())
			var w0: Vector3 = info.get("w") as Vector3
			st.position = Vector3(w0.x, float(info.get("top_y", 0.0)), w0.z)
			_terrain_root.add_child(st)
			info["group"] = st
			info["stump"] = true
		else:
			info["stump"] = false
			info["group"] = null
			if cell != null:
				_add_resource(cell, info.get("w") as Vector3, float(info.get("top_y", 0.0)), float(info.get("v", 0.5)), key)
	for key2: String in _berry_vis.keys():
		var binfo: Dictionary = _berry_vis[key2] as Dictionary
		var bsec: Sector = world.get_sector(int(binfo.get("sid", -1)))
		var bcell: SectorCell = bsec.cell_at_vec(binfo.get("cell", Vector2i(-1, -1))) if bsec != null else null
		var bg: Node3D = binfo.get("group") as Node3D
		if bcell == null:
			if bg != null and is_instance_valid(bg):
				bg.visible = false
			continue
		if bg != null and is_instance_valid(bg):
			bg.visible = true
		_apply_berry_ratio(binfo, bcell)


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


## Зайцы: sync по world.animals (id/cell/sector/hp/state), плавное перемещение
## между клетками + подпрыгивание; узлы переиспользуются по id, лишние удаляются.
func _sync_wildlife(world: WorldState, sid: int, delta: float) -> void:
	var t: float = float(Time.get_ticks_msec()) * 0.001
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	var seen: Dictionary = {}
	var sids: Array[int] = [sid]
	for nb: int in sector.neighbors:
		sids.append(nb)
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
			var node: Node3D = _animal_nodes.get(aid) as Node3D
			if node == null or not is_instance_valid(node):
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
			node.scale = Vector3(0.9, 0.9, 0.9)
	var dead: Array = []
	for id: Variant in _animal_nodes.keys():
		if not seen.has(id):
			dead.append(id)
	for id2: int in dead:
		var n: Node3D = _animal_nodes.get(id2) as Node3D
		if n != null and is_instance_valid(n):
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
	rm.radius = 0.27
	rm.height = 0.50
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
	rock.position = Vector3(0.02, 0.13, -0.02)
	rock.rotation.y = v * TAU
	rock.scale = Vector3(0.8 + 0.08 * _h2(int(round(v * 977.0)), 3), 0.76 + 0.1 * v, 0.78 + 0.08 * _h2(7, int(round(v * 613.0))))
	g.add_child(rock)
	# второй камень поменьше — сбоку, но внутри контура
	var rock2 := MeshInstance3D.new()
	rock2.mesh = _res_rock_mesh()
	rock2.material_override = rock.material_override
	rock2.position = Vector3(-0.17 + 0.05 * v, 0.07, 0.13 - 0.08 * v)
	rock2.rotation.y = v * 7.0
	rock2.scale = Vector3(0.46, 0.4 + 0.08 * v, 0.48)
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
	# Название — плоская декаль-надпись В ПЛОСКОСТИ плитки (не billboard в воздухе):
	# лежит на верхней грани, повёрнута по камере (читается слева направо под
	# изометрией), сдвинута к переднему краю гекса, чтобы не прятаться под камнем.
	# Управляется set_resource_labels_visible; исчезает под рудником/на истощении.
	var lbl := Label3D.new()
	lbl.name = "ResourceLabel"
	lbl.text = String(look.get("label_title", look.get("title", kind)))
	lbl.font_size = RES_LABEL_FONT
	lbl.pixel_size = RES_LABEL_PIXEL
	_fit_resource_label_width(lbl)
	# Тонкая обводка: при взгляде под изометрией толстая (12) сливалась в тёмную
	# плашку и буквы не читались на среднем/дальнем зуме.
	lbl.outline_size = 6
	lbl.outline_modulate = look.get("label_outline", Color("10161d")) as Color
	lbl.modulate = look.get("label", Color("ffffff")) as Color
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lbl.double_sided = true
	lbl.no_depth_test = false
	lbl.shaded = false
	lbl.render_priority = 3
	lbl.set_meta("res_cell", cell_key)
	_orient_resource_label(lbl)
	g.add_child(lbl)
	_resource_labels.append(lbl)
	lbl.visible = resource_labels_visible and c.occupant_kind != "building"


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
func _refresh_resource_labels(world: WorldState = null) -> void:
	for lbl: Label3D in _resource_labels:
		if lbl == null or not is_instance_valid(lbl):
			continue
		var vis: bool = resource_labels_visible
		if vis and world != null:
			var key: String = String(lbl.get_meta("res_cell", ""))
			var parts: PackedStringArray = key.split(":")
			if parts.size() == 3:
				var sec: Sector = world.get_sector(int(parts[0]))
				var cell: SectorCell = sec.cell_at(int(parts[1]), int(parts[2])) if sec != null else null
				if cell == null or cell.occupant_kind == "building" or cell.resource == "" or cell.amount <= 0.0:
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

func _place_camera() -> void:
	var d: float = 60.0
	var elev: float = _elev
	var az: float = _az
	_cam.size = _zoom
	_cam.position = Vector3(sin(az), 0.0, cos(az)) * (cos(elev) * d) + Vector3(0.0, sin(elev) * d, 0.0)
	_cam.look_at(Vector3(0.0, 0.6, 0.0))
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
	_zoom = clampf(_zoom * (0.88 if zoom_in else 1.14), 4.0, 26.0)
	if _cam != null:
		_cam.size = _zoom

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
	for cid: int in world.colonies:
		var col0: Colony = world.colonies[cid] as Colony
		if col0 != null and visible_sectors.has(col0.sector_id):
			n_colonies += 1
			n_buildings += col0.buildings.size()
			for eb: Building in col0.buildings:
				if eb != null and eb.exhausted:
					n_exhausted += 1
			for eb2: Building in col0.buildings:
				if eb2 != null and eb2.sector_id == col0.sector_id:
					_building_cells["%d:%d:%d" % [eb2.sector_id, eb2.cell.x, eb2.cell.y]] = eb2.type_id
			var ckey: String = "%d:%d:%d" % [col0.sector_id, col0.cell.x, col0.cell.y]
			if not _building_cells.has(ckey):
				_building_cells[ckey] = "__colony"
	# Надписи руд исчезают, когда на гексе стоит здание (в т.ч. рудник) или
	# ресурс истощён; при снятии/восстановлении — возвращаются.
	_refresh_resource_labels(world)
	var sig := Vector3i(n_colonies, n_buildings, n_exhausted)
	if sig == _struct_sig:
		_update_progress_labels(world)
		return
	_struct_sig = sig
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
		var shift: Vector3 = _sector_shift(world, col.sector_id)
		# Стартовой ратуши больше нет: городской центр — это здание town_hall (после
		# улучшения склада), оно рисуется в общем цикле зданий ниже. Пока ратуши нет,
		# на якорной клетке колонии ничего не строим.
		for b: Building in col.buildings:
			if b.sector_id != col.sector_id:
				continue
			var bw: Vector3 = _world_of(float(b.cell.x), float(b.cell.y)) - _mid + shift
			var bm := _make_building_mesh(b.type_id, b.complete)
			bm.position = Vector3(bw.x, _column_h(cs, b.cell.x, b.cell.y, _built_data) * STEP, bw.z)
			if b.exhausted:
				_tint_exhausted(bm)
			_struct_root.add_child(bm)
			_collect_struct_fx(bm)
			# Этап R + P2-4: подписи прогресса крупнее (~1.8x), выше крыш и флагов,
			# с плотной тёмной обводкой, чтобы не сливаться с моделью.
			var lbl: Label3D = Label3D.new()
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.no_depth_test = true
			lbl.font_size = 56
			lbl.pixel_size = 0.0059
			lbl.outline_size = 16
			lbl.outline_modulate = Color("0c1620")
			lbl.modulate = Color("ffe28a")
			lbl.render_priority = 8
			lbl.position = Vector3(bw.x, _column_h(cs, b.cell.x, b.cell.y, _built_data) * STEP + ColonyArt.label_lift(b.type_id), bw.z)
			_struct_root.add_child(lbl)
			_progress_labels[b.id] = lbl
	_update_progress_labels(world)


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
			var lbl0: Label3D = _progress_labels[key0] as Label3D
			if lbl0 != null and is_instance_valid(lbl0):
				lbl0.visible = false
		return
	for key: Variant in _progress_labels.keys():
		var lbl: Label3D = _progress_labels[key] as Label3D
		if lbl == null or not is_instance_valid(lbl):
			continue
		var b: Building = world.get_building(int(key))
		if b == null:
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
	if _built_sid != sid:
		rebuild(screen.session, sid, screen.data)
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	_pick_sector = sector
	# Сначала здания/метки (и карта клеток зданий), затем фигурки: колонист,
	# стоящий в руднике или у ратуши, сразу получает визуальный сдвиг ко входу.
	_sync_structures(world, sid)
	_sync_resource_visuals(world)
	_sync_wildlife(world, sid, delta)
	_animate_structures()
	_update_atmosphere(delta)
	var seen: Dictionary = {}
	for uid: int in world.units:
		var u: Unit = world.units[uid] as Unit
		if u == null or (u.sector_id != sid and not sector.neighbors.has(u.sector_id)):
			continue
		seen[uid] = true
		var node: Node3D = _unit_nodes.get(uid) as Node3D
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
		var n2: Node3D = _unit_nodes.get(uid3) as Node3D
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
		var n3: Node3D = _unit_nodes.get(sel_id) as Node3D
		if n3 != null:
			var ring: MeshInstance3D = _selection_ring_at(ring_idx)
			ring.position = n3.position + Vector3(0.0, 0.06, 0.0)
			ring.visible = true
			ring_idx += 1
	_sel_ring.visible = ring_idx > 0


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
	# Этап D: несколько колонистов одного гекса расходятся по кольцу, чтобы не сливаться в одну фигурку.
	var here: SectorCell = us.cell_at_vec(u.cell)
	if here != null and here.unit_ids.size() > 1:
		var slot: int = here.unit_ids.find(u.id)
		if slot >= 0:
			var ang: float = TAU * float(slot) / float(here.unit_ids.size())
			target.x += cos(ang) * 0.23
			target.z += sin(ang) * 0.23
	var key: int = u.id
	var cur: Vector3 = target
	if _disp_pos.has(key):
		cur = (_disp_pos[key] as Vector3).lerp(target, clampf(delta * 7.0, 0.0, 1.0))
	_disp_pos[key] = cur
	node.position = cur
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


## Визуальный сдвиг колониста на клетке здания (не меняет u.cell/симуляцию).
func _unit_cell_offset(sid: int, cell: Vector2i) -> Vector3:
	if cell.x < 0 or cell.y < 0:
		return Vector3.ZERO
	var k: String = "%d:%d:%d" % [sid, cell.x, cell.y]
	if _building_cells.has(k):
		return ColonyArt.unit_offset(String(_building_cells[k]))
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

## Экранная позиция фигурки юнита (для рамки выделения в 3D).
func unit_screen_pos(uid: int) -> Vector2:
	var n: Node3D = _unit_nodes.get(uid) as Node3D
	if n == null or _cam == null:
		return Vector2(-1000000.0, -1000000.0)
	return _cam.unproject_position(n.position + Vector3(0.0, 0.35, 0.0))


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
	return Rect2(top.x - half_w, top_y, half_w * 2.0, maxf(bottom_y - top_y, 8.0))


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
		out.append(_cam.unproject_position(cw + local + Vector3(0.0, top_y, 0.0)))
	return out


## Показать/скрыть названия жил (Label3D «Железо»/«Уголь»…), не трогая кристаллы.
func set_resource_labels_visible(flag: bool) -> void:
	resource_labels_visible = flag
	# Занятые рудником/истощённые клетки остаются без надписи даже при flag=true.
	_refresh_resource_labels(_world_ref)


## Этап D: показать/скрыть проекцию стройки. valid=false — красный призрак (нельзя ставить).
func set_build_preview(type_id: String, cell: Vector2i, valid: bool) -> void:
	if _build_ghost == null:
		return
	if type_id == "" or cell.x < 0 or _pick_sector == null or _built_data == null:
		_build_ghost.visible = false
		return
	if not _in_island(_pick_sector, cell.x, cell.y) or _pick_sector.cell_at_vec(cell) == null:
		_build_ghost.visible = false
		return
	var key: String = "%s:%s" % [type_id, "ok" if valid else "bad"]
	if key != _ghost_key:
		for old: Node in _build_ghost.get_children():
			_build_ghost.remove_child(old)
			old.queue_free()
		# Призрак стройки — полная модель здания в полупрозрачной зелёной/красной заливке:
		# так игрок видит, что именно и куда ставит (раньше был общий домик/плита).
		var preview: Node3D = _make_building_mesh(type_id, true)
		_tint_ghost(preview, valid)
		_build_ghost.add_child(preview)
		_ghost_key = key
	var h: float = _column_h(_pick_sector, cell.x, cell.y, _built_data)
	_build_ghost.position = _world_of(float(cell.x), float(cell.y)) - _mid + Vector3(0.0, h * STEP + 0.035, 0.0)
	_build_ghost.visible = true


func clear_build_preview() -> void:
	if _build_ghost != null:
		_build_ghost.visible = false


## Этап D: голубое кольцо вокруг выбранного здания (0 — снять выделение).
func set_selected_building(world: WorldState, building_id: int) -> void:
	if _building_ring == null:
		return
	var b: Building = world.get_building(building_id)
	if b == null or b.sector_id != _built_sid or _built_data == null:
		_building_ring.visible = false
		return
	var c: SectorCell = _pick_sector.cell_at_vec(b.cell) if _pick_sector != null else null
	var h: float = _column_h(_pick_sector, b.cell.x, b.cell.y, _built_data) if _pick_sector != null else 1.0
	var w: Vector3 = _world_of(float(b.cell.x), float(b.cell.y)) - _mid
	_building_ring.position = Vector3(w.x, h * STEP + 0.07, w.z)
	_building_ring.visible = true


func _tint_ghost(node: Node, valid: bool) -> void:
	for child: Node in node.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi != null:
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.albedo_color = Color("7dffb0") if valid else Color("ff6b6b")
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color.a = 0.62
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = mat
		_tint_ghost(child, valid)


func pick_cell(pos: Vector2) -> Vector2i:
	if _cam == null or _pick_sector == null:
		return Vector2i(-1, -1)
	var org: Vector3 = _cam.project_ray_origin(pos)
	var dir: Vector3 = _cam.project_ray_normal(pos)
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

func unit_at(pos: Vector2) -> int:
	if _cam == null:
		return -1
	var best: int = -1
	var best_d: float = 1e9
	for uid: int in _unit_nodes:
		var n: Node3D = _unit_nodes[uid] as Node3D
		if n == null:
			continue
		var sp: Vector2 = _cam.unproject_position(n.position + Vector3(0.0, 0.35, 0.0))
		var d: float = pos.distance_squared_to(sp)
		if d < 1000.0 and d < best_d:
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
