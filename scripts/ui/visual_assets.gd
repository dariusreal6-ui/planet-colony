class_name VisualAssets
extends RefCounted
## Визуальный слой (этап 6): процедурные текстуры тайлов и спрайты, созданные ОДИН раз
## и закэшированные (см. data/visual.json — палитра, размеры).
## Только чтение: ничего не пишет в WorldState и не влияет на симуляцию.
## Случайность визуала — отдельный DetRng с seed из имени ресурса (не глобальный randf()).

const DEFAULT_TILE: int = 32
const DEFAULT_VARIATIONS: int = 3

## Папка с готовыми тайлами (если файлы есть — берутся они, иначе процедурные).
const TILE_DIR: String = "assets/tiles"

static var _tiles: Dictionary = {}
static var _sprites: Dictionary = {}
static var _files: Dictionary = {}

## Палитра рельефа из data/visual.json (если есть) или цвет из terrain.json.
static func terrain_color(data: GameData, terrain_id: String) -> Color:
	var pal: Variant = data.visual_cfg("palette", {})
	if pal is Dictionary and (pal as Dictionary).has(terrain_id):
		return _from_array((pal as Dictionary)[terrain_id])
	var entry: Dictionary = data.terrain_entry(terrain_id)
	return Color(String(entry.get("color", "#808080")))


static func biome_color(data: GameData, biome_id: String) -> Color:
	var entry: Dictionary = data.biome_entry(biome_id)
	return Color(String(entry.get("color", "#6f9a4a")))


static func _from_array(v: Variant) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v as Array
		return Color(float(a[0]) / 255.0, float(a[1]) / 255.0, float(a[2]) / 255.0)
	return Color("#808080")


static func tile_size(data: GameData) -> int:
	var v: Variant = data.visual_cfg("tile_size", DEFAULT_TILE)
	return maxi(8, int(v if v != null else DEFAULT_TILE))


static func variations(data: GameData) -> int:
	var v: Variant = data.visual_cfg("tile_variations", DEFAULT_VARIATIONS)
	return clampi(int(v if v != null else DEFAULT_VARIATIONS), 1, 6)


## Детерминированный номер вариации тайла для клетки (вид, не симуляция).
## salt — сдвиг (например, номер сектора), чтобы одинаковые (x, y) в разных секторах
## выглядели по-разному.
static func variant_for(world_seed: int, x: int, y: int, salt: int = 0) -> int:
	return WorldState.fnv1a_32("%d|%d|%d|%d" % [world_seed, x, y, salt]) % 3


## Фракция владельца сущности (цвет одежды/границы) по слотам мира.
static func faction_for_owner(world: WorldState, owner_id: int, fallback: String = "human") -> String:
	if world != null:
		for sl: Dictionary in world.slots:
			if int(sl.get("player_id", -1)) == owner_id:
				return String(sl.get("faction", fallback))
	return fallback


## Маска краёв клетки для стыков тайлов: биты N=1, E=2, S=4, W=8 — сторона темнеет,
## если сосед другого типа рельефа (за границей сектора — тоже кромка).
static func edge_mask(sector: Sector, x: int, y: int) -> int:
	var c: SectorCell = sector.cell_at(x, y)
	if c == null:
		return 0
	var mask: int = 0
	if _terrain_differs(sector, x, y - 1, c.terrain):
		mask |= 1
	if _terrain_differs(sector, x + 1, y, c.terrain):
		mask |= 2
	if _terrain_differs(sector, x, y + 1, c.terrain):
		mask |= 4
	if _terrain_differs(sector, x - 1, y, c.terrain):
		mask |= 8
	return mask


static func _terrain_differs(sector: Sector, x: int, y: int, terrain_id: String) -> bool:
	var n: SectorCell = sector.cell_at(x, y)
	if n == null:
		return true
	return n.terrain != terrain_id


## Готовая картинка тайла из assets/tiles/ (или null, если файла нет).
static func _tile_file(name_now: String, size: int) -> Image:
	var path: String = "res://%s/%s" % [TILE_DIR, name_now]
	if not _files.has(path):
		var img: Image = null
		if ResourceLoader.exists(path):
			var res: Resource = load(path)
			if res is Texture2D:
				img = (res as Texture2D).get_image()
				if img != null:
					img = img.duplicate() as Image
					if img.get_format() != Image.FORMAT_RGBA8:
						img.convert(Image.FORMAT_RGBA8)
					if img.get_width() != size or img.get_height() != size:
						img.resize(size, size, Image.INTERPOLATE_NEAREST)
		_files[path] = img if img != null else false
	var cached: Variant = _files[path]
	return cached as Image if cached is Image else null


