class_name MainMenuScreen
extends Control
## Главное меню v16: Новая игра, Загрузить игру, Синхронизация, Настройки, Кооператив, Выход.
## Только отображает кнопки и сообщает наружу сигналами; логика переходов — в main.gd.
## Фон и логотип — от lighting-artist (MenuBackground / assets/menu/logo.png), не меняются.
## Оформление — тёмное феодальное фэнтези: кованый гербовый щит, латунь, пергамент,
## багрянец; слева — плотная тьма под меню, справа фон планеты остаётся виден.
## Совместимость: скрытая кнопка «Одиночная игра» + сигнал single_player_pressed для старых тестов.

signal single_player_pressed
signal new_game_pressed
signal load_pressed
signal sync_pressed
signal coop_pressed
signal settings_pressed
signal quit_pressed

const LOGO_PATH: String = "res://assets/menu/logo.png"
const LOGO_HEIGHT: float = 176.0
const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.apply_menu_theme(self)
	# Тёмная подложка: слева — уголь под щитом, справа фон поселения просвечивает.
	UiTheme.add_backdrop(self, "menu")

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 50)
	margin.add_theme_constant_override("margin_right", 50)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var root_col: VBoxContainer = VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 5)
	margin.add_child(root_col)

	# --- Логотип (спрайт lighting-artist) + подзаголовок-эпиграф.
	if not _add_logo(root_col):
		var title: Label = UiTheme.heading("PLANET COLONY", 54, UiTheme.IVORY)
		root_col.add_child(title)
		var sub0: Label = UiTheme.tagline("Хроники колонии · На границе миров", 16, Color("#dcc99c"))
		root_col.add_child(sub0)

	var subtitle: Label = UiTheme.tagline("Летопись выживания на краю известного мира", 14, Color("#e2d3b0"))
	subtitle.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.82))
	subtitle.add_theme_constant_override("shadow_offset_x", 1)
	subtitle.add_theme_constant_override("shadow_offset_y", 2)
	root_col.add_child(subtitle)

	# --- Гербовый щит с пунктами меню.
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(408, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", HudFx.shield_style(true, 16, 11, 18))
	UiTheme.add_panel_frame(panel)
	root_col.add_child(panel)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	panel.add_child(col)

	# Шапка щита: гербовая эмблема + девиз.
	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	var crest: Control = UiTheme.crest(34.0)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(crest)
	var hcol: VBoxContainer = VBoxContainer.new()
	hcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hcol.add_theme_constant_override("separation", -1)
	head.add_child(hcol)
	var htitle: Label = UiTheme.heading("ХРОНИКИ КОЛОНИИ", 15, UiTheme.ACCENT_HOT)
	htitle.add_theme_constant_override("line_spacing", 0)
	hcol.add_child(htitle)
	var hsub: Label = UiTheme.tagline("На границе миров", 12, Color("#cdbb94"))
	hsub.add_theme_constant_override("line_spacing", 0)
	hcol.add_child(hsub)
	col.add_child(UiTheme.divider(0, Color(0.784, 0.639, 0.353, 0.34)))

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
	var version: Label = UiTheme.label("версия " + str(ProjectSettings.get_setting("application/config/version", "0.0.0")), 12, Color("#c9b68f"))
	version.add_theme_font_override("font", UiTheme.serif_font(500))
	version.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	version.add_theme_constant_override("shadow_offset_x", 1)
	version.add_theme_constant_override("shadow_offset_y", 1)
	foot.add_child(version)
	var fsp: Control = Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)
	var hint: Label = UiTheme.label("↑/↓ — выбор · Enter — открыть · мышь — клик", 12, Color("#bfae8b"))
	hint.add_theme_font_override("font", UiTheme.serif_font(500))
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	foot.add_child(hint)

	# --- Эпиграф на фоне справа (не перекрывает меню и фон).
	var quote: Label = UiTheme.tagline("«Колония держится не стенами, а людьми»", 15, Color("#e6d6b0"))
	quote.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	quote.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	quote.anchor_left = 1.0
	quote.anchor_right = 1.0
	quote.anchor_top = 1.0
	quote.anchor_bottom = 1.0
	quote.offset_left = -540.0
	quote.offset_right = -56.0
	quote.offset_top = -88.0
	quote.offset_bottom = -44.0
	quote.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quote.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.88))
	quote.add_theme_constant_override("shadow_offset_x", 1)
	quote.add_theme_constant_override("shadow_offset_y", 2)
	add_child(quote)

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
	# Высокий логотип ограничиваем по высоте, широкий — по ширине (не вылезает за экран).
	var max_w: float = 640.0
	var k: float = minf(LOGO_HEIGHT / maxf(1.0, src.y), max_w / maxf(1.0, src.x))
	var w: float = src.x * k
	var h: float = src.y * k
	rect.custom_minimum_size = Vector2(ceil(w), ceil(h))
	rect.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	parent.add_child(rect)
	return true


func _menu_button(text: String, tip: String = "", accent: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(372, 44 if not accent else 48)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.icon = UiTheme.diamond_icon(12 if not accent else 14, UiTheme.ACCENT_HOT if accent else UiTheme.ACCENT_DIM)
	b.add_theme_constant_override("icon_max_width", 12 if not accent else 14)
	b.add_theme_constant_override("h_separation", 12)
	HudFx.heraldic_button(b, accent, 16 if not accent else 17)
	HudFx.wire_button(b)
	return b
