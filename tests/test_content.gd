extends RefCounted
## Тесты контента среднего/позднего геймплея:
##  - новые здания smelter (плавильня, уголь), tailor (кожевенная мастерская), cookhouse (поварня);
##  - рецепты smelt_iron, berry_stew, roast_meat, berry_jam, sew_leather_clothes, sew_leather_gloves;
##  - предметы leather_clothes / leather_gloves и реальная автоэкипировка работника;
##  - технологии tailoring и cuisine: стоимость, requires, unlocks, эффекты и гейты;
##  - полные производственные циклы: постройка -> работник -> слитки с углём; ягоды+мясо -> еда;
##    кожа -> предмет -> бонус к броне/скорости; выделка шкур с бонусом «Кожевенного дела»;
##  - UI-доступ: build_menu.ORDER/TIPS/ICONS, ColonyManagementPanel.BUILDABLE/SHORT_BUILDINGS, глифы.

const BuildMenuScript = preload("res://scripts/ui/build_menu.gd")
const ManagementPanelScript = preload("res://scripts/ui/colony_management_panel.gd")
const GlyphScript = preload("res://scripts/ui/hud_building_glyph.gd")

const NEW_BUILDINGS: Array[String] = ["smelter", "tailor", "cookhouse"]
const NEW_RECIPES: Array[String] = ["smelt_iron", "berry_stew", "roast_meat", "berry_jam", "sew_leather_clothes", "sew_leather_gloves"]
const OLD_TECHS: Array[String] = ["forestry", "metallurgy", "agriculture", "scholarship", "irrigation", "blacksmithing", "tools", "engineering", "foraging", "hunting"]


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_data_and_ui() and ok
	ok = _test_technologies_and_effects() and ok
	ok = _test_build_gates() and ok
	ok = _test_smelter_cycle() and ok
	ok = _test_cookhouse_cycle() and ok
	ok = _test_tailoring_and_equipment() and ok
	ok = _test_tan_hides_bonus() and ok
	return ok


# ---------------------------------------------------------------- 1. Данные и UI