# ---------------------------------------------------------------- Текстуры тайлов

## Тайл рельефа: 32x32, `variation` (0..2), маска краёв: биты N=1, E=2, S=4, W=8 —
## сторона темнеет, если сосед другого типа (простой переход без TileMap-автотайла).
static func terrain_tile(data: GameData, terrain_id: String, variation: int, mask: int = 0) -> Texture2D:
	var key: String = "ter|%s|%d|%d" % [terrain_id, variation, mask]
	if _tiles.has(key):
		return _tiles[key] as Texture2D
	var size: int = tile_size(data)
	var img: Image = _tile_file("%s_%d.png" % [terrain_id, variation], size)
	if img == null:
		img = _tile_file("%s.png" % terrain_id, size)
	if img != null:
		img = img.duplicate() as Image
	else:
		var base: Color = terrain_color(data, terrain_id)
		img = _noise_image(size, base, "terrain|%s|%d" % [terrain_id, variation])
		_details(img, terrain_id, base, "t|%s|%d" % [terrain_id, variation])
	_apply_mask(img, mask, size)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_tiles[key] = tex
	return tex


## Тайл биома (фон сектора на глобальной карте) — по цвету из biomes.json.
static func biome_tile(data: GameData, biome_id: String, variation: int) -> Texture2D:
	var key: String = "biome|%s|%d" % [biome_id, variation]
	if _tiles.has(key):
		return _tiles[key] as Texture2D
	var size: int = tile_size(data)
	var img: Image = _tile_file("biome_%s_%d.png" % [biome_id, variation], size)
	if img == null:
		img = _tile_file("biome_%s.png" % biome_id, size)
	if img == null:
		var base: Color = biome_color(data, biome_id)
		img = _noise_image(size, base, "biome|%s|%d" % [biome_id, variation])
		_details(img, "land", base, "b|%s|%d" % [biome_id, variation])
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_tiles[key] = tex
	return tex


static func _noise_image(size: int, base: Color, seed_key: String) -> Image:
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32(seed_key))
	var nz: ValueNoise = ValueNoise.new(WorldState.fnv1a_32("nz|" + seed_key))
	var nz2: ValueNoise = ValueNoise.new(WorldState.fnv1a_32("nz2|" + seed_key))
	var img: Image = Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	img.fill(base)
	for y: int in range(size):
		for x: int in range(size):
			# Бесшовный (периодический) шум в UV: края тайла сходятся без шва.
			var u: float = float(x) / float(size)
			var v: float = float(y) / float(size)
			var n: float = nz.fbm_tiled(u * 8.0, v * 8.0, 3, 8) * 0.8 + nz2.fbm_tiled(u * 32.0, v * 32.0, 2, 32) * 0.2
			n = clampf(0.5 + (n - 0.5) * 1.7 + (rng.randf() - 0.5) * 0.16, 0.0, 1.0)
			var c: Color = base
			if n < 0.35:
				c = base.darkened(0.06 + (0.35 - n) * 0.35)
			elif n > 0.65:
				c = base.lightened((n - 0.65) * 0.35)
			img.set_pixel(x, y, c)
	return img


## Запись пикселя с заворачиванием по краям тайла (бесшовные детали).
static func _put_wrap(img: Image, x: int, y: int, c: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w <= 0 or h <= 0:
		return
	img.set_pixel(posmod(x, w), posmod(y, h), c)


## Мелкие детали рельефа: вода — рябь, лес — кроны, горы — скалы, холмы — штрихи.
static func _details(img: Image, terrain_id: String, base: Color, seed_key: String) -> void:
	var size: int = img.get_width()
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("det|" + seed_key))
	if terrain_id == "water":
		for i: int in range(4):
			var y0: int = rng.randi_range(2, size - 3)
			var x0: int = rng.randi_range(0, size / 2)
			var w: int = rng.randi_range(size / 4, size / 2)
			for x: int in range(x0, mini(x0 + w, size)):
				_put_wrap(img, x, y0, base.lightened(0.18))
	elif terrain_id == "forest":
		for i: int in range(5):
			var cx: int = rng.randi_range(3, size - 4)
			var cy: int = rng.randi_range(3, size - 4)
			for dy: int in range(-2, 3):
				for dx: int in range(-2, 3):
					if dx * dx + dy * dy <= 4:
						_put_wrap(img, cx + dx, cy + dy, base.darkened(0.16))
	elif terrain_id == "mountain":
		for i: int in range(4):
			var cx: int = rng.randi_range(4, size - 5)
			var cy: int = rng.randi_range(4, size - 5)
			_put_wrap(img, cx, cy, base.lightened(0.3))
			_put_wrap(img, cx + 1, cy, base.lightened(0.2))
			_put_wrap(img, cx, cy + 1, base.lightened(0.12))
	elif terrain_id == "hills":
		for i: int in range(4):
			var cx: int = rng.randi_range(2, size - 6)
			var cy: int = rng.randi_range(2, size - 3)
			for x: int in range(cx, mini(cx + 4, size)):
				_put_wrap(img, x, cy, base.darkened(0.14))
	elif terrain_id == "land" or terrain_id == "lowland":
		for i: int in range(6):
			var cx: int = rng.randi_range(1, size - 2)
			var cy: int = rng.randi_range(1, size - 2)
			_put_wrap(img, cx, cy, base.lightened(0.14))


