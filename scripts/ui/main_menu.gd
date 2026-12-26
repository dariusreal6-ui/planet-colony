class_name MainMenuScreen
extends Control
## Главное меню: одиночная игра, кооператив, настройки, выход.
## Только отображает кнопки и сообщает наружу (сигналы), что выбрал игрок.
## Никакой логики мира здесь нет — решения принимает корневой скрипт main.gd.
## Визуал: три спрайта — фон-планета и полоса гексов (MenuBackground),
## логотип (assets/menu/logo.png) по центру сверху.

signal single_player_pressed
signal coop_pressed
signal settings_pressed
signal quit_pressed

const LOGO_PATH: String = "res://assets/menu/logo.png"
## Высота логотипа в пикселях: подобранa под окно 1280x720, как на референсе.
const LOGO_HEIGHT: float = 300.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)

	# --- Логотип (спрайт) ---
	if not _add_logo(box):
		# Запасной вариант, если картинки нет в проекте.
		var title: Label = UiTheme.label("PLANET COLONY", 64, UiTheme.TEXT)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(title)

	var subtitle: Label = UiTheme.label("Кооперативная RTS о колониях на одной планете", 16, UiTheme.TEXT_DIM)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 18)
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
	single_btn.grab_focus()

	var version: Label = UiTheme.label("версия " + str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 14, UiTheme.TEXT_DIM)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(version)

	var hint: Label = UiTheme.label("Поселение — настоящее 3D: стрелки ←/→ — поворот камеры, колесо — масштаб", 13, UiTheme.TEXT_DIM)
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 16)
	add_child(hint)


## Логотип из assets/menu/logo.png по центру сверху. false — картинки нет.
func _add_logo(parent: Control) -> bool:
	if not ResourceLoader.exists(LOGO_PATH):
		return false
	var res: Resource = load(LOGO_PATH)
	if not (res is Texture2D):
		return false
	var tex: Texture2D = res as Texture2D
	var rect: TextureRect = TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var src: Vector2 = tex.get_size()
	var k: float = LOGO_HEIGHT / maxf(1.0, src.y)
	var w: float = src.x * k
	rect.custom_minimum_size = Vector2(ceil(w), LOGO_HEIGHT)
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(rect)
	return true


func _menu_button(text: String) -> Button:
	var b: Button = UiTheme.button(text, 40)
	b.custom_minimum_size = Vector2(300, 40)
	b.add_theme_font_size_override("font_size", 16)
	return b
