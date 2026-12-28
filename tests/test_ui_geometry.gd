extends RefCounted
## Этап В: автотест геометрии HUD.
## Для всех состояний (ничего не выбрано / выбран колонист с открытой вкладкой
## «График» / выбрано 2 колониста + уведомление о голоде) и разрешений
## 1280×720, 1920×1080, 2560×1080 при UI Scale 100–140% проверяем, что
## ключевые панели не перекрываются и остаются в пределах экрана:
##   журнал ↔ плашка расписания ↔ карточка колониста, трекер ↔ карточка,
##   нижняя панель ↔ правый нижний док, верхняя панель ↔ трекер/уведомления.

const SEED: int = 20261225
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080)]
const UI_SCALES: Array[float] = [1.0, 1.2, 1.4]


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	for res: Vector2i in RESOLUTIONS:
		for sc: float in UI_SCALES:
			ok = await _test_case(tree, res, sc) and ok
	return ok


static func _rect_of(c: Control) -> Rect2:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return Rect2()
	return c.get_global_rect()


static func _overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.0 or b.size.x <= 0.0:
		return false
	return a.grow(-1.0).intersects(b.grow(-1.0))


## Логический холст так, как его видит HUD при content_scale_size=1280×720,
## aspect=EXPAND, content_scale_factor=UI Scale (окно физического размера res).
static func _logical_size(res: Vector2i, scale: float) -> Vector2i:
	var aspect: float = float(res.x) / float(res.y)
	var base_aspect: float = 1280.0 / 720.0
	if aspect >= base_aspect:
		return Vector2i(roundi(720.0 * aspect / scale), roundi(720.0 / scale))
	return Vector2i(roundi(1280.0 / scale), roundi(1280.0 / aspect / scale))


