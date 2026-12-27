class_name ColonyModels
extends RefCounted
## Процедурная low-poly графика для ColonyView3D: узнаваемые здания по type_id,
## колонисты с одеждой/головными уборами по роли, груз в руках, кольцо боя и «Zzz».
## Всё — только визуал: никаких изменений состояния симуляции и никакой физики.
##
## Модуль намеренно не зависит от сцены: строит Node3D-иерархии из примитивов
## (BoxMesh/CylinderMesh/SphereMesh/PrismMesh/TorusMesh/CapsuleMesh) и общих
## кэшированных материалов. Материалы никогда не мутируются после создания,
## поэтому _tint_exhausted()/_tint_ghost() в ColonyView3D могут безопасно
## подменять material_override каждому мешу (в т.ч. вложенному).

# ---------------------------------------------------------------- палитра

## c — albedo (hex), r — roughness, m — metalness, e/ee — emission, u — unshaded, a — alpha.
static var PALETTE: Dictionary = {
	# камень и стройка
	"stone": {"c": "6c6d66", "r": 0.95},
	"stone_dark": {"c": "3e4244", "r": 0.95},
	"stone_light": {"c": "8f8b7b", "r": 0.9},
	"plaster": {"c": "a89373", "r": 0.9},
	"cream": {"c": "c0b08e", "r": 0.85},
	"rock": {"c": "4d5055", "r": 0.98},
	"ice": {"c": "d8e5ec", "r": 0.62},
	"teal": {"c": "2f7b8a", "r": 0.6},
	"teal_light": {"c": "6bcbd8", "r": 0.5},
	"steel_blue": {"c": "3f607d", "r": 0.7},
	# дерево и крыши
	"wood": {"c": "57402a", "r": 0.9},
	"wood_dark": {"c": "30231a", "r": 0.9},
	"wood_light": {"c": "7c5f3f", "r": 0.85},
	"brick": {"c": "684536", "r": 0.9},
	"brick_dark": {"c": "443027", "r": 0.92},
	"roof_red": {"c": "763226", "r": 0.82},
	"roof_red_dark": {"c": "4e231d", "r": 0.85},
	"roof_slate": {"c": "262e36", "r": 0.72, "m": 0.15},
	"roof_cream": {"c": "8f8775", "r": 0.85},
	"red_barn": {"c": "6f3028", "r": 0.88},
	"copper_roof": {"c": "365d58", "r": 0.55, "m": 0.35},
	"solar": {"c": "233e63", "r": 0.3, "m": 0.5},
	# окна, огонь, свет
	"window": {"c": "f0c477", "r": 0.35, "e": "ffb24a", "ee": 0.7},
	"window_cool": {"c": "d8b273", "r": 0.35, "e": "ffc16a", "ee": 0.45},
	"window_dark": {"c": "182026", "r": 0.35},
	"black": {"c": "07090b", "r": 1.0, "u": true},
	"void": {"c": "05070a", "r": 1.0, "u": true},
	"forge": {"c": "f29a48", "r": 0.4, "e": "ff7d28", "ee": 1.3, "u": true},
	"forge_dark": {"c": "2b1b14", "r": 0.95},
	"beacon": {"c": "ff5a45", "r": 0.4, "e": "ff3b25", "ee": 1.2, "u": true},
	"lamp": {"c": "f3d998", "r": 0.4, "e": "ffc86a", "ee": 1.0, "u": true},
	"smoke": {"c": "c8d6df", "r": 1.0, "a": 0.36, "u": true},
	# металлы
	"metal": {"c": "98a3ad", "r": 0.45, "m": 0.55},
	"metal_dark": {"c": "4e5860", "r": 0.55, "m": 0.45},
	"metal_light": {"c": "c2ccd4", "r": 0.38, "m": 0.6},
	"steel": {"c": "5c6973", "r": 0.55, "m": 0.45},
	"brass": {"c": "c9a24d", "r": 0.38, "m": 0.55},
	"gold": {"c": "e3b641", "r": 0.32, "m": 0.55},
	# ферма
	"soil": {"c": "463323", "r": 1.0},
	"soil_dark": {"c": "33261b", "r": 1.0},
	"leaf": {"c": "3b5731", "r": 0.95},
	"leaf_dark": {"c": "243a25", "r": 0.95},
	"crop_gold": {"c": "d9b54a", "r": 0.9},
	"crop_green": {"c": "79b449", "r": 0.9},
	"crop_pumpkin": {"c": "d9802f", "r": 0.85},
	"hay": {"c": "a58a52", "r": 0.95},
	# новые производства и дикая природа
	"berry_red": {"c": "9c3033", "r": 0.45},
	"berry_blue": {"c": "38477f", "r": 0.45},
	"berry_dark": {"c": "7c2b35", "r": 0.55},
	"hide": {"c": "c9b18b", "r": 0.95},
	"hide_dark": {"c": "8e7352", "r": 0.95},
	"meat": {"c": "a84a44", "r": 0.8},
	"fur": {"c": "5c4d3d", "r": 0.95},
	"fur_dark": {"c": "2f2821", "r": 0.95},
	"hare_fur": {"c": "6b5b47", "r": 0.96},
	"hare_belly": {"c": "a39379", "r": 0.96},
	"hare_dark": {"c": "3a2f25", "r": 0.97},
	"hare_tip": {"c": "1d1712", "r": 0.98},
	"hare_eye": {"c": "d99a3a", "r": 0.3, "e": "d08a30", "ee": 0.55},
	"water": {"c": "4a8da8", "r": 0.25, "m": 0.1},
	"copper": {"c": "c07840", "r": 0.4, "m": 0.5},
	"cloth_red": {"c": "b8483d", "r": 0.9},
	"cloth_blue": {"c": "42618f", "r": 0.9},
	"cream_cloth": {"c": "e9dcc2", "r": 0.9},
	# стройплощадка
	"site_slab": {"c": "d9a43c", "r": 0.85, "a": 0.5},
	"site_wood": {"c": "c79a3c", "r": 0.85},
	"site_plank": {"c": "d9b45c", "r": 0.85},
	# одежда колонистов
	"boot": {"c": "262b31", "r": 0.9},
	"leather": {"c": "5d4029", "r": 0.9},
	"blue_cloth": {"c": "34537a", "r": 0.82},
	"navy": {"c": "253346", "r": 0.85},
	"rust_orange": {"c": "ae5932", "r": 0.85},
	"highvis": {"c": "d4b04a", "r": 0.65},
	"olive": {"c": "4a5b38", "r": 0.9},
	"brown_cloth": {"c": "634a33", "r": 0.9},
	"white": {"c": "d2cdbd", "r": 0.85},
	"white_coat": {"c": "cbc3ae", "r": 0.8},
	"apron": {"c": "9e7449", "r": 0.9},
	"apron_red": {"c": "b84a3f", "r": 0.85},
	"medic_teal": {"c": "3c9697", "r": 0.8},
	"armor": {"c": "77858f", "r": 0.5, "m": 0.45},
	"armor_light": {"c": "b8c3cb", "r": 0.35, "m": 0.6},
	"tabard_red": {"c": "a63c35", "r": 0.85},
	"plume_red": {"c": "e25746", "r": 0.8},
	"straw": {"c": "e5c77b", "r": 0.95},
	"straw_dark": {"c": "c8a65a", "r": 0.95},
	"cap_brown": {"c": "5f4431", "r": 0.9},
	"cap_white": {"c": "e9e7de", "r": 0.85},
	"backpack": {"c": "6b5438", "r": 0.9},
	"bedroll": {"c": "c9b184", "r": 0.9},
	"hardhat": {"c": "f2b730", "r": 0.65},
	"blade": {"c": "dbe2ea", "r": 0.22, "m": 0.7},
	"eye": {"c": "1a2026", "r": 0.5},
	"glasses": {"c": "1b2730", "r": 0.3, "m": 0.3},
	"combat_ring": {"c": "ff7a3a", "r": 0.5, "u": true},
	# груз в руках
	"cargo_wood": {"c": "8a5d36", "r": 0.9},
	"cargo_planks": {"c": "bd945a", "r": 0.85},
	"cargo_ingot": {"c": "b9c4ce", "r": 0.35, "m": 0.55},
	"cargo_gold": {"c": "e3b641", "r": 0.32, "m": 0.55},
	"cargo_ore": {"c": "7f848c", "r": 0.8, "m": 0.25},
	"cargo_crate": {"c": "8f6a40", "r": 0.9},
	"cargo_food": {"c": "c88a3f", "r": 0.85},
	"cargo_research_blue": {"c": "5f9be8", "r": 0.6},
	"paper": {"c": "f0ead8", "r": 0.9},
}

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}

## Оттенки кожи и волос — детерминированно по id колониста (индивидуальность без Data).
static var SKIN_TONES: Array[Color] = [Color("e9c29b"), Color("d8a67d"), Color("bd855c"), Color("95643f")]
static var HAIR_TONES: Array[Color] = [Color("3a2a1d"), Color("6b4a2d"), Color("a07a45"), Color("c9b184"), Color("8a3d2c")]

## Порядок ролей для «быстрого старта» (data/work_priorities.json -> quick_start).
const QUICK_ROLES: Array[String] = ["builder", "farmer", "scientist"]

# ---------------------------------------------------------------- роли

static func _work_skill(work_type: String) -> String:
	match work_type:
		"construction": return "construction"
		"research": return "intellectual"
		"mining": return "mining"
		"plants": return "plants"
		"animals": return "animals"
		"crafting": return "crafting"
		"cooking": return "cooking"
		"medicine": return "medicine"
		"haul": return "social"
	return ""

static func _role_for_work(work_type: String) -> String:
	match work_type:
		"construction": return "builder"
		"research": return "scientist"
		"mining": return "miner"
		"plants", "animals": return "farmer"
		"crafting": return "artisan"
		"cooking": return "cook"
		"medicine": return "medic"
		"haul": return "porter"
	return "settler"

## Основная роль колониста для внешнего вида.
##  - воин: ТОЛЬКО реально надетые оружие/броня из экипировки;
##  - боевой приказ (ORDER_ATTACK / ORDER_ATTACK_MOVE) и in_combat НЕ переодевают:
##    шахтёр/строитель/учёный в бою остаются в своей рабочей одежде, бой показывают
##    боевая стойка и кольцо в ColonyView3D (это только визуал, роль не меняется);
##  - иначе — работа с наибольшим приоритетом (>0), при равенстве — по навыку;
##  - приоритеты все нули (старт игры) — тот же ролевой шаблон, что у «Быстрого старта»:
##    индекс колониста среди своих (0 — строитель, 1 — фермер, 2 — учёный);
##  - шлем шахтёра в экипировке — шахтёр; иначе детерминированный запас по id.
## in_combat сюда НЕ входит: он ставится/снимается каждый тик боя, а переодевать
## модель на каждом тике нельзя. Бой подсвечивается кольцом в ColonyView3D.
static func role_for_unit(u: Unit, quick_index: int = -1) -> String:
	if u == null:
		return "settler"
	var eq: Dictionary = u.equipment if u.equipment != null else {}
	var weapon: String = String(eq.get("weapon", ""))
	var armour: String = String(eq.get("armour", ""))
	if weapon != "" or armour != "":
		return "warrior"
	var best: String = ""
	var best_val: int = 0
	var best_skill: int = -1
	for wt: String in ["construction", "research", "mining", "plants", "crafting", "cooking", "medicine", "animals", "haul"]:
		var v: int = u.priority_of(wt)
		if v <= 0:
			continue
		var sk: int = u.skill_level(_work_skill(wt))
		if v > best_val or (v == best_val and sk > best_skill):
			best = wt
			best_val = v
			best_skill = sk
	if best != "":
		return _role_for_work(best)
	if String(eq.get("headwear", "")) == "mining_helmet":
		return "miner"
	if quick_index >= 0:
		return QUICK_ROLES[quick_index % QUICK_ROLES.size()]
	return QUICK_ROLES[int(absi(u.id)) % QUICK_ROLES.size()]

# ---------------------------------------------------------------- материалы и примитивы

static func _m(key: String) -> StandardMaterial3D:
	var got: Variant = _mats.get(key)
	if got != null:
		return got as StandardMaterial3D
	var d: Dictionary = PALETTE.get(key, {}) as Dictionary
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(str(d.get("c", "c0c0c0")))
	mat.roughness = float(d.get("r", 0.85))
	mat.metalness = float(d.get("m", 0.0))
	if d.has("e"):
		mat.emission_enabled = true
		mat.emission = Color(str(d["e"]))
		mat.emission_energy_multiplier = float(d.get("ee", 0.8))
	if bool(d.get("u", false)):
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if d.has("a"):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = float(d["a"])
	_mats[key] = mat
	return mat

## Динамический материал (цвет ресурса/кожи/волос) с тем же кэшем.
static func _cm(color: Color, tag: String, roughness: float = 0.85, metalness: float = 0.0) -> String:
	var key: String = "dyn|%s|%s|%.2f|%.2f" % [tag, color.to_html(false), roughness, metalness]
	if not _mats.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = roughness
		mat.metalness = metalness
		_mats[key] = mat
	return key

static func _box_mesh(size: Vector3) -> BoxMesh:
	var key: String = "box|%.3f|%.3f|%.3f" % [size.x, size.y, size.z]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as BoxMesh
	var m := BoxMesh.new()
	m.size = size
	_meshes[key] = m
	return m

static func _cyl_mesh(top_r: float, bottom_r: float, height: float, segments: int) -> CylinderMesh:
	var key: String = "cyl|%.3f|%.3f|%.3f|%d" % [top_r, bottom_r, height, segments]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as CylinderMesh
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = maxi(segments, 3)
	m.rings = 1
	_meshes[key] = m
	return m

static func _sphere_mesh(radius: float, height: float, segments: int, rings: int) -> SphereMesh:
	var key: String = "sph|%.3f|%.3f|%d|%d" % [radius, height, segments, rings]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as SphereMesh
	var m := SphereMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = maxi(segments, 4)
	m.rings = maxi(rings, 2)
	_meshes[key] = m
	return m

static func _prism_mesh(size: Vector3) -> PrismMesh:
	var key: String = "prism|%.3f|%.3f|%.3f" % [size.x, size.y, size.z]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as PrismMesh
	var m := PrismMesh.new()
	m.size = size
	m.left_to_right = 0.5
	_meshes[key] = m
	return m

static func _torus_mesh(inner: float, outer: float) -> TorusMesh:
	var key: String = "torus|%.3f|%.3f" % [inner, outer]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as TorusMesh
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 20
	m.ring_segments = 8
	_meshes[key] = m
	return m

static func _capsule_mesh(radius: float, height: float, segments: int = 10, rings: int = 5) -> CapsuleMesh:
	var key: String = "cap|%.3f|%.3f|%d|%d" % [radius, height, segments, rings]
	var got: Variant = _meshes.get(key)
	if got != null:
		return got as CapsuleMesh
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = segments
	m.rings = rings
	_meshes[key] = m
	return m