static func _test_data_and_ui() -> bool:
	var t: MiniTest = MiniTest.new("Контент: данные новых зданий, рецептов, предметов и UI")
	var data: GameData = GameData.get_instance()

	# --- Здания
	var b_sm: Dictionary = data.building_entry("smelter")
	t.equal(String(b_sm.get("title", "")), "Плавильня", "smelter: «Плавильня»")
	t.equal(String(b_sm.get("requires_tech", "")), "metallurgy", "smelter требует metallurgy")
	t.equal(String(b_sm.get("default_recipe", "")), "smelt_iron", "smelter по умолчанию плавит железо")
	t.equal(int(b_sm.get("worker_slots", 0)), 3, "smelter: 3 рабочих места")
	t.equal(int(b_sm.get("storage_slots", 0)), 3, "smelter: 3 складские ячейки")
	t.equal(String(b_sm.get("work_requires", {}).get("skill", "")), "crafting", "smelter: работа требует crafting")
	t.near(float((b_sm.get("cost", {}) as Dictionary).get("wood", 0.0)), 25.0, 1e-9, "smelter: 25 дерева")
	t.near(float((b_sm.get("cost", {}) as Dictionary).get("iron", 0.0)), 10.0, 1e-9, "smelter: 10 железа")
	t.near(float((b_sm.get("cost", {}) as Dictionary).get("planks", 0.0)), 5.0, 1e-9, "smelter: 5 досок")

	var b_ta: Dictionary = data.building_entry("tailor")
	t.equal(String(b_ta.get("title", "")), "Кожевенная мастерская", "tailor: «Кожевенная мастерская»")
	t.equal(String(b_ta.get("requires_tech", "")), "tailoring", "tailor требует tailoring")
	t.equal(String(b_ta.get("default_recipe", "")), "sew_leather_clothes", "tailor по умолчанию шьёт одежду")
	t.check(int(b_ta.get("worker_slots", 0)) >= 2 and int(b_ta.get("storage_slots", 0)) >= 3, "tailor: работники и склад заданы")
	t.equal(String(b_ta.get("work_requires", {}).get("skill", "")), "crafting", "tailor: работа требует crafting")
	t.near(float((b_ta.get("cost", {}) as Dictionary).get("wood", 0.0)), 20.0, 1e-9, "tailor: 20 дерева")
	t.near(float((b_ta.get("cost", {}) as Dictionary).get("planks", 0.0)), 8.0, 1e-9, "tailor: 8 досок")

	var b_co: Dictionary = data.building_entry("cookhouse")
	t.equal(String(b_co.get("title", "")), "Поварня", "cookhouse: «Поварня»")
	t.equal(String(b_co.get("requires_tech", "")), "cuisine", "cookhouse требует cuisine")
	t.equal(String(b_co.get("default_recipe", "")), "berry_stew", "cookhouse по умолчанию варит ягодное рагу")
	t.check(int(b_co.get("worker_slots", 0)) >= 2 and int(b_co.get("storage_slots", 0)) >= 3, "cookhouse: работники и склад заданы")
	t.equal(String(b_co.get("work_requires", {}).get("skill", "")), "cooking", "cookhouse: работа требует cooking")

	# --- Рецепты
	var r_sm: Dictionary = data.recipe_entry("smelt_iron")
	t.equal(String(r_sm.get("building", "")), "smelter", "smelt_iron привязан к плавильне")
	t.equal(String(r_sm.get("requires_tech", "")), "metallurgy", "smelt_iron требует metallurgy")
	t.near(float((r_sm.get("input", {}) as Dictionary).get("iron", 0.0)), 2.0, 1e-9, "smelt_iron: 2 железа на входе")
	t.near(float((r_sm.get("input", {}) as Dictionary).get("coal", 0.0)), 1.0, 1e-9, "smelt_iron: 1 уголь (топливо) на входе")
	t.near(float((r_sm.get("output", {}) as Dictionary).get("iron_ingot", 0.0)), 2.0, 1e-9, "smelt_iron: 2 слитка на выходе")
	t.check(float(r_sm.get("time", 0.0)) <= 5.0, "smelt_iron: время цикла 4.5 с (не дольше мастерской)")
	t.check(float((r_sm.get("output", {}) as Dictionary).get("iron_ingot", 0.0)) / float((r_sm.get("input", {}) as Dictionary).get("iron", 1.0)) > 2.0 * float((data.recipe_entry("iron_ingot").get("output", {}) as Dictionary).get("iron_ingot", 0.0)) / float((data.recipe_entry("iron_ingot").get("input", {}) as Dictionary).get("iron", 1.0)) * 0.99, "smelt_iron эффективнее мастерской: 1 слиток на железо против 0.5")
	t.equal(TechnologyEffects.recipe_output_mult(null, 1, "smelt_iron", data), 1.0, "smelt_iron: при null-мире множитель 1.0")

	var r_st: Dictionary = data.recipe_entry("berry_stew")
	t.equal(String(r_st.get("building", "")), "cookhouse", "berry_stew привязан к поварне")
	t.equal(String(r_st.get("requires_tech", "")), "cuisine", "berry_stew требует cuisine")
	t.near(float((r_st.get("input", {}) as Dictionary).get("berries", 0.0)), 2.0, 1e-9, "berry_stew: 2 ягоды")
	t.near(float((r_st.get("input", {}) as Dictionary).get("meat", 0.0)), 2.0, 1e-9, "berry_stew: 2 мяса")
	t.near(float((r_st.get("output", {}) as Dictionary).get("food", 0.0)), 5.0, 1e-9, "berry_stew: 5 еды (база)")
	t.equal(String(data.recipe_entry("roast_meat").get("building", "")), "cookhouse", "roast_meat привязан к поварне")
	t.near(float((data.recipe_entry("roast_meat").get("input", {}) as Dictionary).get("meat", 0.0)), 1.0, 1e-9, "roast_meat: 1 мясо")
	t.near(float((data.recipe_entry("roast_meat").get("output", {}) as Dictionary).get("food", 0.0)), 2.0, 1e-9, "roast_meat: 2 еды")
	t.equal(String(data.recipe_entry("berry_jam").get("building", "")), "cookhouse", "berry_jam привязан к поварне")
	t.near(float((data.recipe_entry("berry_jam").get("input", {}) as Dictionary).get("berries", 0.0)), 3.0, 1e-9, "berry_jam: 3 ягоды")
	t.near(float((data.recipe_entry("berry_jam").get("output", {}) as Dictionary).get("food", 0.0)), 2.0, 1e-9, "berry_jam: 2 еды")
	t.check((data.recipes_for_building("cookhouse") as Array).size() == 3, "cookhouse: три рецепта (рагу, жаркое, джем)")

	var r_lc: Dictionary = data.recipe_entry("sew_leather_clothes")
	t.equal(String(r_lc.get("building", "")), "tailor", "sew_leather_clothes привязан к tailor")
	t.equal(String(r_lc.get("requires_tech", "")), "tailoring", "sew_leather_clothes требует tailoring")
	t.near(float((r_lc.get("input", {}) as Dictionary).get("leather", 0.0)), 3.0, 1e-9, "sew_leather_clothes: 3 кожи")
	t.near(float((r_lc.get("input", {}) as Dictionary).get("planks", 0.0)), 1.0, 1e-9, "sew_leather_clothes: 1 доска")
	t.near(float((r_lc.get("output", {}) as Dictionary).get("leather_clothes", 0.0)), 1.0, 1e-9, "sew_leather_clothes: 1 предмет")
	var r_lg: Dictionary = data.recipe_entry("sew_leather_gloves")
	t.equal(String(r_lg.get("building", "")), "tailor", "sew_leather_gloves привязан к tailor")
	t.near(float((r_lg.get("input", {}) as Dictionary).get("leather", 0.0)), 1.0, 1e-9, "sew_leather_gloves: 1 кожа")
	t.near(float((r_lg.get("output", {}) as Dictionary).get("leather_gloves", 0.0)), 1.0, 1e-9, "sew_leather_gloves: 1 предмет")
	t.check((data.recipes_for_building("tailor") as Array).size() == 3, "tailor: три рецепта (одежда, перчатки, рабочие сапоги)")

	# --- Предметы и ресурсы
	var it_c: Dictionary = data.item_entry("leather_clothes")
	t.equal(String(it_c.get("slot", "")), "armour", "leather_clothes: слот armour")
	t.near(float((it_c.get("modifiers", {}) as Dictionary).get("armor", 0.0)), 2.0, 1e-9, "leather_clothes: +2 брони")
	t.near(float((it_c.get("modifiers", {}) as Dictionary).get("work_speed", 0.0)), 0.05, 1e-9, "leather_clothes: +5% к скорости работы")
	t.check(bool(it_c.get("auto_equip", false)), "leather_clothes: auto_equip = true")
	var it_g: Dictionary = data.item_entry("leather_gloves")
	t.equal(String(it_g.get("slot", "")), "tool", "leather_gloves: слот tool")
	t.near(float((it_g.get("modifiers", {}) as Dictionary).get("work_speed", 0.0)), 0.10, 1e-9, "leather_gloves: +10% к скорости работы")
	t.check(bool(it_g.get("auto_equip", false)), "leather_gloves: auto_equip = true")
	for rid: String in ["leather_clothes", "leather_gloves"]:
		t.check(not data.resource_entry(rid).is_empty(), "ресурс %s описан в resources.json (склад/UI)" % rid)
		t.check(String(data.resource_entry(rid).get("title", "")) != "", "у %s есть русское название" % rid)

	# --- Технологии
	var techs: Array[String] = data.tech_ids()
	t.equal(techs.size(), 13, "в дереве 13 технологий (10 прежних + tailoring + cuisine + feasts)")
	for old_id: String in OLD_TECHS:
		t.check(techs.has(old_id), "прежняя технология %s сохранена" % old_id)
	var t_tail: Dictionary = data.tech_entry("tailoring")
	t.equal(String(t_tail.get("title", "")), "Кожевенное дело", "tailoring: «Кожевенное дело»")
	t.equal(int(t_tail.get("level", 0)), 2, "tailoring: уровень 2")
	t.check((t_tail.get("requires", []) as Array).has("hunting"), "tailoring требует hunting")
	t.near(float((t_tail.get("cost", {}) as Dictionary).get("leather", 0.0)), 4.0, 1e-9, "tailoring: 4 кожи в стоимости (материалы, без research)")
	t.near(float((t_tail.get("cost", {}) as Dictionary).get("planks", 0.0)), 4.0, 1e-9, "tailoring: 4 доски в стоимости")
	t.check(not (t_tail.get("cost", {}) as Dictionary).has("research"), "tailoring: research в стоимости нет")
	t.check((t_tail.get("unlocks", []) as Array).has("building:tailor"), "tailoring открывает tailor")
	t.check((t_tail.get("unlocks", []) as Array).has("recipe:sew_leather_clothes"), "tailoring открывает одежду")
	t.check((t_tail.get("unlocks", []) as Array).has("recipe:sew_leather_gloves"), "tailoring открывает перчатки")
	t.check((t_tail.get("unlocks", []) as Array).has("effect:leather_yield_mult"), "tailoring объявляет effect:leather_yield_mult")
	t.near(float((t_tail.get("effects", {}) as Dictionary).get("leather_yield_mult", 0.0)), 1.25, 1e-9, "tailoring: leather_yield_mult = 1.25")

	var t_cui: Dictionary = data.tech_entry("cuisine")
	t.equal(String(t_cui.get("title", "")), "Кулинария", "cuisine: «Кулинария»")
	t.equal(int(t_cui.get("level", 0)), 2, "cuisine: уровень 2")
	t.check((t_cui.get("requires", []) as Array).has("foraging"), "cuisine требует foraging")
	t.near(float((t_cui.get("cost", {}) as Dictionary).get("berries", 0.0)), 8.0, 1e-9, "cuisine: 8 ягод в стоимости (материалы, без research)")
	t.near(float((t_cui.get("cost", {}) as Dictionary).get("wood", 0.0)), 8.0, 1e-9, "cuisine: 8 дерева в стоимости")
	t.check(not (t_cui.get("cost", {}) as Dictionary).has("research"), "cuisine: research в стоимости нет")
	t.check((t_cui.get("unlocks", []) as Array).has("building:cookhouse"), "cuisine открывает cookhouse")
	for rid2: String in ["berry_stew", "roast_meat", "berry_jam"]:
		t.check((t_cui.get("unlocks", []) as Array).has("recipe:" + rid2), "cuisine открывает рецепт %s" % rid2)
	t.check((t_cui.get("unlocks", []) as Array).has("effect:cookhouse_output_mult"), "cuisine объявляет effect:cookhouse_output_mult")
	t.near(float((t_cui.get("effects", {}) as Dictionary).get("cookhouse_output_mult", 0.0)), 1.20, 1e-9, "cuisine: cookhouse_output_mult = 1.20")

	var t_met: Dictionary = data.tech_entry("metallurgy")
	t.check((t_met.get("unlocks", []) as Array).has("building:smelter"), "metallurgy открывает smelter")
	t.check((t_met.get("unlocks", []) as Array).has("recipe:smelt_iron"), "metallurgy открывает smelt_iron")
	t.check((t_met.get("unlocks", []) as Array).has("resource:metal"), "metallurgy по-прежнему открывает resource:metal")

	# --- UI: окно строительства, панель колонии, глифы
	t.equal((BuildMenuScript.ORDER as Array).size(), 13, "build_menu.ORDER: 13 карточек (11 прежних + склад и обменный пункт; ратуша — только апгрейд)")
	for type_id: String in NEW_BUILDINGS:
		t.check((BuildMenuScript.ORDER as Array).has(type_id), "%s есть в build_menu.ORDER" % type_id)
		t.check((BuildMenuScript.TIPS as Dictionary).has(type_id), "%s есть в build_menu.TIPS" % type_id)
		t.check((BuildMenuScript.ICONS as Dictionary).has(type_id), "%s есть в build_menu.ICONS" % type_id)
		t.check((ManagementPanelScript.BUILDABLE as Array).has(type_id), "%s есть в ColonyManagementPanel.BUILDABLE" % type_id)
		t.check((ManagementPanelScript.SHORT_BUILDINGS as Dictionary).has(type_id), "%s есть в SHORT_BUILDINGS" % type_id)
		var glyph: Control = GlyphScript.new()
		glyph.kind = type_id
		t.check(glyph.kind == type_id, "глиф здания %s создаётся" % type_id)
		glyph.free()
	for all_b: String in data.building_ids():
		# town_hall не строится напрямую — только улучшением склада (buildable: false).
		if not bool(data.building_entry(all_b).get("buildable", true)):
			continue
		t.check((BuildMenuScript.ORDER as Array).has(all_b), "все buildable-здания из buildings.json доступны в окне строительства (%s)" % all_b)
	for k: Variant in BuildMenuScript.ORDER:
		var kid: String = String(k)
		t.check((BuildMenuScript.TIPS as Dictionary).has(kid), "у карточки %s есть подсказка" % kid)
	return t.finish()


