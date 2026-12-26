extends SceneTree
## Снятие скриншота главного меню: xvfb-run -a godot --path . --script res://tools/screenshot_menu.gd

func _initialize() -> void:
	_shot.call_deferred()


func _shot() -> void:
	root.theme = UiTheme.build()
	root.add_child(MenuBackground.new())
	root.add_child(MainMenuScreen.new())
	for i: int in range(6):
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png("res://docs/screenshots/main_menu.png")
	print("MENU_OK %dx%d" % [img.get_width(), img.get_height()])
	quit(0)
