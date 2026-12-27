class_name TestResearchQueue
extends RefCounted
## Очередь исследований (WC3-style, без research-очков):
##  - START_RESEARCH добавляет технологию в очередь и списывает материалы (не research);
##  - [0] — активная, прогресс идёт только у неё от research_center с работниками;
##  - после завершения активной следующая стартует с 0 автоматически;
##  - CANCEL_RESEARCH/REMOVE_RESEARCH с возвратом материалов, MOVE_RESEARCH;
##  - дубли/заблокированные/нехватка материалов отклоняются;
##  - очередь входит в state_hash, round-trip research_to_dict/from_dict, Command.to_dict/from_dict.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_enqueue_and_cost() and ok
	ok = _test_rejections() and ok
	ok = _test_completion_advances_queue() and ok
	ok = _test_cancel_refund() and ok
	ok = _test_move_order() and ok
	ok = _test_hash_roundtrip_and_commands() and ok
	return ok


# ---------------------------------------------------------------- helpers

static func _joined(q: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for t: Variant in q:
		parts.append(String(t))
	return ",".join(parts)


static func _add_materials(colony: Colony) -> void:
	colony.add_stock("wood", 200.0)
	colony.add_stock("iron", 100.0)
	colony.add_stock("berries", 100.0)
	colony.add_stock("planks", 60.0)
	colony.add_stock("iron_ingot", 60.0)
	colony.add_stock("leather", 30.0)
	colony.add_stock("food", 100.0)
	colony.add_stock("meat", 20.0)


## Мир с центром и назначенным работником-интеллектуалом; research-очков на складе НЕТ.
static func _queue_session() -> Dictionary:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	_add_materials(colony)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"intellectual": 2})
	var center: Building = w.add_building(colony, "research_center", 0, Vector2i(4, 3), 0.0)
	center.complete = true
	center.recipe_id = "research_report"
	TestBehavior._step_at_hour(session, 8)
	worker.clear_orders()
	worker.order_kind = Unit.ORDER_PRODUCE
	worker.order_task_id = center.id
	worker.order_cell = center.cell
	worker.auto_order = false
	return {"session": session, "world": w, "colony": colony, "worker": worker, "center": center}


static func _start(session: GameSession, tech_id: String, player: int = 1) -> Dictionary:
	return session.commands.execute(Command.make_start_research(player, tech_id))


# ---------------------------------------------------------------- 1. Постановка в очередь и стоимость