## Маска краёв: 3 пикселя тёмной/светлой кромки со стороны соседа другого типа.
static func _apply_mask(img: Image, mask: int, size: int) -> void:
	if mask == 0:
		return
	var band: int = 3
	for i: int in range(band):
		var a: float = 0.30 * (1.0 - float(i) / float(band))
		if (mask & 1) != 0:
			_hband(img, i, 0, size, a)
		if (mask & 4) != 0:
			_hband(img, size - 1 - i, 0, size, a)
		if (mask & 8) != 0:
			_vband(img, i, 0, size, a)
		if (mask & 2) != 0:
			_vband(img, size - 1 - i, 0, size, a)


static func _hband(img: Image, y: int, x0: int, x1: int, alpha: float) -> void:
	for x: int in range(x0, x1):
		var c: Color = img.get_pixel(x, y)
		img.set_pixel(x, y, c.lerp(Color(0.04, 0.06, 0.1), alpha))


static func _vband(img: Image, x: int, y0: int, y1: int, alpha: float) -> void:
	for y: int in range(y0, y1):
		var c: Color = img.get_pixel(x, y)
		img.set_pixel(x, y, c.lerp(Color(0.04, 0.06, 0.1), alpha))


# ---------------------------------------------------------------- Гекс-тайлы (вид поселения)

## Размер канваса гекс-тайла (pointy-top): высота = 2*R, ширина с запасом на контур.
const HEX_TEX_W: int = 56
const HEX_TEX_H: int = 64
const HEX_TEX_R: float = 32.0

