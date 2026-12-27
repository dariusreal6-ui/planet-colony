class_name TestResearchEffects
extends RefCounted
## Тесты этапа «исследования влияют на геймплей»:
##  - data/tech_tree.json: 8 базовых + foraging/hunting (10) + tailoring/cuisine (12), ветвление, поля, эффекты, unlocks;
##  - TechnologyEffects: чистые множители/бонусы, независимость игроков, отсутствие мутаций;
##  - реальная интеграция: скорость исследований, добыча дерева/руды, выход фермы,
##    выход/качество мастерской, скорость стройки, завершение исследования forestry
##    со стартовыми 60 очками и последующий бонус к добыче дерева.

static func run_all() -> bool:
	var ok: bool = true
	ok = _test_tech_tree_data() and ok
	ok = _test_effects_pure() and ok
	ok = _test_effects_no_mutation() and ok
	ok = _test_research_speed_real() and ok
	ok = _test_research_completion_forestry() and ok
	ok = _test_gather_bonus_real() and ok
	ok = _test_farm_output_real() and ok
	ok = _test_workshop_bonus_real() and ok
	ok = _test_build_speed_real() and ok
	return ok


# ---------------------------------------------------------------- 1. Данные дерева технологий

static func _test_tech_tree_data() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: дерево технологий, эффекты и unlocks")
	var data: GameData = GameData.get_instance()
	var ids: Array[String] = data.tech_ids()
	t.check(ids.size() >= 13 and ids.size() <= 13, "в дереве 13 технологий (сейчас %d)" % ids.size())
	for legacy: String in ["forestry", "metallurgy", "agriculture", "scholarship", "irrigation", "blacksmithing", "tools", "engineering", "foraging", "hunting", "tailoring", "cuisine", "feasts"]:
		t.check(ids.has(legacy), "существующая технология «%s» сохранена" % legacy)

	var seen_keys: Dictionary = {}
	var branches: int = 0
	var multi_req: int = 0
	var levels: Dictionary = {}
	for tid: String in ids:
		var entry: Dictionary = data.tech_entry(tid)
		var title: String = String(entry.get("title", ""))
		var desc: String = String(entry.get("description", ""))
		t.check(title != "", "%s: есть title" % tid)
		t.check(int(entry.get("level", 0)) >= 1, "%s: level >= 1" % tid)
		t.check(float(entry.get("time", 0.0)) > 0.0, "%s: time > 0" % tid)
		t.check(entry.has("requires") and entry.get("requires") is Array, "%s: requires — массив" % tid)
		t.check(entry.get("unlocks") is Array and not (entry.get("unlocks", []) as Array).is_empty(), "%s: unlocks не пуст" % tid)
		t.check(desc != "" and desc.find("пока без эффекта") < 0, "%s: описание описывает реальный эффект (без «пока без эффекта»)" % tid)

		# Стоимость: только материалы (очки research убраны), все ресурсы существуют.
		var cost: Dictionary = entry.get("cost", {}) as Dictionary
		t.check(not cost.has("research") or float(cost.get("research", 0.0)) <= 0.0, "%s: в стоимости нет research-очков" % tid)
		var res_count: int = 0
		for raw_res: Variant in cost.keys():
			var rid: String = String(raw_res)
			if rid == "research":
				continue
			res_count += 1
			t.check(not data.resource_entry(rid).is_empty() and float(cost[rid]) > 0.0, "%s: ресурс стоимости «%s» существует" % [tid, rid])
		t.check(res_count >= 1, "%s: стоимость содержит хотя бы один материальный ресурс" % tid)

		# Эффекты: непустой словарь, все ключи известны TechnologyEffects, значения числовые.
		var effects: Dictionary = entry.get("effects", {}) as Dictionary
		t.check(not effects.is_empty(), "%s: объявлены effects" % tid)
		for raw_key: Variant in effects.keys():
			var key: String = String(raw_key)
			seen_keys[key] = true
			t.check(TechnologyEffects.MULTIPLIER_KEYS.has(key) or TechnologyEffects.ADDITIVE_KEYS.has(key), "%s: ключ эффекта «%s» поддерживается TechnologyEffects" % [tid, key])
			var value: Variant = effects[raw_key]
			t.check(typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT, "%s: эффект «%s» — число" % [tid, key])
			if TechnologyEffects.MULTIPLIER_KEYS.has(key):
				t.check(float(value) > 0.0, "%s: множитель «%s» > 0" % [tid, key])
			else:
				t.check(float(value) >= 0.0, "%s: бонус «%s» >= 0" % [tid, key])

		# Зависимости: существуют и строго ниже по уровню.
		var lvl: int = int(entry.get("level", 1))
		levels[lvl] = true
		var reqs: Array = entry.get("requires", []) as Array
		if not reqs.is_empty():
			branches += 1
		if reqs.size() >= 2:
			multi_req += 1
		for raw_req: Variant in reqs:
			var req_id: String = String(raw_req)
			t.check(not data.tech_entry(req_id).is_empty(), "%s: требование «%s» существует" % [tid, req_id])
			t.check(int(data.tech_entry(req_id).get("level", 1)) < lvl, "%s: требование «%s» ниже по уровню" % [tid, req_id])

		# unlocks: допустимые префиксы и существующие цели; effect: должен быть в effects этой технологии.
		for raw_u: Variant in (entry.get("unlocks", []) as Array):
			var u: String = String(raw_u)
			if u.begins_with("resource:"):
				t.check(not data.resource_entry(u.trim_prefix("resource:")).is_empty(), "%s: unlock %s существует" % [tid, u])
			elif u.begins_with("recipe:"):
				t.check(not data.recipe_entry(u.trim_prefix("recipe:")).is_empty(), "%s: unlock %s существует" % [tid, u])
			elif u.begins_with("building:"):
				t.check(not data.building_entry(u.trim_prefix("building:")).is_empty(), "%s: unlock %s существует" % [tid, u])
			elif u.begins_with("tech:"):
				t.check(not data.tech_entry(u.trim_prefix("tech:")).is_empty(), "%s: unlock %s существует" % [tid, u])
			elif u.begins_with("effect:"):
				var ekey: String = u.trim_prefix("effect:")
				t.check(effects.has(ekey), "%s: unlock %s ссылается на собственный эффект" % [tid, u])
			else:
				t.check(false, "%s: неизвестный префикс unlock «%s»" % [tid, u])

	# Структура: не менее 3 уровней, ветвление, есть общая технология-развилка и капстоун.
	t.check(levels.size() >= 3, "в дереве минимум 3 уровня (сейчас %d)" % levels.size())
	t.check(branches >= 4, "есть ветвление: минимум 4 технологии с requires (сейчас %d)" % branches)
	t.check(multi_req >= 1, "есть технология, требующая две предыдущие (сейчас %d)" % multi_req)

	# Полный охват эффектов: все заявленные в проверках множители реально используются в дереве.
	for need_key: String in ["wood_yield_mult", "ore_mult", "farm_output_mult", "craft_yield_mult", "craft_quality_bonus", "build_speed_mult", "research_speed_mult", "research_output_mult", "sawmill_output_mult", "forage_yield_mult", "hunt_yield_mult", "leather_yield_mult", "cookhouse_output_mult", "tavern_joy_bonus"]:
		t.check(seen_keys.has(need_key), "в дереве есть эффект «%s»" % need_key)

	# Старт с нулём ресурсов: технологии 1-го уровня должны быть достижимы ручным сбором
	# (дерево, железо, ягоды) и не требовать research-очков или техно-гейтованных ресурсов.
	var gatherable: Array[String] = ["wood", "iron", "berries"]
	var start_options: int = 0
	for tid2: String in ids:
		var e2: Dictionary = data.tech_entry(tid2)
		if int(e2.get("level", 1)) != 1 or not (e2.get("requires", []) as Array).is_empty():
			continue
		var c2: Dictionary = e2.get("cost", {}) as Dictionary
		var reachable: bool = not c2.is_empty() and not c2.has("research")
		for raw_r: Variant in c2.keys():
			if not gatherable.has(String(raw_r)):
				reachable = false
		if reachable:
			start_options += 1
	t.check(start_options >= 3, "с нуля ресурсов ручным сбором достижимы минимум 3 технологии 1-го уровня (сейчас %d)" % start_options)
	t.check(not data.tech_entry("forestry").get("cost", {}).has("research"), "forestry: стоимость без research")
	t.near(float((data.tech_entry("forestry").get("cost", {}) as Dictionary).get("wood", 0.0)), 10.0, 1e-9, "forestry: цена 10 дерева")
	t.equal((data.tech_entry("forestry").get("cost", {}) as Dictionary).size(), 1, "forestry: в стоимости только дерево")
	t.check(not data.tech_entry("forestry").get("description", "").contains("пока без эффекта"), "forestry больше не «задел без эффекта»")
	t.near(float((data.tech_entry("forestry").get("effects", {}) as Dictionary).get("wood_yield_mult", 0.0)), 1.25, 1e-9, "forestry: wood_yield_mult = 1.25")
	return t.finish()