# ---------------------------------------------------------------- 2. Технологии, стоимость, эффекты

static func _test_technologies_and_effects() -> bool:
	var t: MiniTest = MiniTest.new("Контент: изучение tailoring/cuisine, гейты и эффекты TechnologyEffects")
	var data: GameData = GameData.get_instance()

	# Кожевенное дело: без hunting изучение отклоняется; с hunting + кожей + досками — принимается.
	var s1: GameSession = TestStage5._flat_session()
	var w1: WorldState = s1.world
	var c1: Colony = TestStage5._give_colony(w1)
	c1.add_stock("research", 60.0)
	c1.add_stock("wood", 20.0)
	c1.add_stock("leather", 10.0)
	c1.add_stock("planks", 10.0)
	var gate_tail: Dictionary = s1.commands.execute(Command.make_start_research(1, "tailoring"))
	t.equal(String(gate_tail.get("reason", "")), "tech_required: hunting", "tailoring без hunting отклонён (tech_required: hunting)")
	w1.unlock_tech("hunting", 1)
	var start_tail: Dictionary = s1.commands.execute(Command.make_start_research(1, "tailoring"))
	t.check(bool(start_tail.get("ok", false)), "tailoring после hunting принят в изучение")
	t.equal(w1.active_research(1), "tailoring", "tailoring — активное исследование")
	t.near(c1.stock_of("research"), 60.0, 1e-6, "tailoring не списал research-очки")
	t.near(c1.stock_of("leather"), 6.0, 1e-6, "tailoring списал 4 кожи (10 -> 6)")
	t.near(c1.stock_of("planks"), 6.0, 1e-6, "tailoring списал 4 доски (10 -> 6)")
	t.check(not w1.has_tech("tailoring", 1), "до завершения исследования технология ещё не изучена")

	# Кулинария: без foraging отклоняется; с foraging, ягодами и деревом — принимается.
	var s2: GameSession = TestStage5._flat_session()
	var w2: WorldState = s2.world
	var c2: Colony = TestStage5._give_colony(w2)
	c2.add_stock("research", 60.0)
	c2.add_stock("wood", 20.0)
	c2.add_stock("berries", 10.0)
	var gate_cui: Dictionary = s2.commands.execute(Command.make_start_research(1, "cuisine"))
	t.equal(String(gate_cui.get("reason", "")), "tech_required: foraging", "cuisine без foraging отклонён (tech_required: foraging)")
	w2.unlock_tech("foraging", 1)
	var start_cui: Dictionary = s2.commands.execute(Command.make_start_research(1, "cuisine"))
	t.check(bool(start_cui.get("ok", false)), "cuisine после foraging принят в изучение")
	t.equal(w2.active_research(1), "cuisine", "cuisine — активное исследование")
	t.near(c2.stock_of("research"), 60.0, 1e-6, "cuisine не списал research-очки")
	t.near(c2.stock_of("berries"), 2.0, 1e-6, "cuisine списал 8 ягод (10 -> 2)")
	t.near(c2.stock_of("wood"), 12.0, 1e-6, "cuisine списал 8 дерева (20 -> 12)")

	# Нехватка ресурсов: с hunting, но без кожи — отказ без списания research.
	var s3: GameSession = TestStage5._flat_session()
	var w3: WorldState = s3.world
	var c3: Colony = TestStage5._give_colony(w3)
	c3.add_stock("research", 60.0)
	c3.add_stock("wood", 20.0)
	w3.unlock_tech("hunting", 1)
	var poor: Dictionary = s3.commands.execute(Command.make_start_research(1, "tailoring"))
	t.equal(String(poor.get("reason", "")), "not enough resources", "tailoring без кожи отклонён (not enough resources)")
	t.near(c3.stock_of("research"), 60.0, 1e-6, "при отказе research не списан")
	t.equal(w3.active_research(1), "", "при отказе исследование не начато")

	# Чистые эффекты: до изучения нейтрально, после — множители.
	var w: WorldState = WorldState.new()
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "berry_stew", data), 1.0, 1e-9, "без cuisine выход berry_stew = 1.0")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "tan_hides", data), 1.0, 1e-9, "без tailoring выход tan_hides = 1.0")
	t.near(TechnologyEffects.leather_yield_mult(w, 1, data), 1.0, 1e-9, "без tailoring leather_yield_mult = 1.0")
	t.near(TechnologyEffects.cookhouse_output_mult(w, 1, data), 1.0, 1e-9, "без cuisine cookhouse_output_mult = 1.0")
	w.unlock_tech("cuisine", 1)
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "berry_stew", data), 1.20, 1e-9, "cuisine: berry_stew ×1.20")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "roast_meat", data), 1.20, 1e-9, "cuisine: roast_meat ×1.20")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "berry_jam", data), 1.20, 1e-9, "cuisine: berry_jam ×1.20")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "smelt_iron", data), 1.0, 1e-9, "cuisine не влияет на smelt_iron")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "tan_hides", data), 1.0, 1e-9, "cuisine не влияет на tan_hides")
	w.unlock_tech("tailoring", 1)
	t.near(TechnologyEffects.leather_yield_mult(w, 1, data), 1.25, 1e-9, "tailoring: leather_yield_mult = 1.25")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "tan_hides", data), 1.25, 1e-9, "tailoring: tan_hides ×1.25")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "sew_leather_clothes", data), 1.0, 1e-9, "tailoring не множит швейные рецепты (1 предмет = 1 предмет)")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "berry_stew", data), 1.20, 1e-9, "tailoring не отменяет бонус cuisine")
	t.near(TechnologyEffects.recipe_output_mult(w, 1, "unknown_recipe", data), 1.0, 1e-9, "неизвестный рецепт -> 1.0")
	w2.unlock_tech("tailoring", 1)
	t.check(w2.has_tech("tailoring", 1) and not w2.has_tech("tailoring", 2), "эффект tailoring действует только у изучившего игрока")
	t.near(TechnologyEffects.recipe_output_mult(w2, 2, "tan_hides", data), 1.0, 1e-9, "у игрока 2 без tailoring tan_hides = 1.0")

	# Подписи для UI древа/панели.
	t.equal(TechnologyEffects.effect_text("cookhouse_output_mult", 1.20), "выход еды в поварне +20%", "подпись cookhouse_output_mult")
	t.equal(TechnologyEffects.unlock_effect_text(data.tech_entry("tailoring"), "leather_yield_mult"), "выход кожи при выделке +25%", "подпись unlock effect:leather_yield_mult")
	t.check(TechnologyEffects.MULTIPLIER_KEYS.has("cookhouse_output_mult") and TechnologyEffects.MULTIPLIER_KEYS.has("leather_yield_mult"), "новые ключи эффектов зарегистрированы в TechnologyEffects")
	return t.finish()


