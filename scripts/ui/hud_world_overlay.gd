extends Control
## 2D-оверлей над 3D-миром поселения (под HUD-панелями, в _grid):
##   • рамка выделения мышью (как в Windows) + счётчик своих колонистов;
##   • обводка выбранного здания (уголки + пульсирующая мятная рамка);
##   • полосы прогресса над зданиями: стройка — голубая, добыча/производство — зелёная,
##     с подписью процента. Старые Label3D скрываются через ColonyView3D.show_progress_labels.
## Только чтение WorldState/selection; ничего не меняет. Рисуется кодом, без картинок.

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var screen = null
var _time: float = 0.0
var _acc: float = 0.0
var _font_cache: Font = null
var _last_zoom: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	_acc += delta
	# Камера изменила зум — перерисовать один раз, даже если полосы стали невидимы.
	if screen != null and screen._view3d != null:
		var z: float = float(screen._view3d._zoom)
		if absf(z - _last_zoom) > 0.01:
			_last_zoom = z
			queue_redraw()
	if _acc < 1.0 / 30.0:
		return
	_acc = 0.0
	if _needs_draw():
		queue_redraw()


func _settings() -> GameSettings:
	if screen != null and screen.settings != null:
		return screen.settings as GameSettings
	return null


func progress_enabled() -> bool:
	var st: GameSettings = _settings()
	return st == null or st.hud_progress_bars


## Плавное проявление шкал/HP при приближении: 1 — у целиком видимой зоны,
## 0 — на пороге/дальше. Порог — «Дистанция отображения» из настроек (12..26).
func reveal_alpha() -> float:
	if screen == null or screen._view3d == null:
		return 0.0
	var thr: float = 18.0
	var st: GameSettings = _settings()
	if st != null:
		thr = clampf(st.hud_reveal_zoom, 12.0, 26.0)
	return clampf((thr - float(screen._view3d._zoom)) / 3.0, 0.0, 1.0)


func _needs_draw() -> bool:
	if screen == null or screen.session == null or screen._view3d == null:
		return false
	if screen._dragging and screen._target_mode == "":
		return true
	var world: WorldState = screen.session.world
	if world == null:
		return false
	if screen._selected_building_id != 0 and world.get_building(screen._selected_building_id) != null:
		return true
	# Полосы прогресса: только если включены в настройках и камера достаточно близко.
	if not progress_enabled() or reveal_alpha() <= 0.01:
		return false
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null or b.sector_id != screen.sector_id:
			continue
		if not b.complete:
			return true
		if b.exhausted:
			continue
		if b.type_id == "mine":
			return true
		if b.recipe_id != "" and b.recipe_progress > 0.0:
			return true
	return false


func _font() -> Font:
	if _font_cache == null:
		_font_cache = get_theme_font("font", "Label")
		if _font_cache == null:
			_font_cache = ThemeDB.fallback_font
	return _font_cache


func _draw() -> void:
	if screen == null or screen.session == null or screen._view3d == null:
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	var v3 = screen._view3d
	var zscale: float = clampf(13.5 / maxf(float(v3._zoom), 0.1), 0.58, 1.45)
	var alpha: float = reveal_alpha()
	var progress_on: bool = progress_enabled() and alpha > 0.01
	# 1) Полосы прогресса над зданиями.
	if progress_on:
		for key: Variant in world.buildings.keys():
			var b: Building = world.buildings[key] as Building
			if b == null or b.sector_id != screen.sector_id:
				continue
			_draw_building_progress(v3, world, b, zscale, alpha)
	# 2) Обводка выбранного здания.
	if screen._selected_building_id != 0:
		var sel_b: Building = world.get_building(screen._selected_building_id)
		if sel_b != null and sel_b.sector_id == screen.sector_id:
			_draw_building_outline(v3, world, sel_b, zscale)
	# 3) Рамка drag-выделения (только в 3D-виде; в 2D-фолбэке её рисует _draw_grid).
	if screen._dragging and screen._target_mode == "":
		_draw_drag_rect()


