class_name UiTheme
extends RefCounted
## Минимальная тема меню игры: палитра и фабрика StyleBox.
## Тема строится кодом (без .tres-ресурсов), чтобы весь визуал меню жил в одном месте
## и не требовал ручной правки сцен при каждом изменении цветов.

const BG_TOP: Color = Color("#0a0f1c")
const BG_BOTTOM: Color = Color("#1b2640")
const PANEL: Color = Color("#141b2d")
const PANEL_BORDER: Color = Color("#2e3c5c")
const FIELD: Color = Color("#0c1322")
const ACCENT: Color = Color("#4a9be8")
const ACCENT_DIM: Color = Color("#2b5f93")
const TEXT: Color = Color("#e8eefb")
const TEXT_DIM: Color = Color("#94a3c4")
const WARN: Color = Color("#e8b04a")


static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = 16

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0))

	theme.set_color("font_color", "Button", TEXT)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_focus_color", "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", TEXT_DIM)
	theme.set_stylebox("normal", "Button", box(PANEL, PANEL_BORDER))
	theme.set_stylebox("hover", "Button", box(Color("#1d2a44"), ACCENT))
	theme.set_stylebox("pressed", "Button", box(ACCENT_DIM, ACCENT))
	theme.set_stylebox("disabled", "Button", box(Color("#101625"), Color("#1e273b")))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())

	theme.set_stylebox("panel", "PanelContainer", panel_box())

	theme.set_stylebox("normal", "LineEdit", box(FIELD, PANEL_BORDER))
	theme.set_stylebox("focus", "LineEdit", box(FIELD, ACCENT))
	theme.set_stylebox("read_only", "LineEdit", box(Color("#0a101b"), Color("#1e273b")))
	theme.set_color("font_color", "LineEdit", TEXT)
	theme.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	theme.set_color("caret_color", "LineEdit", ACCENT)
	theme.set_color("selection_color", "LineEdit", ACCENT_DIM)

	theme.set_color("font_color", "CheckBox", TEXT)
	theme.set_color("font_hover_color", "CheckBox", Color.WHITE)
	theme.set_color("font_pressed_color", "CheckBox", TEXT)
	theme.set_color("font_color", "CheckButton", TEXT)
	theme.set_color("font_hover_color", "CheckButton", Color.WHITE)

	return theme


## Прямоугольная кнопка/поле с рамкой и скруглением.
static func box(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func panel_box(border: Color = PANEL_BORDER) -> StyleBoxFlat:
	var sb: StyleBoxFlat = box(PANEL, border, 14)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	return sb


static func button(text: String, min_height: int = 46) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(280, min_height)
	b.focus_mode = Control.FOCUS_ALL
	return b


static func label(text: String, font_size: int = 16, color: Color = TEXT) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l
