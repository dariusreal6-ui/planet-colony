class_name TestBehaviorUi
extends RefCounted
## UI-тесты этапа B: вкладки «График» и «Работы» панели колониста.
## Панель только отправляет команды SET_SCHEDULE / SET_PRIORITY через очередь;
## проверяем реальное применение, отказы, подсказки и быстрый старт в настоящей партии.


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = await _test_panel_controls(tree) and ok
	ok = await _test_real_game_quick_start(tree) and ok
	return ok


static func _test_panel_controls(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Этап B UI: вкладки «График» и «Работы» отправляют команды")
	var data: GameData = GameData.get_instance()
	var session: GameSession = TestStage5._flat_session()
	var w: WorldState = session.world
	TestBehavior._base(session)
	var u: Unit = TestStage5._spawn(data, w, 1, Vector2i(4, 4), {
		"mining": 1, "construction": 1, "plants": 1, "cooking": 1, "intellectual": 1,
	})
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	tree.root.add_child(screen)
	await tree.process_frame
	screen.selection.select_units([u.id])
	screen._refresh_colonist_panel()

	# --- Состав панели ---
	t.check(screen._colonist_panel != null, "панель колониста создана")
	t.equal(screen._colonist_tab_buttons.size(), 4, "четыре вкладки: Обзор, График, Работы, Навыки")
	t.equal(screen._colonist_mode, GameScreen.COLONIST_MODE_OVERVIEW, "по умолчанию открыт обзор")
	t.check(screen._colonist_overview.visible and not screen._colonist_schedule_editor.visible and not screen._colonist_work_editor.visible, "в обзоре редакторы скрыты")
	t.equal(screen._schedule_hour_buttons.size(), 24, "в графике 24 часовые кнопки")
	t.equal(screen._schedule_day_buttons.size(), 2, "переключатель будней и выходных")
	t.equal(screen._schedule_brush_buttons.size(), 4, "палитра из 4 блоков расписания")
	t.equal(screen._priority_buttons.size(), data.work_type_ids().size(), "строки приоритетов для всех видов работ")
	var mining_buttons: Array = screen._priority_buttons["mining"] as Array
	t.equal(mining_buttons.size(), data.work_priority_max() + 1, "у работы кнопки 0..4")

	# --- Переключение вкладок и обновление панели ничего не пишут в мир ---
	var h0: int = session.state_hash()
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SCHEDULE)
	screen._on_schedule_day_selected(Unit.DAY_KIND_WEEKEND)
	screen._on_schedule_brush_selected(Unit.BLOCK_REST)
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_WORK)
	screen._refresh_colonist_panel()
	t.equal(session.state_hash(), h0, "открытие вкладок и обновление панели не меняют state_hash")
	t.equal(w.command_queue.count, 0, "переключение вкладок не создаёт команд")

	# --- График: устанавливаем отдых в воскресенье 09:00 ---
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SCHEDULE)
	t.check(screen._colonist_schedule_editor.visible and not screen._colonist_overview.visible and not screen._colonist_work_editor.visible, "вкладка «График» показывает редактор расписания")
	t.check((screen._colonist_tab_buttons[GameScreen.COLONIST_MODE_SCHEDULE] as Button).button_pressed, "активная вкладка «График» подсвечена")
	t.check((screen._schedule_day_buttons[Unit.DAY_KIND_WEEKDAY] as Button).button_pressed, "при входе выбран текущий будний день")
	t.equal(screen._schedule_brush, Unit.BLOCK_REST, "ранее выбранная кисть «Отдых» сохранилась")
	screen._on_schedule_day_selected(Unit.DAY_KIND_WEEKEND)
	t.check((screen._schedule_day_buttons[Unit.DAY_KIND_WEEKEND] as Button).button_pressed, "выбран вид дня «Выходной»")
	t.check((screen._schedule_brush_buttons[Unit.BLOCK_REST] as Button).button_pressed, "выбрана кисть «Отдых»")
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKEND, 9), Unit.BLOCK_FREE, "до клика воскресенье 09:00 — свободное время")
	screen._on_schedule_hour_pressed(9)
	t.equal(w.command_queue.count, 1, "клик по часу ставит SET_SCHEDULE в очередь")
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKEND, 9), Unit.BLOCK_FREE, "до исполнения команды расписание не меняется (UI не пишет мир напрямую)")
	session.step_ticks(data.input_delay())
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKEND, 9), Unit.BLOCK_REST, "после input_delay команда применила отдых")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_edit_message.visible, "сообщение о сохранении видно в редакторе")
	t.check(screen._colonist_edit_message.text.find("Сохранено") >= 0, "панель подтверждает сохранение")
	t.check(screen._colonist_edit_message.text.find("Отдых") >= 0, "подтверждение называет установленный блок")
	t.check(screen._schedule_hour_buttons[9].tooltip_text.find("Отдых") >= 0, "подсказка часа обновилась по состоянию мира")
	t.near(screen._colonist_edit_message.get_theme_color("font_color").r, UiTheme.ACCENT.r, 0.01, "успех выделен акцентным цветом")

	# --- Отказ: нельзя убрать ночной сон сверх минимума ---
	screen._on_schedule_day_selected(Unit.DAY_KIND_WEEKDAY)
	screen._on_schedule_brush_selected(Unit.BLOCK_WORK)
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 0), Unit.BLOCK_SLEEP, "будний день 00:00 по умолчанию — сон")
	t.equal(u.sleep_hours(Unit.DAY_KIND_WEEKDAY), 8, "в буднем шаблоне 8 часов сна")
	screen._on_schedule_hour_pressed(0)
	session.step_ticks(data.input_delay())
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 0), Unit.BLOCK_WORK, "первый час сна можно заменить работой (8 -> 7 >= 6)")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_edit_message.text.find("Сохранено") >= 0, "замена первого часа сна принята и подтверждена")
	screen._on_schedule_hour_pressed(1)
	session.step_ticks(data.input_delay())
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 1), Unit.BLOCK_WORK, "второй час сна можно заменить (7 -> 6 >= 6)")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_edit_message.text.find("Сохранено") >= 0, "замена второго часа сна принята")
	screen._on_schedule_hour_pressed(2)
	session.step_ticks(data.input_delay())
	t.equal(u.schedule_block_at(Unit.DAY_KIND_WEEKDAY, 2), Unit.BLOCK_SLEEP, "третий час сна убрать нельзя (6 -> 5 < 6) — расписание прежнее")
	t.equal(String(session.commands.last_result.get("reason", "")).begins_with("sleep_below_min"), true, "причина отказа — sleep_below_min")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_edit_message.text.find("Не применено") >= 0, "панель показывает отказ")
	t.check(screen._colonist_edit_message.text.find("сон должен быть не меньше") >= 0 and screen._colonist_edit_message.text.find("6") >= 0, "отказ объясняет минимум сна (6 ч)")
	t.near(screen._colonist_edit_message.get_theme_color("font_color").r, UiTheme.WARN.r, 0.01, "отказ выделен предупреждающим цветом")

	# --- Работы: приоритет через кнопку ---
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_WORK)
	t.check(screen._colonist_work_editor.visible and not screen._colonist_overview.visible and not screen._colonist_schedule_editor.visible, "вкладка «Работы» показывает приоритеты")
	t.check(not (screen._priority_buttons["mining"] as Array)[3].disabled, "доступная работа (горное дело 1) разрешена")
	t.check((screen._priority_buttons["crafting"] as Array)[1].disabled, "недоступная работа (ремесло 0) запрещена в UI")
	t.check((screen._priority_buttons["crafting"] as Array)[4].disabled, "все положительные приоритеты недоступной работы запрещены")
	t.check(not (screen._priority_buttons["crafting"] as Array)[0].disabled, "выключить любую работу (0) можно всегда")
	t.equal(u.priority_of("mining"), 0, "до клика приоритет добычи 0")
	screen._on_priority_pressed("mining", 3)
	session.step_ticks(data.input_delay())
	t.equal(u.priority_of("mining"), 3, "клик по кнопке 3 поставил приоритет добычи 3")
	screen._refresh_colonist_panel()
	t.check((screen._priority_buttons["mining"] as Array)[3].button_pressed, "кнопка 3 подсвечена по состоянию мира")
	t.check(not (screen._priority_buttons["mining"] as Array)[0].button_pressed, "кнопка 0 больше не подсвечена")
	t.check(screen._colonist_edit_message.text.find("«Добыча»: приоритет 3") >= 0, "панель подтверждает новый приоритет")

	# --- Отказ правила уровня 0 (даже если команду отправить в обход disabled) ---
	screen._on_priority_pressed("crafting", 1)
	session.step_ticks(data.input_delay())
	t.equal(u.priority_of("crafting"), 0, "ремесло с уровнем 0 не включается")
	screen._refresh_colonist_panel()
	t.check(screen._colonist_edit_message.text.find("Не применено") >= 0, "отказ по навыку показан в панели")
	t.check(screen._colonist_edit_message.text.find("навык ещё слишком низкий") >= 0, "отказ объясняет нехватку навыка")

	# --- Этап C: «Быстрый старт» применяет ролевой шаблон, доступ по навыку и уже заданные значения учитываются ---
	screen._on_enable_available_priorities()
	session.step_ticks(data.input_delay())
	t.equal(u.priority_of("mining"), 3, "уже выставленный приоритет 3 сохранён")
	t.equal(u.priority_of("construction"), 4, "роль строителя: стройка получила наивысший приоритет 4")
	t.equal(u.priority_of("research"), 2, "роль строителя: исследования получили приоритет 2")
	for wt: String in ["cooking", "plants", "animals", "crafting", "medicine", "haul", "clean"]:
		t.equal(u.priority_of(wt), 0, "работа %s вне ролевого шаблона осталась выключенной" % wt)
	screen._refresh_colonist_panel()
	t.check((screen._priority_buttons["construction"] as Array)[4].button_pressed, "кнопки показывают проставленные ролевые приоритеты")
	t.check((screen._priority_buttons["research"] as Array)[2].button_pressed, "кнопка исследований подсвечена на 2")
	t.check(screen._colonist_edit_message.text.find("«Исследования»: приоритет 2") >= 0, "подтверждение последней команды быстрого старта видно")

	# --- Сброс всех приоритетов ---
	screen._on_reset_priorities()
	session.step_ticks(data.input_delay())
	var all_zero: bool = true
	for wt3: String in data.work_type_ids():
		if u.priority_of(wt3) != 0:
			all_zero = false
	t.check(all_zero, "кнопка «Сброс» выключает все работы")
	screen._refresh_colonist_panel()
	t.check((screen._priority_buttons["mining"] as Array)[0].button_pressed, "после сброса подсвечен 0")
	t.check(screen._colonist_edit_message.text.find("выключено") >= 0, "панель сообщает о выключении")

	# --- Этап D: вкладка «Навыки» — уровни, опыт и прогресс, только чтение мира ---
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SKILLS)
	t.check(screen._colonist_skills_editor.visible and not screen._colonist_overview.visible and not screen._colonist_work_editor.visible and not screen._colonist_schedule_editor.visible, "вкладка «Навыки» показывает список навыков вместо других редакторов")
	t.equal(screen._skill_rows.size(), 12, "в списке все 12 навыков RimWorld")
	t.check((screen._colonist_tab_buttons[GameScreen.COLONIST_MODE_SKILLS] as Button).button_pressed, "вкладка «Навыки» подсвечена")
	var mining_row: Dictionary = screen._skill_rows["mining"] as Dictionary
	var mining_bar: ProgressBar = mining_row["bar"] as ProgressBar
	var mining_lvl: Label = mining_row["level"] as Label
	var mining_title: Label = mining_row["title"] as Label
	t.equal(mining_title.text, "Горное дело", "строка навыка использует название из skills.json")
	t.check(mining_lvl.text.find("ур. 1") >= 0, "уровень горного дела показан из Unit.skills")
	t.near(mining_bar.value, 0.0, 1e-6, "без опыта полоса прогресса пуста")
	var crafting_lvl: Label = (screen._skill_rows["crafting"] as Dictionary)["level"] as Label
	t.check(crafting_lvl.text.find("ур. 0") >= 0, "нулевой навык ремесла честно показан как ур. 0")
	u.add_skill_xp("mining", 40.0, data)
	screen._refresh_colonist_panel()
	t.check(mining_bar.value > 0.0 and mining_bar.value < 1.0, "накопленный опыт отображается долей полосы")
	t.check(mining_lvl.text.find("%") >= 0, "подпись уровня показывает процент до следующего")
	var h_skills: int = session.state_hash()
	screen._refresh_colonist_panel()
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SKILLS)
	t.equal(session.state_hash(), h_skills, "обновление и переключение вкладки навыков не меняют state_hash")

	# --- Снятие выделения возвращает обзор ---
	screen.selection.clear()
	screen._refresh_colonist_panel()
	t.equal(screen._colonist_mode, GameScreen.COLONIST_MODE_OVERVIEW, "без выделения панель возвращается к обзору")
	t.check(screen._colonist_overview.visible and not screen._colonist_work_editor.visible and not screen._colonist_skills_editor.visible, "редакторы скрыты, обзор снова видим")
	t.equal(screen._colonist_name.text, "не выбран", "заголовок снова «не выбран»")

	tree.root.remove_child(screen)
	screen.queue_free()
	await tree.process_frame
	return t.finish()