static func _test_enqueue_and_cost() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: START_RESEARCH добавляет в очередь и списывает материалы")
	var s: Dictionary = _queue_session()
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	var colony: Colony = s["colony"] as Colony
	t.equal(colony.stock_of("research"), 0.0, "на складе 0 research-очков — они больше не нужны")
	t.equal(_joined(w.get_research_queue(1)), "", "очередь изначально пуста")
	t.equal(w.active_research(1), "", "активной технологии нет")

	var wood0: float = colony.stock_of("wood")
	var berries0: float = colony.stock_of("berries")
	var iron0: float = colony.stock_of("iron")

	var r1: Dictionary = _start(session, "forestry")
	t.check(bool(r1.get("ok", false)), "forestry встаёт в очередь (10 дерева)")
	t.equal(w.active_research(1), "forestry", "первая в очереди — активная forestry")
	t.equal(_joined(w.get_research_queue(1)), "forestry", "очередь: [forestry]")
	t.near(colony.stock_of("wood"), wood0 - 10.0, 1e-6, "списано 10 дерева за forestry")
	t.near(colony.stock_of("research"), 0.0, 1e-9, "research-очки не списаны")
	t.equal(int(r1.get("position", -1)), 0, "ответ: позиция 0")

	# Вторая технология НЕ отклоняется — встаёт в очередь.
	var r2: Dictionary = _start(session, "foraging")
	t.check(bool(r2.get("ok", false)), "вторая технология (foraging) принята, а не отклонена")
	t.equal(w.active_research(1), "forestry", "активной остаётся первая — forestry")
	t.equal(_joined(w.get_research_queue(1)), "forestry,foraging", "очередь: [forestry, foraging]")
	t.near(colony.stock_of("wood"), wood0 - 18.0, 1e-6, "списано ещё 8 дерева за foraging")
	t.equal(int(r2.get("position", -1)), 1, "foraging встала на позицию 1")
	t.near(w.research_progress(1, "forestry"), 0.0, 1e-9, "прогресс активной forestry = 0 до тиков")
	t.near(w.research_progress(1, "foraging"), 0.0, 1e-9, "прогресс ожидающей foraging = 0")

	var r3: Dictionary = _start(session, "agriculture")
	t.check(bool(r3.get("ok", false)), "третья технология (agriculture) принята")
	t.equal(_joined(w.get_research_queue(1)), "forestry,foraging,agriculture", "очередь из 3 технологий в порядке постановки")
	t.near(colony.stock_of("wood"), wood0 - 30.0, 1e-6, "списано 12 дерева за agriculture")
	t.near(colony.stock_of("berries"), berries0 - 4.0, 1e-6, "списано 4 ягоды за agriculture")

	var r4: Dictionary = _start(session, "metallurgy")
	t.check(bool(r4.get("ok", false)), "четвёртая технология (metallurgy) принята")
	t.near(colony.stock_of("wood"), wood0 - 45.0, 1e-6, "списано 15 дерева за metallurgy")
	t.near(colony.stock_of("iron"), iron0 - 5.0, 1e-6, "списано 5 железа за metallurgy")
	t.equal(_joined(w.get_research_queue(1)), "forestry,foraging,agriculture,metallurgy", "очередь из 4 технологий")
	t.equal(w.active_research(1), "forestry", "активной по-прежнему остаётся forestry")

	# Публичные read-API и копия очереди.
	var copy: Array[String] = w.get_research_queue(1)
	copy.append("hunting")
	t.equal(_joined(w.get_research_queue(1)), "forestry,foraging,agriculture,metallurgy", "get_research_queue возвращает копию — её мутация не меняет мир")
	t.check(w.is_research_queued(1, "foraging"), "is_research_queued(foraging) = true")
	t.check(not w.is_research_queued(1, "hunting"), "is_research_queued(hunting) = false")
	t.equal(w.research_to_dict(1).get("queue", []), w.get_research_queue(1), "research_to_dict содержит очередь")
	t.check(w.tech_available(1, "hunting"), "tech_available(hunting) = true (requires пуст, не в очереди)")
	t.check(not w.tech_available(1, "blacksmithing"), "tech_available(blacksmithing) = false без metallurgy")
	t.check(not w.tech_available(1, "forestry"), "tech_available(forestry) = false (уже в очереди)")
	return t.finish()


# ---------------------------------------------------------------- 2. Отказы: дубли, requires, материалы, уже изучено

static func _test_rejections() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: дубли/заблокированные/нехватка материалов/уже изучено")
	var s: Dictionary = _queue_session()
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	var colony: Colony = s["colony"] as Colony

	var a: Dictionary = _start(session, "forestry")
	t.check(bool(a.get("ok", false)), "forestry встала в очередь")
	var wood_after_a: float = colony.stock_of("wood")

	var dup: Dictionary = _start(session, "forestry")
	t.equal(String(dup.get("reason", "")), "already in queue", "повторная forestry -> already in queue")
	t.equal(_joined(w.get_research_queue(1)), "forestry", "дубль не добавил запись в очередь")
	t.near(colony.stock_of("wood"), wood_after_a, 1e-9, "за отклонённый дубль материалы не списаны")

	var locked: Dictionary = _start(session, "blacksmithing")
	t.check(String(locked.get("reason", "")).begins_with("tech_required"), "blacksmithing без metallurgy -> tech_required")
	t.check(not w.is_research_queued(1, "blacksmithing"), "заблокированная технология не попала в очередь")
	t.near(colony.stock_of("wood"), wood_after_a, 1e-9, "за отказ по requires материалы не списаны")

	# Нехватка материалов: дерева 5 < 8 на foraging.
	var s2: Dictionary = _queue_session()
	var session2: GameSession = s2["session"] as GameSession
	var w2: WorldState = s2["world"] as WorldState
	var col2: Colony = s2["colony"] as Colony
	col2.stock["wood"] = 5.0
	var poor: Dictionary = _start(session2, "foraging")
	t.equal(String(poor.get("reason", "")), "not enough resources", "мало дерева -> not enough resources")
	t.equal(_joined(w2.get_research_queue(1)), "", "при отказе очередь не изменилась")
	t.near(col2.stock_of("wood"), 5.0, 1e-9, "при отказе материалы не списаны")

	# Уже изученная технология -> already researched.
	w.unlock_tech("forestry", 1)
	var done: Dictionary = _start(session, "forestry")
	t.equal(String(done.get("reason", "")), "already researched", "изученная forestry -> already researched")
	t.equal(_joined(w.get_research_queue(1)), "", "изученная технология не встаёт в очередь")

	# После изучения metallurgy blacksmithing становится доступной.
	w.unlock_tech("metallurgy", 1)
	t.check(w.tech_available(1, "blacksmithing"), "после metallurgy tech_available(blacksmithing) = true")
	var smith: Dictionary = _start(session, "blacksmithing")
	t.check(bool(smith.get("ok", false)), "blacksmithing встаёт в очередь после metallurgy (6 слитков + 4 доски)")
	t.equal(_joined(w.get_research_queue(1)), "blacksmithing", "очередь: [blacksmithing]")

	# Неизвестная технология.
	var unknown: Dictionary = _start(session, "no_such_tech")
	t.check(String(unknown.get("reason", "")).begins_with("unknown tech"), "неизвестная технология -> unknown tech")
	return t.finish()


# ---------------------------------------------------------------- 3. Реальный прогресс и авто-переход

static func _test_completion_advances_queue() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: прогресс от работников, завершение → следующая активна с 0")
	var s: Dictionary = _queue_session()
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	var worker: Unit = s["worker"] as Unit
	var center: Building = s["center"] as Building
	t.check(_start(session, "forestry").get("ok", false), "forestry в очереди")
	t.check(_start(session, "foraging").get("ok", false), "foraging в очереди")
	t.equal(worker.order_kind, Unit.ORDER_PRODUCE, "работник назначен на центр (ORDER_PRODUCE)")
	t.equal(worker.order_task_id, center.id, "работник привязан к research_center")

	# 2 секунды реального sim: прогресс идёт только у активной forestry.
	for i: int in range(20):
		session.sim.step(0.1)
	var p_forest: float = w.research_progress(1, "forestry")
	t.check(p_forest > 0.5, "активная forestry получает прогресс от работника центра: %.2f с" % p_forest)
	t.near(w.research_progress(1, "foraging"), 0.0, 1e-9, "ожидающая foraging не получает прогресс")
	t.near(w.research_progress_frac(1, "forestry"), p_forest / 40.0, 1e-6, "research_progress_frac = progress/time")
	t.equal(w.active_research(1), "forestry", "активная всё ещё forestry")

	# Доводим forestry до завершения.
	w.set_research_progress(1, "forestry", 39.95)
	var guard: int = 0
	while not w.has_tech("forestry", 1) and guard < 300:
		session.sim.step(0.1)
		guard += 1
	t.check(w.has_tech("forestry", 1), "forestry изучена (за %d тиков после 39.95)" % guard)
	t.equal(w.active_research(1), "foraging", "после завершения активной стала следующая — foraging")
	t.equal(_joined(w.get_research_queue(1)), "foraging", "forestry удалена из очереди, осталась foraging")
	t.near(w.research_progress(1, "foraging"), 0.0, 1e-9, "следующая стартует с прогрессом 0")
	t.equal(w.research_progress(1, "forestry"), 0.0, "прогресс изученной технологии очищен")

	# Следующая реально начинает расти от того же центра.
	for i: int in range(20):
		session.sim.step(0.1)
	var p_forage: float = w.research_progress(1, "foraging")
	t.check(p_forage > 0.5 and p_forage < 40.0, "foraging автоматически пошла в работу: %.2f с" % p_forage)
	t.check(worker.order_kind == Unit.ORDER_PRODUCE and worker.order_task_id == center.id, "работник продолжает работу на центре без переназначения")

	# Завершаем foraging -> очередь пуста, активной нет.
	w.set_research_progress(1, "foraging", 39.95)
	guard = 0
	while not w.has_tech("foraging", 1) and guard < 300:
		session.sim.step(0.1)
		guard += 1
	t.check(w.has_tech("foraging", 1), "foraging изучена второй")
	t.equal(w.active_research(1), "", "после опустошения очереди активной технологии нет")
	t.equal(_joined(w.get_research_queue(1)), "", "очередь пуста")
	t.near(TechnologyEffects.forage_yield_mult(w, 1), 1.30, 1e-9, "эффект foraging применился после изучения")
	t.near(TechnologyEffects.wood_yield_mult(w, 1), 1.25, 1e-9, "эффект forestry применился после изучения")

	# Без работника центра прогресс не растёт (старое правило).
	var s2: Dictionary = _queue_session()
	var session2: GameSession = s2["session"] as GameSession
	var w2: WorldState = s2["world"] as WorldState
	var worker2: Unit = s2["worker"] as Unit
	worker2.clear_orders()
	t.check(_start(session2, "forestry").get("ok", false), "forestry в очереди (без работника)")
	for i: int in range(20):
		session2.sim.step(0.1)
	t.near(w2.research_progress(1, "forestry"), 0.0, 1e-9, "без назначенного работника прогресс не растёт")
	t.equal(w2.active_research(1), "forestry", "технология остаётся активной в очереди")
	return t.finish()


# ---------------------------------------------------------------- 4. Отмена/удаление и возврат материалов

static func _test_cancel_refund() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: CANCEL_RESEARCH/REMOVE_RESEARCH, возврат материалов, смена активной")
	var s: Dictionary = _queue_session()
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	var colony: Colony = s["colony"] as Colony
	var wood0: float = colony.stock_of("wood")
	var berries0: float = colony.stock_of("berries")
	t.check(_start(session, "forestry").get("ok", false), "forestry в очереди")
	t.check(_start(session, "foraging").get("ok", false), "foraging в очереди")
	t.check(_start(session, "agriculture").get("ok", false), "agriculture в очереди")
	w.set_research_progress(1, "forestry", 5.0)
	var wood_mid: float = colony.stock_of("wood")

	# Отмена НЕактивной foraging: возврат 8 дерева, прогресс активной сохраняется.
	var c1: Dictionary = session.commands.execute(Command.make_cancel_research(1, "foraging"))
	t.check(bool(c1.get("ok", false)), "CANCEL_RESEARCH foraging принят")
	t.near(colony.stock_of("wood"), wood_mid + 8.0, 1e-6, "возвращено 8 дерева за foraging")
	t.equal(_joined(w.get_research_queue(1)), "forestry,agriculture", "foraging удалена из очереди")
	t.equal(w.active_research(1), "forestry", "активная forestry не сменилась")
	t.near(w.research_progress(1, "forestry"), 5.0, 1e-9, "прогресс активной forestry сохранился при отмене хвоста")
	t.check(not w.is_research_queued(1, "foraging"), "foraging больше не в очереди")

	# Отмена АКТИВНОЙ forestry: возврат 10 дерева, agriculture становится активной с 0.
	var c2: Dictionary = session.commands.execute(Command.make_cancel_research(1, "forestry"))
	t.check(bool(c2.get("ok", false)), "CANCEL_RESEARCH активной forestry принят")
	t.equal(bool(c2.get("was_active", false)), true, "ответ помечает was_active = true")
	t.near(colony.stock_of("wood"), wood_mid + 18.0, 1e-6, "возвращено ещё 10 дерева за forestry")
	t.equal(_joined(w.get_research_queue(1)), "agriculture", "осталась agriculture")
	t.equal(w.active_research(1), "agriculture", "agriculture стала активной")
	t.near(w.research_progress(1, "agriculture"), 0.0, 1e-9, "новая активная стартует с 0")
	t.near(w.research_progress(1, "forestry"), 0.0, 1e-9, "прогресс отменённой forestry очищен")

	# Отмена несуществующей в очереди.
	var c3: Dictionary = session.commands.execute(Command.make_cancel_research(1, "forestry"))
	t.equal(String(c3.get("reason", "")), "not in queue", "отмена технологии не из очереди -> not in queue")
	var c4: Dictionary = session.commands.execute(Command.make_cancel_research(1, "no_such_tech"))
	t.check(String(c4.get("reason", "")).begins_with("unknown tech"), "отмена неизвестной технологии -> unknown tech")

	# Отмена последней (активной) agriculture: возврат 12 дерева + 4 ягод, очередь пуста.
	var c5: Dictionary = session.commands.execute(Command.make_cancel_research(1, "agriculture"))
	t.check(bool(c5.get("ok", false)), "CANCEL_RESEARCH последней agriculture принят")
	t.near(colony.stock_of("wood"), wood0, 1e-6, "всё дерево возвращено (wood снова как до покупок)")
	t.near(colony.stock_of("berries"), berries0, 1e-6, "ягоды agriculture возвращены")
	t.equal(w.active_research(1), "", "очередь пуста — активной нет")
	t.equal(_joined(w.get_research_queue(1)), "", "очередь пуста")

	# Синоним REMOVE_RESEARCH и публичные алиасы WorldState.
	t.check(_start(session, "foraging").get("ok", false), "foraging снова в очереди")
	var rm: Dictionary = session.commands.execute(Command.make_remove_research(1, "foraging"))
	t.check(bool(rm.get("ok", false)), "REMOVE_RESEARCH (синоним) принят")
	t.equal(_joined(w.get_research_queue(1)), "", "REMOVE_RESEARCH удалил foraging")
	t.check(w.enqueue_research(1, "foraging"), "world.enqueue_research добавляет foraging")
	t.check(w.remove_from_queue(1, "foraging"), "world.remove_from_queue удаляет foraging")
	t.check(w.enqueue_research(1, "foraging"), "world.enqueue_research снова добавляет foraging")
	t.check(w.cancel_research(1, "foraging"), "world.cancel_research удаляет foraging")
	t.equal(_joined(w.get_research_queue(1)), "", "после алиасов очередь пуста")

	# Ресурсы не уходят в минус, research-очки не участвуют.
	t.check(colony.stock_of("wood") >= 0.0 and colony.stock_of("research") >= 0.0, "склады не отрицательные")
	return t.finish()


# ---------------------------------------------------------------- 5. Перемещение в очереди

static func _test_move_order() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: MOVE_RESEARCH — порядок, смена активной, границы")
	var s: Dictionary = _queue_session()
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	t.check(_start(session, "forestry").get("ok", false), "forestry в очереди")
	t.check(_start(session, "foraging").get("ok", false), "foraging в очереди")
	t.check(_start(session, "agriculture").get("ok", false), "agriculture в очереди")
	w.set_research_progress(1, "forestry", 5.0)
	t.equal(_joined(w.get_research_queue(1)), "forestry,foraging,agriculture", "исходная очередь")

	# Хвост: agriculture вверх на 1 — активная не меняется, прогресс forestry сохраняется.
	var m1: Dictionary = session.commands.execute(Command.make_move_research(1, "agriculture", -1))
	t.check(bool(m1.get("ok", false)), "MOVE_RESEARCH agriculture -1 принят")
	t.equal(_joined(w.get_research_queue(1)), "forestry,agriculture,foraging", "порядок: forestry, agriculture, foraging")
	t.equal(w.active_research(1), "forestry", "активная не сменилась")
	t.near(w.research_progress(1, "forestry"), 5.0, 1e-9, "прогресс активной сохранён при перестановке хвоста")

	# agriculture ещё на 1 вверх — становится активной; прогресс прежней активной сбрасывается.
	var m2: Dictionary = session.commands.execute(Command.make_move_research(1, "agriculture", -1))
	t.check(bool(m2.get("ok", false)), "MOVE_RESEARCH agriculture -1 (наверх) принят")
	t.equal(_joined(w.get_research_queue(1)), "agriculture,forestry,foraging", "порядок: agriculture, forestry, foraging")
	t.equal(w.active_research(1), "agriculture", "новая активная — agriculture")
	t.near(w.research_progress(1, "agriculture"), 0.0, 1e-9, "новая активная стартует с 0")
	t.near(w.research_progress(1, "forestry"), 0.0, 1e-9, "прогресс прежней активной сброшен при смене головы")

	# forestry вниз на 1 — активная не меняется.
	var m3: Dictionary = session.commands.execute(Command.make_move_research(1, "forestry", 1))
	t.check(bool(m3.get("ok", false)), "MOVE_RESEARCH forestry +1 принят")
	t.equal(_joined(w.get_research_queue(1)), "agriculture,foraging,forestry", "порядок: agriculture, foraging, forestry")
	t.equal(w.active_research(1), "agriculture", "активная по-прежнему agriculture")

	# Активную agriculture вниз: активной становится foraging.
	var m4: Dictionary = session.commands.execute(Command.make_move_research(1, "agriculture", 1))
	t.check(bool(m4.get("ok", false)), "MOVE_RESEARCH активной agriculture +1 принят")
	t.equal(_joined(w.get_research_queue(1)), "foraging,agriculture,forestry", "порядок: foraging, agriculture, forestry")
	t.equal(w.active_research(1), "foraging", "новая активная — foraging")
	t.near(w.research_progress(1, "foraging"), 0.0, 1e-9, "новая активная стартует с 0")

	# Границы и отсутствующие.
	var top: Dictionary = session.commands.execute(Command.make_move_research(1, "foraging", -1))
	t.equal(String(top.get("reason", "")), "cannot move", "верхнюю нельзя поднять выше -> cannot move")
	t.equal(_joined(w.get_research_queue(1)), "foraging,agriculture,forestry", "неудачный move не меняет очередь")
	var bottom: Dictionary = session.commands.execute(Command.make_move_research(1, "forestry", 1))
	t.equal(String(bottom.get("reason", "")), "cannot move", "нижнюю нельзя опустить ниже -> cannot move")
	var missing: Dictionary = session.commands.execute(Command.make_move_research(1, "hunting", -1))
	t.equal(String(missing.get("reason", "")), "not in queue", "move отсутствующей -> not in queue")

	# Публичные move_research_up/down и перемещение на несколько позиций.
	t.check(w.move_research_up(1, "forestry"), "world.move_research_up(forestry) поднимает на 1")
	t.equal(_joined(w.get_research_queue(1)), "foraging,forestry,agriculture", "forestry поднята на 1")
	t.check(w.move_research_down(1, "forestry"), "world.move_research_down(forestry) опускает на 1")
	t.equal(_joined(w.get_research_queue(1)), "foraging,agriculture,forestry", "forestry возвращена на 1 вниз")
	# Перемещение активной foraging сразу на 2 вниз -> голова меняется на agriculture.
	var m5: Dictionary = session.commands.execute(Command.make_move_research(1, "foraging", 2))
	t.check(bool(m5.get("ok", false)), "MOVE_RESEARCH foraging +2 принят")
	t.equal(_joined(w.get_research_queue(1)), "agriculture,forestry,foraging", "foraging сдвинута на 2 вниз")
	t.equal(w.active_research(1), "agriculture", "активная сменилась на agriculture")
	t.near(w.research_progress(1, "agriculture"), 0.0, 1e-9, "после смены головы прогресс = 0")
	return t.finish()


