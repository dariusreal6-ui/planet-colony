extends Control
## 2D-оверлей полосок здоровья над колонистами в 3D-виде поселения.
## Читает экранные позиции через ColonyView3D.unit_screen_pos() и рисует полоски
## поверх 3D-сцены (но под HUD-панелями). Ничего не пишет в WorldState и не меняет
## colony_view_3d.gd. Включается/выключается чекбоксом в карточке колониста.

var screen = null
const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func _draw() -> void:
	if screen == null or screen.session == null or screen._view3d == null:
		return
	if not bool(screen._show_health_bars):
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	var font: Font = get_theme_font("font", "Label")
	if font == null:
		font = ThemeDB.fallback_font
	var view: Vector2 = size
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.owner != 1 or u.sector_id != screen.sector_id:
			continue
		if not u.is_colonist() or u.is_dead():
			continue
		var p: Vector2 = screen._view3d.unit_screen_pos(int(u.id))
		if p.x < -900000.0:
			continue
		if p.x < -12.0 or p.y < -12.0 or p.x > view.x + 12.0 or p.y > view.y + 12.0:
			continue
		var selected: bool = screen.selection != null and screen.selection.has_unit(int(u.id))
		var frac: float = clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)
		var col: Color = Color("#7bd88f")
		if frac <= 0.25:
			col = Color("#e06c5c")
		elif frac <= 0.55:
			col = Color("#e8b04a")
		var bw: float = 46.0 if selected else 34.0
		var bh: float = 6.0 if selected else 4.5
		# Полоска ПОД ногами колониста (unit_screen_pos даёт середину фигурки).
		# 2D-оверлей лежит под HUD-панелями, поэтому у нижнего края экрана
		# полоска естественно скрывается за панелью приказов, а не поверх неё.
		var pos: Vector2 = p + Vector2(-bw * 0.5, 21.0)
		if pos.y > view.y - 4.0:
			continue
		# Тень + подложка + заполнение.
		draw_rect(Rect2(pos + Vector2(-2.0, -2.0), Vector2(bw + 4.0, bh + 4.0)), Color(0.01, 0.03, 0.05, 0.82))
		draw_rect(Rect2(pos, Vector2(bw, bh)), Color("#1c2c3a"))
		if frac > 0.0:
			draw_rect(Rect2(pos, Vector2(maxf(1.5, bw * frac), bh)), col)
			# Блик сверху.
			if bw * frac > 8.0:
				draw_line(pos + Vector2(2.0, 1.0), pos + Vector2(bw * frac - 2.0, 1.0), Color(1.0, 1.0, 1.0, 0.28), 1.0)
		if selected:
			draw_rect(Rect2(pos + Vector2(-2.0, -2.0), Vector2(bw + 4.0, bh + 4.0)), HudFx.C_MINT, false, 1.5)
			var hp_text: String = "%d" % int(ceilf(u.hp))
			var tw: float = font.get_string_size(hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var tp: Vector2 = Vector2(pos.x + bw + 5.0, pos.y + bh - 0.5)
			draw_string_outline(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color(0.01, 0.03, 0.05, 0.92))
			draw_string(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, HudFx.C_TEXT)
