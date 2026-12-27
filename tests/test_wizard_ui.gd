class_name TestWizardUi
extends RefCounted
## UI-тесты мастера новой игры (v17): пресеты «Запас ресурсов в гексе» и «Леса»
## вместо ползунков, кликабельные вкладки шагов с сохранением параметров/выбора,
## пересборка кандидатов только при смене seed, валидация «Далее»/«Начать игру»
## и жёсткая рамка аватаров-камей в карточках.

const WIZARD_PATH: String = "res://scripts/ui/new_game_wizard.gd"
const PORTRAIT_PATH: String = "res://scripts/ui/colonist_portrait.gd"


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = _test_preset_mapping() and ok
	ok = await _test_presets_in_ui(tree) and ok
	ok = await _test_tabs_keep_state(tree) and ok
	ok = await _test_next_start_mapping(tree) and ok
	ok = await _test_avatar_frames(tree) and ok
	return ok


static func _frames(tree: SceneTree, n: int = 2) -> void:
	for i: int in range(n):
		await tree.process_frame


static func _new_wizard(tree: SceneTree) -> Control:
	var data: GameData = GameData.get_instance()
	var wiz: Control = (load(WIZARD_PATH) as GDScript).new()
	wiz.setup(data, null)
	tree.root.add_child(wiz)
	return wiz


