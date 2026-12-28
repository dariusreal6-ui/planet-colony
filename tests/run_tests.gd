extends SceneTree
## Точка запуска тестов ядра (headless):
##   godot --headless --path . --script res://tests/run_tests.gd
## Код возврата 0 — все тесты прошли, 1 — есть провалы (удобно для CI).

const TestWildlifeScript = preload("res://tests/test_wildlife.gd")
const TestContentScript = preload("res://tests/test_content.gd")
const TestProgressionScript = preload("res://tests/test_progression.gd")
const TestStartEconomyScript = preload("res://tests/test_start_economy.gd")
const TestStartSetupScript = preload("res://tests/test_start_setup.gd")
const TestFootprintScript = preload("res://tests/test_footprint.gd")
const TestNetworkLocalScript = preload("res://tests/test_network_local.gd")
const TestCombatPairsScript = preload("res://tests/test_combat_pairs.gd")
const TestAutoSquadScript = preload("res://tests/test_auto_squad.gd")
const TestWizardUiScript = preload("res://tests/test_wizard_ui.gd")
const TestFogScript = preload("res://tests/test_fog.gd")
const TestFatigueScript = preload("res://tests/test_fatigue.gd")
const TestMorningScript = preload("res://tests/test_morning.gd")
const TestRustCoreScript = preload("res://tests/test_rust_core.gd")
const TestGraphicsSettingsScript = preload("res://tests/test_graphics_settings.gd")
const TestPerfStageBScript = preload("res://tests/test_perf_stage_b.gd")
const TestUiGeometryScript = preload("res://tests/test_ui_geometry.gd")


func _initialize() -> void:
	print("=== Planet Colony: тесты ядра ===")
	var ok: bool = TestCore.run_all()
	print("=== Planet Colony: тесты этапа 3 (фракции, настройки, лобби, экраны) ===")
	ok = await TestUi.run_all(root) and ok
	print("=== Planet Colony: тесты мастера новой игры (пресеты, вкладки, аватары) ===")
	ok = await TestWizardUiScript.run_all(self) and ok
	print("=== Planet Colony: тесты этапа 5 (вертикальный срез) ===")
	ok = TestStage5.run_all() and ok
	print("=== Planet Colony: тесты этапа 6 (глобальная карта, query_actions, виды) ===")
	ok = TestViews.run_all() and ok
	print("=== Planet Colony: тесты визуала и видов (текстуры, кадр, переключение, меню ПКМ) ===")
	ok = await TestVisual.run_all(self) and ok
	print("=== Planet Colony: тесты этапа A (расписание, приоритеты, команды SET_PRIORITY/SET_SCHEDULE) ===")
	ok = TestSchedule.run_all() and ok
	print("=== Planet Colony: тесты этапа B (поведение по расписанию и приоритетам) ===")
	ok = TestBehavior.run_all() and ok
	print("=== Planet Colony: тесты этапа B UI (вкладки «График» и «Работы») ===")
	ok = await TestBehaviorUi.run_all(self) and ok
	print("=== Planet Colony: тесты этапа C (экономика: мастерская, рецепты, наука, металлургия) ===")
	ok = await TestEconomy.run_all(self) and ok
	print("=== Planet Colony: тесты лесного цикла (конечный лес, лесопилка, рубка/переноска, saw_planks) ===")
	ok = TestForestry.run_all() and ok
	print("=== Planet Colony: тесты исследований (эффекты технологий, дерево, реальная интеграция) ===")
	ok = TestResearchEffects.run_all() and ok
	print("=== Planet Colony: тесты очереди исследований (WC3-очередь, материалы, отмена/перемещение, хеш) ===")
	ok = TestResearchQueue.run_all() and ok
	print("=== Planet Colony: тесты сохранений/загрузки и локальной синхронизации ===")
	ok = TestSaveSystem.run_all() and ok
	print("=== Planet Colony: тесты наполнения мира (ягоды, зайцы, норы, охота, еда, переработка) ===")
	ok = TestWildlifeScript.run_all() and ok
	print("=== Planet Colony: тесты контента (плавильня, поварня, кожевенная мастерская, экипировка, технологии) ===")
	ok = TestContentScript.run_all() and ok
	print("=== Planet Colony: тесты поздней экономики (инструменты, снаряжение, таверна, радость, Пиршество) ===")
	ok = TestProgressionScript.run_all() and ok
	print("=== Planet Colony: тесты нового старта (склад, ратуша, золото, обмен, носильщики) ===")
	ok = TestStartEconomyScript.run_all() and ok
	print("=== Planet Colony: тесты генерации/старта (карта 14..64, старт у ресурсов, происхождения, ростер) ===")
	ok = TestStartSetupScript.run_all() and ok
	print("=== Planet Colony: тесты 271 гекс/лимит 10 на клетку/200 на сектор/многоcелочные здания (footprint 1..6) ===")
	ok = TestFootprintScript.run_all() and ok
	print("=== Planet Colony: v16 лимиты 10/200, отряды, парные дуэли, кубики, резисты, технологии ===")
	ok = TestCombatPairsScript.run_all() and ok
	print("=== Planet Colony: v17 автосбор отряда за 5 с, фикс отбрасывания при приказе, ASSIGN_BUILD (ядро) ===")
	ok = TestAutoSquadScript.run_all() and ok
	print("=== Planet Colony: v17 туман войны (видимость радиус 4, память, сектора, save/load) ===")
	ok = TestFogScript.run_all() and ok
	print("=== Planet Colony: v17 сон без обязательных 6 часов и усталость (sleep_debt) ===")
	ok = TestFatigueScript.run_all() and ok
	print("=== Planet Colony: v18 утренний старт 08:00, день 4800, сон 5ч, приказ поверх сна, gather ===")
	ok = TestMorningScript.run_all() and ok
	print("=== Planet Colony: Rust core (GDExtension PlanetNative + GDScript fallback) ===")
	ok = TestRustCoreScript.run_all() and ok
	print("=== Planet Colony: этап Б — настройки графики/UI Scale/пресеты/автоподбор ===")
	ok = await TestGraphicsSettingsScript.run_all(self) and ok
	print("=== Planet Colony: этап Б — dirty-оверлеи и таймеры синка 3D ===")
	ok = await TestPerfStageBScript.run_all(self) and ok
	print("=== Planet Colony: этап В — геометрия HUD (состояния × 1280×720/1920×1080/2560×1080 × UI Scale 100–140%) ===")
	ok = await TestUiGeometryScript.run_all(self) and ok
	print("=== Planet Colony: тесты этапа 1 (управление и время) ===")
	ok = await TestControl.run_all(self) and ok
	print("=== Planet Colony: тесты сети (сериализация команд, import_remote, лобби, мини-lockstep) ===")
	ok = TestNetworkLocalScript.run_all() and ok
	print("=== Итог: %s ===" % ("ВСЕ ТЕСТЫ ПРОЙДЕНЫ" if ok else "ЕСТЬ ПРОВАЛЫ"))
	quit(0 if ok else 1)
