extends RefCounted
## Лёгкая анимация и стили элементов HUD/меню (hover / pressed) в тёмно-фэнтезийном
## ключе. Палитра: уголь/дерево, античное золото/латунь, пергамент, багрянец, мох.
## Не меняет UiTheme: только локальные overrides стилей и короткие tween'ы.
## Подключается через preload, чтобы не зависеть от кэша глобальных class_name.
## ВАЖНО: имена констант и сигнатуры функций сохранены (C_MINT и др. — роли прежние,
## значения теперь золото/латунь/багрянец), чтобы HUD перекрасился без правок API.

const HOVER_TINT: Color = Color(1.10, 1.06, 0.98, 1.0)

# --- Совместимые имена ролей (новые значения — тёмное фэнтези).
const C_TEXT: Color = Color("#e8dcc4")
const C_DIM: Color = Color("#b6a98d")
const C_MINT: Color = Color("#c8a35a")       # бывший мятный акцент -> античное золото
const C_MINT_DIM: Color = Color("#9a7a3f")   # приглушённая латунь
const C_BORDER: Color = Color(0.784, 0.639, 0.353, 0.20)
const C_BORDER_HOT: Color = Color(0.784, 0.639, 0.353, 0.58)
const C_PANEL: Color = Color(0.055, 0.043, 0.031, 0.95)
const C_TEAL: Color = Color("#6b4a20")       # тёмная латунь/дерево (основная кнопка)
const C_TEAL_HOT: Color = Color("#8a6428")
const C_GREEN: Color = Color("#8a9a5c")      # мох (успех)
const C_RED: Color = Color("#b8432f")        # кровь (опасность)

# --- Новые токены тёмного фэнтези.
const C_IVORY: Color = Color("#f2e8d5")
const C_GOLD: Color = Color("#c8a35a")
const C_GOLD_HOT: Color = Color("#e3c37a")
const C_GOLD_DIM: Color = Color("#9a7a3f")
const C_BLOOD: Color = Color("#b8432f")
const C_BLOOD_DARK: Color = Color("#5c221c")
const C_CRIMSON: Color = Color("#8f2f25")
const C_MOSS: Color = Color("#8a9a5c")
const C_MOSS_DARK: Color = Color("#5e6b3f")
const C_BRONZE: Color = Color("#8a6a3a")
const C_AMBER: Color = Color("#d99a4e")
const C_STEEL: Color = Color("#9aa3a5")
const C_WOOD: Color = Color("#1b1510")
const C_WOOD_HOT: Color = Color("#2e2318")
const C_DISABLED: Color = Color("#7d735f")

# --- Внутренние оттенки поверхностей (не для API, но доступны).
const _WOOD_NORMAL: Color = Color(0.086, 0.067, 0.05, 0.94)
const _WOOD_HOVER: Color = Color("#2c2117")
const _WOOD_PRESSED: Color = Color("#4d1f19")
const _WOOD_CALM: Color = Color(0.075, 0.059, 0.045, 0.92)
const _WOOD_DISABLED: Color = Color(0.055, 0.045, 0.035, 0.72)
const _BORDER_DISABLED: Color = Color(0.784, 0.639, 0.353, 0.09)
const _CRIMSON_NORMAL: Color = Color("#5f251d")
const _CRIMSON_HOVER: Color = Color("#8f2f25")


## Повесить мягкий hover/press-отклик на любую кнопку (в т.ч. уже оформленную темой).
static func wire_button(button: BaseButton) -> void:
	if button == null or button.has_meta("hud_fx_wired"):
		return
	button.set_meta("hud_fx_wired", true)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.mouse_entered.connect(_on_enter.bind(button))
	button.mouse_exited.connect(_on_exit.bind(button))
	button.button_down.connect(_on_down.bind(button))
	button.button_up.connect(_on_up.bind(button))