# ---------------------------------------------------------------- 3. Гейты BUILD для новых зданий

static func _test_build_gates() -> bool:
	var t: MiniTest = MiniTest.new("Контент: BUILD новых зданий уважает requires_tech и списывает стоимость")
	var data: GameData = GameData.get_instance()
	var starts: Dictionary = {"wood": 100.0, "iron": 50.0, "planks": 30.0, "food": 50.0}
	for type_id: String in NEW_BUILDINGS:
		var session: GameSession = TestStage5._flat_session()
		var w: WorldState = session.world
		var col: Colony = TestStage5._give_colony(w)
		for rid: Variant in starts.keys():
			col.add_stock(String(rid), float(starts[rid]))
		var entry: Dictionary = data.building_entry(type_id)
		var tech: String = String(entry.get("requires_tech", ""))
		var cell: Vector2i = Vector2i(4, 4)
		var no_tech: Dictionary = session.commands.execute(Command.make_build(1, col.id, type_id, cell, []))
		t.check(not bool(no_tech.get("ok", true)), "%s: без технологии BUILD отклоняется" % type_id)
		t.equal(String(no_tech.get("reason", "")), "tech required", "%s: причина отказа — tech required" % type_id)
		t.equal(w.buildings.size(), 0, "%s: без технологии здание не создано" % type_id)
		t.near(col.stock_of("wood"), 100.0, 1e-6, "%s: при отказе дерево не списано" % type_id)

		w.unlock_tech(tech, 1)
		var ok_build: Dictionary = session.commands.execute(Command.make_build(1, col.id, type_id, cell, []))
		t.check(bool(ok_build.get("ok", false)), "%s: после %s BUILD принят (%s)" % [type_id, tech, String(ok_build.get("reason", ""))])
		var site: Building = w.get_building(int(ok_build.get("building_id", 0)))
		t.check(site != null and site.type_id == type_id and not site.complete, "%s: заложена стройплощадка" % type_id)
		if site != null:
			t.equal(site.recipe_id, String(entry.get("default_recipe", "")), "%s: взят рецепт по умолчанию" % type_id)
		var cost: Dictionary = entry.get("cost", {}) as Dictionary
		for rid2: Variant in cost.keys():
			var r: String = String(rid2)
			t.near(col.stock_of(r), float(starts.get(r, 0.0)) - float(cost[rid2]), 1e-6, "%s: стоимость списана (%s)" % [type_id, r])
		t.equal(w.work_tasks.size(), 1 if site != null else 0, "%s: создана задача стройки" % type_id)
	return t.finish()


