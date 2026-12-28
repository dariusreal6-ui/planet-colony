extends Control
## 2D-оверлей полосок здоровья над колонистами в 3D-виде поселения.
## Читает экранные позиции через ColonyView3D.unit_screen_pos() и рисует полоски
## поверх 3D-сцены (но под HUD-панелями). Ничего не пишет в WorldState и не меняет
## colony_view_3d.gd. Включается/выключается чекбоксом в карточке колониста.

var screen = null
var _font_cache: Font = null
var _title_font_cache: Font = null
## Этап Б: перерисовка только по dirty-ключу (позиции/HP/выделение/камера/отряды).
## В паузе без движения и без смены выделения _draw не перезаписывается вовсе.
var _last_key: String = ""
## Счётчик фактических queue_redraw из _process (для perf-тестов и диагностики).
var redraw_requests: int = 0
const HudFx = preload("res://scripts/ui/hud_fx.gd")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		_last_key = ""
		return
	if screen == null or screen.session == null or screen._view3d == null:
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	var key: String = _redraw_key(world)
	if key == _last_key:
		return
	_last_key = key
	redraw_requests += 1
	queue_redraw()


## Ключ перерисовки: камера/сектор, выделение, настройки HP, тик и состояние
## видимых своих колонистов (клетка/движение/HP) + отряды. Без полного _draw.
func _redraw_key(world: WorldState) -> String:
	var v3 = screen._view3d
	var cm: Variant = v3.get("_cam")
	var cpos: Vector3 = (cm as Camera3D).position if cm is Camera3D else Vector3.ZERO
	var sel: String = ""
	if screen.selection != null:
		var ids: Array = screen.selection.selected.duplicate()
		ids.sort()
		sel = str(ids)
	var st: GameSettings = screen.settings
	var parts: Array[String] = [
		str(v3.get("_az")), str(v3.get("_elev")), str(v3.get("_zoom")), str(cpos),
		str(v3.get("_built_sid")), str(screen.sector_id), sel,
		str(screen._show_health_bars),
		str(st.hud_reveal_zoom) if st != null else "18",
		str(int(world.tick)),
	]
	for uid: int in world.units:
		var u: Unit = world.units[uid] as Unit
		if u == null or u.owner != 1 or u.sector_id != screen.sector_id:
			continue
		if not u.is_colonist() or u.is_dead():
			continue
		parts.append("%d:%d,%d:%s:%d:%d" % [uid, u.cell.x, u.cell.y, "1" if u.is_moving() else "0",
			int(round(u.move_progress * 100.0)), int(round(u.hp * 10.0))])
	var squads_v: Variant = world.get("squads")
	if squads_v is Dictionary:
		for sk: Variant in (squads_v as Dictionary).keys():
			var sq: Variant = (squads_v as Dictionary)[sk]
			if sq == null or not (sq is Dictionary):
				continue
			if int(sq.get("owner", 0)) != 1 or int(sq.get("sector_id", -1)) != int(screen.sector_id):
				continue
			parts.append("sq:%s:%s:%s" % [str(sq.get("id", 0)), str(sq.get("members", [])), str(sq.get("in_combat", false))])
	return "|".join(parts)


## Масштаб полосок относительно 3D-камеры: _zoom — ортографический размер кадра
## (13.5 по умолчанию; больше = камера дальше, юниты меньше). При отдалении полоска
## уменьшается вместе с колонистом, при приближении — растёт, но ограниченно.
func bar_scale() -> float:
	if screen == null or screen._view3d == null:
		return 1.0
	var z: float = float(screen._view3d._zoom) if screen._view3d.get("_zoom") != null else 13.5
	return clampf(13.5 / maxf(z, 0.1), 0.58, 1.45)


## Эффективный экранный размер полоски (для замеров/проверок).
func bar_size(selected: bool = false) -> Vector2:
	var s: float = bar_scale()
	return Vector2((46.0 if selected else 34.0) * s, (6.0 if selected else 4.5) * s)


