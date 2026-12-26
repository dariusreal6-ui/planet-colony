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
	# Пульс обводки/рамка drag — 30 Гц; статичные полосы прогресса — 15 Гц (плавности
	# достаточно, а нагрузка на 2D-перерисовку вдвое ниже).
	var interval: float = 1.0 / 30.0
	if screen == null or (screen._selected_building_id == 0 and not screen._dragging):
		interval = 1.0 / 15.0
	if _acc < interval:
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
	# {"frac": float, "color": Color, "color2": Color} или пустой словарь.
	# color/color2 — градиент заливки: стройка голубая, добыча/производство зелёные.
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		var frac_c: float = clampf(b.work_done / need_c, 0.0, 1.0)
		return {"frac": frac_c, "color": Color("#2f9fe6"), "color2": Color("#93e7ff")}
	if b.exhausted:
		return {}
	if b.type_id == "mine":
		var frac_m: float = clampf(b.recipe_progress, 0.0, 1.0)
		return {"frac": frac_m, "color": Color("#2c9a59"), "color2": Color("#8ff0a8")}
	if b.recipe_id != "" and b.recipe_progress > 0.0:
		var recipe: Dictionary = GameData.get_instance().recipe_entry(b.recipe_id)
		if not recipe.is_empty():
			var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
			var frac_p: float = clampf(b.recipe_progress / need, 0.0, 1.0)
			return {"frac": frac_p, "color": Color("#2c9a59"), "color2": Color("#8ff0a8")}
	return {}


func _grad_color(c1: Color, c2: Color, t: float, alpha: float) -> Color:
	var cc: Color = c1.lerp(c2, clampf(t, 0.0, 1.0))
	cc.a = alpha
	return cc