# ---------------------------------------------------------------- 4. Плавильня: постройка и цикл с углём

static func _test_smelter_cycle() -> bool:
	var t: MiniTest = MiniTest.new("Контент: плавильня — постройка, работник, 2 железа + 1 уголь -> 2 слитка")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 80.0)
	col.add_stock("iron", 30.0)
	col.add_stock("planks", 15.0)
	col.add_stock("coal", 8.0)
	col.add_stock("food", 80.0)

	w.unlock_tech("metallurgy", 1)
	var build_cell: Vector2i = Vector2i(5, 4)
	var res: Dictionary = session.commands.execute(Command.make_build(1, col.id, "smelter", build_cell, []))
	t.check(bool(res.get("ok", false)), "BUILD плавильни принят (%s)" % String(res.get("reason", "")))
	var smelter: Building = w.get_building(int(res.get("building_id", 0)))
	t.check(smelter != null and smelter.type_id == "smelter", "плавильня создана в мире")
	if smelter == null:
		return t.finish()
	t.near(col.stock_of("wood"), 55.0, 1e-6, "стоимость плавильни: списано 25 дерева")
	t.near(col.stock_of("iron"), 20.0, 1e-6, "стоимость плавильни: списано 10 железа")
	t.near(col.stock_of("planks"), 10.0, 1e-6, "стоимость плавильни: списано 5 досок")
	t.equal(smelter.recipe_id, "smelt_iron", "стройплощадка плавильни получила рецепт smelt_iron")

	# Строитель с приоритетом «Строительство» сам достраивает здание.
	var builder: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"construction": 3, "crafting": 2})
	builder.priorities["construction"] = 4
	TestBehavior._step_at_hour(session, 10)
	t.check(builder.order_kind == Unit.ORDER_BUILD, "строитель сам взялся за плавильню (ORDER_BUILD)")
	var guard: int = 0
	while not smelter.complete and guard < 4000:
		session.sim.step(0.1)
		guard += 1
	t.check(smelter.complete, "плавильня достроена автоматически за %d тиков" % guard)
	if not smelter.complete:
		return t.finish()
	_idle(builder)

	# Ремесленник с приоритетом «Ремесло» сам встаёт к плавильне.
	var smith: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {"crafting": 1})
	smith.priorities["crafting"] = 4
	TestBehavior._step_at_hour(session, 10)
	t.check(smith.order_kind == Unit.ORDER_PRODUCE and smith.order_task_id == smelter.id and smith.auto_order, "ремесленник сам встал к плавильне по приоритету «Ремесло»")

	var ingots_before: float = col.stock_of("iron_ingot")
	guard = 0
	while col.stock_of("iron_ingot") < ingots_before + 2.0 - 1e-6 and guard < 600:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("iron_ingot") >= ingots_before + 2.0 - 1e-6, "плавильня выплавила 2 слитка (iron_ingot %.2f, %d тиков)" % [col.stock_of("iron_ingot"), guard])
	t.near(col.stock_of("iron_ingot"), ingots_before + 2.0, 1e-6, "выход ровно 2 слитка (2 железа -> 2 слитка)")
	t.near(col.stock_of("iron"), 18.0, 1e-6, "на цикл списано ровно 2 железа")
	t.near(col.stock_of("coal"), 7.0, 1e-6, "на цикл списан ровно 1 уголь (топливо)")
	t.near(col.stock_of("planks"), 10.0, 1e-6, "доски на плавку не расходуются")
	t.check(guard < 300, "цикл плавильни быстрый (%.1f с)" % (float(guard) * 0.1))
	t.check(float(smelter.storage.get("iron_ingot", 0.0)) >= 2.0 - 1e-6, "выпуск отражён в storage плавильни")
	t.check(smith.order_kind == Unit.ORDER_PRODUCE and smith.order_task_id == smelter.id, "ремесленник продолжает работу в плавильне")
	t.near(col.stock_of("metal"), 0.0, 1e-6, "побочный metal не появляется (рецепт только iron_ingot)")
	return t.finish()


