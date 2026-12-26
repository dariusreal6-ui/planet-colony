class_name CommandSlotButton
extends Button
## Кнопка сетки команд (этап 4): иконка фракции + буква-подсказка в углу (Q/W/E/R...).
## Клавиша в левом верхнем углу рисуется кодом, чтобы не зависеть от шрифта.

var hotkey: String = ""
var command_id: String = ""
## Короткая текстовая подпись приказа (вместо иконки).
var title_text: String = ""


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(62, 40)
	clip_text = true
	text = title_text
	add_theme_font_size_override("font_size", 11)
	add_theme_color_override("font_color", UiTheme.TEXT)
	draw.connect(_draw_badge)


func _draw_badge() -> void:
	if hotkey == "":
		return
	var font: Font = UiTheme.display_font()
	if font == null:
		font = ThemeDB.fallback_font
	draw_string(font, Vector2(5.0, 15.0), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiTheme.ACCENT)
