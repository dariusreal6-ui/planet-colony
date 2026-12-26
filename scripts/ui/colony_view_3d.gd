extends SubViewport
## Истинный 3D-вид поселения: гексы-колонны по высотам terrain.json, постройки
## колонии и юниты-меши. Позиции юнитов берутся из симуляции (WorldState.units +
## дробная позиция из game_screen._unit_screen_pos), поэтому голод, навыки и
## приказы остаются в основной симуляции — вид только отображает состояние.

const R: float = 1.0
const HEXW: float = 1.7320508
const STEP: float = 0.55
const BOTTOM: float = -0.3
## Этап D: крышка шире колонны на 3.5%, чтобы в узле трёх гексов не оставалось щели до моря.
const CAP_RADIUS: float = 1.035
## Процедурные модели зданий/колонистов (scripts/ui/colony_models.gd). Ссылаемся
## через preload, а не на глобальное имя класса: так вид работает и без перескана
## кэша class_name (headless-тесты, свежий клон).
const ColonyArt = preload("res://scripts/ui/colony_models.gd")
## Атмосфера вида: свет/тени по суткам, погода (дождь/снег/туман), облака при отдалении.
const WorldAtmosphereScript = preload("res://scripts/ui/world_atmosphere.gd")
## Процедурные материалы/текстуры гекс-плиток, вода и мелкие детали поверхности.
const PlanetTiles = preload("res://scripts/ui/planet_tiles.gd")

## Тона хвои для трёх ярусов деревьев (нижний тёмный → светлая макушка).
const TREE_TONES: Array = [
	{"dark": Color("1f4529"), "mid": Color("295a31"), "top": Color("3b7339")},
	{"dark": Color("21492a"), "mid": Color("2d6031"), "top": Color("40793b")},
	{"dark": Color("1d4127"), "mid": Color("275432"), "top": Color("356d38")},
]
const ROCK_TONES: Array[Color] = [Color("7f8088"), Color("74767d")]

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
## Этап R: стартовый масштаб крупнее — гексы колонии занимают больше экрана.
var _zoom: float = 13.5
var _az: float = 0.7853982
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

## Широкая крышка: перекрывает щели в стыках трёх гексов (радиус > колонки).
## Теперь это бевел-меш из PlanetTiles: плоский верх + скошенная тёмная кромка.
var _cap_geo: Mesh = null

func _cap_mesh() -> Mesh:
	if _cap_geo == null:
		_cap_geo = PlanetTiles.cap_mesh()
	return _cap_geo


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
			_add_column(x, y, c, cw, data)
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
				_add_column(nx, ny, nc, nw, data)
	_build_ground_details()
	_place_camera()
	if _atmosphere != null:
		_atmosphere.set_world(_mid, _island_radius, _land_tiles)
	_struct_sig = Vector3i(-1, -1, -1)
	_sync_structures(session.world, sid)

func _add_column(x: int, y: int, c: SectorCell, w: Vector3, data: GameData) -> void:
	var h: float = _column_h_at(x, y, c, data)
	var top_y: float = h * STEP
	var hgt: float = top_y - BOTTOM
	if hgt <= 0.02:
		return
	var v: float = _h2(x, y)
	var water: bool = _is_water(c.terrain)
	var mi := MeshInstance3D.new()
	mi.mesh = _hex_mesh(hgt)
	if water:
		# Анимированная вода: рябь, светлые нити, блики (шейдер в мировых координатах).
		mi.material_override = PlanetTiles.water_material()
	else:
		# Боковина: земля/сухая почва/скала (3 кэшированных материала на семейство).
		var sv: int = int(floor(_h2(x + 17, y + 53) * 3.0)) % 3
		mi.material_override = PlanetTiles.side_material(c.terrain, sv)
	mi.position = Vector3(w.x, BOTTOM + hgt * 0.5, w.z)
	_terrain_root.add_child(mi)
	if not water:
		# y — высота верхушки плитки: нужна атмосфере, чтобы облако на экране
		# оставалось над самой плиткой (а не над её основанием у воды).
		_land_tiles.append(Vector3(w.x, top_y, w.z))
		var cap := MeshInstance3D.new()
		cap.mesh = _cap_mesh()
		# Верх: процедурная текстура травы/леса/земли/камня + мягкий бевел-шов.
		# Материал выбирается из 3 кэшированных оттенков по детерминированному хэшу.
		var tv: int = int(floor(_h2(x + 91, y + 37) * 3.0)) % 3
		cap.material_override = PlanetTiles.top_material(c.terrain, tv)
		# Небольшой детерминированный разброс высоты (±0.0015) не даёт копланарным
		# перекрытиям крышек мерцать, но остаётся меньше их толщины и не открывает щелей.
		cap.position = Vector3(w.x, top_y + 0.028 + (_h2(x * 13, y * 7) - 0.5) * 0.003, w.z)
		_terrain_root.add_child(cap)
		_queue_ground_details(c, w, top_y, tv)
	if c.resource != "" and c.amount > 0.0:
		_add_resource(c, w, top_y, v)

func _column_h_at(x: int, y: int, c: SectorCell, data: GameData) -> float:
	if _is_water(c.terrain):
		return 0.0
	if data == null:
		return 1.0
	var te: Dictionary = data.terrain_entry(c.terrain)
	return 1.0 + float(int(te.get("height", 0)))

func _add_resource(c: SectorCell, w: Vector3, top_y: float, v: float) -> void:
	var g := Node3D.new()
	if c.resource.find("wood") >= 0 or c.resource.find("tree") >= 0:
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
	var elev: float = 0.61548
	var az: float = _az
	_cam.size = _zoom
	_cam.position = Vector3(sin(az), 0.0, cos(az)) * (cos(elev) * d) + Vector3(0.0, sin(elev) * d, 0.0)
	_cam.look_at(Vector3(0.0, 0.6, 0.0))

## Поворот камеры вокруг острова (стрелки влево/вправо).
func rotate_yaw(delta_rad: float) -> void:
	_az = wrapf(_az + delta_rad, 0.0, TAU)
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
		var cw: Vector3 = _world_of(float(col.cell.x), float(col.cell.y)) - _mid + shift
		var cm := _make_colony_mesh()
		cm.position = Vector3(cw.x, _column_h(cs, col.cell.x, col.cell.y, _built_data) * STEP, cw.z)
		_struct_root.add_child(cm)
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
	return kind == Unit.ORDER_GATHER or kind == Unit.ORDER_BUILD or kind == Unit.ORDER_PRODUCE or kind == Unit.ORDER_MINE or kind == Unit.ORDER_ODD_JOB or kind == Unit.ORDER_TEACH or kind == Unit.ORDER_HAUL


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
