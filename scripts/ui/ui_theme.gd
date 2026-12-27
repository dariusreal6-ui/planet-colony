class_name UiTheme
extends RefCounted
## Тема «Planet Colony» — тёмное феодальное фэнтези без магии и sci-fi:
## почти чёрный уголь/кованое дерево, латунь и античное золото, пергамент,
## багрянец и мох. Весь визуал меню/HUD строится кодом в одном месте.
##
## Палитра и API сохранены: C_*/константы UiTheme и функции (build, box, panel_box,
## button, label, ui_font, display_font) работают как раньше; HUD получает новые цвета
## автоматически. Шрифты: заголовки — serif (Palatino/Book Antiqua/Georgia, при наличии
## Cinzel), основной текст меню — Constantia/Georgia, плотные данные HUD — Segoe UI.

# --- Базовые поверхности (уголь, кованое дерево, камень).
const BG_TOP: Color = Color("#0c0a08")
const BG_BOTTOM: Color = Color("#1a1410")
const PANEL: Color = Color(0.075, 0.063, 0.047, 0.92)
const PANEL_SOLID: Color = Color("#14110d")
const PANEL_DEEP: Color = Color("#100d0a")
const CARD: Color = Color("#1a1510")
const FIELD: Color = Color("#0b0907")
const INK: Color = Color("#1a130c")
const INK_DEEP: Color = Color("#0a0806")

# --- Металл, огонь, ткани.
const ACCENT: Color = Color("#c8a35a")
const ACCENT_HOT: Color = Color("#e3c37a")
const ACCENT_DIM: Color = Color("#9a7a3f")
const GOLD: Color = Color("#c8a35a")
const GOLD_HOT: Color = Color("#e3c37a")
const GOLD_DIM: Color = Color("#9a7a3f")
const BRONZE: Color = Color("#8a6a3a")
const BRASS: Color = Color("#b08a48")
const IRON: Color = Color("#2a2520")
const STEEL: Color = Color("#9aa3a5")
const WOOD: Color = Color("#3a2a1c")
const WOOD_DARK: Color = Color("#1b1510")
const WOOD_HOT: Color = Color("#4a3320")

# --- Текст.
const TEXT: Color = Color("#e8dcc4")
const TEXT_HOT: Color = Color("#f6ecd6")
const TEXT_DIM: Color = Color("#b6a98d")
const TEXT_MUTED: Color = Color("#7d735f")
const PARCHMENT: Color = Color("#d8c7a2")
const IVORY: Color = Color("#f2e8d5")

# --- Акценты: багрянец/кровь, мох, янтарь.
const BLOOD: Color = Color("#8f2f25")
const BLOOD_HOT: Color = Color("#b8432f")
const BLOOD_DARK: Color = Color("#5c221c")
const CRIMSON: Color = Color("#8f2f25")
const MOSS: Color = Color("#5e6b3f")
const MOSS_HOT: Color = Color("#8a9a5c")
const MOSS_DARK: Color = Color("#39422a")
const WARN: Color = Color("#d99a4e")
const AMBER: Color = Color("#d99a4e")
const EMBER: Color = Color("#e0a050")

# --- Рамки (латунь/железо).
const PANEL_BORDER: Color = Color(0.784, 0.639, 0.353, 0.34)
const PANEL_BORDER_HOT: Color = Color("#c8a35a")
const BORDER_IRON: Color = Color(0.29, 0.24, 0.18, 0.9)
const BORDER_DIM: Color = Color(0.784, 0.639, 0.353, 0.14)
const BORDER_SOFT: Color = Color(0.784, 0.639, 0.353, 0.22)

# --- Шрифты-файлы (остаются для совместимости; тема использует системные serif).
const FONT_BODY_PATH: String = "res://assets/fonts/Manrope.ttf"
const FONT_DISPLAY_PATH: String = "res://assets/fonts/Unbounded.ttf"

static var _display_font: Font = null
static var _display_font_spaced: Font = null
static var _ui_fonts: Dictionary = {}
static var _serif_fonts: Dictionary = {}
static var _menu_theme: Theme = null
static var _grain: Texture2D = null
static var _check_icons: Dictionary = {}


## Плотный читаемый гуманистический системный шрифт для HUD (Segoe UI / Inter / ...).
## Вес 600; сглаживание grayscale, лёгкий хинтинг. Кэшируется по весу.
static func ui_font(weight: int = 600) -> Font:
	var key: int = clampi(weight, 100, 900)
	if _ui_fonts.has(key):
		return _ui_fonts[key] as Font
	var sf: SystemFont = SystemFont.new()
	sf.font_names = PackedStringArray(["Segoe UI", "Inter", "Noto Sans", "Candara", "Arial", "DejaVu Sans"])
	sf.font_weight = key
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	sf.hinting = TextServer.HINTING_LIGHT
	sf.allow_system_fallback = true
	_ui_fonts[key] = sf
	return sf


## Читаемый serif для текста меню и заголовков (Constantia/Georgia/Palatino + кириллица).
## weight — насыщенность 100..900; italic — курсив (для подписей/эпиграфов).
static func serif_font(weight: int = 500, italic: bool = false) -> Font:
	var key: int = clampi(weight, 100, 900) + (10000 if italic else 0)
	if _serif_fonts.has(key):
		return _serif_fonts[key] as Font
	var sf: SystemFont = SystemFont.new()
	sf.font_names = PackedStringArray(["Palatino Linotype", "Book Antiqua", "Georgia", "Constantia", "Cambria", "Goudy Old Style", "Times New Roman", "DejaVu Serif"])
	sf.font_weight = clampi(weight, 100, 900)
	sf.font_italic = italic
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	sf.hinting = TextServer.HINTING_LIGHT
	sf.allow_system_fallback = true
	_serif_fonts[key] = sf
	return sf


## Шрифт заголовков: выразительный serif (Palatino/Book Antiqua/Georgia; Cinzel, если стоит).
static func display_font() -> Font:
	if _display_font == null:
		var sf: SystemFont = SystemFont.new()
		sf.font_names = PackedStringArray(["Cinzel", "Palatino Linotype", "Book Antiqua", "Georgia", "Constantia", "Cambria", "Times New Roman", "DejaVu Serif"])
		sf.font_weight = 700
		sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		sf.hinting = TextServer.HINTING_LIGHT
		sf.allow_system_fallback = true
		_display_font = sf
	return _display_font


