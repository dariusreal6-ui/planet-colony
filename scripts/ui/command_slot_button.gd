class_name CommandSlotButton
extends Button
## Кнопка сетки команд (этап 4): иконка фракции + буква-подсказка в углу (Q/W/E/R...).
## Клавиша в левом верхнем углу рисуется кодом, чтобы не зависеть от шрифта.

var hotkey: String = ""
var command_id: String = ""


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(56, 56)
	expand_icon = true
	if "icon_max_width" in self:
		set("icon_max_width", 36)
	draw.connect(_draw_badge)


func _draw_badge() -> void:
	if hotkey == "":
		return
	var font: Font = UiTheme.display_font()
	if font == null:
		font = ThemeDB.fallback_font
	draw_string(font, Vector2(5.0, 15.0), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.ACCENT)
