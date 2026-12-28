class_name TestPerfStageB
extends RefCounted
## Этап Б: perf-инварианты — оверлеи не перерисовываются в покое, перерисовываются
## по dirty (камера/выделение), а тяжёлые синки 3D идут по таймеру ~9 Гц.

static func run_all(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: dirty-оверлеи и таймеры синка 3D")
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(20261225, data, [])
	var world: WorldState = session.world
	world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	host.settings = GameSettings.new()
	host.settings.hud_reveal_zoom = 18.0
	tree.root.add_child(host)
	for i: int in range(3):
		await tree.process_frame
	host.show_colony()
	var gs: GameScreen = host.colony_view
	# Дать 3D-виду и оверлеям построиться/устояться (таймеры, первый _draw).
	for i: int in range(24):
		await tree.process_frame
	var v3 = gs._view3d
	t.check(v3 != null and gs._world_overlay != null and gs._health_overlay != null, "3D-вид и оверлеи созданы")
	if v3 == null or gs._world_overlay == null or gs._health_overlay == null:
		host.queue_free()
		await tree.process_frame
		return t.finish()
	# 1) В покое (пауза, камера/выделение неподвижны) — 0 перерисовок.
	var w0: int = gs._world_overlay.redraw_requests
	var h0: int = gs._health_overlay.redraw_requests
	for i: int in range(15):
		await tree.process_frame
	t.equal(gs._world_overlay.redraw_requests - w0, 0, "world overlay: в покое 0 перерисовок за 15 кадров")
	t.equal(gs._health_overlay.redraw_requests - h0, 0, "health overlay: в покое 0 перерисовок за 15 кадров")
	# 2) Смена камеры (орбита) → dirty-перерисовка обоих оверлеев.
	v3.orbit_by(0.25, 0.0)
	for i: int in range(4):
		await tree.process_frame
	t.check(gs._world_overlay.redraw_requests > w0, "world overlay: камера изменилась → перерисовка")
	t.check(gs._health_overlay.redraw_requests > h0, "health overlay: камера изменилась → перерисовка")
	# 3) Смена выделения юнита → health overlay перерисовывается.
	for i: int in range(8):
		await tree.process_frame
	var h1: int = gs._health_overlay.redraw_requests
	var uids: Array = world.units_of(1)
	if not uids.is_empty():
		gs.selection.select_units([int((uids[0] as Unit).id)])
		for i: int in range(4):
			await tree.process_frame
		t.check(gs._health_overlay.redraw_requests > h1, "health overlay: смена выделения → перерисовка")
	# 4) Тяжёлые синки 3D идут по накопленному delta, а не каждый кадр.
	t.check(v3._slow_synced_once, "3D: первый синк структур выполнен сразу")
	v3._slow_acc = 0.0
	v3.sync_units(gs, world, gs.sector_id, [], 0.016)
	t.check(v3._slow_acc >= 0.015 and v3._slow_acc < v3.SLOW_SYNC_INTERVAL, "3D: накопление таймера (%0.3f c) — структуры пропущены" % v3._slow_acc)
	v3.sync_units(gs, world, gs.sector_id, [], 0.2)
	t.near(v3._slow_acc, 0.0, 1e-6, "3D: по достижении 0.11 c тяжёлый синк выполнен и таймер сброшен")
	t.check(v3.SLOW_SYNC_INTERVAL >= 0.1 and v3.SLOW_SYNC_INTERVAL <= 0.13, "3D: интервал тяжёлого синка ~9 Гц (0.11 c)")
	# 5) Этап В2: SubViewportContainer растянут на 100% (stretch=true, full rect) —
	# нет серой полосы справа; render scale применяется к внутреннему 3D-буферу.
	t.check(gs._view3d_host.stretch, "3D: SubViewportContainer.stretch=true (полный прямоугольник окна)")
	t.check(gs._view3d_host.mouse_filter == Control.MOUSE_FILTER_IGNORE, "3D: контейнер не перехватывает мышь (оверлеи IGNORE)")
	var rs: float = clampf(float(host.settings.graphics_render_scale), 0.5, 1.0)
	t.near(v3.scaling_3d_scale, rs, 1e-6, "3D: render scale применяется к scaling_3d_scale")
	t.equal(v3.size, Vector2i(gs._view3d_host.size), "3D: SubViewport = размер контейнера (100% области, без полосы)")
	host.queue_free()
	await tree.process_frame
	return t.finish()