## Разреженный заголовочный serif для крупных титулов (капитель/летопись).
static func display_font_spaced() -> Font:
	if _display_font_spaced == null:
		var fv: FontVariation = FontVariation.new()
		fv.base_font = display_font()
		fv.spacing_glyph = 2
		_display_font_spaced = fv
	return _display_font_spaced


static func _font(path: String) -> Font:
	if not FileAccess.file_exists(path):
		return null
	var res: Resource = load(path)
	return res as Font


# ---------------------------------------------------------------- Тема

## Глобальная тёмно-фэнтезийная тема (для _screen_root.main.gd, т.е. меню и HUD).
static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 15
	theme.default_font = ui_font(600)
	_apply_metal_theme(theme)
	return theme


## Тема экранов меню: та же палитра, но основной шрифт — читаемый serif.
## Вешается на корень каждого экрана меню (наследуется всеми дочерними узлами).
static func menu_theme() -> Theme:
	if _menu_theme != null:
		return _menu_theme
	var theme: Theme = Theme.new()
	theme.default_font_size = 15
	theme.default_font = serif_font(500)
	_apply_metal_theme(theme)
	_menu_theme = theme
	return theme


static func apply_menu_theme(root_control: Control) -> void:
	if root_control != null:
		root_control.theme = menu_theme()


static func _apply_metal_theme(theme: Theme) -> void:
	# --- Label.
	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))
	theme.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.85))
	theme.set_constant("line_spacing", "Label", 3)

	# --- Button: тёмное дерево/железо, латунная окантовка, hover — тёплый янтарь/уголь,
	#     pressed — багрянец с золотом.
	theme.set_color("font_color", "Button", IVORY)
	theme.set_color("font_hover_color", "Button", Color("#fbf1da"))
	theme.set_color("font_pressed_color", "Button", Color("#fff4da"))
	theme.set_color("font_hover_pressed_color", "Button", Color("#fff4da"))
	theme.set_color("font_focus_color", "Button", IVORY)
	theme.set_color("font_disabled_color", "Button", Color("#7d735f"))
	theme.set_stylebox("normal", "Button", wood_box(Color(0.086, 0.067, 0.05, 0.94), BORDER_SOFT, 7, 14, 8))
	theme.set_stylebox("hover", "Button", wood_box(Color("#2c2117"), ACCENT, 7, 14, 8))
	theme.set_stylebox("pressed", "Button", wood_box(Color("#4d1f19"), ACCENT_HOT, 7, 14, 8))
	theme.set_stylebox("hover_pressed", "Button", wood_box(Color("#5f251d"), ACCENT_HOT, 7, 14, 8))
	theme.set_stylebox("focus", "Button", focus_box())
	theme.set_stylebox("disabled", "Button", wood_box(Color(0.055, 0.045, 0.035, 0.72), Color(0.784, 0.639, 0.353, 0.09), 7, 14, 8))

	# --- Панели.
	theme.set_stylebox("panel", "PanelContainer", panel_box())
	theme.set_stylebox("panel", "Panel", panel_box())
	theme.set_stylebox("panel", "PopupPanel", popup_panel_box())

	# --- Поля ввода: тёмный камень, золотая подсветка фокуса.
	theme.set_stylebox("normal", "LineEdit", field_box(BORDER_SOFT))
	theme.set_stylebox("focus", "LineEdit", field_box(ACCENT, true))
	theme.set_stylebox("read_only", "LineEdit", field_box(Color(0.784, 0.639, 0.353, 0.10)))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_selected_color", "LineEdit", Color("#1a130c"))
	theme.set_color("font_placeholder_color", "LineEdit", Color("#8c816c"))
	theme.set_color("caret_color", "LineEdit", ACCENT_HOT)
	theme.set_color("selection_color", "LineEdit", Color(0.74, 0.58, 0.31, 0.85))

	# --- Чекбоксы / переключатели.
	for cls: String in ["CheckBox", "CheckButton"]:
		theme.set_color("font_color", cls, TEXT)
		theme.set_color("font_hover_color", cls, TEXT_HOT)
		theme.set_color("font_pressed_color", cls, TEXT_HOT)
		theme.set_color("font_hover_pressed_color", cls, TEXT_HOT)
		theme.set_color("font_focus_color", cls, TEXT_HOT)
		theme.set_color("font_disabled_color", cls, Color("#7d735f"))
		theme.set_stylebox("normal", cls, flat_pad(0, 2))
		theme.set_stylebox("hover", cls, flat_pad(0, 2))
		theme.set_stylebox("pressed", cls, flat_pad(0, 2))
		theme.set_stylebox("hover_pressed", cls, flat_pad(0, 2))
		theme.set_stylebox("focus", cls, focus_box())
		theme.set_stylebox("disabled", cls, flat_pad(0, 2))
		theme.set_constant("h_separation", cls, 8)
		for icon_name: String in ["checked", "unchecked", "checked_disabled", "unchecked_disabled", "radio_checked", "radio_unchecked", "radio_checked_disabled", "radio_unchecked_disabled"]:
			var ic: Texture2D = check_icon(icon_name.begins_with("checked") or icon_name.begins_with("radio_checked"), icon_name.ends_with("_disabled") or icon_name.contains("disabled"))
			if ic != null:
				theme.set_icon(icon_name, cls, ic)

	# --- OptionButton: как тёмная деревянная кнопка выбора.
	theme.set_color("font_color", "OptionButton", IVORY)
	theme.set_color("font_hover_color", "OptionButton", Color("#fbf1da"))
	theme.set_color("font_pressed_color", "OptionButton", Color("#fbf1da"))
	theme.set_color("font_focus_color", "OptionButton", IVORY)
	theme.set_color("font_disabled_color", "OptionButton", Color("#7d735f"))
	theme.set_stylebox("normal", "OptionButton", wood_box(Color(0.086, 0.067, 0.05, 0.94), BORDER_SOFT, 6, 12, 7))
	theme.set_stylebox("hover", "OptionButton", wood_box(Color("#2c2117"), ACCENT, 6, 12, 7))
	theme.set_stylebox("pressed", "OptionButton", wood_box(Color("#4d1f19"), ACCENT_HOT, 6, 12, 7))
	theme.set_stylebox("focus", "OptionButton", focus_box())
	theme.set_stylebox("disabled", "OptionButton", wood_box(Color(0.055, 0.045, 0.035, 0.72), Color(0.784, 0.639, 0.353, 0.09), 6, 12, 7))
	theme.set_constant("arrow_margin", "OptionButton", 10)

	# --- PopupMenu (выпадающие списки).
	theme.set_stylebox("panel", "PopupMenu", popup_panel_box())
	theme.set_stylebox("hover", "PopupMenu", flat_box(Color("#2e2318"), ACCENT, 4))
	theme.set_stylebox("separator", "PopupMenu", sep_box(Color(0.784, 0.639, 0.353, 0.22)))
	theme.set_color("font_color", "PopupMenu", TEXT)
	theme.set_color("font_hover_color", "PopupMenu", Color("#fbf1da"))
	theme.set_color("font_disabled_color", "PopupMenu", Color("#7d735f"))
	theme.set_constant("v_separation", "PopupMenu", 7)
	theme.set_constant("h_separation", "PopupMenu", 8)

	# --- SpinBox: стрелки-латунь, поле из LineEdit.
	theme.set_color("font_color", "SpinBox", TEXT)
	theme.set_stylebox("up_background", "SpinBox", flat_box(Color(0.086, 0.067, 0.05, 85.0 / 255.0), BORDER_SOFT, 3))
	theme.set_stylebox("down_background", "SpinBox", flat_box(Color(0.086, 0.067, 0.05, 85.0 / 255.0), BORDER_SOFT, 3))
	theme.set_icon("updown", "SpinBox", spin_arrows_icon())

	# --- HSlider: латунная дорожка и золотой бегунок.
	theme.set_stylebox("slider", "HSlider", track_box())
	theme.set_stylebox("grabber_area", "HSlider", fill_track_box(ACCENT_DIM))
	theme.set_stylebox("grabber_area_highlight", "HSlider", fill_track_box(ACCENT))
	var grabber: Texture2D = round_icon(16, ACCENT, Color("#1a130c"), 2)
	var grabber_hot: Texture2D = round_icon(16, ACCENT_HOT, Color("#1a130c"), 2)
	if grabber != null:
		theme.set_icon("grabber", "HSlider", grabber)
		theme.set_icon("grabber_highlight", "HSlider", grabber_hot)
		theme.set_icon("grabber_disabled", "HSlider", round_icon(16, Color("#6b6252"), Color("#1a130c"), 2))

	# --- Полосы прокрутки: тёмный жёлоб, латунный ползунок.
	for cls2: String in ["VScrollBar", "HScrollBar"]:
		theme.set_stylebox("scroll", cls2, scroll_track_box())
		theme.set_stylebox("grabber", cls2, scroll_grabber_box(Color(0.66, 0.52, 0.28, 0.72)))
		theme.set_stylebox("grabber_highlight", cls2, scroll_grabber_box(ACCENT))
		theme.set_stylebox("grabber_pressed", cls2, scroll_grabber_box(ACCENT_HOT))

	# --- ProgressBar.
	theme.set_stylebox("background", "ProgressBar", track_box(10))
	theme.set_stylebox("fill", "ProgressBar", fill_track_box(ACCENT))
	theme.set_color("font_color", "ProgressBar", TEXT)

	# --- Разделители.
	theme.set_stylebox("separator", "HSeparator", sep_box(Color(0.784, 0.639, 0.353, 0.26)))
	theme.set_stylebox("separator", "VSeparator", sep_box(Color(0.784, 0.639, 0.353, 0.26)))

	# --- Тултипы: тёмный пергамент-камень с золотой рамкой.
	theme.set_stylebox("panel", "TooltipPanel", TooltipPanel_box())
	theme.set_color("font_color", "TooltipLabel", TEXT)
	theme.set_font_size("font_size", "TooltipLabel", 13)
	theme.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0.5))

	# --- ScrollContainer без фона.
	theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())