# ---------------------------------------------------------------- 5. Поварня: ягоды + мясо -> еда

static func _test_cookhouse_cycle() -> bool:
	var t: MiniTest = MiniTest.new("Контент: поварня — гейт cuisine, рагу, жаркое и джем")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 60.0)
	col.add_stock("iron", 20.0)
	col.add_stock("berries", 12.0)
	col.add_stock("meat", 8.0)
	col.add_stock("food", 20.0)
	var cook: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"cooking": 1})
	cook.priorities["cooking"] = 4
	var ch: Building = w.add_building(col, "cookhouse", 0, Vector2i(4, 3), 0.0)
	ch.recipe_id = "berry_stew"
	t.check(ch.complete and ch.recipe_id == "berry_stew", "готовая поварня с рецептом berry_stew создана")

	# Без cuisine рецепт не идёт и повар не назначается.
	TestBehavior._step_at_hour(session, 10)
	for i: int in range(120):
		session.sim.step(0.1)
	t.check(not (cook.order_kind == Unit.ORDER_PRODUCE and cook.order_task_id == ch.id), "без cuisine повар не назначен на поварню")
	t.near(col.stock_of("food"), 20.0, 1e-6, "без cuisine поварня не производит еду")
	t.near(col.stock_of("berries"), 12.0, 1e-6, "без cuisine ягоды не списаны")
	t.near(col.stock_of("meat"), 8.0, 1e-6, "без cuisine мясо не списано")

	# После «Кулинарии» повар сам встаёт к поварне.
	w.unlock_tech("cuisine", 1)
	w.unlock_tech("foraging", 1)
	TestBehavior._step_at_hour(session, 10)
	t.check(cook.order_kind == Unit.ORDER_PRODUCE and cook.order_task_id == ch.id and cook.auto_order, "после cuisine повар сам встал к поварне")
	var guard: int = 0
	while col.stock_of("food") < 20.0 + 6.0 - 1e-6 and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("food") >= 26.0 - 1e-6, "berry_stew: 2 ягоды + 2 мяса -> 6 еды с бонусом cuisine (food %.2f, %d тиков)" % [col.stock_of("food"), guard])
	t.near(col.stock_of("food"), 26.0, 1e-5, "berry_stew с cuisine: 5 × 1.20 = 6 еды")
	t.near(col.stock_of("berries"), 10.0, 1e-6, "berry_stew списал ровно 2 ягоды")
	t.near(col.stock_of("meat"), 6.0, 1e-6, "berry_stew списал ровно 2 мяса")
	t.check(float(ch.storage.get("food", 0.0)) >= 6.0 - 1e-6, "выпуск рагу отражён в storage поварни")
	t.check(guard < 400, "цикл рагу быстрый (%.1f с)" % (float(guard) * 0.1))

	# Жаркое: 1 мясо -> 2 еды × 1.20 = 2.4.
	var setr1: Dictionary = session.commands.execute(Command.make_set_recipe(1, ch.id, "roast_meat", [cook.id]))
	t.check(bool(setr1.get("ok", false)), "SET_RECIPE roast_meat принят")
	guard = 0
	while col.stock_of("food") < 26.0 + 2.4 - 1e-5 and guard < 500:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("food"), 28.4, 1e-4, "roast_meat: 1 мясо -> 2.4 еды (2 × 1.20)")
	t.near(col.stock_of("meat"), 5.0, 1e-6, "roast_meat списал ровно 1 мясо")

	# Джем: 3 ягоды -> 2 еды × 1.20 = 2.4.
	var setr2: Dictionary = session.commands.execute(Command.make_set_recipe(1, ch.id, "berry_jam", [cook.id]))
	t.check(bool(setr2.get("ok", false)), "SET_RECIPE berry_jam принят")
	guard = 0
	while col.stock_of("food") < 28.4 + 2.4 - 1e-5 and guard < 500:
		session.sim.step(0.1)
		guard += 1
	t.near(col.stock_of("food"), 30.8, 1e-4, "berry_jam: 3 ягоды -> 2.4 еды (2 × 1.20)")
	t.near(col.stock_of("berries"), 7.0, 1e-6, "berry_jam списал ровно 3 ягоды")
	t.equal(ch.recipe_id, "berry_jam", "поварня переключилась на джем")
	return t.finish()