func _draw_building_progress(v3, world: WorldState, b: Building, zscale: float, alpha: float) -> void:
	var info: Dictionary = _progress_of(b)
	if info.is_empty():
		return
	var rect: Rect2 = v3.building_screen_rect(world, b)
	if rect.size.x <= 1.0:
		return
	if rect.position.y < 26.0 or rect.position.y > size.y - 8.0 or rect.position.x < -100.0 or rect.position.x > size.x + 100.0:
		return
	# Ширина — по проекции СВОЕГО гекса (88%, но не шире 104 px): полоса центрирована
	# над клеткой здания и не заходит на соседние гексы; на отдалении скрывается по alpha.
	var hex_pts: PackedVector2Array = v3.cell_hex_screen(world, screen.sector_id, b.cell)
	var hex_rect: Rect2 = rect
	if hex_pts.size() >= 6:
		hex_rect = Rect2(hex_pts[0], Vector2.ZERO)
		for hp: Vector2 in hex_pts:
			hex_rect = hex_rect.expand(hp)
	var cx: float = hex_rect.get_center().x
	var wbar: float = clampf(hex_rect.size.x * 0.88, 40.0, 104.0)
	var hbar: float = clampf(8.6 * clampf(zscale, 0.72, 1.15), 6.0, 10.6)
	var bx: float = cx - wbar * 0.5
	# Над крышей: выше bounding box здания + место под крупный процент.
	var by: float = rect.position.y - hbar - clampf(21.0 * zscale, 15.0, 25.0)
	if by < 34.0:
		return
	var font: Font = _font()
	var fs: int = maxi(11, roundi(14.0 * clampf(zscale, 0.8, 1.22)))
	var text: String = "%d%%" % clampi(roundi(float(info.get("frac", 0.0)) * 100.0), 0, 100)
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var rad: int = int(ceil(hbar * 0.5))
	# Тёмная мягкая подложка-пилюля + внутренний трек. Рисуем прямоугольниками и
	# кругами-торцами без StyleBoxFlat/draw_style_box (дешевле в Compatibility).
	var cy: float = by + hbar * 0.5
	var br: float = hbar * 0.5 + 3.0
	draw_rect(Rect2(bx - 3.0 + br, by - 3.0, maxf(0.0, wbar + 6.0 - 2.0 * br), hbar + 6.0), Color(0.01, 0.025, 0.04, 0.82 * alpha))
	draw_circle(Vector2(bx - 3.0 + br, cy), br, Color(0.01, 0.025, 0.04, 0.82 * alpha))
	draw_circle(Vector2(bx + wbar + 3.0 - br, cy), br, Color(0.01, 0.025, 0.04, 0.82 * alpha))
	var r: float = hbar * 0.5
	draw_rect(Rect2(bx + r, by, maxf(0.0, wbar - 2.0 * r), hbar), Color(0.055, 0.10, 0.14, 0.97 * alpha))
	draw_circle(Vector2(bx + r, cy), r, Color(0.055, 0.10, 0.14, 0.97 * alpha))
	draw_circle(Vector2(bx + wbar - r, cy), r, Color(0.055, 0.10, 0.14, 0.97 * alpha))
	# Тонкая рамка трека (верх/низ) для аккуратности.
	draw_line(Vector2(bx + r, by), Vector2(bx + wbar - r, by), Color(1.0, 1.0, 1.0, 0.16 * alpha), 1.0, true)
	draw_line(Vector2(bx + r, by + hbar), Vector2(bx + wbar - r, by + hbar), Color(0.0, 0.0, 0.0, 0.30 * alpha), 1.0, true)
	var frac: float = clampf(float(info.get("frac", 0.0)), 0.0, 1.0)
	var c1: Color = info.get("color") as Color
	var c2: Color = info.get("color2") as Color
	var fill_w: float = wbar * frac
	if fill_w > 0.5:
		if fill_w <= 2.0 * r:
			draw_circle(Vector2(bx + maxf(fill_w * 0.5, r * 0.55), by + r), maxf(1.0, fill_w * 0.5), _grad_color(c1, c2, 0.0, alpha))
		else:
			draw_circle(Vector2(bx + r, by + r), r, _grad_color(c1, c2, 0.0, alpha))
			var inner_w: float = fill_w - 2.0 * r
			var slices: int = 16
			for i: int in range(slices):
				var x0: float = bx + r + inner_w * float(i) / float(slices)
				var x1: float = bx + r + inner_w * float(i + 1) / float(slices)
				var t: float = clampf(((x0 + x1) * 0.5) / wbar, 0.0, 1.0)
				draw_rect(Rect2(x0, by, (x1 - x0) + 0.6, hbar), _grad_color(c1, c2, t, alpha))
			draw_circle(Vector2(bx + fill_w - r, by + r), r, _grad_color(c1, c2, clampf(fill_w / wbar, 0.0, 1.0), alpha))
			# Мягкий блик сверху и тень снизу — «объёмная» пилюля.
			draw_line(Vector2(bx + r, by + 1.5), Vector2(bx + fill_w - r, by + 1.5), Color(1.0, 1.0, 1.0, 0.32 * alpha), 1.4, true)
			draw_line(Vector2(bx + r, by + hbar - 1.3), Vector2(bx + fill_w - r, by + hbar - 1.3), Color(0.0, 0.0, 0.0, 0.24 * alpha), 1.3, true)
	# Тонкий светлый блик-ободок по верхней кромке пилюли (вместо StyleBox-рамки).
	draw_line(Vector2(bx + r, by + 0.8), Vector2(bx + wbar - r, by + 0.8), Color(1.0, 1.0, 1.0, 0.22 * alpha), 1.0, true)
	# Крупный читаемый процент по центру над полосой (тёмная обводка + светлый текст).
	var tp: Vector2 = Vector2(cx - tw * 0.5, by - 5.0)
	draw_string_outline(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.012, 0.03, 0.045, 0.96 * alpha))
	draw_string(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.99, 0.98, alpha))


func _draw_building_outline(v3, world: WorldState, b: Building, zscale: float) -> void:
	# Обводка по ШЕСТИГРАННОМУ контуру клетки выбранного здания (проекция гекса).
	var pts: PackedVector2Array = v3.cell_hex_screen(world, screen.sector_id, b.cell)
	if pts.size() < 6:
		return
	var pulse: float = 0.5 + 0.5 * sin(_time * 4.2)
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	# Лёгкая мятная заливка выбранной клетки + внешнее свечение + основной контур.
	draw_colored_polygon(pts, Color(HudFx.C_MINT, 0.09 + 0.07 * pulse))
	draw_polyline(closed, Color(HudFx.C_MINT, 0.16 + 0.10 * pulse), 7.0 + 1.6 * pulse, true)
	var cc: Color = HudFx.C_MINT.lerp(Color("#eafffa"), 0.22 + 0.34 * pulse)
	draw_polyline(closed, Color(cc, 0.95), 2.6, true)
	draw_polyline(closed, Color(1.0, 1.0, 1.0, 0.24 + 0.22 * pulse), 1.0, true)
	# Вершины-маркеры по 6 углам гекса (пульсируют, показывают выбранную клетку).
	for pt: Vector2 in pts:
		draw_circle(pt, 4.4 + 0.9 * pulse, Color(0.02, 0.05, 0.07, 0.86))
		draw_circle(pt, 2.5 + 0.6 * pulse, cc)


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