func _progress_of(b: Building) -> Dictionary:
	# {"frac": float, "label": String, "color": Color} или пустой словарь.
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		var frac_c: float = clampf(b.work_done / need_c, 0.0, 1.0)
		return {"frac": frac_c, "label": "Стройка %d%%" % clampi(roundi(frac_c * 100.0), 0, 100), "color": Color("#6fc3ff")}
	if b.exhausted:
		return {}
	if b.type_id == "mine":
		var frac_m: float = clampf(b.recipe_progress, 0.0, 1.0)
		return {"frac": frac_m, "label": "Добыча %d%%" % clampi(roundi(frac_m * 100.0), 0, 100), "color": Color("#58b96a")}
	if b.recipe_id != "" and b.recipe_progress > 0.0:
		var recipe: Dictionary = GameData.get_instance().recipe_entry(b.recipe_id)
		if not recipe.is_empty():
			var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
			var frac_p: float = clampf(b.recipe_progress / need, 0.0, 1.0)
			return {"frac": frac_p, "label": "Производство %d%%" % clampi(roundi(frac_p * 100.0), 0, 100), "color": Color("#58b96a")}
	return {}


func _draw_building_progress(v3, world: WorldState, b: Building, zscale: float, alpha: float) -> void:
	var info: Dictionary = _progress_of(b)
	if info.is_empty():
		return
	var rect: Rect2 = v3.building_screen_rect(world, b)
	if rect.size.x <= 1.0:
		return
	var sz: Vector2 = rect.size
	if rect.position.y < 26.0 or rect.position.y > size.y - 8.0 or rect.position.x < -100.0 or rect.position.x > size.x + 100.0:
		return
	var font: Font = _font()
	var fs: int = maxi(9, roundi(11.0 * clampf(zscale, 0.72, 1.2)))
	var text: String = "%d%%" % clampi(roundi(float(info.get("frac", 0.0)) * 100.0), 0, 100)
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	# Ширина ограничена одной клеткой/зданием: ~52 px при zoom 13.5 (масштаб 1),
	# не шире ~62 px и не уже 34 px — соседние гексы не задеваются.
	var wbar: float = clampf(52.0 * zscale, 34.0, 62.0)
	var hbar: float = maxf(5.0, 7.0 * zscale)
	var bx: float = rect.get_center().x - wbar * 0.5
	var by: float = rect.position.y - hbar - 16.0 * zscale
	# Тёмная подложка/тень, фон, заполнение, блик и рамка.
	draw_rect(Rect2(bx - 2.0, by - 2.0, wbar + 4.0, hbar + 4.0), Color(0.01, 0.03, 0.05, 0.78 * alpha))
	draw_rect(Rect2(bx, by, wbar, hbar), Color(0.05, 0.11, 0.15, 0.95 * alpha))
	var col: Color = info.get("color") as Color
	var frac: float = clampf(float(info.get("frac", 0.0)), 0.0, 1.0)
	if frac > 0.0:
		draw_rect(Rect2(bx, by, maxf(1.2, wbar * frac), hbar), Color(col, alpha))
		draw_rect(Rect2(bx, by, maxf(1.2, wbar * frac), maxf(1.0, hbar * 0.42)), Color(col.lightened(0.28), 0.78 * alpha))
		draw_rect(Rect2(bx, by + hbar - 1.0, maxf(1.2, wbar * frac), 1.0), Color(0.0, 0.0, 0.0, 0.28 * alpha))
	draw_rect(Rect2(bx, by, wbar, hbar), Color(1.0, 1.0, 1.0, 0.22 * alpha), false, 1.0)
	# Подпись процента над полосой (с тёмной обводкой).
	var tp: Vector2 = Vector2(rect.get_center().x - tw * 0.5, by - 4.0)
	draw_string_outline(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.02, 0.05, 0.08, 0.95 * alpha))
	draw_string(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.95, 0.98, 0.97, alpha))


