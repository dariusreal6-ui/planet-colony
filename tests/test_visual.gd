class_name TestVisual
extends RefCounted
## Тесты фазы «визуал и виды карты»:
## — отрисовка кадра не пишет в WorldState (state_hash до и после совпадает);
## — кэш текстур 32×32 с 3 вариациями детерминирован;
## — переключение видов (GlobalMapScreen <-> ColonyView) без перезагрузки,
##   камера и модель выделения сохраняются;
## — меню ПКМ строится только из query_actions.


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = await _test_tile_cache() and ok
	ok = await _test_visual_reads_only(tree) and ok
	ok = await _test_view_switching(tree) and ok
	ok = await _test_menu_from_query_actions(tree) and ok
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
	t.check(host.colony_view._draw_grid != null, "отрисовка идёт через _draw_grid")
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
