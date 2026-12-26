extends Control
## 2D-оверлей полосок здоровья над колонистами в 3D-виде поселения.
## Читает экранные позиции через ColonyView3D.unit_screen_pos() и рисует полоски
## поверх 3D-сцены (но под HUD-панелями). Ничего не пишет в WorldState и не меняет
## colony_view_3d.gd. Включается/выключается чекбоксом в карточке колониста.

var screen = null
var _font_cache: Font = null
const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## Масштаб полосок относительно 3D-камеры: _zoom — ортографический размер кадра
## (13.5 по умолчанию; больше = камера дальше, юниты меньше). При отдалении полоска
## уменьшается вместе с колонистом, при приближении — растёт, но ограниченно.
func bar_scale() -> float:
	if screen == null or screen._view3d == null:
		return 1.0
	var z: float = float(screen._view3d._zoom) if screen._view3d.get("_zoom") != null else 13.5
	return clampf(13.5 / maxf(z, 0.1), 0.58, 1.45)


## Эффективный экранный размер полоски (для замеров/проверок).
func bar_size(selected: bool = false) -> Vector2:
	var s: float = bar_scale()
	return Vector2((46.0 if selected else 34.0) * s, (6.0 if selected else 4.5) * s)


## Плавность появления по зуму: 1 — близко, 0 — на пороге/дальше.
func health_alpha() -> float:
	if screen == null or screen._view3d == null:
		return 0.0
	var thr: float = 18.0
	if screen.settings != null:
		thr = clampf(float(screen.settings.hud_reveal_zoom), 12.0, 26.0)
	return clampf((thr - float(screen._view3d._zoom)) / 3.0, 0.0, 1.0)


func _draw() -> void:
	if screen == null or screen.session == null or screen._view3d == null:
		return
	if not bool(screen._show_health_bars):
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	# Шрифт кэшируем: _draw вызывается до 30 раз/с, get_theme_font каждый раз не нужен.
	if _font_cache == null:
		_font_cache = get_theme_font("font", "Label")
		if _font_cache == null:
			_font_cache = ThemeDB.fallback_font
	var font: Font = _font_cache
	var view: Vector2 = size
	var zscale: float = bar_scale()
	var alpha: float = health_alpha()
	if alpha <= 0.01:
		return
	var zoom: float = float(screen._view3d._zoom)
	var thr: float = 18.0
	if screen.settings != null:
		thr = clampf(float(screen.settings.hud_reveal_zoom), 12.0, 26.0)
	# Вблизи (zoom <= порог−4) — всем; в средней зоне — только выбранному и раненым,
	# чтобы не засорять кадр; на отдалении (alpha → 0) не рисуем вовсе.
	var near_full: bool = zoom <= thr - 4.0
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.owner != 1 or u.sector_id != screen.sector_id:
			continue
		if not u.is_colonist() or u.is_dead():
			continue
		var p: Vector2 = screen._view3d.unit_screen_pos(int(u.id))
		if p.x < -900000.0:
			continue
		if p.x < -12.0 or p.y < -12.0 or p.x > view.x + 12.0 or p.y > view.y + 12.0:
			continue
		var selected: bool = screen.selection != null and screen.selection.has_unit(int(u.id))
		var frac: float = clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)
		if not near_full and not selected and u.hp >= u.max_hp - 0.01:
			continue
		# Красная полоса HP (как в референсе): заполнение всегда красно-розовое,
		# выбранный выделяется мятной рамкой и числом HP.
		var col: Color = Color("#e05a4f")
		var col_hi: Color = Color("#ff9a8f")
		var bw: float = (46.0 if selected else 34.0) * zscale
		var bh: float = (6.0 if selected else 4.5) * zscale
		# Полоска НАД ГОЛОВОЙ (unit_screen_pos даёт середину фигурки; поднимаем
		# на ~34 px * масштаб, как в ранней версии). На отдалении скрывается по alpha.
		var pos: Vector2 = p + Vector2(-bw * 0.5, -34.0 * zscale)
		if pos.y < 4.0 or pos.y > view.y - 4.0:
			continue
		# Тень + подложка + заполнение.
		var pad: float = maxf(1.2, 2.0 * zscale)
		draw_rect(Rect2(pos + Vector2(-pad, -pad), Vector2(bw + pad * 2.0, bh + pad * 2.0)), Color(0.01, 0.03, 0.05, 0.82 * alpha))
		draw_rect(Rect2(pos, Vector2(bw, bh)), Color(0.11, 0.17, 0.23, alpha))
		if frac > 0.0:
			var fw: float = maxf(1.2, bw * frac)
			draw_rect(Rect2(pos, Vector2(fw, bh)), Color(col, alpha))
			# Мягкий градиент: холодный блик сверху и розовее к правому краю.
			draw_rect(Rect2(pos, Vector2(fw, maxf(1.0, bh * 0.46))), Color(col_hi, 0.78 * alpha))
			if fw > 6.0 and bh > 2.4:
				draw_line(pos + Vector2(2.0, 1.0), pos + Vector2(fw - 2.0, 1.0), Color(1.0, 1.0, 1.0, 0.34 * alpha), 1.0)
			# Блик сверху.
			if bw * frac > 8.0 and bh > 2.4:
				draw_line(pos + Vector2(2.0, 1.0), pos + Vector2(bw * frac - 2.0, 1.0), Color(1.0, 1.0, 1.0, 0.28 * alpha), 1.0)
		if selected:
			draw_rect(Rect2(pos + Vector2(-pad, -pad), Vector2(bw + pad * 2.0, bh + pad * 2.0)), Color(HudFx.C_MINT, alpha), false, maxf(1.0, 1.5 * minf(zscale, 1.2)))
			var hp_text: String = "%d" % int(ceilf(u.hp))
			var fsize: int = maxi(8, roundi(10.0 * clampf(zscale, 0.82, 1.22)))
			var tw: float = font.get_string_size(hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
			var tp: Vector2 = Vector2(pos.x + bw + 4.0 * zscale, pos.y + bh - 0.5)
			draw_string_outline(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 3, Color(0.01, 0.03, 0.05, 0.92 * alpha))
			draw_string(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(HudFx.C_TEXT, alpha))
