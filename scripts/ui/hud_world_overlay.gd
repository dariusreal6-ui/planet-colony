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
var _last_cam_sig: String = ""
var _cam_boost_until: float = 0.0
## Этап Б: dirty-перерисовка. _draw больше не перезаписывается 15–30 раз в секунду:
## только при смене камеры/выделения/hover/режима/drag (не чаще 30 Гц) либо при
## изменении тика симуляции (не чаще 10 Гц). В паузе без движения — 0 перерисовок.
var _last_draw_key: String = ""
var _next_draw_at: float = 0.0
var _state_acc: float = 0.0
var _last_tick_key: String = ""
## Счётчик фактических queue_redraw из _process (для perf-тестов и диагностики).
var redraw_requests: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(true)


func _process(delta: float) -> void:
	_time += delta
	if not is_visible_in_tree():
		_last_draw_key = ""
		return
	if screen == null or screen.session == null or screen._view3d == null:
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	var key: String = _draw_key()
	var want: bool = key != _last_draw_key
	if not want:
		# Состояние мира (ягоды/норы/зайцы/стройка) меняется на тике — проверяем 10 Гц.
		_state_acc += delta
		if _state_acc >= 0.1:
			_state_acc = 0.0
			var tk: String = "%d|%d|%d|%d|%s" % [int(world.tick), int(screen.sector_id),
				world.animals_in_sector(screen.sector_id).size(), world.dens_in_sector(screen.sector_id).size(),
				str(world.clock.paused)]
			if tk != _last_tick_key:
				_last_tick_key = tk
				want = true
	else:
		_state_acc = 0.0
	if not want:
		return
	# Камера/drag/preview — не чаще 30 Гц (как и раньше), затем финальный кадр
	# дорисовывается сразу после остановки (ключ всё ещё отличается от _last_draw_key).
	if key == _last_draw_key and _time < _next_draw_at:
		return
	_last_draw_key = key
	_next_draw_at = _time + 1.0 / 30.0
	redraw_requests += 1
	queue_redraw()


## Дешёвый ключ «что изменилось»: камера/сектор, выделение, режим, hover, drag,
## настройки HUD. Полные обходы мира (ягоды/норы/зайцы) здесь не выполняются.
func _draw_key() -> String:
	var st: GameSettings = _settings()
	var drag: String = ""
	if screen._dragging:
		drag = "%s|%s" % [str(screen.get("_drag_start")), str(screen.get("_drag_now"))]
	return "%s|%s|%s|%s|%s|%s|%s" % [
		_camera_sig(), str(screen._selected_building_id), String(screen._target_mode),
		str(screen.get("_hover_cell")), drag,
		str(st.hud_reveal_zoom) if st != null else "18",
		str(st.hud_progress_bars) if st != null else "1",
	]


func _settings() -> GameSettings:
	if screen != null and screen.settings != null:
		return screen.settings as GameSettings
	return null


## Сигнатура камеры/сектора: любое изменение → маркеры должны перерисоваться.
func _camera_sig() -> String:
	if screen == null or screen._view3d == null:
		return ""
	var v3 = screen._view3d
	var cm: Variant = v3.get("_cam")
	var cpos: Vector3 = (cm as Camera3D).position if cm is Camera3D else Vector3.ZERO
	return "%s|%s|%s|%s|%s|%s" % [str(v3.get("_az")), str(v3.get("_elev")), str(v3.get("_zoom")), str(cpos), str(v3.get("_built_sid")), str(screen.sector_id)]


## Видна ли клетка текущему игроку (туман войны economy-dev). Без API — всё видно.
func _cell_visible(cell: Vector2i) -> bool:
	if screen == null or screen.session == null:
		return false
	var w: WorldState = screen.session.world
	if w.has_method("is_cell_visible"):
		return bool(w.call("is_cell_visible", 1, screen.sector_id, cell))
	return true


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
	# v15: превью footprint стройки/переноса (2D-подсветка всех клеток).
	var tm: String = String(screen._target_mode)
	if (tm.begins_with("build_") or tm == "move_building") and screen._hover_cell.x >= 0:
		return true
	# v17: дикая природа (кусты/норы/зайцы) — ДО проверки progress/reveal: иначе при
	# выключенных полосах/дальнем зуме маркеры не перерисовывались при повороте камеры.
	# Только видимые клетки (туман войны).
	var sector: Sector = world.get_sector(screen.sector_id)
	if sector != null:
		for c: SectorCell in sector.cells:
			if c != null and c.resource == "berries" and _cell_visible(Vector2i(c.x, c.y)):
				return true
			# Этап В: 2D-таблички рудных жил вблизи (скрываются при отдалении).
			if c != null and RESOURCE_TAGS.has(c.resource) and reveal_alpha() > 0.01 and _cell_visible(Vector2i(c.x, c.y)):
				return true
	for dn: Dictionary in world.dens_in_sector(screen.sector_id):
		var dc_v: Variant = dn.get("cell", Vector2i(-1, -1))
		if dc_v is Vector2i and _cell_visible(dc_v as Vector2i):
			return true
	for an: Dictionary in world.animals_in_sector(screen.sector_id):
		var ac_v: Variant = an.get("cell", Vector2i(-1, -1))
		if ac_v is Vector2i and _cell_visible(ac_v as Vector2i):
			return true
	# Полосы прогресса: только если включены в настройках и камера достаточно близко.
	if not progress_enabled() or reveal_alpha() <= 0.01:
		return false
	for key: Variant in world.buildings.keys():
		var b: Building = world.buildings[key] as Building
		if b == null or b.sector_id != screen.sector_id:
			continue
		if not _cell_visible(b.cell):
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
	# 0) Дикая природа: ягодные кусты, норы и зайцы (2D-маркеры поверх 3D-мира).
	_draw_wildlife(v3, world, zscale)
	# 0.5) Этап В: 2D-таблички жил (вместо мелких белых Label3D на земле);
	# скрываются при отдалении камеры (как и остальные подписи HUD).
	if alpha > 0.01:
		_draw_resource_tags(v3, world, zscale)
	# 1) Полосы прогресса над зданиями.
	if progress_on:
		for key: Variant in world.buildings.keys():
				var b: Building = world.buildings[key] as Building
				if b == null or b.sector_id != screen.sector_id:
					continue
				if not _cell_visible(b.cell):
					continue
				_draw_building_progress(v3, world, b, zscale, alpha)
# 2) Обводка выбранного здания.
	if screen._selected_building_id != 0:
		var sel_b: Building = world.get_building(screen._selected_building_id)
		if sel_b != null and sel_b.sector_id == screen.sector_id:
			_draw_building_outline(v3, world, sel_b, zscale)
	# 2.5) v15: превью footprint стройки / переноса — ВСЕ клетки (зелёные/красные).
	_draw_footprint_preview(v3, world, zscale)
	# 3) Рамка drag-выделения поверх 3D-вида.
	if screen._dragging and screen._target_mode == "":
		_draw_drag_rect()


func _progress_of(world: WorldState, b: Building) -> Dictionary:
	# {"frac": float, "color": Color, "color2": Color} или пустой словарь.
	# color/color2 — градиент заливки: стройка голубая, добыча/производство зелёные.
	if not b.complete:
		var need_c: float = maxf(b.work_required, 0.001)
		# v17: реальный прогресс стройки хранится в CONSTRUCT-задаче (building.work_done
		# ядро выставляет только при завершении) — иначе полоса стояла на 0% до конца.
		var done_c: float = b.work_done
		if world != null:
			for key: Variant in world.work_tasks.keys():
				var tw: WorkTask = world.work_tasks[key] as WorkTask
				if tw != null and tw.kind == WorkTask.CONSTRUCT and tw.building == b:
					done_c = maxf(done_c, tw.work_done)
					break
		var frac_c: float = clampf(done_c / need_c, 0.0, 1.0)
		return {"frac": frac_c, "color": Color("#c8a35a"), "color2": Color("#d9c08a")}
	if b.exhausted:
		return {}
	if b.type_id == "mine":
		var frac_m: float = clampf(b.recipe_progress, 0.0, 1.0)
		return {"frac": frac_m, "color": Color("#5e6b3f"), "color2": Color("#a7b57a")}
	if b.recipe_id != "" and b.recipe_progress > 0.0:
		var recipe: Dictionary = GameData.get_instance().recipe_entry(b.recipe_id)
		if not recipe.is_empty():
			var need: float = maxf(float(recipe.get("time", 1.0)), 0.001)
			var frac_p: float = clampf(b.recipe_progress / need, 0.0, 1.0)
			return {"frac": frac_p, "color": Color("#5e6b3f"), "color2": Color("#a7b57a")}
	return {}


