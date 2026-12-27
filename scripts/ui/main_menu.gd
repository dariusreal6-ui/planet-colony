class_name MainMenuScreen
extends Control
## Главное меню v14: Новая игра, Загрузить игру, Настройки, Синхронизация, Кооператив, Выход.
## Только отображает кнопки и сообщает наружу сигналами; логика переходов — в main.gd.
## Фон и логотип — от lighting-artist (MenuBackground / assets/menu/logo.png), не меняются.
## Слева — тёмная стеклянная панель меню, читаемая на светлом и тёмном фоне.
## Совместимость: скрытая кнопка «Одиночная игра» + сигнал single_player_pressed для старых тестов.

signal single_player_pressed
signal new_game_pressed
signal load_pressed
signal sync_pressed
signal coop_pressed
signal settings_pressed
signal quit_pressed

const LOGO_PATH: String = "res://assets/menu/logo.png"
const LOGO_HEIGHT: float = 198.0
const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 54)
	margin.add_theme_constant_override("margin_right", 54)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var root_col: VBoxContainer = VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 8)
	margin.add_child(root_col)

	# --- Логотип (спрайт lighting-artist) + подзаголовок.
	if not _add_logo(root_col):
		var title: Label = UiTheme.label("PLANET COLONY", 64, Color("#f2f7f4"))
		title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
		title.add_theme_constant_override("shadow_offset_x", 2)
		title.add_theme_constant_override("shadow_offset_y", 3)
		root_col.add_child(title)

	var subtitle: Label = UiTheme.label("Стройте колонию · исследуйте планету · выживайте вместе", 15, Color("#dcece6"))
	subtitle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	subtitle.add_theme_constant_override("shadow_offset_x", 1)
	subtitle.add_theme_constant_override("shadow_offset_y", 2)
	root_col.add_child(subtitle)

	var spacer_top: Control = Control.new()
	spacer_top.custom_minimum_size = Vector2(0, 10)
	root_col.add_child(spacer_top)

	# --- Стеклянная панель с пунктами меню.
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(392, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.025, 0.055, 0.072, 0.86), Color(0.545, 0.863, 0.796, 0.24), 16, 12, 11, 16))
	root_col.add_child(panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	panel.add_child(col)

	var new_btn: Button = _menu_button("Новая игра", "Начать новую колонию: мастер мира и выбор колонистов", true)
	new_btn.pressed.connect(func() -> void: new_game_pressed.emit())
	col.add_child(new_btn)

	var load_btn: Button = _menu_button("Загрузить игру", "Сохранения: продолжить существующую колонию", false)
	load_btn.pressed.connect(func() -> void: load_pressed.emit())
	col.add_child(load_btn)

	var sync_btn: Button = _menu_button("Синхронизация", "Локальная синхронизация сохранений (папка)", false)
	sync_btn.pressed.connect(func() -> void: sync_pressed.emit())
	col.add_child(sync_btn)

	var settings_btn: Button = _menu_button("Настройки", "Графика, звук, управление и HUD", false)
	settings_btn.pressed.connect(func() -> void: settings_pressed.emit())
	col.add_child(settings_btn)

	var coop_btn: Button = _menu_button("Кооператив", "Локальное лобби: хост или подключение", false)
	coop_btn.pressed.connect(func() -> void: coop_pressed.emit())
	col.add_child(coop_btn)

	var quit_btn: Button = _menu_button("Выход", "Закрыть игру", false)
	quit_btn.pressed.connect(func() -> void: quit_pressed.emit())
	col.add_child(quit_btn)
	new_btn.grab_focus()

	var spacer_bottom: Control = Control.new()
	spacer_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_col.add_child(spacer_bottom)

	# --- Подвал: версия слева, подсказка справа.
	var foot: HBoxContainer = HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	root_col.add_child(foot)
	var version: Label = UiTheme.label("версия " + str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 12, Color("#cfe0da"))
	version.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	version.add_theme_constant_override("shadow_offset_x", 1)
	version.add_theme_constant_override("shadow_offset_y", 1)
	foot.add_child(version)
	var fsp: Control = Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)
	var hint: Label = UiTheme.label("↑/↓ — выбор · Enter — открыть · мышь — клик", 12, Color("#cfe0da"))
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	foot.add_child(hint)

	# --- Совместимость со старым test_ui: скрытая кнопка «Одиночная игра» и её сигнал.
	var compat: Button = Button.new()
	compat.text = "Одиночная игра"
	compat.visible = false
	compat.focus_mode = Control.FOCUS_NONE
	compat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	compat.pressed.connect(func() -> void: single_player_pressed.emit())
	add_child(compat)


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
	rect.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(rect)
	return true


func _menu_button(text: String, tip: String = "", accent: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(368, 46 if not accent else 50)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 16 if not accent else 17)
	if accent:
		HudFx.accent_button(b, 17)
	else:
		HudFx.outline_button(b, 16)
		# Полупрозрачное стекло вместо плотной плитки — читаемо на любом фоне.
		for st: String in ["normal", "hover", "pressed", "focus"]:
			var sb: StyleBoxFlat = b.get_theme_stylebox(st).duplicate() as StyleBoxFlat
			if sb != null:
				sb.bg_color = Color(0.06, 0.115, 0.14, 0.82) if st == "normal" else (Color(0.10, 0.19, 0.21, 0.96) if st == "hover" else Color(0.08, 0.16, 0.19, 0.95))
				sb.content_margin_left = 18.0
				sb.content_margin_right = 18.0
				b.add_theme_stylebox_override(st, sb)
	HudFx.wire_button(b)
	return b
