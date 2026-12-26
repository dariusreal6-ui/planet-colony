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

var _cam: Camera3D = null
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
var _pick_sector: Sector = null
var _struct_sig: Vector3i = Vector3i(-1, -1, -1)
var _geo_cache: Dictionary = {}
var _unit_mat: StandardMaterial3D = null
var _head_mat: StandardMaterial3D = null

func _ready() -> void:
	own_world_3d = true
	gui_disable_input = true
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0d1a26")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.82, 0.9)
	env.fog_enabled = true
	env.fog_light_color = Color("0d1a26")
	env.fog_density = 0.008
	env.ambient_light_energy = 0.95
	env_node.environment = env
	add_child(env_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, -30.0, 0.0)
	sun.light_energy = 1.55
	sun.light_color = Color("ffd9a3")
	sun.shadow_enabled = true
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.5
	add_child(sun)
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(500.0, 500.0)
	sea.mesh = plane
	var sea_mat := StandardMaterial3D.new()
	sea_mat.albedo_color = Color("11263b")
	sea_mat.roughness = 0.42
	sea_mat.metalness = 0.06
	sea.material_override = sea_mat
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
	_cam.current = true
	add_child(_cam)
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
var _cap_geo: CylinderMesh = null

func _cap_mesh() -> CylinderMesh:
	if _cap_geo == null:
		var m := CylinderMesh.new()
		m.top_radius = CAP_RADIUS
		m.bottom_radius = CAP_RADIUS
		m.height = 0.05
		m.radial_segments = 6
		_cap_geo = m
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
	_pick_sector = sector
	for c: Node in _terrain_root.get_children():
		c.queue_free()
	var n_island: int = 0
	var acc: Vector3 = Vector3.ZERO
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if _in_island(sector, x, y) and sector.cell_at(x, y) != null:
				acc += _world_of(float(x), float(y))
				n_island += 1
	_mid = (acc / float(maxi(n_island, 1)))
	_mid.y = 0.0
	for y: int in range(sector.height):
		for x: int in range(sector.width):
			if not _in_island(sector, x, y):
				continue
			var c: SectorCell = sector.cell_at(x, y)
			if c == null:
				continue
			_add_column(x, y, c, _world_of(float(x), float(y)) - _mid, data)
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
				_add_column(nx, ny, nc, _world_of(float(nx), float(ny)) - _mid + shift, data)
	_place_camera()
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
		if _water_mat == null:
			_water_mat = StandardMaterial3D.new()
			_water_mat.albedo_color = Color(0.17, 0.36, 0.56, 0.88)
			_water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_water_mat.roughness = 0.22
		_water_mat.metalness = 0.05
		mi.material_override = _water_mat
	else:
		if _side_mat == null:
			_side_mat = StandardMaterial3D.new()
			_side_mat.albedo_color = _vary(Color("63492f"), v, 0.12)
			_side_mat.roughness = 1.0
		else:
			_side_mat = StandardMaterial3D.new()
			_side_mat.albedo_color = _vary(Color("63492f"), v, 0.12)
			_side_mat.roughness = 1.0
		mi.material_override = _side_mat
	mi.position = Vector3(w.x, BOTTOM + hgt * 0.5, w.z)
	_terrain_root.add_child(mi)
	if not water:
		var cap := MeshInstance3D.new()
		cap.mesh = _cap_mesh()
		var cap_mat := StandardMaterial3D.new()
		var te: Dictionary = _built_data.terrain_entry(c.terrain) if _built_data != null else {}
		var base: Color = Color(str(te.get("color", "#8fae5e"))) if te.has("color") else Color("8fae5e")
		cap_mat.albedo_color = _vary(base, _h2(x + 91, y + 37), 0.14)
		cap_mat.roughness = 0.95
		cap.material_override = cap_mat
		# Небольшой детерминированный разброс высоты (±0.0015) не даёт копланарным
		# перекрытиям крышек мерцать, но остаётся меньше их толщины и не открывает щелей.
		cap.position = Vector3(w.x, top_y + 0.028 + (_h2(x * 13, y * 7) - 0.5) * 0.003, w.z)
		_terrain_root.add_child(cap)
	if c.resource != "" and c.amount > 0.0:
		_add_resource(c, w, top_y, v)