# ---------------------------------------------------------------- 6. Кожевенная мастерская и экипировка

static func _test_tailoring_and_equipment() -> bool:
	var t: MiniTest = MiniTest.new("Контент: кожевенная мастерская — кожа -> предмет -> автоэкипировка и бонусы")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	var col: Colony = TestStage5._give_colony(w)
	col.add_stock("wood", 20.0)
	col.add_stock("leather", 8.0)
	col.add_stock("planks", 3.0)
	col.add_stock("food", 60.0)
	w.unlock_tech("hunting", 1)
	w.unlock_tech("tailoring", 1)
	var tailor: Building = w.add_building(col, "tailor", 0, Vector2i(4, 3), 0.0)
	tailor.recipe_id = String(data.building_entry("tailor").get("default_recipe", ""))
	t.check(tailor.complete and tailor.recipe_id == "sew_leather_clothes", "готовая кожевенная мастерская с рецептом одежды создана")
	var smith: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1})
	smith.priorities["crafting"] = 4
	smith.satiety = 1.0
	var before: Dictionary = smith.stats(data)
	t.near(float(before.get("armor", -1.0)), 0.0, 1e-9, "до экипировки базовая броня 0")
	t.near(float(before.get("work_speed", 0.0)), 1.0, 1e-6, "до экипировки базовая скорость работы 1.0")
	TestBehavior._step_at_hour(session, 10)
	t.check(smith.order_kind == Unit.ORDER_PRODUCE and smith.order_task_id == tailor.id and smith.auto_order, "ремесленник сам встал к кожевенной мастерской")

	# Одежда: 3 кожи + 1 доска -> 1 предмет; работник надевает его сам.
	var guard: int = 0
	while smith.item_in_slot("armour") != "leather_clothes" and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(guard < 700, "кожаная одежда сшита и надета за %d тиков" % guard)
	t.equal(smith.item_in_slot("armour"), "leather_clothes", "работник автоматически надел кожаная одежду в слот armour")
	t.check(smith.equipped_items().has("leather_clothes"), "leather_clothes в списке надетых предметов")
	t.near(col.stock_of("leather_clothes"), 0.0, 1e-6, "надетый предмет списан со склада (автоэкипировка)")
	t.near(col.stock_of("leather"), 5.0, 1e-6, "одежда списала 3 кожи")
	t.near(col.stock_of("planks"), 2.0, 1e-6, "одежда списала 1 доску")
	t.check(float(tailor.storage.get("leather_clothes", 0.0)) >= 1.0 - 1e-6, "выпуск одежды учтён в storage мастерской")
	smith.satiety = 1.0
	smith.sleep_debt = 0.0
	var after_clothes: Dictionary = smith.stats(data)
	t.near(float(after_clothes.get("armor", 0.0)), 2.0, 1e-6, "кожаная одежда даёт +2 брони (0 -> 2)")
	t.near(float(after_clothes.get("work_speed", 0.0)), 1.05, 1e-5, "кожаная одежда даёт +5% к скорости работы (1.0 -> 1.05)")

	# Перчатки: 1 кожа -> 1 предмет; автоэкипировка в слот tool.
	var setr_g: Dictionary = session.commands.execute(Command.make_set_recipe(1, tailor.id, "sew_leather_gloves", [smith.id]))
	t.check(bool(setr_g.get("ok", false)), "SET_RECIPE sew_leather_gloves принят")
	guard = 0
	while smith.item_in_slot("tool") != "leather_gloves" and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(guard < 700, "кожаные перчатки сшиты и надеты за %d тиков" % guard)
	t.equal(smith.item_in_slot("tool"), "leather_gloves", "работник автоматически надел перчатки в слот tool")
	t.near(col.stock_of("leather_gloves"), 0.0, 1e-6, "перчатки списаны со склада (автоэкипировка)")
	t.near(col.stock_of("leather"), 4.0, 1e-6, "перчатки списали 1 кожу")
	smith.satiety = 1.0
	smith.sleep_debt = 0.0
	var after_gloves: Dictionary = smith.stats(data)
	t.near(float(after_gloves.get("work_speed", 0.0)), 1.15, 1e-5, "одежда + перчатки: скорость работы 1.0 -> 1.15")
	t.near(float(after_gloves.get("armor", 0.0)), 2.0, 1e-6, "броня осталась +2")

	# Повторный пошив одежды: слот занят -> предмет остаётся на складе.
	var setr_c: Dictionary = session.commands.execute(Command.make_set_recipe(1, tailor.id, "sew_leather_clothes", [smith.id]))
	t.check(bool(setr_c.get("ok", false)), "SET_RECIPE sew_leather_clothes (повтор) принят")
	guard = 0
	while col.stock_of("leather_clothes") < 1.0 - 1e-6 and guard < 700:
		session.sim.step(0.1)
		guard += 1
	t.check(col.stock_of("leather_clothes") >= 1.0 - 1e-6, "при занятом слоте готовая одежда остаётся на складе")
	t.equal(smith.item_in_slot("armour"), "leather_clothes", "автоэкипировка не заменяет уже надетую одежду")
	t.near(col.stock_of("leather"), 1.0, 1e-6, "повторный пошив списал ещё 3 кожи (4 -> 1)")
	t.near(col.stock_of("planks"), 1.0, 1e-6, "повторный пошив списал ещё 1 доску (2 -> 1)")

	# Ручной путь EQUIP/UNEQUIP для нового предмета (тот же, что у iron_armor).
	var other: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 4), {"crafting": 1})
	other.satiety = 1.0
	var other_before: Dictionary = other.stats(data)
	var eq: Dictionary = session.commands.execute(Command.make_equip_item(1, other.id, "leather_clothes"))
	t.check(bool(eq.get("ok", false)), "ручная экипировка leather_clothes через EQUIP_ITEM принята")
	t.equal(other.item_in_slot("armour"), "leather_clothes", "leather_clothes в слоте armour у второго колониста")
	t.near(col.stock_of("leather_clothes"), 0.0, 1e-6, "ручная экипировка списала предмет со склада")
	other.satiety = 1.0
	t.near(float(other.stats(data).get("armor", 0.0)), float(other_before.get("armor", 0.0)) + 2.0, 1e-6, "stats() второго колониста: броня выросла на 2")
	var uneq: Dictionary = session.commands.execute(Command.make_unequip_item(1, other.id, "armour"))
	t.check(bool(uneq.get("ok", false)), "UNEQUIP_ITEM возвращает одежду на склад")
	t.near(col.stock_of("leather_clothes"), 1.0, 1e-6, "после снятия одежда снова на складе")
	return t.finish()