func _grad_color(c1: Color, c2: Color, t: float, alpha: float) -> Color:
	var cc: Color = c1.lerp(c2, clampf(t, 0.0, 1.0))
	cc.a = alpha
	return cc


func _draw_building_progress(v3, world: WorldState, b: Building, zscale: float, alpha: float) -> void:
	var info: Dictionary = _progress_of(world, b)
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
	draw_rect(Rect2(bx - 3.0 + br, by - 3.0, maxf(0.0, wbar + 6.0 - 2.0 * br), hbar + 6.0), Color(0.043, 0.035, 0.027, 0.82 * alpha))
	draw_circle(Vector2(bx - 3.0 + br, cy), br, Color(0.043, 0.035, 0.027, 0.82 * alpha))
	draw_circle(Vector2(bx + wbar + 3.0 - br, cy), br, Color(0.043, 0.035, 0.027, 0.82 * alpha))
	var r: float = hbar * 0.5
	draw_rect(Rect2(bx + r, by, maxf(0.0, wbar - 2.0 * r), hbar), Color(0.12, 0.095, 0.07, 0.97 * alpha))
	draw_circle(Vector2(bx + r, cy), r, Color(0.12, 0.095, 0.07, 0.97 * alpha))
	draw_circle(Vector2(bx + wbar - r, cy), r, Color(0.12, 0.095, 0.07, 0.97 * alpha))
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
	draw_string_outline(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0.043, 0.035, 0.027, 0.96 * alpha))
	draw_string(font, tp, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.99, 0.98, alpha))


## v15: клетки выбранного здания — ВСЕ cells footprint (b.cells из ядра; fallback — центр).
func _building_cells(v3, world: WorldState, b: Building) -> Array[Vector2i]:
	if screen != null and screen.has_method("_building_cells"):
		return screen._building_cells(b) as Array[Vector2i]
	var out: Array[Vector2i] = [b.cell]
	return out


## Экранные шестиугольники для набора клеток (только валидно спроецированные).
func _hex_list(v3, world: WorldState, cells: Array[Vector2i]) -> Array:
	var out: Array = []
	for c: Vector2i in cells:
		var pts: PackedVector2Array = v3.cell_hex_screen(world, screen.sector_id, c)
		if pts.size() >= 6:
			out.append(pts)
	return out


## Внешний контур объединения гексов: рёбра, встречающиеся один раз (общие внутренние
## рёбра соседних клеток отбрасываются).
func _boundary_edges(hexes: Array) -> Array:
	var edges: Dictionary = {}
	for hp: Variant in hexes:
		var pts: PackedVector2Array = hp as PackedVector2Array
		for i: int in range(6):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % 6]
			var ka: String = "%d,%d" % [roundi(a.x * 2.0), roundi(a.y * 2.0)]
			var kb: String = "%d,%d" % [roundi(b.x * 2.0), roundi(b.y * 2.0)]
			var key: String = (ka + "|" + kb) if ka < kb else (kb + "|" + ka)
			if edges.has(key):
				edges[key]["count"] = int(edges[key]["count"]) + 1
			else:
				edges[key] = {"a": a, "b": b, "count": 1}
	var out: Array = []
	for v: Variant in edges.values():
		if int((v as Dictionary)["count"]) == 1:
			out.append(v)
	return out


