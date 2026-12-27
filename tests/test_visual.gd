class_name TestVisual
extends RefCounted
## Тесты фазы «визуал и виды карты»:
## — отрисовка кадра не пишет в WorldState (state_hash до и после совпадает);
## — кэш текстур 32×32 с 3 вариациями детерминирован;
## — переключение видов (GlobalMapScreen <-> ColonyView) без перезагрузки,
##   камера и модель выделения сохраняются;
## — меню ПКМ строится только из query_actions;
## — этап 4: гексагональная карта — аксиальные координаты HexGrid, соседство
##   из данных планеты, выбор сектора кликом, вход двойным кликом / Enter,
##   карта занимает не менее 70% высоты окна, state_hash не меняется.


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = await _test_tile_cache() and ok
	ok = await _test_visual_reads_only(tree) and ok
	ok = await _test_view_switching(tree) and ok
	ok = await _test_menu_from_query_actions(tree) and ok
	ok = await _test_hex_geometry(tree) and ok
	ok = await _test_hex_map_layout(tree) and ok
	ok = await _test_hex_map_input(tree) and ok
	return ok


static func _session(seed_value: int = 20261225) -> GameSession:
	return GameSession.new(seed_value, GameData.get_instance(), [])


static func _test_tile_cache() -> bool:
	var t: MiniTest = MiniTest.new("Визуал: кэш текстур")
	var data: GameData = GameData.get_instance()
	t.equal(VisualAssets.tile_size(data), 32, "размер тайла 32")
	t.equal(VisualAssets.variations(data), 3, "вариаций на тип рельефа: 3")
	var sec: Sector = _session().world.planet.sectors[0]
	var terrain: String = sec.cells[0].terrain
	var a: Texture2D = VisualAssets.terrain_tile(data, terrain, 0, 0)
	var b: Texture2D = VisualAssets.terrain_tile(data, terrain, 0, 0)
	t.check(a != null and a.get_width() == 32 and a.get_height() == 32, "тайл 32×32")
	t.check(a == b, "одинаковые аргументы -> тот же кэшированный объект")
	var c: Texture2D = VisualAssets.terrain_tile(data, terrain, 1, 0)
	t.check(c != null and c != a, "вариация 1 отличается от вариации 0")
	var m0: Texture2D = VisualAssets.terrain_tile(data, terrain, 0, 0)
	var m5: Texture2D = VisualAssets.terrain_tile(data, terrain, 0, 5)
	t.check(m5 != null and m5 != m0, "маска краёв даёт отдельную текстуру")
	var v1: int = VisualAssets.variant_for(7, 3, 4, 1)
	var v2: int = VisualAssets.variant_for(7, 3, 4, 1)
	t.check(v1 == v2 and v1 >= 0 and v1 < 3, "variant_for детерминирован и в 0..2")
	var biome: String = sec.biome
	var bt: Texture2D = VisualAssets.biome_tile(data, biome, 2)
	t.check(bt != null and bt.get_width() == 32 and bt.get_height() == 32, "тайл биома 32×32")
	return t.finish()