var _water_mat: StandardMaterial3D = null
var _side_mat: StandardMaterial3D = null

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
		var trunk := MeshInstance3D.new()
		var tm := CylinderMesh.new()
		tm.top_radius = 0.05
		tm.bottom_radius = 0.07
		tm.height = 0.3
		tm.radial_segments = 6
		var trunk_mat := StandardMaterial3D.new()
		trunk_mat.albedo_color = Color("5d4326")
		trunk.material_override = trunk_mat
		trunk.mesh = tm
		trunk.position.y = 0.15
		var leaf_mat := StandardMaterial3D.new()
		leaf_mat.albedo_color = _vary(Color("2f5d33"), v, 0.09)
		leaf_mat.roughness = 0.95
		var cone1 := MeshInstance3D.new()
		var m1 := CylinderMesh.new()
		m1.top_radius = 0.001
		m1.bottom_radius = 0.34
		m1.height = 0.6
		m1.radial_segments = 7
		m1.material = leaf_mat
		cone1.mesh = m1
		cone1.position.y = 0.52
		var cone2 := MeshInstance3D.new()
		var m2 := CylinderMesh.new()
		m2.top_radius = 0.001
		m2.bottom_radius = 0.22
		m2.height = 0.45
		m2.radial_segments = 7
		m2.material = leaf_mat
		cone2.mesh = m2
		cone2.position.y = 0.95
		g.add_child(trunk)
		g.add_child(cone1)
		g.add_child(cone2)
	elif c.resource.find("iron") >= 0 or c.resource.find("stone") >= 0 or c.resource.find("ore") >= 0:
		var rock := MeshInstance3D.new()
		var rm := SphereMesh.new()
		rm.radius = 0.26
		rm.height = 0.5
		var rock_mat := StandardMaterial3D.new()
		rock_mat.albedo_color = Color("83838c")
		rock_mat.roughness = 1.0
		rock.material_override = rock_mat
		rock.mesh = rm
		rock.position.y = 0.18
		g.add_child(rock)
		# Снежная шапка на камнях холмов и гор — как в html-примере.
		if c.terrain.find("hill") >= 0 or c.terrain.find("mountain") >= 0:
			var snow := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.13
			sm.height = 0.2
			var smat := StandardMaterial3D.new()
			smat.albedo_color = Color("eef2f6")
			smat.roughness = 0.8
			snow.material_override = smat
			snow.mesh = sm
			snow.position = Vector3(0.0, 0.4, 0.0)
			g.add_child(snow)
	else:
		# Прочие ресурсы — золотая жила (октаэдр-стиль: приплюснутый золотой кристалл).
		var nugget := MeshInstance3D.new()
		var nm := SphereMesh.new()
		nm.radius = 0.14
		nm.height = 0.22
		var nmat := StandardMaterial3D.new()
		nmat.albedo_color = Color("d9a43c")
		nmat.metalness = 0.55
		nmat.roughness = 0.35
		nugget.material_override = nmat
		nugget.mesh = nm
		nugget.position.y = 0.16
		g.add_child(nugget)
	g.position = Vector3(w.x, top_y, w.z)
	_terrain_root.add_child(g)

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
	for cid: int in world.colonies:
		var col0: Colony = world.colonies[cid] as Colony
		if col0 != null and visible_sectors.has(col0.sector_id):
			n_colonies += 1
			n_buildings += col0.buildings.size()
			for eb: Building in col0.buildings:
				if eb != null and eb.exhausted:
					n_exhausted += 1
	var sig := Vector3i(n_colonies, n_buildings, n_exhausted)
	if sig == _struct_sig:
		_update_progress_labels(world)
		return
	_struct_sig = sig
	_progress_labels.clear()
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
			var lbl: Label3D = Label3D.new()
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.no_depth_test = true
			lbl.font_size = 42
			lbl.pixel_size = 0.0042
			lbl.outline_size = 12
			lbl.outline_modulate = Color("14202c")
			lbl.modulate = Color("ffe28a")
			lbl.position = Vector3(bw.x, _column_h(cs, b.cell.x, b.cell.y, _built_data) * STEP + 0.95, bw.z)
			_struct_root.add_child(lbl)
			_progress_labels[b.id] = lbl
	_update_progress_labels(world)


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
			lbl.text = "Добыча %d%%" % pct_m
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
	var g := Node3D.new()
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.9, 0.45, 0.9)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("9a7b52")
	base.material_override = mat
	base.mesh = bm
	base.position.y = 0.22
	var roof := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.001
	rm.bottom_radius = 0.78
	rm.height = 0.42
	rm.radial_segments = 4
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color("8c4630")
	rmat.roughness = 0.9
	roof.material_override = rmat
	roof.mesh = rm
	roof.position.y = 0.65
	roof.rotation_degrees.y = 45.0
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.02
	pm.bottom_radius = 0.02
	pm.height = 0.55
	pm.radial_segments = 6
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color("5d4326")
	pole.material_override = pmat
	pole.mesh = pm
	pole.position = Vector3(0.36, 0.9, 0.36)
	var flag := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(0.22, 0.12, 0.02)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color("d9a43c")
	flag.material_override = fmat
	flag.mesh = fm
	flag.position = Vector3(0.47, 1.05, 0.36)
	g.add_child(base)
	g.add_child(roof)
	g.add_child(pole)
	g.add_child(flag)
	return g