static func _test_case(tree: SceneTree, res: Vector2i, scale: float) -> bool:
	var tag: String = "%dx%d @ %d%%" % [res.x, res.y, int(round(scale * 100.0))]
	var t: MiniTest = MiniTest.new("Этап В: геометрия HUD — " + tag)
	var data: GameData = GameData.get_instance()
	var root: Window = tree.root
	var old_size: Vector2i = root.size
	var old_factor: float = root.content_scale_factor
	var old_cs: Vector2i = root.content_scale_size
	var old_mode: int = root.content_scale_mode
	var old_aspect: int = root.content_scale_aspect
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	# Прямо задаём логический холст (эквивалент 1280×720 EXPAND × UI Scale),
	# чтобы тест не зависел от физического размера headless-окна.
	var logical: Vector2i = _logical_size(res, scale)
	root.content_scale_size = logical
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_factor = 1.0
	root.size = res
	await tree.process_frame
	await tree.process_frame

	var session: GameSession = TestStage5._flat_session(SEED)
	var w: WorldState = session.world
	var u: Unit = w.spawn_colonist(1, 0, Vector2i(4, 4), data)
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	root.add_child(screen)
	if not screen.is_node_ready():
		screen._ready()
	await tree.process_frame
	await tree.process_frame
	var vp: Vector2 = Vector2(float(logical.x), float(logical.y))
	t.equal(Vector2i(roundi(screen.get_viewport_rect().size.x), roundi(screen.get_viewport_rect().size.y)), logical,
		"логический холст соответствует разрешению и UI Scale")
	t.check(vp.x >= 900.0 and vp.y >= 500.0, "логический холст разумного размера (%.0f×%.0f)" % [vp.x, vp.y])

	# --- Состояние 1: ничего не выбрано ---
	screen._update_hud()
	await tree.process_frame
	await tree.process_frame
	screen._update_hud()
	var r_top: Rect2 = _rect_of(screen._top_bar)
	var r_tracker: Rect2 = _rect_of(screen._starter_tracker)
	var r_strip: Rect2 = _rect_of(screen._schedule_strip)
	var r_journal: Rect2 = _rect_of(screen._journal)
	var r_bar: Rect2 = _rect_of(screen._command_bar)
	t.check(r_tracker.size.x > 10.0, "трекер первых шагов виден")
	t.check(r_journal.size.x > 10.0, "журнал виден")
	t.check(r_strip.size.x > 10.0, "плашка расписания видна")
	t.check(not _overlap(r_top, r_tracker), "верхняя панель не перекрывает трекер")
	t.check(not _overlap(r_journal, r_strip), "журнал не перекрывает плашку расписания")
	t.check(not _overlap(r_bar, r_strip), "нижняя панель не перекрывает плашку расписания %s vs %s" % [str(r_bar), str(r_strip)])
	t.check(not _overlap(r_bar, r_journal), "нижняя панель не перекрывает журнал %s vs %s" % [str(r_bar), str(r_journal)])
	t.check(r_journal.position.x >= -1.0 and r_journal.end.x <= vp.x + 1.0, "журнал в пределах экрана по X (%.0f..%.0f из %.0f)" % [r_journal.position.x, r_journal.end.x, vp.x])
	t.check(r_bar.position.x >= -1.0 and r_bar.end.x <= vp.x + 1.0, "нижняя панель в пределах экрана по X (%.0f..%.0f из %.0f)" % [r_bar.position.x, r_bar.end.x, vp.x])
	t.check(r_bar.position.y >= -1.0 and r_bar.end.y <= vp.y + 1.0, "нижняя панель в пределах экрана по Y")
	# Боевые кнопки скрыты без выделения.
	var bar_buttons: Dictionary = screen._command_bar._buttons
	var any_combat_visible: bool = false
	for k: Variant in bar_buttons.keys():
		if (bar_buttons[k] as Button).visible:
			any_combat_visible = true
	t.check(not any_combat_visible, "без выбранного юнита боевые кнопки скрыты")

	# --- Состояние 2: выбран колонист, вкладка «График» ---
	screen.selection.select_units([u.id])
	screen._selected = u.cell
	screen._refresh_card_info()
	screen._refresh_colonist_panel()
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SCHEDULE)
	screen._update_hud()
	await tree.process_frame
	await tree.process_frame
	screen._ensure_colonist_card_clear()
	await tree.process_frame
	var r_card: Rect2 = _rect_of(screen._colonist_panel)
	r_journal = _rect_of(screen._journal)
	r_strip = _rect_of(screen._schedule_strip)
	r_tracker = _rect_of(screen._starter_tracker)
	r_bar = _rect_of(screen._command_bar)
	t.check(r_card.size.x > 10.0, "карточка колониста (График) видна")
	t.check(not _overlap(r_card, r_journal), "карточка колониста не перекрывает журнал")
	t.check(not _overlap(r_card, r_strip), "карточка колониста не перекрывает плашку расписания")
	t.check(not _overlap(r_card, r_tracker), "карточка колониста не перекрывает трекер %s vs %s" % [str(r_card), str(r_tracker)])
	t.check(not _overlap(r_card, r_bar), "карточка колониста не перекрывает нижнюю панель %s vs %s" % [str(r_card), str(r_bar)])
	t.check(r_card.position.x >= -1.0 and r_card.end.x <= vp.x + 1.0 and r_card.end.y <= vp.y + 1.0,
		"карточка колониста в пределах экрана (%.0f,%.0f..%.0f,%.0f из %.0f×%.0f)" % [r_card.position.x, r_card.position.y, r_card.end.x, r_card.end.y, vp.x, vp.y])
	var any_combat_visible2: bool = false
	for k2: Variant in bar_buttons.keys():
		if (bar_buttons[k2] as Button).visible:
			any_combat_visible2 = true
	t.check(any_combat_visible2, "при выбранном колонисте боевые кнопки видны")

	# --- Состояние 3: двое выбраны (появляется строка отрядов) + голод (уведомление) ---
	var u2: Unit = w.spawn_colonist(1, 0, Vector2i(5, 4), data)
	u.satiety = 0.1
	screen.selection.select_units([u.id, u2.id])
	screen._refresh_card_info()
	screen._update_hud()
	await tree.process_frame
	await tree.process_frame
	screen._ensure_colonist_card_clear()
	screen._update_hud()
	await tree.process_frame
	var r_alerts: Rect2 = _rect_of(screen._alerts)
	var r_bar2: Rect2 = _rect_of(screen._command_bar)
	var r_tracker2: Rect2 = _rect_of(screen._starter_tracker)
	t.check(r_alerts.size.x > 10.0, "уведомление о голоде показано")
	t.check(not _overlap(r_alerts, r_top), "уведомления не перекрывают верхнюю панель")
	t.check(not _overlap(r_alerts, r_tracker2), "уведомления не перекрывают трекер")
	t.check(r_bar2.position.x >= -1.0 and r_bar2.end.x <= vp.x + 1.0, "нижняя панель со строкой отрядов в пределах экрана (%.0f..%.0f из %.0f)" % [r_bar2.position.x, r_bar2.end.x, vp.x])
	t.check(r_bar2.position.y >= -1.0 and r_bar2.end.y <= vp.y + 1.0, "нижняя панель со строкой отрядов в пределах экрана по Y")
	t.check(not _overlap(r_bar2, _rect_of(screen._schedule_strip)), "нижняя панель со строкой отрядов не перекрывает плашку расписания %s vs %s" % [str(r_bar2), str(_rect_of(screen._schedule_strip))])

	root.remove_child(screen)
	screen.queue_free()
	await tree.process_frame
	root.content_scale_mode = old_mode
	root.content_scale_size = old_cs
	root.content_scale_aspect = old_aspect
	root.content_scale_factor = old_factor
	root.size = old_size
	await tree.process_frame
	return t.finish()
