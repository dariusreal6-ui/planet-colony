extends RefCounted
## Процедурная «материальная» графика гекс-плиток 3D-вида поселения.
## Всё создаётся ОДИН раз (детерминированно, без внешних ассетов) и кэшируется:
##  * albedo + normal-текстуры для травы/леса/низин/холмов/гор/песка (FastNoiseLite
##    + ручные штрихи травы, цветы, листва, камешки, трещины, снежные пятна);
##  * albedo + normal для боковин колонн (земля/сухая почва/скала со слоями);
##  * бевел-крышка гекса (ArrayMesh с чуть скошенной тёмной кромкой — читаемые швы);
##  * шейдер воды (рябь/блики) и материалы для моря;
##  * крошечные процедурные детали на поверхности (травинки, цветы, камешки) — MultiMesh.
## Текстуры проецируются в мировых координатах (triplanar), поэтому соседние гексы
## и соседние острова образуют непрерывную поверхность без тысяч уникальных текстур.
## Модуль только визуальный: WorldState/симуляцию не трогает.

const TEX_SIZE: int = 128
## Масштаб мирового triplanar: сколько повторов текстуры на мировую единицу.
const TOP_SCALE: float = 0.72
const SIDE_SCALE: float = 0.92
## Варианты оттенка (по клетке) — 3 материала на тип рельефа, не больше.
const VARIANT_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0),
	Color(0.90, 0.94, 0.88),
	Color(1.0, 0.955, 0.875),
]
const SIDE_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0),
	Color(0.92, 0.94, 0.91),
	Color(1.0, 0.96, 0.90),
]
## Сдвиги выборки текстуры для 3 вариантов: каждый гекс показывает свой «кусок»
## бесшовной текстуры, поэтому рисунок не повторяется клетка-в-клетку.
const TOP_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(0.37, 0.23, 0.61),
	Vector3(0.68, 0.52, 0.19),
]
const SIDE_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(0.29, 0.41, 0.53),
	Vector3(0.61, 0.17, 0.34),
]

## Единая призма-колонна: боковины и бевел-крышка строятся по ОДНИМ И ТЕМ ЖЕ
## 6 вершинам полного circumradius 1.0 (pointy-top, вершина в +Z — как у
## CylinderMesh и гекс-сетки). Крышка НЕ свешивается за стенку: внешний контур
## не сужается к вершинам, поэтому на обрывах под кромкой нет полости/щели.
const COLUMN_RADIUS: float = 1.0
const CAP_INNER_RADIUS: float = 0.95
## Высота подъёма плоского верха над top_y (скошенная кромка уходит к стенке).
const CAP_BEVEL_H: float = 0.03
## Высота верхней плоскости над top_y (для деталей на поверхности).
const CAP_TOP_OFFSET: float = CAP_BEVEL_H

const WATER_SHADER = preload("res://scripts/ui/water_tile.gdshader")

## Палитры albedo. Цвета подобраны как конечный albedo (свет солнца/ambient
## умножается уже в рендере): чуть глубже и спокойнее, чем «кислотные» плоские цвета.
static var PALETTES: Dictionary = {
	"land": {
		"base": Color("3e4b31"), "light": Color("5a6642"), "dark": Color("252e1f"),
		"warm": Color("655d3c"), "accent": Color("b0a27a"), "accent2": Color("a88b52"),
		"side": "soil", "rough": 0.93,
	},
	"lowland": {
		"base": Color("33413a"), "light": Color("4b5b4a"), "dark": Color("1f2924"),
		"warm": Color("4c4a38"), "accent": Color("8c8a78"), "accent2": Color("6f6a86"),
		"side": "soil", "rough": 0.9,
	},
	"forest": {
		"base": Color("222f24"), "light": Color("344233"), "dark": Color("131c17"),
		"warm": Color("3d3b2a"), "accent": Color("5e4a31"), "accent2": Color("6b583a"),
		"side": "soil", "rough": 0.95,
	},
	"hills": {
		"base": Color("5c4d39"), "light": Color("786548"), "dark": Color("3c3125"),
		"warm": Color("585038"), "accent": Color("8b8270"), "accent2": Color("453d31"),
		"side": "dry", "rough": 0.96,
	},
	"mountain": {
		"base": Color("4e5158"), "light": Color("747880"), "dark": Color("303338"),
		"warm": Color("5c5a49"), "accent": Color("a3a8ae"), "accent2": Color("6c747d"),
		"side": "rock", "rough": 0.88,
	},
	"sand": {
		"base": Color("8a7851"), "light": Color("a28d62"), "dark": Color("64543a"),
		"warm": Color("95805a"), "accent": Color("c4b48f"), "accent2": Color("6d5c43"),
		"side": "dry", "rough": 0.95,
	},
}

static var SIDE_PALETTES: Dictionary = {
	"soil": {
		"base": Color("3b2d21"), "light": Color("584330"), "dark": Color("211811"),
		"accent": Color("665c4d"), "accent2": Color("1e1710"),
	},
	"dry": {
		"base": Color("51452f"), "light": Color("705e40"), "dark": Color("352b1d"),
		"accent": Color("7c7464"), "accent2": Color("2b2418"),
	},
	"rock": {
		"base": Color("44474e"), "light": Color("666a72"), "dark": Color("282b30"),
		"accent": Color("7a7e86"), "accent2": Color("1c1e22"),
	},
}

static var _tex: Dictionary = {}
## Плоские (без мип-уровней) копии albedo рельефа — основа для рудных tint-текстур.
static var _base_flat: Dictionary = {}
## Плоские копии БЕЗ растительного декора — основа рудных плиток (без травы/цветов).
static var _ore_base_flat: Dictionary = {}
static var _mats: Dictionary = {}
static var _detail_meshes: Dictionary = {}
static var _detail_mats: Dictionary = {}
static var _column_meshes: Dictionary = {}
static var _water_mat: ShaderMaterial = null
static var _sea_mat: ShaderMaterial = null
static var _tipped: Dictionary = {}
## Этап В2: пресет «Низкое» — без нормал-мап (проще шейдинг, меньше нагрузка).
static var _low_quality: bool = false


static func set_low_quality(flag: bool) -> void:
	_low_quality = flag
	for key: Variant in _mats.keys():
		var m: StandardMaterial3D = _mats[key] as StandardMaterial3D
		if m != null and m.normal_texture != null:
			m.normal_enabled = not flag

# ---------------------------------------------------------------- типы рельефа

## Семейство рельефа для текстуры/материала. Неизвестный тип → "" (плоский fallback).
static func terrain_family(terrain_id: String) -> String:
	var t: String = terrain_id.to_lower()
	if t.find("water") >= 0 or t.find("river") >= 0 or t.find("lake") >= 0 or t.find("sea") >= 0 or t.find("ocean") >= 0:
		return "water"
	if t.find("forest") >= 0 or t.find("wood") >= 0 or t.find("jungle") >= 0 or t.find("taiga") >= 0:
		return "forest"
	if t.find("mountain") >= 0 or t.find("rock") >= 0 or t.find("peak") >= 0 or t.find("cliff") >= 0:
		return "mountain"
	if t.find("hill") >= 0 or t.find("highland") >= 0:
		return "hills"
	if t.find("sand") >= 0 or t.find("beach") >= 0 or t.find("desert") >= 0 or t.find("dune") >= 0:
		return "sand"
	if t.find("low") >= 0 or t.find("swamp") >= 0 or t.find("marsh") >= 0 or t.find("meadow") >= 0 or t.find("grass") >= 0:
		return "lowland"
	if t.find("land") >= 0 or t.find("plain") >= 0 or t.find("soil") >= 0 or t.find("earth") >= 0:
		return "land"
	return ""

