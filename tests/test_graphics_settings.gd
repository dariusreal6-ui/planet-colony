class_name TestGraphicsSettings
extends RefCounted
## Этап Б: тесты настроек графики/интерфейса — пресеты, автоподбор, сохранение
## в settings.cfg, совместимость со старым API, экран «Графика и интерфейс».

const Graphics = preload("res://scripts/ui/graphics_settings.gd")
const TMP_GFX: String = "res://tests/tmp_graphics_settings.cfg"
const TMP_AUTO: String = "res://tests/tmp_graphics_auto.cfg"


static func run_all(tree: SceneTree) -> bool:
	var ok: bool = true
	ok = _test_presets_and_auto() and ok
	ok = _test_save_load() and ok
	ok = _test_legacy_and_clamps() and ok
	ok = _test_auto_first_run() and ok
	ok = await _test_settings_screen(tree) and ok
	return ok


static func _test_presets_and_auto() -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: пресеты графики и автоподбор")
	# Автопресет: GTX 1050/слабые/неизвестные → Medium, RTX 30/40 → High.
	t.equal(Graphics.auto_preset_for_adapter("NVIDIA GeForce GTX 1050"), "medium", "GTX 1050 → пресет Среднее")
	t.equal(Graphics.auto_preset_for_adapter("Intel(R) UHD Graphics 620"), "medium", "Intel UHD → Среднее (безопасный default)")
	t.equal(Graphics.auto_preset_for_adapter(""), "medium", "неизвестный адаптер → Среднее")
	t.equal(Graphics.auto_preset_for_adapter("NVIDIA GeForce RTX 4070"), "high", "RTX 4070 → Высокое")
	t.equal(Graphics.auto_preset_for_adapter("AMD Radeon RX 6800 XT"), "high", "RX 6800 → Высокое")
	# Авто UI Scale по разрешению: 2560×1080 ~115–120%, 1920×1080 ~100–110%, 1280×720 ~100%.
	var ui_2560: float = Graphics.auto_ui_scale_for(Vector2i(2560, 1080))
	var ui_1920: float = Graphics.auto_ui_scale_for(Vector2i(1920, 1080))
	var ui_1280: float = Graphics.auto_ui_scale_for(Vector2i(1280, 720))
	t.check(ui_2560 >= 1.15 and ui_2560 <= 1.2, "2560×1080 → UI scale 115–120%% (%.2f)" % ui_2560)
	t.check(ui_1920 >= 1.0 and ui_1920 <= 1.1, "1920×1080 → UI scale 100–110%% (%.2f)" % ui_1920)
	t.near(ui_1280, 1.0, 1e-6, "1280×720 → UI scale 100%")
	# Пресеты задают render scale / тени / MSAA / дальность / лимит / vsync.
	var s: GameSettings = GameSettings.new()
	s.apply_preset("low")
	t.equal(s.graphics_preset, "low", "low: пресет записан")
	t.near(s.graphics_render_scale, 0.65, 1e-6, "low: render scale 65%")
	t.equal(s.graphics_shadow_quality, GameSettings.GRAPHICS_SHADOW_OFF, "low: тени выключены")
	t.equal(s.graphics_msaa, 0, "low: MSAA выкл")
	t.near(s.graphics_draw_distance, 60.0, 1e-6, "low: дальность 60")
	t.equal(s.graphics_fps_limit, 60, "low: лимит 60 FPS")
	s.apply_preset("medium")
	t.equal(s.graphics_preset, "medium", "medium: пресет записан")
	t.near(s.graphics_render_scale, 0.9, 1e-6, "medium: render scale 90%")
	t.equal(s.graphics_shadow_quality, GameSettings.GRAPHICS_SHADOW_MEDIUM, "medium: тени средние")
	t.equal(s.graphics_msaa, 0, "medium: MSAA выкл")
	t.near(s.graphics_draw_distance, 80.0, 1e-6, "medium: дальность 80")
	t.equal(s.graphics_fps_limit, 0, "medium: без лимита FPS")
	t.check(s.graphics_vsync, "medium: VSync включён")
	s.apply_preset("high")
	t.near(s.graphics_render_scale, 1.0, 1e-6, "high: render scale 100%")
	t.equal(s.graphics_shadow_quality, GameSettings.GRAPHICS_SHADOW_HIGH, "high: тени высокие")
	t.equal(s.graphics_msaa, 1, "high: MSAA 2x")
	t.near(s.graphics_draw_distance, 120.0, 1e-6, "high: дальность 120")
	s.apply_preset("unknown")
	t.equal(s.graphics_preset, GameSettings.GRAPHICS_PRESET_CUSTOM, "неизвестный пресет → custom")
	return t.finish()