## Текстурированный гекс рельефа: пятна шума в МИРОВЫХ координатах (соседние гексы
## одного рельефа сходятся на стыке бесшовно), свет сверху для объёма, мягкое
## затемнение к краям; всё за пределами шестиугольника стирается — квадратный
## холст не виден. `sample` — позиция гекса (HexGrid.to_pixel при s = 1).
static func hex_tile(data: GameData, terrain_id: String, variation: int, sample: Vector2 = Vector2.ZERO) -> Texture2D:
	var key: String = "hex|%s|%d|%d|%d" % [terrain_id, variation, int(round(sample.x * 64.0)), int(round(sample.y * 64.0))]
	if _tiles.has(key):
		return _tiles[key] as Texture2D
	var img: Image = _canvas(HEX_TEX_W, HEX_TEX_H)
	var cx: float = float(HEX_TEX_W) * 0.5
	var cy: float = float(HEX_TEX_H) * 0.5
	var base: Color = terrain_color(data, terrain_id)
	if _is_water_id(terrain_id):
		base = base.lerp(Color("#cfe2ee"), 0.35)
	var nz: ValueNoise = ValueNoise.new(WorldState.fnv1a_32("hexn|%s" % terrain_id))
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("hexd|%s|%d" % [terrain_id, variation]))
	for y: int in range(HEX_TEX_H):
		for x: int in range(HEX_TEX_W):
			var dx: float = float(x) + 0.5 - cx
			var dy: float = float(y) + 0.5 - cy
			var qf: float = (sqrt(3.0) / 3.0 * dx - dy / 3.0) / HEX_TEX_R
			var rf: float = (2.0 / 3.0 * dy) / HEX_TEX_R
			var d: float = maxf(absf(qf), maxf(absf(rf), absf(qf + rf)))
			# Внутри pointy-top клетки: куб-расстояние <= 0.5 (не 1.0!).
			if d > 0.5:
				continue
			var wx: float = sample.x + dx / HEX_TEX_R
			var wy: float = sample.y + dy / HEX_TEX_R
			var blot: float = nz.fbm(wx * 0.45, wy * 0.45, 3)
			var fine: float = nz.fbm(wx * 1.6 + 7.0, wy * 1.6 + 3.0, 1)
			var shade: float = 0.84 + blot * 0.28 + (fine - 0.5) * 0.10 - (dy / HEX_TEX_R) * 0.22
			var c: Color = Color(clampf(base.r * shade, 0.0, 1.0), clampf(base.g * shade, 0.0, 1.0), clampf(base.b * shade, 0.0, 1.0))
			# Кромка в стиле референса: сплошная тёмная «тушевая» линия по всему
			# периметру гекса (у соседей — общая линия-шов) с мягким внутренним
			# переходом на 1–2 пикселя.
			# Постоянной тёмной сетки нет: только едва заметное утемнение самого края,
			# чтобы гексы читались как единый ландшафт, а не как картонная плитка.
			if d > 0.47:
				c = c.darkened(0.07)
			elif d > 0.445:
				c = c.lerp(c.darkened(0.05), clampf((d - 0.445) / 0.025, 0.0, 1.0))
			img.set_pixel(x, y, c)
	_details_hex(img, terrain_id, base, rng)
	# Стереть всё, что детали нарисовали за пределами шестиугольника.
	for y2: int in range(HEX_TEX_H):
		for x2: int in range(HEX_TEX_W):
			var dx2: float = float(x2) + 0.5 - cx
			var dy2: float = float(y2) + 0.5 - cy
			var qf2: float = (sqrt(3.0) / 3.0 * dx2 - dy2 / 3.0) / HEX_TEX_R
			var rf2: float = (2.0 / 3.0 * dy2) / HEX_TEX_R
			if maxf(absf(qf2), maxf(absf(rf2), absf(qf2 + rf2))) > 0.5:
				img.set_pixel(x2, y2, Color(0, 0, 0, 0))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_tiles[key] = tex
	return tex


static func _is_water_id(t: String) -> bool:
	return t.find("water") >= 0 or t.find("river") >= 0 or t.find("lake") >= 0


## Детали внутри гекс-тайла (все цвета непрозрачные — set_pixel заменяет пиксель целиком).
static func _details_hex(img: Image, terrain_id: String, base: Color, rng: DetRng) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	match terrain_id:
		"forest":
			# Ельки с тёмной подложкой-контуром и коротким стволом.
			for i: int in range(5):
				var fx: float = 13.0 + rng.randf() * (float(w) - 26.0)
				var fy: float = 24.0 + rng.randf() * (float(h) - 46.0)
				var fh: float = 12.0 + rng.randf() * 6.0
				_tri(img, fx, fy - fh, fy + 3.0, fh * 0.45, Color("#17281c"))
				_tri(img, fx, fy - fh + 1.0, fy + 2.0, fh * 0.36, Color("#2e5d33"))
				_rect(img, int(fx) - 1, int(fy) + 3, 2, 3, Color("#3d2c18"))
		"mountain":
			# Две скалы со снежными шапками и тёмным контуром.
			for i: int in range(2):
				var mx: float = 17.0 + float(i) * 13.0
				var mt: float = 22.0 + rng.randf() * 8.0
				var mb: float = float(h) - 14.0
				_tri(img, mx, mt, mb, 10.0, Color("#20242c"))
				_tri(img, mx, mt + 1.0, mb, 9.0, Color("#8a8f99"))
				_snow(img, mx, mt + 1.0, mb, 9.0, 7.0)
		"hills":
			# Холмистые штрихи и кочки.
			for i: int in range(14):
				var hx: int = rng.randi_range(3, w - 7)
				var hy: int = rng.randi_range(8, h - 10)
				_rect(img, hx, hy, rng.randi_range(2, 4), 1, base.darkened(0.22))
			for i: int in range(6):
				var kx: int = rng.randi_range(4, w - 6)
				var ky: int = rng.randi_range(10, h - 12)
				_rect(img, kx, ky, 2, 2, base.lightened(0.10))
		"land", "lowland":
			# Трава: короткие штрихи темнее и точки светлее.
			for i: int in range(26):
				var gx: int = rng.randi_range(2, w - 4)
				var gy: int = rng.randi_range(8, h - 10)
				_rect(img, gx, gy, 1, rng.randi_range(2, 3), base.darkened(0.18))
			for i: int in range(9):
				var lx: int = rng.randi_range(3, w - 5)
				var ly: int = rng.randi_range(8, h - 10)
				_rect(img, lx, ly, 2, 1, base.lightened(0.12))
		"water":
			# Рябь: светлые чёрточки в два ряда.
			for i: int in range(5):
				var wx: int = rng.randi_range(4, w - 15)
				var wy: int = rng.randi_range(8, h - 12)
				var wl: int = rng.randi_range(5, 9)
				_rect(img, wx, wy, wl, 1, base.lightened(0.32))
				_rect(img, wx + 2, wy + 2, maxi(3, wl - 3), 1, base.lightened(0.18))
		_:
			# Нейтральный рельеф: редкие пятна.
			for i: int in range(10):
				var nx2: int = rng.randi_range(3, w - 6)
				var ny2: int = rng.randi_range(8, h - 10)
				_rect(img, nx2, ny2, 2, 2, base.darkened(0.14))