static func TooltipPanel_box() -> StyleBoxFlat:
	var sb: StyleBoxFlat = box(Color("#17120d"), ACCENT_DIM, 6)
	sb.set_border_width_all(1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	return sb


static func popup_panel_box() -> StyleBoxFlat:
	var sb: StyleBoxFlat = box(Color("#17120d"), ACCENT_DIM, 7)
	sb.set_border_width_all(1)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 5)
	return sb


# ---------------------------------------------------------------- StyleBox-хелперы

## Прямоугольная кнопка/поле с рамкой и скруглением (совместимый API).
static func box(bg: Color, border: Color, radius: int = 10) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 13
	sb.content_margin_right = 13
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb


## Кованая рамка: тёмное дерево/железо, латунная кромка, мягкая тень.
static func wood_box(bg: Color, border: Color, radius: int = 7, pad_x: int = 14, pad_y: int = 8, left_seam: bool = false) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	if left_seam:
		sb.border_width_left = 3
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 5
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0, 0, 0, 0.38)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	sb.anti_aliasing = true
	return sb


static func field_box(border: Color, focused: bool = false) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#0b0907") if not focused else Color("#100c08")
	sb.border_color = border if not focused else ACCENT_HOT
	sb.set_border_width_all(2 if focused else 1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 11
	sb.content_margin_right = 11
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	sb.shadow_color = Color(0, 0, 0, 0.30)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 1)
	if focused:
		sb.shadow_color = Color(0.784, 0.639, 0.353, 0.22)
		sb.shadow_size = 5
		sb.shadow_offset = Vector2(0, 0)
	return sb


static func focus_box() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(0.886, 0.765, 0.478, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.expand_margin_left = 2.0
	sb.expand_margin_right = 2.0
	sb.expand_margin_top = 2.0
	sb.expand_margin_bottom = 2.0
	sb.draw_center = false
	sb.anti_aliasing = true
	return sb


static func flat_box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 4) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1 if border.a > 0.0 else 0)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


static func flat_pad(pad_x: int, pad_y: int) -> StyleBoxEmpty:
	var sb: StyleBoxEmpty = StyleBoxEmpty.new()
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func track_box(height: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color("#0b0907")
	sb.border_color = Color(0.784, 0.639, 0.353, 0.28)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_top = height * 0.5
	sb.content_margin_bottom = height * 0.5
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	return sb


static func fill_track_box(color: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(4)
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	return sb


static func scroll_track_box() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.24)
	sb.border_color = Color(0.784, 0.639, 0.353, 0.12)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


static func scroll_grabber_box(color: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb


static func sep_box(color: Color) -> StyleBoxLine:
	var sb: StyleBoxLine = StyleBoxLine.new()
	sb.color = color
	sb.thickness = 1
	sb.vertical = false
	return sb


## Классическая панель с рамкой (совместимый API).
static func panel_box(border: Color = PANEL_BORDER) -> StyleBoxFlat:
	var sb: StyleBoxFlat = box(PANEL, border, 9)
	sb.border_width_top = 1
	sb.border_width_bottom = 2
	sb.border_color = border
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.shadow_color = Color(0, 0, 0, 0.46)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 5)
	sb.anti_aliasing = true
	return sb


## «Кованый щит» — панель для крупных экранов: тёмный камень, двойная латунная кромка.
static func shield_box(accent: bool = false, pad_x: int = 18, pad_y: int = 14) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.045, 0.034, 0.95)
	sb.border_color = ACCENT if accent else Color(0.72, 0.58, 0.32, 0.52)
	sb.set_border_width_all(1)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 1
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(6)
	sb.corner_detail = 6
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 6)
	sb.anti_aliasing = true
	return sb