# ---------------------------------------------------------------- 2. Чистые множители TechnologyEffects

static func _test_effects_pure() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: TechnologyEffects — чистые множители и бонусы")
	var data: GameData = GameData.get_instance()
	var w: WorldState = WorldState.new()

	# Без технологий и без мира всё нейтрально.
	t.near(TechnologyEffects.multiplier(w, 1, "wood_yield_mult", data), 1.0, 1e-9, "без технологий wood_yield_mult = 1.0")
	t.near(TechnologyEffects.bonus(w, 1, "craft_quality_bonus", data), 0.0, 1e-9, "без технологий craft_quality_bonus = 0.0")
	t.near(TechnologyEffects.multiplier(null, 1, "ore_mult", data), 1.0, 1e-9, "без мира множитель = 1.0")
	t.near(TechnologyEffects.bonus(null, 1, "craft_quality_bonus", data), 0.0, 1e-9, "без мира бонус = 0.0")
	t.check(not TechnologyEffects.has_effect(w, 1, "forestry", data), "неизученная технология не имеет эффекта")
	t.check(not TechnologyEffects.has_effect(null, 1, "forestry", data), "без мира has_effect = false")

	# forestry: +25% дерева, +15% лесопилки; руда/стройка/наука не затронуты.
	w.unlock_tech("forestry", 1)
	t.check(TechnologyEffects.has_effect(w, 1, "forestry", data), "после unlock has_effect(forestry) = true")
	t.near(TechnologyEffects.wood_yield_mult(w, 1, data), 1.25, 1e-9, "forestry: wood_yield_mult = 1.25")
	t.near(TechnologyEffects.gather_mult(w, 1, "wood", data), 1.25, 1e-9, "forestry: gather_mult(wood) = 1.25")
	t.near(TechnologyEffects.gather_mult(w, 1, "iron", data), 1.0, 1e-9, "forestry не влияет на железо")
	t.near(TechnologyEffects.multiplier(w, 1, "sawmill_output_mult", data), 1.15, 1e-9, "forestry: sawmill_output_mult = 1.15")
	t.check(not data.recipe_entry("saw_planks").is_empty(), "рецепт saw_planks существует (лесопилка economy-dev)")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "saw_planks", data), 1.15, 1e-9, "forestry: выход рецепта saw_planks = ×1.15")
	t.near(TechnologyEffects.recipe_quality_bonus(w, 1, "saw_planks", data), 0.0, 1e-9, "лесопилка не получает бонус качества мастерской")
	t.near(TechnologyEffects.build_speed_mult(w, 1, data), 1.0, 1e-9, "forestry не ускоряет стройку")
	t.near(TechnologyEffects.research_speed_mult(w, 1, data), 1.0, 1e-9, "forestry не ускоряет науку")
	t.near(TechnologyEffects.wood_yield_mult(w, 2, data), 1.0, 1e-9, "эффект forestry не действует на игрока 2")
	t.check(not TechnologyEffects.has_effect(w, 2, "forestry", data), "у игрока 2 forestry не изучена")

	# metallurgy: +15% руды (iron/metal/coal), но не дерева.
	w.unlock_tech("metallurgy", 1)
	t.near(TechnologyEffects.ore_mult(w, 1, data), 1.15, 1e-9, "metallurgy: ore_mult = 1.15")
	for ore_id: String in ["iron", "metal", "coal"]:
		t.near(TechnologyEffects.gather_mult(w, 1, ore_id, data), 1.15, 1e-9, "metallurgy: gather_mult(%s) = 1.15" % ore_id)
	t.near(TechnologyEffects.gather_mult(w, 1, "wood", data), 1.25, 1e-9, "metallurgy не отменяет бонус forestry к дереву")
	t.near(TechnologyEffects.gather_mult(w, 1, "food", data), 1.0, 1e-9, "gather_mult(food) = 1.0")

	# agriculture: +25% еды; применяется к рецепту фермы, но не к другим.
	w.unlock_tech("agriculture", 1)
	t.near(TechnologyEffects.farm_output_mult(w, 1, data), 1.25, 1e-9, "agriculture: farm_output_mult = 1.25")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "grow_food", data), 1.25, 1e-9, "agriculture: выход grow_food = ×1.25")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "planks", data), 1.0, 1e-9, "agriculture не влияет на доски")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "research_report", data), 1.0, 1e-9, "agriculture не влияет на отчёты")
	t.near(TechnologyEffects.recipe_quality_bonus(w, 1, "grow_food", data), 0.0, 1e-9, "бонус качества не действует на ферму")

	# irrigation поверх agriculture: множители перемножаются 1.25 × 1.25 = 1.5625.
	w.unlock_tech("irrigation", 1)
	t.near(TechnologyEffects.farm_output_mult(w, 1, data), 1.5625, 1e-9, "agriculture + irrigation: farm_output_mult = 1.5625")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "grow_food", data), 1.5625, 1e-9, "agriculture + irrigation: выход grow_food = ×1.5625")

	# scholarship: +25% скорость науки и +10% выход отчётов.
	w.unlock_tech("scholarship", 1)
	t.near(TechnologyEffects.research_speed_mult(w, 1, data), 1.25, 1e-9, "scholarship: research_speed_mult = 1.25")
	t.near(TechnologyEffects.research_output_mult(w, 1, data), 1.10, 1e-9, "scholarship: research_output_mult = 1.10")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "research_report", data), 1.10, 1e-9, "scholarship: выход research_report = ×1.10")

	# blacksmithing: аддитивный бонус качества только для мастерской.
	w.unlock_tech("blacksmithing", 1)
	t.near(TechnologyEffects.craft_quality_bonus(w, 1, data), 0.10, 1e-9, "blacksmithing: craft_quality_bonus = +0.10")
	t.near(TechnologyEffects.recipe_quality_bonus(w, 1, "planks", data), 0.10, 1e-9, "blacksmithing: качество плавки/досок мастерской +0.10")
	t.near(TechnologyEffects.recipe_quality_bonus(w, 1, "grow_food", data), 0.0, 1e-9, "blacksmithing не повышает качество еды")
	t.near(TechnologyEffects.recipe_quality_bonus(w, 1, "research_report", data), 0.0, 1e-9, "blacksmithing не повышает качество отчётов")
	t.near(TechnologyEffects.craft_yield_mult(w, 1, data), 1.0, 1e-9, "blacksmithing сам по себе не меняет craft_yield_mult")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "planks", data), 1.0, 1e-9, "blacksmithing сам по себе не меняет выход досок")

	# tools: +10% выход мастерской, +15% стройка.
	w.unlock_tech("tools", 1)
	t.near(TechnologyEffects.craft_yield_mult(w, 1, data), 1.10, 1e-9, "tools: craft_yield_mult = 1.10")
	t.near(TechnologyEffects.build_speed_mult(w, 1, data), 1.15, 1e-9, "tools: build_speed_mult = 1.15")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "planks", data), 1.10, 1e-9, "tools: выход planks = ×1.10")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "iron_ingot", data), 1.10, 1e-9, "tools: выход iron_ingot = ×1.10")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "grow_food", data), 1.5625, 1e-9, "tools не отменяет бонус фермы")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "research_report", data), 1.10, 1e-9, "tools не отменяет бонус отчётов")

	# engineering (tools + scholarship): стройка 1.15×1.20, наука 1.25×1.15.
	w.unlock_tech("engineering", 1)
	t.near(TechnologyEffects.build_speed_mult(w, 1, data), 1.38, 1e-9, "tools + engineering: build_speed_mult = 1.38")
	t.near(TechnologyEffects.research_speed_mult(w, 1, data), 1.4375, 1e-9, "scholarship + engineering: research_speed_mult = 1.4375")
	t.near(TechnologyEffects.craft_yield_mult(w, 1, data), 1.10, 1e-9, "engineering не дублирует craft_yield_mult")

	# Порядок изучения не влияет на результат (детерминизм).
	var w2: WorldState = WorldState.new()
	for tid_rev: String in ["engineering", "tools", "blacksmithing", "scholarship", "irrigation", "agriculture", "metallurgy", "forestry"]:
		if not data.tech_entry(tid_rev).is_empty():
			w2.unlock_tech(tid_rev, 1)
	t.near(TechnologyEffects.build_speed_mult(w2, 1, data), TechnologyEffects.build_speed_mult(w, 1, data), 1e-9, "порядок unlock не влияет на build_speed_mult")
	t.near(TechnologyEffects.farm_output_mult(w2, 1, data), TechnologyEffects.farm_output_mult(w, 1, data), 1e-9, "порядок unlock не влияет на farm_output_mult")
	t.near(TechnologyEffects.research_speed_mult(w2, 1, data), TechnologyEffects.research_speed_mult(w, 1, data), 1e-9, "порядок unlock не влияет на research_speed_mult")

	# Неизвестный ключ/технология нейтральны.
	t.near(TechnologyEffects.multiplier(w, 1, "unknown_key", data), 1.0, 1e-9, "неизвестный ключ -> 1.0")
	t.near(TechnologyEffects.bonus(w, 1, "unknown_key", data), 0.0, 1e-9, "неизвестный бонус -> 0.0")
	t.check(not TechnologyEffects.has_effect(w, 1, "no_such_tech", data), "несуществующая технология -> has_effect = false")

	# Подписи для UI (используются в colony_management_panel._unlocks_text).
	t.equal(TechnologyEffects.unlock_effect_text(data.tech_entry("agriculture"), "farm_output_mult"), "выход еды на ферме +25%", "подпись unlock effect:farm_output_mult для земледелия")
	t.check(TechnologyEffects.effect_text("research_speed_mult", 1.25).find("+25%") >= 0, "подпись research_speed_mult содержит +25%")
	t.equal(TechnologyEffects.effect_text("craft_quality_bonus", 0.10), "качество изделий мастерской +0.10", "подпись аддитивного бонуса качества")
	return t.finish()