static func _mi(parent: Node3D, mesh: Mesh, mat: String, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _m(mat)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	if node_name != "":
		mi.name = node_name
	parent.add_child(mi)
	return mi

static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: String, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	return _mi(parent, _box_mesh(size), mat, pos, rot_deg, node_name)

static func _cyl(parent: Node3D, top_radius: float, bottom_radius: float, height: float, pos: Vector3, mat: String, segments: int = 8, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	return _mi(parent, _cyl_mesh(top_radius, bottom_radius, height, segments), mat, pos, rot_deg, node_name)

static func _sphere(parent: Node3D, radius: float, height: float, pos: Vector3, mat: String, segments: int = 10, rings: int = 6, node_name: String = "") -> MeshInstance3D:
	return _mi(parent, _sphere_mesh(radius, height, segments, rings), mat, pos, Vector3.ZERO, node_name)

static func _prism(parent: Node3D, size: Vector3, pos: Vector3, rot_deg: Vector3, mat: String, node_name: String = "") -> MeshInstance3D:
	return _mi(parent, _prism_mesh(size), mat, pos, rot_deg, node_name)

static func _torus(parent: Node3D, inner: float, outer: float, pos: Vector3, mat: String, rot_deg: Vector3 = Vector3.ZERO, node_name: String = "") -> MeshInstance3D:
	return _mi(parent, _torus_mesh(inner, outer), mat, pos, rot_deg, node_name)

static func _orient_y(mi: Node3D, dir: Vector3) -> void:
	if dir.length_squared() < 0.000001:
		return
	var up: Vector3 = dir.normalized()
	if up.dot(Vector3.UP) < -0.9999:
		mi.quaternion = Quaternion(Vector3.RIGHT, PI)
	else:
		mi.quaternion = Quaternion(Vector3.UP, up)

## Брус/балка/трос: коробка с длинной осью Y, натянутая между двумя точками.
static func _beam(parent: Node3D, a: Vector3, b: Vector3, thickness: float, mat: String, node_name: String = "") -> MeshInstance3D:
	var d: Vector3 = b - a
	var length: float = d.length()
	if length < 0.0005:
		return null
	var mi: MeshInstance3D = _box(parent, Vector3(thickness, length, thickness), (a + b) * 0.5, mat, Vector3.ZERO, node_name)
	_orient_y(mi, d)
	return mi

## Труба/кабель: цилиндр между двумя точками.
static func _pipe(parent: Node3D, a: Vector3, b: Vector3, radius: float, mat: String, segments: int = 8, node_name: String = "") -> MeshInstance3D:
	var d: Vector3 = b - a
	var length: float = d.length()
	if length < 0.0005:
		return null
	var mi: MeshInstance3D = _cyl(parent, radius, radius, length, (a + b) * 0.5, mat, segments, Vector3.ZERO, node_name)
	_orient_y(mi, d)
	return mi

## Окно с рамой, стеклом и переплётом. center — на плоскости стены; face: z/x/nz/nx — нормаль наружу.
static func _add_window(parent: Node3D, center: Vector3, size: Vector2, face: String, frame_mat: String, glass_mat: String, mullion_mat: String) -> void:
	var w: float = size.x
	var h: float = size.y
	var fw: float = 0.055
	var glass_w: float = maxf(w - fw, 0.04)
	var glass_h: float = maxf(h - fw, 0.04)
	match face:
		"z", "nz":
			var sign_z: float = 1.0 if face == "z" else -1.0
			_box(parent, Vector3(w, h, 0.04), center, frame_mat)
			_box(parent, Vector3(glass_w, glass_h, 0.035), center + Vector3(0.0, 0.0, 0.015 * sign_z), glass_mat)
			_box(parent, Vector3(0.018, glass_h, 0.02), center + Vector3(0.0, 0.0, 0.032 * sign_z), mullion_mat)
			_box(parent, Vector3(glass_w, 0.018, 0.02), center + Vector3(0.0, 0.0, 0.032 * sign_z), mullion_mat)
		_:
			var sign_x: float = 1.0 if face == "x" else -1.0
			_box(parent, Vector3(0.04, h, w), center, frame_mat)
			_box(parent, Vector3(0.035, glass_h, glass_w), center + Vector3(0.015 * sign_x, 0.0, 0.0), glass_mat)
			_box(parent, Vector3(0.02, glass_h, 0.018), center + Vector3(0.032 * sign_x, 0.0, 0.0), mullion_mat)
			_box(parent, Vector3(0.02, 0.018, glass_w), center + Vector3(0.032 * sign_x, 0.0, 0.0), mullion_mat)

# ---------------------------------------------------------------- здания

## Высота, на которой ставится Label3D прогресса: над самой высокой частью модели + запас.
static func label_lift(type_id: String) -> float:
	if type_id.find("town_hall") >= 0:
		return 2.18
	if type_id.find("warehouse") >= 0:
		return 1.40
	if type_id.find("exchange") >= 0:
		return 1.46
	if type_id.find("mine") >= 0:
		return 1.88
	if type_id.find("workshop") >= 0:
		return 2.02
	if type_id.find("research") >= 0:
		return 1.74
	if type_id.find("farm") >= 0:
		return 1.52
	if type_id.find("sawmill") >= 0:
		return 1.68
	if type_id.find("hunter") >= 0:
		return 1.62
	if type_id.find("smelter") >= 0:
		return 1.86
	if type_id.find("tailor") >= 0:
		return 1.56
	if type_id.find("cookhouse") >= 0:
		return 1.72
	if type_id.find("tavern") >= 0:
		return 1.96
	return 1.46

## Точка входа/края, куда визуально становится колонист на клетке здания (не влияет на симуляцию).
static func unit_offset(type_id: String) -> Vector3:
	if type_id == "__colony":
		return Vector3(0.50, 0.0, 0.47)
	if type_id.find("mine") >= 0:
		# Справа от вагонетки, у правого края рудника: тёмный вход и вагонетка
		# остаются видимыми, а не закрыты фигуркой шахтёра.
		return Vector3(0.58, 0.0, 0.12)
	if type_id.find("farm") >= 0:
		return Vector3(0.46, 0.0, 0.45)
	return Vector3(0.47, 0.0, 0.46)

## Собрать модель здания. complete=false — стройплощадка (леса + фундамент).
static func build_building(type_id: String, complete: bool) -> Node3D:
	var g := Node3D.new()
	g.name = "Building"
	var t: String = type_id
	if t.find("town_hall") >= 0:
		if not complete:
			_build_site(g, Vector2(0.96, 0.90))
			return g
		return build_colony_hall()
	elif t.find("warehouse") >= 0:
		_build_warehouse(g, complete)
	elif t.find("exchange") >= 0:
		_build_exchange(g, complete)
	elif t.find("mine") >= 0:
		_build_mine(g, complete)
	elif t.find("workshop") >= 0:
		_build_workshop(g, complete)
	elif t.find("research") >= 0:
		_build_archive(g, complete)
	elif t.find("farm") >= 0:
		_build_farm(g, complete)
	elif t.find("sawmill") >= 0:
		_build_sawmill(g, complete)
	elif t.find("hunter") >= 0:
		_build_hunter_hut(g, complete)
	elif t.find("smelter") >= 0:
		_build_smelter(g, complete)
	elif t.find("tailor") >= 0 or t.find("tannery") >= 0:
		_build_tailor(g, complete)
	elif t.find("cookhouse") >= 0 or t.find("kitchen") >= 0:
		_build_cookhouse(g, complete)
	elif t.find("tavern") >= 0:
		_build_tavern(g, complete)
	else:
		# house и любой неизвестный тип — жилой дом (обратная совместимость).
		_build_house(g, complete)
	return g

# ---------------------------------------------------------------- склад и обменный пункт

## Склад: бревенчатый амбар с двускатной крышей, воротами и ящиками у входа.
static func _build_warehouse(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.90, 0.82))
		return
	_box(g, Vector3(0.90, 0.06, 0.80), Vector3(0.0, 0.03, 0.0), "stone_dark")
	_box(g, Vector3(0.82, 0.10, 0.72), Vector3(0.0, 0.085, 0.0), "stone")
	_box(g, Vector3(0.72, 0.40, 0.62), Vector3(0.0, 0.33, 0.0), "wood_light")
	for i: int in range(4):
		_box(g, Vector3(0.76, 0.032, 0.65), Vector3(0.0, 0.18 + 0.09 * float(i), 0.0), "wood_dark")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.065, 0.46, 0.065), Vector3(0.35 * sx, 0.36, 0.30 * sz), "wood_dark")
	_prism(g, Vector3(0.96, 0.30, 0.88), Vector3(0.0, 0.70, 0.0), Vector3(0.0, 90.0, 0.0), "roof_red_dark")
	_box(g, Vector3(0.98, 0.04, 0.07), Vector3(0.0, 0.86, 0.0), "roof_red")
	_box(g, Vector3(0.34, 0.30, 0.045), Vector3(0.0, 0.30, 0.325), "wood_dark")
	_box(g, Vector3(0.27, 0.24, 0.05), Vector3(0.0, 0.29, 0.335), "wood")
	_box(g, Vector3(0.30, 0.04, 0.06), Vector3(0.0, 0.36, 0.345), "metal_dark")
	_box(g, Vector3(0.30, 0.04, 0.06), Vector3(0.0, 0.24, 0.345), "metal_dark")
	_box(g, Vector3(0.05, 0.10, 0.05), Vector3(0.0, 0.50, 0.34), "lamp")
	_box(g, Vector3(0.17, 0.15, 0.16), Vector3(0.42, 0.15, 0.30), "wood_light")
	_box(g, Vector3(0.14, 0.12, 0.13), Vector3(0.43, 0.29, 0.29), "wood")
	_box(g, Vector3(0.16, 0.13, 0.15), Vector3(-0.43, 0.14, 0.29), "wood_light")
	_sphere(g, 0.075, 0.15, Vector3(-0.28, 0.15, 0.34), "cream_cloth", 8, 5)
	_sphere(g, 0.06, 0.12, Vector3(-0.16, 0.13, 0.36), "cream_cloth", 8, 5)


## Обменный пункт: открытый прилавок с навесом, весами и золотыми монетами.
static func _build_exchange(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.86, 0.78))
		return
	_box(g, Vector3(0.90, 0.05, 0.78), Vector3(0.0, 0.025, 0.0), "stone_dark")
	_box(g, Vector3(0.82, 0.09, 0.70), Vector3(0.0, 0.08, 0.0), "stone")
	_box(g, Vector3(0.76, 0.26, 0.34), Vector3(0.0, 0.24, 0.13), "wood_light")
	_box(g, Vector3(0.82, 0.055, 0.40), Vector3(0.0, 0.395, 0.13), "wood_dark")
	for sx: float in [-1.0, 1.0]:
		_box(g, Vector3(0.055, 0.62, 0.055), Vector3(0.38 * sx, 0.52, -0.22), "wood_dark")
		_box(g, Vector3(0.055, 0.34, 0.055), Vector3(0.38 * sx, 0.38, 0.32), "wood_dark")
	_prism(g, Vector3(0.98, 0.24, 0.86), Vector3(0.0, 0.90, 0.02), Vector3(0.0, 90.0, 0.0), "cloth_red")
	_box(g, Vector3(0.98, 0.05, 0.11), Vector3(0.0, 0.82, 0.02), "cream_cloth")
	_box(g, Vector3(0.98, 0.05, 0.11), Vector3(0.0, 0.82, -0.25), "cream_cloth")
	_box(g, Vector3(0.17, 0.11, 0.15), Vector3(-0.27, 0.48, 0.15), "wood")
	_sphere(g, 0.045, 0.075, Vector3(0.02, 0.47, 0.15), "gold", 8, 5)
	_sphere(g, 0.038, 0.065, Vector3(0.11, 0.46, 0.10), "gold", 8, 5)
	_sphere(g, 0.035, 0.06, Vector3(0.13, 0.46, 0.21), "gold", 8, 5)
	_cyl(g, 0.018, 0.018, 0.22, Vector3(0.27, 0.53, 0.14), "metal_dark", 6)
	_box(g, Vector3(0.24, 0.025, 0.035), Vector3(0.27, 0.63, 0.14), "metal")
	_sphere(g, 0.035, 0.05, Vector3(0.16, 0.67, 0.14), "brass", 8, 5)
	_sphere(g, 0.035, 0.05, Vector3(0.38, 0.67, 0.14), "brass", 8, 5)
	_box(g, Vector3(0.34, 0.15, 0.045), Vector3(0.0, 0.67, 0.40), "wood_dark")
	_sphere(g, 0.05, 0.08, Vector3(0.0, 0.67, 0.43), "gold", 8, 5)


# ---------------------------------------------------------------- ратуша колонии

## Центр поселения: каменный цоколь, фахверковый зал с двускатной крышей,
## звонница с колоколом и флагом, крыльцо, окна, знамёна и фонари.
## Строится вместо прежнего «общего домика» в _make_colony_mesh().
static func build_colony_hall() -> Node3D:
	var g := Node3D.new()
	g.name = "ColonyHall"
	# цоколь, площадка и ступени
	_box(g, Vector3(0.96, 0.06, 0.90), Vector3(0.0, 0.03, 0.0), "stone_dark")
	_box(g, Vector3(0.88, 0.10, 0.82), Vector3(0.0, 0.085, 0.0), "stone")
	_box(g, Vector3(0.36, 0.048, 0.14), Vector3(0.0, 0.024, 0.49), "stone_light")
	_box(g, Vector3(0.33, 0.048, 0.12), Vector3(0.0, 0.068, 0.44), "stone")
	# фахверковый зал
	_box(g, Vector3(0.72, 0.46, 0.64), Vector3(0.0, 0.375, 0.0), "plaster")
	_box(g, Vector3(0.76, 0.18, 0.68), Vector3(0.0, 0.205, 0.0), "stone")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.065, 0.50, 0.065), Vector3(0.36 * sx, 0.39, 0.32 * sz), "wood_dark")
			_box(g, Vector3(0.085, 0.06, 0.085), Vector3(0.36 * sx, 0.145, 0.32 * sz), "stone_dark")
	_box(g, Vector3(0.76, 0.055, 0.69), Vector3(0.0, 0.595, 0.0), "wood_dark")
	_box(g, Vector3(0.76, 0.05, 0.69), Vector3(0.0, 0.285, 0.0), "wood_dark")
	_beam(g, Vector3(0.365, 0.31, -0.28), Vector3(0.365, 0.58, 0.02), 0.04, "wood_dark")
	_beam(g, Vector3(-0.365, 0.31, 0.28), Vector3(-0.365, 0.58, -0.02), 0.04, "wood_dark")
	# двускатная крыша
	_prism(g, Vector3(0.94, 0.36, 0.86), Vector3(0.0, 0.80, 0.0), Vector3(0.0, 90.0, 0.0), "roof_red")
	_box(g, Vector3(0.98, 0.045, 0.06), Vector3(0.0, 0.99, 0.0), "roof_red_dark")
	for sz2: float in [-1.0, 1.0]:
		_box(g, Vector3(0.98, 0.04, 0.05), Vector3(0.0, 0.622, 0.435 * sz2), "wood_dark")
	# труба
	_box(g, Vector3(0.11, 0.32, 0.11), Vector3(-0.27, 0.97, -0.16), "brick")
	_box(g, Vector3(0.145, 0.045, 0.145), Vector3(-0.27, 1.145, -0.16), "stone_dark")
	_box(g, Vector3(0.08, 0.028, 0.08), Vector3(-0.27, 1.18, -0.16), "black")
	# звонница над коньком: клетка, проёмы, колокол, шатёр, шпиль и флаг
	_box(g, Vector3(0.27, 0.26, 0.27), Vector3(0.0, 1.07, 0.0), "plaster")
	for sx2: float in [-1.0, 1.0]:
		for sz3: float in [-1.0, 1.0]:
			_box(g, Vector3(0.044, 0.30, 0.044), Vector3(0.12 * sx2, 1.07, 0.12 * sz3), "wood_dark")
	_box(g, Vector3(0.31, 0.05, 0.31), Vector3(0.0, 1.20, 0.0), "wood_dark")
	_box(g, Vector3(0.14, 0.14, 0.04), Vector3(0.0, 1.07, 0.125), "window_dark")
	_box(g, Vector3(0.04, 0.14, 0.14), Vector3(0.125, 1.07, 0.0), "window_dark")
	_box(g, Vector3(0.14, 0.04, 0.14), Vector3(0.0, 1.135, 0.0), "wood_dark")
	_sphere(g, 0.042, 0.085, Vector3(0.0, 1.065, 0.105), "gold", 8, 5)
	_cyl(g, 0.002, 0.25, 0.20, Vector3(0.0, 1.325, 0.0), "roof_red_dark", 4, Vector3(0.0, 45.0, 0.0))
	_cyl(g, 0.018, 0.018, 0.62, Vector3(0.0, 1.63, 0.0), "wood_dark", 6)
	_sphere(g, 0.03, 0.06, Vector3(0.0, 1.955, 0.0), "gold", 8, 5)
	_box(g, Vector3(0.27, 0.15, 0.028), Vector3(0.16, 1.80, 0.0), "gold")
	_box(g, Vector3(0.05, 0.04, 0.03), Vector3(0.0, 1.74, 0.0), "brass")
	# крыльцо: наличник, двустворчатая дверь, ручка, козырёк
	_box(g, Vector3(0.05, 0.38, 0.06), Vector3(-0.145, 0.34, 0.335), "wood_light")
	_box(g, Vector3(0.05, 0.38, 0.06), Vector3(0.145, 0.34, 0.335), "wood_light")
	_box(g, Vector3(0.34, 0.055, 0.065), Vector3(0.0, 0.545, 0.335), "wood_light")
	_box(g, Vector3(0.235, 0.35, 0.045), Vector3(0.0, 0.335, 0.34), "wood_dark")
	_box(g, Vector3(0.018, 0.29, 0.012), Vector3(0.0, 0.33, 0.367), "wood")
	_box(g, Vector3(0.10, 0.17, 0.014), Vector3(-0.062, 0.40, 0.367), "wood")
	_box(g, Vector3(0.10, 0.17, 0.014), Vector3(0.062, 0.40, 0.367), "wood")
	_sphere(g, 0.018, 0.036, Vector3(0.035, 0.31, 0.372), "brass", 8, 5)
	_box(g, Vector3(0.075, 0.075, 0.03), Vector3(0.0, 0.405, 0.365), "window")
	_box(g, Vector3(0.30, 0.035, 0.17), Vector3(0.0, 0.575, 0.405), "roof_red_dark", Vector3(14.0, 0.0, 0.0))
	for sx3: float in [-1.0, 1.0]:
		_beam(g, Vector3(0.145 * sx3, 0.535, 0.37), Vector3(0.145 * sx3, 0.575, 0.405), 0.032, "wood_dark")
	# окна со светом на всех сторонах
	_add_window(g, Vector3(-0.285, 0.40, 0.323), Vector2(0.11, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.285, 0.40, 0.323), Vector2(0.11, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.363, 0.40, -0.16), Vector2(0.15, 0.17), "x", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.363, 0.40, 0.16), Vector2(0.15, 0.17), "x", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(-0.363, 0.40, 0.10), Vector2(0.15, 0.17), "nx", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(-0.363, 0.40, -0.10), Vector2(0.15, 0.17), "nx", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.0, 0.40, -0.322), Vector2(0.18, 0.17), "nz", "wood_light", "window", "wood_dark")
	# знамёна и фонари у входа
	for sx4: float in [-1.0, 1.0]:
		_box(g, Vector3(0.06, 0.19, 0.022), Vector3(0.19 * sx4, 0.45, 0.335), "tabard_red")
		_box(g, Vector3(0.066, 0.03, 0.026), Vector3(0.19 * sx4, 0.535, 0.335), "gold")
		_box(g, Vector3(0.065, 0.03, 0.026), Vector3(0.19 * sx4, 0.365, 0.335), "gold")
		_cyl(g, 0.016, 0.02, 0.36, Vector3(0.30 * sx4, 0.32, 0.43), "wood_dark", 6)
		_box(g, Vector3(0.06, 0.022, 0.06), Vector3(0.30 * sx4, 0.507, 0.43), "metal_dark")
		_sphere(g, 0.028, 0.052, Vector3(0.30 * sx4, 0.478, 0.43), "lamp", 8, 5)
	# кусты у цоколя
	_sphere(g, 0.075, 0.115, Vector3(-0.385, 0.145, 0.37), "leaf", 8, 5)
	_sphere(g, 0.06, 0.10, Vector3(-0.315, 0.12, 0.42), "leaf_dark", 8, 5)
	_sphere(g, 0.07, 0.105, Vector3(0.39, 0.14, 0.33), "leaf", 8, 5)
	return g

# ---------------------------------------------------------------- дом

