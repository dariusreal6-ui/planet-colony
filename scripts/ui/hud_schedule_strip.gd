extends Control
## Компактная плашка расписания в правом нижнем углу (когда правая панель свёрнута):
## текущий блок выбранного колониста и мини-лента 24 часов. Клик открывает вкладку
## «График» в карточке колониста. Только чтение состояния.

signal open_requested

const BLOCK_FALLBACK: Dictionary = {
	"sleep": Color("#3a4b73"),
	"work": Color("#8fae5e"),
	"rest": Color("#b8a26d"),
	"free": Color("#ffc46e"),
}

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
	custom_minimum_size = Vector2(252, 52)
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
	var day_kind: String = Unit.day_kind_at(world.tick, data)
	var blocks: PackedStringArray = PackedStringArray()
	for h: int in range(24):
		blocks.append(u.schedule_block_at(day_kind, h) if u != null else "")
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
	var c: Color = BLOCK_FALLBACK.get(block, Color("#3c4656")) as Color
	if screen != null and screen.data != null and block != "":
		var entry: Dictionary = screen.data.schedule_block(block)
		var arr: Array = entry.get("color", []) as Array
		if arr.size() >= 3:
			var from_data: Color = Color8(clampi(int(arr[0]), 0, 255), clampi(int(arr[1]), 0, 255), clampi(int(arr[2]), 0, 255))
			if from_data.get_luminance() < 0.2:
				from_data = from_data.lightened(0.35)
			c = from_data
	return c


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	var t: float = clampf(_hover_amt, 0.0, 1.0)
	var bg: Color = Color(0.031, 0.067, 0.102, 0.95).lerp(Color("#12293a"), t)
	var border: Color = Color(0.914, 0.875, 0.776, 0.2).lerp(UiTheme.ACCENT, t)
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
	draw_string(font, Vector2(13.0, 16.0), "РАСПИСАНИЕ", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UiTheme.ACCENT_DIM)
	draw_string(font, Vector2(13.0, 16.0), "график ›", HORIZONTAL_ALIGNMENT_RIGHT, w - 26.0, 10, UiTheme.ACCENT_DIM.lerp(UiTheme.ACCENT, t))

	var track: Rect2 = Rect2(13.0, 35.0, w - 26.0, 8.0)
	var track_sb: StyleBoxFlat = StyleBoxFlat.new()
	track_sb.bg_color = Color("#07121c")
	track_sb.set_corner_radius_all(4)
	draw_style_box(track_sb, track)

	if _unit_id == 0 or _block == "":
		draw_string(font, Vector2(13.0, 29.0), "Выберите колониста", HORIZONTAL_ALIGNMENT_LEFT, w - 26.0, 12, Color(UiTheme.TEXT_DIM, 0.9))
		return

	draw_string(font, Vector2(13.0, 29.0), "Сейчас: %s" % _title, HORIZONTAL_ALIGNMENT_LEFT, w - 80.0, 12, UiTheme.TEXT)
	draw_string(font, Vector2(13.0, 29.0), "%02d:00" % _hour, HORIZONTAL_ALIGNMENT_RIGHT, w - 26.0, 11, UiTheme.ACCENT)
	var n: int = 24
	var gap: float = 1.0
	var seg_w: float = (track.size.x - gap * float(n - 1)) / float(n)
	for i: int in range(n):
		var block: String = _blocks[i] if i < _blocks.size() else ""
		var x: float = track.position.x + float(i) * (seg_w + gap)
		var seg: Rect2 = Rect2(x, track.position.y + 1.0, seg_w, track.size.y - 2.0)
		if block == "":
			continue
		var col: Color = _block_color(block)
		if i != _hour:
			col = col.darkened(0.25)
		draw_rect(seg, col)
		if i == _hour:
			draw_rect(Rect2(seg.position - Vector2(0.0, 1.0), seg.size + Vector2(0.0, 2.0)), Color("#fff3cf"), false, 1.2)