static func _palette(family: String) -> Dictionary:
	return PALETTES.get(family, PALETTES["land"]) as Dictionary

static func _side_kind(family: String) -> String:
	var pal: Dictionary = _palette(family)
	var k: String = String(pal.get("side", "soil"))
	return k if SIDE_PALETTES.has(k) else "soil"

static func _seed_of(tag: String) -> int:
	return WorldState.fnv1a_32("planet_tiles|" + tag)

# ---------------------------------------------------------------- материалы (кэш)

## Верхняя крышка гекса. family — из terrain_family(); variant 0..2 — оттенок клетки.
static func top_material(terrain_id: String, variant: int = 0) -> StandardMaterial3D:
	var fam: String = terrain_family(terrain_id)
	if fam == "" or fam == "water":
		return _fallback_material(terrain_id)
	var v: int = posmod(variant, VARIANT_TINTS.size())
	var key: String = "top|%s|%d" % [fam, v]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = _new_tile_material(fam, false, v)
	m.albedo_color = VARIANT_TINTS[v]
	m.roughness = float(_palette(fam).get("rough", 0.94))
	_mats[key] = m
	return m

## Боковина колонны. Материал общий для всех клеток семейства (3 оттенка).
static func side_material(terrain_id: String, variant: int = 0) -> StandardMaterial3D:
	var fam: String = terrain_family(terrain_id)
	if fam == "" or fam == "water":
		return _fallback_material(terrain_id)
	var kind: String = _side_kind(fam)
	var v: int = posmod(variant, SIDE_TINTS.size())
	var key: String = "side|%s|%d" % [kind, v]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = _new_tile_material(kind, true, v)
	m.albedo_color = SIDE_TINTS[v]
	m.roughness = 0.98
	_mats[key] = m
	return m

## Верх РУДНОГО гекса: та же детальная текстура рельефа, что у соседней плитки,
## но с цветовым тинтом и прожилками руды (не плоский цвет). Кэшируется по
## (семейство, руда, оттенок) — на все клетки один материал; текстура одна на
## (семейство, руда). Текстуры обычных плиток и их кэш не меняются.
static func ore_top_material(terrain_id: String, variant: int, ore_kind: String) -> StandardMaterial3D:
	var fam: String = terrain_family(terrain_id)
	if fam == "" or fam == "water" or ore_kind == "":
		return top_material(terrain_id, variant)
	var v: int = posmod(variant, VARIANT_TINTS.size())
	var key: String = "ore_top|%s|%s|%d" % [fam, ore_kind, v]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = _new_tile_material(fam, false, v)
	m.albedo_texture = _ore_albedo(fam, ore_kind)
	m.albedo_color = VARIANT_TINTS[v]
	# Контрастнее и заметно «живее» обычной породы: блики на прожилках.
	m.roughness = 0.70
	m.metallic = 0.18
	m.metallic_specular = 0.72
	_mats[key] = m
	return m

## Боковина рудного гекса: та же слоистая порода, подкрашенная в тон руды.
static func ore_side_material(terrain_id: String, variant: int, ore_kind: String) -> StandardMaterial3D:
	var fam: String = terrain_family(terrain_id)
	if fam == "" or fam == "water" or ore_kind == "":
		return side_material(terrain_id, variant)
	var kind: String = _side_kind(fam)
	var v: int = posmod(variant, SIDE_TINTS.size())
	var key: String = "ore_side|%s|%s|%d" % [kind, ore_kind, v]
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = _new_tile_material(kind, true, v)
	var st: Color = _ore_side_tint(ore_kind)
	m.albedo_color = Color(SIDE_TINTS[v].r * st.r, SIDE_TINTS[v].g * st.g, SIDE_TINTS[v].b * st.b)
	m.roughness = 0.98
	_mats[key] = m
	return m

## Плоский запасной материал для неизвестного типа рельефа (без текстуры).
static func _fallback_material(tag: String) -> StandardMaterial3D:
	var key: String = "fallback|" + tag
	if _mats.has(key):
		return _mats[key] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color("8fae5e")
	m.roughness = 0.95
	_mats[key] = m
	return m

# ---------------------------------------------------------------- бесшовный ландшафт (Этап В)

## Базовый цвет рельефа для вершинных цветов сглаженного меша (до умножения на
## нейтральную детальную текстуру). Вода красится отдельно шейдером.
static func smooth_base_color(terrain_id: String) -> Color:
	var fam: String = terrain_family(terrain_id)
	if fam == "" or fam == "water":
		return Color("5d7350")
	return _palette(fam).get("base", Color("5d7350")) as Color


## Цвет клетки для сглаженного меша: базовый тон биома; рудные жилы заметно
## подкрашиваются своим цветом (контрастнее обычной породы).
static func smooth_cell_color(terrain_id: String, ore_kind: String = "") -> Color:
	var c: Color = smooth_base_color(terrain_id)
	match ore_kind:
		"iron":
			c = c.lerp(Color("b3562d"), 0.55)
		"metal":
			c = c.lerp(Color("d9a12f"), 0.58)
		"coal":
			c = c.lerp(Color("1b1d24"), 0.62)
	return c


## Нейтральная (серая) бесшовная текстура мелкой фактуры для сглаженного меша:
## умножается на вершинный цвет, поэтому биомы получают свой цвет, а фактура
## остаётся общей и не даёт «картонных плиток» на стыках.
static func _smooth_detail_albedo() -> ImageTexture:
	if _tex.has("smooth_detail_a"):
		return _tex["smooth_detail_a"] as ImageTexture
	var size: int = TEX_SIZE
	var nz: ValueNoise = ValueNoise.new(0x51A7E)
	var nz2: ValueNoise = ValueNoise.new(0x51A7F)
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	for y: int in range(size):
		for x: int in range(size):
			var u: float = float(x) / float(size)
			var v: float = float(y) / float(size)
			var n: float = nz.fbm_tiled(u * 8.0, v * 8.0, 4, 8) * 0.72 + nz2.fbm_tiled(u * 24.0, v * 24.0, 2, 24) * 0.28
			var s: float = clampf(0.78 + n * 0.36, 0.0, 1.0)
			img.set_pixel(x, y, Color(s, s, s * 0.97))
	img.generate_mipmaps()
	var t: ImageTexture = ImageTexture.create_from_image(img)
	_tex["smooth_detail_a"] = t
	return t