static func _build_house(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.80, 0.72))
		return
	# цоколь и фундамент
	_box(g, Vector3(0.86, 0.06, 0.78), Vector3(0.0, 0.03, 0.0), "stone_dark")
	_box(g, Vector3(0.79, 0.11, 0.71), Vector3(0.0, 0.085, 0.0), "stone")
	# стены и фахверк
	_box(g, Vector3(0.62, 0.42, 0.56), Vector3(0.0, 0.33, 0.0), "plaster")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.06, 0.44, 0.06), Vector3(0.30 * sx, 0.33, 0.27 * sz), "wood_dark")
			_box(g, Vector3(0.075, 0.045, 0.075), Vector3(0.30 * sx, 0.115, 0.27 * sz), "stone")
	_box(g, Vector3(0.65, 0.045, 0.59), Vector3(0.0, 0.155, 0.0), "wood_dark")
	_box(g, Vector3(0.65, 0.05, 0.59), Vector3(0.0, 0.535, 0.0), "wood_dark")
	# диагональные укосины на боковых стенах (читаются при повороте камеры)
	_beam(g, Vector3(0.318, 0.19, -0.24), Vector3(0.318, 0.50, 0.03), 0.038, "wood_dark")
	_beam(g, Vector3(-0.318, 0.19, 0.24), Vector3(-0.318, 0.50, -0.03), 0.038, "wood_dark")
	# двускатная крыша: конёк вдоль X
	_prism(g, Vector3(0.84, 0.33, 0.78), Vector3(0.0, 0.715, 0.0), Vector3(0.0, 90.0, 0.0), "roof_red")
	_box(g, Vector3(0.87, 0.04, 0.055), Vector3(0.0, 0.885, 0.0), "roof_red_dark")
	for sz: float in [-1.0, 1.0]:
		_box(g, Vector3(0.87, 0.04, 0.05), Vector3(0.0, 0.553, 0.395 * sz), "wood_dark")
	# труба с дымником
	_box(g, Vector3(0.11, 0.32, 0.11), Vector3(-0.19, 0.88, -0.12), "brick")
	_box(g, Vector3(0.145, 0.045, 0.145), Vector3(-0.19, 1.055, -0.12), "stone_dark")
	_box(g, Vector3(0.08, 0.028, 0.08), Vector3(-0.19, 1.092, -0.12), "black")
	# дверь с наличником, ручкой и ступенькой
	_box(g, Vector3(0.04, 0.33, 0.05), Vector3(-0.105, 0.25, 0.30), "wood_light")
	_box(g, Vector3(0.04, 0.33, 0.05), Vector3(0.105, 0.25, 0.30), "wood_light")
	_box(g, Vector3(0.25, 0.045, 0.055), Vector3(0.0, 0.405, 0.30), "wood_light")
	_box(g, Vector3(0.165, 0.275, 0.04), Vector3(0.0, 0.235, 0.30), "wood_dark")
	_box(g, Vector3(0.075, 0.21, 0.012), Vector3(0.0, 0.235, 0.322), "wood")
	_sphere(g, 0.019, 0.038, Vector3(0.048, 0.24, 0.328), "brass", 8, 5)
	_box(g, Vector3(0.27, 0.04, 0.13), Vector3(0.0, 0.025, 0.365), "stone_light")
	# окна со светом на всех сторонах
	_add_window(g, Vector3(-0.215, 0.33, 0.283), Vector2(0.16, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.215, 0.33, 0.283), Vector2(0.16, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.312, 0.33, -0.14), Vector2(0.16, 0.17), "x", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.312, 0.33, 0.14), Vector2(0.16, 0.17), "x", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(-0.312, 0.33, 0.08), Vector2(0.15, 0.16), "nx", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.0, 0.33, -0.283), Vector2(0.15, 0.16), "nz", "wood_light", "window", "wood_dark")
	# кусты у входа
	_sphere(g, 0.07, 0.11, Vector3(-0.255, 0.145, 0.37), "leaf", 8, 5)
	_sphere(g, 0.058, 0.095, Vector3(-0.175, 0.125, 0.385), "leaf_dark", 8, 5)
	_sphere(g, 0.064, 0.10, Vector3(0.245, 0.135, 0.36), "leaf", 8, 5)

## Дымок над трубой: узлы Smoke1..SmokeN, ColonyView3D._animate_structures их качает.
static func _add_smoke(g: Node3D, base: Vector3, n: int = 3) -> void:
	for i: int in range(n):
		var s: MeshInstance3D = _sphere(g, 0.05 + 0.018 * float(i), 0.08 + 0.026 * float(i),
			base + Vector3(0.022 * float(i), 0.085 * float(i), -0.012 * float(i)), "smoke", 8, 5, "Smoke%d" % (i + 1))
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------------------------------------------------------------- лесопилка

static func _build_sawmill(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.92, 0.84))
		return
	_box(g, Vector3(0.92, 0.07, 0.84), Vector3(0.0, 0.035, 0.0), "stone_dark")
	_box(g, Vector3(0.86, 0.045, 0.78), Vector3(0.0, 0.09, 0.0), "wood")
	# открытый навес на столбах
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.065, 0.58, 0.065), Vector3(0.31 * sx, 0.39, 0.28 * sz), "wood_dark")
			_box(g, Vector3(0.085, 0.05, 0.085), Vector3(0.31 * sx, 0.115, 0.28 * sz), "stone")
	_box(g, Vector3(0.74, 0.055, 0.06), Vector3(0.0, 0.68, -0.28), "wood_dark")
	_box(g, Vector3(0.74, 0.055, 0.06), Vector3(0.0, 0.68, 0.28), "wood_dark")
	_prism(g, Vector3(0.86, 0.24, 0.72), Vector3(0.0, 0.82, 0.0), Vector3(0.0, 90.0, 0.0), "roof_slate")
	_box(g, Vector3(0.9, 0.035, 0.055), Vector3(0.0, 0.955, 0.0), "metal_dark")
	# станина и большая дисковая пила (видна спереди)
	_box(g, Vector3(0.16, 0.08, 0.34), Vector3(0.02, 0.35, 0.22), "metal_dark")
	_cyl(g, 0.17, 0.17, 0.035, Vector3(0.02, 0.46, 0.36), "metal_light", 16, Vector3(90.0, 0.0, 0.0))
	for i: int in range(10):
		var a: float = TAU * float(i) / 10.0
		_box(g, Vector3(0.042, 0.052, 0.028), Vector3(0.02 + cos(a) * 0.185, 0.46 + sin(a) * 0.185, 0.36), "steel", Vector3(0.0, 0.0, rad_to_deg(a)))
	_cyl(g, 0.04, 0.04, 0.055, Vector3(0.02, 0.46, 0.36), "brass", 10, Vector3(90.0, 0.0, 0.0))
	_box(g, Vector3(0.5, 0.04, 0.10), Vector3(0.02, 0.32, 0.25), "wood_light")
	# штабель брёвен слева
	for row: int in range(3):
		for col: int in range(2):
			var lp: Vector3 = Vector3(-0.27, 0.155 + float(row) * 0.13, 0.03 + float(col) * 0.16 - 0.04 * float(row))
			_cyl(g, 0.062, 0.068, 0.44, lp, "wood" if (row + col) % 2 == 0 else "wood_light", 8, Vector3(0.0, 0.0, 90.0))
			for e: float in [-1.0, 1.0]:
				_cyl(g, 0.058, 0.058, 0.012, lp + Vector3(0.226 * e, 0.0, 0.0), "wood_light", 8, Vector3(0.0, 0.0, 90.0))
	# штабель досок справа-сзади
	for i2: int in range(4):
		_box(g, Vector3(0.30, 0.035, 0.12), Vector3(0.27, 0.13 + float(i2) * 0.045, -0.28), "wood_light" if i2 % 2 == 0 else "wood", Vector3(0.0, 8.0 * float(i2), 0.0))
	# опилки у пилы
	for i3: int in range(7):
		var ang2: float = float(i3) * 0.9
		_sphere(g, 0.035 + 0.012 * float(i3 % 3), 0.028, Vector3(0.14 + cos(ang2) * 0.2, 0.115, 0.33 + sin(ang2) * 0.11), "straw", 6, 4)
	# водяное колесо/привод (вращается вокруг Z)
	var mount := Node3D.new()
	mount.name = "RotorMount"
	mount.position = Vector3(-0.43, 0.39, 0.10)
	g.add_child(mount)
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	mount.add_child(rotor)
	_cyl(rotor, 0.22, 0.22, 0.055, Vector3.ZERO, "wood", 14, Vector3(90.0, 0.0, 0.0))
	_torus(rotor, 0.205, 0.245, Vector3.ZERO, "metal_dark", Vector3(90.0, 0.0, 0.0))
	for i4: int in range(8):
		var a2: float = TAU * float(i4) / 8.0
		_box(rotor, Vector3(0.045, 0.42, 0.035), Vector3.ZERO, "wood_dark", Vector3(0.0, 0.0, rad_to_deg(a2)))
	_box(g, Vector3(0.16, 0.12, 0.52), Vector3(-0.38, 0.16, 0.12), "wood_dark")
	_box(g, Vector3(0.11, 0.035, 0.48), Vector3(-0.38, 0.225, 0.12), "water")


# ---------------------------------------------------------------- охотничья хижина

static func _build_hunter_hut(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.86, 0.80))
		return
	_box(g, Vector3(0.88, 0.06, 0.80), Vector3(0.0, 0.03, 0.0), "stone_dark")
	_box(g, Vector3(0.82, 0.10, 0.74), Vector3(0.0, 0.08, 0.0), "stone")
	# бревенчатые стены
	_box(g, Vector3(0.68, 0.40, 0.60), Vector3(0.0, 0.32, 0.0), "wood")
	for i: int in range(4):
		var y: float = 0.17 + float(i) * 0.105
		for sz: float in [-1.0, 1.0]:
			_cyl(g, 0.05, 0.05, 0.74, Vector3(0.0, y, 0.32 * sz), "wood_dark" if i % 2 == 0 else "wood", 8, Vector3(0.0, 0.0, 90.0))
		for sx: float in [-1.0, 1.0]:
			_cyl(g, 0.05, 0.05, 0.66, Vector3(0.34 * sx, y, 0.0), "wood_light" if i % 2 == 0 else "wood", 8, Vector3(90.0, 0.0, 0.0))
	_prism(g, Vector3(0.86, 0.30, 0.76), Vector3(0.0, 0.70, 0.0), Vector3(0.0, 90.0, 0.0), "roof_red_dark")
	_box(g, Vector3(0.9, 0.04, 0.055), Vector3(0.0, 0.86, 0.0), "wood_dark")
	# труба из камня
	_box(g, Vector3(0.12, 0.30, 0.12), Vector3(-0.22, 0.85, -0.15), "stone")
	_box(g, Vector3(0.15, 0.045, 0.15), Vector3(-0.22, 1.015, -0.15), "stone_dark")
	_box(g, Vector3(0.08, 0.025, 0.08), Vector3(-0.22, 1.05, -0.15), "black")
	# дверь и тёплое окно
	_box(g, Vector3(0.20, 0.31, 0.035), Vector3(0.05, 0.29, 0.325), "wood_dark")
	_box(g, Vector3(0.045, 0.34, 0.05), Vector3(-0.075, 0.29, 0.33), "wood_light")
	_box(g, Vector3(0.045, 0.34, 0.05), Vector3(0.175, 0.29, 0.33), "wood_light")
	_box(g, Vector3(0.245, 0.045, 0.05), Vector3(0.05, 0.465, 0.33), "wood_light")
	_sphere(g, 0.018, 0.036, Vector3(0.11, 0.29, 0.35), "brass", 8, 5)
	_add_window(g, Vector3(0.26, 0.37, 0.305), Vector2(0.14, 0.15), "z", "wood_light", "window", "wood_dark")
	# растянутая шкура на стене слева от двери
	_box(g, Vector3(0.25, 0.20, 0.025), Vector3(-0.24, 0.36, 0.35), "hide")
	_box(g, Vector3(0.15, 0.12, 0.032), Vector3(-0.24, 0.36, 0.355), "hide_dark")
	for sx2: float in [-1.0, 1.0]:
		for sy2: float in [-1.0, 1.0]:
			_sphere(g, 0.018, 0.03, Vector3(-0.24 + 0.135 * sx2, 0.36 + 0.11 * sy2, 0.36), "wood_light", 6, 4)
	# рога над входом
	_sphere(g, 0.055, 0.075, Vector3(0.05, 0.565, 0.335), "cream", 8, 5)
	_beam(g, Vector3(-0.01, 0.60, 0.34), Vector3(-0.13, 0.74, 0.32), 0.024, "cream")
	_beam(g, Vector3(-0.13, 0.74, 0.32), Vector3(-0.20, 0.81, 0.31), 0.018, "cream")
	_beam(g, Vector3(0.11, 0.60, 0.34), Vector3(0.23, 0.74, 0.32), 0.024, "cream")
	_beam(g, Vector3(0.23, 0.74, 0.32), Vector3(0.30, 0.81, 0.31), 0.018, "cream")
	# сушащееся мясо на раме у правой стены
	for pz: float in [0.20, 0.42]:
		_box(g, Vector3(0.03, 0.34, 0.03), Vector3(0.40, 0.20, pz), "wood")
	_box(g, Vector3(0.035, 0.035, 0.28), Vector3(0.40, 0.38, 0.31), "wood_dark")
	for i3: int in range(3):
		_box(g, Vector3(0.025, 0.13, 0.055), Vector3(0.40, 0.29, 0.23 + float(i3) * 0.075), "meat")
	# костровище с огнём слева спереди
	for i4: int in range(7):
		var a3: float = TAU * float(i4) / 7.0
		_sphere(g, 0.038, 0.055, Vector3(-0.30 + cos(a3) * 0.11, 0.115, 0.34 + sin(a3) * 0.11), "stone", 7, 4)
	_box(g, Vector3(0.16, 0.035, 0.045), Vector3(-0.30, 0.13, 0.34), "wood_dark", Vector3(0.0, 35.0, 0.0))
	_sphere(g, 0.05, 0.11, Vector3(-0.30, 0.20, 0.34), "forge", 8, 5)
	_sphere(g, 0.03, 0.075, Vector3(-0.28, 0.25, 0.34), "lamp", 7, 4)
	# копьё у стены
	_beam(g, Vector3(0.43, 0.10, -0.10), Vector3(0.35, 0.72, -0.14), 0.022, "wood")
	_cyl(g, 0.002, 0.026, 0.09, Vector3(0.345, 0.77, -0.145), "metal_light", 5, Vector3(8.0, 0.0, 8.0))


# ---------------------------------------------------------------- плавильня

static func _build_smelter(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.90, 0.84))
		return
	_box(g, Vector3(0.90, 0.08, 0.82), Vector3(0.0, 0.04, 0.0), "stone_dark")
	_box(g, Vector3(0.84, 0.045, 0.76), Vector3(0.0, 0.10, 0.0), "stone")
	# массивная кирпичная печь
	_box(g, Vector3(0.52, 0.50, 0.48), Vector3(-0.08, 0.375, -0.10), "brick")
	_box(g, Vector3(0.56, 0.075, 0.52), Vector3(-0.08, 0.64, -0.10), "stone_dark")
	_box(g, Vector3(0.36, 0.10, 0.30), Vector3(-0.08, 0.73, -0.10), "brick_dark")
	# труба с дымом
	_box(g, Vector3(0.18, 0.56, 0.18), Vector3(-0.22, 1.00, -0.20), "brick")
	_box(g, Vector3(0.23, 0.05, 0.23), Vector3(-0.22, 1.30, -0.20), "stone_dark")
	_box(g, Vector3(0.13, 0.035, 0.13), Vector3(-0.22, 1.34, -0.20), "black")
	_add_smoke(g, Vector3(-0.22, 1.42, -0.20), 3)
	# открытый горн с оранжевым свечением спереди
	_box(g, Vector3(0.30, 0.23, 0.06), Vector3(-0.08, 0.36, 0.155), "stone_dark")
	_box(g, Vector3(0.24, 0.17, 0.045), Vector3(-0.08, 0.355, 0.185), "forge")
	_box(g, Vector3(0.17, 0.11, 0.03), Vector3(-0.08, 0.36, 0.21), "lamp")
	for sx: float in [-1.0, 1.0]:
		_box(g, Vector3(0.055, 0.25, 0.09), Vector3(-0.08 + 0.165 * sx, 0.36, 0.17), "stone")
	_box(g, Vector3(0.33, 0.055, 0.12), Vector3(-0.08, 0.495, 0.17), "stone_light")
	# тигель/котёл справа
	_cyl(g, 0.115, 0.085, 0.17, Vector3(0.29, 0.24, 0.17), "metal_dark", 10)
	_torus(g, 0.10, 0.135, Vector3(0.29, 0.325, 0.17), "metal_light", Vector3(0.0, 0.0, 0.0))
	_box(g, Vector3(0.025, 0.025, 0.18), Vector3(0.29, 0.34, 0.06), "metal_dark")
	_sphere(g, 0.07, 0.07, Vector3(0.29, 0.33, 0.17), "forge", 8, 4)
	# слитки и куча угля
	for i: int in range(3):
		_box(g, Vector3(0.13, 0.045, 0.065), Vector3(0.29 + 0.03 * float(i), 0.13 + 0.048 * float(i), 0.36), "gold" if i == 1 else "metal_light", Vector3(0.0, 13.0 * float(i), 0.0))
	for i2: int in range(6):
		var a: float = float(i2) * 1.1
		_sphere(g, 0.06 + 0.012 * float(i2 % 2), 0.075, Vector3(0.06 + cos(a) * 0.15, 0.135 + 0.04 * float(i2 % 3), 0.34 + sin(a) * 0.07), "void" if i2 % 2 == 0 else "black", 7, 4)
	# искры над горном (статичные светящиеся точки; дым уже даёт _add_smoke)
	_sphere(g, 0.018, 0.03, Vector3(-0.02, 0.63, 0.18), "forge", 6, 4)
	_sphere(g, 0.013, 0.024, Vector3(0.03, 0.70, 0.17), "lamp", 6, 4)


# ---------------------------------------------------------------- кожевенная мастерская