# ---------------------------------------------------------------- 7. Бонус «Кожевенного дела» к выделке шкур

static func _test_tan_hides_bonus() -> bool:
	var t: MiniTest = MiniTest.new("Контент: «Кожевенное дело» увеличивает выход tan_hides (2 шкуры -> 1.25 кожи)")
	var data: GameData = GameData.get_instance()
	var got: Array[float] = []
	for with_tailoring: bool in [false, true]:
		var session: GameSession = TestStage5._flat_session()
		var w: WorldState = session.world
		var col: Colony = TestStage5._give_colony(w)
		col.add_stock("hides", 2.0)
		col.add_stock("food", 60.0)
		w.unlock_tech("hunting", 1)
		if with_tailoring:
			w.unlock_tech("tailoring", 1)
		var hut: Building = w.add_building(col, "hunter_hut", 0, Vector2i(4, 3), 0.0)
		hut.recipe_id = "tan_hides"
		var tanner: Unit = TestStage5._spawn(data, w, 1, Vector2i(3, 3), {"crafting": 1})
		tanner.priorities["crafting"] = 4
		TestBehavior._step_at_hour(session, 10)
		t.check(tanner.order_kind == Unit.ORDER_PRODUCE and tanner.order_task_id == hut.id, "ремесленник встал к выделке шкур (tailoring=%s)" % str(with_tailoring))
		var guard: int = 0
		while col.stock_of("leather") <= 0.0 and guard < 700:
			session.sim.step(0.1)
			guard += 1
		t.check(col.stock_of("leather") > 0.0, "tan_hides произвёл кожу (tailoring=%s, %d тиков)" % [str(with_tailoring), guard])
		t.near(col.stock_of("hides"), 0.0, 1e-6, "tan_hides списал ровно 2 шкуры (tailoring=%s)" % str(with_tailoring))
		got.append(col.stock_of("leather"))
	t.near(got[0], 1.0, 1e-6, "без tailoring: 2 шкуры -> 1 кожа")
	t.near(got[1], 1.25, 1e-6, "с tailoring: 2 шкуры -> 1.25 кожи (+25%)")
	return t.finish()


## Снять с юнита все приказы и приоритеты, чтобы он не мешал следующему этапу теста.
static func _idle(u: Unit) -> void:
	u.clear_orders()
	for key: Variant in u.priorities.keys():
		u.priorities[key] = 0
