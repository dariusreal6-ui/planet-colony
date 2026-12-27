class_name MenuBackground
extends Control
## Фон главного меню — диорама из НАСТОЯЩИХ игровых гексов и объектов игры:
## assets/menu/background_tiles.png (рендер 1920x1080 из PlanetTiles/ColonyModels:
## трава, лес, холмы, вода, руды, посёлок, жители, зайцы, ягодные кусты).
## PNG уже приглушён и с виньеткой; здесь — cover-масштаб без искажений (1280x720,
## 1600x900, 1920x1080 и любые другие), очень медленный кен-бёрнс-дрейф,
## мягкие тёплые «светлячки»/пылинки и лёгкие тёмные вуали под текстом меню.
## Тяжёлых эффектов нет: одна текстура + ~30 кружков, FPS меню высокий.
## Если PNG ещё не импортирован/отсутствует — читаем файл напрямую; если нет и
## файла — рисуем процедурное поле из гексов (не звёзды). API (class_name,
## refresh(), visible, MOUSE_FILTER_IGNORE) сохранён: main.gd использует
## MenuBackground и как фон, и как подложку экрана загрузки.

const BG_PATH: String = "res://assets/menu/background_tiles.png"
const FALLBACK_TILES_PATH: String = "res://assets/menu/hex_tiles.jpg"
const MOTE_COUNT: int = 30
const ZOOM_MIN: float = 1.045
const ZOOM_MAX: float = 1.095
const PAN_X: float = 0.018
const PAN_Y: float = 0.012

var _bg: Texture2D = null
var _fallback_tiles: Texture2D = null
var _motes: Array[Vector3] = []
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bg = _load_texture(BG_PATH)
	if _bg == null:
		_fallback_tiles = _load_texture(FALLBACK_TILES_PATH)
	_generate_motes()
	set_process(true)