# ---------------------------------------------------------------- Иконки (кодом)

## Текстура «зерна» (лёгкий шум камня/бумаги) для фона; кэшируется.
static func grain_texture() -> Texture2D:
	if _grain != null:
		return _grain
	var px: int = 128
	var img: Image = Image.create(px, px, false, Image.FORMAT_RGBA8)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 0xC0FFEE
	for y: int in range(px):
		for x: int in range(px):
			var v: float = rng.randf()
			var a: float = 0.0
			if v > 0.86:
				a = (v - 0.86) / 0.14 * 0.16
				img.set_pixel(x, y, Color(0.93, 0.86, 0.72, a))
			elif v < 0.22:
				a = (0.22 - v) / 0.22 * 0.22
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, a))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	_grain = ImageTexture.create_from_image(img)
	return _grain


## Золотой ромб-«печать» (буллет меню, маркер выбранного). Кэшируется.
static func diamond_icon(px: int = 12, fill: Color = ACCENT) -> Texture2D:
	var key: String = "diamond_%d_%s" % [px, fill.to_html()]
	if _check_icons.has(key):
		return _check_icons[key] as Texture2D
	var img: Image = Image.create(px, px, false, Image.FORMAT_RGBA8)
	var c: float = (float(px) - 1.0) * 0.5
	var r: float = float(px) * 0.5 - 0.5
	for y: int in range(px):
		for x: int in range(px):
			var d: float = absf(float(x) - c) + absf(float(y) - c)
			var a: float = clampf(r - d + 0.5, 0.0, 1.0)
			if a > 0.0:
				var inner: float = clampf((r * 0.45) - d + 0.5, 0.0, 1.0)
				var col: Color = fill.lerp(Color(1.0, 0.94, 0.78), inner * 0.55)
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_check_icons[key] = tex
	return tex


static func _dot_paint(img: Image, cx: float, cy: float, radius: float, color: Color) -> void:
	var r0: int = int(floor(cx - radius))
	var r1: int = int(ceil(cx + radius))
	var c0: int = int(floor(cy - radius))
	var c1: int = int(ceil(cy + radius))
	for yy: int in range(maxi(0, c0), mini(img.get_height(), c1 + 1)):
		for xx: int in range(maxi(0, r0), mini(img.get_width(), r1 + 1)):
			var d: float = Vector2(float(xx) + 0.5 - cx, float(yy) + 0.5 - cy).length()
			var a: float = clampf(radius + 0.5 - d, 0.0, 1.0)
			if a > 0.0:
				var old: Color = img.get_pixel(xx, yy)
				var na: float = color.a * a
				var out_a: float = na + old.a * (1.0 - na)
				if out_a > 0.0:
					var rgb: Color = (Color(color.r, color.g, color.b) * na + Color(old.r, old.g, old.b) * old.a * (1.0 - na)) / out_a
					img.set_pixel(xx, yy, Color(rgb.r, rgb.g, rgb.b, out_a))


static func _line_paint(img: Image, a: Vector2, b: Vector2, radius: float, color: Color) -> void:
	var steps: int = maxi(1, int(ceil(a.distance_to(b) / 0.6)))
	for i: int in range(steps + 1):
		var p: Vector2 = a.lerp(b, float(i) / float(steps))
		_dot_paint(img, p.x, p.y, radius, color)


## Круглая латунная иконка (бегунок слайдера).
static func round_icon(px: int, fill: Color, border: Color, border_w: int = 2) -> Texture2D:
	var key: String = "round_%d_%s_%s_%d" % [px, fill.to_html(), border.to_html(), border_w]
	if _check_icons.has(key):
		return _check_icons[key] as Texture2D
	var img: Image = Image.create(px, px, false, Image.FORMAT_RGBA8)
	var c: float = (float(px) - 1.0) * 0.5
	var outer: float = float(px) * 0.5 - 0.5
	for y: int in range(px):
		for x: int in range(px):
			var d: float = Vector2(float(x) - c, float(y) - c).length()
			var a: float = clampf(outer + 0.5 - d, 0.0, 1.0)
			if a > 0.0:
				var col: Color = border if d > outer - float(border_w) else fill
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_check_icons[key] = tex
	return tex


## Чекбокс в стиле гравированной латуни: тёмный квадрат и золотая галочка.
static func check_icon(checked: bool, disabled: bool = false) -> Texture2D:
	var key: String = "check_%s_%s" % [str(checked), str(disabled)]
	if _check_icons.has(key):
		return _check_icons[key] as Texture2D
	var px: int = 20
	var img: Image = Image.create(px, px, false, Image.FORMAT_RGBA8)
	var k: float = 0.38 if disabled else 1.0
	var border: Color = Color(0.73, 0.60, 0.35, 0.78 * k)
	var fill: Color = Color(0.07, 0.055, 0.04, 0.96 * maxf(k, 0.6))
	# Внешняя рамка и тёмная заливка.
	for y: int in range(2, px - 2):
		for x: int in range(2, px - 2):
			img.set_pixel(x, y, fill)
	for i: int in range(2, px - 2):
		img.set_pixel(i, 2, border)
		img.set_pixel(i, px - 3, border)
		img.set_pixel(2, i, border)
		img.set_pixel(px - 3, i, border)
	# Уголки-заклёпки.
	for p: Vector2 in [Vector2(3, 3), Vector2(px - 4, 3), Vector2(3, px - 4), Vector2(px - 4, px - 4)]:
		img.set_pixel(int(p.x), int(p.y), Color(0.85, 0.72, 0.42, 0.85 * k))
	if checked:
		var gold: Color = Color(0.88, 0.73, 0.42, k)
		_line_paint(img, Vector2(5.2, 10.2), Vector2(8.6, 13.6), 1.5, gold)
		_line_paint(img, Vector2(8.6, 13.6), Vector2(14.8, 6.2), 1.5, gold)
		_line_paint(img, Vector2(5.4, 9.8), Vector2(8.6, 13.0), 0.7, Color(1.0, 0.93, 0.75, 0.7 * k))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_check_icons[key] = tex
	return tex