## Плавность появления по зуму: 1 — близко, 0 — на пороге/дальше.
func health_alpha() -> float:
	if screen == null or screen._view3d == null:
		return 0.0
	var thr: float = 18.0
	if screen.settings != null:
		thr = clampf(float(screen.settings.hud_reveal_zoom), 12.0, 26.0)
	return clampf((thr - float(screen._view3d._zoom)) / 3.0, 0.0, 1.0)


func _draw() -> void:
	if screen == null or screen.session == null or screen._view3d == null:
		return
	if not bool(screen._show_health_bars):
		return
	var world: WorldState = screen.session.world
	if world == null:
		return
	# Шрифт кэшируем: _draw вызывается до 30 раз/с, get_theme_font каждый раз не нужен.
	if _font_cache == null:
		_font_cache = get_theme_font("font", "Label")
		if _font_cache == null:
			_font_cache = ThemeDB.fallback_font
	var font: Font = _font_cache
	# v16: общие полосы HP отрядов — показываем при выбранном отряде и/или в бою,
	# независимо от чекбокса индивидуальных полосок и зума.
	_draw_squad_bars(world, font)
	var view: Vector2 = size
	var zscale: float = bar_scale()
	var alpha: float = health_alpha()
	if alpha <= 0.01:
		return
	var zoom: float = float(screen._view3d._zoom)
	var thr: float = 18.0
	if screen.settings != null:
		thr = clampf(float(screen.settings.hud_reveal_zoom), 12.0, 26.0)
	# Вблизи (zoom <= порог−4) — всем; в средней зоне — только выбранному и раненым,
	# чтобы не засорять кадр; на отдалении (alpha → 0) не рисуем вовсе.
	var near_full: bool = zoom <= thr - 4.0
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null or u.owner != 1 or u.sector_id != screen.sector_id:
			continue
		if not u.is_colonist() or u.is_dead():
			continue
		# v17: туман войны — не показывать полоски/HP юнитов вне обзора.
		if world.has_method("is_cell_visible") and not bool(world.call("is_cell_visible", 1, screen.sector_id, u.cell)):
			continue
		var p: Vector2 = screen._view3d.unit_screen_pos(int(u.id))
		if p.x < -900000.0:
			continue
		if p.x < -12.0 or p.y < -12.0 or p.x > view.x + 12.0 or p.y > view.y + 12.0:
			continue
		var selected: bool = screen.selection != null and screen.selection.has_unit(int(u.id))
		var frac: float = clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)
		if not near_full and not selected and u.hp >= u.max_hp - 0.01:
			continue
		# Красная полоса HP (как в референсе): заполнение всегда красно-розовое,
		# выбранный выделяется мятной рамкой и числом HP.
		var col: Color = Color("#b8432f")
		var col_hi: Color = Color("#e7a08a")
		var bw: float = (46.0 if selected else 34.0) * zscale
		var bh: float = (6.0 if selected else 4.5) * zscale
		# Полоска НАД ГОЛОВОЙ (unit_screen_pos даёт середину фигурки; поднимаем
		# на ~34 px * масштаб, как в ранней версии). На отдалении скрывается по alpha.
		var pos: Vector2 = p + Vector2(-bw * 0.5, -34.0 * zscale)
		if pos.y < 4.0 or pos.y > view.y - 4.0:
			continue
		# Этап В: понятный статус над колонистом (голод / бой / сон / простой).
		var status_txt: String = ""
		var status_col: Color = Color("#f4dcc4")
		if u.in_combat or u.order_kind == Unit.ORDER_ATTACK or u.order_kind == Unit.ORDER_ATTACK_MOVE:
			status_txt = "Атака"
			status_col = Color("#ff9c7a")
		else:
			var hunger_thr: float = 0.6
			if screen.data != null:
				hunger_thr = float(screen.data.needs_cfg("satiety").get("hunger_threshold", 0.6))
			if u.satiety < hunger_thr:
				status_txt = "Голоден"
				status_col = Color("#f0c27a")
			elif u.order_kind == Unit.ORDER_SLEEP or u.order_kind == Unit.ORDER_REST:
				status_txt = "Спит"
				status_col = Color("#a8c8d8")
			elif selected and u.order_kind == "":
				status_txt = "Простаивает"
				status_col = Color("#c9b8a8")
		if status_txt != "" and (selected or status_txt == "Голоден" or status_txt == "Атака" or near_full):
			var sfs: int = maxi(8, roundi(10.0 * clampf(zscale, 0.8, 1.2)))
			var stw: float = font.get_string_size(status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
			var stp: Vector2 = Vector2(p.x - stw * 0.5, pos.y - 4.0 * zscale)
			draw_string_outline(font, stp, status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, 3, Color(0.043, 0.035, 0.027, 0.92 * alpha))
			draw_string(font, stp, status_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(status_col, alpha))
		# Тень + подложка + заполнение.
		var pad: float = maxf(1.2, 2.0 * zscale)
		draw_rect(Rect2(pos + Vector2(-pad, -pad), Vector2(bw + pad * 2.0, bh + pad * 2.0)), Color(0.043, 0.035, 0.027, 0.82 * alpha))
		draw_rect(Rect2(pos, Vector2(bw, bh)), Color(0.18, 0.14, 0.10, alpha))
		if frac > 0.0:
			var fw: float = maxf(1.2, bw * frac)
			draw_rect(Rect2(pos, Vector2(fw, bh)), Color(col, alpha))
			# Мягкий градиент: холодный блик сверху и розовее к правому краю.
			draw_rect(Rect2(pos, Vector2(fw, maxf(1.0, bh * 0.46))), Color(col_hi, 0.78 * alpha))
			if fw > 6.0 and bh > 2.4:
				draw_line(pos + Vector2(2.0, 1.0), pos + Vector2(fw - 2.0, 1.0), Color(1.0, 1.0, 1.0, 0.34 * alpha), 1.0)
			# Блик сверху.
			if bw * frac > 8.0 and bh > 2.4:
				draw_line(pos + Vector2(2.0, 1.0), pos + Vector2(bw * frac - 2.0, 1.0), Color(1.0, 1.0, 1.0, 0.28 * alpha), 1.0)
		if selected:
			draw_rect(Rect2(pos + Vector2(-pad, -pad), Vector2(bw + pad * 2.0, bh + pad * 2.0)), Color(HudFx.C_MINT, alpha), false, maxf(1.0, 1.5 * minf(zscale, 1.2)))
			var hp_text: String = "%d" % int(ceilf(u.hp))
			var fsize: int = maxi(8, roundi(10.0 * clampf(zscale, 0.82, 1.22)))
			var tw: float = font.get_string_size(hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
			var tp: Vector2 = Vector2(pos.x + bw + 4.0 * zscale, pos.y + bh - 0.5)
			draw_string_outline(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 3, Color(0.043, 0.035, 0.027, 0.92 * alpha))
			draw_string(font, tp, hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, Color(HudFx.C_TEXT, alpha))


## v16: тёмно-фэнтезийная общая полоса HP отряда: сумма hp/max_hp, железная/золотая
## рамка, багряная заливка, подпись «Отряд N · HP 320/450», при бою — «Бой: N пар · резерв M».
## Показывается для выбранного отряда и для своих отрядов в бою; не перекрывает HUD
## (y клампится выше нижней панели и ниже верхней) и не является интерактивной.
func _draw_squad_bars(world: WorldState, font: Font) -> void:
	if screen == null or world == null:
		return
	var squads_v: Variant = world.get("squads")
	if not (squads_v is Dictionary):
		return
	if _title_font_cache == null:
		_title_font_cache = UiTheme.display_font()
		if _title_font_cache == null:
			_title_font_cache = font
	var title_font: Font = _title_font_cache
	var selected_sq: Variant = null
	if screen.has_method("_selected_squad"):
		selected_sq = screen.call("_selected_squad")
	var selected_id: int = int(selected_sq.get("id")) if selected_sq != null else -1
	var list: Array = []
	var squads: Dictionary = squads_v as Dictionary
	for key: Variant in squads.keys():
		var sq: Variant = squads[key]
		if sq == null:
			continue
		if int(sq.get("owner")) != 1 or int(sq.get("sector_id")) != int(screen.sector_id):
			continue
		var in_combat: bool = false
		if screen.has_method("_squad_in_combat"):
			in_combat = bool(screen.call("_squad_in_combat", sq))
		else:
			in_combat = bool(sq.get("in_combat"))
		var is_sel: bool = selected_id == int(sq.get("id"))
		if is_sel or in_combat:
			list.append({"sq": sq, "sel": is_sel, "combat": in_combat})
	if list.is_empty():
		return
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return bool(a["sel"]) and not bool(b["sel"]))
	var vi: Vector2 = size
	var drawn: int = 0
	for item: Variant in list:
		if drawn >= 4:
			break
		var sq2: Variant = (item as Dictionary)["sq"]
		var is_sel2: bool = bool((item as Dictionary)["sel"])
		var hp_info: Dictionary = screen.call("_squad_hp_info", sq2) as Dictionary
		if hp_info.is_empty():
			continue
		# Центроид живых участников на экране (среднее экранных позиций).
		var mids: Array[int] = screen.call("_squad_living_ids", sq2) as Array[int]
		var sum: Vector2 = Vector2.ZERO
		var n_on: int = 0
		for uid: int in mids:
			var p: Vector2 = screen._view3d.unit_screen_pos(uid)
			if p.x < -900000.0 or p.x < -20.0 or p.y < -20.0 or p.x > vi.x + 20.0 or p.y > vi.y + 20.0:
				continue
			sum += p
			n_on += 1
		if n_on == 0:
			continue
		var ctr: Vector2 = sum / float(n_on)
		var hp: float = float(hp_info.get("hp", 0.0))
		var max_hp: float = maxf(float(hp_info.get("max_hp", 1.0)), 1.0)
		var frac: float = clampf(hp / max_hp, 0.0, 1.0)
		var members: int = int(hp_info.get("members", mids.size()))
		var bw: float = 248.0
		var bh: float = 14.0
		var px: float = clampf(ctr.x - bw * 0.5, 16.0, maxf(16.0, vi.x - bw - 16.0))
		# Выше индивидуальных полосок (они над головами) и ниже верхней панели HUD.
		var py: float = clampf(ctr.y - 150.0 - float(drawn) * 58.0, 84.0, maxf(84.0, vi.y - 176.0))
		# --- Плашка: тёмное дерево/железо + латунная рамка + уголки (без неона).
		_plaque(px - 12.0, py - 25.0, bw + 24.0, bh + 40.0, is_sel2)
		var a: float = 1.0 if is_sel2 else 0.92
		# --- Полоса: тёмный колодец, багряная заливка, железный кант, золотые насечки.
		draw_rect(Rect2(px, py, bw, bh), Color(0.075, 0.055, 0.043, 0.96 * a))
		if frac > 0.0:
			var fw: float = maxf(2.0, bw * frac)
			draw_rect(Rect2(px, py, fw, bh), Color("#8f2f25", a))
			draw_rect(Rect2(px, py, fw, bh * 0.46), Color("#b8432f", 0.92 * a))
			draw_rect(Rect2(px + 1.0, py + 1.0, maxf(0.0, fw - 2.0), 1.4), Color("#d98a6a", 0.55 * a))
		# насечки 25/50/75% — тонкие тёмные риски, не неон
		for q: float in [0.25, 0.5, 0.75]:
			draw_line(Vector2(px + bw * q, py + 1.0), Vector2(px + bw * q, py + bh - 1.0), Color(0.05, 0.035, 0.025, 0.55 * a), 1.0)
		draw_rect(Rect2(px, py, bw, bh), Color("#c8a35a", 0.88 * a if is_sel2 else 0.62 * a), false, 1.4 if is_sel2 else 1.0)
		# --- Заголовок: «Отряд №N · HP 320/450» + справа «M/10».
		var title: String = "Отряд №%d · HP %d/%d" % [int(sq2.get("id")), int(round(hp)), int(round(max_hp))]
		var fs: int = 14
		var tp: Vector2 = Vector2(px + 1.0, py - 7.0)
		draw_string_outline(title_font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0.03, 0.022, 0.015, 0.95))
		draw_string(title_font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#f0e3c8", a))
		var cnt_txt: String = "%d/%d" % [members, 10]
		var cw: float = font.get_string_size(cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string_outline(font, Vector2(px + bw - cw, py - 6.0), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.03, 0.022, 0.015, 0.95))
		draw_string(font, Vector2(px + bw - cw, py - 6.0), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#d9b15f", a))
		# --- Строка боя: «Бой: N пар · резерв M» (duel_summary combat-dev).
		var duel_txt: String = _duel_line(world, int(sq2.get("id")))
		if duel_txt != "":
			var dp: Vector2 = Vector2(px + 1.0, py + bh + 14.0)
			draw_string_outline(font, dp, duel_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0.03, 0.022, 0.015, 0.95))
			draw_string(font, dp, duel_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#d99a4e", a))
		drawn += 1


## Тёмная плашка-щит: дерево/железо, латунная рамка, уголки-скобы; без свечения.
func _plaque(x: float, y: float, w: float, h: float, active: bool) -> void:
	draw_rect(Rect2(x, y, w, h), Color(0.055, 0.043, 0.031, 0.94))
	draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), Color(0.12, 0.095, 0.065, 0.55), false, 1.0)
	draw_rect(Rect2(x, y, w, h), Color("#c8a35a", 0.86 if active else 0.55), false, 1.6 if active else 1.1)
	var gold: Color = Color("#c8a35a", 0.95 if active else 0.7)
	for cx: float in [x, x + w]:
		for cy: float in [y, y + h]:
			var sx: float = 1.0 if cx < x + w * 0.5 else -1.0
			var sy: float = 1.0 if cy < y + h * 0.5 else -1.0
			draw_line(Vector2(cx, cy), Vector2(cx + 9.0 * sx, cy), gold, 2.0, true)
			draw_line(Vector2(cx, cy), Vector2(cx, cy + 9.0 * sy), gold, 2.0, true)
			draw_circle(Vector2(cx + 5.0 * sx, cy + 5.0 * sy), 1.7, Color("#6b4a20", 0.95))


## «Бой: N пар · резерв M» по duel_summary (если combat API доступен), иначе "".
func _duel_line(world: WorldState, squad_id: int) -> String:
	if screen == null or screen.session == null:
		return ""
	var sim_v: Variant = screen.session.get("sim")
	if sim_v == null:
		return ""
	var combat_v: Variant = (sim_v as Object).get("combat")
	if combat_v == null or not (combat_v as Object).has_method("duel_summary"):
		return ""
	var raw: Variant = (combat_v as Object).call("duel_summary", world)
	if not (raw is Array):
		return ""
	var pairs: int = 0
	var reserve: int = 0
	for d: Variant in (raw as Array):
		if not (d is Dictionary):
			continue
		var dd: Dictionary = d as Dictionary
		if int(dd.get("squad_a", 0)) != squad_id and int(dd.get("squad_b", 0)) != squad_id:
			continue
		pairs += int(dd.get("pairs_count", 0))
		reserve += int(dd.get("reserve_a", 0)) + int(dd.get("reserve_b", 0))
	if pairs <= 0 and reserve <= 0:
		return ""
	return "Бой: %d пар · резерв %d" % [pairs, reserve]