static func _build_tailor(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.86, 0.80))
		return
	_box(g, Vector3(0.88, 0.06, 0.80), Vector3(0.0, 0.03, 0.0), "stone_dark")
	_box(g, Vector3(0.84, 0.045, 0.76), Vector3(0.0, 0.085, 0.0), "wood")
	# небольшой цех с навесом
	_box(g, Vector3(0.46, 0.38, 0.44), Vector3(-0.16, 0.30, -0.12), "plaster")
	_box(g, Vector3(0.50, 0.07, 0.48), Vector3(-0.16, 0.12, -0.12), "stone")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.05, 0.40, 0.05), Vector3(-0.16 + 0.23 * sx, 0.30, -0.12 + 0.22 * sz), "wood_dark")
	_prism(g, Vector3(0.62, 0.24, 0.58), Vector3(-0.16, 0.60, -0.12), Vector3(0.0, 90.0, 0.0), "roof_cream")
	_box(g, Vector3(0.66, 0.035, 0.05), Vector3(-0.16, 0.73, -0.12), "wood_dark")
	# навес над рабочим столом справа
	for sx2: float in [-1.0, 1.0]:
		_box(g, Vector3(0.045, 0.44, 0.045), Vector3(0.28 + 0.10 * sx2, 0.32, 0.22), "wood_dark")
	_box(g, Vector3(0.34, 0.035, 0.24), Vector3(0.33, 0.55, 0.22), "cloth_red", Vector3(10.0, 0.0, 0.0))
	# стол с рулонами кожи/ткани
	_box(g, Vector3(0.36, 0.045, 0.22), Vector3(0.32, 0.26, 0.28), "wood_light")
	for i: int in range(3):
		_cyl(g, 0.038, 0.038, 0.24, Vector3(0.21 + float(i) * 0.085, 0.31, 0.28), ["cloth_red", "cloth_blue", "cream_cloth"][i] as String, 9, Vector3(90.0, 0.0, 0.0))
	# stretched hides on frames
	for j: int in range(2):
		var fx: float = 0.28 + float(j) * 0.16
		_box(g, Vector3(0.028, 0.34, 0.028), Vector3(fx - 0.08, 0.23, 0.42), "wood")
		_box(g, Vector3(0.028, 0.34, 0.028), Vector3(fx + 0.08, 0.23, 0.42), "wood")
		_box(g, Vector3(0.20, 0.028, 0.028), Vector3(fx, 0.40, 0.42), "wood_dark")
		_box(g, Vector3(0.16, 0.22, 0.022), Vector3(fx, 0.29, 0.43), "hide" if j == 0 else "hide_dark")
		for cx: float in [-1.0, 1.0]:
			for cy: float in [-1.0, 1.0]:
				_sphere(g, 0.014, 0.024, Vector3(fx + 0.08 * cx, 0.29 + 0.11 * cy, 0.44), "wood_light", 6, 4)
	# ножницы и игла на столе
	_torus(g, 0.012, 0.026, Vector3(0.40, 0.30, 0.31), "metal_light", Vector3(90.0, 0.0, 25.0))
	_beam(g, Vector3(0.39, 0.30, 0.31), Vector3(0.47, 0.30, 0.31), 0.012, "metal_light")
	_beam(g, Vector3(0.45, 0.32, 0.26), Vector3(0.50, 0.33, 0.31), 0.01, "metal_light")
	# вывеска с иглой над входом
	_box(g, Vector3(0.03, 0.30, 0.03), Vector3(-0.48, 0.34, 0.16), "wood_dark")
	_box(g, Vector3(0.20, 0.14, 0.03), Vector3(-0.39, 0.44, 0.16), "hide")
	_beam(g, Vector3(-0.44, 0.42, 0.18), Vector3(-0.34, 0.46, 0.18), 0.012, "metal_light")
	_box(g, Vector3(0.20, 0.26, 0.032), Vector3(-0.16, 0.30, 0.115), "wood_dark")
	_box(g, Vector3(0.07, 0.15, 0.025), Vector3(-0.16, 0.31, 0.135), "window")


# ---------------------------------------------------------------- поварня

static func _build_cookhouse(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.88, 0.82))
		return
	_box(g, Vector3(0.90, 0.07, 0.82), Vector3(0.0, 0.035, 0.0), "stone_dark")
	_box(g, Vector3(0.84, 0.045, 0.76), Vector3(0.0, 0.09, 0.0), "wood")
	# небольшой домик-цех с печью
	_box(g, Vector3(0.56, 0.40, 0.50), Vector3(-0.12, 0.31, -0.10), "plaster")
	_box(g, Vector3(0.60, 0.09, 0.52), Vector3(-0.12, 0.13, -0.10), "stone")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.055, 0.42, 0.055), Vector3(-0.12 + 0.28 * sx, 0.31, -0.10 + 0.25 * sz), "wood_dark")
	_prism(g, Vector3(0.72, 0.28, 0.64), Vector3(-0.12, 0.64, -0.10), Vector3(0.0, 90.0, 0.0), "roof_red")
	_box(g, Vector3(0.76, 0.04, 0.055), Vector3(-0.12, 0.79, -0.10), "roof_red_dark")
	# печь/труба
	_box(g, Vector3(0.14, 0.42, 0.14), Vector3(-0.30, 0.80, -0.18), "brick")
	_box(g, Vector3(0.18, 0.045, 0.18), Vector3(-0.30, 1.03, -0.18), "stone_dark")
	_box(g, Vector3(0.09, 0.025, 0.09), Vector3(-0.30, 1.07, -0.18), "black")
	_add_smoke(g, Vector3(-0.30, 1.14, -0.18), 3)
	# открытая кухонная печь/очаг и котёл
	_box(g, Vector3(0.30, 0.24, 0.12), Vector3(-0.12, 0.25, 0.23), "brick_dark")
	_box(g, Vector3(0.22, 0.14, 0.035), Vector3(-0.12, 0.27, 0.30), "forge")
	_box(g, Vector3(0.16, 0.08, 0.025), Vector3(-0.12, 0.27, 0.32), "lamp")
	_cyl(g, 0.12, 0.09, 0.14, Vector3(-0.12, 0.43, 0.25), "metal_dark", 10)
	_torus(g, 0.105, 0.135, Vector3(-0.12, 0.50, 0.25), "metal_light")
	_sphere(g, 0.075, 0.08, Vector3(-0.12, 0.50, 0.25), "smoke", 8, 4)
	# стол с ягодами/мясом и горшками справа
	_box(g, Vector3(0.34, 0.045, 0.22), Vector3(0.30, 0.26, 0.22), "wood_light")
	for lx: float in [0.20, 0.40]:
		_box(g, Vector3(0.035, 0.22, 0.035), Vector3(lx, 0.16, 0.22), "wood_dark")
	for i: int in range(7):
		var a: float = float(i) * 0.9
		_sphere(g, 0.034, 0.042, Vector3(0.23 + cos(a) * 0.075, 0.31, 0.22 + sin(a) * 0.04), "berry_red" if i % 3 != 2 else "berry_blue", 7, 4)
	for i2: int in range(3):
		_box(g, Vector3(0.085, 0.04, 0.06), Vector3(0.33 + 0.02 * float(i2), 0.31, 0.27), "meat", Vector3(0.0, 15.0 * float(i2), 0.0))
	_cyl(g, 0.055, 0.045, 0.07, Vector3(0.42, 0.315, 0.18), "cream", 9)
	_sphere(g, 0.045, 0.028, Vector3(0.42, 0.36, 0.18), "straw", 7, 4)
	# бочки у стены
	for bx: float in [-0.42, 0.44]:
		_cyl(g, 0.085, 0.085, 0.21, Vector3(bx, 0.17, 0.30), "wood", 10)
		_torus(g, 0.078, 0.095, Vector3(bx, 0.10, 0.30), "metal_dark")
		_torus(g, 0.078, 0.095, Vector3(bx, 0.24, 0.30), "metal_dark")


# ---------------------------------------------------------------- таверна (на будущее)

static func _build_tavern(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.94, 0.86))
		return
	_box(g, Vector3(0.92, 0.07, 0.84), Vector3(0.0, 0.035, 0.0), "stone_dark")
	_box(g, Vector3(0.86, 0.10, 0.78), Vector3(0.0, 0.09, 0.0), "stone")
	# первый этаж
	_box(g, Vector3(0.72, 0.40, 0.62), Vector3(0.0, 0.33, 0.0), "plaster")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.06, 0.42, 0.06), Vector3(0.35 * sx, 0.33, 0.30 * sz), "wood_dark")
	_box(g, Vector3(0.78, 0.055, 0.66), Vector3(0.0, 0.55, 0.0), "wood_dark")
	# второй этаж с небольшим свесом
	_box(g, Vector3(0.80, 0.36, 0.68), Vector3(0.0, 0.75, 0.0), "cream")
	for sx2: float in [-1.0, 1.0]:
		for sz2: float in [-1.0, 1.0]:
			_box(g, Vector3(0.058, 0.38, 0.058), Vector3(0.39 * sx2, 0.75, 0.33 * sz2), "wood_dark")
	_box(g, Vector3(0.84, 0.05, 0.72), Vector3(0.0, 0.95, 0.0), "wood_dark")
	_prism(g, Vector3(0.96, 0.34, 0.84), Vector3(0.0, 1.14, 0.0), Vector3(0.0, 90.0, 0.0), "roof_red")
	_box(g, Vector3(1.0, 0.045, 0.055), Vector3(0.0, 1.31, 0.0), "roof_red_dark")
	_box(g, Vector3(0.12, 0.34, 0.12), Vector3(-0.26, 1.20, -0.17), "brick")
	_box(g, Vector3(0.16, 0.045, 0.16), Vector3(-0.26, 1.39, -0.17), "stone_dark")
	_add_smoke(g, Vector3(-0.26, 1.46, -0.17), 3)
	# дверь, крыльцо, окна на двух этажах
	_box(g, Vector3(0.22, 0.33, 0.04), Vector3(0.0, 0.28, 0.33), "wood_dark")
	_box(g, Vector3(0.05, 0.36, 0.05), Vector3(-0.14, 0.29, 0.335), "wood_light")
	_box(g, Vector3(0.05, 0.36, 0.05), Vector3(0.14, 0.29, 0.335), "wood_light")
	_box(g, Vector3(0.26, 0.05, 0.055), Vector3(0.0, 0.49, 0.335), "wood_light")
	_sphere(g, 0.02, 0.04, Vector3(0.065, 0.29, 0.36), "brass", 8, 5)
	_box(g, Vector3(0.32, 0.035, 0.16), Vector3(0.0, 0.03, 0.40), "stone_light")
	_add_window(g, Vector3(-0.25, 0.34, 0.315), Vector2(0.16, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.27, 0.34, 0.315), Vector2(0.14, 0.17), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(-0.25, 0.75, 0.345), Vector2(0.16, 0.16), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.25, 0.75, 0.345), Vector2(0.16, 0.16), "z", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(0.405, 0.74, 0.10), Vector2(0.14, 0.15), "x", "wood_light", "window", "wood_dark")
	# вывеска-кружка на кронштейне
	_beam(g, Vector3(0.40, 0.62, 0.36), Vector3(0.60, 0.62, 0.36), 0.028, "wood_dark")
	_beam(g, Vector3(0.40, 0.50, 0.36), Vector3(0.50, 0.62, 0.36), 0.022, "wood_dark")
	_box(g, Vector3(0.20, 0.18, 0.03), Vector3(0.53, 0.53, 0.36), "wood_light")
	_cyl(g, 0.052, 0.045, 0.095, Vector3(0.53, 0.535, 0.39), "gold", 10, Vector3(90.0, 0.0, 0.0))
	_torus(g, 0.028, 0.046, Vector3(0.585, 0.535, 0.39), "gold", Vector3(90.0, 0.0, 0.0))
	_sphere(g, 0.055, 0.028, Vector3(0.53, 0.585, 0.39), "cream", 8, 4)
	# бочки и столы со скамьями перед входом
	for bx: float in [-0.42, 0.43]:
		_cyl(g, 0.085, 0.085, 0.22, Vector3(bx, 0.16, 0.39), "wood", 10)
		_torus(g, 0.078, 0.095, Vector3(bx, 0.08, 0.39), "metal_dark")
		_torus(g, 0.078, 0.095, Vector3(bx, 0.23, 0.39), "metal_dark")
	_box(g, Vector3(0.26, 0.04, 0.15), Vector3(0.32, 0.24, 0.42), "wood_light")
	for lx: float in [0.21, 0.43]:
		_box(g, Vector3(0.03, 0.20, 0.03), Vector3(lx, 0.15, 0.42), "wood_dark")
	_box(g, Vector3(0.26, 0.035, 0.07), Vector3(0.32, 0.12, 0.51), "wood")
	_cyl(g, 0.04, 0.035, 0.07, Vector3(0.32, 0.30, 0.42), "brass", 8)
	_sphere(g, 0.03, 0.02, Vector3(0.32, 0.345, 0.42), "cream", 7, 4)


# ---------------------------------------------------------------- дикая природа и пни

## Ягодный куст: листва + 10 ягод (дочерние "Berry_0".."Berry_9"); view скрывает
## часть ягод по amount/max_amount (0 — пустой куст).
static func build_berry_bush() -> Node3D:
	var g := Node3D.new()
	g.name = "BerryBush"
	# Тёмный терновник: корявые ветви, колючки и алые/тёмно-синие ягоды.
	for i: int in range(5):
		var a: float = TAU * float(i) / 5.0 + 0.35
		var twig: MeshInstance3D = _cyl(g, 0.006, 0.022, 0.34, Vector3(cos(a) * 0.095, 0.20, sin(a) * 0.095), "wood_dark", 5, Vector3(rad_to_deg(sin(a) * 0.55), 0.0, rad_to_deg(-cos(a) * 0.55)))
		twig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sphere(g, 0.25, 0.24, Vector3(0.0, 0.17, 0.0), "leaf_dark", 9, 6)
	_sphere(g, 0.195, 0.21, Vector3(-0.17, 0.20, 0.06), "leaf_dark", 8, 5)
	_sphere(g, 0.18, 0.20, Vector3(0.16, 0.18, -0.09), "leaf", 8, 5)
	_sphere(g, 0.14, 0.16, Vector3(0.04, 0.24, 0.13), "leaf_dark", 7, 5)
	# колючки (тонкие тёмные шипы)
	for j: int in range(7):
		var ta: float = TAU * float(j) / 7.0 + 0.2
		var tr: float = 0.16 + 0.05 * float(j % 2)
		_sphere(g, 0.008, 0.075, Vector3(cos(ta) * tr, 0.34 + 0.02 * float(j % 3), sin(ta) * tr), "hare_tip", 5, 3).rotation_degrees = Vector3(sin(ta) * 42.0, 0.0, -cos(ta) * 42.0)
	var spots: Array[Vector3] = [
		Vector3(-0.10, 0.30, 0.14), Vector3(0.05, 0.35, 0.12), Vector3(0.17, 0.28, 0.09),
		Vector3(-0.19, 0.23, 0.15), Vector3(0.09, 0.25, 0.19), Vector3(-0.03, 0.23, 0.22),
		Vector3(0.21, 0.26, -0.05), Vector3(-0.11, 0.34, -0.01), Vector3(0.04, 0.21, 0.23),
	]
	for i: int in range(spots.size()):
		var mat: String = "berry_red" if i % 3 != 2 else "berry_blue"
		var b: MeshInstance3D = _sphere(g, 0.034 + 0.007 * float(i % 2), 0.046, spots[i], mat, 7, 4, "Berry_%d" % i)
		# лёгкий восковой блик ягоды (не магия)
		b.rotation_degrees = Vector3(0.0, 0.0, 12.0)
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return g


## Нора: земляной холмик, тёмный вход (смотрит в +Z; view поворачивает к камере), камни.
static func build_den() -> Node3D:
	var g := Node3D.new()
	g.name = "Den"
	_sphere(g, 0.33, 0.20, Vector3(0.0, 0.07, 0.0), "soil_dark", 10, 6)
	_sphere(g, 0.25, 0.16, Vector3(-0.15, 0.06, 0.11), "soil", 9, 5)
	_sphere(g, 0.21, 0.14, Vector3(0.17, 0.05, 0.13), "soil_dark", 9, 5)
	var hole: MeshInstance3D = _sphere(g, 0.145, 0.18, Vector3(0.0, 0.14, 0.27), "void", 10, 6)
	hole.scale = Vector3(1.0, 0.78, 0.34)
	for i: int in range(5):
		var a: float = PI * (0.12 + 0.76 * float(i) / 4.0)
		_sphere(g, 0.042 + 0.012 * float(i % 2), 0.055, Vector3(cos(a) * 0.18, 0.16 + sin(a) * 0.07, 0.30), "stone", 7, 4)
	_sphere(g, 0.06, 0.08, Vector3(-0.26, 0.11, 0.20), "rock", 7, 4)
	return g