## v16: тонкий контур объединения гексов БЕЗ заливки, свечения и точек на углах.
## Тёмная тонкая подложка — только для читаемости линии на светлой траве/камне;
## основная окраска гексов — 3D-подложка на земле (ColonyView3D.set_ground_highlight).
func _draw_contour(hexes: Array, col: Color, width: float) -> void:
	if hexes.is_empty():
		return
	var edges: Array = _boundary_edges(hexes)
	for e: Variant in edges:
		var ed: Dictionary = e as Dictionary
		var a: Vector2 = ed["a"] as Vector2
		var b: Vector2 = ed["b"] as Vector2
		draw_line(a, b, Color(0.055, 0.043, 0.031, 0.88), width + 2.4, true)
		draw_line(a, b, col, width, true)


## Выбранное здание: ТОЛЬКО тонкий золотой контур внешней границы footprint.
## Никакой заливки/свечения/точек поверх модели — цвет снизу даёт 3D-подложка.
func _draw_building_outline(v3, world: WorldState, b: Building, _zscale: float) -> void:
	var cells: Array[Vector2i] = _building_cells(v3, world, b)
	var hexes: Array = _hex_list(v3, world, cells)
	if hexes.is_empty():
		return
	# Тёплое старое золото/янтарь; без пульсации и без точек.
	_draw_contour(hexes, Color("#d9b15f"), 2.4)


## v16: превью стройки/move — только тонкий контур всех клеток footprint:
## приглушённый мох (можно) / багрянец (нельзя). Без заливки, свечения, точек и ромбов.
## Основная окраска гексов — 3D-подложка на земле; 3D-призрак остаётся один в центре.
func _draw_footprint_preview(v3, world: WorldState, _zscale: float) -> void:
	if screen == null or world == null or screen._hover_cell.x < 0:
		return
	var tm: String = String(screen._target_mode)
	if tm == "" or not (tm.begins_with("build_") or tm == "move_building"):
		return
	var center: Vector2i = screen._hover_cell
	var cells: Array[Vector2i] = []
	var valid: bool = false
	if tm.begins_with("build_"):
		var type_id: String = tm.trim_prefix("build_")
		cells = screen._footprint_cells(center, type_id) as Array[Vector2i]
		valid = bool(screen._build_preview_valid(type_id, center))
	elif tm == "move_building":
		if screen._moving_building_id == 0:
			return
		var mb: Building = world.get_building(screen._moving_building_id)
		if mb == null:
			return
		cells = screen._footprint_cells(center, mb.type_id) as Array[Vector2i]
		valid = String(screen._building_move_reason(mb, center)) == ""
	if cells.is_empty():
		return
	var hexes: Array = _hex_list(v3, world, cells)
	if hexes.is_empty():
		return
	var col: Color = Color("#8fa260") if valid else Color("#c24632")
	_draw_contour(hexes, col, 2.8)


# ---------------------------------------------------------------- Дикая природа (2D-маркеры)

const RESOURCE_TAGS: Dictionary = {
	"iron": "Железо", "metal": "Металл", "coal": "Уголь", "gold": "Золото",
	"stone": "Камень", "rock": "Камень",
}


## Этап В: 2D-таблички рудных жил вместо мелких белых Label3D на земле.
## Рисуются только вблизи (alpha = reveal_alpha) и только для видимых клеток.
func _draw_resource_tags(v3, world: WorldState, zscale: float) -> void:
	var sid: int = int(screen.sector_id)
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	for c: SectorCell in sector.cells:
		if c == null or c.resource == "" or c.amount <= 0.5:
			continue
		if not RESOURCE_TAGS.has(c.resource):
			continue
		if c.occupant_kind == "building":
			continue
		var cell: Vector2i = Vector2i(c.x, c.y)
		if not _cell_visible(cell):
			continue
		var pts: PackedVector2Array = v3.cell_hex_screen(world, sid, cell)
		if pts.size() < 6:
			continue
		var box: Rect2 = _poly_bounds(pts)
		var center: Vector2 = box.get_center()
		_draw_wild_tag(center + Vector2(0.0, box.size.y * 0.20),
			"%s %d" % [String(RESOURCE_TAGS[c.resource]), int(round(c.amount))],
			Color("#f0dfc4"), zscale)