static func _on_enter(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled:
		return
	_tween_mod(button, HOVER_TINT, 0.12)


static func _on_exit(button: BaseButton) -> void:
	if not is_instance_valid(button):
		return
	_tween_mod(button, Color.WHITE, 0.16)
	_tween_scale(button, Vector2.ONE, 0.12)


static func _on_down(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.disabled:
		return
	button.pivot_offset = button.size * 0.5
	_tween_scale(button, Vector2(0.955, 0.955), 0.06)


static func _on_up(button: BaseButton) -> void:
	if not is_instance_valid(button):
		return
	_tween_scale(button, Vector2.ONE, 0.12)
	if button.is_hovered() and not button.disabled:
		_tween_mod(button, HOVER_TINT, 0.1)
	else:
		_tween_mod(button, Color.WHITE, 0.14)


## Мягкое подсвечивание панели/карточки при наведении (modulate через tween).
static func wire_panel(control: Control, hover_tint: Color = Color(1.08, 1.06, 1.02, 1.0)) -> void:
	if control == null or control.has_meta("hud_fx_panel_wired"):
		return
	control.set_meta("hud_fx_panel_wired", true)
	control.mouse_entered.connect(_on_panel_enter.bind(control, hover_tint))
	control.mouse_exited.connect(_on_panel_exit.bind(control))


static func _on_panel_enter(control: Control, hover_tint: Color) -> void:
	if not is_instance_valid(control):
		return
	_tween_mod(control, hover_tint, 0.14)


static func _on_panel_exit(control: Control) -> void:
	if not is_instance_valid(control):
		return
	_tween_mod(control, Color.WHITE, 0.18)


static func _tween_mod(control: Control, target: Color, duration: float) -> void:
	var prev: Variant = control.get_meta("hud_fx_mod_tween") if control.has_meta("hud_fx_mod_tween") else null
	if prev is Tween and is_instance_valid(prev) and (prev as Tween).is_valid():
		(prev as Tween).kill()
	var tw: Tween = control.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(control, "modulate", target, duration)
	control.set_meta("hud_fx_mod_tween", tw)
	tw.finished.connect(_clear_tween_meta.bind(control, "hud_fx_mod_tween", tw))


static func _tween_scale(button: Control, target: Vector2, duration: float) -> void:
	var prev: Variant = button.get_meta("hud_fx_scale_tween") if button.has_meta("hud_fx_scale_tween") else null
	if prev is Tween and is_instance_valid(prev) and (prev as Tween).is_valid():
		(prev as Tween).kill()
	var tw: Tween = button.create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "scale", target, duration)
	button.set_meta("hud_fx_scale_tween", tw)
	tw.finished.connect(_clear_tween_meta.bind(button, "hud_fx_scale_tween", tw))


## Убирает ссылку на завершившийся tween из метаданных кнопки.
static func _clear_tween_meta(control: Control, key: String, tw: Tween) -> void:
	if not is_instance_valid(control):
		return
	if control.has_meta(key):
		control.remove_meta(key)


# ---------------------------------------------------------------- Кнопки

## Тёмная «ghost»-кнопка с латунной рамкой (Древо, сброс, закрыть, обычные действия).
static func outline_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(_WOOD_NORMAL, C_BORDER, 6, 12, 6, true)
	var hover: StyleBoxFlat = _btn_box(_WOOD_HOVER, C_GOLD, 6, 12, 6, true)
	var pressed: StyleBoxFlat = _btn_box(_WOOD_PRESSED, C_GOLD_HOT, 6, 12, 6, true)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 12, 6, true))
	button.add_theme_color_override("font_color", C_TEXT)
	button.add_theme_color_override("font_hover_color", Color("#fbf1da"))
	button.add_theme_color_override("font_pressed_color", Color("#fff4da"))
	button.add_theme_color_override("font_focus_color", C_TEXT)
	button.add_theme_color_override("font_hover_pressed_color", Color("#fff4da"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Основная акцентная кнопка: багрянец с золотой окантовкой, hover — тёплый янтарь,
## pressed — золото с тёмным текстом. «Строительство», «Начать игру», «Начать исследование».
static func accent_button(button: Button, font_size: int = 13) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(_CRIMSON_NORMAL, C_GOLD, 6, 14, 7, true)
	var hover: StyleBoxFlat = _btn_box(_CRIMSON_HOVER, C_GOLD_HOT, 6, 14, 7, true)
	var pressed: StyleBoxFlat = _btn_box(C_GOLD, C_GOLD_HOT, 6, 14, 7, true)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 14, 7, true))
	for key: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_IVORY)
	for key2: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key2, Color("#1a130c"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Золотая «печать»: сплошная латунь с тёмной гравировкой — для главного действия,
## когда нужен максимальный контраст на тёмном фоне (например, «Строительство»).
static func gilt_button(button: Button, font_size: int = 13) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color("#b08a48"), Color("#e3c37a"), 6, 14, 7, true)
	var hover: StyleBoxFlat = _btn_box(Color("#c8a35a"), Color("#f5dfa6"), 6, 14, 7, true)
	var pressed: StyleBoxFlat = _btn_box(Color("#5c221c"), C_GOLD_HOT, 6, 14, 7, true)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 14, 7, true))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		var col: Color = C_IVORY if key == "font_pressed_color" or key == "font_hover_pressed_color" else Color("#1a130c")
		button.add_theme_color_override(key, col)
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Опасное действие (удалить/выйти): тёмное железо с багряной кромкой.
static func danger_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color("#2a1714"), Color(0.72, 0.30, 0.24, 0.6), 6, 12, 6, true)
	var hover: StyleBoxFlat = _btn_box(Color("#4a1e19"), C_BLOOD, 6, 12, 6, true)
	var pressed: StyleBoxFlat = _btn_box(Color("#6f2a21"), C_GOLD_HOT, 6, 12, 6, true)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 12, 6, true))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, Color("#f0dcc2"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Плоская «ссылка» для календаря/мелких служебных кнопок HUD.
static func link_button(button: Button, font_size: int = 11) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var empty: StyleBoxEmpty = StyleBoxEmpty.new()
	empty.content_margin_left = 2
	empty.content_margin_right = 2
	empty.content_margin_top = 0
	empty.content_margin_bottom = 0
	for key: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(key, empty)
	button.add_theme_color_override("font_color", C_DIM)
	button.add_theme_color_override("font_hover_color", C_GOLD_HOT)
	button.add_theme_color_override("font_pressed_color", C_TEXT)
	button.add_theme_color_override("font_focus_color", C_DIM)
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.6))