## Заяц-русак: тёмный лесной, буро-серый мех, длинные уши с тёмными кончиками,
## янтарный глаз, более реалистичные пропорции (без «милого» белого).
static func build_hare() -> Node3D:
	var g := Node3D.new()
	g.name = "Hare"
	# Приземистое тело: крестец выше, грудь ниже (силуэт русака)
	_sphere(g, 0.092, 0.125, Vector3(0.0, 0.135, -0.02), "hare_fur", 10, 6)
	_sphere(g, 0.086, 0.115, Vector3(0.0, 0.155, -0.085), "hare_dark", 9, 6)
	_sphere(g, 0.066, 0.095, Vector3(0.0, 0.145, 0.065), "hare_belly", 9, 5)
	# голова, вытянутая морда, тёмный нос
	_sphere(g, 0.064, 0.078, Vector3(0.0, 0.215, 0.105), "hare_fur", 9, 6)
	_sphere(g, 0.038, 0.042, Vector3(0.0, 0.196, 0.158), "hare_belly", 8, 5)
	_sphere(g, 0.013, 0.016, Vector3(0.0, 0.198, 0.195), "hare_tip", 6, 4)
	# янтарные глаза по бокам (тусклые, реалистичные)
	_sphere(g, 0.012, 0.015, Vector3(-0.045, 0.232, 0.143), "hare_eye", 7, 4)
	_sphere(g, 0.012, 0.015, Vector3(0.045, 0.232, 0.143), "hare_eye", 7, 4)
	# длинные уши: левое целое, правое чуть надорвано; тёмные кончики
	var ear_l: MeshInstance3D = _sphere(g, 0.024, 0.165, Vector3(-0.038, 0.345, 0.052), "hare_dark", 7, 5)
	ear_l.rotation_degrees = Vector3(-20.0, 0.0, -11.0)
	_sphere(g, 0.012, 0.060, Vector3(-0.053, 0.428, 0.018), "hare_tip", 6, 4).rotation_degrees = Vector3(-20.0, 0.0, -11.0)
	var ear_r: MeshInstance3D = _sphere(g, 0.023, 0.135, Vector3(0.040, 0.325, 0.058), "hare_dark", 7, 5)
	ear_r.rotation_degrees = Vector3(-26.0, 0.0, 16.0)
	_sphere(g, 0.011, 0.050, Vector3(0.060, 0.392, 0.026), "hare_tip", 6, 4).rotation_degrees = Vector3(-26.0, 0.0, 16.0)
	# задние лапы/бёдра и тёмный хвост-кисточка
	_sphere(g, 0.048, 0.085, Vector3(-0.072, 0.082, -0.055), "hare_fur", 8, 5)
	_sphere(g, 0.048, 0.085, Vector3(0.072, 0.082, -0.055), "hare_dark", 8, 5)
	_sphere(g, 0.028, 0.030, Vector3(-0.070, 0.030, 0.025), "hare_dark", 7, 4)
	_sphere(g, 0.028, 0.030, Vector3(0.070, 0.030, 0.025), "hare_dark", 7, 4)
	_sphere(g, 0.030, 0.045, Vector3(0.0, 0.15, -0.155), "hare_belly", 7, 4)
	return g


## Пень: низкий спил с кольцами, корнями и молодой порослью.
static func build_stump() -> Node3D:
	var g := Node3D.new()
	g.name = "Stump"
	_cyl(g, 0.15, 0.20, 0.16, Vector3(0.0, 0.08, 0.0), "wood_dark", 10)
	_cyl(g, 0.135, 0.145, 0.025, Vector3(0.0, 0.166, 0.0), "wood_light", 10)
	_torus(g, 0.065, 0.095, Vector3(0.0, 0.18, 0.0), "wood", Vector3(90.0, 0.0, 0.0))
	_sphere(g, 0.035, 0.03, Vector3(0.0, 0.18, 0.0), "wood", 7, 4)
	for i: int in range(3):
		var a: float = TAU * float(i) / 3.0 + 0.4
		_beam(g, Vector3(cos(a) * 0.14, 0.10, sin(a) * 0.14), Vector3(cos(a) * 0.30, 0.045, sin(a) * 0.30), 0.055, "wood_dark")
	# поросль/листва у основания
	_sphere(g, 0.075, 0.10, Vector3(0.24, 0.10, 0.12), "leaf", 7, 4)
	_sphere(g, 0.055, 0.085, Vector3(0.31, 0.09, 0.04), "leaf_dark", 7, 4)
	_sphere(g, 0.06, 0.08, Vector3(-0.25, 0.09, 0.14), "leaf_dark", 7, 4)
	_sphere(g, 0.14, 0.025, Vector3(-0.02, 0.11, 0.24), "straw", 8, 3)
	return g


# ---------------------------------------------------------------- ферма

## Архив/башня учёных в тёмно-фэнтезийном духе: каменная башня с шатровой
## кровлей, тёплыми окнами, пристроенный фахверковый архив, труба с дымом.
## Никаких тарелок/антенн/холодного неона (замена прежней «обсерватории»).
static func _build_archive(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.88, 0.82))
		return
	_box(g, Vector3(0.88, 0.07, 0.82), Vector3(0.0, 0.035, 0.0), "stone_dark")
	_box(g, Vector3(0.82, 0.10, 0.76), Vector3(0.0, 0.085, 0.0), "stone")
	# пристроенный архив (тёмное дерево + камень)
	_box(g, Vector3(0.42, 0.34, 0.40), Vector3(-0.20, 0.30, 0.06), "wood")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.05, 0.38, 0.05), Vector3(-0.20 + 0.20 * sx, 0.30, 0.06 + 0.19 * sz), "wood_dark")
	_prism(g, Vector3(0.52, 0.22, 0.48), Vector3(-0.20, 0.58, 0.06), Vector3(0.0, 90.0, 0.0), "roof_slate")
	_box(g, Vector3(0.46, 0.035, 0.05), Vector3(-0.20, 0.70, 0.06), "wood_dark")
	_add_window(g, Vector3(-0.20, 0.34, 0.265), Vector2(0.14, 0.15), "z", "wood_dark", "window", "wood_dark")
	_box(g, Vector3(0.16, 0.27, 0.035), Vector3(-0.36, 0.27, 0.26), "wood_dark")
	# каменная башня-архив
	_cyl(g, 0.19, 0.23, 0.95, Vector3(0.20, 0.56, -0.06), "stone", 10)
	for i: int in range(8):
		var a: float = TAU * float(i) / 8.0
		_box(g, Vector3(0.085, 0.075, 0.085), Vector3(0.20 + cos(a) * 0.205, 1.04, -0.06 + sin(a) * 0.205), "stone_dark")
	_cyl(g, 0.02, 0.30, 0.34, Vector3(0.20, 1.28, -0.06), "roof_slate", 10)
	_cyl(g, 0.008, 0.012, 0.22, Vector3(0.20, 1.56, -0.06), "metal_dark", 6)
	_cyl(g, 0.19, 0.20, 0.045, Vector3(0.20, 1.10, -0.06), "wood_dark", 10)
	# тёплые окна башни (реальный огонь, не магия)
	for wy: float in [0.42, 0.72]:
		for ang: float in [-0.7, 0.6]:
			_box(g, Vector3(0.07, 0.13, 0.035), Vector3(0.20 + sin(ang) * 0.205, wy, -0.06 + cos(ang) * 0.205), "window", Vector3(0.0, rad_to_deg(ang), 0.0))
	_box(g, Vector3(0.08, 0.15, 0.04), Vector3(0.20, 0.31, 0.145), "wood_dark")
	_box(g, Vector3(0.055, 0.10, 0.025), Vector3(0.20, 0.36, 0.17), "window")
	# труба с дымом
	_box(g, Vector3(0.11, 0.34, 0.11), Vector3(-0.34, 0.78, -0.16), "stone")
	_box(g, Vector3(0.15, 0.04, 0.15), Vector3(-0.34, 0.97, -0.16), "stone_dark")
	_add_smoke(g, Vector3(-0.34, 1.03, -0.16), 3)
	# книги/свитки у входа и фонарь
	for i2: int in range(3):
		_box(g, Vector3(0.10, 0.035, 0.07), Vector3(-0.36 + 0.02 * float(i2), 0.14 + 0.04 * float(i2), 0.34), "cream" if i2 % 2 == 0 else "hide_dark", Vector3(0.0, 8.0 * float(i2), 0.0))
	_cyl(g, 0.018, 0.022, 0.30, Vector3(-0.42, 0.34, 0.22), "wood_dark", 6)
	_sphere(g, 0.045, 0.075, Vector3(-0.42, 0.52, 0.22), "lamp", 8, 5)

static func _build_farm(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.90, 0.80))
		return
	# приподнятое поле в деревянной окантовке
	_box(g, Vector3(0.90, 0.08, 0.80), Vector3(0.0, 0.055, 0.0), "soil")
	for sz: float in [-1.0, 1.0]:
		_box(g, Vector3(0.94, 0.075, 0.05), Vector3(0.0, 0.10, 0.385 * sz), "wood")
	for sx: float in [-1.0, 1.0]:
		_box(g, Vector3(0.05, 0.075, 0.78), Vector3(0.445 * sx, 0.10, 0.0), "wood")
		for sz2: float in [-1.0, 1.0]:
			_box(g, Vector3(0.07, 0.135, 0.07), Vector3(0.445 * sx, 0.105, 0.385 * sz2), "wood_dark")
	# три грядки: пшеница, зелень, тыквы
	var row_z: Array[float] = [-0.245, -0.005, 0.235]
	for z: float in row_z:
		_box(g, Vector3(0.43, 0.045, 0.14), Vector3(0.185, 0.115, z), "soil_dark")
	for i: int in range(5):
		_cyl(g, 0.002, 0.038, 0.16, Vector3(0.005 + 0.088 * float(i), 0.205, row_z[0]), "crop_gold", 5)
		_sphere(g, 0.03, 0.055, Vector3(0.005 + 0.088 * float(i), 0.155, row_z[0] + 0.035), "crop_green", 6, 4)
	for i2: int in range(4):
		_sphere(g, 0.057, 0.09, Vector3(0.028 + 0.098 * float(i2), 0.19, row_z[1]), "crop_green", 8, 5)
		_sphere(g, 0.034, 0.06, Vector3(0.028 + 0.098 * float(i2), 0.235, row_z[1] - 0.012), "leaf", 6, 4)
	for i3: int in range(3):
		_sphere(g, 0.068, 0.10, Vector3(0.07 + 0.115 * float(i3), 0.195, row_z[2]), "crop_pumpkin", 8, 5)
		_box(g, Vector3(0.022, 0.035, 0.022), Vector3(0.07 + 0.115 * float(i3), 0.255, row_z[2]), "leaf_dark")
	# амбар в дальнем левом углу
	var bx: float = -0.27
	var bz: float = -0.25
	_box(g, Vector3(0.36, 0.07, 0.35), Vector3(bx, 0.10, bz), "stone_dark")
	_box(g, Vector3(0.30, 0.30, 0.30), Vector3(bx, 0.29, bz), "red_barn")
	for sx3: float in [-1.0, 1.0]:
		for sz3: float in [-1.0, 1.0]:
			_box(g, Vector3(0.038, 0.31, 0.038), Vector3(bx + 0.15 * sx3, 0.29, bz + 0.15 * sz3), "cream")
	_prism(g, Vector3(0.38, 0.21, 0.35), Vector3(bx, 0.545, bz), Vector3(0.0, 90.0, 0.0), "roof_cream")
	_box(g, Vector3(0.37, 0.03, 0.045), Vector3(bx, 0.66, bz), "wood_dark")
	# ворота амбара с белым крестом
	_box(g, Vector3(0.17, 0.23, 0.035), Vector3(bx, 0.27, bz + 0.152), "wood_dark")
	_box(g, Vector3(0.19, 0.032, 0.045), Vector3(bx, 0.27, bz + 0.168), "cream")
	_box(g, Vector3(0.032, 0.21, 0.045), Vector3(bx, 0.27, bz + 0.168), "cream", Vector3(0.0, 0.0, 38.0))
	_add_window(g, Vector3(bx, 0.40, bz + 0.148), Vector2(0.075, 0.07), "z", "cream", "window", "cream")
	# тюки сена у амбара
	_box(g, Vector3(0.15, 0.125, 0.125), Vector3(-0.075, 0.155, -0.30), "hay", Vector3(0.0, 14.0, 0.0))
	_box(g, Vector3(0.152, 0.022, 0.127), Vector3(-0.075, 0.155, -0.30), "wood_dark", Vector3(0.0, 14.0, 0.0))
	_box(g, Vector3(0.13, 0.105, 0.11), Vector3(-0.055, 0.255, -0.305), "hay", Vector3(0.0, -8.0, 0.0))
	# ветряная мельница (силуэт фермы)
	var wx: float = -0.39
	var wz: float = 0.255
	_sphere(g, 0.095, 0.11, Vector3(wx, 0.135, wz), "stone", 8, 5)
	_sphere(g, 0.07, 0.09, Vector3(wx + 0.07, 0.12, wz + 0.05), "stone_dark", 8, 5)
	_cyl(g, 0.034, 0.06, 0.68, Vector3(wx, 0.44, wz), "wood", 7)
	_box(g, Vector3(0.17, 0.03, 0.03), Vector3(wx, 0.35, wz + 0.04), "wood_dark")
	_box(g, Vector3(0.13, 0.028, 0.028), Vector3(wx, 0.58, wz + 0.03), "wood_dark")
	_beam(g, Vector3(wx - 0.09, 0.10, wz - 0.02), Vector3(wx, 0.36, wz), 0.028, "wood_dark")
	_beam(g, Vector3(wx + 0.09, 0.10, wz - 0.02), Vector3(wx, 0.36, wz), 0.028, "wood_dark")
	_cyl(g, 0.022, 0.022, 0.10, Vector3(wx, 0.855, wz + 0.04), "metal_dark", 6, Vector3(90.0, 0.0, 0.0))
	var mount := Node3D.new()
	mount.name = "RotorMount"
	mount.position = Vector3(wx, 0.855, wz + 0.105)
	mount.rotation_degrees = Vector3(0.0, 35.0, 0.0)
	g.add_child(mount)
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	mount.add_child(rotor)
	_cyl(rotor, 0.042, 0.042, 0.11, Vector3(0.0, 0.0, 0.035), "metal_dark", 8, Vector3(90.0, 0.0, 0.0))
	for i4: int in range(4):
		var a: float = TAU * float(i4) / 4.0
		_box(rotor, Vector3(0.055, 0.26, 0.022), Vector3(cos(a) * 0.135, sin(a) * 0.135, 0.045), "cream", Vector3(0.0, 0.0, rad_to_deg(a)))
		_box(rotor, Vector3(0.065, 0.022, 0.026), Vector3(cos(a) * 0.25, sin(a) * 0.25, 0.045), "wood_dark", Vector3(0.0, 0.0, rad_to_deg(a)))

# ---------------------------------------------------------------- мастерская

static func _build_workshop(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.88, 0.80))
		return
	# фундамент
	_box(g, Vector3(0.86, 0.10, 0.78), Vector3(0.0, 0.05, 0.0), "stone_dark")
	_box(g, Vector3(0.80, 0.04, 0.72), Vector3(0.0, 0.115, 0.0), "stone")
	# кирпичный корпус
	_box(g, Vector3(0.56, 0.43, 0.50), Vector3(-0.10, 0.35, -0.04), "brick")
	_box(g, Vector3(0.585, 0.10, 0.52), Vector3(-0.10, 0.19, -0.04), "stone_dark")
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.05, 0.45, 0.05), Vector3(-0.10 + 0.265 * sx, 0.35, -0.04 + 0.235 * sz), "wood_dark")
	_box(g, Vector3(0.61, 0.045, 0.55), Vector3(-0.10, 0.56, -0.04), "wood_dark")
	# тёмная крыша с коньком
	_prism(g, Vector3(0.64, 0.26, 0.68), Vector3(-0.10, 0.70, -0.04), Vector3(0.0, 90.0, 0.0), "roof_slate")
	_box(g, Vector3(0.70, 0.035, 0.05), Vector3(-0.10, 0.835, -0.04), "metal_dark")
	# кирпичная труба с металлическими обручами и дымом
	_cyl(g, 0.066, 0.08, 0.56, Vector3(-0.32, 1.0, -0.20), "brick_dark", 8)
	_cyl(g, 0.084, 0.084, 0.04, Vector3(-0.32, 1.02, -0.20), "metal_dark", 8)
	_cyl(g, 0.095, 0.085, 0.055, Vector3(-0.32, 1.305, -0.20), "stone_dark", 8)
	_cyl(g, 0.052, 0.052, 0.012, Vector3(-0.32, 1.338, -0.20), "black", 8)
	var smoke1: MeshInstance3D = _sphere(g, 0.055, 0.085, Vector3(-0.31, 1.385, -0.20), "smoke", 8, 5, "Smoke1")
	smoke1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var smoke2: MeshInstance3D = _sphere(g, 0.07, 0.105, Vector3(-0.295, 1.465, -0.21), "smoke", 8, 5, "Smoke2")
	smoke2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var smoke3: MeshInstance3D = _sphere(g, 0.085, 0.125, Vector3(-0.27, 1.555, -0.22), "smoke", 8, 5, "Smoke3")
	smoke3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# горн/проём на передней стене (+Z): каменная обкладка, тёмная ниша и жар
	_box(g, Vector3(0.38, 0.35, 0.04), Vector3(-0.10, 0.34, 0.222), "stone_dark")
	_box(g, Vector3(0.29, 0.28, 0.03), Vector3(-0.10, 0.32, 0.238), "forge_dark")
	_box(g, Vector3(0.13, 0.115, 0.028), Vector3(-0.10, 0.235, 0.252), "forge")
	_box(g, Vector3(0.20, 0.026, 0.03), Vector3(-0.10, 0.30, 0.252), "metal_dark")
	_box(g, Vector3(0.065, 0.05, 0.035), Vector3(-0.145, 0.35, 0.254), "metal")
	_box(g, Vector3(0.055, 0.07, 0.035), Vector3(-0.065, 0.35, 0.254), "metal")
	_box(g, Vector3(0.43, 0.055, 0.075), Vector3(-0.10, 0.525, 0.236), "wood_dark")
	for sx2: float in [-1.0, 1.0]:
		_box(g, Vector3(0.05, 0.38, 0.065), Vector3(-0.10 + 0.205 * sx2, 0.32, 0.232), "wood_dark")
	# латунная шестерня-вывеска на боковой стене (+X)
	_add_gear(g, Vector3(0.205, 0.37, -0.10), 0.125, "brass", "metal_dark")
	_add_window(g, Vector3(0.182, 0.37, 0.135), Vector2(0.11, 0.15), "x", "metal_dark", "window", "metal_dark")
	_add_window(g, Vector3(-0.385, 0.37, 0.02), Vector2(0.15, 0.15), "nx", "wood_light", "window", "wood_dark")
	_add_window(g, Vector3(-0.10, 0.37, -0.293), Vector2(0.15, 0.15), "nz", "wood_light", "window", "wood_dark")
	# верстак с наковальней
	var tx: float = 0.285
	var tz: float = 0.285
	_box(g, Vector3(0.27, 0.04, 0.18), Vector3(tx, 0.285, tz), "wood_light")
	for lx: float in [-1.0, 1.0]:
		for lz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.032, 0.25, 0.032), Vector3(tx + 0.108 * lx, 0.16, tz + 0.064 * lz), "wood_dark")
	_box(g, Vector3(0.225, 0.028, 0.14), Vector3(tx, 0.13, tz), "wood")
	_box(g, Vector3(0.08, 0.055, 0.10), Vector3(tx - 0.012, 0.332, tz), "metal_dark")
	_box(g, Vector3(0.135, 0.042, 0.072), Vector3(tx - 0.012, 0.372, tz), "metal")
	_cyl(g, 0.016, 0.034, 0.06, Vector3(tx + 0.075, 0.368, tz), "metal", 6, Vector3(0.0, 0.0, -90.0))
	# ящик и бочка
	_box(g, Vector3(0.13, 0.13, 0.13), Vector3(0.335, 0.195, 0.10), "wood_light")
	for by: float in [-0.045, 0.045]:
		_box(g, Vector3(0.145, 0.027, 0.145), Vector3(0.335, 0.195 + by, 0.10), "wood_dark")
	_cyl(g, 0.068, 0.074, 0.19, Vector3(-0.385, 0.22, 0.29), "wood", 9)
	for ry: float in [0.17, 0.27]:
		_cyl(g, 0.077, 0.077, 0.026, Vector3(-0.385, ry, 0.29), "metal_dark", 9)
	_cyl(g, 0.073, 0.073, 0.012, Vector3(-0.385, 0.317, 0.29), "wood_light", 9)
	# сложенные доски у стены
	for p: int in range(3):
		_box(g, Vector3(0.25, 0.035, 0.085), Vector3(0.365, 0.16 + 0.036 * float(p), -0.22), "wood_light", Vector3(0.0, 18.0, 0.0))