## Латунные стрелки SpinBox (вверх/вниз), рисуются кодом.
static func spin_arrows_icon() -> Texture2D:
	if _check_icons.has("spin_arrows"):
		return _check_icons["spin_arrows"] as Texture2D
	var w: int = 14
	var h: int = 22
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var gold: Color = Color(0.82, 0.69, 0.42, 0.95)
	var dim: Color = Color(0.55, 0.45, 0.27, 0.95)
	# Верхний треугольник.
	for y: int in range(3, 10):
		var half: int = y - 2
		for x: int in range(w / 2 - half, w / 2 + half + 1):
			if x >= 0 and x < w:
				img.set_pixel(x, y, gold)
	# Нижний треугольник.
	for y: int in range(12, 19):
		var half2: int = 18 - y
		for x: int in range(w / 2 - half2, w / 2 + half2 + 1):
			if x >= 0 and x < w:
				img.set_pixel(x, y, dim)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_check_icons["spin_arrows"] = tex
	return tex


## Дискретная текстура-«пылинка/искра» для фонов (тёплые пылинки без неона).
static func mote_texture() -> Texture2D:
	return round_icon(8, Color(0.90, 0.76, 0.5, 0.9), Color(0.9, 0.76, 0.5, 0.0), 0)


# ---------------------------------------------------------------- Виджеты

static func button(text: String, min_height: int = 46) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(240, min_height)
	b.focus_mode = Control.FOCUS_ALL
	return b


## Обычная подпись темы. Крупные (>=18) — выразительный serif, мелкие — плотный
## читаемый шрифт (в меню он подменяется на serif темой экрана).
static func label(text: String, font_size: int = 16, color: Color = TEXT) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	if font_size >= 18:
		l.add_theme_font_override("font", serif_font(700))
	return l


## Крупный заголовок-летопись: serif с лёгкой разрядкой и тенью.
static func heading(text: String, font_size: int = 28, color: Color = TEXT, spaced: bool = true) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", display_font_spaced() if spaced else display_font())
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.72))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_constant_override("shadow_outline_size", 1)
	return l


## Подпись-эпиграф: курсивный serif приглушённого золота/пергамента.
static func tagline(text: String, font_size: int = 14, color: Color = Color("#d9c79b")) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", serif_font(500, true))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.72))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l


## Мелкий заголовок секции: капитель золотом.
static func section(text: String, color: Color = ACCENT) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", serif_font(700))
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("line_spacing", 0)
	return l


## Тонкая золотая линейка с ромбом посередине (для деления секций).
static func divider(width: int = 0, color: Color = Color(0.784, 0.639, 0.353, 0.38)) -> Control:
	var d: OrnamentDivider = OrnamentDivider.new()
	d.line_color = color
	if width > 0:
		d.custom_minimum_size = Vector2(width, 14)
	return d


## Гербовая эмблема колонии (щит с башней и звездой) — рисуется кодом.
static func crest(px: float = 120.0) -> Control:
	var c: Crest = Crest.new()
	c.custom_minimum_size = Vector2(px, px * 1.12)
	return c


## Фоновая подложка экрана: угольный градиент, зерно камня, виньетка и золотая
## рамка с угловыми кронштейнами. variant: "screen" | "menu" | "loading" | "overlay".
static func backdrop(variant: String = "screen") -> Control:
	var b: Backdrop = Backdrop.new()
	b.variant = variant
	b.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## Добавляет подложку первым ребёнком (под существующее содержимое).
static func add_backdrop(parent: Control, variant: String = "screen") -> Control:
	var b: Control = backdrop(variant)
	parent.add_child(b)
	parent.move_child(b, 0)
	return b


## Анимированная латунная полоса загрузки (бегущий блик, без «неона»).
static func loading_bar(width: float = 520.0, height: float = 14.0) -> Control:
	var b: LoadingBar = LoadingBar.new()
	b.custom_minimum_size = Vector2(width, height)
	return b


## Декоративная рамка-накладка на панель (внутренняя латунная линия и заклёпки).
static func add_panel_frame(panel: Control) -> Control:
	var f: PanelChrome = PanelChrome.new()
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(f)
	return f


# ================================================================ Внутренние классы

## Полоса загрузки: тёмный жёлоб, латунная кромка, бегущий тёплый блик и ромбы-наконечники.
class LoadingBar extends Control:
	var _phase: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_process(true)

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_phase = fmod(_phase + delta * 0.55, 1.0)
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 20.0 or h < 4.0:
			return
		var mid: float = h * 0.5
		var half: float = h * 0.5 - 1.0
		# Тёмный жёлоб с латунной рамкой и ромбами на концах.
		var track: Rect2 = Rect2(8.0, mid - half, w - 16.0, half * 2.0)
		draw_rect(track, Color("#0b0907"))
		draw_rect(track, Color(0.784, 0.639, 0.353, 0.62), false, 1.0)
		draw_rect(Rect2(track.position + Vector2(2.0, 2.0), Vector2(track.size.x - 4.0, 2.0)), Color(1.0, 0.92, 0.76, 0.08))
		for sx: float in [4.0, w - 4.0]:
			draw_colored_polygon(PackedVector2Array([Vector2(sx, mid - 5.0), Vector2(sx + 4.0, mid), Vector2(sx, mid + 5.0), Vector2(sx - 4.0, mid)]), UiTheme.ACCENT)
		# Бегущий тёплый блик внутри жёлоба.
		var inner_x: float = track.position.x + 3.0
		var inner_w: float = track.size.x - 6.0
		var seg_w: float = inner_w * 0.30
		var cx: float = inner_x + _phase * (inner_w + seg_w) - seg_w * 0.5
		var segs: int = 14
		for i: int in range(segs):
			var t: float = float(i) / float(segs - 1)
			var x: float = cx + seg_w * t
			if x < inner_x or x > inner_x + inner_w:
				continue
			var a: float = sin(t * PI)
			var glow: Color = Color(0.90, 0.73, 0.42, 0.22 + 0.55 * a)
			draw_rect(Rect2(x, mid - half + 2.0, seg_w / float(segs) + 1.0, half * 2.0 - 4.0), glow)
			draw_rect(Rect2(x, mid - half + 2.0, seg_w / float(segs) + 1.0, 2.0), Color(1.0, 0.94, 0.78, 0.18 + 0.55 * a))
		# Мерцающие заклёпки по краям жёлоба.
		for i2: int in range(9):
			var px: float = track.position.x + track.size.x * (float(i2) + 0.5) / 9.0
			draw_circle(Vector2(px, mid), 1.1, Color(0.784, 0.639, 0.353, 0.35))


