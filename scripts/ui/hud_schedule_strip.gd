extends Control
## Компактная плашка расписания в правом нижнем углу (когда правая панель свёрнута):
## текущий блок выбранного колониста и мини-лента 24 часов. Клик открывает вкладку
## «График» в карточке колониста. Только чтение состояния.

signal open_requested

const BLOCK_FALLBACK: Dictionary = {
	"sleep": Color("#6b4a20"),
	"work": Color("#8a6a3a"),
	"rest": Color("#a58b58"),
	"free": Color("#9a7a3f"),
}
const HudFx = preload("res://scripts/ui/hud_fx.gd")

var screen = null
var _hover_amt: float = 0.0:
	set(value):
		_hover_amt = value
		queue_redraw()
var _hover_tween: Tween = null
var _sig: String = ""
var _unit_id: int = 0
var _block: String = ""
var _title: String = ""
var _hour: int = 0
var _blocks: PackedStringArray = PackedStringArray()


func setup(p_screen) -> void:
	screen = p_screen
	custom_minimum_size = Vector2(252, 48)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Расписание выбранного колониста. Нажмите, чтобы открыть вкладку «График» в карточке."
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(queue_redraw)


func refresh() -> void:
	if screen == null or screen.session == null or screen.data == null:
		return
	var world: WorldState = screen.session.world
	var data: GameData = screen.data
	var u: Unit = screen._panel_unit()
	var hour: int = Unit.hour_of_day(world.tick, data)
	# Единый дневной шаблон: эффективное расписание сегодняшнего дня (после правок
	# «во все дни недели» оно одинаково для всех семи дней).
	var day_index: int = Unit.weekday_index(world.tick, data)
	var blocks: PackedStringArray = PackedStringArray()
	for h: int in range(24):
		blocks.append(u.weekly_block_at(day_index, h, data) if u != null else "")
	var block: String = blocks[hour] if hour >= 0 and hour < blocks.size() else ""
	var title: String = data.schedule_block_title(block) if block != "" else ""
	var uid: int = u.id if u != null else 0
	var sig: String = "%d|%d|%s|%s" % [uid, hour, block, "".join(blocks)]
	if sig == _sig:
		return
	_sig = sig
	_unit_id = uid
	_block = block
	_title = title
	_hour = hour
	_blocks = blocks
	queue_redraw()


func _on_mouse_entered() -> void:
	_tween_hover(1.0)


func _on_mouse_exited() -> void:
	_tween_hover(0.0)


func _tween_hover(target: float) -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = create_tween()
	_hover_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(self, "_hover_amt", target, 0.12)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			open_requested.emit()
			accept_event()


func _body_font() -> Font:
	var f: Font = get_theme_font("font", "Label")
	return f if f != null else ThemeDB.fallback_font


func _block_color(block: String) -> Color:
	if screen != null and screen.has_method("_schedule_color") and block != "":
		var c: Color = screen._schedule_color(block)
		return c
	return BLOCK_FALLBACK.get(block, Color("#3a2e22")) as Color


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	var t: float = clampf(_hover_amt, 0.0, 1.0)
	var bg: Color = Color(0.063, 0.051, 0.039, 0.95).lerp(Color("#14110d"), t)
	var border: Color = HudFx.C_BORDER.lerp(HudFx.C_MINT, t)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0.0, 3.0)
	draw_style_box(sb, Rect2(0.0, 0.0, w, h))

	var font: Font = _body_font()
	draw_string(font, Vector2(13.0, 15.0), "РАСПИСАНИЕ", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, HudFx.C_MINT_DIM)
	draw_string(font, Vector2(13.0, 15.0), "график ›", HORIZONTAL_ALIGNMENT_RIGHT, w - 26.0, 10, HudFx.C_MINT_DIM.lerp(HudFx.C_MINT, t))

	var track: Rect2 = Rect2(13.0, 32.0, w - 26.0, 10.0)

	if _unit_id == 0 or _block == "":
		draw_string(font, Vector2(13.0, 27.0), "Выберите колониста", HORIZONTAL_ALIGNMENT_LEFT, w - 26.0, 12, Color(HudFx.C_DIM, 0.9))
		return

	# Без «Сейчас:» — просто что делает колонист (например, «Работа»).
	draw_string(font, Vector2(13.0, 27.0), _title, HORIZONTAL_ALIGNMENT_LEFT, w - 80.0, 13, HudFx.C_TEXT)
	draw_string(font, Vector2(13.0, 27.0), "%02d:00" % _hour, HORIZONTAL_ALIGNMENT_RIGHT, w - 26.0, 12, HudFx.C_MINT)
	var n: int = 24
	# Не сплошная «радуга», а 24 квадратика-часа с зазорами.
	var gap: float = 2.0
	var seg_w: float = (track.size.x - gap * float(n - 1)) / float(n)
	for i: int in range(n):
		var block: String = _blocks[i] if i < _blocks.size() else ""
		var x: float = track.position.x + float(i) * (seg_w + gap)
		var seg: Rect2 = Rect2(x, track.position.y, seg_w, track.size.y)
		var sq_sb: StyleBoxFlat = StyleBoxFlat.new()
		sq_sb.set_corner_radius_all(2)
		if block == "":
			sq_sb.bg_color = Color("#16242d")
			draw_style_box(sq_sb, seg)
			continue
		var col: Color = _block_color(block)
		if i != _hour:
			col = col.darkened(0.18)
		sq_sb.bg_color = col
		sq_sb.border_color = Color("#f3eddc") if i == _hour else col.lightened(0.12)
		sq_sb.set_border_width_all(1)
		draw_style_box(sq_sb, seg)
		if i == _hour:
			var ring: StyleBoxFlat = StyleBoxFlat.new()
			ring.bg_color = Color(0.0, 0.0, 0.0, 0.0)
			ring.border_color = Color("#f3eddc")
			ring.set_border_width_all(1)
			ring.set_corner_radius_all(3)
			draw_style_box(ring, seg.grow(1.5))