# ---------------------------------------------------------------- 6. Хеш, round-trip, команды

static func _test_hash_roundtrip_and_commands() -> bool:
	var t: MiniTest = MiniTest.new("Очередь исследований: state_hash, round-trip и Command.to_dict/from_dict")
	var s1: Dictionary = _queue_session()
	var s2: Dictionary = _queue_session()
	var session1: GameSession = s1["session"] as GameSession
	var session2: GameSession = s2["session"] as GameSession
	var w1: WorldState = s1["world"] as WorldState
	var w2: WorldState = s2["world"] as WorldState
	for sid: GameSession in [session1, session2]:
		sid.commands.execute(Command.make_start_research(1, "forestry"))
		sid.commands.execute(Command.make_start_research(1, "foraging"))
	t.equal(w1.state_hash(), w2.state_hash(), "одинаковые очереди -> одинаковый state_hash")
	t.equal(w1.player_state_hash(1), w2.player_state_hash(1), "player_state_hash игрока 1 совпадает")

	# Изменение порядка меняет хеш; одинаковое изменение снова выравнивает.
	var h_before: int = w1.state_hash()
	var h2_before: int = w2.state_hash()
	session1.commands.execute(Command.make_move_research(1, "foraging", -1))
	t.check(w1.state_hash() != h_before, "перестановка очереди меняет state_hash")
	session2.commands.execute(Command.make_move_research(1, "foraging", -1))
	t.equal(w1.state_hash(), w2.state_hash(), "одинаковая перестановка -> снова одинаковый state_hash")
	t.check(w2.state_hash() != h2_before, "state_hash изменился и у второго мира")

	# research-очки не входят в стоимость и не влияют: очередь с 0 research.
	t.near((s1["colony"] as Colony).stock_of("research"), 0.0, 1e-9, "research-очки на складе не требуются")

	# Round-trip research_to_dict / research_from_dict (сейв/сеть) + state_hash.
	var sd: Dictionary = _queue_session()
	var sdc: GameSession = sd["session"] as GameSession
	var wd: WorldState = sd["world"] as WorldState
	sdc.commands.execute(Command.make_start_research(1, "forestry"))
	sdc.commands.execute(Command.make_start_research(1, "foraging"))
	wd.set_research_progress(1, "forestry", 7.25)
	var saved: Dictionary = wd.research_to_dict(1)
	var h_saved: int = wd.state_hash()
	# Проверки содержимого сейва.
	var saved_q: Array = saved.get("queue", []) as Array
	t.equal(saved_q.size(), 2, "сейв содержит 2 технологии в очереди")
	t.equal(String(saved_q[0]), "forestry", "первая в сейве — forestry")
	t.near(float((saved.get("progress", {}) as Dictionary).get("forestry", 0.0)), 7.25, 1e-9, "сейв содержит прогресс активной 7.25")
	wd.remove_research(1, "forestry")
	wd.remove_research(1, "foraging")
	t.check(wd.state_hash() != h_saved, "очистка очереди меняет state_hash")
	wd.research_from_dict(1, saved)
	t.equal(_joined(wd.get_research_queue(1)), "forestry,foraging", "после from_dict очередь восстановлена")
	t.near(wd.research_progress(1, "forestry"), 7.25, 1e-9, "после from_dict прогресс восстановлен")
	t.equal(wd.state_hash(), h_saved, "round-trip research_to_dict/from_dict возвращает тот же state_hash")

	# Изоляция игроков: очередь игрока 2 не меняет часть хеша игрока 1.
	var s3: Dictionary = _queue_session()
	var s4: Dictionary = _queue_session()
	var session3: GameSession = s3["session"] as GameSession
	var session4: GameSession = s4["session"] as GameSession
	var w3: WorldState = s3["world"] as WorldState
	var w4: WorldState = s4["world"] as WorldState
	# Второй игрок: своя колония с материалами (в обоих мирах одинаково).
	var col_p2: Colony = TestStage5._give_colony(w3, 2)
	var col_p2b: Colony = TestStage5._give_colony(w4, 2)
	col_p2.add_stock("wood", 10.0)
	col_p2b.add_stock("wood", 10.0)
	t.equal(w3.state_hash(), w4.state_hash(), "до действий состояния миров совпадают")
	t.equal(w3.player_state_hash(1), w4.player_state_hash(1), "до действий хеши игрока 1 совпадают")
	var p1_before: int = w3.player_state_hash(1)
	t.check(bool(session3.commands.execute(Command.make_start_research(2, "forestry")).get("ok", false)), "игрок 2 ставит forestry в свою очередь")
	t.equal(_joined(w3.get_research_queue(2)), "forestry", "очередь игрока 2: [forestry]")
	t.equal(w3.player_state_hash(1), p1_before, "очередь игрока 2 не влияет на player_state_hash игрока 1")
	t.check(w3.state_hash() != w4.state_hash(), "очередь игрока 2 входит в общий state_hash")
	t.equal(_joined(w3.get_research_queue(1)), "", "у игрока 1 очередь осталась пустой")

	# Command.to_dict/from_dict для новых research-команд.
	var cmds: Array[Command] = [
		Command.make_cancel_research(1, "forestry"),
		Command.make_remove_research(1, "foraging"),
		Command.make_move_research(1, "agriculture", -1),
		Command.make_move_research_up(1, "forestry"),
		Command.make_move_research_down(1, "foraging"),
	]
	var rt_ok: bool = true
	for c: Command in cmds:
		c.issued_tick = 7
		c.execute_tick = 9
		c.seq = 3
		var back: Command = Command.from_dict(c.to_dict())
		if back.to_dict() != c.to_dict():
			rt_ok = false
			print("    round-trip не совпал: " + c.type)
	t.check(rt_ok, "CANCEL/REMOVE/MOVE_RESEARCH переживают Command.to_dict -> from_dict")
	t.equal(Command.make_cancel_research(1, "forestry").type, Command.CANCEL_RESEARCH, "make_cancel_research -> CANCEL_RESEARCH")
	t.equal(Command.make_remove_research(1, "forestry").type, Command.REMOVE_RESEARCH, "make_remove_research -> REMOVE_RESEARCH")
	t.equal(Command.make_move_research(1, "forestry", 1).type, Command.MOVE_RESEARCH, "make_move_research -> MOVE_RESEARCH")
	t.equal(int(Command.make_move_research(1, "forestry", 1).params.get("delta", 0)), 1, "make_move_research кладёт delta")
	return t.finish()