static func _free(tree: SceneTree, node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var p: Node = node.get_parent()
	if p != null:
		p.remove_child(node)
	node.queue_free()
	await _frames(tree, 2)


static func _press_pill(tree: SceneTree, wiz: Control, step: int) -> void:
	var pills: Array = wiz.get("_step_pills") as Array
	if step >= 1 and step <= pills.size():
		(pills[step - 1] as Button).pressed.emit()
	await _frames(tree, 3)


static func _set_option(tree: SceneTree, wiz: Control, field: String, index: int) -> void:
	var opt: OptionButton = wiz.get(field) as OptionButton
	opt.select(index)
	opt.item_selected.emit(index)
	await _frames(tree, 1)


static func _select_three_and_spend(tree: SceneTree, wiz: Control) -> Array:
	var cands: Array = wiz.get("_candidates") as Array
	var picked: Array = []
	for i: int in range(mini(3, cands.size())):
		var cid: String = String((cands[i] as Dictionary).get("id", ""))
		wiz.call("_set_candidate", cid, true)
		picked.append(cid)
	for i2: int in range(mini(3, cands.size())):
		var c2: Dictionary = cands[i2] as Dictionary
		var cid2: String = String(c2.get("id", ""))
		var sk: Dictionary = c2.get("skills", {}) as Dictionary
		var skill: String = String(sk.keys()[0]) if not sk.is_empty() else "construction"
		for j: int in range(int(c2.get("free_points", 0))):
			wiz.call("_adjust_skill", cid2, skill, 1)
	await _frames(tree, 2)
	return picked


static func _candidate_sig(cands: Array) -> Array:
	var out: Array = []
	for c: Variant in cands:
		var d: Dictionary = c as Dictionary
		out.append("%s|%s|%s" % [String(d.get("id", "")), String(d.get("name", "")), String(d.get("origin_title", ""))])
	return out


# ---------------------------------------------------------------- 1. Маппинг пресетов

static func _test_preset_mapping() -> bool:
	var t: MiniTest = MiniTest.new("Мастер: пресеты запаса ресурсов и лесов — маппинг/валидация")
	var wiz: Control = (load(WIZARD_PATH) as GDScript).new()

	# Канонические значения пресетов «Запас ресурсов в гексе» (доля от максимума).
	var rmin: Dictionary = wiz.call("_resource_preset_values", "minimum")
	var rstd: Dictionary = wiz.call("_resource_preset_values", "standard")
	var rmax: Dictionary = wiz.call("_resource_preset_values", "maximum")
	t.near(float(rmin.get("min", -1.0)), 0.20, 1e-6, "запас: Минимальное min=0.20")
	t.near(float(rmin.get("max", -1.0)), 0.55, 1e-6, "запас: Минимальное max=0.55")
	t.near(float(rstd.get("min", -1.0)), 0.45, 1e-6, "запас: Стандартное min=0.45")
	t.near(float(rstd.get("max", -1.0)), 1.00, 1e-6, "запас: Стандартное max=1.00")
	t.near(float(rmax.get("min", -1.0)), 0.75, 1e-6, "запас: Максимальное min=0.75")
	t.near(float(rmax.get("max", -1.0)), 1.00, 1e-6, "запас: Максимальное max=1.00")

	# Пресеты «Леса»: частота + кучность одним выбором.
	var frare: Dictionary = wiz.call("_forest_preset_values", "rare")
	var fstd: Dictionary = wiz.call("_forest_preset_values", "standard")
	var fmany: Dictionary = wiz.call("_forest_preset_values", "abundant")
	t.near(float(frare.get("frequency", -1.0)), 0.50, 1e-6, "леса: Редко frequency=0.50")
	t.near(float(frare.get("cluster", -1.0)), 0.25, 1e-6, "леса: Редко cluster=0.25")
	t.near(float(fstd.get("frequency", -1.0)), 1.00, 1e-6, "леса: Стандарт frequency=1.00")
	t.near(float(fstd.get("cluster", -1.0)), 0.55, 1e-6, "леса: Стандарт cluster=0.55")
	t.near(float(fmany.get("frequency", -1.0)), 1.75, 1e-6, "леса: Много frequency=1.75")
	t.near(float(fmany.get("cluster", -1.0)), 0.85, 1e-6, "леса: Много cluster=0.85")

	# Все 9 комбинаций пресетов проходят WorldGenSettings.validate() (без правок core).
	var combos: Array = [["minimum", "rare"], ["minimum", "standard"], ["minimum", "abundant"],
		["standard", "rare"], ["standard", "standard"], ["standard", "abundant"],
		["maximum", "rare"], ["maximum", "standard"], ["maximum", "abundant"]]
	var all_valid: bool = true
	for combo: Variant in combos:
		var ids: Array = combo as Array
		var s: WorldGenSettings = WorldGenSettings.defaults()
		var rp: Dictionary = wiz.call("_resource_preset_values", String(ids[0]))
		var fp: Dictionary = wiz.call("_forest_preset_values", String(ids[1]))
		s.resource_amount_min = float(rp["min"])
		s.resource_amount_max = float(rp["max"])
		s.forest_frequency = float(fp["frequency"])
		s.forest_cluster = float(fp["cluster"])
		s.clamp_values()
		if not s.validate().is_empty():
			all_valid = false
		# Обратное распознавание: значения пресета → тот же пресет.
		var back: Dictionary = wiz.call("_preset_from_settings", s)
		if String(back.get("resource", "")) != String(ids[0]) or String(back.get("forest", "")) != String(ids[1]):
			all_valid = false
	t.check(all_valid, "все 9 комбинаций пресетов валидны и распознаются обратно")

	# Ближайший пресет для legacy/произвольных значений (без скрытой подмены: UI покажет
	# ближайший вариант, и именно его значения уйдут в настройки).
	var s_legacy: WorldGenSettings = WorldGenSettings.from_dict({
		"world_seed": 77, "resource_amount_min": 0.30, "resource_amount_max": 0.90,
		"forest_frequency": 0.0, "forest_cluster": 0.0, "sector_count": 14,
	})
	var nearest: Dictionary = wiz.call("_preset_from_settings", s_legacy)
	t.equal(String(nearest.get("resource", "")), "standard", "0.30–0.90 → ближайший пресет «Стандартное»")
	t.equal(String(nearest.get("forest", "")), "rare", "частота 0 / кучность 0 → ближайший пресет «Редко»")
	var s_hi: WorldGenSettings = WorldGenSettings.defaults()
	s_hi.resource_amount_min = 0.75
	s_hi.resource_amount_max = 1.0
	s_hi.forest_frequency = 1.75
	s_hi.forest_cluster = 0.85
	var hi: Dictionary = wiz.call("_preset_from_settings", s_hi)
	t.equal(String(hi.get("resource", "")), "maximum", "0.75–1.0 → «Максимальное»")
	t.equal(String(hi.get("forest", "")), "abundant", "1.75 / 0.85 → «Много»")
	var s_low: WorldGenSettings = WorldGenSettings.defaults()
	s_low.resource_amount_min = 0.2
	s_low.resource_amount_max = 0.55
	s_low.forest_frequency = 0.5
	s_low.forest_cluster = 0.25
	var low: Dictionary = wiz.call("_preset_from_settings", s_low)
	t.equal(String(low.get("resource", "")), "minimum", "0.20–0.55 → «Минимальное»")
	t.equal(String(low.get("forest", "")), "rare", "0.5 / 0.25 → «Редко»")
	return t.finish()


# ---------------------------------------------------------------- 2. Пресеты в UI

static func _test_presets_in_ui(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Мастер: выпадающие пресеты вместо ползунков (UI + settings)")
	var wiz: Control = _new_wizard(tree)
	await _frames(tree, 4)

	var rp: OptionButton = wiz.get("_resource_preset") as OptionButton
	var fp: OptionButton = wiz.get("_forest_preset") as OptionButton
	t.check(rp != null and fp != null, "оба пресета — OptionButton")
	if rp != null:
		t.equal(rp.item_count, 3, "запас ресурсов: 3 варианта")
		t.equal(rp.get_item_text(0), "Минимальное", "пункт 0 — «Минимальное»")
		t.equal(rp.get_item_text(1), "Стандартное", "пункт 1 — «Стандартное»")
		t.equal(rp.get_item_text(2), "Максимальное", "пункт 2 — «Максимальное»")
		t.equal(rp.selected, 1, "по умолчанию выбран «Стандартное»")
	if fp != null:
		t.equal(fp.item_count, 3, "леса: 3 варианта")
		t.equal(fp.get_item_text(0), "Редко", "пункт 0 — «Редко»")
		t.equal(fp.get_item_text(1), "Стандарт", "пункт 1 — «Стандарт»")
		t.equal(fp.get_item_text(2), "Много", "пункт 2 — «Много»")
		t.equal(fp.selected, 1, "по умолчанию выбран «Стандарт»")

	# Старых SpinBox-полей больше нет (запас/частота/кучность — только пресеты).
	var names: Array = []
	for p: Dictionary in wiz.get_property_list():
		names.append(String(p.get("name", "")))
	var old_fields: Array = ["_amount_min", "_amount_max", "_forest_freq", "_forest_cluster"]
	var none_old: bool = true
	for f: String in old_fields:
		if names.has(f):
			none_old = false
	t.check(none_old, "старые SpinBox-поля _amount_min/_amount_max/_forest_freq/_forest_cluster удалены")
	t.check(wiz.get("_hexes") is SpinBox and wiz.get("_types") is SpinBox, "ресурсные гексы и типы остались SpinBox")
	t.check(wiz.get("_seed_spin") is SpinBox and wiz.get("_map_spin") is SpinBox, "seed и размер карты на месте")

	# Стандарт → значения как раньше (0.45..1.0, 1.0/0.55) и валидно.
	var s0: WorldGenSettings = wiz.call("_read_settings") as WorldGenSettings
	t.near(s0.resource_amount_min, 0.45, 1e-6, "Стандарт: resource_amount_min=0.45")
	t.near(s0.resource_amount_max, 1.0, 1e-6, "Стандарт: resource_amount_max=1.0")
	t.near(s0.forest_frequency, 1.0, 1e-6, "Стандарт: forest_frequency=1.0")
	t.near(s0.forest_cluster, 0.55, 1e-6, "Стандарт: forest_cluster=0.55")
	t.check(s0.validate().is_empty(), "настройки по умолчанию валидны")

	# Минимальное + Редко.
	await _set_option(tree, wiz, "_resource_preset", 0)
	await _set_option(tree, wiz, "_forest_preset", 0)
	var s1: WorldGenSettings = wiz.call("_read_settings") as WorldGenSettings
	t.near(s1.resource_amount_min, 0.20, 1e-6, "Минимальное: min=0.20")
	t.near(s1.resource_amount_max, 0.55, 1e-6, "Минимальное: max=0.55")
	t.near(s1.forest_frequency, 0.50, 1e-6, "Редко: frequency=0.50")
	t.near(s1.forest_cluster, 0.25, 1e-6, "Редко: cluster=0.25")
	t.check(s1.validate().is_empty(), "Минимальное + Редко валидны")

	# Максимальное + Много.
	await _set_option(tree, wiz, "_resource_preset", 2)
	await _set_option(tree, wiz, "_forest_preset", 2)
	var s2: WorldGenSettings = wiz.call("_read_settings") as WorldGenSettings
	t.near(s2.resource_amount_min, 0.75, 1e-6, "Максимальное: min=0.75")
	t.near(s2.resource_amount_max, 1.0, 1e-6, "Максимальное: max=1.0")
	t.near(s2.forest_frequency, 1.75, 1e-6, "Много: frequency=1.75")
	t.near(s2.forest_cluster, 0.85, 1e-6, "Много: cluster=0.85")
	t.check(s2.validate().is_empty(), "Максимальное + Много валидны")

	# Подсказки показывают выбранные значения (включая кучность в «Лесах»).
	var rinfo: Label = wiz.get("_resource_preset_info") as Label
	var finfo: Label = wiz.get("_forest_preset_info") as Label
	t.check(rinfo != null and rinfo.text.find("75") >= 0, "подсказка запаса показывает 75–100 %")
	t.check(finfo != null and finfo.text.find("1.75") >= 0 and finfo.text.find("0.85") >= 0, "подсказка лесов показывает частоту и кучность")

	# Загрузка произвольных/legacy-значений: dropdown встаёт на ближайший пресет.
	await _free(tree, wiz)
	var legacy: WorldGenSettings = WorldGenSettings.from_dict({
		"world_seed": 424242, "sector_count": 30, "resource_amount_min": 0.20, "resource_amount_max": 0.55,
		"forest_frequency": 1.75, "forest_cluster": 0.85, "resource_hexes_per_sector": 6,
		"max_resource_types_per_sector": 3,
	})
	var wiz2: Control = (load(WIZARD_PATH) as GDScript).new()
	wiz2.setup(GameData.get_instance(), legacy)
	tree.root.add_child(wiz2)
	await _frames(tree, 4)
	t.equal((wiz2.get("_resource_preset") as OptionButton).selected, 0, "загрузка: 0.20–0.55 → выбран «Минимальное»")
	t.equal((wiz2.get("_forest_preset") as OptionButton).selected, 2, "загрузка: 1.75/0.85 → выбрано «Много»")
	t.equal(int((wiz2.get("_seed_spin") as SpinBox).value), 424242, "загрузка: seed перенесён в поле")
	t.equal(int((wiz2.get("_hexes") as SpinBox).value), 6, "загрузка: ресурсные гексы перенесены")
	t.equal(String(wiz2.get("_map_mode")), "custom", "загрузка: 30 секторов → режим «Своё значение»")
	t.equal(int(wiz2.get("_map_value")), 30, "загрузка: значение карты 30 перенесено")
	t.equal(int((wiz2.get("_map_spin") as SpinBox).value), 30, "загрузка: спиннер карты показывает 30")
	var l2: WorldGenSettings = wiz2.call("_read_settings") as WorldGenSettings
	t.equal(l2.sector_count, 30, "загрузка: sector_count=30 не потерян")
	t.near(l2.resource_amount_min, 0.20, 1e-6, "загрузка: пресет «Минимальное» → min=0.20")
	t.near(l2.forest_frequency, 1.75, 1e-6, "загрузка: пресет «Много» → frequency=1.75")
	await _free(tree, wiz2)
	return t.finish()


# ---------------------------------------------------------------- 3. Вкладки и состояние

static func _test_tabs_keep_state(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Мастер: вкладки шагов переключают и сохраняют параметры/выбор")
	var wiz: Control = _new_wizard(tree)
	await _frames(tree, 4)

	# Заполняем шаг 1 не дефолтными значениями.
	(wiz.get("_name_edit") as LineEdit).text = "Поход Тест"
	(wiz.get("_seed_spin") as SpinBox).value = 123456
	(wiz.get("_hexes") as SpinBox).value = 7
	(wiz.get("_types") as SpinBox).value = 3
	(wiz.get("_map_large") as Button).pressed.emit()
	await _set_option(tree, wiz, "_resource_preset", 0)
	await _set_option(tree, wiz, "_forest_preset", 2)
	await _frames(tree, 2)

	# Клик по вкладке 2 (без «Далее» и без валидации имени — имя заполнено).
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_step")), 2, "клик по вкладке 2 → шаг 2")
	t.check(not (wiz.get("_step1_root") as Control).visible and (wiz.get("_step2_root") as Control).visible, "видимость шагов переключена на 2")
	var pills: Array = wiz.get("_step_pills") as Array
	t.check((pills[1] as Button).button_pressed and not (pills[0] as Button).button_pressed, "активная вкладка 2 подсвечена, вкладка 1 нет")
	var cands: Array = wiz.get("_candidates") as Array
	t.equal(cands.size(), 6, "по клику вкладки 2 ростер собран: 6 кандидатов")
	t.equal(int(wiz.get("_roster_seed")), 123456, "ростер собран из seed мира 123456")
	t.equal(int(wiz.get("_roster_source_seed")), 123456, "источник ростера = seed мира")

	# Введённые на шаге 1 параметры уже учтены в настройках (без «Далее»).
	var sel0: Dictionary = wiz.call("get_selection") as Dictionary
	t.equal(String(sel0.get("save_name", "")), "Поход Тест", "имя сохранения перенесено")
	t.equal(int(sel0.get("seed", 0)), 123456, "seed перенесён")
	var st0: Dictionary = sel0.get("settings", {}) as Dictionary
	t.near(float(st0.get("resource_amount_min", -1.0)), 0.20, 1e-6, "пресет запаса (Минимальное) учтён")
	t.near(float(st0.get("resource_amount_max", -1.0)), 0.55, 1e-6, "пресет запаса max учтён")
	t.near(float(st0.get("forest_frequency", -1.0)), 1.75, 1e-6, "пресет лесов: частота учтена")
	t.near(float(st0.get("forest_cluster", -1.0)), 0.85, 1e-6, "пресет лесов: кучность учтена")
	t.equal(int(st0.get("sector_count", 0)), 64, "размер карты «Большая» = 64")
	t.equal(int(st0.get("resource_hexes_per_sector", 0)), 7, "ресурсные гексы = 7")
	t.equal(int(st0.get("max_resource_types_per_sector", 0)), 3, "макс. типов = 3")

	# Выбираем 3 и тратим все очки.
	var signature0: Array = _candidate_sig(cands)
	await _select_three_and_spend(tree, wiz)
	var selected0: Array = (wiz.get("_selected") as Array).duplicate()
	var alloc0: Dictionary = (wiz.get("_alloc") as Dictionary).duplicate(true)
	var roster0: int = int(wiz.get("_roster_seed"))
	t.equal(selected0.size(), 3, "выбрано 3 колониста")
	t.check(not (wiz.get("_start_btn") as Button).disabled, "очки распределены — «Начать игру» активна")
	t.equal(_candidate_sig(wiz.get("_candidates") as Array), signature0, "ростер до переключения вкладок")

	# 2 → 1: параметры на месте.
	await _press_pill(tree, wiz, 1)
	t.equal(int(wiz.get("_step")), 1, "клик по вкладке 1 возвращает на шаг 1")
	t.check((wiz.get("_step1_root") as Control).visible and not (wiz.get("_step2_root") as Control).visible, "видимость шагов переключена на 1")
	t.check((pills[0] as Button).button_pressed and not (pills[1] as Button).button_pressed, "активная вкладка 1 подсвечена")
	t.equal((wiz.get("_name_edit") as LineEdit).text, "Поход Тест", "имя сохранения сохранилось")
	t.equal(int((wiz.get("_seed_spin") as SpinBox).value), 123456, "seed сохранился")
	t.equal(int((wiz.get("_hexes") as SpinBox).value), 7, "ресурсные гексы сохранились")
	t.equal(int((wiz.get("_types") as SpinBox).value), 3, "макс. типов сохранился")
	t.equal(String(wiz.get("_map_mode")), "large", "режим карты «Большая» сохранился")
	t.equal(int(wiz.get("_map_value")), 64, "значение карты 64 сохранилось")
	t.equal((wiz.get("_resource_preset") as OptionButton).selected, 0, "пресет запаса «Минимальное» сохранился")
	t.equal((wiz.get("_forest_preset") as OptionButton).selected, 2, "пресет лесов «Много» сохранился")
	t.equal(_candidate_sig(wiz.get("_candidates") as Array), signature0, "ростер не пересобран при возврате на шаг 1")
	t.equal((wiz.get("_selected") as Array).duplicate(), selected0, "выбранные колонисты сохранились")
	t.equal((wiz.get("_alloc") as Dictionary).duplicate(true), alloc0, "распределённые очки сохранились")

	# 1 → 2 без изменений: ростер, выбор и очки сохранены (никакой перегенерации).
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_step")), 2, "повторный клик по вкладке 2 → шаг 2")
	t.equal(_candidate_sig(wiz.get("_candidates") as Array), signature0, "кандидаты те же (без перегенерации)")
	t.equal(int(wiz.get("_roster_seed")), roster0, "seed подбора не изменился")
	t.equal((wiz.get("_selected") as Array).duplicate(), selected0, "выбор тройки сохранился после 2→1→2")
	t.equal((wiz.get("_alloc") as Dictionary).duplicate(true), alloc0, "очки навыков сохранились после 2→1→2")
	t.check(not (wiz.get("_start_btn") as Button).disabled, "«Начать игру» по-прежнему активна")
	t.check((wiz.get("_counter_label") as Label).text.find("3 / 3") >= 0, "счётчик показывает «Выбрано: 3 / 3»")

	# Клик по активной вкладке не ломает состояние.
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_step")), 2, "клик по активной вкладке 2 оставляет шаг 2")
	t.equal((wiz.get("_selected") as Array).duplicate(), selected0, "клик по активной вкладке не сбрасывает выбор")
	t.equal((wiz.get("_alloc") as Dictionary).duplicate(true), alloc0, "клик по активной вкладке не сбрасывает очки")

	# Меняем seed на шаге 1 → возврат на шаг 2: новые кандидаты, выбор сброшен, предупреждение.
	await _press_pill(tree, wiz, 1)
	(wiz.get("_seed_spin") as SpinBox).value = 654321
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_roster_source_seed")), 654321, "смена seed пересобрала ростер под новое зерно")
	t.equal(int(wiz.get("_roster_seed")), 654321, "seed подбора = новый seed мира")
	t.check(_candidate_sig(wiz.get("_candidates") as Array) != signature0, "кандидаты изменились после смены seed")
	t.check((wiz.get("_selected") as Array).is_empty(), "выбор сброшен при пересборке ростера")
	t.check((wiz.get("_alloc") as Dictionary).is_empty(), "очки сброшены при пересборке ростера")
	t.check((wiz.get("_start_btn") as Button).disabled, "без выбора «Начать игру» снова выключена")
	var hint: Label = wiz.get("_step2_hint") as Label
	t.check(hint.text.find("Зерно") >= 0, "подсказка сообщает о пересборке из-за смены зерна")
	t.check((wiz.get("_counter_label") as Label).text.find("0 / 3") >= 0, "счётчик сброшен на 0 / 3")

	# «Перегенерировать» меняет seed подбора, но не seed мира: вкладки его сохраняют.
	var seed_before_reroll: int = int(wiz.get("_roster_seed"))
	(wiz.get("_reroll_btn") as Button).pressed.emit()
	await _frames(tree, 2)
	t.check(int(wiz.get("_roster_seed")) != seed_before_reroll, "«Перегенерировать» меняет seed подбора")
	var rerolled: Array = (wiz.get("_candidates") as Array).duplicate(true)
	await _press_pill(tree, wiz, 1)
	await _press_pill(tree, wiz, 2)
	t.equal(_candidate_sig(wiz.get("_candidates") as Array), _candidate_sig(rerolled), "перегенерированный ростер сохраняется при 2→1→2 (seed мира не менялся)")

	# Переход на шаг 2 без имени допустим (вкладка не валидирует); ошибка — только на старте.
	await _press_pill(tree, wiz, 1)
	(wiz.get("_name_edit") as LineEdit).text = ""
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_step")), 2, "вкладка 2 переключает даже с пустым именем")
	var fired: Array[bool] = [false]
	wiz.connect("start_requested", func(_setup: Dictionary) -> void: fired[0] = true)
	wiz.call("_on_start_pressed")
	await _frames(tree, 1)
	t.check(not fired[0], "«Начать игру» с пустым именем не запускает игру")
	t.check((wiz.get("_error2") as Label).text.find("название") >= 0 or (wiz.get("_error2") as Label).text.find("Введите") >= 0, "ошибка имени показана при старте")

	await _free(tree, wiz)
	return t.finish()


# ---------------------------------------------------------------- 4. «Далее»/«Начать игру» → mapping

static func _test_next_start_mapping(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Мастер: «Далее» валидирует, «Начать игру» отдаёт настройки пресетов")
	var wiz: Control = _new_wizard(tree)
	await _frames(tree, 4)
	var name_edit: LineEdit = wiz.get("_name_edit") as LineEdit

	# «Далее» с пустым именем: остаёмся на шаге 1, ошибка, ростер не создан.
	name_edit.text = ""
	wiz.call("_on_next_pressed")
	await _frames(tree, 2)
	t.equal(int(wiz.get("_step")), 1, "«Далее» с пустым именем остаётся на шаге 1")
	t.check((wiz.get("_error1") as Label).text.length() > 0, "«Далее» показывает ошибку имени")
	t.check((wiz.get("_candidates") as Array).is_empty(), "ростер не создан при ошибке валидации")

	# Валидное имя + пресеты «Максимальное» / «Редко»: «Далее» → шаг 2, mapping.
	name_edit.text = "Свиток Тест"
	await _set_option(tree, wiz, "_resource_preset", 2)
	await _set_option(tree, wiz, "_forest_preset", 0)
	wiz.call("_on_next_pressed")
	await _frames(tree, 3)
	t.equal(int(wiz.get("_step")), 2, "«Далее» с валидным именем → шаг 2")
	t.equal((wiz.get("_candidates") as Array).size(), 6, "«Далее» собрал 6 кандидатов")
	var sel: Dictionary = wiz.call("get_selection") as Dictionary
	var st: Dictionary = sel.get("settings", {}) as Dictionary
	t.near(float(st.get("resource_amount_min", -1.0)), 0.75, 1e-6, "«Начать игру»: Максимальное min=0.75")
	t.near(float(st.get("resource_amount_max", -1.0)), 1.0, 1e-6, "«Начать игру»: Максимальное max=1.0")
	t.near(float(st.get("forest_frequency", -1.0)), 0.50, 1e-6, "«Начать игру»: Редко frequency=0.50")
	t.near(float(st.get("forest_cluster", -1.0)), 0.25, 1e-6, "«Начать игру»: Редко cluster=0.25")

	# «Начать игру» без выбора — не эмитит; после выбора и очков — эмитит корректный setup.
	var fired: Array[Dictionary] = []
	wiz.connect("start_requested", func(setup: Dictionary) -> void: fired.append(setup))
	(wiz.get("_start_btn") as Button).pressed.emit()
	await _frames(tree, 1)
	t.check(fired.is_empty(), "«Начать игру» без выбранных колонистов не запускает игру")
	await _select_three_and_spend(tree, wiz)
	(wiz.get("_start_btn") as Button).pressed.emit()
	await _frames(tree, 2)
	t.equal(fired.size(), 1, "«Начать игру» после выбора 3 и распределения очков эмитит start_requested")
	if not fired.is_empty():
		var setup: Dictionary = fired[0]
		t.equal(String(setup.get("save_name", "")), "Свиток Тест", "setup: имя сохранения")
		t.equal(int(setup.get("seed", 0)), 20261225, "setup: seed мира")
		var ss: Dictionary = setup.get("settings", {}) as Dictionary
		t.near(float(ss.get("resource_amount_min", -1.0)), 0.75, 1e-6, "setup: запас min из пресета")
		t.near(float(ss.get("resource_amount_max", -1.0)), 1.0, 1e-6, "setup: запас max из пресета")
		t.near(float(ss.get("forest_frequency", -1.0)), 0.50, 1e-6, "setup: частота леса из пресета")
		t.near(float(ss.get("forest_cluster", -1.0)), 0.25, 1e-6, "setup: кучность леса из пресета")
		t.equal((setup.get("colonists", []) as Array).size(), 3, "setup: 3 колониста")

	# Смена seed → возврат на шаг 2 → ростер пересобран под новый seed, затем старт.
	await _press_pill(tree, wiz, 1)
	(wiz.get("_seed_spin") as SpinBox).value = 777001
	await _press_pill(tree, wiz, 2)
	t.equal(int(wiz.get("_roster_seed")), 777001, "«Далее»/вкладка: смена seed → новые кандидаты (seed 777001)")
	t.check((wiz.get("_selected") as Array).is_empty(), "смена seed сбросила выбор")
	await _free(tree, wiz)
	return t.finish()


# ---------------------------------------------------------------- 5. Рамка аватаров

static func _collect_portraits(node: Node, out: Array) -> void:
	for ch: Node in node.get_children():
		if ch is Control and ch.get_script() != null and String((ch.get_script() as Script).resource_path).ends_with("colonist_portrait.gd"):
			out.append(ch)
		_collect_portraits(ch, out)


static func _test_avatar_frames(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Мастер: аватары-камеи жёстко вписаны в рамку карточек")
	var wiz: Control = _new_wizard(tree)
	await _frames(tree, 4)
	await _press_pill(tree, wiz, 2)
	await _frames(tree, 4)
	var portraits: Array = []
	_collect_portraits(wiz, portraits)
	t.equal(portraits.size(), 6, "6 портретов-колонистов на карточках")
	var all_clipped: bool = true
	var all_inside: bool = true
	for p: Variant in portraits:
		var portrait: Control = p as Control
		if not portrait.clip_contents:
			all_clipped = false
		var holder: Control = portrait.get_parent() as Control
		if holder == null or not holder.clip_contents:
			all_clipped = false
		if holder != null:
			var sc: Vector2 = portrait.scale
			var pos: Vector2 = portrait.position
			var w: float = portrait.size.x * sc.x
			var h: float = portrait.size.y * sc.y
			# Портрет целиком внутри контейнера-аватара: одинаковые поля по краям.
			if pos.x < -0.01 or pos.y < -0.01 or pos.x + w > holder.size.x + 0.01 or pos.y + h > holder.size.y + 0.01:
				all_inside = false
	t.check(all_clipped, "clip_contents включён и у портрета, и у его контейнера (6/6)")
	t.check(all_inside, "портрет 78×88 целиком помещается в контейнер (scale 0.64 + поля)")

	# Сам контрол портрета: минимальный размер 78×88 и clip_contents (HUD использует тот же).
	var portrait2: Control = (load(PORTRAIT_PATH) as GDScript).new()
	t.check(portrait2.clip_contents, "colonist_portrait: clip_contents=true уже при создании")
	t.equal(portrait2.custom_minimum_size, Vector2(78, 88), "colonist_portrait: размер 78×88 (API/размеры сохранены)")
	var u: Unit = Unit.new()
	u.id = 9001
	u.name = "Тест"
	u.gender = "female"
	u.age = 33
	tree.root.add_child(portrait2)
	await _frames(tree, 2)
	portrait2.call("set_unit", u)
	await _frames(tree, 2)
	t.check(portrait2.clip_contents, "colonist_portrait: после set_unit клип активен")
	t.equal(portrait2.size, Vector2(78, 88), "colonist_portrait: фактический размер 78×88")
	await _free(tree, portrait2)
	await _free(tree, wiz)
	return t.finish()