# ---------------------------------------------------------------- Спрайты объектов

static func _canvas(w: int, h: int) -> Image:
	var img: Image = Image.create_empty(maxi(w, 1), maxi(h, 1), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


static func _rect(img: Image, x: int, y: int, w: int, h: int, c: Color) -> void:
	for yy: int in range(maxi(y, 0), mini(y + h, img.get_height())):
		for xx: int in range(maxi(x, 0), mini(x + w, img.get_width())):
			img.set_pixel(xx, yy, c)


static func _disc(img: Image, cx: int, cy: int, r: int, c: Color) -> void:
	for dy: int in range(-r, r + 1):
		for dx: int in range(-r, r + 1):
			if dx * dx + dy * dy <= r * r:
				var px: int = cx + dx
				var py: int = cy + dy
				if px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height():
					img.set_pixel(px, py, c)


static func _finish(key: String, img: Image) -> Texture2D:
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_sprites[key] = tex
	return tex


## Тень под объектом (мягкий эллипс).
static func shadow_texture(w: int, h: int) -> Texture2D:
	var key: String = "shadow|%d|%d" % [w, h]
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	var img: Image = _canvas(w, h)
	var cx: float = float(w) * 0.5
	var cy: float = float(h) * 0.5
	for y: int in range(h):
		for x: int in range(w):
			var dx: float = (float(x) + 0.5 - cx) / cx
			var dy: float = (float(y) + 0.5 - cy) / cy
			var d: float = dx * dx + dy * dy
			if d <= 1.0:
				img.set_pixel(x, y, Color(0.02, 0.03, 0.06, 0.32 * (1.0 - d * 0.6)))
	return _finish(key, img)


## Спрайт ресурса. ratio = amount/max_amount: 0 — опустошено (пень/обломки), иначе растёт.
## kind: wood (ель), iron (рудная скала), metal (скала с золотыми жилами),
## food (ягодный куст), stones (камни). Стиль референса: тёмный контур силуэта,
## приглушённые землистые цвета, ели ярусами, горы со снежными шапками.
static func resource_sprite(res_id: String, ratio: float, data: GameData) -> Texture2D:
	var state: int = 0 if ratio <= 0.01 else (1 if ratio < 0.34 else 2)
	var key: String = "res|%s|%d" % [res_id, state]
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	var img: Image = _canvas(24, 28)
	match res_id:
		"wood":
			_tree(img, state)
		"iron":
			_ore(img, state, Color("#8a8f99"), Color("#6a6e78"), false)
		"metal":
			_ore(img, state, Color("#9a948a"), Color("#75706a"), true)
		"food":
			_berries(img, state)
		_:
			_stones(img, state)
	_add_outline(img, Color("#16151c"))
	return _finish(key, img)


## Контур вокруг силуэта: каждый прозрачный пиксель рядом с непрозрачным
## (8 соседей) становится цветом контура — «рисованный» стиль референса.
## Вызывается один раз в конце отрисовки спрайта.
static func _add_outline(img: Image, c: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var src: Image = img.duplicate() as Image
	for y: int in range(h):
		for x: int in range(w):
			if src.get_pixel(x, y).a > 0.1:
				continue
			var near: bool = false
			for dy: int in range(-1, 2):
				for dx: int in range(-1, 2):
					var nx: int = x + dx
					var ny: int = y + dy
					if nx >= 0 and ny >= 0 and nx < w and ny < h and src.get_pixel(nx, ny).a > 0.1:
						near = true
			if near:
				img.set_pixel(x, y, c)


## Треугольник вершиной вверх: верхушка (cx, top_y), основание на bot_y шириной 2*half_w.
static func _tri(img: Image, cx: float, top_y: float, bot_y: float, half_w: float, c: Color) -> void:
	var rows: int = maxi(1, int(bot_y - top_y))
	for i: int in range(rows):
		var t: float = float(i) / maxf(1.0, float(rows - 1))
		var half: int = int(round(half_w * t))
		_rect(img, int(cx) - half, int(top_y) + i, half * 2 + 1, 1, c)


## Снежная шапка на вершине треугольника: верхние `cap_rows` строк той же геометрии,
## через строку шире на пиксель — рваный край снега, как в референсе.
static func _snow(img: Image, cx: float, top_y: float, bot_y: float, half_w: float, cap_rows: int) -> void:
	var rows: int = maxi(1, int(bot_y - top_y))
	var snow: Color = Color("#eef2f6")
	for i: int in range(mini(cap_rows, rows)):
		var t: float = float(i) / maxf(1.0, float(rows - 1))
		var half: int = int(round(half_w * t))
		if i > 1 and i % 2 == 1:
			half += 1
		_rect(img, int(cx) - half, int(top_y) + i, half * 2 + 1, 1, snow)


## Ель (стиль референса): ярусы тёмно-зелёных треугольников с острой верхушкой
## и коротким стволом; контур добавляет _add_outline в resource_sprite.
static func _tree(img: Image, state: int) -> void:
	var trunk: Color = Color("#5a3d22")
	if state == 0:
		# Пень со светлым срезом.
		_rect(img, 9, 21, 6, 5, trunk)
		_rect(img, 9, 20, 6, 2, Color("#8a6338"))
		return
	var needle: Color = Color("#2e5d33")
	var needle_d: Color = Color("#234a28")
	if state == 1:
		_rect(img, 11, 20, 3, 5, trunk)
		_tri(img, 12.0, 9.0, 20.0, 6.0, needle_d)
		_tri(img, 12.0, 3.0, 11.0, 3.5, needle)
		return
	_rect(img, 10, 21, 4, 5, trunk)
	_tri(img, 12.0, 8.0, 21.0, 9.0, needle_d)
	_tri(img, 12.0, 4.0, 14.0, 6.0, needle)
	_tri(img, 12.0, 1.0, 8.0, 3.5, needle.lightened(0.08))


## Скала с рудой/металлом: острые пики со снежными шапками; metal — золотые жилы.
static func _ore(img: Image, state: int, main: Color, dark: Color, golden: bool) -> void:
	if state == 0:
		# Обломки: пара валунов.
		_disc(img, 9, 23, 3, dark)
		_disc(img, 15, 24, 2, main)
		return
	if state == 1:
		_tri(img, 12.0, 9.0, 24.0, 7.0, main)
		_snow(img, 12.0, 9.0, 24.0, 7.0, 5.0)
		_rect(img, 10, 18, 2, 5, dark.darkened(0.2))
		if golden:
			_rect(img, 10, 21, 2, 2, Color("#c9a227"))
		return
	# Большая и малая вершины, трещины на склоне.
	_tri(img, 10.0, 5.0, 24.0, 8.5, dark)
	_tri(img, 17.5, 12.0, 24.0, 6.0, main)
	_rect(img, 8, 16, 2, 6, dark.darkened(0.25))
	_rect(img, 12, 12, 2, 7, dark.darkened(0.2))
	_snow(img, 10.0, 5.0, 24.0, 8.5, 8.0)
	_snow(img, 17.5, 12.0, 24.0, 6.0, 4.0)
	if golden:
		# Золотые жилы в породе.
		for p: Vector2i in [Vector2i(7, 16), Vector2i(13, 15), Vector2i(9, 20), Vector2i(15, 21)]:
			_rect(img, p.x, p.y, 2, 2, Color("#c9a227"))
		_rect(img, 7, 15, 1, 1, Color("#e8c35a"))
	else:
		# Рудные вкрапления.
		_rect(img, 9, 17, 2, 2, main.lightened(0.25))
		_rect(img, 14, 20, 2, 2, dark)


## Ягодный куст: два купола тёмной зелени и яркие ягоды с бликом.
static func _berries(img: Image, state: int) -> void:
	if state == 0:
		# Голые ветки.
		_rect(img, 11, 16, 2, 10, Color("#5f4530"))
		_rect(img, 9, 18, 2, 2, Color("#5f4530"))
		_rect(img, 13, 20, 2, 2, Color("#5f4530"))
		return
	var berry: Color = Color("#c0392b")
	var shine: Color = Color("#e8746e")
	if state == 1:
		_disc(img, 11, 20, 4, Color("#2f5d33"))
		_disc(img, 15, 21, 3, Color("#27502b"))
		for p: Vector2i in [Vector2i(9, 18), Vector2i(14, 19), Vector2i(12, 22)]:
			_rect(img, p.x, p.y, 2, 2, berry)
		_rect(img, 9, 18, 1, 1, shine)
		return
	_disc(img, 10, 19, 5, Color("#2f5d33"))
	_disc(img, 15, 20, 4, Color("#27502b"))
	for p: Vector2i in [Vector2i(8, 16), Vector2i(14, 17), Vector2i(11, 21), Vector2i(16, 22)]:
		_rect(img, p.x, p.y, 2, 2, berry)
	_rect(img, 8, 16, 1, 1, shine)


## Камни: пара серых валунов с бликом (контур — общий проход).
static func _stones(img: Image, state: int) -> void:
	if state == 0:
		_disc(img, 12, 24, 2, Color("#7c7c86"))
		return
	_disc(img, 9, 22, 4, Color("#8d8d97"))
	_disc(img, 16, 23, 3, Color("#7c7c86"))
	_rect(img, 7, 20, 2, 1, Color("#b9b9c2"))
	_rect(img, 15, 21, 1, 1, Color("#a9a9b3"))


## Спрайт здания/поселения. type_id: house, farm, stockpile, workshop, research_center, settlement.
static func building_sprite(type_id: String, data: GameData, tint: Color = Color.WHITE) -> Texture2D:
	var key: String = "bld|%s|%s" % [type_id, tint.to_html(false)]
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	var img: Image = _canvas(38, 36)
	match type_id:
		"house":
			_house(img, Color("#b0a48a"), Color("#8a4a3a"))
		"farm":
			_farm(img)
		"stockpile":
			_stockpile(img)
		"workshop":
			_workshop(img)
		"research_center":
			_research_center(img)
		_:
			_house(img, Color("#c4b79a"), tint.darkened(0.25))
			_rect(img, 26, 5, 2, 9, Color("#d8d8e0"))
			_rect(img, 24, 4, 6, 3, tint)
	return _finish(key, img)


static func _house(img: Image, wall: Color, roof: Color) -> void:
	_rect(img, 8, 16, 22, 16, wall)
	_rect(img, 8, 15, 22, 2, wall.darkened(0.12))
	for i: int in range(8):
		_rect(img, 8 + i, 14 - i, 22 - i * 2, 2, roof)
	_rect(img, 16, 23, 6, 9, Color("#4a3524"))
	_rect(img, 10, 20, 4, 4, Color("#8fb6d8"))


static func _farm(img: Image) -> void:
	_rect(img, 4, 20, 30, 12, Color("#7a6a45"))
	for i: int in range(4):
		_rect(img, 6, 22 + i * 3, 26, 2, Color("#8fb84a"))
	_rect(img, 24, 10, 9, 9, Color("#a4553c"))
	for i: int in range(4):
		_rect(img, 23 + i, 10 - i, 11 - i * 2, 2, Color("#7a3a2a"))
	_rect(img, 27, 14, 3, 5, Color("#4a3524"))


static func _stockpile(img: Image) -> void:
	_rect(img, 4, 24, 30, 8, Color("#6b5a3f"))
	for c: Vector2i in [Vector2i(8, 16), Vector2i(18, 16), Vector2i(13, 6)]:
		_rect(img, c.x, c.y, 9, 8, Color("#b08a4a"))
		_rect(img, c.x, c.y, 9, 2, Color("#cfa966"))
		_rect(img, c.x + 4, c.y, 1, 8, Color("#8a6a35"))


static func _workshop(img: Image) -> void:
	_rect(img, 6, 16, 24, 16, Color("#8f8f9c"))
	for i: int in range(7):
		_rect(img, 6 + i, 15 - i, 24 - i * 2, 2, Color("#5c5c6e"))
	_rect(img, 24, 6, 4, 8, Color("#6e6e80"))
	_rect(img, 12, 22, 8, 10, Color("#3c3c4a"))
	_rect(img, 27, 24, 6, 3, Color("#d0d6e0"))


static func _research_center(img: Image) -> void:
	_rect(img, 6, 22, 26, 10, Color("#9aa4c0"))
	_disc(img, 19, 22, 11, Color("#6f86b8"))
	_disc(img, 19, 20, 8, Color("#8fa8dc"))
	_rect(img, 17, 8, 4, 8, Color("#d8e2f8"))
	_rect(img, 15, 6, 8, 3, Color("#f0d070"))
	_rect(img, 16, 27, 6, 5, Color("#3c3c4a"))


# ---------------------------------------------------------------- Спрайт колониста

## Спрайт колониста: тело, голова, волосы, одежда по фракции, экипировка, пол и стадия.
## Параметры — только визуальные (не влияют на состояние мира).
static func colonist_sprite(p: Dictionary) -> Texture2D:
	var child: bool = bool(p.get("child", false))
	var frame: int = int(p.get("frame", 0))
	var girl: bool = bool(p.get("girl", false))
	var hair: Color = p.get("hair", Color("#4a3524"))
	var clothes: Color = (p.get("clothes", Color("#4a9be8")) as Color)
	var has_weapon: bool = bool(p.get("weapon", false))
	var has_armour: bool = bool(p.get("armour", false))
	var has_hat: bool = bool(p.get("headwear", false))
	var key: String = "col|%s|%d|%d|%s|%s|%d%d%d" % [str(child), frame, 1 if girl else 0, hair.to_html(false),
		clothes.to_html(false), 1 if has_weapon else 0, 1 if has_armour else 0, 1 if has_hat else 0]
	if _sprites.has(key):
		return _sprites[key] as Texture2D

	var w: int = 12 if child else 16
	var h: int = 18 if child else 24
	var img: Image = _canvas(w, h)
	var skin: Color = Color("#e8b98f") if not has_armour else Color("#d0a37a")
	# Ноги: кадр походки сдвигает их (2–4 фазы покачивания).
	var leg_shift: int = [0, 1, 0, -1][frame % 4]
	var leg_y: int = h - (4 if child else 6)
	_rect(img, w / 2 - 4, leg_y + leg_shift, 3, 4 if child else 6, Color("#3a4356"))
	_rect(img, w / 2 + 1, leg_y - leg_shift, 3, 4 if child else 6, Color("#3a4356"))
	# Торс: одежда фракции; броня меняет цвет торса на металл.
	var torso_y: int = leg_y - (5 if child else 7)
	_rect(img, w / 2 - 4, torso_y, 8, 5 if child else 7, Color("#9aa4b4") if has_armour else clothes)
	_rect(img, w / 2 - 4, torso_y, 8, 1, clothes.lightened(0.2) if not has_armour else Color("#c8d0dc"))
	# Голова.
	var head_y: int = torso_y - (5 if child else 6)
	_disc(img, w / 2, head_y + 2, 3 if child else 4, skin)
	# Волосы (у девочек длиннее).
	_rect(img, w / 2 - 4, head_y - 2, 8, 2, hair)
	if girl:
		_rect(img, w / 2 - 5, head_y - 1, 2, 5, hair)
		_rect(img, w / 2 + 3, head_y - 1, 2, 5, hair)
	# Головной убор.
	if has_hat:
		_rect(img, w / 2 - 4, head_y - 3, 8, 2, Color("#f0d070"))
	# Оружие в руке.
	if has_weapon:
		_rect(img, w / 2 + 4, torso_y - 1, 2, 8, Color("#d0d6e0"))
		_rect(img, w / 2 + 3, torso_y - 2, 4, 1, Color("#8a6338"))
	return _finish(key, img)


## Текстура маркера сектора (значок поселения на глобальной карте).
static func marker_texture(color: Color) -> Texture2D:
	var key: String = "marker|%s" % color.to_html(false)
	if _sprites.has(key):
		return _sprites[key] as Texture2D
	var img: Image = _canvas(18, 18)
	_rect(img, 5, 7, 8, 8, Color("#d8cbb0"))
	for i: int in range(4):
		_rect(img, 5 + i, 6 - i, 8 - i * 2, 2, color.darkened(0.15))
	_rect(img, 8, 11, 3, 4, Color("#4a3524"))
	return _finish(key, img)


## Сброс кэшей (тесты/смена данных).
static func clear_cache() -> void:
	_tiles.clear()
	_sprites.clear()
	_files.clear()