static func _test_save_load() -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: сохранение/загрузка графики и UI scale")
	var s: GameSettings = GameSettings.new()
	s.apply_preset("high")
	s.screen_width = 1920
	s.screen_height = 1080
	s.window_mode = GameSettings.WINDOW_MODE_WINDOWED
	s.fullscreen = false
	s.ui_scale = 1.3
	s.ui_scale_auto = false
	s.graphics_render_scale = 0.85
	s.graphics_draw_distance = 95.0
	s.graphics_msaa = 2
	s.graphics_shadow_quality = 3
	s.graphics_vsync = false
	s.graphics_fps_limit = 120
	s.graphics_preset = GameSettings.GRAPHICS_PRESET_CUSTOM
	s.save_to(TMP_GFX)
	var l: GameSettings = GameSettings.new()
	l.load_from(TMP_GFX)
	t.equal(l.graphics_preset, "custom", "загрузка: пресет custom")
	t.near(l.graphics_render_scale, 0.85, 1e-6, "загрузка: 3D render scale")
	t.near(l.graphics_draw_distance, 95.0, 1e-6, "загрузка: дальность")
	t.equal(l.graphics_msaa, 2, "загрузка: MSAA")
	t.equal(l.graphics_shadow_quality, 3, "загрузка: тени")
	t.check(not l.graphics_vsync, "загрузка: VSync выкл")
	t.equal(l.graphics_fps_limit, 120, "загрузка: лимит FPS")
	t.equal(l.screen_width, 1920, "загрузка: ширина окна")
	t.equal(l.screen_height, 1080, "загрузка: высота окна")
	t.equal(l.window_mode, "windowed", "загрузка: режим окна")
	t.near(l.ui_scale, 1.3, 1e-6, "загрузка: UI scale")
	t.check(not l.ui_scale_auto, "загрузка: ручной UI scale (авто выкл)")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_GFX))
	return t.finish()


static func _test_legacy_and_clamps() -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: совместимость fullscreen и санитайз")
	# Старый API fullscreen=true → exclusive fullscreen, переживает save/load.
	var s: GameSettings = GameSettings.new()
	s.fullscreen = true
	s.window_mode = GameSettings.WINDOW_MODE_WINDOWED
	s.sanitize()
	t.equal(s.window_mode, GameSettings.WINDOW_MODE_EXCLUSIVE, "fullscreen=true → exclusive fullscreen")
	t.check(s.fullscreen, "fullscreen остаётся true")
	s.save_to(TMP_GFX)
	var l: GameSettings = GameSettings.new()
	l.load_from(TMP_GFX)
	t.check(l.fullscreen, "загрузка: старый fullscreen=true сохранён")
	t.equal(l.window_mode, "exclusive", "загрузка: режим exclusive")
	# Режим borderless не считается fullscreen-флагом старого API.
	l.window_mode = "borderless"
	l.fullscreen = false
	l.sanitize()
	t.equal(l.window_mode, "borderless", "borderless сохраняется при fullscreen=false")
	# Зажим значений.
	var c: GameSettings = GameSettings.new()
	c.ui_scale = 5.0
	c.graphics_render_scale = 5.0
	c.graphics_draw_distance = 500.0
	c.graphics_msaa = 99
	c.graphics_fps_limit = 77
	c.sanitize()
	t.near(c.ui_scale, GameSettings.UI_SCALE_MAX, 1e-6, "UI scale зажат до 140%%")
	t.near(c.graphics_render_scale, 1.0, 1e-6, "render scale зажат до 100%%")
	t.near(c.graphics_draw_distance, 120.0, 1e-6, "дальность зажата до 120")
	t.equal(c.graphics_msaa, 2, "MSAA зажат до 4x")
	t.equal(c.graphics_fps_limit, 0, "неизвестный лимит FPS → без лимита")
	c.ui_scale = 0.1
	c.graphics_render_scale = 0.1
	c.graphics_draw_distance = 1.0
	c.graphics_msaa = -5
	c.sanitize()
	t.near(c.ui_scale, GameSettings.UI_SCALE_MIN, 1e-6, "UI scale зажат до 80%%")
	t.near(c.graphics_render_scale, 0.5, 1e-6, "render scale зажат до 50%%")
	t.near(c.graphics_draw_distance, 60.0, 1e-6, "дальность зажата до 60")
	t.equal(c.graphics_msaa, 0, "MSAA зажат до выкл")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_GFX))
	return t.finish()