## Текстура из импортированных ресурсов; если файл ещё не импортирован (CLI,
## свежий клон) — читаем PNG/JPG напрямую с диска и оборачиваем в ImageTexture.
func _load_texture(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is Texture2D:
			return res as Texture2D
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		var img: Image = Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			if not img.is_compressed():
				img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


func _generate_motes() -> void:
	# Детерминированные тёплые пылинки/светлячки — не звёзды, не мигают хаотично.
	var rng: DetRng = DetRng.new(0xC0FFEE)
	_motes.clear()
	for i: int in range(MOTE_COUNT):
		_motes.append(Vector3(rng.randf(), rng.randf(), rng.randf()))


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	var sz: Vector2 = size
	if sz.x <= 0.0 or sz.y <= 0.0:
		return
	if _bg != null:
		_draw_cover(sz, _bg)
	elif _fallback_tiles != null:
		_draw_cover(sz, _fallback_tiles)
	else:
		_draw_procedural_tiles(sz)
	_draw_veils(sz)
	_draw_motes(sz)


## Cover: масштаб по большей стороне без искажения пропорций + медленный
## pan/zoom внутри текстуры (края никогда не показываются).
func _draw_cover(sz: Vector2, tex: Texture2D) -> void:
	var ts: Vector2 = tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return
	var view_aspect: float = sz.x / sz.y
	var tex_aspect: float = ts.x / ts.y
	var base_w: float = ts.x
	var base_h: float = ts.y
	if view_aspect > tex_aspect:
		base_w = ts.x
		base_h = ts.x / view_aspect
	else:
		base_h = ts.y
		base_w = ts.y * view_aspect
	# Очень медленный дрейф: цикл ~2–3 минуты; амплитуда — доли процента.
	var zoom: float = lerpf(ZOOM_MIN, ZOOM_MAX, 0.5 + 0.5 * sin(_time * 0.045))
	var rw: float = base_w / zoom
	var rh: float = base_h / zoom
	var cx: float = ts.x * 0.5 + sin(_time * 0.033 + 0.7) * base_w * PAN_X
	var cy: float = ts.y * 0.5 + sin(_time * 0.027 + 1.9) * base_h * PAN_Y
	var rx: float = clampf(cx - rw * 0.5, 0.0, maxf(0.0, ts.x - rw))
	var ry: float = clampf(cy - rh * 0.5, 0.0, maxf(0.0, ts.y - rh))
	draw_texture_rect_region(tex, Rect2(Vector2.ZERO, sz), Rect2(rx, ry, rw, rh), Color.WHITE, false, true)


## Лёгкие вуали поверх фона: верх/низ и мягкая центральная колонка под меню.
## Основная виньетка уже запечена в PNG; здесь — только адаптация к текущему
## размеру окна, чтобы текст читался на любом aspect ratio.
func _draw_veils(sz: Vector2) -> void:
	var bands: int = 18
	for i: int in range(bands):
		var t0: float = float(i) / float(bands)
		var t1: float = float(i + 1) / float(bands)
		var a_top: float = (1.0 - smoothstep(0.0, 0.34, t0)) * 0.30
		if a_top > 0.004:
			draw_rect(Rect2(0.0, sz.y * t0, sz.x, sz.y * (t1 - t0) + 1.0), Color(0.015, 0.030, 0.052, a_top))
		var a_bot: float = smoothstep(0.68, 1.0, t1) * 0.32
		if a_bot > 0.004:
			draw_rect(Rect2(0.0, sz.y * t0, sz.x, sz.y * (t1 - t0) + 1.0), Color(0.015, 0.030, 0.052, a_bot))
	# мягкая вертикальная тень в центре, где логотип/подзаголовок/кнопки
	var cols: int = 30
	for j: int in range(cols):
		var x0: float = float(j) / float(cols)
		var x1: float = float(j + 1) / float(cols)
		var xc: float = (x0 + x1) * 0.5
		var a: float = 0.15 * exp(-pow((xc - 0.5) / 0.155, 2.0))
		if a > 0.003:
			draw_rect(Rect2(sz.x * x0, 0.0, sz.x * (x1 - x0) + 1.0, sz.y), Color(0.012, 0.026, 0.045, a))


## Тёплые пылинки/светлячки: медленно плывут и мягко мерцают. Дёшево (30 кружков).
func _draw_motes(sz: Vector2) -> void:
	for m: Vector3 in _motes:
		var sp: float = 0.0022 + m.z * 0.0020
		var x: float = fposmod(m.x + _time * sp, 1.0)
		var y: float = fposmod(m.y + sin(_time * 0.17 + m.z * 23.0) * 0.008 - _time * 0.0008 * (0.4 + m.z), 1.0)
		var tw: float = 0.5 + 0.5 * sin(_time * (0.55 + m.z * 0.9) + m.z * 41.0)
		var a: float = (0.07 + 0.16 * m.z) * (0.35 + 0.65 * tw)
		draw_circle(Vector2(x * sz.x, y * sz.y), 1.0 + 1.7 * m.z, Color(1.0, 0.88, 0.62, a))


## Запасной вариант, если PNG-фона нет вообще: поле из игровых гексов (без звёзд),
## приглушённое, с теми же вуалями. Рисуется редко (только при отсутствии ассета).
func _draw_procedural_tiles(sz: Vector2) -> void:
	var cols: Array[Color] = [Color("2f4a37"), Color("3b5a3d"), Color("4a6040"), Color("6b5f3f"), Color("284454")]
	for i: int in range(12):
		var t: float = float(i) / 11.0
		draw_rect(Rect2(0.0, sz.y * t, sz.x, sz.y / 11.0 + 1.0), Color(0.03, 0.06, 0.09, 1.0).lerp(Color(0.02, 0.04, 0.06, 1.0), t))
	var r: float = sz.y * 0.115
	var hstep: float = r * 1.72
	var vstep: float = r * 1.5
	var rows: int = int(sz.y / vstep) + 3
	var cols_n: int = int(sz.x / hstep) + 3
	for ry: int in range(rows):
		for cx: int in range(cols_n):
			var px: float = (float(cx) + (0.5 if ry % 2 == 1 else 0.0) - 1.0) * hstep
			var py: float = (float(ry) - 1.0) * vstep
			var col: Color = cols[int(abs(ry * 7 + cx * 13 + 5)) % cols.size()]
			var pts: PackedVector2Array = PackedVector2Array()
			for k: int in range(6):
				var a: float = deg_to_rad(-90.0 + 60.0 * k + 30.0)
				pts.append(Vector2(px + cos(a) * r * 0.92, py + sin(a) * r * 0.92))
			draw_colored_polygon(pts, col * Color(0.62, 0.68, 0.70, 1.0))
	draw_rect(Rect2(Vector2.ZERO, sz), Color(0.02, 0.04, 0.07, 0.35))


## Перерисовать фон (например, после смены размера окна или масштаба интерфейса).
func refresh() -> void:
	queue_redraw()