static func _test_visual_reads_only(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Визуал: чтение состояния и кадр")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(3):
		await tree.process_frame
	host.show_map()
	var h0 = session.state_hash()
	for i: int in range(4):
		host.map_view._canvas.queue_redraw()
		await tree.process_frame
	t.equal(session.state_hash(), h0, "карта планеты: state_hash до и после кадров совпадает")
	host.show_colony()
	var h1 = session.state_hash()
	for i: int in range(4):
		host.colony_view._grid.queue_redraw()
		await tree.process_frame
	t.equal(session.state_hash(), h1, "вид колонии: state_hash до и после кадров совпадает")
	t.check(host.colony_view._view3d != null and host.colony_view._view3d_host != null, "отрисовка поселения идёт через 3D-вид")
	host.queue_free()
	await tree.process_frame
	return t.finish()


static func _test_view_switching(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Виды: переключение без загрузки")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	var cv: GameScreen = host.colony_view
	var mv: GlobalMapScreen = host.map_view
	t.check(cv != null and mv != null, "оба вида созданы один раз")
	t.check(cv.visible and not mv.visible, "старт: видна колония")

	cv._cam_pan = Vector2(48.0, -22.0)
	cv.selection.select_units([1])
	var sel_before: int = cv.selection.selected.size()
	cv.selection.select_units([1])
	sel_before = cv.selection.selected.size()
	var h_before = session.state_hash()

	host.show_map()
	await tree.process_frame
	t.check(mv.visible and not cv.visible, "show_map: видна карта, колония скрыта")
	t.check(host.is_map_visible(), "хост знает, что показана карта")
	t.check(mv.session == session, "карта использует ту же сессию")
	t.check(mv.selection == cv.selection, "модель выделения общая для обоих видов")

	host.show_colony()
	await tree.process_frame
	t.check(cv.visible and not mv.visible, "show_colony: снова видна колония")
	t.equal(cv._cam_pan, Vector2(48.0, -22.0), "камера колонии сохранилась")
	t.check(host.colony_view == cv and host.map_view == mv, "виды не пересоздаются (без загрузки)")
	t.equal(host.colony_view.selection.selected.size(), sel_before, "выделение сохранилось")
	t.equal(host.colony_view.sector_id, cv.sector_id, "сектор колонии сохранился")
	host.queue_free()
	await tree.process_frame
	# state_hash не зависит от переключения видов (часы стоят, тиков нет)
	t.equal(session.state_hash(), h_before, "переключение видов не меняет state_hash")
	return t.finish()


static func _test_menu_from_query_actions(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Меню ПКМ строится только из query_actions")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	var mv: GlobalMapScreen = host.map_view
	host.show_map()
	await tree.process_frame

	var w: WorldState = session.world
	for sid: int in [w.planet.capital_sector_id]:
		var actions: Array[Dictionary] = session.commands.query_actions(1, sid)
		mv.open_context_menu(sid, Vector2(200.0, 200.0))
		var entries: Array[Dictionary] = mv.menu_entries()
		t.equal(entries.size(), actions.size(), "число пунктов меню = числу действий query_actions")
		var same: bool = entries.size() == actions.size()
		for i: int in range(mini(entries.size(), actions.size())):
			var e: Dictionary = entries[i]
			var a: Dictionary = actions[i]
			if String(e.get("action", "")) != String(a.get("action", "")):
				same = false
			if bool(e.get("enabled", false)) != bool(a.get("enabled", false)):
				same = false
			if String(e.get("reason", "")) != String(a.get("reason", "")):
				same = false
		t.check(same, "пункты совпадают с query_actions (action/enabled/reason)")
		var stubs_disabled: bool = true
		for e2: Dictionary in entries:
			var act: String = String(e2.get("action", ""))
			if act == "send_resources" or act == "set_alliance":
				if bool(e2.get("enabled", false)):
					stubs_disabled = false
		t.check(stubs_disabled, "заглушки send_resources / set_alliance остаются выключены")
		mv.close_menu()
		await tree.process_frame
	host.queue_free()
	await tree.process_frame
	return t.finish()


# ---------------------------------------------------------------- Этап 4: гексы

## Нажатие ЛКМ «в точку экрана» напрямую в обработчик карты (без реального курсора).
static func _click(mv: GlobalMapScreen, pos: Vector2) -> void:
	var down: InputEventMouseButton = InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	mv._on_map_input(down)
	var up: InputEventMouseButton = InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	mv._on_map_input(up)


static func _key_event(keycode: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	return ev


## Этап 4: математика гексов (HexGrid) и гексагональное соседство из данных планеты.
static func _test_hex_geometry(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Гексы: координаты, расстояния, соседство")
	# --- упаковка секторов (col,row) <-> аксиальные координаты (q,r) ---
	var round_ok: bool = true
	for row: int in range(0, 7):
		for col: int in range(0, 7):
			var h: Vector2i = HexGrid.offset_to_axial(col, row)
			if HexGrid.axial_to_offset(h) != Vector2i(col, row):
				round_ok = false
	t.check(round_ok, "упаковка (col,row) <-> (q,r) обратима")
	t.equal(HexGrid.offset_to_axial(0, 0), Vector2i(0, 0), "первый сектор — гекс (0;0)")
	t.equal(HexGrid.offset_to_axial(0, 1), Vector2i(0, 1), "нечётный ряд упаковки не смещён по q")
	t.equal(HexGrid.offset_to_axial(0, 2), Vector2i(-1, 2), "следующий чётный ряд возвращается на вертикаль первого")
	t.equal(HexGrid.axial_to_offset(Vector2i(-1, 2)), Vector2i(0, 2), "обратный пересчёт даёт тот же (col,row)")

	# --- пиксели <-> гекс ---
	var px_ok: bool = true
	for q: int in range(-3, 4):
		for r: int in range(-3, 4):
			for s: float in [24.0, 57.5, 164.5714]:
				var p: Vector2 = HexGrid.to_pixel(Vector2i(q, r), s)
				if HexGrid.from_pixel(p, s) != Vector2i(q, r):
					px_ok = false
	t.check(px_ok, "пиксели -> гекс: обратное преобразование точное на разных масштабах")
	var origin: Vector2i = Vector2i(0, 0)
	var near_ok: bool = true
	for d: Vector2i in HexGrid.DIRECTIONS:
		var c: Vector2 = HexGrid.to_pixel(origin, 50.0)
		var off: Vector2 = Vector2(d.x, d.y)
		# Точка в стороне от центра, но внутри того же гекса (0.3 * s).
		var probe: Vector2 = c + off.normalized() * 15.0 if off.length() > 0.0 else c
		if HexGrid.from_pixel(probe, 50.0) != origin:
			near_ok = false
	t.check(near_ok, "точка рядом с центром (внутри гекса) даёт тот же гекс")

	# --- соседи и расстояния ---
	var nb: Array[Vector2i] = HexGrid.neighbors(origin)
	t.equal(nb.size(), 6, "у гекса шесть соседей")
	var nb_ok: bool = true
	var uniq: Dictionary = {}
	for n: Vector2i in nb:
		if uniq.has(n):
			nb_ok = false
		uniq[n] = true
		if HexGrid.distance(origin, n) != 1 or not HexGrid.is_adjacent(origin, n):
			nb_ok = false
	t.check(nb_ok, "все шесть соседей различны и на расстоянии 1")
	t.equal(HexGrid.distance(origin, origin), 0, "расстояние до самого себя — 0")
	t.equal(HexGrid.is_adjacent(origin, Vector2i(2, 0)), false, "гекс (2;0) не сосед (0;0)")
	var dist_ok: bool = true
	for q2: int in range(-3, 4):
		for r2: int in range(-3, 4):
			var a: Vector2i = Vector2i(q2, r2)
			if HexGrid.distance(origin, a) != HexGrid.distance(a, origin):
				dist_ok = false
			if HexGrid.distance(origin, a) > HexGrid.distance(origin, Vector2i(1, 0)) + HexGrid.distance(Vector2i(1, 0), a):
				dist_ok = false
	t.check(dist_ok, "расстояние симметрично и подчиняется неравенству треугольника")
	t.equal(HexGrid.distance(origin, Vector2i(1, -1)), 1, "направление (1;-1) — соседнее")
	t.equal(HexGrid.distance(origin, Vector2i(2, -1)), 2, "два шага по гексам — расстояние 2")

	# --- полигон и габариты ---
	var center: Vector2 = Vector2(100.0, 50.0)
	var pts: PackedVector2Array = HexGrid.polygon(center, 40.0)
	t.equal(pts.size(), 6, "гекс — шесть вершин")
	var radius_ok: bool = true
	for p2: Vector2 in pts:
		if absf(p2.distance_to(center) - 40.0) > 1e-4:
			radius_ok = false
	t.check(radius_ok, "все вершины лежат на радиусе s от центра")
	var lo_y: float = pts[0].y
	var hi_y: float = pts[0].y
	for p3: Vector2 in pts:
		lo_y = minf(lo_y, p3.y)
		hi_y = maxf(hi_y, p3.y)
	t.check(absf(lo_y - (center.y - 40.0)) < 1e-4 and absf(hi_y - (center.y + 40.0)) < 1e-4,
		"pointy-top: вершины точно над и под центром")
	var one: Array[Vector2i] = [Vector2i(0, 0)]
	var single: Rect2 = HexGrid.bounds(one, 40.0)
	t.check(absf(single.size.x - HexGrid.hex_size_px(40.0).x) < 1e-4 and absf(single.size.y - 80.0) < 1e-4,
		"габарит одного гекса равен hex_size_px")
	t.check(absf(single.get_center().x - 0.0) < 1e-4 and absf(single.get_center().y - 0.0) < 1e-4,
		"габарит одного гекса центрирован на гексе")

	# --- планета: гексагональные координаты и соседство ---
	var data: GameData = GameData.get_instance()
	var p: Planet = PlanetGenerator.generate(20261225, data)
	var p_again: Planet = PlanetGenerator.generate(20261225, data)
	var hex_unique: Dictionary = {}
	var hex_ok: bool = true
	var lookup_ok: bool = true
	for sec: Sector in p.sectors:
		if hex_unique.has(sec.hex_pos):
			hex_ok = false
		hex_unique[sec.hex_pos] = true
		if p.sector_at_hex(sec.hex_pos) != sec:
			lookup_ok = false
	t.check(hex_ok, "у секторов уникальные гексагональные координаты")
	t.check(lookup_ok, "planet.sector_at_hex(hex_pos) возвращает сам сектор")
	t.equal(p.hexes().size(), p.sectors.size(), "planet.hexes() — по одному гексу на сектор")
	t.check(p.hexes() == p_again.hexes(), "гексагональные координаты детерминированы по seed")
	t.equal(p.sector_at_hex(Vector2i(99, 99)), null, "planet.sector_at_hex вне карты — null")

	var adj_from_hex: bool = true
	var sym: bool = true
	var step_ok: bool = true
	for sec2: Sector in p.sectors:
		var expected: Array[int] = []
		for dir: Vector2i in HexGrid.DIRECTIONS:
			var n2: Sector = p.sector_at_hex(sec2.hex_pos + dir)
			if n2 != null:
				expected.append(n2.id)
		if expected != sec2.neighbors:
			adj_from_hex = false
		for nb_id: int in sec2.neighbors:
			var other: Sector = p.get_sector(nb_id)
			if not other.neighbors.has(sec2.id):
				sym = false
			if HexGrid.distance(sec2.hex_pos, other.hex_pos) != 1:
				step_ok = false
	t.check(adj_from_hex, "Sector.neighbors = соседи по шести направлениям гекса")
	t.check(sym, "соседство по гексам симметрично")
	t.check(step_ok, "все соседи сектора — на расстоянии 1 гекс")
	return t.finish()


## Этап 4: раскладка гекс-карты на экране — не менее 70% высоты, попадание в сектор.
static func _test_hex_map_layout(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Гекс-карта: раскладка, 70% высоты, попадание в сектор")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	host.show_map()
	await tree.process_frame
	var mv: GlobalMapScreen = host.map_view
	var planet: Planet = session.world.planet
	t.check(mv._canvas != null, "канвас карты создан (_canvas)")
	t.check(mv._canvas.draw.is_connected(Callable(mv, "_draw_map")), "отрисовка идёт через _draw_map")

	var vs: Vector2 = mv._view_size()
	var s: float = mv._hex_radius()
	var bb: Rect2 = HexGrid.bounds(planet.hexes(), s)
	var fill: float = bb.size.y / vs.y
	t.check(fill >= 0.70, "карта занимает не менее 70%% высоты окна (%.0f%%)" % (fill * 100.0))
	t.check(bb.size.x <= vs.x, "карта не шире окна")

	var at_ok: bool = true
	var rect_ok: bool = true
	var inside: bool = true
	var off_center_ok: bool = true
	for sec: Sector in planet.sectors:
		var c: Vector2 = mv._sector_center(sec)
		if mv._sector_at(c) != sec.id:
			at_ok = false
		if not mv._sector_rect(sec).has_point(c):
			rect_ok = false
		if c.x < 0.0 or c.y < 0.0 or c.x > vs.x or c.y > vs.y:
			inside = false
		# Клик внутри контура, но не по центру, — тот же сектор.
		if mv._sector_at(c + Vector2(s * 0.45, s * 0.25)) != sec.id:
			off_center_ok = false
	t.check(at_ok, "центр каждого гекса даёт свой сектор (_sector_at)")
	t.check(rect_ok, "центр гекса попадает в его габаритный прямоугольник")
	t.check(inside, "все секторы в пределах окна (карта не обрезана)")
	t.check(off_center_ok, "клик внутри контура гекса (не по центру) — тот же сектор")

	var step_ok: bool = true
	for sec2: Sector in planet.sectors:
		for nb_id: int in sec2.neighbors:
			var d: float = mv._sector_center(sec2).distance_to(mv._sector_center(planet.get_sector(nb_id)))
			if absf(d - sqrt(3.0) * s) > 0.01:
				step_ok = false
	t.check(step_ok, "центры соседних гексов на расстоянии sqrt(3)*s")
	t.equal(mv._sector_at(Vector2(-500.0, -500.0)), -1, "точка мимо карты — сектора нет")

	# Масштаб и сдвиг камеры не ломают попадание.
	var base_r: float = s
	mv._zoom = 1.3
	t.check(mv._hex_radius() > base_r, "масштаб увеличивает гекс")
	var zoom_ok: bool = true
	for sec3: Sector in planet.sectors:
		if mv._sector_at(mv._sector_center(sec3)) != sec3.id:
			zoom_ok = false
	t.check(zoom_ok, "после масштабирования центр гекса даёт свой сектор")
	mv._cam_pan = Vector2(37.0, -21.0)
	mv._clamp_pan()
	var pan_ok: bool = true
	for sec4: Sector in planet.sectors:
		if mv._sector_at(mv._sector_center(sec4)) != sec4.id:
			pan_ok = false
	t.check(pan_ok, "после сдвига камеры (_cam_pan) попадание в гекс сохраняется")
	mv._cam_pan = Vector2.ZERO
	mv._zoom = 1.0

	# Карта рисуется по гексам: цвет гекса детерминирован и не пишет в мир.
	var h0: int = session.state_hash()
	var fill_a: Color = mv._hex_fill(planet.sectors[0], planet.seed_value)
	var fill_b: Color = mv._hex_fill(planet.sectors[0], planet.seed_value)
	t.equal(fill_a, fill_b, "цвет гекса детерминирован по seed")
	for i: int in range(3):
		mv._canvas.queue_redraw()
		await tree.process_frame
	t.equal(session.state_hash(), h0, "отрисовка гексов не меняет state_hash")
	host.queue_free()
	await tree.process_frame
	return t.finish()


## Этап 4: клик выбирает сектор, двойной клик / Enter входят в своё поселение.
static func _test_hex_map_input(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Гекс-карта: клик по сектору, двойной клик и Enter")
	var session: GameSession = _session()
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	tree.root.add_child(host)
	for i: int in range(2):
		await tree.process_frame
	host.show_map()
	await tree.process_frame
	var mv: GlobalMapScreen = host.map_view
	var w: WorldState = session.world
	var planet: Planet = w.planet
	var h0: int = session.state_hash()
	var cap: int = planet.capital_sector_id
	var cap_sec: Sector = planet.get_sector(cap)

	# Другой сектор (не столица) — для обычного клика.
	var other_id: int = -1
	for sec: Sector in planet.sectors:
		if sec.id != cap:
			other_id = sec.id
			break
	t.check(other_id >= 0, "в мире есть второй сектор")

	_click(mv, mv._sector_center(planet.get_sector(other_id)))
	t.equal(mv._selected_sector, other_id, "ЛКМ по гексу выбирает его сектор")
	_click(mv, Vector2(-400.0, -400.0))
	t.equal(mv._selected_sector, other_id, "клик мимо карты не меняет выбранный сектор")
	_click(mv, mv._sector_center(cap_sec) + Vector2(mv._hex_radius() * 0.45, mv._hex_radius() * 0.25))
	t.equal(mv._selected_sector, cap, "клик внутри гекса (не по центру) выбирает тот же сектор")

	# Наведение мыши подсвечивает сектор под курсором.
	var mm: InputEventMouseMotion = InputEventMouseMotion.new()
	mm.position = mv._sector_center(cap_sec)
	mv._on_map_input(mm)
	t.equal(mv._hover_sector, cap, "наведение мыши подсвечивает сектор под курсором")
	mv._hover_sector = -1

	# Двойной клик по своему поселению входит в него.
	mv._last_click_sector = -1
	mv._last_click_time = -100.0
	mv._now = 50.0
	var ccenter: Vector2 = mv._sector_center(cap_sec)
	_click(mv, ccenter)
	t.equal(mv._selected_sector, cap, "первый клик — только выбор сектора")
	t.check(host.is_map_visible(), "один клик не переключает вид")
	_click(mv, ccenter)
	await tree.process_frame
	t.check(not host.is_map_visible(), "двойной клик по своему поселению открывает вид колонии")
	t.equal(host.colony_view.sector_id, cap, "вид колонии показывает выбранный сектор")

	# Enter на своём секторе — то же действие.
	host.show_map()
	await tree.process_frame
	t.check(host.is_map_visible(), "карта снова открыта")
	mv.select_sector(cap)
	mv._unhandled_input(_key_event(KEY_ENTER))
	await tree.process_frame
	t.check(not host.is_map_visible(), "Enter на своём секторе входит в поселение")

	# Enter на секторе без поселения: вид не меняется, показана причина.
	host.show_map()
	await tree.process_frame
	var empty: int = -1
	for sec2: Sector in planet.sectors:
		if w.colony_in_sector(sec2.id) == null:
			empty = sec2.id
			break
	t.check(empty >= 0, "в мире есть сектор без поселения")
	mv.select_sector(empty)
	mv._unhandled_input(_key_event(KEY_ENTER))
	await tree.process_frame
	t.check(host.is_map_visible(), "Enter на пустом секторе не переключает вид")
	t.check(mv.notice_text() != "", "причина отказа показана подсказкой")
	t.equal(session.state_hash(), h0, "клики и вход по Enter не меняют state_hash")
	host.queue_free()
	await tree.process_frame
	return t.finish()