# ---------------------------------------------------------------- 3. Эффекты не меняют мир

static func _test_effects_no_mutation() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: чтение эффектов не меняет WorldState")
	var data: GameData = GameData.get_instance()
	var w: WorldState = WorldState.new()
	w.unlock_tech("forestry", 1)
	w.unlock_tech("tools", 1)
	w.unlock_tech("agriculture", 1)
	var techs_before: Dictionary = w.techs.duplicate(true)
	var hash_before: int = w.state_hash()
	# Много раз дёргаем все функции.
	for i: int in range(5):
		TechnologyEffects.has_effect(w, 1, "forestry", data)
		TechnologyEffects.multiplier(w, 1, "wood_yield_mult", data)
		TechnologyEffects.bonus(w, 1, "craft_quality_bonus", data)
		TechnologyEffects.wood_yield_mult(w, 1, data)
		TechnologyEffects.ore_mult(w, 1, data)
		TechnologyEffects.farm_output_mult(w, 1, data)
		TechnologyEffects.craft_yield_mult(w, 1, data)
		TechnologyEffects.craft_quality_bonus(w, 1, data)
		TechnologyEffects.build_speed_mult(w, 1, data)
		TechnologyEffects.research_speed_mult(w, 1, data)
		TechnologyEffects.research_output_mult(w, 1, data)
		TechnologyEffects.gather_mult(w, 1, "wood", data)
		TechnologyEffects.gather_mult(w, 1, "iron", data)
		TechnologyEffects.recipe_output_mult(w, 1, "grow_food", data)
		TechnologyEffects.recipe_output_mult(w, 1, "planks", data)
		TechnologyEffects.recipe_quality_bonus(w, 1, "planks", data)
	t.equal(w.state_hash(), hash_before, "state_hash не изменился от чтения эффектов")
	t.equal(WorldState.canonical(w.techs.get(1, {}) as Dictionary), WorldState.canonical(techs_before.get(1, {}) as Dictionary), "techs игрока 1 не изменились от чтения эффектов")
	t.equal(w.techs.size(), 1, "techs не получил лишних игроков")
	t.equal((w.techs.get(1, {}) as Dictionary).size(), 3, "набор изученных технологий игрока 1 не изменился")
	# Чтение эффектов для игрока 2 не создаёт ему запись в techs (только явный has_tech).
	var w3: WorldState = WorldState.new()
	TechnologyEffects.wood_yield_mult(w3, 2, data)
	t.check(not w3.techs.has(2) or (w3.techs[2] as Dictionary).is_empty(), "чтение эффектов для игрока 2 не открывает ему технологии")
	return t.finish()


