extends Node
## Автозагрузка кастомного курсора (project.godot → [autoload] GameCursorBoot):
## курсор создаётся в CanvasLayer 128 сразу при старте приложения, поэтому он
## одинаковый и в главном меню/карточке колониста, и в поселении/на карте, а не
## только после первого входа в 3D-вид. В headless (тесты) ничего не создаёт.
## ColonyView3D._ensure_cursor_and_input() находит готовый слой и не дублирует его.

const GameCursorScript = preload("res://scripts/ui/game_cursor.gd")


func _ready() -> void:
	# Autoload добавляется, пока root ещё «busy» — установку слоя откладываем.
	call_deferred("_install")


func _install() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	var root_node: Window = tree.root
	if root_node.get_node_or_null("GameCursorLayer") != null:
		return
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "GameCursorLayer"
	layer.layer = 128
	root_node.add_child(layer)
	var cursor: Control = GameCursorScript.new()
	cursor.name = "GameCursor"
	layer.add_child(cursor)