# ---------------------------------------------------------------- исследовательский центр

static func _build_research(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.88, 0.80))
		return
	# фундамент
	_box(g, Vector3(0.86, 0.10, 0.78), Vector3(0.0, 0.05, 0.0), "stone_light")
	_box(g, Vector3(0.80, 0.04, 0.72), Vector3(0.0, 0.115, 0.0), "stone")
	# лабораторный корпус
	_box(g, Vector3(0.50, 0.42, 0.46), Vector3(-0.14, 0.345, 0.03), "ice")
	_box(g, Vector3(0.52, 0.085, 0.48), Vector3(-0.14, 0.18, 0.03), "steel_blue")
	_box(g, Vector3(0.57, 0.028, 0.53), Vector3(-0.14, 0.548, 0.03), "teal_light")
	_box(g, Vector3(0.56, 0.06, 0.52), Vector3(-0.14, 0.59, 0.03), "roof_slate")
	# солнечная панель на крыше
	_box(g, Vector3(0.24, 0.022, 0.165), Vector3(-0.25, 0.635, 0.03), "metal_light", Vector3(-24.0, 0.0, 0.0))
	_box(g, Vector3(0.215, 0.025, 0.14), Vector3(-0.25, 0.648, 0.03), "solar", Vector3(-24.0, 0.0, 0.0))
	_box(g, Vector3(0.10, 0.06, 0.09), Vector3(-0.02, 0.65, -0.10), "metal", Vector3(0.0, 12.0, 0.0))
	_box(g, Vector3(0.075, 0.03, 0.065), Vector3(-0.02, 0.69, -0.10), "metal_dark", Vector3(0.0, 12.0, 0.0))
	# дверь с бирюзовой створкой и стеклом
	_box(g, Vector3(0.145, 0.30, 0.035), Vector3(-0.30, 0.275, 0.262), "metal_light")
	_box(g, Vector3(0.11, 0.26, 0.04), Vector3(-0.30, 0.265, 0.272), "teal")
	_box(g, Vector3(0.06, 0.095, 0.015), Vector3(-0.30, 0.325, 0.296), "window_cool")
	_sphere(g, 0.016, 0.032, Vector3(-0.262, 0.25, 0.298), "brass", 8, 5)
	_box(g, Vector3(0.21, 0.038, 0.13), Vector3(-0.30, 0.02, 0.335), "stone")
	# витринные окна
	_add_window(g, Vector3(-0.075, 0.385, 0.263), Vector2(0.25, 0.16), "z", "metal_light", "window_cool", "metal_dark")
	_add_window(g, Vector3(0.113, 0.385, 0.03), Vector2(0.20, 0.155), "x", "metal_light", "window_cool", "metal_dark")
	_add_window(g, Vector3(-0.393, 0.385, 0.03), Vector2(0.16, 0.15), "nx", "metal_light", "window_cool", "metal_dark")
	_add_window(g, Vector3(-0.14, 0.385, -0.203), Vector2(0.19, 0.15), "nz", "metal_light", "window_cool", "metal_dark")
	# обсерватория: башня с медным куполом и телескопом
	var ox: float = 0.27
	var oz: float = -0.17
	_cyl(g, 0.185, 0.195, 0.11, Vector3(ox, 0.19, oz), "stone_light", 12)
	_cyl(g, 0.15, 0.165, 0.60, Vector3(ox, 0.50, oz), "ice", 12)
	_cyl(g, 0.168, 0.172, 0.055, Vector3(ox, 0.695, oz), "teal", 12)
	_cyl(g, 0.175, 0.175, 0.05, Vector3(ox, 0.795, oz), "metal_light", 12)
	_sphere(g, 0.19, 0.36, Vector3(ox, 0.84, oz), "copper_roof", 14, 8)
	# тёмный люк купола
	_box(g, Vector3(0.065, 0.17, 0.05), Vector3(ox, 0.94, oz + 0.135), "roof_slate", Vector3(-28.0, 0.0, 0.0))
	# телескоп: труба, оправа и голубая линза
	var ta: Vector3 = Vector3(ox, 0.86, oz + 0.07)
	var tb: Vector3 = Vector3(ox, 1.04, oz + 0.32)
	_pipe(g, ta, tb, 0.05, "brass", 10)
	_pipe(g, tb + (tb - ta).normalized() * -0.01, tb + (tb - ta).normalized() * 0.025, 0.062, "metal_light", 10)
	_pipe(g, tb + (tb - ta).normalized() * 0.02, tb + (tb - ta).normalized() * 0.035, 0.047, "window_cool", 10)
	_pipe(g, ta, ta + (tb - ta).normalized() * -0.055, 0.034, "metal_dark", 8)
	# антенна с рефлектором и маячком
	var ax: float = -0.35
	var az: float = -0.28
	_box(g, Vector3(0.09, 0.08, 0.09), Vector3(ax, 0.155, az), "stone_dark")
	_cyl(g, 0.012, 0.018, 1.10, Vector3(ax, 0.70, az), "metal_dark", 6)
	_box(g, Vector3(0.27, 0.018, 0.018), Vector3(ax, 1.13, az), "metal_light")
	_box(g, Vector3(0.19, 0.016, 0.016), Vector3(ax, 1.02, az), "metal_light")
	_beam(g, Vector3(ax, 1.13, az), Vector3(ax - 0.11, 1.20, az - 0.04), 0.012, "metal_dark")
	_beam(g, Vector3(ax, 1.13, az), Vector3(ax + 0.11, 1.20, az - 0.04), 0.012, "metal_dark")
	_beam(g, Vector3(ax, 0.98, az), Vector3(ax - 0.045, 0.96, az + 0.065), 0.015, "metal_dark")
	_cyl(g, 0.088, 0.014, 0.06, Vector3(ax - 0.045, 0.965, az + 0.085), "metal_light", 10, Vector3(58.0, 0.0, 20.0))
	_sphere(g, 0.034, 0.068, Vector3(ax, 1.285, az), "beacon", 8, 5)
	# приборный ящик у входа
	_box(g, Vector3(0.11, 0.12, 0.10), Vector3(0.025, 0.18, 0.30), "metal_dark")
	_box(g, Vector3(0.075, 0.028, 0.012), Vector3(0.025, 0.215, 0.353), "window_cool")
	_cyl(g, 0.018, 0.022, 0.12, Vector3(0.075, 0.19, 0.30), "metal", 6)
	_sphere(g, 0.032, 0.06, Vector3(0.075, 0.275, 0.30), "window_cool", 8, 5)

static func _add_gear(g: Node3D, center: Vector3, radius: float, mat: String, hub_mat: String) -> void:
	_cyl(g, radius, radius, 0.045, center, mat, 12, Vector3(0.0, 0.0, 90.0))
	for i: int in range(8):
		var a: float = TAU * float(i) / 8.0
		var p: Vector3 = center + Vector3(0.0, cos(a) * radius * 1.04, sin(a) * radius * 1.04)
		_box(g, Vector3(0.052, 0.062, 0.062), p, mat, Vector3(rad_to_deg(a), 0.0, 0.0))
	_cyl(g, radius * 0.42, radius * 0.42, 0.075, center, hub_mat, 10, Vector3(0.0, 0.0, 90.0))
	_cyl(g, radius * 0.17, radius * 0.17, 0.085, center, "black", 8, Vector3(0.0, 0.0, 90.0))

# ---------------------------------------------------------------- рудник

static func _build_mine(g: Node3D, complete: bool) -> void:
	if not complete:
		_build_site(g, Vector2(0.92, 0.86))
		return
	# каменный настил и скальная порода вокруг
	_box(g, Vector3(0.84, 0.09, 0.76), Vector3(0.0, 0.045, 0.0), "stone_dark")
	_box(g, Vector3(0.76, 0.035, 0.68), Vector3(0.0, 0.085, 0.0), "stone")
	_sphere(g, 0.14, 0.19, Vector3(-0.38, 0.14, -0.30), "rock", 8, 5)
	_sphere(g, 0.15, 0.20, Vector3(0.40, 0.13, -0.27), "rock", 8, 5)
	_sphere(g, 0.08, 0.12, Vector3(-0.41, 0.11, 0.02), "rock", 7, 5)
	_sphere(g, 0.075, 0.11, Vector3(0.42, 0.10, 0.06), "rock", 7, 5)
	_sphere(g, 0.12, 0.16, Vector3(-0.04, 0.13, -0.38), "rock", 8, 5)
	# тёмный вход в шахту (адit) в скальной обкладке с деревянной крепью
	_box(g, Vector3(0.27, 0.28, 0.07), Vector3(-0.15, 0.245, 0.325), "void")
	_box(g, Vector3(0.46, 0.15, 0.20), Vector3(-0.15, 0.445, 0.31), "rock")
	_box(g, Vector3(0.11, 0.36, 0.16), Vector3(-0.335, 0.27, 0.33), "rock")
	_box(g, Vector3(0.11, 0.36, 0.16), Vector3(0.035, 0.27, 0.33), "rock")
	for sx: float in [-1.0, 1.0]:
		_box(g, Vector3(0.045, 0.34, 0.065), Vector3(-0.15 + 0.142 * sx, 0.26, 0.385), "wood")
		_beam(g, Vector3(-0.15 + 0.142 * sx, 0.36, 0.39), Vector3(-0.15 + 0.26 * sx, 0.44, 0.38), 0.035, "wood_dark")
	_box(g, Vector3(0.335, 0.055, 0.075), Vector3(-0.15, 0.415, 0.385), "wood")
	# фонарь над входом
	_sphere(g, 0.022, 0.042, Vector3(-0.295, 0.36, 0.425), "lamp", 8, 5)
	_box(g, Vector3(0.05, 0.018, 0.05), Vector3(-0.295, 0.388, 0.425), "metal_dark")
	# надшахтный копёр: четыре наклонные ноги, связи, площадка
	var hx: float = 0.08
	var hz: float = -0.10
	var top_x: float = 0.11
	var top_z: float = 0.085
	var leg_bx: float = 0.26
	var leg_bz: float = 0.19
	var leg_top_y: float = 1.09
	for sx2: float in [-1.0, 1.0]:
		for sz2: float in [-1.0, 1.0]:
			_beam(g, Vector3(hx + leg_bx * sx2, 0.09, hz + leg_bz * sz2), Vector3(hx + top_x * sx2, leg_top_y, hz + top_z * sz2), 0.05, "steel")
	# горизонтальные связи на середине высоты
	var mid_y: float = 0.58
	var mid_x: float = leg_bx + (top_x - leg_bx) * 0.48
	var mid_z: float = leg_bz + (top_z - leg_bz) * 0.48
	for sx3: float in [-1.0, 1.0]:
		_beam(g, Vector3(hx + sx3 * mid_x, mid_y, hz - mid_z), Vector3(hx + sx3 * mid_x, mid_y, hz + mid_z), 0.032, "steel")
	for sz3: float in [-1.0, 1.0]:
		_beam(g, Vector3(hx - mid_x, mid_y, hz + sz3 * mid_z), Vector3(hx + mid_x, mid_y, hz + sz3 * mid_z), 0.032, "steel")
	# диагональные укосины на передней грани
	_beam(g, Vector3(hx - leg_bx, 0.12, hz + leg_bz), Vector3(hx + top_x, 1.03, hz + top_z), 0.028, "steel")
	_beam(g, Vector3(hx + leg_bx, 0.12, hz + leg_bz), Vector3(hx - top_x, 1.03, hz + top_z), 0.028, "steel")
	# площадка и опоры под шкив
	_box(g, Vector3(0.31, 0.06, 0.23), Vector3(hx, 1.115, hz), "wood_dark")
	_box(g, Vector3(0.10, 0.025, 0.04), Vector3(hx - 0.06, 1.155, hz), "metal_dark")
	_box(g, Vector3(0.10, 0.025, 0.04), Vector3(hx + 0.06, 1.155, hz), "metal_dark")
	_beam(g, Vector3(hx - 0.10, 1.13, hz), Vector3(hx - 0.035, 1.31, -0.02), 0.032, "steel")
	_beam(g, Vector3(hx + 0.10, 1.13, hz), Vector3(hx + 0.035, 1.31, -0.02), 0.032, "steel")
	# шкив (вращается в ColonyView3D): ось направлена к камере по диагонали
	var mount := Node3D.new()
	mount.name = "SheaveMount"
	mount.position = Vector3(hx, 1.31, -0.02)
	mount.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	g.add_child(mount)
	var sheave := Node3D.new()
	sheave.name = "Rotor"
	mount.add_child(sheave)
	_cyl(sheave, 0.13, 0.13, 0.035, Vector3.ZERO, "wood", 12, Vector3(90.0, 0.0, 0.0))
	_torus(sheave, 0.127, 0.164, Vector3.ZERO, "metal_dark", Vector3(90.0, 0.0, 0.0))
	for i: int in range(4):
		var a: float = PI * float(i) / 4.0
		_box(sheave, Vector3(0.028, 0.265, 0.024), Vector3(0.0, 0.0, 0.022), "wood_dark", Vector3(0.0, 0.0, rad_to_deg(a)))
	_cyl(sheave, 0.042, 0.042, 0.075, Vector3(0.0, 0.0, 0.03), "brass", 8, Vector3(90.0, 0.0, 0.0))
	# трос от шкива к устью
	_beam(g, Vector3(hx, 1.24, 0.0), Vector3(-0.15, 0.455, 0.39), 0.014, "metal_dark")
	# рельсы и вагонетка с рудой справа
	var cx: float = 0.285
	var cz: float = 0.265
	for i2: int in range(3):
		_box(g, Vector3(0.215, 0.028, 0.045), Vector3(cx, 0.106, cz - 0.115 + 0.115 * float(i2)), "wood_dark")
	for sx4: float in [-1.0, 1.0]:
		_box(g, Vector3(0.025, 0.028, 0.31), Vector3(cx + 0.063 * sx4, 0.128, cz), "metal")
	_box(g, Vector3(0.17, 0.13, 0.20), Vector3(cx, 0.25, cz), "metal_dark")
	_box(g, Vector3(0.188, 0.028, 0.22), Vector3(cx, 0.322, cz), "metal")
	_box(g, Vector3(0.155, 0.045, 0.185), Vector3(cx, 0.17, cz), "metal_dark")
	for sx5: float in [-1.0, 1.0]:
		for sz5: float in [-1.0, 1.0]:
			_cyl(g, 0.04, 0.04, 0.036, Vector3(cx + 0.096 * sx5, 0.16, cz + 0.068 * sz5), "metal", 10, Vector3(0.0, 0.0, 90.0))
	var chunks: Array[Dictionary] = [
		{"p": Vector3(cx - 0.04, 0.345, cz - 0.045), "r": 0.058, "h": 0.09, "m": "cargo_ore"},
		{"p": Vector3(cx + 0.045, 0.35, cz + 0.03), "r": 0.062, "h": 0.10, "m": "gold"},
		{"p": Vector3(cx - 0.025, 0.37, cz + 0.06), "r": 0.05, "h": 0.08, "m": "cargo_ore"},
		{"p": Vector3(cx + 0.03, 0.40, cz - 0.035), "r": 0.052, "h": 0.085, "m": "gold"},
	]
	for ch: Dictionary in chunks:
		_sphere(g, float(ch["r"]), float(ch["h"]), ch["p"] as Vector3, String(ch["m"]), 8, 5)
	# куча руды слева от входа
	_sphere(g, 0.062, 0.09, Vector3(-0.355, 0.13, 0.18), "cargo_ore", 8, 5)
	_sphere(g, 0.05, 0.075, Vector3(-0.405, 0.115, 0.22), "gold", 8, 5)
	_sphere(g, 0.045, 0.065, Vector3(-0.31, 0.11, 0.225), "gold", 8, 5)
	_sphere(g, 0.057, 0.085, Vector3(-0.375, 0.10, 0.105), "cargo_ore", 8, 5)

# ---------------------------------------------------------------- стройплощадка