static func _test_real_game_quick_start(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Этап B UI: быстрый старт приоритетов в настоящей партии")
	var data: GameData = GameData.get_instance()
	# Настоящий мир из GameBootstrap: стартовая колония, трое колонистов, реальные навыки.
	var session: GameSession = GameSession.new(data.default_seed(), data, [])
	var screen: GameScreen = GameScreen.new()
	screen.setup(session, "human")
	tree.root.add_child(screen)
	await tree.process_frame
	var units: Array[Unit] = session.world.units_in_sector(screen.sector_id, 1)
	t.check(units.size() >= 3, "в стартовом секторе есть колонисты")
	var u: Unit = units[0]
	screen.selection.select_units([u.id])
	screen._refresh_colonist_panel()
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_WORK)
	t.check(u.priority_of("mining") == 0, "новая партия: все приоритеты выключены (0)")
	t.check(not screen._priority_preset_btn.disabled, "кнопка быстрого старта доступна игроку")
	screen._on_enable_available_priorities()
	session.step_ticks(data.input_delay())
	t.equal(u.priority_of("mining"), 2, "строитель: базовая добыча с приоритетом 2")
	t.equal(u.priority_of("construction"), 4, "строитель: стройка важнее всего (4)")
	t.equal(u.priority_of("crafting"), 3, "строитель: ремесло доступно со старта (3)")
	t.equal(u.priority_of("research"), 2, "строитель: может подменить учёного на исследованиях (2)")
	t.equal(u.priority_of("medicine"), 0, "медицина без навыка остаётся выключенной")
	t.equal(u.priority_of("clean"), 0, "уборка не входит в ролевой шаблон и остаётся выключенной")
	screen._on_colonist_tab_pressed(GameScreen.COLONIST_MODE_SKILLS)
	t.check(((screen._skill_rows["crafting"] as Dictionary)["level"] as Label).text.find("ур. 1") >= 0, "в настоящей партии стартовый crafting 1 виден во вкладке «Навыки»")
	screen._refresh_colonist_panel()
	var h_skill_game: int = session.state_hash()
	screen._refresh_colonist_panel()
	t.equal(session.state_hash(), h_skill_game, "вкладка навыков в настоящей партии только читает состояние")
	tree.root.remove_child(screen)
	screen.queue_free()
	await tree.process_frame
	return t.finish()
