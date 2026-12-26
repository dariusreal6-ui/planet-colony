extends SceneTree
## Снятие скриншотов видов игры (одна попытка): xvfb-run -a godot --path . --script res://tools/screenshot.gd
## Сохраняет PNG в docs/screenshots/: colony_view.png и global_map.png.

func _initialize() -> void:
	_shot.call_deferred()


func _shot() -> void:
	var data: GameData = GameData.get_instance()
	var session: GameSession = GameSession.new(20261225, data, [])
	session.world.clock.set_paused(true)
	var host: ViewHost = ViewHost.new()
	host.setup(session, "human")
	root.add_child(host)
	for i: int in range(6):
		await process_frame
	host.show_colony()
	for i: int in range(10):
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png("res://docs/screenshots/colony_view.png")
	var sc3d: GameScreen = _find_game_screen(host)
	if sc3d != null and sc3d.has_method("_toggle_3d"):
		sc3d._toggle_3d()
		for i: int in range(14):
			await process_frame
		var img3: Image = root.get_texture().get_image()
		img3.save_png("res://docs/screenshots/colony_view_3d.png")
		sc3d._toggle_3d()
		for i: int in range(6):
			await process_frame
	host.show_map()
	for i: int in range(10):
		await process_frame
	var img2: Image = root.get_texture().get_image()
	img2.save_png("res://docs/screenshots/global_map.png")
	print("SHOT_OK %dx%d" % [img.get_width(), img.get_height()])
	quit(0)

func _find_game_screen(n: Node) -> GameScreen:
	if n is GameScreen:
		return n as GameScreen
	for c: Node in n.get_children():
		var r: GameScreen = _find_game_screen(c)
		if r != null:
			return r
	return null