## Материал сглаженного ландшафта: UV заданы как (world_pos.x, world_pos.z),
## albedo = вершинный цвет (смесь биомов) × нейтральная фактура; нормали меша
## сглажены по общим вершинам рёбер.
static func smooth_material() -> StandardMaterial3D:
	if _mats.has("smooth_ground"):
		return _mats["smooth_ground"] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = _smooth_detail_albedo()
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.normal_enabled = not _low_quality
	m.normal_texture = _top_normal("land")
	m.normal_scale = 0.55
	m.uv1_scale = Vector3(TOP_SCALE, TOP_SCALE, 1.0)
	m.uv1_triplanar = false
	m.uv1_world_triplanar = false
	m.roughness = 0.94
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats["smooth_ground"] = m
	return m


## Материал берегового откоса (стык сглаженного берега с водой/морем).
static func shore_material() -> StandardMaterial3D:
	if _mats.has("smooth_shore"):
		return _mats["smooth_shore"] as StandardMaterial3D
	var m: StandardMaterial3D = _new_tile_material("soil", true, 0)
	m.albedo_color = Color(0.78, 0.74, 0.66)
	m.uv1_scale = Vector3(SIDE_SCALE, SIDE_SCALE, SIDE_SCALE)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["smooth_shore"] = m
	return m


## Мягкая круглая контактная тень (под колонистами/деревьями): радиальный
## градиент в RGBA-текстуре, самолёт 1×1 в плоскости XZ.
static func blob_shadow_mesh() -> PlaneMesh:
	if _detail_meshes.has("blob_shadow"):
		return _detail_meshes["blob_shadow"] as PlaneMesh
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)
	pm.orientation = PlaneMesh.FACE_Y
	_detail_meshes["blob_shadow"] = pm
	return pm


