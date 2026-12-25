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
	host.show_map()
	for i: int in range(10):
		await process_frame
	var img2: Image = root.get_texture().get_image()
	img2.save_png("res://docs/screenshots/global_map.png")
	print("SHOT_OK %dx%d" % [img.get_width(), img.get_height()])
	quit(0)
