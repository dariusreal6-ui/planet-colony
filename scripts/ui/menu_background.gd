class_name MenuBackground
extends Control
## Фон меню из спрайтов: «планета с горизонта» (assets/menu/planet_horizon.jpg),
## полоса гексов на горизонте (assets/menu/hex_band.png) и звёзды.
## Если спрайтов нет (файлы не импортированы), рисуется прежний градиент с планетой —
## меню не должно ломаться из-за отсутствующей картинки.
## Звёзды генерируются детерминированно (DetRng), чтобы фон не «мигал» между кадрами.

const STAR_COUNT: int = 140
const PLANET_PATH: String = "res://assets/menu/planet_horizon.jpg"
const HEX_BAND_PATH: String = "res://assets/menu/hex_band.png"
## Высота полосы гексов относительно ширины окна (спрайт 1020x157).
const HEX_BAND_ASPECT: float = 157.0 / 1020.0
## Куда ставим центр полосы гексов (доля высоты окна) — линия горизонта планеты.
const HEX_BAND_Y: float = 0.62

var _stars: Array[Vector3] = []
var _planet: Texture2D = null
var _hex_band: Texture2D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_generate_stars()
	_planet = _load_texture(PLANET_PATH)
	_hex_band = _load_texture(HEX_BAND_PATH)


## Текстура спрайта, если файл есть в проекте; иначе null (рисуем запасной вариант).
func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	if res is Texture2D:
		return res as Texture2D
	return null


func _generate_stars() -> void:
	var rng: DetRng = DetRng.new(0xC0FFEE)
	_stars.clear()
	for i: int in range(STAR_COUNT):
		_stars.append(Vector3(rng.randf(), rng.randf(), 0.4 + rng.randf() * 1.4))


func _draw() -> void:
	var size_now: Vector2 = size
	if size_now.x <= 0.0 or size_now.y <= 0.0:
		return
	if _planet != null:
		_draw_sprites(size_now)
	else:
		_draw_fallback(size_now)
	_draw_stars(size_now)


## Фон спрайтами: планета (растянута по окну с сохранением пропорций),
## звёзды поверх верхней части и полоса гексов на линии горизонта.
func _draw_sprites(size_now: Vector2) -> void:
	# «Cover»: масштаб по большей стороне, центр — по центру окна.
	var tex_size: Vector2 = _planet.get_size()
	if tex_size.x > 0.0 and tex_size.y > 0.0:
		var scale: float = maxf(size_now.x / tex_size.x, size_now.y / tex_size.y)
		var drawn: Vector2 = tex_size * scale
		var origin: Vector2 = (size_now - drawn) * 0.5
		draw_texture_rect(_planet, Rect2(origin, drawn), false)
	if _hex_band != null:
		var band_w: float = size_now.x * 1.06
		var band_h: float = band_w * HEX_BAND_ASPECT
		var band_pos: Vector2 = Vector2((size_now.x - band_w) * 0.5, size_now.y * HEX_BAND_Y - band_h * 0.5)
		draw_texture_rect(_hex_band, Rect2(band_pos, Vector2(band_w, band_h)), false)
		# Тёмная вуаль под кнопками: текст меню читается на любом фоне.
		draw_rect(Rect2(0.0, size_now.y * 0.42, size_now.x, size_now.y * 0.42), Color(0.02, 0.03, 0.07, 0.22))
	# Верхняя и нижняя вуали смягчают края кадра.
	var top_fade: Color = Color(0.03, 0.05, 0.10, 0.55)
	draw_rect(Rect2(0.0, 0.0, size_now.x, size_now.y * 0.10), top_fade)


func _draw_stars(size_now: Vector2) -> void:
	for s: Vector3 in _stars:
		var p: Vector2 = Vector2(s.x * size_now.x, s.y * size_now.y)
		draw_circle(p, s.z, Color(1.0, 1.0, 1.0, 0.25 + 0.35 * s.z))


## Запасной вариант, если спрайтов нет: градиент «космоса» и планета кругами.
func _draw_fallback(size_now: Vector2) -> void:
	var bands: int = 32
	for i: int in range(bands):
		var t: float = float(i) / float(bands - 1)
		var c: Color = UiTheme.BG_TOP.lerp(UiTheme.BG_BOTTOM, t)
		draw_rect(Rect2(0.0, size_now.y * float(i) / float(bands), size_now.x, size_now.y / float(bands) + 1.0), c)
	var center: Vector2 = Vector2(size_now.x * 0.86, size_now.y * 0.78)
	var radius: float = minf(size_now.x, size_now.y) * 0.34
	draw_circle(center, radius * 1.14, Color(0.35, 0.55, 0.85, 0.07))
	draw_circle(center, radius, Color("#2f5a3d"))
	draw_circle(center + Vector2(-radius * 0.16, -radius * 0.18), radius * 0.82, Color("#3f6f47"))
	draw_circle(center + Vector2(-radius * 0.3, -radius * 0.32), radius * 0.52, Color("#557a4d"))
	draw_circle(center + Vector2(radius * 0.42, radius * 0.38), radius * 0.9, Color(0.02, 0.03, 0.08, 0.55))


## Перерисовать фон (например, после смены размера окна или масштаба интерфейса).
func refresh() -> void:
	queue_redraw()