func _draw_building_outline(v3, world: WorldState, b: Building, zscale: float) -> void:
	var rect: Rect2 = v3.building_screen_rect(world, b)
	if rect.size.x <= 1.0:
		return
	var pulse: float = 0.5 + 0.5 * sin(_time * 4.2)
	var grow: float = 2.0 + 2.0 * pulse
	var r: Rect2 = rect.grow(grow)
	# Лёгкая заливка + внешнее свечение + рамка.
	draw_rect(r, Color(HudFx.C_MINT, 0.055 + 0.035 * pulse), true)
	draw_rect(r.grow(1.5), Color(HudFx.C_MINT, 0.16 + 0.12 * pulse), false, 2.0)
	draw_rect(r, Color(HudFx.C_MINT, 0.72 + 0.26 * pulse), false, 1.6)
	# Уголки-скобки (как у bounding box в редакторах) — хорошо заметны на любом фоне.
	var cl: float = clampf(13.0 * zscale, 9.0, 18.0)
	var cc: Color = HudFx.C_MINT.lerp(Color.WHITE, 0.25 + 0.25 * pulse)
	var w: float = 2.8
	var p: Vector2 = r.position
	var e: Vector2 = r.end
	draw_line(p, p + Vector2(cl, 0.0), cc, w, true)
	draw_line(p, p + Vector2(0.0, cl), cc, w, true)
	draw_line(Vector2(e.x, p.y), Vector2(e.x - cl, p.y), cc, w, true)
	draw_line(Vector2(e.x, p.y), Vector2(e.x, p.y + cl), cc, w, true)
	draw_line(Vector2(p.x, e.y), Vector2(p.x + cl, e.y), cc, w, true)
	draw_line(Vector2(p.x, e.y), Vector2(p.x, e.y - cl), cc, w, true)
	draw_line(e, e - Vector2(cl, 0.0), cc, w, true)
	draw_line(e, e - Vector2(0.0, cl), cc, w, true)


func _draw_drag_rect() -> void:
	var a: Vector2 = Vector2(minf(screen._drag_start.x, screen._drag_now.x), minf(screen._drag_start.y, screen._drag_now.y))
	var b: Vector2 = Vector2(maxf(screen._drag_start.x, screen._drag_now.x), maxf(screen._drag_start.y, screen._drag_now.y))
	var r: Rect2 = Rect2(a, b - a)
	if r.size.x < 2.0 or r.size.y < 2.0:
		return
	var mint: Color = HudFx.C_MINT
	draw_rect(r, Color(mint, 0.16), true)
	draw_rect(r, Color(1.0, 1.0, 1.0, 0.22), false, 1.0)
	draw_rect(r, Color(mint, 0.95), false, 1.6)
	# Уголки рамки.
	var cl: float = 10.0
	for corner: Array in [[r.position, Vector2(1, 1)], [Vector2(r.end.x, r.position.y), Vector2(-1, 1)], [Vector2(r.position.x, r.end.y), Vector2(1, -1)], [r.end, Vector2(-1, -1)]]:
		var pt: Vector2 = corner[0] as Vector2
		var d: Vector2 = corner[1] as Vector2
		draw_line(pt, pt + Vector2(cl * d.x, 0.0), Color(1, 1, 1, 0.95), 2.2, true)
		draw_line(pt, pt + Vector2(0.0, cl * d.y), Color(1, 1, 1, 0.95), 2.2, true)
	# Счётчик своих колонистов внутри рамки.
	var count: int = screen._units_in_rect(r).size()
	var font: Font = _font()
	var label: String = ("Колонисты: %d" % count) if count != 0 else "0 колонистов"
	var fs: int = 11
	var tw: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var lp: Vector2 = Vector2(clampf(r.position.x + 8.0, 8.0, size.x - tw - 20.0), clampf(r.position.y - 22.0, 8.0, size.y - 26.0))
	draw_rect(Rect2(lp.x - 5.0, lp.y - 2.0, tw + 12.0, 18.0), Color(0.02, 0.06, 0.09, 0.86))
	draw_rect(Rect2(lp.x - 5.0, lp.y - 2.0, tw + 12.0, 18.0), Color(mint, 0.35), false, 1.0)
	draw_string(font, lp + Vector2(0.0, 12.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, HudFx.C_TEXT)