func _make_building_mesh(type_id: String, complete: bool) -> Node3D:
	var g := Node3D.new()
	if type_id.find("farm") >= 0:
		var soil := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.78, 0.1, 0.78)
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color("8a6b3f") if complete else Color("d9a43c")
		if not complete:
			smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			smat.albedo_color.a = 0.5
		soil.material_override = smat
		soil.mesh = sm
		soil.position.y = 0.05
		g.add_child(soil)
		if complete:
			var crop := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(0.6, 0.12, 0.6)
			var cmat := StandardMaterial3D.new()
			cmat.albedo_color = Color("c9b23c")
			crop.material_override = cmat
			crop.mesh = cm
			crop.position.y = 0.15
			g.add_child(crop)
		return g
	var walls := MeshInstance3D.new()
	var wm := BoxMesh.new()
	wm.size = Vector3(0.5, 0.32, 0.5)
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color("b08d5f") if complete else Color("d9a43c")
	if not complete:
		wmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wmat.albedo_color.a = 0.5
	walls.material_override = wmat
	walls.mesh = wm
	walls.position.y = 0.16
	g.add_child(walls)
	if complete:
		var roof := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.001
		rm.bottom_radius = 0.45
		rm.height = 0.3
		rm.radial_segments = 4
		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color("9d4b34")
		roof.material_override = rmat
		roof.mesh = rm
		roof.position.y = 0.47
		roof.rotation_degrees.y = 45.0
		g.add_child(roof)
	return g

func _make_unit_node() -> Node3D:
	var g := Node3D.new()
	var body := MeshInstance3D.new()
	var bm := CapsuleMesh.new()
	bm.radius = 0.14
	bm.height = 0.55
	body.mesh = bm
	body.material_override = _unit_mat
	body.position.y = 0.3
	var head := MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.1
	hm.height = 0.2
	head.mesh = hm
	head.material_override = _head_mat
	head.position.y = 0.66
	g.add_child(body)
	g.add_child(head)
	return g

func sync_units(screen, world: WorldState, sid: int, selected: Array, delta: float = 0.016) -> void:
	if _built_sid != sid:
		rebuild(screen.session, sid, screen.data)
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	_pick_sector = sector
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
	_sync_structures(world, sid)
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
	var frac: float = clampf(u.move_progress, 0.0, 1.0) if u.is_moving() else 0.0
	var world_ref: WorldState = screen.session.world if screen != null and screen.session != null else null
	var us: Sector = world_ref.get_sector(u.sector_id) if world_ref != null else sector
	if us == null:
		us = sector
	var shift: Vector3 = _sector_shift(world_ref, u.sector_id) if world_ref != null else Vector3.ZERO
	var h0: float = _column_h(us, u.cell.x, u.cell.y, _built_data)
	# Этап D: интерполируем МИРОВЫЕ координаты между центром текущего гекса и следующего.
	# Раньше x,z стояли в центре текущего гекса до входа в следующий — фигурка «перескакивала».
	var wa: Vector3 = _world_of(float(u.cell.x), float(u.cell.y)) - _mid + shift
	var target: Vector3 = Vector3(wa.x, h0 * STEP, wa.z)
	if u.is_moving():
		var nc: Vector2i = u.next_cell()
		var wb: Vector3 = _world_of(float(nc.x), float(nc.y)) - _mid + shift
		var h1: float = _column_h(us, nc.x, nc.y, _built_data)
		target = Vector3(lerpf(wa.x, wb.x, frac), lerpf(h0, h1, frac) * STEP, lerpf(wa.z, wb.z, frac))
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
	# Лёгкий «шаг» в такт движению — маскирует дискретные тики симуляции.
	if u.is_moving():
		node.position.y += absf(sin(float(Time.get_ticks_msec()) * 0.009 + float(key % 10) * 1.7)) * 0.05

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
		var preview: Node3D = _make_building_mesh(type_id, false)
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
