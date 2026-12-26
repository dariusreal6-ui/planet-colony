class_name UiTheme
extends RefCounted
## Тема «Planet Colony» в стиле веб-прототипа docs/planet3d: тёмные чипы-панели
## с тонкой тёплой рамкой, золотой акцент, тёмный текст на золоте.
## Шрифты: Manrope (основной текст) и Unbounded (акценты, бейджи клавиш), OFL.
## Тема строится кодом — весь визуал меню/HUD живёт в одном месте.

const BG_TOP: Color = Color("#0d1a26")
const BG_BOTTOM: Color = Color("#152a3c")
const PANEL: Color = Color(0.031, 0.067, 0.102, 0.78)
const PANEL_SOLID: Color = Color("#0c1926")
const PANEL_BORDER: Color = Color(0.914, 0.875, 0.776, 0.16)
const PANEL_BORDER_HOT: Color = Color(0.914, 0.875, 0.776, 0.4)
const FIELD: Color = Color("#08111a")
const ACCENT: Color = Color("#ffd98a")
const ACCENT_DIM: Color = Color("#d9a43c")
const TEXT: Color = Color("#e9dfc6")
const TEXT_DIM: Color = Color("#b9ad8f")
const WARN: Color = Color("#e8b04a")
const INK: Color = Color("#101d29")

const FONT_BODY_PATH: String = "res://assets/fonts/Manrope.ttf"
const FONT_DISPLAY_PATH: String = "res://assets/fonts/Unbounded.ttf"

static var _display_font: Font = null
static var _ui_fonts: Dictionary = {}


## Плотный читаемый системный шрифт для HUD (Segoe UI / Inter / Noto Sans / Arial).
## Вес 600 (semibold) даёт более чёткие штрихи, чем прежний тонкий Manrope;
## сглаживание — grayscale + субпиксельное позиционирование, лёгкий хинтинг.
## Кэшируется по весу; API UiTheme не меняется.
static func ui_font(weight: int = 600) -> Font:
	var key: int = clampi(weight, 100, 900)
	if _ui_fonts.has(key):
		return _ui_fonts[key] as Font
	var sf: SystemFont = SystemFont.new()
	sf.font_names = PackedStringArray(["Segoe UI", "Inter", "Noto Sans", "Arial", "DejaVu Sans"])
	sf.font_weight = key
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	sf.hinting = TextServer.HINTING_LIGHT
	sf.allow_system_fallback = true
	_ui_fonts[key] = sf
	return sf


static func _font(path: String) -> Font:
	if not FileAccess.file_exists(path):
		return null
	var res: Resource = load(path)
	return res as Font


## Акцентный шрифт (Unbounded); null — файл не импортирован, вызывающий берёт fallback.
static func display_font() -> Font:
	if _display_font == null:
		_display_font = _font(FONT_DISPLAY_PATH)
	return _display_font


static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 15
	# HUD-типографика: плотный системный semibold вместо тонкого Manrope.
	var body: Font = ui_font(600)
	if body != null:
		theme.default_font = body

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", TEXT)
	theme.set_color("font_pressed_color", "Button", INK)
	theme.set_color("font_focus_color", "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_stylebox("normal", "Button", box(PANEL, PANEL_BORDER))
	theme.set_stylebox("hover", "Button", box(Color("#12202c"), PANEL_BORDER_HOT))
	theme.set_stylebox("pressed", "Button", box(ACCENT, ACCENT))
	theme.set_stylebox("focus", "Button", box(PANEL, ACCENT))
	theme.set_stylebox("disabled", "Button", box(Color("#0a1119"), Color(0.914, 0.875, 0.776, 0.08)))

	theme.set_stylebox("panel", "PanelContainer", panel_box())

	theme.set_stylebox("normal", "LineEdit", box(FIELD, PANEL_BORDER))
	theme.set_stylebox("focus", "LineEdit", box(FIELD, ACCENT))
	theme.set_stylebox("read_only", "LineEdit", box(Color("#0a1119"), Color(0.914, 0.875, 0.776, 0.08)))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	theme.set_color("caret_color", "LineEdit", ACCENT)
	theme.set_color("selection_color", "LineEdit", ACCENT_DIM)

	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_hover_color", "CheckBox", TEXT)
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	theme.set_color("font_color", "CheckButton", TEXT)
	theme.set_color("font_hover_color", "CheckButton", TEXT)

	return theme


## Прямоугольная кнопка/поле с рамкой и скруглением.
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


static func panel_box(border: Color = PANEL_BORDER) -> StyleBoxFlat:
	var sb: StyleBoxFlat = box(PANEL, border, 12)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


static func button(text: String, min_height: int = 46) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(240, min_height)
	b.focus_mode = Control.FOCUS_ALL
	return b


static func label(text: String, font_size: int = 16, color: Color = TEXT) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	# Крупные заголовки — жирнее, чтобы не выглядели разреженными.
	if font_size >= 18:
		l.add_theme_font_override("font", ui_font(700))
	return l