static func blob_shadow_material() -> StandardMaterial3D:
	if _detail_mats.has("blob_shadow"):
		return _detail_mats["blob_shadow"] as StandardMaterial3D
	var size: int = 48
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	for y: int in range(size):
		for x: int in range(size):
			var dx: float = (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var dy: float = (float(y) + 0.5) / float(size) * 2.0 - 1.0
			var d: float = clampf(1.0 - sqrt(dx * dx + dy * dy), 0.0, 1.0)
			var a: float = smoothstep(0.0, 0.75, d) * 0.34
			img.set_pixel(x, y, Color(0.02, 0.025, 0.02, a))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(1, 1, 1, 1)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.render_priority = 1
	_detail_mats["blob_shadow"] = m
	return m

# ---------------------------------------------------------------- рудные tint-текстуры

## Множитель тона руды для верхней текстуры (базовый рисунок травы/грунта/камня
## сохраняется, меняется только цвет + сверху ложатся прожилки в _decor_ore).
static func _ore_tint(ore_kind: String) -> Color:
	match ore_kind:
		"iron":
			return Color(1.36, 0.68, 0.46)
		"metal":
			return Color(1.52, 1.16, 0.48)
		"coal":
			return Color(0.30, 0.31, 0.36)
	return Color(1.0, 1.0, 1.0)

static func _ore_side_tint(ore_kind: String) -> Color:
	match ore_kind:
		"iron":
			return Color(0.95, 0.76, 0.68)
		"metal":
			return Color(1.0, 0.88, 0.68)
		"coal":
			return Color(0.62, 0.63, 0.68)
	return Color(1.0, 1.0, 1.0)

## Albedo-текстура верха рудного гекса: копия базовой текстуры семейства,
## умноженная на тон руды, + цветные пятна, прожилки и блёстки. Кэш по
## (семейство, руда); обычные текстуры и их кэш не затрагиваются.
static func _ore_albedo(family: String, ore_kind: String) -> ImageTexture:
	var key: String = "ore_top_a|%s|%s" % [family, ore_kind]
	if _tex.has(key):
		return _tex[key] as ImageTexture
	var src: Image = _ore_base_image(family).duplicate()
	if src.get_format() != Image.FORMAT_RGB8:
		src.convert(Image.FORMAT_RGB8)
	var tint: Color = _ore_tint(ore_kind)
	for y: int in range(TEX_SIZE):
		for x: int in range(TEX_SIZE):
			var c: Color = src.get_pixel(x, y)
			src.set_pixel(x, y, Color(
				clampf(c.r * tint.r, 0.0, 1.0),
				clampf(c.g * tint.g, 0.0, 1.0),
				clampf(c.b * tint.b, 0.0, 1.0)))
	var rng: DetRng = DetRng.new(_seed_of("ore|%s|%s" % [family, ore_kind]))
	_decor_ore(src, ore_kind, rng)
	src.generate_mipmaps()
	var t: ImageTexture = ImageTexture.create_from_image(src)
	_tex[key] = t
	return t

## База для рудной плитки: тот же рельеф/порода, но без травяных штрихов и
## цветов — на угле/железе/металлах не должно быть «травы». Кэш по семейству.
static func _ore_base_image(family: String) -> Image:
	if _ore_base_flat.has(family):
		return _ore_base_flat[family] as Image
	var img: Image = _make_albedo(family, false)
	_ore_base_flat[family] = img
	return img

## Прожилки/пятна/блёстки руды поверх текстуры рельефа (полупрозрачно, чтобы
## рисунок обычной плитки читался под ними). Текстура тайлится по краям.
static func _decor_ore(img: Image, ore_kind: String, rng: DetRng) -> void:
	var patch: Color = Color("8a4a2e")
	var patch2: Color = Color("d06a3c")
	var vein_dark: Color = Color("4a261b")
	var vein_hi: Color = Color("e08450")
	var speck: Color = Color("f0b080")
	match ore_kind:
		"metal":
			patch = Color("a8752a")
			patch2 = Color("e6b23a")
			vein_dark = Color("5e4218")
			vein_hi = Color("ffe08a")
			speck = Color("fff0b0")
		"coal":
			patch = Color("14161c")
			patch2 = Color("3b4049")
			vein_dark = Color("08090c")
			vein_hi = Color("6a7380")
			speck = Color("aab3c0")
	# цветные пятна-залежи: ломают однотонность, но не закрывают базовый рисунок
	for i: int in range(20):
		var bx: float = rng.randf() * float(TEX_SIZE)
		var by: float = rng.randf() * float(TEX_SIZE)
		_blob(img, bx, by, 5.0 + rng.randf() * 12.0, patch if i % 2 == 0 else patch2, 0.21 + rng.randf() * 0.16)
	# прожилки: ломаные ветвящиеся линии (тёмная подложка + светлая жила)
	for vr: int in range(9):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var ang: float = rng.randf() * TAU
		var segs: int = 4 + int(rng.randf() * 4.0)
		for s: int in range(segs):
			var ln: float = 4.0 + rng.randf() * 7.0
			ang += (rng.randf() - 0.5) * 1.05
			var dx: float = cos(ang)
			var dy: float = sin(ang)
			_stroke(img, x, y, dx, dy, ln, vein_dark, 0.62)
			_stroke(img, x + dx * 0.6, y + dy * 0.6, dx, dy, ln * 0.72, vein_hi, 0.72)
			if rng.randf() < 0.45:
				var ba: float = ang + (0.72 if rng.randf() < 0.5 else -0.72)
				_stroke(img, x + dx * ln * 0.5, y + dy * ln * 0.5, cos(ba), sin(ba), ln * 0.55, vein_hi, 0.5)
			x += dx * ln
			y += dy * ln
	# мелкие блёстки/вкрапления
	for i2: int in range(90):
		var sx: int = int(rng.randf() * float(TEX_SIZE))
		var sy: int = int(rng.randf() * float(TEX_SIZE))
		_set_wrap(img, sx, sy, speck if rng.randf() < 0.6 else vein_hi, 0.62 + rng.randf() * 0.34)

static func _new_tile_material(kind: String, side: bool, variant: int = 0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	var vi: int = posmod(variant, TOP_OFFSETS.size())
	if side:
		m.albedo_texture = _side_albedo(kind)
		m.normal_enabled = not _low_quality
		m.normal_texture = _side_normal(kind)
		m.normal_scale = 0.85
		m.uv1_scale = Vector3(SIDE_SCALE, SIDE_SCALE, SIDE_SCALE)
		m.uv1_offset = SIDE_OFFSETS[vi]
		m.vertex_color_use_as_albedo = false
	else:
		m.albedo_texture = _top_albedo(kind)
		m.normal_enabled = not _low_quality
		m.normal_texture = _top_normal(kind)
		m.normal_scale = 0.9
		m.uv1_scale = Vector3(TOP_SCALE, TOP_SCALE, TOP_SCALE)
		m.uv1_offset = TOP_OFFSETS[vi]
		# Крышка — наш ArrayMesh с вершинными цветами (тёмный скос-кромка).
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.uv1_triplanar = true
	# Триплан в локальных координатах гекса + сдвиг на вариант: свои «куски»
	# бесшовной текстуры на клетку (world-triplanar давал бы один и тот же узор).
	m.uv1_world_triplanar = false
	m.uv1_triplanar_sharpness = 6.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## Единая колонна гекса: одна ArrayMesh, 2 поверхности:
##   0) плоский верх + скошенная кромка (vertex colors — тёмный бевел-шов);
##   1) боковины от bottom_y до top_y по тем же 6 вершинам радиуса 1.0.
## Внешний контур полный (circumradius 1.0) на всех вершинах; крышка и стенка
## сходятся в одной точке (r=1.0, y=top_y) — свеса/полости под кромкой нет.
## Кэшируется по высоте (top_y/bottom_y), так что на все клетки — 4–5 мешей.
static func column_mesh(top_y: float, bottom_y: float = -0.3) -> ArrayMesh:
	var key: int = int(round(top_y * 200.0)) * 10000 + int(round(bottom_y * 200.0))
	if _column_meshes.has(key):
		return _column_meshes[key] as ArrayMesh
	var n: int = 6
	var rad: Array[Vector3] = []
	var top_rim: Array[Vector3] = []
	var inner: Array[Vector3] = []
	var bottom: Array[Vector3] = []
	var bev_n: Array[Vector3] = []
	var flat_y: float = top_y + CAP_BEVEL_H
	for k: int in range(n):
		var ang: float = deg_to_rad(90.0 - 60.0 * float(k))
		var radial: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		rad.append(radial)
		top_rim.append(radial * COLUMN_RADIUS + Vector3(0.0, top_y, 0.0))
		inner.append(radial * CAP_INNER_RADIUS + Vector3(0.0, flat_y, 0.0))
		bottom.append(radial * COLUMN_RADIUS + Vector3(0.0, bottom_y, 0.0))
		# Нормаль скоса: dr=0.05, dy=0.03 → (0.03, 0.05) наружу-вверх.
		bev_n.append((radial * 0.514 + Vector3(0.0, 0.857, 0.0)).normalized())
	var mesh: ArrayMesh = ArrayMesh.new()
	# --- поверхность 0: верх + бевел
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top_col: Color = Color(1.0, 1.0, 0.985)
	var ring_col: Color = Color(0.93, 0.93, 0.90)
	var bev_in_col: Color = Color(0.80, 0.80, 0.76)
	var bev_out_col: Color = Color(0.52, 0.52, 0.48)
	for k2: int in range(n):
		var k3: int = (k2 + 1) % n
		# Верхняя грань (веер от центра), нормаль строго вверх.
		st.set_normal(Vector3.UP)
		st.set_color(top_col)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3(0.0, flat_y, 0.0))
		st.set_normal(Vector3.UP)
		st.set_color(ring_col)
		st.set_uv(Vector2(0.5 + inner[k3].x * 0.5, 0.5 + inner[k3].z * 0.5))
		st.add_vertex(inner[k3])
		st.set_normal(Vector3.UP)
		st.set_color(ring_col)
		st.set_uv(Vector2(0.5 + inner[k2].x * 0.5, 0.5 + inner[k2].z * 0.5))
		st.add_vertex(inner[k2])
		# Скос: от inner (r=0.95, y=top_y+0.03) к стенке (r=1.0, y=top_y).
		st.set_normal(bev_n[k2])
		st.set_color(bev_in_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(inner[k2])
		st.set_normal(bev_n[k3])
		st.set_color(bev_in_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(inner[k3])
		st.set_normal(bev_n[k3])
		st.set_color(bev_out_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(top_rim[k3])
		st.set_normal(bev_n[k2])
		st.set_color(bev_in_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(inner[k2])
		st.set_normal(bev_n[k3])
		st.set_color(bev_out_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(top_rim[k3])
		st.set_normal(bev_n[k2])
		st.set_color(bev_out_col)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(top_rim[k2])
	st.commit(mesh)
	# --- поверхность 1: боковины (обход и нормали — как у CylinderMesh[6])
	var ss: SurfaceTool = SurfaceTool.new()
	ss.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k4: int in range(n):
		var k5: int = (k4 + 1) % n
		var u0: float = float(k4) / float(n)
		var u1: float = float(k4 + 1) / float(n)
		ss.set_normal(rad[k4])
		ss.set_uv(Vector2(u0, 1.0))
		ss.add_vertex(top_rim[k4])
		ss.set_normal(rad[k5])
		ss.set_uv(Vector2(u1, 1.0))
		ss.add_vertex(top_rim[k5])
		ss.set_normal(rad[k4])
		ss.set_uv(Vector2(u0, 0.0))
		ss.add_vertex(bottom[k4])
		ss.set_normal(rad[k5])
		ss.set_uv(Vector2(u1, 1.0))
		ss.add_vertex(top_rim[k5])
		ss.set_normal(rad[k5])
		ss.set_uv(Vector2(u1, 0.0))
		ss.add_vertex(bottom[k5])
		ss.set_normal(rad[k4])
		ss.set_uv(Vector2(u0, 0.0))
		ss.add_vertex(bottom[k4])
	ss.commit(mesh)
	_column_meshes[key] = mesh
	return mesh

# ---------------------------------------------------------------- вода

## Материал водяных гексов (полупрозрачный, с рябью и бликами).
static func water_material() -> ShaderMaterial:
	if _water_mat != null:
		return _water_mat
	_water_mat = _new_water_material(
		Color(0.010, 0.038, 0.062), Color(0.032, 0.092, 0.118),
		Color(0.74, 0.66, 0.48), 0.85, 0.30, 0.30, 0.035, 0.90, 2.0)
	return _water_mat

## Материал моря вокруг острова (чуть глубже и спокойнее плиток).
static func sea_material() -> ShaderMaterial:
	if _sea_mat != null:
		return _sea_mat
	_sea_mat = _new_water_material(
		Color(0.006, 0.025, 0.048), Color(0.018, 0.062, 0.095),
		Color(0.72, 0.65, 0.50), 0.60, 0.25, 0.26, 0.02, 0.97, 2.0)
	return _sea_mat

static func _new_water_material(deep: Color, shallow: Color, glint: Color, wscale: float, wspeed: float, glint_s: float, foam_s: float, opacity: float, ripple: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = WATER_SHADER
	m.set_shader_parameter("deep_color", deep)
	m.set_shader_parameter("shallow_color", shallow)
	m.set_shader_parameter("glint_color", glint)
	m.set_shader_parameter("wave_scale", wscale)
	m.set_shader_parameter("wave_speed", wspeed)
	m.set_shader_parameter("glint_strength", glint_s)
	m.set_shader_parameter("foam_strength", foam_s)
	m.set_shader_parameter("opacity", opacity)
	m.set_shader_parameter("ripple_strength", ripple)
	return m

# ---------------------------------------------------------------- детали на земле

## Меши для MultiMesh-деталей: "blade" (травинка-конус), "flower" (бутон), "pebble".
static func detail_mesh(kind: String) -> Mesh:
	if _detail_meshes.has(kind):
		return _detail_meshes[kind] as Mesh
	var mesh: Mesh = null
	match kind:
		"blade":
			var c: CylinderMesh = CylinderMesh.new()
			c.top_radius = 0.0
			c.bottom_radius = 0.017
			c.height = 0.16
			c.radial_segments = 4
			c.rings = 1
			mesh = c
		"flower":
			var f: SphereMesh = SphereMesh.new()
			f.radius = 0.034
			f.height = 0.045
			f.radial_segments = 6
			f.rings = 3
			mesh = f
		_:
			var p: SphereMesh = SphereMesh.new()
			p.radius = 0.052
			p.height = 0.075
			p.radial_segments = 6
			p.rings = 3
			mesh = p
	_detail_meshes[kind] = mesh
	return mesh

## Материал деталей: albedo = цвет экземпляра MultiMesh (вершинный цвет).
static func detail_material(kind: String) -> StandardMaterial3D:
	if _detail_mats.has(kind):
		return _detail_mats[kind] as StandardMaterial3D
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.metallic = 0.0
	match kind:
		"blade":
			m.roughness = 0.95
		"flower":
			m.roughness = 0.8
		_:
			m.roughness = 0.98
	_detail_mats[kind] = m
	return m

# ---------------------------------------------------------------- генерация текстур

static func _top_albedo(family: String) -> ImageTexture:
	var key: String = "top_a|" + family
	if _tex.has(key):
		return _tex[key] as ImageTexture
	var img: Image = _make_albedo(family)
	var t: ImageTexture = ImageTexture.create_from_image(img)
	_tex[key] = t
	return t

static func _top_normal(family: String) -> ImageTexture:
	var key: String = "top_n|" + family
	if _tex.has(key):
		return _tex[key] as ImageTexture
	var tex: ImageTexture = _make_normal(_top_albedo(family).get_image(), 2.6)
	_tex[key] = tex
	return tex

static func _side_albedo(kind: String) -> ImageTexture:
	var key: String = "side_a|" + kind
	if _tex.has(key):
		return _tex[key] as ImageTexture
	var img: Image = _make_side_albedo(kind)
	var t: ImageTexture = ImageTexture.create_from_image(img)
	_tex[key] = t
	return t

static func _side_normal(kind: String) -> ImageTexture:
	var key: String = "side_n|" + kind
	if _tex.has(key):
		return _tex[key] as ImageTexture
	var tex: ImageTexture = _make_normal(_side_albedo(kind).get_image(), 2.2)
	_tex[key] = tex
	return tex

## Бесшовный слой шума (FastNoiseLite.get_seamless_image) в [0,1], 128×128.
static func _noise_layer(seed_v: int, freq: float, type_id: int, fractal_type: int, octaves: int) -> PackedFloat32Array:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.seed = seed_v
	n.noise_type = type_id
	n.frequency = freq
	n.fractal_type = fractal_type
	n.fractal_octaves = maxi(octaves, 1)
	n.fractal_gain = 0.5
	n.fractal_lacunarity = 2.0
	if type_id == FastNoiseLite.TYPE_CELLULAR:
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		n.cellular_jitter = 0.9
	if fractal_type == FastNoiseLite.FRACTAL_RIDGED:
		n.fractal_gain = 0.55
		n.fractal_lacunarity = 2.1
	var img: Image = n.get_seamless_image(TEX_SIZE, TEX_SIZE, false, false, 0.18, true)
	img.convert(Image.FORMAT_RGB8)
	var data: PackedByteArray = img.get_data()
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(TEX_SIZE * TEX_SIZE)
	for i: int in range(TEX_SIZE * TEX_SIZE):
		out[i] = float(data[i * 3]) / 255.0
	return out

static func _mix3(dark: Color, base: Color, light: Color, t: float) -> Color:
	if t < 0.5:
		return dark.lerp(base, clampf(t * 2.0, 0.0, 1.0))
	return base.lerp(light, clampf((t - 0.5) * 2.0, 0.0, 1.0))

## Albedo-текстура поверхности (бесшовная, 128×128, с мип-уровнями).
static func _make_albedo(family: String, decor: bool = true) -> Image:
	var pal: Dictionary = _palette(family)
	var sv: int = _seed_of("albedo|" + family)
	var macro: PackedFloat32Array = _noise_layer(sv + 11, 0.018, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_FBM, 3)
	var mid: PackedFloat32Array = _noise_layer(sv + 23, 0.055, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_FBM, 3)
	var fine: PackedFloat32Array = _noise_layer(sv + 37, 0.17, FastNoiseLite.TYPE_SIMPLEX, FastNoiseLite.FRACTAL_FBM, 2)
	var cell: PackedFloat32Array = _noise_layer(sv + 41, 0.085, FastNoiseLite.TYPE_CELLULAR, FastNoiseLite.FRACTAL_NONE, 1)
	var ridge: PackedFloat32Array = _noise_layer(sv + 53, 0.032, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_RIDGED, 3)
	var img: Image = Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var base: Color = pal["base"] as Color
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var warm: Color = pal["warm"] as Color
	var accent: Color = pal["accent"] as Color
	var accent2: Color = pal["accent2"] as Color
	for y: int in range(TEX_SIZE):
		var v: float = float(y) / float(TEX_SIZE)
		for x: int in range(TEX_SIZE):
			var i: int = y * TEX_SIZE + x
			var c: Color = base
			match family:
				"forest":
					var t: float = clampf(0.5 + (macro[i] - 0.5) * 1.15 + (mid[i] - 0.5) * 0.58, 0.0, 1.0)
					c = _mix3(dark, base, light, t)
					# мох: тёплые зелёно-жёлтые пятна
					var moss_w: float = smoothstep(0.50, 0.80, mid[i] * 0.6 + ridge[i] * 0.4)
					c = c.lerp(warm, moss_w * 0.34)
					# тёмный гумус между «кочками»
					c = c.lerp(dark, smoothstep(0.50, 0.86, cell[i]) * 0.30)
					c = c.lerp(light, smoothstep(0.64, 0.94, 1.0 - fine[i]) * 0.22)
				"mountain":
					var facet: float = clampf(0.5 + (ridge[i] - 0.5) * 1.45 + (macro[i] - 0.5) * 0.42 + (mid[i] - 0.5) * 0.28, 0.0, 1.0)
					c = _mix3(dark, base, light, facet)
					# прожилки и тёплый лишайник
					c = c.lerp(light, smoothstep(0.62, 0.86, mid[i]) * 0.2)
					c = c.lerp(warm, smoothstep(0.70, 0.90, 1.0 - ridge[i]) * smoothstep(0.45, 0.7, cell[i]) * 0.22)
					c = c.lerp(dark, smoothstep(0.58, 0.90, 1.0 - fine[i]) * 0.24)
					# снежные пятна на светлых гребнях
					var snow_w: float = smoothstep(0.62, 0.84, macro[i] * 0.55 + ridge[i] * 0.45)
					snow_w = clampf(snow_w * (0.8 + fine[i] * 0.35), 0.0, 1.0)
					c = c.lerp(accent, snow_w * 0.86)
					c = c.lerp(accent2, snow_w * (1.0 - fine[i]) * 0.22)
				"hills":
					var t2: float = clampf(0.5 + (macro[i] - 0.5) * 1.0 + (mid[i] - 0.5) * 0.5, 0.0, 1.0)
					c = _mix3(dark, base, light, t2)
					# сухая трава на склонах
					var grass_w: float = smoothstep(0.48, 0.78, mid[i] * 0.55 + (1.0 - macro[i]) * 0.45)
					c = c.lerp(warm, grass_w * 0.42)
					c = c.lerp(dark, smoothstep(0.58, 0.88, fine[i]) * 0.24)
					c = c.lerp(light, smoothstep(0.66, 0.93, 1.0 - fine[i]) * 0.2)
				"sand":
					var rip: float = 0.5 + 0.5 * sin(v * TAU * 5.0 + (macro[i] - 0.5) * 7.0 + (mid[i] - 0.5) * 3.0)
					var t3: float = clampf(0.28 + rip * 0.42 + (macro[i] - 0.5) * 0.5, 0.0, 1.0)
					c = _mix3(dark, base, light, t3)
					c = c.lerp(dark, smoothstep(0.64, 0.9, fine[i]) * 0.18)
					c = c.lerp(dark, smoothstep(0.64, 0.88, 1.0 - fine[i]) * 0.12)
				_:
					# land / lowland — луговая трава
					var t4: float = clampf(0.5 + (macro[i] - 0.5) * 1.05 + (mid[i] - 0.5) * 0.55, 0.0, 1.0)
					c = _mix3(dark, base, light, t4)
					var dry_w: float = smoothstep(0.52, 0.80, mid[i] * 0.55 + macro[i] * 0.45)
					if family == "lowland":
						dry_w *= 0.55
					c = c.lerp(warm, dry_w * 0.34)
					# сырые тёмные ложбинки низин
					if family == "lowland":
						c = c.lerp(dark, smoothstep(0.55, 0.86, 1.0 - macro[i]) * 0.26)
					c = c.lerp(dark, smoothstep(0.58, 0.88, fine[i]) * 0.28)
					c = c.lerp(light, smoothstep(0.63, 0.92, 1.0 - fine[i]) * 0.24)
			img.set_pixel(x, y, c)
	var rng: DetRng = DetRng.new(_seed_of("decor|" + family))
	if decor:
		match family:
			"forest":
				_decor_forest(img, pal, rng)
			"mountain":
				_decor_mountain(img, pal, rng)
			"hills":
				_decor_hills(img, pal, rng)
			"sand":
				_decor_sand(img, pal, rng)
			"lowland":
				_decor_grass(img, pal, rng, 190, 46)
				_decor_flowers(img, pal, rng, 16, 12)
			_:
				_decor_grass(img, pal, rng, 160, 34)
				_decor_flowers(img, pal, rng, 10, 8)
		# Плоская копия (без мип-уровней) — база для обычных рудных tint-текстур.
		_base_flat[family] = img.duplicate()
		img.generate_mipmaps()
	return img

## Albedo-текстура боковины колонны: слоистая земля/сухая почва/скала.
static func _make_side_albedo(kind: String) -> Image:
	var pal: Dictionary = SIDE_PALETTES.get(kind, SIDE_PALETTES["soil"]) as Dictionary
	var sv: int = _seed_of("side|" + kind)
	var macro: PackedFloat32Array = _noise_layer(sv + 3, 0.022, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_FBM, 3)
	var mid: PackedFloat32Array = _noise_layer(sv + 7, 0.065, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_FBM, 3)
	var fine: PackedFloat32Array = _noise_layer(sv + 13, 0.19, FastNoiseLite.TYPE_SIMPLEX, FastNoiseLite.FRACTAL_FBM, 2)
	var img: Image = Image.create_empty(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var base: Color = pal["base"] as Color
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var accent: Color = pal["accent"] as Color
	for y: int in range(TEX_SIZE):
		var v: float = float(y) / float(TEX_SIZE)
		for x: int in range(TEX_SIZE):
			var i: int = y * TEX_SIZE + x
			# Горизонтальные слои (периодичны по y), слегка волнистые от шума.
			var band: float = 0.5 + 0.5 * sin(v * TAU * 3.0 + (macro[i] - 0.5) * 6.0 + (mid[i] - 0.5) * 2.2)
			var t: float = clampf(0.34 + (band - 0.5) * 0.72 + (macro[i] - 0.5) * 0.55 + (mid[i] - 0.5) * 0.35, 0.0, 1.0)
			var c: Color = _mix3(dark, base, light, t)
			c = c.lerp(dark, smoothstep(0.55, 0.88, fine[i]) * 0.28)
			c = c.lerp(light, smoothstep(0.68, 0.93, 1.0 - fine[i]) * 0.18)
			# редкие светлые прожилки
			c = c.lerp(accent, smoothstep(0.74, 0.95, mid[i]) * 0.14)
			img.set_pixel(x, y, c)
	var rng: DetRng = DetRng.new(_seed_of("side_decor|" + kind))
	_decor_side(img, kind, pal, rng)
	img.generate_mipmaps()
	return img

## Нормаль-карта из яркости albedo (микрорельеф: травинки, трещины, камешки).
static func _make_normal(albedo_img: Image, strength: float) -> ImageTexture:
	var s: int = TEX_SIZE
	var lum: PackedFloat32Array = PackedFloat32Array()
	lum.resize(s * s)
	var data: PackedByteArray = albedo_img.get_data()
	for i: int in range(s * s):
		lum[i] = (float(data[i * 3]) * 0.30 + float(data[i * 3 + 1]) * 0.59 + float(data[i * 3 + 2]) * 0.11) / 255.0
	var out: Image = Image.create_empty(s, s, false, Image.FORMAT_RGB8)
	for y: int in range(s):
		var ym: int = (y - 1 + s) % s
		var yp: int = (y + 1) % s
		for x: int in range(s):
			var xm: int = (x - 1 + s) % s
			var xp: int = (x + 1) % s
			var dx: float = (lum[y * s + xp] - lum[y * s + xm]) * strength
			var dy: float = (lum[yp * s + x] - lum[ym * s + x]) * strength
			var n: Vector3 = Vector3(-dx, -dy, 1.0).normalized()
			out.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	out.generate_mipmaps()
	return ImageTexture.create_from_image(out)

# ---------------------------------------------------------------- рисование деталей

static func _set_wrap(img: Image, x: int, y: int, c: Color, a: float = 1.0) -> void:
	var px: int = posmod(x, TEX_SIZE)
	var py: int = posmod(y, TEX_SIZE)
	if a >= 0.995:
		img.set_pixel(px, py, c)
	else:
		var old: Color = img.get_pixel(px, py)
		img.set_pixel(px, py, old.lerp(c, clampf(a, 0.0, 1.0)))

## Короткий штрих (травинка/веточка/трещинка) с переносом через край текстуры.
static func _stroke(img: Image, x0: float, y0: float, dx: float, dy: float, length: float, col: Color, alpha: float) -> void:
	var steps: int = maxi(1, int(ceil(length)))
	for i: int in range(steps + 1):
		var t: float = length * float(i) / float(steps)
		_set_wrap(img, int(round(x0 + dx * t)), int(round(y0 + dy * t)), col, alpha)
		# лёгкая «толщина» у основания
		if i < 2:
			_set_wrap(img, int(round(x0 + dx * t)) + 1, int(round(y0 + dy * t)), col, alpha * 0.45)

## Мягкое круглое пятно (мох, камешек, снег, бутон) с переносом через край.
static func _blob(img: Image, cx: float, cy: float, r: float, col: Color, alpha: float) -> void:
	var x0: int = int(floor(cx - r))
	var x1: int = int(ceil(cx + r))
	var y0: int = int(floor(cy - r))
	var y1: int = int(ceil(cy + r))
	for yy: int in range(y0, y1 + 1):
		for xx: int in range(x0, x1 + 1):
			var dx: float = float(xx) - cx
			var dy: float = float(yy) - cy
			var d: float = sqrt(dx * dx + dy * dy)
			if d <= r + 0.2:
				var a: float = alpha * clampf(1.25 - d / maxf(r, 0.001), 0.0, 1.0)
				_set_wrap(img, xx, yy, col, minf(a, 1.0))

static func _decor_grass(img: Image, pal: Dictionary, rng: DetRng, strokes: int, tufts: int) -> void:
	var light: Color = pal["light"] as Color
	var base: Color = pal["base"] as Color
	var dark: Color = pal["dark"] as Color
	# тонкие одиночные травинки
	for i: int in range(strokes):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var ang: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.15
		var ln: float = 2.5 + rng.randf() * 4.6
		var c: Color = light.lerp(base, rng.randf() * 0.65).lerp(dark, rng.randf() * 0.35)
		_stroke(img, x, y, cos(ang), sin(ang), ln, c, 0.28 + rng.randf() * 0.34)
	# пучки-кочки (несколько штрихов из одной точки)
	for i2: int in range(tufts):
		var cx: float = rng.randf() * float(TEX_SIZE)
		var cy: float = rng.randf() * float(TEX_SIZE)
		var cnt: int = 3 + int(rng.randf() * 2.99)
		for k: int in range(cnt):
			var a2: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.55
			var l2: float = 3.0 + rng.randf() * 4.2
			var c2: Color = dark.lerp(base, 0.3 + rng.randf() * 0.45)
			_stroke(img, cx + (rng.randf() - 0.5) * 2.4, cy + (rng.randf() - 0.5) * 1.8, cos(a2), sin(a2), l2, c2, 0.34 + rng.randf() * 0.24)

static func _decor_flowers(img: Image, pal: Dictionary, rng: DetRng, count: int, clusters: int) -> void:
	var a1: Color = pal["accent"] as Color
	var a2: Color = pal["accent2"] as Color
	for i: int in range(clusters):
		var cx: float = rng.randf() * float(TEX_SIZE)
		var cy: float = rng.randf() * float(TEX_SIZE)
		var n: int = 1 + int(rng.randf() * 2.0)
		for k: int in range(n):
			var fx: float = cx + (rng.randf() - 0.5) * 5.0
			var fy: float = cy + (rng.randf() - 0.5) * 5.0
			var col: Color = a1 if rng.randf() < 0.62 else a2
			var r: float = 0.85 + rng.randf() * 0.7
			_blob(img, fx + 0.6, fy + 0.6, r + 0.9, Color(0.10, 0.15, 0.08), 0.5)
			_blob(img, fx, fy, r, col, 0.92)
			_set_wrap(img, int(round(fx)), int(round(fy)), col.lightened(0.28), 0.7)

static func _decor_forest(img: Image, pal: Dictionary, rng: DetRng) -> void:
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var warm: Color = pal["warm"] as Color
	var a1: Color = pal["accent"] as Color
	var a2: Color = pal["accent2"] as Color
	# мшистые подушки
	for i: int in range(16):
		_blob(img, rng.randf() * float(TEX_SIZE), rng.randf() * float(TEX_SIZE), 3.5 + rng.randf() * 5.0, warm.lightened(0.12), 0.2)
	# опавшая листва/хвоя: короткие цветные мазки
	for i2: int in range(150):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var ang: float = rng.randf() * TAU
		var ln: float = 1.4 + rng.randf() * 2.6
		var r: float = rng.randf()
		var c: Color = a1 if r < 0.36 else (a2 if r < 0.62 else (warm if r < 0.82 else dark))
		_stroke(img, x, y, cos(ang), sin(ang), ln, c.lerp(dark, rng.randf() * 0.25), 0.32 + rng.randf() * 0.34)
	# сухие веточки
	for i3: int in range(15):
		var x3: float = rng.randf() * float(TEX_SIZE)
		var y3: float = rng.randf() * float(TEX_SIZE)
		var a3: float = rng.randf() * TAU
		_stroke(img, x3, y3, cos(a3), sin(a3), 4.0 + rng.randf() * 5.5, dark.lerp(a1, 0.35), 0.55)
	# яркие травинки и молодые побеги
	for i4: int in range(38):
		var x4: float = rng.randf() * float(TEX_SIZE)
		var y4: float = rng.randf() * float(TEX_SIZE)
		var a4: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.5
		_stroke(img, x4, y4, cos(a4), sin(a4), 2.0 + rng.randf() * 3.4, light.lerp(warm, rng.randf() * 0.5), 0.34 + rng.randf() * 0.3)
	# редкие маленькие грибы/ягоды (цветные точки)
	for i5: int in range(5):
		var fx: float = rng.randf() * float(TEX_SIZE)
		var fy: float = rng.randf() * float(TEX_SIZE)
		_blob(img, fx, fy + 0.7, 1.4, dark.darkened(0.25), 0.55)
		_blob(img, fx, fy, 1.0, (Color("e2c48a") if i5 % 2 == 0 else a1.lightened(0.15)), 0.9)

static func _decor_hills(img: Image, pal: Dictionary, rng: DetRng) -> void:
	var light: Color = pal["light"] as Color
	var base: Color = pal["base"] as Color
	var dark: Color = pal["dark"] as Color
	var warm: Color = pal["warm"] as Color
	var accent: Color = pal["accent"] as Color
	# сухие травинки
	for i: int in range(175):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var ang: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.3
		var ln: float = 2.2 + rng.randf() * 3.8
		var c: Color = light.lerp(warm, rng.randf() * 0.65).lerp(dark, rng.randf() * 0.35)
		_stroke(img, x, y, cos(ang), sin(ang), ln, c, 0.36 + rng.randf() * 0.34)
	# кочки сухой травы
	for i2: int in range(30):
		var cx: float = rng.randf() * float(TEX_SIZE)
		var cy: float = rng.randf() * float(TEX_SIZE)
		for k: int in range(3):
			var a2: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.5
			_stroke(img, cx + (rng.randf() - 0.5) * 2.2, cy + (rng.randf() - 0.5) * 1.5, cos(a2), sin(a2), 3.0 + rng.randf() * 3.5, dark.lerp(warm, 0.55), 0.42)
	# камешки: тень + тело + блик
	for i3: int in range(24):
		var px: float = rng.randf() * float(TEX_SIZE)
		var py: float = rng.randf() * float(TEX_SIZE)
		var r: float = 1.0 + rng.randf() * 1.9
		_blob(img, px + 0.9, py + 1.0, r + 0.5, Color(0.13, 0.11, 0.08), 0.45)
		var stone: Color = accent.lerp(dark, rng.randf() * 0.55)
		_blob(img, px, py, r, stone, 0.92)
		_blob(img, px - r * 0.28, py - r * 0.32, r * 0.45, stone.lightened(0.28), 0.8)
	# трещинки
	for i4: int in range(8):
		var x4: float = rng.randf() * float(TEX_SIZE)
		var y4: float = rng.randf() * float(TEX_SIZE)
		var a4: float = (rng.randf() - 0.5) * 1.4
		_stroke(img, x4, y4, cos(a4), sin(a4), 4.0 + rng.randf() * 5.0, dark.darkened(0.3), 0.42)

static func _decor_mountain(img: Image, pal: Dictionary, rng: DetRng) -> void:
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var warm: Color = pal["warm"] as Color
	var accent: Color = pal["accent"] as Color
	# снежные потёки/пятна
	for i: int in range(30):
		var sx: float = rng.randf() * float(TEX_SIZE)
		var sy: float = rng.randf() * float(TEX_SIZE)
		var a: float = -PI * 0.5 + (rng.randf() - 0.5) * 0.8
		_stroke(img, sx, sy, cos(a), sin(a), 3.0 + rng.randf() * 6.0, accent, 0.30 + rng.randf() * 0.35)
		_blob(img, sx, sy, 1.4 + rng.randf() * 1.6, accent, 0.45)
	# трещины: ломаные тёмные линии
	for i2: int in range(16):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var a2: float = rng.randf() * TAU
		var segs: int = 3 + int(rng.randf() * 4.0)
		for k: int in range(segs):
			var l: float = 2.5 + rng.randf() * 3.0
			a2 += (rng.randf() - 0.5) * 1.1
			_stroke(img, x, y, cos(a2), sin(a2), l, dark.darkened(0.35), 0.55)
			x += cos(a2) * l
			y += sin(a2) * l
	# лишайник и мелкая крошка
	for i3: int in range(42):
		var lx: float = rng.randf() * float(TEX_SIZE)
		var ly: float = rng.randf() * float(TEX_SIZE)
		_blob(img, lx, ly, 0.8 + rng.randf() * 1.4, warm.lerp(light, rng.randf() * 0.5), 0.42)
	for i4: int in range(60):
		var cx: float = rng.randf() * float(TEX_SIZE)
		var cy: float = rng.randf() * float(TEX_SIZE)
		_set_wrap(img, int(cx), int(cy), (light if rng.randf() < 0.5 else dark), 0.5)

static func _decor_sand(img: Image, pal: Dictionary, rng: DetRng) -> void:
	var dark: Color = pal["dark"] as Color
	var light: Color = pal["light"] as Color
	for i: int in range(70):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		_set_wrap(img, int(x), int(y), dark if rng.randf() < 0.6 else light, 0.45)
	for i2: int in range(12):
		var px: float = rng.randf() * float(TEX_SIZE)
		var py: float = rng.randf() * float(TEX_SIZE)
		var r: float = 0.8 + rng.randf() * 1.3
		_blob(img, px + 0.7, py + 0.8, r + 0.4, Color(0.14, 0.11, 0.07), 0.4)
		_blob(img, px, py, r, light.lerp(dark, rng.randf() * 0.5), 0.9)

static func _decor_side(img: Image, kind: String, pal: Dictionary, rng: DetRng) -> void:
	var light: Color = pal["light"] as Color
	var dark: Color = pal["dark"] as Color
	var accent: Color = pal["accent"] as Color
	var acc2: Color = pal["accent2"] as Color
	# мелкие камешки/вкрапления
	for i: int in range(26):
		var x: float = rng.randf() * float(TEX_SIZE)
		var y: float = rng.randf() * float(TEX_SIZE)
		var r: float = 0.8 + rng.randf() * 1.6
		_blob(img, x + 0.8, y + 0.8, r + 0.4, Color(0.05, 0.04, 0.035), 0.4)
		var c: Color = accent.lerp(dark, rng.randf() * 0.55)
		_blob(img, x, y, r, c, 0.8)
		_blob(img, x - r * 0.25, y - r * 0.3, r * 0.4, c.lightened(0.25), 0.6)
	# трещины (особенно у скалы)
	var cracks: int = 12 if kind == "rock" else 6
	for i2: int in range(cracks):
		var x2: float = rng.randf() * float(TEX_SIZE)
		var y2: float = rng.randf() * float(TEX_SIZE)
		var a2: float = (rng.randf() - 0.5) * 1.1
		var segs: int = 3 + int(rng.randf() * 3.0)
		for k: int in range(segs):
			var l: float = 3.0 + rng.randf() * 4.0
			a2 += (rng.randf() - 0.5) * 0.8
			_stroke(img, x2, y2, cos(a2), sin(a2), l, acc2, 0.6)
			x2 += cos(a2) * l
			y2 += sin(a2) * l
	# корешки/прожилки
	var roots: int = 8 if kind == "soil" else 3
	for i3: int in range(roots):
		var x3: float = rng.randf() * float(TEX_SIZE)
		var y3: float = rng.randf() * float(TEX_SIZE)
		var a3: float = -PI * 0.5 + (rng.randf() - 0.5) * 1.3
		_stroke(img, x3, y3, cos(a3), sin(a3), 3.0 + rng.randf() * 5.0, dark.darkened(0.25), 0.55)
	# светлая крошка
	for i4: int in range(34):
		var sx: float = rng.randf() * float(TEX_SIZE)
		var sy: float = rng.randf() * float(TEX_SIZE)
		_set_wrap(img, int(sx), int(sy), light if rng.randf() < 0.5 else accent, 0.45)