static func _build_site(g: Node3D, footprint: Vector2) -> void:
	var w: float = footprint.x
	var d: float = footprint.y
	_box(g, Vector3(w * 0.90, 0.075, d * 0.88), Vector3(0.0, 0.045, 0.0), "site_slab")
	_box(g, Vector3(w * 0.70, 0.03, d * 0.66), Vector3(0.0, 0.092, 0.0), "site_plank")
	var px: float = w * 0.5 - 0.11
	var pz: float = d * 0.5 - 0.10
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(g, Vector3(0.052, 0.50, 0.052), Vector3(px * sx, 0.34, pz * sz), "site_wood")
			_box(g, Vector3(0.085, 0.04, 0.085), Vector3(px * sx, 0.11, pz * sz), "site_wood")
	for sx2: float in [-1.0, 1.0]:
		_box(g, Vector3(0.04, 0.04, d * 0.70), Vector3(px * sx2, 0.60, 0.0), "site_wood")
		_beam(g, Vector3(px * sx2, 0.14, pz * -1.0), Vector3(px * sx2, 0.58, pz), 0.03, "site_plank")
	for sz2: float in [-1.0, 1.0]:
		_box(g, Vector3(w * 0.70, 0.04, 0.04), Vector3(0.0, 0.60, pz * sz2), "site_wood")
	_beam(g, Vector3(-px, 0.14, pz), Vector3(px, 0.58, pz), 0.03, "site_plank")
	_beam(g, Vector3(px, 0.14, pz), Vector3(-px, 0.58, pz), 0.03, "site_plank")
	# недостроенная кладка/каркас и материалы
	_box(g, Vector3(w * 0.34, 0.14, d * 0.18), Vector3(-px * 0.25, 0.17, -pz * 0.38), "site_plank")
	_box(g, Vector3(w * 0.28, 0.11, d * 0.15), Vector3(-px * 0.25, 0.295, -pz * 0.38), "site_wood")
	_box(g, Vector3(0.16, 0.13, 0.14), Vector3(px * 0.42, 0.165, pz * 0.4), "wood_light")
	_box(g, Vector3(0.175, 0.028, 0.155), Vector3(px * 0.42, 0.165, pz * 0.4), "wood_dark")
	for bb: float in [-1.0, 1.0]:
		_box(g, Vector3(0.022, 0.145, 0.15), Vector3(px * 0.42 + 0.055 * bb, 0.17, pz * 0.4), "wood_dark")
	_box(g, Vector3(0.29, 0.04, 0.11), Vector3(px * 0.1, 0.12, pz * 0.57), "site_plank", Vector3(0.0, 22.0, 0.0))
	_box(g, Vector3(0.27, 0.04, 0.10), Vector3(px * 0.06, 0.162, pz * 0.55), "site_plank", Vector3(0.0, 12.0, 0.0))
	# вешка с флажком-«строится»
	_box(g, Vector3(0.028, 0.56, 0.028), Vector3(-px * 0.78, 0.36, pz * 0.72), "site_wood")
	_box(g, Vector3(0.17, 0.10, 0.022), Vector3(-px * 0.78 + 0.09, 0.60, pz * 0.72), "lamp")
	_box(g, Vector3(0.055, 0.055, 0.055), Vector3(-px * 0.78, 0.075, pz * 0.72), "stone_dark")

# ---------------------------------------------------------------- колонисты

static func _outfit(role: String) -> Dictionary:
	match role:
		"miner":
			return {"body": "navy", "sleeve": "navy", "trousers": "navy", "hat": "hardhat", "accent": "highvis", "tool": "pickaxe"}
		"builder":
			return {"body": "rust_orange", "sleeve": "rust_orange", "trousers": "navy", "hat": "cap", "cap": "cap_brown", "accent": "highvis", "tool": "hammer"}
		"farmer":
			return {"body": "olive", "sleeve": "olive", "trousers": "brown_cloth", "hat": "straw", "accent": "cream", "tool": ""}
		"scientist":
			return {"body": "white_coat", "sleeve": "white_coat", "trousers": "navy", "hat": "hair", "accent": "teal_light", "tool": "glasses"}
		"artisan":
			return {"body": "apron", "sleeve": "cream", "trousers": "navy", "hat": "cap", "cap": "cap_brown", "accent": "leather", "tool": "hammer"}
		"cook":
			return {"body": "cream", "sleeve": "cream", "trousers": "navy", "hat": "chef", "accent": "apron_red", "tool": ""}
		"medic":
			return {"body": "medic_teal", "sleeve": "white_coat", "trousers": "stone_light", "hat": "cap", "cap": "cap_white", "accent": "white_coat", "tool": ""}
		"porter":
			return {"body": "brown_cloth", "sleeve": "cream", "trousers": "navy", "hat": "cap", "cap": "olive", "accent": "backpack", "tool": ""}
		"warrior":
			return {"body": "armor", "sleeve": "armor", "trousers": "navy", "hat": "helmet", "accent": "tabard_red", "tool": "sword"}
		_:
			return {"body": "blue_cloth", "sleeve": "blue_cloth", "trousers": "navy", "hat": "hair", "accent": "steel_blue", "tool": ""}