## Горизонтальная линейка с ромбом и «заклёпками» по краям.
class OrnamentDivider extends Control:
	var line_color: Color = Color(0.784, 0.639, 0.353, 0.38)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if custom_minimum_size.y <= 0.0:
			custom_minimum_size = Vector2(0, 14)

	func _draw() -> void:
		var w: float = size.x
		var y: float = floor(size.y * 0.5) + 0.5
		if w <= 8.0:
			return
		var cx: float = w * 0.5
		var half: float = 6.0
		var a: Color = UiTheme.ACCENT
		# Линии с затуханием к краям.
		var segs: int = 10
		for i: int in range(segs):
			var t0: float = float(i) / float(segs)
			var t1: float = float(i + 1) / float(segs)
			var alpha: float = line_color.a * (1.0 - t0 * 0.85)
			var lc: Color = Color(line_color.r, line_color.g, line_color.b, alpha)
			draw_line(Vector2(lerp(half + 10.0, cx - half - 8.0, t0), y), Vector2(lerp(half + 10.0, cx - half - 8.0, t1), y), lc, 1.0, true)
			draw_line(Vector2(lerp(cx + half + 8.0, w - half - 10.0, t0), y), Vector2(lerp(cx + half + 8.0, w - half - 10.0, t1), y), lc, 1.0, true)
		# Центральный ромб.
		var r: float = 4.2
		var pts: PackedVector2Array = PackedVector2Array([Vector2(cx, y - r), Vector2(cx + r, y), Vector2(cx, y + r), Vector2(cx - r, y)])
		draw_colored_polygon(pts, Color(a.r, a.g, a.b, 0.95))
		var pts2: PackedVector2Array = PackedVector2Array([Vector2(cx, y - r * 1.9), Vector2(cx + r * 1.9, y), Vector2(cx, y + r * 1.9), Vector2(cx - r * 1.9, y)])
		draw_polyline(PackedVector2Array([pts2[0], pts2[1], pts2[2], pts2[3], pts2[0]]), Color(a.r, a.g, a.b, 0.55), 1.0, true)
		# Маленькие ромбы-заклёпки по краям.
		for sx: float in [half + 4.0, w - half - 4.0]:
			draw_circle(Vector2(sx, y), 1.6, Color(a.r, a.g, a.b, 0.75))


## Гербовая эмблема: щит, башня-твердыня, звезда и ветви.
class Crest extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var s: float = minf(w, h / 1.12)
		if s <= 4.0:
			return
		var cx: float = w * 0.5
		var top: float = (h - s * 1.12) * 0.5 + s * 0.04
		var gold: Color = UiTheme.ACCENT
		var gold_hot: Color = UiTheme.ACCENT_HOT
		var dark: Color = Color("#1c1410")
		var crimson: Color = Color("#4a1c17")
		# --- Щит: заострённый книзу.
		var sw: float = s * 0.72
		var sx0: float = cx - sw * 0.5
		var sx1: float = cx + sw * 0.5
		var sy0: float = top + s * 0.07
		var sy1: float = top + s * 0.60
		var tip_y: float = top + s * 1.04
		var shield: PackedVector2Array = PackedVector2Array()
		shield.append(Vector2(sx0 + s * 0.05, sy0 - s * 0.05))
		shield.append(Vector2(cx, sy0 - s * 0.075))
		shield.append(Vector2(sx1 - s * 0.05, sy0 - s * 0.05))
		shield.append(Vector2(sx1, sy0 + s * 0.03))
		shield.append(Vector2(sx1, sy1))
		# Нижняя дуга к острию.
		for i: int in range(1, 9):
			var t: float = float(i) / 8.0
			var x: float = lerp(sx1, cx, t)
			var y: float = sy1 + (tip_y - sy1) * (1.0 - pow(1.0 - t, 1.7))
			shield.append(Vector2(x, y))
		for i: int in range(1, 9):
			var t2: float = float(i) / 8.0
			var x2: float = lerp(cx, sx0, t2)
			var y2: float = tip_y + (sy1 - tip_y) * pow(t2, 1.7)
			shield.append(Vector2(x2, y2))
		shield.append(Vector2(sx0, sy1))
		shield.append(Vector2(sx0, sy0 + s * 0.03))
		# Тень щита.
		var shadow: PackedVector2Array = PackedVector2Array()
		for p: Vector2 in shield:
			shadow.append(p + Vector2(0.0, s * 0.035))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.5))
		# Заливка щита (тёмный багрянец) и двойная золотая окантовка.
		draw_colored_polygon(shield, dark)
		var inset: PackedVector2Array = PackedVector2Array()
		for p: Vector2 in shield:
			inset.append(Vector2(cx + (p.x - cx) * 0.9, p.y))
		draw_colored_polygon(inset, Color("#241713"))
		shield.append(shield[0])
		draw_polyline(shield, gold, maxf(1.6, s * 0.018), true)
		# Внутренняя тонкая линия.
		var inner: PackedVector2Array = PackedVector2Array()
		for p: Vector2 in shield:
			var dy: float = (p.y - (top + s * 0.52)) * 0.075
			inner.append(Vector2(cx + (p.x - cx) * 0.86, p.y + dy))
		draw_polyline(inner, Color(gold.r, gold.g, gold.b, 0.42), 1.0, true)
		# --- Внутреннее поле: тёмный багрянец с вертикальным оттенком.
		var field: PackedVector2Array = PackedVector2Array()
		for p: Vector2 in inner:
			field.append(p)
		field.resize(field.size() - 1)
		draw_colored_polygon(field, Color("#3a1714"))
		# --- Звезда-путеводитель над башней.
		var star_c: Vector2 = Vector2(cx, top + s * 0.27)
		var star: PackedVector2Array = PackedVector2Array()
		for i: int in range(8):
			var ang: float = -PI * 0.5 + float(i) * PI * 0.25
			var rr: float = s * (0.072 if i % 2 == 0 else 0.028)
			star.append(star_c + Vector2(cos(ang), sin(ang)) * rr)
		draw_colored_polygon(star, gold_hot)
		draw_arc(star_c, s * 0.105, 0.0, TAU, 24, Color(gold.r, gold.g, gold.b, 0.32), 1.0, true)
		# --- Башня-твердыня.
		var tower_w: float = s * 0.25
		var tx: float = cx - tower_w * 0.5
		var base_y: float = top + s * 0.74
		var top_y: float = top + s * 0.42
		var body: Rect2 = Rect2(tx, top_y, tower_w, base_y - top_y)
		# Тень.
		draw_rect(Rect2(body.position + Vector2(s * 0.018, s * 0.02), body.size), Color(0, 0, 0, 0.45))
		draw_rect(body, Color("#cdbb94"))
		# Кладка: горизонтальные швы.
		for i: int in range(1, 6):
			var yy: float = lerp(top_y + 2.0, base_y - 1.0, float(i) / 6.0)
			draw_line(Vector2(tx + 1.0, yy), Vector2(tx + tower_w - 1.0, yy), Color(0.25, 0.2, 0.14, 0.22), 1.0, true)
		# Зубцы.
		var mw: float = tower_w * 0.2
		for i: int in range(3):
			var mx: float = tx + float(i) * (tower_w - mw) * 0.5
			draw_rect(Rect2(mx, top_y - s * 0.075, mw, s * 0.08), Color("#d8c7a2"))
			draw_rect(Rect2(mx, top_y - s * 0.075, mw, s * 0.08), Color("#5e4a2c"), false, 1.0)
		draw_rect(body, Color("#5e4a2c"), false, 1.3)
		# Ворота: тёмная арка с золотым ободом.
		var gate_w: float = tower_w * 0.42
		var gate_h: float = s * 0.17
		var gate_r: Rect2 = Rect2(cx - gate_w * 0.5, base_y - gate_h, gate_w, gate_h)
		draw_rect(gate_r, Color("#1a130c"))
		draw_arc(Vector2(cx, base_y - gate_h), gate_w * 0.5, PI, TAU, 12, Color("#1a130c"), gate_w, true)
		draw_arc(Vector2(cx, base_y - gate_h), gate_w * 0.5, PI, TAU, 12, Color(gold.r, gold.g, gold.b, 0.55), 1.0, true)
		# Окна-бойницы.
		for wy: float in [top_y + s * 0.09, top_y + s * 0.20]:
			draw_rect(Rect2(cx - 1.5, wy, 3.0, s * 0.045), Color("#2a1c12"))
		# --- Ветви-лайрел у основания (приглушённый мох с золотом).
		for side: float in [-1.0, 1.0]:
			var pts: PackedVector2Array = PackedVector2Array()
			for i: int in range(11):
				var t3: float = float(i) / 10.0
				var bx: float = cx + side * (s * (0.15 + 0.28 * t3))
				var by: float = top + s * (0.86 + 0.10 * t3 - 0.10 * t3 * t3)
				pts.append(Vector2(bx, by))
			draw_polyline(pts, Color(0.5, 0.56, 0.35, 0.9), 2.0, true)
			for i: int in range(2, 10, 2):
				var p: Vector2 = pts[i]
				var dir: float = side
				draw_line(p, p + Vector2(dir * s * 0.045, -s * 0.055), Color(0.58, 0.64, 0.4, 0.85), 1.8, true)
				draw_line(p, p + Vector2(dir * s * 0.03, -s * 0.02 + s * 0.045), Color(0.58, 0.64, 0.4, 0.7), 1.4, true)
		# Маленькая корона-геральдика над щитом (три зубца).
		# (звезда уже служит знаком)