## Спокойная тёмная кнопка (правая панель, вкладки, обычные действия).
static func calm_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(_WOOD_CALM, C_BORDER, 6, 10, 5)
	var hover: StyleBoxFlat = _btn_box(_WOOD_HOVER, C_GOLD, 6, 10, 5)
	var pressed: StyleBoxFlat = _btn_box(_WOOD_PRESSED, C_GOLD_HOT, 6, 10, 5)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 10, 5))
	for key: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_TEXT)
	for key2: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key2, Color("#fff4da"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.68))


## Вкладка-переключатель: тёмная в покое, багряно-золотая у активной.
static func tab_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color(0.075, 0.059, 0.045, 0.82), Color(0.784, 0.639, 0.353, 0.16), 6, 10, 5)
	var hover: StyleBoxFlat = _btn_box(_WOOD_HOVER, C_GOLD, 6, 10, 5)
	var pressed: StyleBoxFlat = _btn_box(Color("#5f251d"), C_GOLD, 6, 10, 5)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 10, 5))
	for key: String in ["font_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_DIM)
	button.add_theme_color_override("font_hover_color", C_TEXT)
	button.add_theme_color_override("font_pressed_color", Color("#fbf1da"))
	button.add_theme_color_override("font_hover_pressed_color", Color("#fbf1da"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.6))


## Кнопка главного меню: тёмное дерево с золотой кромкой-«корешком» слева, hover —
## тёплый уголь/янтарь, нажатие — багрянец. accent=true — гербовый багрянец.
static func heraldic_button(button: Button, accent: bool = false, font_size: int = 16) -> void:
	if button == null:
		return
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_font_override("font", UiTheme.serif_font(700 if accent else 600))
	var normal: StyleBoxFlat
	var hover: StyleBoxFlat
	var pressed: StyleBoxFlat
	if accent:
		normal = _btn_box(Color(0.31, 0.115, 0.095, 0.96), Color(0.784, 0.639, 0.353, 0.82), 5, 22, 9, true, 10)
		hover = _btn_box(Color("#6f2a21"), C_GOLD_HOT, 5, 22, 9, true, 12)
		pressed = _btn_box(C_GOLD, C_GOLD_HOT, 5, 22, 9, true, 6)
	else:
		normal = _btn_box(Color(0.075, 0.059, 0.045, 0.95), Color(0.784, 0.639, 0.353, 0.46), 5, 22, 8, true, 8)
		hover = _btn_box(Color("#2e2318"), C_GOLD_HOT, 5, 22, 8, true, 10)
		pressed = _btn_box(Color("#5c221c"), C_GOLD_HOT, 5, 22, 8, true, 6)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring(5))
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 5, 22, 8, true))
	for key: String in ["font_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_IVORY if accent else C_TEXT)
	button.add_theme_color_override("font_hover_color", Color("#fff2d6"))
	button.add_theme_color_override("font_hover_pressed_color", Color("#1a130c") if accent else Color("#fff4da"))
	button.add_theme_color_override("font_pressed_color", Color("#1a130c") if accent else Color("#fff4da"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Универсальный тёмный StyleBox с тенью (для плавающих панелей HUD и карточек).
static func panel_style(bg: Color = Color(0.055, 0.043, 0.031, 0.95), border: Color = Color(0.784, 0.639, 0.353, 0.26), radius: int = 12, pad_x: int = 14, pad_y: int = 10, shadow: int = 10) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 5
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	sb.shadow_size = maxi(shadow, 6)
	sb.shadow_offset = Vector2(0.0, 3.0)
	sb.anti_aliasing = true
	return sb


## «Кованый щит» для крупных панелей меню: плотнее, двойная кромка, глубокая тень.
static func shield_style(accent: bool = false, pad_x: int = 16, pad_y: int = 13, shadow: int = 16) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.045, 0.034, 0.95)
	sb.border_color = C_GOLD if accent else Color(0.72, 0.58, 0.32, 0.50)
	sb.set_border_width_all(1)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(6)
	sb.corner_detail = 6
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.58)
	sb.shadow_size = shadow
	sb.shadow_offset = Vector2(0.0, 5.0)
	sb.anti_aliasing = true
	return sb


## Компактная кнопка нижней панели приказов (иконка + подпись), с hover/press-стилями.
static func command_button(button: Button, accent: bool = false, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_constant_override("h_separation", 5)
	button.add_theme_constant_override("icon_max_width", 18)
	var normal: StyleBoxFlat
	var hover: StyleBoxFlat
	var pressed: StyleBoxFlat
	if accent:
		normal = _btn_box(Color("#b08a48"), Color("#e3c37a"), 6, 10, 6, true)
		hover = _btn_box(C_GOLD_HOT, Color("#fff1ca"), 6, 10, 6, true)
		pressed = _btn_box(Color("#5c221c"), C_GOLD_HOT, 6, 10, 6, true)
	else:
		normal = _btn_box(_WOOD_NORMAL, C_BORDER, 6, 10, 6, true)
		hover = _btn_box(_WOOD_HOVER, C_GOLD, 6, 10, 6, true)
		pressed = _btn_box(_WOOD_PRESSED, C_GOLD_HOT, 6, 10, 6, true)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", _focus_ring())
	button.add_theme_stylebox_override("disabled", _btn_box(_WOOD_DISABLED, _BORDER_DISABLED, 6, 10, 6, true))
	for key: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(key, Color("#1a130c") if accent else C_TEXT)
	for key2: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key2, C_IVORY)
	if not accent:
		button.add_theme_color_override("font_hover_color", C_GOLD_HOT)
		button.add_theme_color_override("font_pressed_color", Color("#fff4da"))
		button.add_theme_color_override("font_hover_pressed_color", Color("#fff4da"))
	button.add_theme_color_override("font_disabled_color", Color(C_DISABLED, 0.72))


## Уменьшенная копия иконки фракции (для кнопок/карточек HUD). null — иконки нет.
static func icon_scaled(faction: String, icon_name: String, px: int) -> Texture2D:
	var tex: Texture2D = IconLibrary.texture(faction, icon_name)
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.resize(px, px, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- Внутренние хелперы

static func _btn_box(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int, left_seam: bool = false, shadow: int = 0) -> StyleBoxFlat:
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
	if shadow > 0:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0.0, 3.0)
	sb.anti_aliasing = true
	return sb


static func _focus_ring(radius: int = 7) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(0.886, 0.765, 0.478, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.expand_margin_left = 2.0
	sb.expand_margin_right = 2.0
	sb.expand_margin_top = 2.0
	sb.expand_margin_bottom = 2.0
	sb.draw_center = false
	sb.anti_aliasing = true
	return sb

## Этап В: короткая подсказка «где взять ресурс» для меню стройки/рецептов и
## уведомлений о нехватке. Текст общий для всех меню.
static func missing_resource_hint(rid: String) -> String:
	match rid:
		"wood":
			return "деревья на острове: ПКМ по дереву или приоритет «Добыча»"
		"planks":
			return "лесопилка (брёвна → доски)"
		"iron":
			return "железная жила на острове: ПКМ по жиле или Рудник на ней"
		"coal":
			return "угольная жила на острове: ПКМ по жиле или Рудник"
		"metal":
			return "металлическая жила на острове: Рудник"
		"gold":
			return "золотая жила на острове: ПКМ по жиле"
		"stone":
			return "каменная жила на острове: ПКМ по камню"
		"berries":
			return "ягодные кусты на острове: ПКМ по кусту"
		"food":
			return "ягодные кусты, охота на зайцев или Ферма/Поварня"
		"meat":
			return "охота на зайцев в Хижине охотника"
		"iron_ingot":
			return "Плавильня: железо + уголь"
		"leather":
			return "Кожевенная мастерская: шкуры → кожа"
	return "добыча или производство в колонии"