static func _test_auto_first_run() -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: автовыбор первого запуска")
	# Старый settings.cfg без нового ключа graphics/preset.
	var old_cfg: ConfigFile = ConfigFile.new()
	old_cfg.set_value("audio", "master", 0.3)
	old_cfg.set_value("video", "fullscreen", false)
	old_cfg.set_value("video", "ui_scale", 0.95)
	old_cfg.set_value("graphics", "shadow_quality", 1)
	old_cfg.save(TMP_AUTO)
	var s: GameSettings = GameSettings.new()
	s.load_from(TMP_AUTO)
	var want_preset: String = Graphics.auto_preset_for_adapter(String(RenderingServer.get_video_adapter_name()))
	t.equal(s.graphics_preset, want_preset, "нет ключа preset → авто-пресет по адаптеру (%s)" % want_preset)
	t.equal(s.graphics_preset, "medium", "GTX 1050/неизвестный → Medium")
	t.equal(s.window_mode, "borderless", "первый запуск: borderless нативный экран")
	t.equal(s.screen_width, 0, "первый запуск: нативное разрешение (0 = экран)")
	var want_ui: float = Graphics.auto_ui_scale_for(Graphics.screen_size())
	t.near(s.ui_scale, want_ui, 1e-6, "первый запуск: UI scale по разрешению экрана (%.2f)" % want_ui)
	t.check(s.ui_scale_auto, "первый запуск: UI scale в авто-режиме")
	t.near(s.master_volume, 0.3, 1e-6, "старые настройки звука не потеряны")
	# Авто-выбор сохранён в файл (новый ключ появился).
	var check_cfg: ConfigFile = ConfigFile.new()
	t.equal(check_cfg.load(TMP_AUTO), OK, "авто-настройки записаны в settings.cfg")
	t.check(check_cfg.has_section_key("graphics", "preset"), "в файле появился graphics/preset")
	t.check(check_cfg.has_section_key("graphics", "render_scale"), "в файле появился graphics/render_scale")
	# Явный выбор пользователя не перетирается при следующей загрузке.
	s.apply_preset("high")
	s.ui_scale = 1.35
	s.ui_scale_auto = false
	s.window_mode = "windowed"
	s.fullscreen = false
	s.screen_width = 1920
	s.screen_height = 1080
	s.graphics_fps_limit = 120
	s.save_to(TMP_AUTO)
	var l: GameSettings = GameSettings.new()
	l.load_from(TMP_AUTO)
	t.equal(l.graphics_preset, "high", "явный пресет high пережил перезапуск")
	t.near(l.ui_scale, 1.35, 1e-6, "явный UI scale не перетёрт авто")
	t.check(not l.ui_scale_auto, "ручной UI scale остаётся ручным")
	t.equal(l.window_mode, "windowed", "явный режим окна сохранён")
	t.equal(l.screen_width, 1920, "явное разрешение сохранено")
	t.equal(l.graphics_fps_limit, 120, "явный лимит FPS сохранён")
	# Отсутствующий файл не падает и не создаёт мусор в res://.
	var fresh: GameSettings = GameSettings.new()
	fresh.load_from("res://tests/__no_such_graphics_settings__.cfg")
	t.equal(fresh.graphics_preset, want_preset, "нет файла → авто-пресет")
	t.check(not FileAccess.file_exists("res://tests/__no_such_graphics_settings__.cfg"), "отсутствующий файл не создаётся")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_AUTO))
	return t.finish()