## Внутренняя гравированная рамка для панелей: тонкая линия + угловые заклёпки.
class PanelChrome extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		# Контрол занимает content-rect панели; рисуем кованую рамку у внешних краёв
		# (в полях панели, не поверх текста), учитывая content margins родителя.
		var ml: float = 0.0
		var mr: float = 0.0
		var mt: float = 0.0
		var mb: float = 0.0
		var par: Node = get_parent()
		if par is PanelContainer:
			var sb: StyleBox = (par as PanelContainer).get_theme_stylebox("panel")
			if sb != null:
				ml = sb.content_margin_left
				mr = sb.content_margin_right
				mt = sb.content_margin_top
				mb = sb.content_margin_bottom
		var w: float = size.x + ml + mr
		var h: float = size.y + mt + mb
		if w < 50.0 or h < 36.0:
			return
		var ox: float = -ml
		var oy: float = -mt
		var g: Color = UiTheme.ACCENT
		# Внутренняя тонкая линия (5 px от внешнего края панели).
		var inset: float = 5.5
		draw_rect(Rect2(ox + inset, oy + inset, w - inset * 2.0, h - inset * 2.0), Color(g.r, g.g, g.b, 0.17), false, 1.0)
		# Угловые кронштейны-заклёпки в полях панели.
		var arm: float = 11.0
		var c_alpha: float = 0.62
		var pad: float = 3.6
		for corner: Vector2 in [Vector2(ox, oy), Vector2(ox + w, oy), Vector2(ox, oy + h), Vector2(ox + w, oy + h)]:
			var sx: float = 1.0 if corner.x == ox else -1.0
			var sy: float = 1.0 if corner.y == oy else -1.0
			var p: Vector2 = corner + Vector2(sx * pad, sy * pad)
			draw_line(p, p + Vector2(sx * arm, 0.0), Color(g.r, g.g, g.b, c_alpha), 1.4, true)
			draw_line(p, p + Vector2(0.0, sy * arm), Color(g.r, g.g, g.b, c_alpha), 1.4, true)
			draw_circle(p, 1.6, Color(g.r, g.g, g.b, 0.85))
		# Маленькие ромбы-накладки на серединах сторон (если панель достаточно большая).
		if w > 240.0 and h > 120.0:
			for m: Vector2 in [Vector2(ox + w * 0.5, oy + pad), Vector2(ox + w * 0.5, oy + h - pad)]:
				var r: float = 2.6
				draw_colored_polygon(PackedVector2Array([m + Vector2(0, -r), m + Vector2(r, 0), m + Vector2(0, r), m + Vector2(-r, 0)]), Color(g.r, g.g, g.b, 0.7))