func _draw_wildlife(v3, world: WorldState, zscale: float) -> void:
	var sid: int = int(screen.sector_id)
	var sector: Sector = world.get_sector(sid)
	if sector == null:
		return
	# 1) Ягодные кусты.
	for c: SectorCell in sector.cells:
		if c == null or c.resource != "berries":
			continue
		if not _cell_visible(Vector2i(c.x, c.y)):
			continue
		var pts: PackedVector2Array = v3.cell_hex_screen(world, sid, Vector2i(c.x, c.y))
		if pts.size() < 6:
			continue
		var box: Rect2 = _poly_bounds(pts)
		var center: Vector2 = box.get_center()
		var r: float = clampf(box.size.y * 0.135, 6.0, 15.0)
		_draw_berry_bush(center + Vector2(0.0, -r * 0.15), r, c.amount, c.max_amount)
		_draw_wild_tag(center + Vector2(0.0, r * 1.55), ("Ягоды %d" % int(round(c.amount))) if c.amount > 0.5 else "Куст пуст",
			Color("#ead8c4") if c.amount > 0.5 else Color("#c9b8a8"), zscale)
	# 2) Норы зайцев.
	for den: Dictionary in world.dens_in_sector(sid):
		var dc: Vector2i = den.get("cell", Vector2i(-1, -1)) as Vector2i
		if not _cell_visible(dc):
			continue
		var dpts: PackedVector2Array = v3.cell_hex_screen(world, sid, dc)
		if dpts.size() < 6:
			continue
		var dbox: Rect2 = _poly_bounds(dpts)
		var dcenter: Vector2 = dbox.get_center() + Vector2(0.0, dbox.size.y * 0.12)
		var dr: float = clampf(dbox.size.y * 0.12, 5.0, 13.0)
		_draw_den(dcenter, dr, den, world, sid)
		_draw_wild_tag(dcenter + Vector2(0.0, dr * 1.9), "Нора", Color("#e6d2ac"), zscale)
	# 3) Зайцы.
	for animal: Dictionary in world.animals_in_sector(sid):
		if float(animal.get("hp", 0.0)) <= 0.0:
			continue
		var ac: Vector2i = animal.get("cell", Vector2i(-1, -1)) as Vector2i
		if not _cell_visible(ac):
			continue
		var apts: PackedVector2Array = v3.cell_hex_screen(world, sid, ac)
		if apts.size() < 6:
			continue
		var abox: Rect2 = _poly_bounds(apts)
		var acenter: Vector2 = abox.get_center() + Vector2(0.0, -abox.size.y * 0.04)
		var ar: float = clampf(abox.size.y * 0.13, 6.0, 14.0)
		var fleeing: bool = String(animal.get("state", "")) == "flee"
		_draw_hare(acenter, ar, float(animal.get("hp", 0.0)), float(animal.get("max_hp", 1.0)), fleeing)
		var hp_txt: String = "Заяц %d/%d" % [int(ceil(float(animal.get("hp", 0.0)))), int(ceil(float(animal.get("max_hp", 0.0))))]
		_draw_wild_tag(acenter + Vector2(0.0, ar * 2.05), hp_txt, Color("#f0dca8") if fleeing else Color("#f2e8d2"), zscale)


