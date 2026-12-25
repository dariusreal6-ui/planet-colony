class_name MainMenuScreen
extends Control
## Главное меню: одиночная игра, кооператив, настройки, выход.
## Только отображает кнопки и сообщает наружу (сигналы), что выбрал игрок.
## Никакой логики мира здесь нет — решения принимает корневой скрипт main.gd.

signal single_player_pressed
signal coop_pressed
signal settings_pressed
signal quit_pressed


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)

	var title: Label = UiTheme.label("PLANET COLONY", 64, UiTheme.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var subtitle: Label = UiTheme.label("Кооперативная RTS о колониях на одной планете", 18, UiTheme.TEXT_DIM)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 28)
	box.add_child(spacer)

	var single_btn: Button = _menu_button("Одиночная игра")
	single_btn.pressed.connect(func() -> void: single_player_pressed.emit())
	box.add_child(single_btn)

	var coop_btn: Button = _menu_button("Кооператив")
	coop_btn.pressed.connect(func() -> void: coop_pressed.emit())
	box.add_child(coop_btn)

	var settings_btn: Button = _menu_button("Настройки")
	settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	box.add_child(settings_btn)

	var quit_btn: Button = _menu_button("Выход")
	quit_btn.pressed.connect(func() -> void: quit_pressed.emit())
	box.add_child(quit_btn)

	var version: Label = UiTheme.label("версия " + str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 14, UiTheme.TEXT_DIM)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	version.position = Vector2(16, -36)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(version)


func _menu_button(text: String) -> Button:
	var b: Button = UiTheme.button(text, 52)
	b.custom_minimum_size = Vector2(340, 52)
	b.add_theme_font_size_override("font_size", 20)
	return b