## Полностью пересобрать внешность колониста в root (дети root заменяются).
## role — из role_for_unit(); variant — детерминированный номер (id); equipment — u.equipment.
## Внутри создаются: Rig (тело), CombatRing (кольцо боя), SleepZ (иконка сна).
static func populate_colonist(root: Node3D, role: String, variant: int, equipment: Dictionary) -> void:
	for ch: Node in root.get_children():
		root.remove_child(ch)
		ch.queue_free()
	var rig := Node3D.new()
	rig.name = "Rig"
	root.add_child(rig)
	var look: Dictionary = _outfit(role)
	var v: int = absi(variant)
	var skin_col: Color = SKIN_TONES[v % SKIN_TONES.size()]
	var skin_key: String = _cm(skin_col, "skin", 0.82)
	var skin_shade_key: String = _cm(skin_col.darkened(0.14), "skin_shade", 0.86)
	var lip_key: String = _cm(skin_col.darkened(0.34), "lip", 0.9)
	var hair_key: String = _cm(HAIR_TONES[(v / 3 + v) % HAIR_TONES.size()], "hair", 0.92)
	var body_mat: String = String(look.get("body", "blue_cloth"))
	var sleeve_mat: String = String(look.get("sleeve", body_mat))
	var trousers_mat: String = String(look.get("trousers", "navy"))
	var accent_mat: String = String(look.get("accent", "steel_blue"))
	var hat: String = String(look.get("hat", "hair"))
	var eq: Dictionary = equipment if equipment != null else {}
	var headwear: String = String(eq.get("headwear", ""))
	var weapon: String = String(eq.get("weapon", ""))
	var armour: String = String(eq.get("armour", ""))
	var tool: String = String(eq.get("tool", ""))
	var role_tool: String = String(look.get("tool", ""))
	if headwear == "mining_helmet":
		hat = "hardhat"
	if role == "warrior" or weapon != "":
		hat = "helmet"
	# --- ноги: пивоты от бедра, чтобы анимация шага вращала их вокруг сустава
	for side: int in [-1, 1]:
		var leg := Node3D.new()
		leg.name = "LegL" if side < 0 else "LegR"
		leg.position = Vector3(0.062 * float(side), 0.27, 0.0)
		rig.add_child(leg)
		_box(leg, Vector3(0.082, 0.21, 0.095), Vector3(0.0, -0.105, 0.0), trousers_mat)
		_box(leg, Vector3(0.09, 0.065, 0.13), Vector3(0.0, -0.225, 0.018), "boot")
		_box(leg, Vector3(0.094, 0.022, 0.075), Vector3(0.0, -0.20, 0.055), "leather")
		# подошва и голенище — ботинок перестаёт быть «кирпичиком»
		_box(leg, Vector3(0.094, 0.02, 0.138), Vector3(0.0, -0.266, 0.02), "leather")
		_box(leg, Vector3(0.088, 0.03, 0.10), Vector3(0.0, -0.178, 0.004), "leather")
	# --- торс, пояс, элементы одежды
	_mi(rig, _capsule_mesh(0.105, 0.34, 10, 5), body_mat, Vector3(0.0, 0.44, 0.0))
	_box(rig, Vector3(0.25, 0.065, 0.135), Vector3(0.0, 0.585, 0.0), sleeve_mat)
	_box(rig, Vector3(0.215, 0.045, 0.155), Vector3(0.0, 0.305, 0.0), "leather")
	_box(rig, Vector3(0.042, 0.034, 0.03), Vector3(0.0, 0.305, 0.079), "brass")
	# шея, воротник, скруглённые плечи и подол туники — силуэт «человека», не кегли
	_cyl(rig, 0.036, 0.040, 0.08, Vector3(0.0, 0.625, 0.0), skin_key, 8)
	_torus(rig, 0.050, 0.082, Vector3(0.0, 0.611, 0.0), accent_mat)
	for sh: int in [-1, 1]:
		_sphere(rig, 0.056, 0.105, Vector3(0.144 * float(sh), 0.548, 0.0), sleeve_mat, 8, 5)
	_box(rig, Vector3(0.218, 0.062, 0.152), Vector3(0.0, 0.282, 0.0), body_mat)
	# поясная сумка с клапаном — читаемая деталь снаряжения вблизи
	_box(rig, Vector3(0.066, 0.082, 0.056), Vector3(0.106, 0.274, 0.044), "backpack")
	_box(rig, Vector3(0.072, 0.026, 0.062), Vector3(0.106, 0.305, 0.044), "leather")
	_sphere(rig, 0.012, 0.024, Vector3(0.106, 0.296, 0.074), "brass", 6, 4)
	# передник/жилет/халат/табард — цветовой код роли спереди
	match role:
		"scientist":
			_box(rig, Vector3(0.225, 0.18, 0.155), Vector3(0.0, 0.305, 0.0), "white_coat")
			_box(rig, Vector3(0.155, 0.20, 0.028), Vector3(0.0, 0.43, 0.100), "white_coat")
			_box(rig, Vector3(0.045, 0.045, 0.025), Vector3(0.05, 0.495, 0.114), accent_mat)
			_box(rig, Vector3(0.105, 0.022, 0.028), Vector3(0.0, 0.695, 0.093), "glasses")
			# лацканы халата, нагрудный карман и ручка
			_box(rig, Vector3(0.03, 0.15, 0.03), Vector3(-0.058, 0.545, 0.083), "white_coat", Vector3(0.0, 0.0, 13.0))
			_box(rig, Vector3(0.03, 0.15, 0.03), Vector3(0.058, 0.545, 0.083), "white_coat", Vector3(0.0, 0.0, -13.0))
			_box(rig, Vector3(0.058, 0.042, 0.026), Vector3(-0.062, 0.352, 0.108), "white")
			_box(rig, Vector3(0.012, 0.058, 0.016), Vector3(-0.078, 0.378, 0.108), "brass")
			_box(rig, Vector3(0.13, 0.022, 0.028), Vector3(0.0, 0.585, 0.092), accent_mat)
		"builder":
			_box(rig, Vector3(0.16, 0.19, 0.03), Vector3(0.0, 0.44, 0.101), "highvis")
			_box(rig, Vector3(0.16, 0.03, 0.032), Vector3(0.0, 0.37, 0.102), "cream")
			_box(rig, Vector3(0.17, 0.026, 0.03), Vector3(0.0, 0.365, -0.098), "highvis")
			_box(rig, Vector3(0.035, 0.11, 0.035), Vector3(0.058, 0.52, 0.098), "cream")
		"cook":
			_box(rig, Vector3(0.145, 0.23, 0.03), Vector3(0.0, 0.385, 0.103), accent_mat)
			_box(rig, Vector3(0.10, 0.028, 0.035), Vector3(0.0, 0.535, 0.09), accent_mat)
			_box(rig, Vector3(0.105, 0.036, 0.04), Vector3(0.0, 0.592, 0.062), "apron_red")
			_box(rig, Vector3(0.045, 0.06, 0.03), Vector3(0.0, 0.40, 0.116), "cream")
		"artisan":
			_box(rig, Vector3(0.15, 0.235, 0.032), Vector3(0.0, 0.38, 0.103), "apron")
			_box(rig, Vector3(0.16, 0.028, 0.036), Vector3(0.0, 0.53, 0.10), "cream")
			_box(rig, Vector3(0.06, 0.07, 0.03), Vector3(0.055, 0.36, 0.118), "leather")
			_box(rig, Vector3(0.022, 0.075, 0.022), Vector3(-0.06, 0.50, 0.113), "wood_light", Vector3(0.0, 0.0, 24.0))
		"medic":
			_box(rig, Vector3(0.155, 0.20, 0.03), Vector3(0.0, 0.43, 0.101), "white_coat")
			_box(rig, Vector3(0.10, 0.032, 0.02), Vector3(0.0, 0.465, 0.12), "apron_red")
			_box(rig, Vector3(0.032, 0.10, 0.02), Vector3(0.0, 0.465, 0.12), "apron_red")
			# медицинская сумка на поясе с крестом
			_box(rig, Vector3(0.085, 0.095, 0.055), Vector3(-0.105, 0.287, 0.055), "white")
			_box(rig, Vector3(0.045, 0.018, 0.02), Vector3(-0.105, 0.30, 0.086), "apron_red")
			_box(rig, Vector3(0.018, 0.045, 0.02), Vector3(-0.105, 0.30, 0.086), "apron_red")
			_box(rig, Vector3(0.06, 0.035, 0.03), Vector3(0.055, 0.56, 0.083), "apron_red")
		"porter":
			# рюкзак с ковриком — всегда за спиной
			_box(rig, Vector3(0.18, 0.215, 0.105), Vector3(0.0, 0.455, -0.145), "backpack")
			_box(rig, Vector3(0.16, 0.035, 0.11), Vector3(0.0, 0.545, -0.145), "leather")
			_cyl(rig, 0.038, 0.038, 0.21, Vector3(0.0, 0.60, -0.16), "bedroll", 8, Vector3(0.0, 0.0, 90.0))
			_box(rig, Vector3(0.145, 0.035, 0.03), Vector3(0.0, 0.43, 0.103), accent_mat)
			# лямки рюкзака спереди
			_box(rig, Vector3(0.032, 0.20, 0.03), Vector3(-0.077, 0.50, 0.09), "leather", Vector3(-8.0, 0.0, 4.0))
			_box(rig, Vector3(0.032, 0.20, 0.03), Vector3(0.077, 0.50, 0.09), "leather", Vector3(-8.0, 0.0, -4.0))
			_box(rig, Vector3(0.07, 0.04, 0.035), Vector3(0.0, 0.565, 0.085), "brass")
		"farmer":
			_box(rig, Vector3(0.11, 0.032, 0.03), Vector3(0.0, 0.545, 0.075), accent_mat)
			# комбинезон: нагрудник, лямки и карман
			_box(rig, Vector3(0.135, 0.155, 0.03), Vector3(0.0, 0.432, 0.102), "steel_blue")
			_box(rig, Vector3(0.03, 0.17, 0.03), Vector3(-0.052, 0.552, 0.072), "steel_blue", Vector3(-16.0, 0.0, 0.0))
			_box(rig, Vector3(0.03, 0.17, 0.03), Vector3(0.052, 0.552, 0.072), "steel_blue", Vector3(-16.0, 0.0, 0.0))
			_box(rig, Vector3(0.072, 0.055, 0.03), Vector3(0.036, 0.408, 0.12), "leather")
			_sphere(rig, 0.012, 0.024, Vector3(-0.045, 0.474, 0.12), "brass", 6, 4)
			_sphere(rig, 0.012, 0.024, Vector3(0.045, 0.474, 0.12), "brass", 6, 4)
		"warrior":
			_box(rig, Vector3(0.145, 0.24, 0.03), Vector3(0.0, 0.43, 0.102), "tabard_red")
			_box(rig, Vector3(0.06, 0.06, 0.025), Vector3(0.0, 0.49, 0.114), "cream")
			_box(rig, Vector3(0.105, 0.022, 0.028), Vector3(0.0, 0.675, 0.097), "glasses")
			# наплечники и пояс из пластин
			for sh2: int in [-1, 1]:
				_sphere(rig, 0.067, 0.095, Vector3(0.148 * float(sh2), 0.566, 0.0), "armor_light", 8, 5)
				_box(rig, Vector3(0.092, 0.028, 0.115), Vector3(0.148 * float(sh2), 0.602, 0.0), "metal_dark")
			_box(rig, Vector3(0.075, 0.085, 0.032), Vector3(-0.06, 0.27, 0.075), "armor", Vector3(0.0, 0.0, -10.0))
			_box(rig, Vector3(0.075, 0.085, 0.032), Vector3(0.06, 0.27, 0.075), "armor", Vector3(0.0, 0.0, 10.0))
		"miner":
			_box(rig, Vector3(0.16, 0.035, 0.03), Vector3(0.0, 0.50, 0.10), accent_mat)
			_box(rig, Vector3(0.16, 0.035, 0.03), Vector3(0.0, 0.41, 0.101), accent_mat)
			_box(rig, Vector3(0.07, 0.075, 0.04), Vector3(-0.085, 0.30, 0.068), "leather")
			_box(rig, Vector3(0.185, 0.03, 0.03), Vector3(0.0, 0.36, -0.098), "highvis")
		_:
			_box(rig, Vector3(0.08, 0.035, 0.03), Vector3(0.0, 0.535, 0.085), accent_mat)
			_box(rig, Vector3(0.105, 0.04, 0.035), Vector3(0.0, 0.598, 0.062), accent_mat)
	if armour != "":
		_box(rig, Vector3(0.19, 0.16, 0.04), Vector3(0.0, 0.46, 0.095), "armor_light")
		_box(rig, Vector3(0.20, 0.04, 0.05), Vector3(0.0, 0.39, 0.095), "metal_dark")
	# --- руки: пивоты от плеча, кисти
	for side2: int in [-1, 1]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side2 < 0 else "ArmR"
		arm.position = Vector3(0.155 * float(side2), 0.54, 0.0)
		arm.rotation_degrees = Vector3(0.0, 0.0, 9.0 * float(side2))
		rig.add_child(arm)
		_mi(arm, _capsule_mesh(0.043, 0.25, 8, 4), sleeve_mat, Vector3(0.0, -0.115, 0.0))
		_sphere(arm, 0.04, 0.075, Vector3(0.0, -0.25, 0.0), skin_key, 8, 5)
		if role == "miner" or role == "builder" or role == "artisan" or role == "farmer":
			_box(arm, Vector3(0.088, 0.028, 0.09), Vector3(0.0, -0.205, 0.0), accent_mat)
	# --- голова, волосы, глаза
	_sphere(rig, 0.095, 0.19, Vector3(0.0, 0.69, 0.0), skin_key, 12, 7)
	_sphere(rig, 0.10, 0.15, Vector3(0.0, 0.718, -0.014), hair_key, 10, 6)
	_sphere(rig, 0.0135, 0.027, Vector3(-0.034, 0.695, 0.086), "eye", 6, 4)
	_sphere(rig, 0.0135, 0.027, Vector3(0.034, 0.695, 0.086), "eye", 6, 4)
	# нос, брови, рот и уши — лицо читается не только двумя точками глаз
	_sphere(rig, 0.017, 0.036, Vector3(0.0, 0.678, 0.094), skin_shade_key, 7, 4)
	_box(rig, Vector3(0.036, 0.009, 0.012), Vector3(-0.035, 0.722, 0.085), hair_key, Vector3(0.0, 0.0, -7.0))
	_box(rig, Vector3(0.036, 0.009, 0.012), Vector3(0.035, 0.722, 0.085), hair_key, Vector3(0.0, 0.0, 7.0))
	_box(rig, Vector3(0.034, 0.009, 0.012), Vector3(0.0, 0.650, 0.089), lip_key)
	_sphere(rig, 0.021, 0.044, Vector3(-0.094, 0.692, 0.0), skin_shade_key, 7, 4)
	_sphere(rig, 0.021, 0.044, Vector3(0.094, 0.692, 0.0), skin_shade_key, 7, 4)
	# борода у части колонистов (детерминированно по варианту)
	if v % 5 == 0 and (role == "farmer" or role == "miner" or role == "porter" or role == "warrior" or role == "builder" or role == "artisan"):
		_sphere(rig, 0.050, 0.052, Vector3(0.0, 0.636, 0.058), hair_key, 8, 4)
		_box(rig, Vector3(0.078, 0.022, 0.028), Vector3(0.0, 0.654, 0.088), hair_key)
	# --- головные уборы
	match hat:
		"hardhat":
			_cyl(rig, 0.15, 0.15, 0.028, Vector3(0.0, 0.752, 0.015), "hardhat", 12)
			_sphere(rig, 0.112, 0.15, Vector3(0.0, 0.765, 0.0), "hardhat", 12, 6)
			_sphere(rig, 0.056, 0.07, Vector3(0.0, 0.805, 0.0), "hardhat", 10, 5)
			_cyl(rig, 0.027, 0.027, 0.035, Vector3(0.0, 0.80, 0.108), "metal_dark", 8, Vector3(90.0, 0.0, 0.0))
			_sphere(rig, 0.022, 0.044, Vector3(0.0, 0.80, 0.133), "lamp", 8, 5)
		"straw":
			_cyl(rig, 0.182, 0.182, 0.025, Vector3(0.0, 0.756, 0.0), "straw", 12)
			_cyl(rig, 0.083, 0.10, 0.11, Vector3(0.0, 0.818, 0.0), "straw_dark", 10)
			_cyl(rig, 0.103, 0.103, 0.032, Vector3(0.0, 0.778, 0.0), "rust_orange", 10)
		"cap":
			var cap_mat: String = String(look.get("cap", "cap_brown"))
			_sphere(rig, 0.103, 0.13, Vector3(0.0, 0.75, -0.006), cap_mat, 12, 6)
			_box(rig, Vector3(0.20, 0.024, 0.11), Vector3(0.0, 0.748, 0.10), cap_mat)
			_sphere(rig, 0.018, 0.036, Vector3(0.0, 0.815, 0.0), cap_mat, 8, 4)
		"chef":
			_cyl(rig, 0.093, 0.086, 0.13, Vector3(0.0, 0.855, 0.0), "white", 12)
			_cyl(rig, 0.094, 0.094, 0.036, Vector3(0.0, 0.795, 0.0), "white", 12)
			_sphere(rig, 0.098, 0.075, Vector3(0.0, 0.922, 0.0), "white", 12, 6)
		"helmet":
			_sphere(rig, 0.112, 0.17, Vector3(0.0, 0.75, 0.0), "armor_light", 12, 7)
			_cyl(rig, 0.122, 0.122, 0.03, Vector3(0.0, 0.733, 0.0), "metal_dark", 12)
			_box(rig, Vector3(0.03, 0.075, 0.03), Vector3(0.0, 0.70, 0.102), "armor_light")
			_box(rig, Vector3(0.028, 0.10, 0.16), Vector3(0.0, 0.85, -0.015), "plume_red")
		_:
			# причёска: чёлка/височные пряди
			_box(rig, Vector3(0.10, 0.035, 0.03), Vector3(0.0, 0.748, 0.082), hair_key)
			if v % 2 == 0:
				_sphere(rig, 0.045, 0.08, Vector3(0.0, 0.735, -0.095), hair_key, 8, 5)
	# волосы из-под уборов (затылок/виски) и боковые пряди у причёсок
	if hat != "helmet" and hat != "chef":
		_sphere(rig, 0.070, 0.085, Vector3(0.0, 0.668, -0.066), hair_key, 8, 5)
	if hat == "hair":
		_box(rig, Vector3(0.032, 0.105, 0.070), Vector3(-0.086, 0.692, -0.012), hair_key)
		_box(rig, Vector3(0.032, 0.105, 0.070), Vector3(0.086, 0.692, -0.012), hair_key)
		if v % 3 == 0:
			_box(rig, Vector3(0.135, 0.16, 0.036), Vector3(0.0, 0.645, -0.090), hair_key)
	# --- инструменты/оружие
	if role_tool == "pickaxe" or tool == "pickaxe":
		var back_tool := Node3D.new()
		back_tool.name = "BackTool"
		back_tool.position = Vector3(0.075, 0.47, -0.11)
		back_tool.rotation_degrees = Vector3(0.0, 0.0, -30.0)
		rig.add_child(back_tool)
		_cyl(back_tool, 0.015, 0.017, 0.44, Vector3(0.0, 0.02, 0.0), "wood", 6)
		_box(back_tool, Vector3(0.245, 0.045, 0.04), Vector3(0.0, 0.235, 0.0), "metal_light", Vector3(0.0, 0.0, 4.0))
		_box(back_tool, Vector3(0.05, 0.06, 0.05), Vector3(0.0, 0.245, 0.0), "metal_dark")
	if role_tool == "hammer" or tool == "hammer":
		_cyl(rig, 0.014, 0.016, 0.19, Vector3(0.112, 0.285, 0.055), "wood", 6, Vector3(0.0, 0.0, 28.0))
		_box(rig, Vector3(0.085, 0.045, 0.05), Vector3(0.135, 0.365, 0.055), "metal_light", Vector3(0.0, 0.0, 28.0))
	for side3: int in [-1, 1]:
		var arm2: Node3D = rig.get_node_or_null("ArmL" if side3 < 0 else "ArmR") as Node3D
		if arm2 == null:
			continue
		# ремешок/обшлаг на запястье уже окрашен accent_mat; ниже — щит и меч
		if role == "warrior":
			if side3 < 0:
				_cyl(arm2, 0.118, 0.118, 0.035, Vector3(-0.035, -0.16, 0.068), "wood_light", 12, Vector3(90.0, 0.0, 0.0))
				_torus(arm2, 0.104, 0.138, Vector3(-0.035, -0.16, 0.078), "metal_dark", Vector3(90.0, 0.0, 0.0))
				_sphere(arm2, 0.043, 0.05, Vector3(-0.035, -0.16, 0.10), "metal_light", 10, 6)
				_box(arm2, Vector3(0.028, 0.20, 0.024), Vector3(-0.035, -0.16, 0.09), "brass")
				_box(arm2, Vector3(0.16, 0.028, 0.024), Vector3(-0.035, -0.16, 0.09), "brass")
			else:
				_cyl(arm2, 0.018, 0.018, 0.10, Vector3(0.0, -0.25, 0.035), "wood_dark", 7)
				_box(arm2, Vector3(0.125, 0.032, 0.05), Vector3(0.0, -0.305, 0.035), "brass")
				_box(arm2, Vector3(0.05, 0.29, 0.026), Vector3(0.0, -0.465, 0.035), "blade")
				_cyl(arm2, 0.036, 0.002, 0.085, Vector3(0.0, -0.65, 0.035), "blade", 4)
				_sphere(arm2, 0.024, 0.045, Vector3(0.0, -0.195, 0.035), "brass", 8, 5)
	# --- кольцо боя (включается в _place_unit, когда идёт бой/приказ атаки)
	var ring := MeshInstance3D.new()
	ring.name = "CombatRing"
	ring.mesh = _torus_mesh(0.25, 0.315)
	ring.material_override = _m("combat_ring")
	ring.position = Vector3(0.0, 0.045, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	root.add_child(ring)
	# --- иконка сна «z Z»
	var zzz := Label3D.new()
	zzz.name = "SleepZ"
	zzz.text = "z Z"
	zzz.font_size = 40
	zzz.pixel_size = 0.0046
	zzz.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	zzz.no_depth_test = true
	zzz.outline_size = 10
	zzz.outline_modulate = Color("12202c")
	zzz.modulate = Color("c8ecff")
	zzz.position = Vector3(0.20, 0.99, 0.0)
	zzz.visible = false
	root.add_child(zzz)
	# --- якорь для груза в руках
	var mount2 := Node3D.new()
	mount2.name = "CargoMount"
	mount2.position = Vector3(0.0, 0.40, 0.17)
	rig.add_child(mount2)

## Цвет ресурса для груза (запасной вариант, если GameData недоступна).
static func cargo_color(res_id: String) -> Color:
	match res_id:
		"wood": return Color("4f7a3d")
		"planks": return Color("b08a4a")
		"iron": return Color("8c8c96")
		"metal": return Color("c9a227")
		"iron_ingot": return Color("a8a8b8")
		"food": return Color("d9a441")
		"research": return Color("7fa6e8")
	return Color("c9a26b")

## Показать/убрать груз в руках колониста. carry_type/carry_amount — из Unit;
## color — цвет ресурса (обычно data.resource_entry(carry_type).color).
static func set_cargo(root: Node3D, carry_type: String, carry_amount: int, carry_capacity: int, color: Color) -> void:
	var mount: Node3D = root.get_node_or_null("Rig/CargoMount") as Node3D
	if mount == null:
		return
	for ch: Node in mount.get_children():
		mount.remove_child(ch)
		ch.queue_free()
	if carry_amount <= 0:
		return
	var cargo := Node3D.new()
	cargo.name = "Cargo"
	mount.add_child(cargo)
	var t: String = carry_type.to_lower()
	var band: String = _cm(color, "cargo", 0.8, 0.0)
	if t.find("wood") >= 0 or t.find("log") >= 0 or t.find("tree") >= 0:
		# связка брёвен
		_cyl(cargo, 0.04, 0.04, 0.30, Vector3(0.0, 0.025, 0.0), "cargo_wood", 8, Vector3(0.0, 0.0, 90.0))
		_cyl(cargo, 0.04, 0.04, 0.30, Vector3(0.015, 0.095, -0.03), "cargo_wood", 8, Vector3(0.0, 0.0, 90.0))
		_cyl(cargo, 0.04, 0.04, 0.30, Vector3(-0.01, 0.06, 0.045), "cargo_wood", 8, Vector3(0.0, 0.0, 90.0))
		_box(cargo, Vector3(0.04, 0.165, 0.13), Vector3(-0.085, 0.062, 0.0), band)
		_box(cargo, Vector3(0.04, 0.165, 0.13), Vector3(0.085, 0.062, 0.0), band)
		_cyl(cargo, 0.033, 0.033, 0.012, Vector3(-0.151, 0.025, 0.0), "wood_light", 8, Vector3(0.0, 0.0, 90.0))
		_cyl(cargo, 0.033, 0.033, 0.012, Vector3(-0.151, 0.095, -0.03), "wood_light", 8, Vector3(0.0, 0.0, 90.0))
	elif t.find("plank") >= 0 or t.find("board") >= 0:
		# стопка досок со стяжками
		for i: int in range(3):
			_box(cargo, Vector3(0.30, 0.032, 0.095), Vector3(0.0, -0.035 + 0.038 * float(i), -0.015 + 0.012 * float(i % 2)), "cargo_planks", Vector3(0.0, 4.0 * float(i - 1), 0.0))
		for sx: float in [-1.0, 1.0]:
			_box(cargo, Vector3(0.035, 0.12, 0.115), Vector3(0.09 * sx, 0.01, 0.0), "leather")
	elif t.find("ingot") >= 0:
		# серебристые слитки
		_box(cargo, Vector3(0.18, 0.058, 0.085), Vector3(-0.035, -0.045, 0.0), "cargo_ingot", Vector3(0.0, 8.0, 0.0))
		_box(cargo, Vector3(0.18, 0.058, 0.085), Vector3(0.035, -0.045, 0.025), "cargo_ingot", Vector3(0.0, -6.0, 0.0))
		_box(cargo, Vector3(0.18, 0.058, 0.085), Vector3(0.0, 0.018, 0.01), "cargo_ingot", Vector3(0.0, 3.0, 0.0))
		_box(cargo, Vector3(0.185, 0.016, 0.09), Vector3(0.0, 0.05, 0.01), "metal_light")
	elif t.find("metal") >= 0 or t.find("gold") >= 0:
		# золотые слитки и самородок
		_box(cargo, Vector3(0.17, 0.056, 0.085), Vector3(-0.02, -0.04, 0.0), "cargo_gold", Vector3(0.0, 5.0, 0.0))
		_box(cargo, Vector3(0.17, 0.056, 0.085), Vector3(0.025, -0.04, 0.02), "cargo_gold", Vector3(0.0, -7.0, 0.0))
		_sphere(cargo, 0.06, 0.09, Vector3(0.0, 0.04, 0.01), "cargo_gold", 8, 5)
		_box(cargo, Vector3(0.175, 0.014, 0.09), Vector3(0.0, 0.04, 0.01), band)
	elif t.find("food") >= 0 or t.find("grain") >= 0 or t.find("bread") >= 0:
		# корзина с провизией
		_box(cargo, Vector3(0.205, 0.115, 0.16), Vector3(0.0, -0.03, 0.0), "cargo_food")
		_box(cargo, Vector3(0.215, 0.028, 0.17), Vector3(0.0, 0.03, 0.0), "wood_dark")
		_sphere(cargo, 0.055, 0.085, Vector3(-0.045, 0.085, 0.0), "crop_pumpkin", 8, 5)
		_sphere(cargo, 0.05, 0.075, Vector3(0.035, 0.08, 0.02), "crop_green", 8, 5)
		_sphere(cargo, 0.04, 0.06, Vector3(0.07, 0.08, -0.035), "crop_gold", 8, 5)
		_cyl(cargo, 0.03, 0.035, 0.03, Vector3(-0.02, 0.075, -0.045), "cargo_food", 8)
	elif t.find("research") >= 0 or t.find("book") >= 0 or t.find("scroll") >= 0 or t.find("science") >= 0:
		# стопка книг и свиток
		_box(cargo, Vector3(0.19, 0.07, 0.135), Vector3(0.0, -0.045, 0.0), "cargo_research_blue", Vector3(0.0, -8.0, 0.0))
		_box(cargo, Vector3(0.18, 0.062, 0.125), Vector3(0.01, 0.015, 0.012), "cream", Vector3(0.0, 7.0, 0.0))
		_box(cargo, Vector3(0.17, 0.055, 0.115), Vector3(-0.005, 0.07, 0.0), "cargo_research_blue", Vector3(0.0, -3.0, 0.0))
		_cyl(cargo, 0.027, 0.027, 0.17, Vector3(0.02, 0.092, -0.055), "paper", 8, Vector3(0.0, 0.0, 90.0))
		_box(cargo, Vector3(0.04, 0.062, 0.02), Vector3(0.0, -0.02, 0.072), band)
	elif t.find("iron") >= 0 or t.find("ore") >= 0 or t.find("stone") >= 0 or t.find("coal") >= 0:
		# лоток с кусками руды/камня
		_box(cargo, Vector3(0.20, 0.09, 0.155), Vector3(0.0, -0.035, 0.0), "cargo_crate")
		_box(cargo, Vector3(0.21, 0.025, 0.165), Vector3(0.0, 0.015, 0.0), "wood_dark")
		_sphere(cargo, 0.058, 0.085, Vector3(-0.05, 0.07, 0.0), band, 8, 5)
		_sphere(cargo, 0.055, 0.08, Vector3(0.035, 0.075, 0.025), band, 8, 5)
		_sphere(cargo, 0.045, 0.07, Vector3(0.045, 0.065, -0.04), "cargo_ore", 8, 5)
		_sphere(cargo, 0.04, 0.06, Vector3(-0.02, 0.105, -0.025), "cargo_ore", 8, 5)
	else:
		# универсальный ящик с цветной обвязкой ресурса
		_box(cargo, Vector3(0.205, 0.15, 0.15), Vector3(0.0, 0.0, 0.0), "cargo_crate")
		for sx2: float in [-1.0, 1.0]:
			_box(cargo, Vector3(0.035, 0.16, 0.16), Vector3(0.065 * sx2, 0.0, 0.0), band)
		_box(cargo, Vector3(0.065, 0.04, 0.03), Vector3(0.0, 0.03, 0.085), "metal_light")
	var cap: int = maxi(carry_capacity, 1)
	var ratio: float = clampf(float(carry_amount) / float(cap), 0.0, 1.0)
	var sc: float = 0.84 + 0.18 * ratio
	cargo.scale = Vector3(sc, sc, sc)