## Полноэкранная подложка: угольный градиент, зерно, виньетка, золотая рамка.
class Backdrop extends Control:
	var variant: String = "screen"

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 8.0 or h < 8.0:
			return
		var top: Color = UiTheme.BG_TOP
		var bottom: Color = UiTheme.BG_BOTTOM
		if variant == "menu":
			# Слева — плотная тьма под щитом-меню, справа фон просвечивает.
			var strips: int = 36
			for i: int in range(strips):
				var t: float = float(i) / float(strips - 1)
				var a: float = 0.0
				if t < 0.42:
					a = lerpf(0.93, 0.88, t / 0.42)
				elif t < 0.72:
					a = lerpf(0.88, 0.46, (t - 0.42) / 0.30)
				else:
					a = lerpf(0.46, 0.10, (t - 0.72) / 0.28)
				draw_rect(Rect2(w * t, 0.0, w / float(strips) + 1.0, h), Color(top.r, top.g, top.b, a))
			# Верхняя и нижняя вуали для читаемости титула/подвала.
			for i: int in range(12):
				var t2: float = float(i) / 12.0
				draw_rect(Rect2(0.0, 0.0, w, h * 0.16 / 12.0 + 1.0), Color(0.02, 0.015, 0.01, 0.40 * (1.0 - t2)))
				draw_rect(Rect2(0.0, h - h * 0.16 / 12.0 * float(i + 1) - 1.0, w, h * 0.16 / 12.0 + 1.0), Color(0.02, 0.015, 0.01, 0.52 * t2))
		elif variant == "loading":
			for i: int in range(32):
				var t3: float = float(i) / 31.0
				var lc: Color = top.lerp(bottom, t3).lerp(Color("#261a12"), 0.25)
				draw_rect(Rect2(0.0, h * t3, w, h / 31.0 + 1.0), Color(lc.r, lc.g, lc.b, 0.88))
		elif variant == "overlay":
			for i: int in range(20):
				var t4: float = float(i) / 19.0
				draw_rect(Rect2(0.0, h * t4, w, h / 19.0 + 1.0), Color(0.024, 0.02, 0.016, 0.80))
		else:
			# "screen": тёмный камень; фон меню слегка просвечивает по краям.
			for i: int in range(24):
				var t5: float = float(i) / 23.0
				var c: Color = top.lerp(bottom, t5)
				draw_rect(Rect2(0.0, h * t5, w, h / 23.0 + 1.0), Color(c.r, c.g, c.b, 0.87))
		# Виньетка по краям: несколько затухающих полос.
		var vig: int = 8
		var vh: float = minf(w, h) * 0.09
		for i: int in range(vig):
			var t6: float = float(i) / float(vig)
			var a2: float = 0.20 * (1.0 - t6) * (1.0 - t6)
			var band: float = vh / float(vig)
			draw_rect(Rect2(0.0, vh * t6, w, band + 1.0), Color(0, 0, 0, a2))
			draw_rect(Rect2(0.0, h - vh * t6 - band - 1.0, w, band + 1.0), Color(0, 0, 0, a2))
			draw_rect(Rect2(vh * t6, 0.0, band + 1.0, h), Color(0, 0, 0, a2))
			draw_rect(Rect2(w - vh * t6 - band - 1.0, 0.0, band + 1.0, h), Color(0, 0, 0, a2))
		# Зерно.
		var grain: Texture2D = UiTheme.grain_texture()
		if grain != null:
			draw_texture_rect(grain, Rect2(0.0, 0.0, w, h), true, Color(1, 1, 1, 0.55))
		# Тёплое пятно света в верхней трети (свеча/очаг, без неона).
		if variant != "menu":
			for i: int in range(10):
				var t7: float = float(i) / 10.0
				draw_circle(Vector2(w * 0.5, h * 0.30), lerpf(520.0, 60.0, t7) * (minf(w, h) / 720.0), Color(0.56, 0.39, 0.20, 0.012))
		_draw_frame(w, h)

	func _draw_frame(w: float, h: float) -> void:
		var g: Color = UiTheme.ACCENT
		var inset: float = 13.0
		draw_rect(Rect2(inset, inset, w - inset * 2.0, h - inset * 2.0), Color(g.r, g.g, g.b, 0.20), false, 1.0)
		draw_rect(Rect2(inset + 4.0, inset + 4.0, w - (inset + 4.0) * 2.0, h - (inset + 4.0) * 2.0), Color(g.r, g.g, g.b, 0.09), false, 1.0)
		# Угловые кронштейны с ромбами.
		var arm: float = 34.0
		var c: Color = Color(g.r, g.g, g.b, 0.70)
		for corner: Vector2 in [Vector2(inset, inset), Vector2(w - inset, inset), Vector2(inset, h - inset), Vector2(w - inset, h - inset)]:
			var sx: float = 1.0 if corner.x < w * 0.5 else -1.0
			var sy: float = 1.0 if corner.y < h * 0.5 else -1.0
			var p: Vector2 = corner
			# Двойной кронштейн.
			draw_line(p + Vector2(sx * 8.0, 0.0), p + Vector2(sx * (arm + 8.0), 0.0), c, 1.6, true)
			draw_line(p + Vector2(0.0, sy * 8.0), p + Vector2(0.0, sy * (arm + 8.0)), c, 1.6, true)
			draw_line(p + Vector2(sx * 14.0, sy * 5.0), p + Vector2(sx * (arm - 6.0), sy * 5.0), Color(g.r, g.g, g.b, 0.28), 1.0, true)
			draw_line(p + Vector2(sx * 5.0, sy * 14.0), p + Vector2(sx * 5.0, sy * (arm - 6.0)), Color(g.r, g.g, g.b, 0.28), 1.0, true)
			# Ромб на углу.
			var dc: Vector2 = p + Vector2(sx * 6.0, sy * 6.0)
			var r: float = 5.0
			var dp: PackedVector2Array = PackedVector2Array([dc + Vector2(0, -r), dc + Vector2(r, 0), dc + Vector2(0, r), dc + Vector2(-r, 0)])
			draw_colored_polygon(dp, Color(g.r, g.g, g.b, 0.9))
			draw_polyline(PackedVector2Array([dc + Vector2(0, -r * 1.9), dc + Vector2(r * 1.9, 0), dc + Vector2(0, r * 1.9), dc + Vector2(-r * 1.9, 0), dc + Vector2(0, -r * 1.9)]), Color(g.r, g.g, g.b, 0.38), 1.0, true)
		# Верхний и нижний центральные медальоны.
		for cy: float in [inset, h - inset]:
			var m: Vector2 = Vector2(w * 0.5, cy)
			var r2: float = 4.5
			draw_colored_polygon(PackedVector2Array([m + Vector2(0, -r2), m + Vector2(r2, 0), m + Vector2(0, r2), m + Vector2(-r2, 0)]), Color(g.r, g.g, g.b, 0.85))
			draw_line(m + Vector2(-90.0, 0.0), m + Vector2(-14.0, 0.0), Color(g.r, g.g, g.b, 0.32), 1.0, true)
			draw_line(m + Vector2(14.0, 0.0), m + Vector2(90.0, 0.0), Color(g.r, g.g, g.b, 0.32), 1.0, true)