# ---------------------------------------------------------------- 4. Реальная скорость исследований

## Мир для проверки науки: колония с материалами (без research-очков), центр, работник-интеллектуал.
static func _make_research_session(with_scholarship: bool) -> Dictionary:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	colony.add_stock("wood", 60.0)
	colony.add_stock("iron", 20.0)
	colony.add_stock("berries", 20.0)
	colony.add_stock("food", 100.0)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"intellectual": 2})
	var center: Building = w.add_building(colony, "research_center", 0, Vector2i(4, 3), 0.0)
	center.recipe_id = "research_report"
	TestBehavior._step_at_hour(session, 8)
	worker.clear_orders()
	worker.order_kind = Unit.ORDER_PRODUCE
	worker.order_task_id = center.id
	worker.order_cell = center.cell
	worker.auto_order = false
	if with_scholarship:
		w.unlock_tech("scholarship", 1)
	return {"session": session, "world": w, "colony": colony, "worker": worker, "center": center}


static func _test_research_speed_real() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: «Письменность» реально ускоряет изучение (ResearchSystem)")
	var data: GameData = GameData.get_instance()
	var rs: ResearchSystem = ResearchSystem.new(data)
	var a: Dictionary = _make_research_session(true)
	var b: Dictionary = _make_research_session(false)
	var wa: WorldState = a["world"] as WorldState
	var wb: WorldState = b["world"] as WorldState
	var sa: GameSession = a["session"] as GameSession
	var sb: GameSession = b["session"] as GameSession
	t.near(rs._research_rate(wb, 1), 0.5, 1e-9, "базовая скорость центра: 0.5 research/с (1 работник)")
	t.near(rs._research_rate(wa, 1), 0.625, 1e-9, "со «Письменностью» скорость центра: 0.625 research/с")

	var start_a: Dictionary = sa.commands.execute(Command.make_start_research(1, "metallurgy"))
	var start_b: Dictionary = sb.commands.execute(Command.make_start_research(1, "metallurgy"))
	t.check(bool(start_a.get("ok", false)), "A: START_RESEARCH metallurgy принят")
	t.check(bool(start_b.get("ok", false)), "B: START_RESEARCH metallurgy принят")
	for i: int in range(20):
		sa.sim.step(0.1)
		sb.sim.step(0.1)
	var pa: float = wa.research_progress(1, "metallurgy")
	var pb: float = wb.research_progress(1, "metallurgy")
	t.check(pb > 0.0, "без бонуса прогресс идёт: %.3f с" % pb)
	t.check(pa > pb, "с «Письменностью» прогресс больше: %.3f > %.3f" % [pa, pb])
	t.near(pa, pb * 1.25, 1e-3, "прогресс растёт ровно в 1.25 раза (%.3f vs %.3f)" % [pa, pb])
	t.check(not wa.has_tech("metallurgy", 1) and not wb.has_tech("metallurgy", 1), "за 2 с технология ещё не завершена — сравниваем именно скорость")
	t.near(TechnologyEffects.research_speed_mult(wa, 1, data), 1.25, 1e-9, "у A действует research_speed_mult = 1.25")
	t.near(TechnologyEffects.research_speed_mult(wb, 1, data), 1.0, 1e-9, "у B research_speed_mult = 1.0")
	return t.finish()


## Реальный цикл: START_RESEARCH forestry (10 wood, без research) →
## прогресс от работника центра → технология открыта → бонус к добыче дерева.
static func _test_research_completion_forestry() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: forestry изучается за 10 дерева (без research) и даёт бонус к дереву")
	var data: GameData = GameData.get_instance()
	var s: Dictionary = _make_research_session(false)
	var session: GameSession = s["session"] as GameSession
	var w: WorldState = s["world"] as WorldState
	var colony: Colony = s["colony"] as Colony
	var center: Building = s["center"] as Building
	var wood_before: float = colony.stock_of("wood")
	var started: Dictionary = session.commands.execute(Command.make_start_research(1, "forestry"))
	t.check(bool(started.get("ok", false)), "START_RESEARCH forestry принят за 10 дерева (стартовые research-очки не нужны)")
	t.equal(w.active_research(1), "forestry", "forestry стала активным исследованием")
	t.near(colony.stock_of("wood"), wood_before - 10.0, 1e-3, "списано 10 дерева")
	t.near(colony.stock_of("research"), 0.0, 1e-9, "research-очки не списывались и не требовались")
	t.near(TechnologyEffects.wood_yield_mult(w, 1, data), 1.0, 1e-9, "до завершения бонуса к дереву нет")

	var guard: int = 0
	while not w.has_tech("forestry", 1) and guard < 3000:
		session.sim.step(0.1)
		guard += 1
	t.check(w.has_tech("forestry", 1), "forestry изучена трудом работника центра (за %d тиков)" % guard)
	t.equal(w.active_research(1), "", "после изучения активное исследование очищено")
	t.near(TechnologyEffects.wood_yield_mult(w, 1, data), 1.25, 1e-9, "после изучения forestry: wood_yield_mult = 1.25")
	t.check(TechnologyEffects.has_effect(w, 1, "forestry", data), "has_effect(forestry) = true после изучения")
	t.check(center.complete, "центр остался цел")
	return t.finish()


# ---------------------------------------------------------------- 5. Реальная добыча

static func _gather_once(resource_id: String, techs: Array[String]) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	var sector: Sector = w.get_sector(0)
	var cell: SectorCell = sector.cell_at(4, 3)
	cell.resource = resource_id
	cell.amount = 1000.0
	cell.max_amount = 1000.0
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 4})
	worker.order_kind = Unit.ORDER_GATHER
	worker.order_cell = Vector2i(4, 3)
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var gather: GatherSystem = GatherSystem.new(data)
	gather.tick(w, 1.0)
	return colony.stock_of(resource_id)


## Лесной цикл: рубка в руки -> перенос на склад. Возвращает прогресс рубки за первый тик,
## накопленное дерево на складе за ticks тиков и груз в руках.
static func _wood_probe(techs: Array[String], ticks: int) -> Dictionary:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	var sector: Sector = w.get_sector(0)
	var cell: SectorCell = sector.cell_at(4, 3)
	cell.resource = "wood"
	cell.amount = 1000.0
	cell.max_amount = 1000.0
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"mining": 4})
	worker.order_kind = Unit.ORDER_GATHER
	worker.order_cell = Vector2i(4, 3)
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var gather: GatherSystem = GatherSystem.new(data)
	var first_progress: float = 0.0
	for i: int in range(ticks):
		gather.tick(w, 0.1)
		if i == 0:
			first_progress = worker.chop_progress + float(worker.carry_amount)
	return {"progress": first_progress, "stock": colony.stock_of("wood"), "carry": worker.carry_amount}


## Рудник: шахтёр внутри рудника копит дробный прогресс добычи (без целых единиц за тик).
static func _mine_probe(techs: Array[String]) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	var sector: Sector = w.get_sector(0)
	var cell: SectorCell = sector.cell_at(4, 3)
	cell.resource = "iron"
	cell.amount = 100.0
	cell.max_amount = 100.0
	var mine: Building = w.add_building(colony, "mine", 0, Vector2i(4, 3), 0.0)
	mine.complete = true
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 3), {"mining": 1})
	worker.order_kind = Unit.ORDER_MINE
	worker.order_task_id = mine.id
	worker.order_cell = mine.cell
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var gather: GatherSystem = GatherSystem.new(data)
	gather.tick(w, 0.5)
	return mine.recipe_progress


static func _test_gather_bonus_real() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: бонус к добыче дерева/руды реально работает (GatherSystem)")
	var data: GameData = GameData.get_instance()

	# Лесной цикл: рубка идёт быстрее, за 420 тиков на склад доставлено ровно в 1.25 раза больше.
	var base_w: Dictionary = _wood_probe([], 420)
	var forest_w: Dictionary = _wood_probe(["forestry"], 420)
	t.check(float(base_w["progress"]) > 0.0, "без технологий рубка идёт: прогресс %.3f" % float(base_w["progress"]))
	t.near(float(forest_w["progress"]), float(base_w["progress"]) * 1.25, 1e-6, "forestry: скорость рубки ×1.25 (%.3f -> %.3f)" % [float(base_w["progress"]), float(forest_w["progress"])])
	t.check(float(base_w["stock"]) > 0.0, "лесной цикл доставляет дерево на склад: %.1f" % float(base_w["stock"]))
	t.near(float(forest_w["stock"]), float(base_w["stock"]) * 1.25, 1e-6, "forestry: доставлено дерева ×1.25 (%.1f -> %.1f за 42 с)" % [float(base_w["stock"]), float(forest_w["stock"])])

	var base_iron: float = _gather_once("iron", [])
	var met_iron: float = _gather_once("iron", ["metallurgy"])
	t.check(base_iron > 0.0, "без технологий железо добывается: %.3f" % base_iron)
	t.near(met_iron, base_iron * 1.15, 1e-6, "metallurgy: добыча руды ×1.15 (%.3f -> %.3f)" % [base_iron, met_iron])

	# Чужая технология не помогает: forestry не ускоряет добычу руды.
	var forest_iron: float = _gather_once("iron", ["forestry"])
	t.near(forest_iron, base_iron, 1e-6, "forestry не влияет на добычу железа")

	# Рудник (_mine_one): metallurgy ускоряет добычу руды шахтёром в руднике.
	var base_mine: float = _mine_probe([])
	var met_mine: float = _mine_probe(["metallurgy"])
	t.check(base_mine > 0.0, "без технологий шахтёр добывает руду в руднике: %.3f" % base_mine)
	t.near(met_mine, base_mine * 1.15, 1e-6, "metallurgy: добыча в руднике ×1.15 (%.3f -> %.3f)" % [base_mine, met_mine])
	return t.finish()


# ---------------------------------------------------------------- 6. Реальный выход фермы

static func _farm_food(techs: Array[String], ticks: int = 100) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"plants": 3})
	var farm: Building = w.add_building(colony, "farm", 0, Vector2i(4, 3), 0.0)
	farm.complete = true
	worker.order_kind = Unit.ORDER_PRODUCE
	worker.order_task_id = farm.id
	worker.order_cell = farm.cell
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var prod: ProductionSystem = ProductionSystem.new(data)
	for i: int in range(ticks):
		prod.tick(w, 0.1)
	return colony.stock_of("food")


static func _test_farm_output_real() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: земледелие/ирригация реально повышают выход фермы (ProductionSystem)")
	var data: GameData = GameData.get_instance()
	t.equal(String(data.recipe_entry("grow_food").get("building", "")), "farm", "рецепт grow_food относится к ферме")
	var base: float = _farm_food([])
	var agr: float = _farm_food(["agriculture"])
	var irr: float = _farm_food(["agriculture", "irrigation"])
	t.check(base > 0.0, "без технологий ферма производит еду: %.3f" % base)
	t.near(agr, base * 1.25, 1e-6, "agriculture: выход фермы ×1.25 (%.3f -> %.3f)" % [base, agr])
	t.near(irr, base * 1.5625, 1e-6, "agriculture + irrigation: выход фермы ×1.5625 (%.3f -> %.3f)" % [base, irr])
	# Технология без эффекта на ферму не должна ничего менять.
	var other: float = _farm_food(["forestry"])
	t.near(other, base, 1e-6, "forestry не меняет выход фермы")
	return t.finish()


# ---------------------------------------------------------------- 7. Реальный выход/качество мастерской

static func _workshop_planks(techs: Array[String], ticks: int = 400) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	colony.add_stock("wood", 200.0)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 5})
	var shop: Building = w.add_building(colony, "workshop", 0, Vector2i(4, 3), 0.0)
	shop.complete = true
	shop.recipe_id = "planks"
	worker.order_kind = Unit.ORDER_PRODUCE
	worker.order_task_id = shop.id
	worker.order_cell = shop.cell
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var prod: ProductionSystem = ProductionSystem.new(data)
	for i: int in range(ticks):
		prod.tick(w, 0.1)
	return colony.stock_of("planks")


static func _test_workshop_bonus_real() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: инструменты и кузнечное дело влияют на мастерскую (ProductionSystem)")
	var data: GameData = GameData.get_instance()
	var base: float = _workshop_planks([])
	var tools: float = _workshop_planks(["metallurgy", "tools"])
	var smith: float = _workshop_planks(["metallurgy", "blacksmithing"])
	t.check(base > 0.0, "без технологий мастерская делает доски: %.3f" % base)
	t.near(tools, base * 1.10, 1e-5, "tools: выход мастерской ×1.10 (%.3f -> %.3f)" % [base, tools])
	# blacksmithing: +0.10 к качеству при базовом качестве 1.20 (навык 5) => 1.30/1.20.
	t.near(smith, base * (1.30 / 1.20), 1e-5, "blacksmithing: качество изделий +0.10 (%.3f -> %.3f)" % [base, smith])
	# Та же выборка брака (один seed): сравнение честное — меняется только выход.
	var qw: WorldState = WorldState.new()
	qw.unlock_tech("blacksmithing", 1)
	t.near(TechnologyEffects.recipe_quality_bonus(qw, 1, "planks", data), 0.10, 1e-9, "бонус качества применяется к рецепту мастерской")
	return t.finish()


# ---------------------------------------------------------------- 8. Реальная скорость стройки

static func _build_work(techs: Array[String]) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var colony: Colony = TestStage5._give_colony(w)
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"construction": 2})
	var task: WorkTask = w.add_work_task(WorkTask.CONSTRUCT, colony.id, Vector2i(4, 3), 100.0, null, 0, 1)
	worker.order_kind = Unit.ORDER_BUILD
	worker.order_task_id = task.id
	worker.order_cell = task.cell
	worker.auto_order = false
	for tid: String in techs:
		w.unlock_tech(tid, 1)
	var cons: ConstructionSystem = ConstructionSystem.new(data)
	cons.tick(w, 1.0)
	return task.work_done


static func _test_build_speed_real() -> bool:
	var t: MiniTest = MiniTest.new("Исследования: инструменты/инженерия реально ускоряют стройку (ConstructionSystem)")
	var base: float = _build_work([])
	var tools: float = _build_work(["metallurgy", "tools"])
	var eng: float = _build_work(["metallurgy", "tools", "scholarship", "engineering"])
	t.check(base > 0.0, "без технологий стройка идёт: %.3f работы/с" % base)
	t.near(tools, base * 1.15, 1e-6, "tools: стройка ×1.15 (%.3f -> %.3f)" % [base, tools])
	t.near(eng, base * 1.38, 1e-6, "tools + engineering: стройка ×1.38 (%.3f -> %.3f)" % [base, eng])
	return t.finish()