static func _test_settings_screen(tree: SceneTree) -> bool:
	var t: MiniTest = MiniTest.new("Этап Б: секция «Графика и интерфейс» и живое применение")
	var data: GameData = GameData.get_instance()
	var s: GameSettings = GameSettings.new()
	s.window_mode = "windowed"
	s.fullscreen = false
	s.screen_width = 1280
	s.screen_height = 720
	s.ui_scale = 1.0
	var screen: SettingsScreen = SettingsScreen.new()
	screen.save_path = TMP_GFX
	screen.setup(s, data)
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	t.check(screen._preset_picker != null and screen._preset_picker.item_count == 4, "секция: пресет (Низкое/Среднее/Высокое/Настраиваемое)")
	t.check(screen._resolution_picker != null and screen._resolution_picker.item_count == Graphics.RESOLUTIONS.size() + 1, "секция: разрешение (нативное + 3)")
	t.check(screen._window_mode_picker != null and screen._window_mode_picker.item_count == 3, "секция: режим окна (3)")
	t.check(screen._ui_scale != null and is_equal_approx(screen._ui_scale.min_value, GameSettings.UI_SCALE_MIN) and is_equal_approx(screen._ui_scale.max_value, GameSettings.UI_SCALE_MAX), "секция: UI Scale 80–140%%")
	t.check(screen._vsync != null, "секция: VSync")
	t.check(screen._fps_limit_picker != null and screen._fps_limit_picker.item_count == 4, "секция: лимит FPS (30/60/120/без лимита)")
	t.check(screen._render_scale != null and is_equal_approx(screen._render_scale.min_value, 0.5) and is_equal_approx(screen._render_scale.max_value, 1.0), "секция: 3D Render Scale 50–100%%")
	t.check(screen._shadow_quality != null and screen._shadow_quality.item_count == 4, "секция: качество теней (4)")
	t.check(screen._msaa_picker != null and screen._msaa_picker.item_count == 3, "секция: MSAA (выкл/2x/4x)")
	t.check(screen._draw_distance != null and is_equal_approx(screen._draw_distance.min_value, 60.0) and is_equal_approx(screen._draw_distance.max_value, 120.0), "секция: дальность 60–120")
	# Пресет применяется сразу и сохраняется.
	screen._preset_picker.select(0)
	screen._on_preset_selected(0)
	t.equal(s.graphics_preset, "low", "живое применение: пресет low")
	t.near(s.graphics_render_scale, 0.65, 1e-6, "живое применение: render scale 65%")
	t.equal(s.graphics_shadow_quality, 0, "живое применение: тени выкл")
	t.equal(screen._preset_picker.selected, 0, "пикер пресета синхронизирован")
	var saved: GameSettings = GameSettings.new()
	saved.load_from(TMP_GFX)
	t.equal(saved.graphics_preset, "low", "живое применение: пресет сохранён в cfg")
	t.near(saved.graphics_render_scale, 0.65, 1e-6, "живое применение: render scale сохранён")
	# Ручное изменение параметра → пресет «Настраиваемое», сохраняется.
	screen._shadow_quality.select(3)
	screen._shadow_quality.item_selected.emit(3)
	t.equal(s.graphics_preset, "custom", "ручной параметр → пресет Настраиваемое")
	t.equal(screen._preset_picker.selected, 3, "пикер показывает Настраиваемое")
	t.equal(s.graphics_shadow_quality, 3, "ручные тени высокие")
	# UI Scale вручную: применяется, сохраняется, авто выключается.
	screen._ui_scale.value = 1.3
	t.near(s.ui_scale, 1.3, 1e-6, "UI Scale вручную = 130%")
	t.check(not s.ui_scale_auto, "ручной UI Scale выключает авто")
	# Возврат к разумному состоянию, чтобы не влиять на следующие тесты.
	s.ui_scale = 1.0
	s.ui_scale_auto = true
	s.graphics_fps_limit = 0
	s.graphics_vsync = true
	s.apply()
	screen.queue_free()
	await tree.process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_GFX))
	return t.finish()
