extends RefCounted
## Лёгкая анимация новых элементов HUD (hover / pressed).
## Не меняет UiTheme: только локальные overrides стилей и короткие tween'ы.
## Подключается через preload, чтобы не зависеть от кэша глобальных class_name.

const HOVER_TINT: Color = Color(1.12, 1.09, 1.02, 1.0)

## Спокойная палитра нового HUD: холодный графит + мятный акцент, без золотых рамок.
const C_TEXT: Color = Color("#e8efea")
const C_DIM: Color = Color("#9fafab")
const C_MINT: Color = Color("#8bdbca")
const C_MINT_DIM: Color = Color("#5fa99c")
const C_BORDER: Color = Color(1.0, 1.0, 1.0, 0.09)
const C_BORDER_HOT: Color = Color(0.545, 0.863, 0.796, 0.42)
const C_PANEL: Color = Color(0.035, 0.07, 0.092, 0.94)
const C_TEAL: Color = Color("#2a6a63")
const C_TEAL_HOT: Color = Color("#347f76")
const C_GREEN: Color = Color("#5fc48f")
const C_RED: Color = Color("#c95852")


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


## Убирает ссылку на завершившийся tween из метаданных кнопки: в профиле больше
## не висят 9× hud_fx_mod_tween/hud_fx_scale_tween, и старые Tween не удерживаются.
static func _clear_tween_meta(control: Control, key: String, tw: Tween) -> void:
	if not is_instance_valid(control):
		return
	if control.has_meta(key):
		control.remove_meta(key)


## Тёмная "ghost"-кнопка с акцентной рамкой (Древо, сброс, закрыть).
static func outline_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color("#0e1c25"), C_BORDER, 9, 11, 6)
	var hover: StyleBoxFlat = _btn_box(Color("#162c36"), C_BORDER_HOT, 9, 11, 6)
	var pressed: StyleBoxFlat = _btn_box(Color("#1e3e47"), C_MINT_DIM, 9, 11, 6)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _btn_box(Color("#0a1119"), Color(1.0, 1.0, 1.0, 0.05), 9, 11, 6))
	button.add_theme_color_override("font_color", C_TEXT)
	button.add_theme_color_override("font_hover_color", Color("#f2fffb"))
	button.add_theme_color_override("font_pressed_color", Color("#f2fffb"))
	button.add_theme_color_override("font_focus_color", C_TEXT)
	button.add_theme_color_override("font_hover_pressed_color", Color("#f2fffb"))
	button.add_theme_color_override("font_disabled_color", Color(C_DIM, 0.6))


## Основная акцентная (золотая) кнопка — «Строительство», «Начать исследование».
static func accent_button(button: Button, font_size: int = 13) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	# Заметная, но спокойная основная кнопка: приглушённый тил, без золота.
	var normal: StyleBoxFlat = _btn_box(C_TEAL, Color(1.0, 1.0, 1.0, 0.12), 9, 12, 6)
	var hover: StyleBoxFlat = _btn_box(C_TEAL_HOT, C_MINT, 9, 12, 6)
	var pressed: StyleBoxFlat = _btn_box(Color("#204f4a"), C_MINT_DIM, 9, 12, 6)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _btn_box(Color("#17272c"), Color(1.0, 1.0, 1.0, 0.06), 9, 12, 6))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, Color("#f2fffb"))
	button.add_theme_color_override("font_disabled_color", Color(C_DIM, 0.6))


## Плоская "ссылка" для календаря/мелких служебных кнопок HUD.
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
	button.add_theme_color_override("font_hover_color", C_MINT)
	button.add_theme_color_override("font_pressed_color", C_TEXT)
	button.add_theme_color_override("font_focus_color", C_DIM)


## Спокойная тёмная кнопка (правая панель, вкладки, обычные действия) без золота.
static func calm_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color("#0e1c25"), C_BORDER, 8, 9, 5)
	var hover: StyleBoxFlat = _btn_box(Color("#162c36"), C_BORDER_HOT, 8, 9, 5)
	var pressed: StyleBoxFlat = _btn_box(Color("#1d3f48"), C_MINT_DIM, 8, 9, 5)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _btn_box(Color("#0a141b"), Color(1.0, 1.0, 1.0, 0.04), 8, 9, 5))
	for key: String in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_TEXT)
	for key: String in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, Color("#effffa"))
	button.add_theme_color_override("font_disabled_color", Color(C_DIM, 0.55))


## Вкладка-переключатель: тёмная в покое, мятная подсветка у активной (не золото).
static func tab_button(button: Button, font_size: int = 12) -> void:
	if button == null:
		return
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	var normal: StyleBoxFlat = _btn_box(Color(1.0, 1.0, 1.0, 0.035), Color(1.0, 1.0, 1.0, 0.06), 8, 8, 5)
	var hover: StyleBoxFlat = _btn_box(Color(1.0, 1.0, 1.0, 0.07), C_BORDER_HOT, 8, 8, 5)
	var pressed: StyleBoxFlat = _btn_box(Color("#1c3f48"), Color("#65b9aa"), 8, 8, 5)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _btn_box(Color("#0a141b"), Color(1.0, 1.0, 1.0, 0.04), 8, 8, 5))
	for key: String in ["font_color", "font_focus_color"]:
		button.add_theme_color_override(key, C_DIM)
	button.add_theme_color_override("font_hover_color", C_TEXT)
	button.add_theme_color_override("font_pressed_color", Color("#eafffa"))
	button.add_theme_color_override("font_hover_pressed_color", Color("#eafffa"))
	button.add_theme_color_override("font_disabled_color", Color(C_DIM, 0.5))


## Универсальный тёмный StyleBox с тенью (для плавающих панелей HUD).
static func panel_style(bg: Color = Color(0.031, 0.067, 0.102, 0.93), border: Color = Color(0.914, 0.875, 0.776, 0.2), radius: int = 14, pad_x: int = 14, pad_y: int = 10, shadow: int = 10) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32)
	sb.shadow_size = shadow
	sb.shadow_offset = Vector2(0.0, 3.0)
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
		normal = _btn_box(UiTheme.ACCENT, UiTheme.ACCENT, 9, 10, 6)
		hover = _btn_box(Color("#ffe7ad"), Color("#fff6dc"), 9, 10, 6)
		pressed = _btn_box(UiTheme.ACCENT_DIM, UiTheme.ACCENT, 9, 10, 6)
	else:
		normal = _btn_box(Color("#0d1b28"), Color(0.914, 0.875, 0.776, 0.2), 9, 9, 6)
		hover = _btn_box(Color("#173042"), UiTheme.ACCENT, 9, 9, 6)
		pressed = _btn_box(UiTheme.ACCENT, UiTheme.ACCENT, 9, 9, 6)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", normal)
	button.add_theme_stylebox_override("disabled", _btn_box(Color("#0a1119"), Color(0.914, 0.875, 0.776, 0.08), 9, 9, 6))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, UiTheme.INK if accent else UiTheme.TEXT)
	if not accent:
		button.add_theme_color_override("font_hover_color", UiTheme.ACCENT)
	button.add_theme_color_override("font_disabled_color", UiTheme.TEXT_DIM)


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


static func _btn_box(bg: Color, border: Color, radius: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb
