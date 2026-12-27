extends RefCounted
## Тесты поздней экономики (следующий слой после content):
##  - инструменты/снаряжение: рецепты кирки, топора лесоруба, шахтёрского шлема,
##    рабочих сапог и железного шлема; слот footwear; реальный бонус топора к рубке;
##    автоэкипировка и ручной EQUIP/UNEQUIP, численная проверка Unit.stats/woodcut_mult;
##  - таверна `tavern`: BUILD-гейт feasts, рецепты tavern_feast и brew_mead;
##  - еда/радость: hearty_meal и berry_mead реально потребляются NeedsSystem,
##    дают food_value/joy_bonus; «Пиршество» усиливает радость ×1.5;
##  - технология feasts: уровень 3, requires cuisine+scholarship, стоимость, unlocks, эффект;
##  - UI: 11 карточек строительства (таверна), глиф, панель колонии, счётчики древа.

const BuildMenuScript = preload("res://scripts/ui/build_menu.gd")
const ManagementPanelScript = preload("res://scripts/ui/colony_management_panel.gd")
const GlyphScript = preload("res://scripts/ui/hud_building_glyph.gd")


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_data_and_ui() and ok
	ok = _test_feasts_research_and_effects() and ok
	ok = _test_tavern_build_gate() and ok
	ok = _test_tavern_production() and ok
	ok = _test_meals_and_joy() and ok
	ok = _test_wood_axe_and_pickaxe_cycle() and ok
	ok = _test_boots_and_helmets() and ok
	ok = _test_woodcut_real_bonus() and ok
	return ok


# ---------------------------------------------------------------- 1. Данные и UI

static func _test_data_and_ui() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: данные предметов, рецептов, таверны, feasts и UI")
	var data: GameData = GameData.get_instance()
	t.equal(data.item_ids().size(), 9, "9 предметов в items.json (6 прежних + 3 новых)")
	t.equal(data.recipe_ids().size(), 32, "32 рецепта в recipes.json (22 прежних + 10 обменного пункта)")
	t.equal(data.building_ids().size(), 14, "14 зданий в buildings.json (11 прежних + склад, ратуша, обменный пункт)")
	t.equal(data.tech_ids().size(), 13, "13 технологий в tech_tree.json")

	# --- Новые предметы
	var axe: Dictionary = data.item_entry("wood_axe")
	t.equal(String(axe.get("slot", "")), "tool", "wood_axe: слот tool")
	t.near(float((axe.get("modifiers", {}) as Dictionary).get("woodcut_mult", 0.0)), 1.25, 1e-9, "wood_axe: woodcut_mult = 1.25 (+25% к рубке)")
	t.near(float((axe.get("modifiers", {}) as Dictionary).get("work_speed", -1.0)), 0.0, 1e-9, "wood_axe не даёт общего work_speed (бонус только к рубке)")
	t.check(bool(axe.get("auto_equip", false)), "wood_axe: auto_equip = true")
	var boots: Dictionary = data.item_entry("work_boots")
	t.equal(String(boots.get("slot", "")), "footwear", "work_boots: новый слот footwear")
	t.near(float((boots.get("modifiers", {}) as Dictionary).get("armor", 0.0)), 1.0, 1e-9, "work_boots: +1 броня")
	t.near(float((boots.get("modifiers", {}) as Dictionary).get("work_speed", 0.0)), 0.10, 1e-9, "work_boots: +10% к скорости работы")
	t.check(bool(boots.get("auto_equip", false)), "work_boots: auto_equip = true")
	var ihelm: Dictionary = data.item_entry("iron_helmet")
	t.equal(String(ihelm.get("slot", "")), "headwear", "iron_helmet: слот headwear")
	t.near(float((ihelm.get("modifiers", {}) as Dictionary).get("armor", 0.0)), 2.0, 1e-9, "iron_helmet: +2 брони")
	t.check(bool(ihelm.get("auto_equip", false)), "iron_helmet: auto_equip = true")
	t.check(bool(data.item_entry("pickaxe").get("auto_equip", false)), "pickaxe: auto_equip = true (теперь куётся по рецепту)")
	t.check(bool(data.item_entry("mining_helmet").get("auto_equip", false)), "mining_helmet: auto_equip = true (теперь шьётся по рецепту)")
	t.check(Unit.EQUIP_SLOTS.has("footwear"), "Unit.EQUIP_SLOTS поддерживает footwear")
	var fresh_unit: Unit = Unit.new()
	t.check(fresh_unit.equipment.has("footwear"), "equipment по умолчанию содержит слот footwear")
	t.equal(fresh_unit.item_in_slot("footwear"), "", "слот footwear по умолчанию пуст")
	for it_id: String in ["wood_axe", "work_boots", "iron_helmet"]:
		t.check(not data.resource_entry(it_id).is_empty(), "ресурс %s описан в resources.json" % it_id)
		t.check(String(data.resource_entry(it_id).get("title", "")) != "", "у %s есть название" % it_id)

	# --- Новые рецепты
	var r_axe: Dictionary = data.recipe_entry("craft_wood_axe")
	t.equal(String(r_axe.get("building", "")), "workshop", "craft_wood_axe — мастерская")
	t.equal(String(r_axe.get("requires_tech", "")), "tools", "craft_wood_axe требует tools")
	t.near(float((r_axe.get("input", {}) as Dictionary).get("iron_ingot", 0.0)), 2.0, 1e-9, "топор: 2 слитка")
	t.near(float((r_axe.get("input", {}) as Dictionary).get("planks", 0.0)), 2.0, 1e-9, "топор: 2 доски")
	t.near(float((r_axe.get("output", {}) as Dictionary).get("wood_axe", 0.0)), 1.0, 1e-9, "топор: 1 предмет")
	t.equal(data.requires_skill(r_axe), "crafting", "craft_wood_axe требует crafting")
	t.check(float(r_axe.get("time", 0.0)) >= 5.0 and float(r_axe.get("time", 0.0)) <= 8.0, "топор: время 5–8 с")

	var r_pick: Dictionary = data.recipe_entry("craft_pickaxe")
	t.equal(String(r_pick.get("building", "")), "workshop", "craft_pickaxe — мастерская")
	t.equal(String(r_pick.get("requires_tech", "")), "tools", "craft_pickaxe требует tools")
	t.near(float((r_pick.get("input", {}) as Dictionary).get("iron_ingot", 0.0)), 1.0, 1e-9, "кирка: 1 слиток")
	t.near(float((r_pick.get("input", {}) as Dictionary).get("planks", 0.0)), 1.0, 1e-9, "кирка: 1 доска")
	t.near(float((r_pick.get("output", {}) as Dictionary).get("pickaxe", 0.0)), 1.0, 1e-9, "кирка: 1 предмет")

	var r_mhelm: Dictionary = data.recipe_entry("craft_mining_helmet")
	t.equal(String(r_mhelm.get("building", "")), "workshop", "craft_mining_helmet — мастерская")
	t.equal(String(r_mhelm.get("requires_tech", "")), "tailoring", "craft_mining_helmet требует tailoring")
	t.near(float((r_mhelm.get("input", {}) as Dictionary).get("leather", 0.0)), 2.0, 1e-9, "шахтёрский шлем: 2 кожи")
	t.near(float((r_mhelm.get("input", {}) as Dictionary).get("planks", 0.0)), 1.0, 1e-9, "шахтёрский шлем: 1 доска")
	t.near(float((r_mhelm.get("output", {}) as Dictionary).get("mining_helmet", 0.0)), 1.0, 1e-9, "шахтёрский шлем: 1 предмет")

	var r_boots: Dictionary = data.recipe_entry("craft_work_boots")
	t.equal(String(r_boots.get("building", "")), "tailor", "craft_work_boots — кожевенная мастерская")
	t.equal(String(r_boots.get("requires_tech", "")), "tailoring", "craft_work_boots требует tailoring")
	t.near(float((r_boots.get("input", {}) as Dictionary).get("leather", 0.0)), 2.0, 1e-9, "сапоги: 2 кожи")
	t.near(float((r_boots.get("input", {}) as Dictionary).get("planks", 0.0)), 1.0, 1e-9, "сапоги: 1 доска")
	t.near(float((r_boots.get("output", {}) as Dictionary).get("work_boots", 0.0)), 1.0, 1e-9, "сапоги: 1 предмет")

	var r_ihelm: Dictionary = data.recipe_entry("craft_iron_helmet")
	t.equal(String(r_ihelm.get("building", "")), "workshop", "craft_iron_helmet — мастерская")
	t.equal(String(r_ihelm.get("requires_tech", "")), "blacksmithing", "craft_iron_helmet требует blacksmithing")
	t.near(float((r_ihelm.get("input", {}) as Dictionary).get("iron_ingot", 0.0)), 2.0, 1e-9, "железный шлем: 2 слитка")
	t.near(float((r_ihelm.get("input", {}) as Dictionary).get("planks", 0.0)), 1.0, 1e-9, "железный шлем: 1 доска")
	t.near(float((r_ihelm.get("output", {}) as Dictionary).get("iron_helmet", 0.0)), 1.0, 1e-9, "железный шлем: 1 предмет")

	var r_feast: Dictionary = data.recipe_entry("tavern_feast")
	t.equal(String(r_feast.get("building", "")), "tavern", "tavern_feast — таверна")
	t.equal(String(r_feast.get("requires_tech", "")), "feasts", "tavern_feast требует feasts")
	t.equal(data.requires_skill(r_feast), "cooking", "tavern_feast требует cooking")
	t.near(float((r_feast.get("input", {}) as Dictionary).get("food", 0.0)), 3.0, 1e-9, "рагу таверны: 3 еды")
	t.near(float((r_feast.get("input", {}) as Dictionary).get("meat", 0.0)), 2.0, 1e-9, "рагу таверны: 2 мяса")
	t.near(float((r_feast.get("input", {}) as Dictionary).get("berries", 0.0)), 2.0, 1e-9, "рагу таверны: 2 ягоды")
	t.near(float((r_feast.get("output", {}) as Dictionary).get("hearty_meal", 0.0)), 2.0, 1e-9, "рагу таверны: 2 сытных жарких")
	t.near(float(r_feast.get("time", 0.0)), 6.0, 1e-9, "рагу таверны: 6 с")

	var r_mead: Dictionary = data.recipe_entry("brew_mead")
	t.equal(String(r_mead.get("building", "")), "tavern", "brew_mead — таверна")
	t.equal(String(r_mead.get("requires_tech", "")), "feasts", "brew_mead требует feasts")
	t.near(float((r_mead.get("input", {}) as Dictionary).get("berries", 0.0)), 3.0, 1e-9, "медовуха: 3 ягоды")
	t.near(float((r_mead.get("input", {}) as Dictionary).get("food", 0.0)), 1.0, 1e-9, "медовуха: 1 еда")
	t.near(float((r_mead.get("output", {}) as Dictionary).get("berry_mead", 0.0)), 1.0, 1e-9, "медовуха: 1 напиток")

	t.equal((data.recipes_for_building("workshop") as Array).size(), 8, "мастерская: 8 рецептов (включая 4 новых предмета)")
	t.equal((data.recipes_for_building("tailor") as Array).size(), 3, "кожевенная: 3 рецепта (одежда, перчатки, сапоги)")
	t.equal((data.recipes_for_building("tavern") as Array).size(), 2, "таверна: 2 рецепта (жаркое, медовуха)")

	# --- Таверна
	var tav: Dictionary = data.building_entry("tavern")
	t.equal(String(tav.get("title", "")), "Таверна", "tavern: «Таверна»")
	t.equal(String(tav.get("requires_tech", "")), "feasts", "tavern требует feasts")
	t.equal(String(tav.get("default_recipe", "")), "tavern_feast", "tavern по умолчанию готовит пиршество")
	t.equal(String(tav.get("work_requires", {}).get("skill", "")), "cooking", "tavern: работа требует cooking")
	t.equal(int(tav.get("worker_slots", 0)), 3, "tavern: 3 рабочих места")
	t.equal(int(tav.get("storage_slots", 0)), 3, "tavern: 3 складские ячейки")
	t.equal(int(tav.get("radius", 0)), 4, "tavern: радиус 4")
	t.near(float(tav.get("work", 0.0)), 26.0, 1e-9, "tavern: работа 26")
	var tav_cost: Dictionary = tav.get("cost", {}) as Dictionary
	t.near(float(tav_cost.get("wood", 0.0)), 30.0, 1e-9, "tavern: 30 дерева")
	t.near(float(tav_cost.get("planks", 0.0)), 10.0, 1e-9, "tavern: 10 досок")
	t.near(float(tav_cost.get("iron", 0.0)), 5.0, 1e-9, "tavern: 5 железа")

	# --- Технология feasts
	var fea: Dictionary = data.tech_entry("feasts")
	t.equal(String(fea.get("title", "")), "Пиршество", "feasts: «Пиршество»")
	t.equal(int(fea.get("level", 0)), 3, "feasts: уровень 3")
	t.check((fea.get("requires", []) as Array).has("cuisine"), "feasts требует cuisine")
	t.check((fea.get("requires", []) as Array).has("scholarship"), "feasts требует scholarship")
	var fc: Dictionary = fea.get("cost", {}) as Dictionary
	t.check(not fc.has("research"), "feasts: research-очков в стоимости нет (только материалы)")
	t.near(float(fc.get("food", 0.0)), 8.0, 1e-9, "feasts: 8 еды")
	t.near(float(fc.get("berries", 0.0)), 8.0, 1e-9, "feasts: 8 ягод")
	t.near(float(fea.get("time", 0.0)), 80.0, 1e-9, "feasts: 80 с")
	t.near(float((fea.get("effects", {}) as Dictionary).get("tavern_joy_bonus", 0.0)), 1.5, 1e-9, "feasts: tavern_joy_bonus = 1.5")
	for u: String in ["building:tavern", "recipe:tavern_feast", "recipe:brew_mead", "effect:tavern_joy_bonus"]:
		t.check((fea.get("unlocks", []) as Array).has(u), "feasts открывает %s" % u)
	t.check((data.tech_entry("tools").get("unlocks", []) as Array).has("recipe:craft_wood_axe"), "tools открывает craft_wood_axe")
	t.check((data.tech_entry("tools").get("unlocks", []) as Array).has("recipe:craft_pickaxe"), "tools открывает craft_pickaxe")
	t.check((data.tech_entry("tailoring").get("unlocks", []) as Array).has("recipe:craft_work_boots"), "tailoring открывает craft_work_boots")
	t.check((data.tech_entry("tailoring").get("unlocks", []) as Array).has("recipe:craft_mining_helmet"), "tailoring открывает craft_mining_helmet")
	t.check((data.tech_entry("blacksmithing").get("unlocks", []) as Array).has("recipe:craft_iron_helmet"), "blacksmithing открывает craft_iron_helmet")

	# --- Пищевые ресурсы радости и порядок еды
	var hm: Dictionary = data.resource_entry("hearty_meal")
	t.near(float(hm.get("food_value", 0.0)), 1.5, 1e-9, "hearty_meal: food_value 1.5")
	t.near(float(hm.get("joy_bonus", 0.0)), 10.0, 1e-9, "hearty_meal: joy_bonus 10")
	var bm: Dictionary = data.resource_entry("berry_mead")
	t.near(float(bm.get("food_value", 0.0)), 0.8, 1e-9, "berry_mead: food_value 0.8")
	t.near(float(bm.get("joy_bonus", 0.0)), 14.0, 1e-9, "berry_mead: joy_bonus 14")
	var order: Array = data.needs_cfg("eat").get("source_order", []) as Array
	t.check(order.has("hearty_meal") and order.has("berry_mead"), "source_order содержит пиршественные блюда и напиток")
	t.check(order.has("berries") and order.has("meat") and order.has("food"), "source_order сохраняет berries/meat/food")
	t.check(order.find("hearty_meal") < order.find("berries"), "hearty_meal потребляется раньше сырых ягод")
	t.check(order.find("berry_mead") < order.find("food"), "berry_mead потребляется раньше обычной еды")

	# --- UI: окно строительства, панель колонии, глифы
	t.equal((BuildMenuScript.ORDER as Array).size(), 13, "build_menu.ORDER: 13 карточек (11 прежних + склад и обменный пункт; ратуша — только апгрейд)")
	t.check((BuildMenuScript.ORDER as Array).has("tavern"), "tavern есть в build_menu.ORDER")
	t.check((BuildMenuScript.TIPS as Dictionary).has("tavern"), "tavern есть в build_menu.TIPS")
	t.check((BuildMenuScript.ICONS as Dictionary).has("tavern"), "tavern есть в build_menu.ICONS")
	t.check((ManagementPanelScript.BUILDABLE as Array).has("tavern"), "tavern есть в ColonyManagementPanel.BUILDABLE")
	t.check((ManagementPanelScript.SHORT_BUILDINGS as Dictionary).has("tavern"), "tavern есть в SHORT_BUILDINGS")
	for all_b: String in data.building_ids():
		# town_hall не строится напрямую — только улучшением склада.
		if not bool(data.building_entry(all_b).get("buildable", true)):
			continue
		t.check((BuildMenuScript.ORDER as Array).has(all_b), "здание %s доступно в окне строительства" % all_b)
	for k: Variant in BuildMenuScript.ORDER:
		t.check((BuildMenuScript.TIPS as Dictionary).has(String(k)), "у карточки %s есть подсказка" % String(k))
	for glyph_kind: String in ["house", "farm", "workshop", "sawmill", "hunter_hut", "smelter", "tailor", "cookhouse", "tavern", "research_center", "mine"]:
		var glyph: Control = GlyphScript.new()
		glyph.kind = glyph_kind
		t.check(glyph.kind == glyph_kind, "глиф %s создаётся" % glyph_kind)
		glyph.free()
	return t.finish()


# ---------------------------------------------------------------- 2. Изучение feasts и эффекты

static func _test_feasts_research_and_effects() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: feasts — гейты изучения, стоимость, эффект и выход предметов")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("research", 80.0)  # legacy-очки: не должны требоваться/списываться
	col.add_stock("food", 5.0)
	col.add_stock("berries", 4.0)
	col.add_stock("meat", 2.0)
	col.add_stock("berries", 4.0)
	col.add_stock("wood", 20.0)

	var r0: Dictionary = session.commands.execute(Command.make_start_research(1, "feasts"))
	t.equal(String(r0.get("reason", "")), "tech_required: cuisine", "feasts без cuisine отклонён (tech_required: cuisine)")
	w.unlock_tech("cuisine", 1)
	var r1: Dictionary = session.commands.execute(Command.make_start_research(1, "feasts"))
	t.equal(String(r1.get("reason", "")), "tech_required: scholarship", "feasts без scholarship отклонён (tech_required: scholarship)")
	w.unlock_tech("scholarship", 1)
	var poor: Dictionary = session.commands.execute(Command.make_start_research(1, "feasts"))
	t.equal(String(poor.get("reason", "")), "not enough resources", "feasts без нужного запаса еды отклонён")
	t.near(col.stock_of("research"), 80.0, 1e-6, "при отказе research не списан")
	t.equal(w.active_research(1), "", "при отказе исследование не начато")

	col.add_stock("food", 3.0)
	var start: Dictionary = session.commands.execute(Command.make_start_research(1, "feasts"))
	t.check(bool(start.get("ok", false)), "feasts после cuisine+scholarship и с запасом принят в изучение")
	t.equal(w.active_research(1), "feasts", "feasts — активное исследование")
	t.near(col.stock_of("research"), 80.0, 1e-6, "feasts не списал research-очки (80 -> 80)")
	t.near(col.stock_of("food"), 0.0, 1e-6, "feasts списал 8 еды")
	t.near(col.stock_of("berries"), 0.0, 1e-6, "feasts списал 8 ягод")
	t.near(col.stock_of("meat"), 2.0, 1e-6, "feasts не списал мясо")
	t.near(col.stock_of("wood"), 20.0, 1e-6, "feasts не списал дерево")
	t.check(not w.has_tech("feasts", 1), "до завершения исследования feasts ещё не изучена")

	# Эффект: без технологии 1.0, после — 1.5; только у изучившего игрока.
	var w0: WorldState = WorldState.new()
	t.near(TechnologyEffects.tavern_joy_bonus(w0, 1, data), 1.0, 1e-9, "без feasts tavern_joy_bonus = 1.0")
	t.check(not TechnologyEffects.has_effect(w0, 1, "feasts", data), "без feasts has_effect = false")
	w.unlock_tech("feasts", 1)
	t.near(TechnologyEffects.tavern_joy_bonus(w, 1, data), 1.5, 1e-9, "feasts: tavern_joy_bonus = 1.5")
	t.check(TechnologyEffects.has_effect(w, 1, "feasts", data), "после изучения has_effect(feasts) = true")
	t.near(TechnologyEffects.tavern_joy_bonus(w, 2, data), 1.0, 1e-9, "feasts не действует на игрока 2")
	t.check(TechnologyEffects.MULTIPLIER_KEYS.has("tavern_joy_bonus"), "tavern_joy_bonus зарегистрирован в TechnologyEffects")
	t.equal(TechnologyEffects.effect_text("tavern_joy_bonus", 1.5), "радость от пиршества +50%", "подпись эффекта tavern_joy_bonus")
	t.equal(TechnologyEffects.unlock_effect_text(data.tech_entry("feasts"), "tavern_joy_bonus"), "радость от пиршества +50%", "подпись unlock effect:tavern_joy_bonus")

	# Экипировка не множится craft_yield_mult: с tools выход топора/кирки = 1.0, а доски = 1.10.
	w0.unlock_tech("tools", 1)
	t.near(TechnologyEffects.recipe_output_mult(w0, 1, "craft_wood_axe", data), 1.0, 1e-9, "tools не множит выход топора (1 предмет)")
	t.near(TechnologyEffects.recipe_output_mult(w0, 1, "craft_pickaxe", data), 1.0, 1e-9, "tools не множит выход кирки (1 предмет)")
	t.near(TechnologyEffects.recipe_output_mult(w0, 1, "planks", data), 1.10, 1e-9, "tools по-прежнему множит доски ×1.10")
	t.near(TechnologyEffects.recipe_output_mult(w0, 1, "iron_ingot", data), 1.10, 1e-9, "tools по-прежнему множит слитки ×1.10")
	t.near(TechnologyEffects.recipe_output_mult(w0, 1, "tavern_feast", data), 1.0, 1e-9, "feasts/tavern не меняют выход рецептов таверны")
	return t.finish()


# ---------------------------------------------------------------- 3. BUILD-гейт таверны

static func _test_tavern_build_gate() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: BUILD таверны уважает feasts и списывает стоимость")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 100.0)
	col.add_stock("planks", 30.0)
	col.add_stock("iron", 20.0)
	col.add_stock("food", 50.0)
	var no_tech: Dictionary = session.commands.execute(Command.make_build(1, col.id, "tavern", Vector2i(4, 4), []))
	t.check(not bool(no_tech.get("ok", true)), "без feasts BUILD таверны отклоняется")
	t.equal(String(no_tech.get("reason", "")), "tech required", "причина отказа — tech required")
	t.equal(w.buildings.size(), 0, "без технологии таверна не создана")
	t.near(col.stock_of("wood"), 100.0, 1e-6, "при отказе дерево не списано")

	w.unlock_tech("feasts", 1)
	var ok_build: Dictionary = session.commands.execute(Command.make_build(1, col.id, "tavern", Vector2i(4, 4), []))
	t.check(bool(ok_build.get("ok", false)), "после feasts BUILD таверны принят (%s)" % String(ok_build.get("reason", "")))
	var site: Building = w.get_building(int(ok_build.get("building_id", 0)))
	t.check(site != null and site.type_id == "tavern" and not site.complete, "таверна заложена как стройплощадка")
	if site != null:
		t.equal(site.recipe_id, "tavern_feast", "стройплощадка таверны получила рецепт tavern_feast")
	t.near(col.stock_of("wood"), 70.0, 1e-6, "стоимость таверны: списано 30 дерева")
	t.near(col.stock_of("planks"), 20.0, 1e-6, "стоимость таверны: списано 10 досок")
	t.near(col.stock_of("iron"), 15.0, 1e-6, "стоимость таверны: списано 5 железа")
	t.equal(w.work_tasks.size(), 1, "создана задача стройки таверны")
	return t.finish()


# ---------------------------------------------------------------- 4. Производство таверны

static func _test_tavern_production() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: таверна — гейт feasts, пиршество и медовуха")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("food", 12.0)
	col.add_stock("meat", 8.0)
	col.add_stock("berries", 10.0)
	var tavern: Building = w.add_building(col, "tavern", 0, Vector2i(4, 3), 0.0)
	tavern.recipe_id = "tavern_feast"
	t.check(tavern.complete and tavern.recipe_id == "tavern_feast", "готовая таверна с рецептом tavern_feast создана")
	var cook: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"cooking": 1})
	cook.priorities["cooking"] = 4

	# Без feasts рецепт не идёт и повар не назначается.
	TestBehavior._step_at_hour(session, 10)
	for i: int in range(130):
		session.sim.step(0.1)
	t.check(not (cook.order_kind == Unit.ORDER_PRODUCE and cook.order_task_id == tavern.id), "без feasts повар не назначен в таверну")
	t.near(col.stock_of("hearty_meal"), 0.0, 1e-6, "без feasts сытные жаркие не производятся")
	t.near(col.stock_of("food"), 12.0, 1e-6, "без feasts еда не списана")

	# После feasts повар сам встаёт к таверне.
	w.unlock_tech("feasts", 1)
	TestBehavior._step_at_hour(session, 10)
	t.check(cook.order_kind == Unit.ORDER_PRODUCE and cook.order_task_id == tavern.id and cook.auto_order, "после feasts повар сам встал к таверне")
	var guard: int = 0
	while col.stock_of("hearty_meal") < 2.0 - 1e-6 and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("hearty_meal") >= 2.0 - 1e-6, "tavern_feast: 3 еды + 2 мяса + 2 ягоды -> 2 сытных жарких (%d тиков)" % guard)
	t.near(col.stock_of("hearty_meal"), 2.0, 1e-6, "выход пиршества ровно 2 жарких")
	t.near(col.stock_of("food"), 9.0, 1e-6, "пиршество списало 3 еды")
	t.near(col.stock_of("meat"), 6.0, 1e-6, "пиршество списало 2 мяса")
	t.near(col.stock_of("berries"), 8.0, 1e-6, "пиршество списало 2 ягоды")
	t.check(guard < 400, "цикл пиршества быстрый (%.1f с)" % (float(guard) * 0.1))
	t.check(float(tavern.storage.get("hearty_meal", 0.0)) >= 2.0 - 1e-6, "выпуск жарких отражён в storage таверны")

	# Медовуха: 3 ягоды + 1 еда -> 1 напиток.
	var setr: Dictionary = session.commands.execute(Command.make_set_recipe(1, tavern.id, "brew_mead", [cook.id]))
	t.check(bool(setr.get("ok", false)), "SET_RECIPE brew_mead принят")
	guard = 0
	while col.stock_of("berry_mead") < 1.0 - 1e-6 and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("berry_mead") >= 1.0 - 1e-6, "brew_mead сварил медовуху (%d тиков)" % guard)
	t.near(col.stock_of("berry_mead"), 1.0, 1e-6, "выход медовухи ровно 1")
	t.near(col.stock_of("berries"), 5.0, 1e-6, "медовуха списала 3 ягоды")
	t.near(col.stock_of("food"), 8.0, 1e-6, "медовуха списала 1 еду")
	t.check(float(tavern.storage.get("berry_mead", 0.0)) >= 1.0 - 1e-6, "выпуск медовухи отражён в storage таверны")
	t.equal(tavern.recipe_id, "brew_mead", "таверна переключилась на медовуху")
	return t.finish()


# ---------------------------------------------------------------- 5. Еда, сытость и радость

## Один тик NeedsSystem для колониста с S=0.5, joy=40 у склада; возвращает состояние.
static func _joy_after(with_feasts: bool, stock: Dictionary) -> Dictionary:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	for rid: Variant in stock.keys():
		col.add_stock(String(rid), float(stock[rid]))
	if with_feasts:
		w.unlock_tech("feasts", 1)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {})
	u.satiety = 0.5
	u.joy = 40.0
	var needs: NeedsSystem = NeedsSystem.new(data, null)
	needs.tick(w, 0.1)
	return {"world": w, "colony": col, "unit": u}


static func _test_meals_and_joy() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: сытное жаркое и медовуха — сытость, joy_bonus и бонус feasts")
	var data: GameData = GameData.get_instance()
	var satiety_expected: float = 0.5 - 1.0 / float(data.ticks_per_day()) + 0.25

	# Сытное жаркое: 10 радости, с feasts — 15 (разница 5 × 0.96 после сглаживания).
	var a: Dictionary = _joy_after(false, {"hearty_meal": 5.0})
	var b: Dictionary = _joy_after(true, {"hearty_meal": 5.0})
	var ua: Unit = a["unit"] as Unit
	var ub: Unit = b["unit"] as Unit
	var ca: Colony = a["colony"] as Colony
	var cb: Colony = b["colony"] as Colony
	t.near(ua.satiety, satiety_expected, 1e-4, "hearty_meal поднимает сытость на 0.25")
	t.near(ca.stock_of("hearty_meal"), 5.0 - 0.25 / 1.5, 1e-4, "hearty_meal: списано 0.25/1.5 = 0.167 порции")
	t.near(cb.stock_of("hearty_meal"), 5.0 - 0.25 / 1.5, 1e-4, "hearty_meal с feasts расходуется так же")
	t.check(ua.joy > 50.0, "hearty_meal без feasts: радость выросла с 40 до >50 (%.2f)" % ua.joy)
	t.check(ub.joy > ua.joy + 4.0, "feasts усиливает радость от жаркого (%.2f > %.2f)" % [ub.joy, ua.joy])
	t.near(ub.joy - ua.joy, 4.8, 0.02, "разница радости жаркого с/без feasts = 5 × 0.96 = 4.8")

	# Медовуха: 14 радости, с feasts — 21.
	var ma: Dictionary = _joy_after(false, {"berry_mead": 5.0})
	var mb: Dictionary = _joy_after(true, {"berry_mead": 5.0})
	var uma: Unit = ma["unit"] as Unit
	var umb: Unit = mb["unit"] as Unit
	var cma: Colony = ma["colony"] as Colony
	t.near(uma.satiety, satiety_expected, 1e-4, "berry_mead поднимает сытость на 0.25")
	t.near(cma.stock_of("berry_mead"), 5.0 - 0.25 / 0.8, 1e-4, "berry_mead: списано 0.25/0.8 = 0.3125")
	t.check(uma.joy > 54.0, "berry_mead без feasts: радость заметно выросла (%.2f)" % uma.joy)
	t.near(umb.joy - uma.joy, 6.72, 0.02, "разница радости медовухи с/без feasts = 7 × 0.96 = 6.72")
	t.check(umb.joy > 60.0, "berry_mead с feasts: радость > 60 (%.2f)" % umb.joy)

	# Старый путь еды не сломан: ягоды/мясо/еда без joy_bonus.
	var old: Dictionary = _joy_after(false, {"berries": 5.0, "food": 5.0})
	var uold: Unit = old["unit"] as Unit
	var cold: Colony = old["colony"] as Colony
	t.near(cold.stock_of("berries"), 5.0 - 0.25 / 0.7, 1e-4, "без пиршества голодный ест ягоды: списано 0.25/0.7")
	t.near(cold.stock_of("food"), 5.0, 1e-6, "обычная еда не тронута, пока есть ягоды")
	t.near(uold.satiety, satiety_expected, 1e-4, "ягоды поднимают сытость на 0.25")
	t.check(uold.joy < 44.0, "у ягод нет joy_bonus: радость остаётся около 41 (%.2f)" % uold.joy)

	# Приоритет: при наличии жаркого и ягод выбирается жаркое (source_order).
	var pref: Dictionary = _joy_after(false, {"hearty_meal": 5.0, "berries": 5.0})
	var cpref: Colony = pref["colony"] as Colony
	t.near(cpref.stock_of("hearty_meal"), 5.0 - 0.25 / 1.5, 1e-4, "при выборе съедено hearty_meal")
	t.near(cpref.stock_of("berries"), 5.0, 1e-6, "ягоды остались нетронутыми")
	t.check((pref["unit"] as Unit).joy > 50.0, "выбор жаркого даёт радость")

	# Нет еды — голодный ждёт, сытость падает, радость низкая.
	var hungry: Dictionary = _joy_after(false, {})
	var uh: Unit = hungry["unit"] as Unit
	t.near(uh.satiety, 0.5 - 1.0 / float(data.ticks_per_day()), 1e-4, "без еды сытость только падает")
	t.check(uh.joy < 42.0, "без еды радость не растёт (%.2f)" % uh.joy)
	t.check(uh.order_kind == Unit.ORDER_EAT, "без еды колонист остаётся в приказе EAT")
	return t.finish()


# ---------------------------------------------------------------- 6. Полный цикл: топор и кирка

static func _test_wood_axe_and_pickaxe_cycle() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: крафт топора/кирки -> автоэкипировка -> бонусы -> ручной EQUIP")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("iron_ingot", 10.0)
	col.add_stock("planks", 10.0)
	col.add_stock("food", 80.0)
	w.unlock_tech("metallurgy", 1)
	w.unlock_tech("tools", 1)
	var workshop: Building = w.add_building(col, "workshop", 0, Vector2i(4, 3), 0.0)
	workshop.recipe_id = "craft_wood_axe"
	var worker: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1, "mining": 1})
	worker.priorities["crafting"] = 4
	worker.satiety = 1.0
	t.equal(data.item_entry("wood_axe").get("auto_equip", false), true, "топор помечен auto_equip (проверка данных)")

	TestBehavior._step_at_hour(session, 10)
	t.check(worker.order_kind == Unit.ORDER_PRODUCE and worker.order_task_id == workshop.id and worker.auto_order, "ремесленник сам встал к мастерской на топор")
	var guard: int = 0
	while worker.item_in_slot("tool") != "wood_axe" and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(guard < 700, "топор выкован и надет за %d тиков" % guard)
	t.equal(worker.item_in_slot("tool"), "wood_axe", "работник автоматически надел топор в слот tool")
	t.check(worker.equipped_items().has("wood_axe"), "wood_axe в списке надетых предметов")
	t.near(col.stock_of("wood_axe"), 0.0, 1e-6, "надетый топор списан со склада; tools не даёт 1.1 предмета")
	t.near(col.stock_of("iron_ingot"), 8.0, 1e-6, "топор списал 2 слитка")
	t.near(col.stock_of("planks"), 8.0, 1e-6, "топор списал 2 доски")
	t.check(float(workshop.storage.get("wood_axe", 0.0)) >= 1.0 - 1e-6, "выпуск топора учтён в storage мастерской")
	t.near(worker.woodcut_mult(data), 1.25, 1e-9, "wood_axe даёт woodcut_mult 1.25")
	worker.satiety = 1.0
	worker.sleep_debt = 0.0
	t.near(float(worker.stats(data).get("work_speed", 0.0)), 1.0, 1e-6, "топор не меняет общий work_speed (только рубка)")
	t.near(float(worker.stats(data).get("armor", 0.0)), 0.0, 1e-6, "топор не даёт брони")

	# Кирка: слот tool занят топором -> автоэкипировка не вытесняет топор, кирка остаётся на складе.
	var setp: Dictionary = session.commands.execute(Command.make_set_recipe(1, workshop.id, "craft_pickaxe", [worker.id]))
	t.check(bool(setp.get("ok", false)), "SET_RECIPE craft_pickaxe принят")
	guard = 0
	while col.stock_of("pickaxe") < 1.0 - 1e-6 and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("pickaxe") >= 1.0 - 1e-6, "кирка выкована и осталась на складе (слот занят) за %d тиков" % guard)
	t.equal(worker.item_in_slot("tool"), "wood_axe", "занятый слот не вытесняется: топор остался надет")
	t.near(col.stock_of("pickaxe"), 1.0, 1e-6, "кирка: ровно 1 предмет на складе")
	t.near(col.stock_of("iron_ingot"), 7.0, 1e-6, "кирка списала 1 слиток")
	t.near(col.stock_of("planks"), 7.0, 1e-6, "кирка списала 1 доску")
	t.near(worker.woodcut_mult(data), 1.25, 1e-9, "пока надет топор, woodcut_mult остаётся 1.25")

	# Ручной EQUIP: снять топор, надеть кирку -> +15% work_speed, woodcut_mult возвращается к 1.0.
	var uneq: Dictionary = session.commands.execute(Command.make_unequip_item(1, worker.id, "tool"))
	t.check(bool(uneq.get("ok", false)), "UNEQUIP_ITEM снимает топор")
	t.near(col.stock_of("wood_axe"), 1.0, 1e-6, "снятый топор вернулся на склад")
	t.equal(worker.item_in_slot("tool"), "", "слот tool пуст после снятия топора")
	var eq: Dictionary = session.commands.execute(Command.make_equip_item(1, worker.id, "pickaxe"))
	t.check(bool(eq.get("ok", false)), "EQUIP_ITEM надевает кирку (навык mining 1 есть)")
	t.equal(worker.item_in_slot("tool"), "pickaxe", "кирка в слоте tool")
	t.near(col.stock_of("pickaxe"), 0.0, 1e-6, "надетая кирка списана со склада")
	worker.satiety = 1.0
	worker.sleep_debt = 0.0
	t.near(float(worker.stats(data).get("work_speed", 0.0)), 1.15, 1e-6, "кирка: work_speed 1.0 -> 1.15 (+15%)")
	t.near(worker.woodcut_mult(data), 1.0, 1e-9, "без топора woodcut_mult = 1.0")
	return t.finish()


# ---------------------------------------------------------------- 7. Сапоги, шахтёрский и железный шлемы

static func _test_boots_and_helmets() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: рабочие сапоги (footwear), шахтёрский и железный шлемы")
	var data: GameData = GameData.get_instance()

	# --- Сапоги в кожевенной мастерской
	var s1: GameSession = TestStage5._flat_session()
	var w1: WorldState = s1.world
	var c1: Colony = TestStage5._give_colony(w1)
	c1.add_stock("leather", 10.0)
	c1.add_stock("planks", 10.0)
	c1.add_stock("food", 80.0)
	w1.unlock_tech("hunting", 1)
	w1.unlock_tech("tailoring", 1)
	var tailor: Building = w1.add_building(c1, "tailor", 0, Vector2i(4, 3), 0.0)
	tailor.recipe_id = "craft_work_boots"
	var shoemaker: Unit = TestStage5._spawn(data, w1, 1, Vector2i(3, 3), {"crafting": 1})
	shoemaker.priorities["crafting"] = 4
	shoemaker.satiety = 1.0
	TestBehavior._step_at_hour(s1, 10)
	t.check(shoemaker.order_kind == Unit.ORDER_PRODUCE and shoemaker.order_task_id == tailor.id and shoemaker.auto_order, "ремесленник сам встал к кожевенной мастерской на сапоги")
	var guard: int = 0
	while shoemaker.item_in_slot("footwear") != "work_boots" and guard < 700:
		s1.sim.step(0.1)
		guard += 1
	t.check(guard < 700, "рабочие сапоги сшиты и надеты за %d тиков" % guard)
	t.equal(shoemaker.item_in_slot("footwear"), "work_boots", "сапоги автоматически надеты в новый слот footwear")
	t.check(shoemaker.equipped_items().has("work_boots"), "work_boots в списке надетых предметов")
	t.near(c1.stock_of("work_boots"), 0.0, 1e-6, "надетые сапоги списаны со склада")
	t.near(c1.stock_of("leather"), 8.0, 1e-6, "сапоги списали 2 кожи")
	t.near(c1.stock_of("planks"), 9.0, 1e-6, "сапоги списали 1 доску")
	shoemaker.satiety = 1.0
	shoemaker.sleep_debt = 0.0
	t.near(float(shoemaker.stats(data).get("armor", 0.0)), 1.0, 1e-6, "сапоги дают +1 брони")
	t.near(float(shoemaker.stats(data).get("work_speed", 0.0)), 1.10, 1e-5, "сапоги дают +10% к скорости работы (1.0 -> 1.10)")

	# Слот footwear работает в EQUIP/UNEQUIP.
	var uneq_b: Dictionary = s1.commands.execute(Command.make_unequip_item(1, shoemaker.id, "footwear"))
	t.check(bool(uneq_b.get("ok", false)), "UNEQUIP_ITEM для footwear принят")
	t.equal(shoemaker.item_in_slot("footwear"), "", "после снятия слот footwear пуст")
	t.near(c1.stock_of("work_boots"), 1.0, 1e-6, "снятые сапоги вернулись на склад")
	var eq_b: Dictionary = s1.commands.execute(Command.make_equip_item(1, shoemaker.id, "work_boots"))
	t.check(bool(eq_b.get("ok", false)), "EQUIP_ITEM для footwear принят")
	t.near(c1.stock_of("work_boots"), 0.0, 1e-6, "надетые обратно сапоги списаны со склада")

	# --- Шлемы в мастерской: сначала шахтёрский (tailoring), затем железный (blacksmithing)
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var c2: Colony = TestStage5._give_colony(w2)
	c2.add_stock("leather", 6.0)
	c2.add_stock("planks", 6.0)
	c2.add_stock("iron_ingot", 6.0)
	c2.add_stock("food", 80.0)
	w2.unlock_tech("metallurgy", 1)
	w2.unlock_tech("tailoring", 1)
	w2.unlock_tech("blacksmithing", 1)
	var shop: Building = w2.add_building(c2, "workshop", 0, Vector2i(4, 3), 0.0)
	shop.recipe_id = "craft_mining_helmet"
	var smith: Unit = TestStage5._spawn(data, w2, 1, Vector2i(3, 3), {"crafting": 1})
	smith.priorities["crafting"] = 4
	smith.satiety = 1.0
	TestBehavior._step_at_hour(s2, 10)
	t.check(smith.order_kind == Unit.ORDER_PRODUCE and smith.order_task_id == shop.id and smith.auto_order, "ремесленник сам встал к мастерской на шахтёрский шлем")
	guard = 0
	while smith.item_in_slot("headwear") != "mining_helmet" and guard < 600:
		s2.sim.step(0.1)
		guard += 1
	t.check(guard < 600, "шахтёрский шлем сшит и надет за %d тиков" % guard)
	t.equal(smith.item_in_slot("headwear"), "mining_helmet", "шахтёрский шлем автоматически надет в слот headwear")
	t.near(c2.stock_of("mining_helmet"), 0.0, 1e-6, "надетый шлем списан со склада")
	t.near(c2.stock_of("leather"), 4.0, 1e-6, "шахтёрский шлем списал 2 кожи")
	t.near(c2.stock_of("planks"), 5.0, 1e-6, "шахтёрский шлем списал 1 доску")
	t.near(c2.stock_of("iron_ingot"), 6.0, 1e-6, "шахтёрский шлем не требует слитков")
	smith.satiety = 1.0
	smith.sleep_debt = 0.0
	t.near(float(smith.stats(data).get("armor", 0.0)), 1.0, 1e-6, "шахтёрский шлем: +1 брони")
	t.near(float(smith.stats(data).get("work_speed", 0.0)), 1.05, 1e-5, "шахтёрский шлем: +5% к работе (1.0 -> 1.05)")

	# Железный шлем: слот головы занят -> остаётся на складе; ручная замена даёт +2 брони.
	var seti: Dictionary = s2.commands.execute(Command.make_set_recipe(1, shop.id, "craft_iron_helmet", [smith.id]))
	t.check(bool(seti.get("ok", false)), "SET_RECIPE craft_iron_helmet принят")
	guard = 0
	while c2.stock_of("iron_helmet") < 1.0 - 1e-6 and guard < 700:
		s2.sim.step(0.1)
		guard += 1
	t.check(c2.stock_of("iron_helmet") >= 1.0 - 1e-6, "железный шлем выкован и остался на складе за %d тиков" % guard)
	t.equal(smith.item_in_slot("headwear"), "mining_helmet", "занятый слот headwear не вытесняется автоматически")
	t.near(c2.stock_of("iron_helmet"), 1.0, 1e-6, "железный шлем: ровно 1 на складе")
	t.near(c2.stock_of("iron_ingot"), 4.0, 1e-6, "железный шлем списал 2 слитка")
	t.near(c2.stock_of("planks"), 4.0, 1e-6, "железный шлем списал 1 доску")
	var uneq_h: Dictionary = s2.commands.execute(Command.make_unequip_item(1, smith.id, "headwear"))
	t.check(bool(uneq_h.get("ok", false)), "UNEQUIP_ITEM снимает шахтёрский шлем")
	t.near(c2.stock_of("mining_helmet"), 1.0, 1e-6, "снятый шахтёрский шлем вернулся на склад")
	var eq_h: Dictionary = s2.commands.execute(Command.make_equip_item(1, smith.id, "iron_helmet"))
	t.check(bool(eq_h.get("ok", false)), "EQUIP_ITEM надевает железный шлем")
	t.equal(smith.item_in_slot("headwear"), "iron_helmet", "железный шлем в слоте headwear")
	t.near(c2.stock_of("iron_helmet"), 0.0, 1e-6, "надетый железный шлем списан со склада")
	smith.satiety = 1.0
	smith.sleep_debt = 0.0
	t.near(float(smith.stats(data).get("armor", 0.0)), 2.0, 1e-6, "железный шлем: броня 2 (вместо 1 у шахтёрского)")
	t.near(float(smith.stats(data).get("work_speed", 0.0)), 1.0, 1e-6, "железный шлем не даёт work_speed")
	return t.finish()


# ---------------------------------------------------------------- 8. Реальный бонус топора к рубке

## Один и тот же лесоруб рубит 7 с: без топора и с топором (навык mining 1, без forestry).
## Возвращает, сколько дерева убыло с клетки.
static func _chop_amount(with_axe: bool) -> float:
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("food", 50.0)
	var cell_pos: Vector2i = Vector2i(6, 6)
	var tree: SectorCell = w.get_sector(0).cell_at_vec(cell_pos)
	tree.resource = "wood"
	tree.amount = 50.0
	tree.max_amount = 50.0
	tree.terrain = "forest"
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(5, 6), {"mining": 1})
	if with_axe:
		u.equipment["tool"] = "wood_axe"
	TestBehavior._step_at_hour(session, 10)
	var res: Dictionary = session.commands.execute(Command.make_gather(1, [u.id], cell_pos))
	if not bool(res.get("ok", false)):
		return -1.0
	for i: int in range(70):
		session.sim.step(0.1)
	return 50.0 - tree.amount


static func _test_woodcut_real_bonus() -> bool:
	var t: MiniTest = MiniTest.new("Поздняя экономика: топор реально ускоряет рубку дерева (GatherSystem)")
	var data: GameData = GameData.get_instance()
	var no_axe: float = _chop_amount(false)
	var with_axe: float = _chop_amount(true)
	t.near(no_axe, 3.0, 1e-6, "без топора за 7 с срублено 3 дерева (0.5/с × 7 = 3.5 -> 3)")
	t.near(with_axe, 4.0, 1e-6, "с топором за 7 с срублено 4 дерева (0.625/с × 7 = 4.375 -> 4)")
	t.check(with_axe > no_axe, "топор увеличил фактическую рубку (%.0f > %.0f)" % [with_axe, no_axe])
	t.check(with_axe / maxf(no_axe, 0.001) >= 1.2, "прирост рубки не меньше 20%% (%.2f)" % (with_axe / maxf(no_axe, 0.001)))
	# Контроль: без топора woodcut_mult = 1.0, с топором = 1.25; work_speed не меняется.
	var u: Unit = Unit.new()
	u.satiety = 1.0
	t.near(u.woodcut_mult(data), 1.0, 1e-9, "woodcut_mult без предметов = 1.0")
	u.equipment["tool"] = "wood_axe"
	t.near(u.woodcut_mult(data), 1.25, 1e-9, "woodcut_mult с топором = 1.25")
	t.near(float(u.stats(data).get("work_speed", 0.0)), 1.0, 1e-6, "топор не меняет work_speed (эффект только на рубку)")
	return t.finish()