func _poly_bounds(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p: Vector2 in pts:
		r = r.expand(p)
	return r


func _draw_wild_tag(pos: Vector2, text: String, col: Color, zscale: float) -> void:
	var font: Font = _font()
	var fs: int = clampi(roundi(11.0 * clampf(zscale, 0.78, 1.15)), 9, 13)
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var box: Rect2 = Rect2(pos.x - tw * 0.5 - 5.0, pos.y - 8.0, tw + 10.0, 16.0)
	if box.position.y < 30.0 or box.position.y > size.y - 6.0 or box.end.x < 0.0 or box.position.x > size.x:
		return
	draw_rect(box, Color(0.043, 0.035, 0.027, 0.76))
	draw_rect(box, Color(Color("#c8a35a"), 0.34), false, 1.0)
	draw_string(font, Vector2(box.position.x + 5.0, box.position.y + 12.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _draw_berry_bush(center: Vector2, r: float, amount: float, max_amount: float) -> void:
	var depleted: bool = amount <= 0.5
	# Тень под кустом.
	draw_circle(center + Vector2(0.0, r * 0.82), r * 0.86, Color(0.01, 0.02, 0.02, 0.28))
	if depleted:
		# Истощённый куст: бурые ветки без ягод.
		var twig: Color = Color("#6e5238")
		var dark: Color = Color("#3f3022")
		draw_line(center + Vector2(0.0, r * 0.75), center + Vector2(0.0, -r * 0.55), dark, maxf(2.2, r * 0.24), true)
		draw_line(center + Vector2(0.0, r * 0.2), center + Vector2(-r * 0.75, -r * 0.45), twig, maxf(1.8, r * 0.18), true)
		draw_line(center + Vector2(0.0, r * 0.05), center + Vector2(r * 0.72, -r * 0.5), twig, maxf(1.8, r * 0.18), true)
		draw_circle(center + Vector2(-r * 0.75, -r * 0.45), maxf(1.2, r * 0.13), twig)
		draw_circle(center + Vector2(r * 0.72, -r * 0.5), maxf(1.2, r * 0.13), twig)
		return
	# Крона: несколько перекрывающихся кругов + тёмная обводка для читаемости на любом фоне.
	for off: Vector2 in [Vector2(-r * 0.62, r * 0.05), Vector2(r * 0.62, r * 0.05), Vector2(0.0, -r * 0.45), Vector2(0.0, r * 0.35)]:
		draw_circle(center + off, r * 0.84 + 1.2, Color(0.09, 0.11, 0.06, 0.95))
	for off2: Vector2 in [Vector2(-r * 0.58, r * 0.08), Vector2(r * 0.58, r * 0.08), Vector2(0.0, -r * 0.42), Vector2(0.0, r * 0.32)]:
		draw_circle(center + off2, r * 0.8, Color("#2f3520"))
	for off3: Vector2 in [Vector2(-r * 0.35, -r * 0.25), Vector2(r * 0.3, -r * 0.32), Vector2(-r * 0.1, r * 0.2)]:
		draw_circle(center + off3, r * 0.42, Color("#444b2a"))
	# Ягоды: чем больше запас, тем больше гроздей (от 2 до 7).
	var frac: float = clampf(amount / maxf(max_amount, 1.0), 0.0, 1.0)
	var count: int = clampi(2 + int(round(frac * 5.0)), 2, 7)
	var seeds: Array[Vector2] = [Vector2(-0.48, 0.05), Vector2(0.42, 0.12), Vector2(-0.12, -0.38), Vector2(0.16, 0.38), Vector2(-0.55, 0.5), Vector2(0.55, -0.28), Vector2(0.02, 0.02)]
	for i: int in range(count):
		var p: Vector2 = center + seeds[i] * r
		draw_circle(p, r * 0.3 + 1.2, Color("#3a1f1a"))
		draw_circle(p, r * 0.28, Color("#7e2a24"))
		draw_circle(p + Vector2(-r * 0.08, -r * 0.09), r * 0.1, Color("#b8755a"))


func _draw_den(center: Vector2, r: float, den: Dictionary, world: WorldState, sid: int) -> void:
	# Тень и земляной холмик.
	draw_circle(center + Vector2(0.0, r * 0.6), r * 1.25, Color(0.01, 0.02, 0.02, 0.3))
	draw_circle(center, r * 1.18 + 1.5, Color("#1c130d"))
	draw_circle(center, r * 1.16, Color("#5a4230"))
	draw_circle(center + Vector2(-r * 0.28, -r * 0.32), r * 0.72, Color("#6e5238"))
	# Тёмный вход норы (смещён вниз, чтобы читался как лаз).
	draw_circle(center + Vector2(0.0, r * 0.24), r * 0.68, Color("#1a120d"))
	draw_circle(center + Vector2(0.0, r * 0.36), r * 0.48, Color("#120c08"))
	# Травинки по краю.
	for dx: float in [-1.05, -0.75, 0.78, 1.05]:
		draw_line(center + Vector2(dx * r, r * 0.45), center + Vector2(dx * r * 1.2, r * 0.05), Color("#5e6b3f"), maxf(1.4, r * 0.14), true)
	# Индикатор кулдауна выпуска: маленькая точка (зелёная — заяц скоро, серая — лимит).
	var hare_cfg: Dictionary = GameData.get_instance().wildlife.get("hare", {}) as Dictionary
	var max_h: int = int(hare_cfg.get("max_per_sector", 5))
	var at_limit: bool = world.animals_in_sector(sid).size() >= max_h
	var soon: bool = float(den.get("spawn_timer", 0.0)) <= 0.0 and not at_limit
	draw_circle(center + Vector2(r * 0.95, -r * 0.95), r * 0.25, Color("#1b2b24"))
	draw_circle(center + Vector2(r * 0.95, -r * 0.95), r * 0.16, Color("#8a9a5c") if soon else (Color("#7d735f") if at_limit else Color("#d9b15f")))


func _draw_hare(center: Vector2, r: float, hp: float, max_hp: float, fleeing: bool) -> void:
	var body: Color = Color("#7a5e43") if not fleeing else Color("#8a6a48")
	var outline: Color = Color("#1c1510")
	draw_circle(center + Vector2(0.0, r * 0.95), r * 0.94, Color(0.01, 0.02, 0.02, 0.3))
	# Уши (два вытянутых уха с розовой серединой).
	for ex: float in [-0.35, 0.35]:
		var base: Vector2 = center + Vector2(ex * r, -r * 0.35)
		var tip: Vector2 = center + Vector2((ex + (0.08 if ex > 0.0 else -0.08)) * r, -r * 1.65)
		draw_line(base, tip, outline, maxf(4.0, r * 0.8), true)
		draw_line(base, tip, body, maxf(2.4, r * 0.52), true)
		draw_line(base + Vector2(0.0, -r * 0.12), tip + Vector2(0.0, r * 0.12), Color("#6e4f3c"), maxf(1.2, r * 0.24), true)
	# Тело, голова, хвост.
	draw_circle(center + Vector2(0.0, r * 0.2), r * 0.92 + 1.6, outline)
	draw_circle(center + Vector2(0.0, r * 0.2), r * 0.9, body)
	draw_circle(center + Vector2(r * 0.62, -r * 0.12), r * 0.56 + 1.5, outline)
	draw_circle(center + Vector2(r * 0.62, -r * 0.12), r * 0.54, body)
	draw_circle(center + Vector2(-r * 0.84, r * 0.42), r * 0.34 + 1.2, outline)
	draw_circle(center + Vector2(-r * 0.84, r * 0.42), r * 0.32, Color("#9a8b70"))
	# Глаз и носик.
	draw_circle(center + Vector2(r * 0.82, -r * 0.2), maxf(1.2, r * 0.15), Color("#1c1510"))
	draw_circle(center + Vector2(r * 1.08, r * 0.02), maxf(1.0, r * 0.1), Color("#2a1b12"))
	# Мини-полоска HP, если заяц ранен.
	if hp < max_hp - 1e-6:
		var bw: float = maxf(22.0, r * 3.2)
		var bx: float = center.x - bw * 0.5
		var by: float = center.y - r * 2.15
		draw_rect(Rect2(bx - 1.0, by - 1.0, bw + 2.0, 5.0), Color(0.043, 0.035, 0.027, 0.85))
		draw_rect(Rect2(bx, by, bw * clampf(hp / maxf(max_hp, 0.01), 0.0, 1.0), 3.0), Color("#d9b15f") if not fleeing else Color("#e0a050"))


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
	draw_rect(Rect2(lp.x - 5.0, lp.y - 2.0, tw + 12.0, 18.0), Color(0.063, 0.051, 0.039, 0.86))
	draw_rect(Rect2(lp.x - 5.0, lp.y - 2.0, tw + 12.0, 18.0), Color(mint, 0.35), false, 1.0)
	draw_string(font, lp + Vector2(0.0, 12.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, HudFx.C_TEXT)
