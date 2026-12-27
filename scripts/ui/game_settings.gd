class_name GameSettings
extends RefCounted
## Настройки игры: звук, режим окна, ник и выбранная фракция.
## Хранятся в user://settings.cfg (ConfigFile). UI меняет поля и вызывает apply().
## Также: режим отладки, масштаб окна и настройки клавиш (действие -> код клавиши).

const DEFAULT_PATH: String = "user://settings.cfg"

## Этап Б: пресеты/движковые настройки графики и UI scale (см. graphics_settings.gd).
const Graphics = preload("res://scripts/ui/graphics_settings.gd")

## Масштаб интерфейса (окно): 1.0 — обычный, 0.75..1.5.
const UI_SCALE_MIN: float = 0.8
const UI_SCALE_MAX: float = 1.4
## Пресеты графики: low / medium / high; custom — пользователь менял параметры вручную.
const GRAPHICS_PRESET_LOW: String = "low"
const GRAPHICS_PRESET_MEDIUM: String = "medium"
const GRAPHICS_PRESET_HIGH: String = "high"
const GRAPHICS_PRESET_CUSTOM: String = "custom"
const GRAPHICS_PRESET_TITLES: Dictionary = {"low": "Низкое", "medium": "Среднее", "high": "Высокое", "custom": "Настраиваемое"}
const GRAPHICS_PRESET_ORDER: Array[String] = ["low", "medium", "high"]
## Режимы окна: exclusive (полный экран), borderless (без рамок = нативный экран), windowed.
const WINDOW_MODE_EXCLUSIVE: String = "exclusive"
const WINDOW_MODE_BORDERLESS: String = "borderless"
const WINDOW_MODE_WINDOWED: String = "windowed"
const WINDOW_MODE_TITLES: Dictionary = {"exclusive": "Полный экран", "borderless": "Без рамок", "windowed": "В окне"}
const GRAPHICS_FPS_LIMITS: Array[int] = [30, 60, 120, 0]
const GRAPHICS_FPS_TITLES: Array[String] = ["30", "60", "120", "Без лимита"]
const GRAPHICS_MSAA_TITLES: Array[String] = ["Выкл", "2x", "4x"]
## Графика 3D-вида поселения: качество теней (0 — выкл, 1 — низкое, 2 — среднее, 3 — высокое).
const GRAPHICS_SHADOW_OFF: int = 0
const GRAPHICS_SHADOW_LOW: int = 1
const GRAPHICS_SHADOW_MEDIUM: int = 2
const GRAPHICS_SHADOW_HIGH: int = 3
const GRAPHICS_SHADOW_MAX: int = 3
const GRAPHICS_SHADOW_TITLES: Array[String] = ["Выкл", "Низкое", "Среднее", "Высокое"]
## Действия, для которых можно переназначить клавишу (настройки клавиш).
const ACTIONS: Array[String] = ["pause", "speed_up", "speed_down", "toggle_view", "menu"]
## Значения клавиш по умолчанию: действие -> код клавиши (Key).
const DEFAULT_KEYS: Dictionary = {
	"pause": KEY_SPACE,
	"speed_up": KEY_EQUAL,
	"speed_down": KEY_MINUS,
	"toggle_view": KEY_TAB,
	"menu": KEY_ESCAPE,
}
const ACTION_TITLES: Dictionary = {
	"pause": "Пауза",
	"speed_up": "Быстрее",
	"speed_down": "Медленнее",
	"toggle_view": "Карта / сектор",
	"menu": "Меню игры",
}

var master_volume: float = 0.8
var music_volume: float = 0.6
var sfx_volume: float = 0.8
var fullscreen: bool = false
var nickname: String = "Игрок"
var faction: String = "human"
## Режим отладки (по умолчанию выключен): tick, seed, state_hash, журнал решений.
var debug_mode: bool = false
## Масштаб интерфейса (окна).
var ui_scale: float = 1.0
## Этап Б: UI scale подобран автоматически по разрешению экрана (сбрасывается
## в false, когда пользователь двигает слайдер). При смене разрешения авто-режим
## пересчитывает масштаб (2560×1080 → 118%, 1920×1080 → 105%, 1280×720 → 100%).
var ui_scale_auto: bool = true
## Разрешение окна: 0×0 — нативное (размер экрана). Для borderless всегда экран.
var screen_width: int = 0
var screen_height: int = 0
var window_mode: String = WINDOW_MODE_WINDOWED
## Этап Б: графика (пресет + отдельные параметры).
var graphics_preset: String = GRAPHICS_PRESET_MEDIUM
var graphics_render_scale: float = 0.9
var graphics_draw_distance: float = 80.0
var graphics_msaa: int = 0
var graphics_vsync: bool = true
var graphics_fps_limit: int = 0
## Подсказки управления внизу глобальной карты (можно скрыть).
var show_map_hints: bool = true
## Графика 3D-вида поселения (только отображение, на симуляцию не влияет):
## качество мягких теней, частицы погоды (дождь/снег/туман), туман Environment,
## облака, проявляющиеся при отдалении камеры.
var graphics_shadow_quality: int = GRAPHICS_SHADOW_MEDIUM
var graphics_weather_effects: bool = true
var graphics_fog: bool = true
var graphics_clouds: bool = true
## HUD-отображение (v7): подписи жил, полосы прогресса зданий, HP-полоски,
## порог дистанции (zoom), до которого плавно проявляются шкалы/HP.
var hud_resource_labels: bool = true
var hud_progress_bars: bool = true
var hud_health_bars: bool = true
var hud_reveal_zoom: float = 18.0
## Переназначенные клавиши: действие -> код клавиши (нет записи — значение по умолчанию).
var keys: Dictionary = {}


func load_from(path: String = DEFAULT_PATH) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var file_ok: bool = cfg.load(path) == OK
	if not file_ok:
		# Первый запуск: новый ключ graphics/preset отсутствует → авто-настройки
		# (Medium для GTX 1050 / безопасный default, UI scale по разрешению экрана).
		_auto_first_run(path, path == DEFAULT_PATH)
		return
	master_volume = clampf(float(cfg.get_value("audio", "master", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	ui_scale = clampf(float(cfg.get_value("video", "ui_scale", ui_scale)), UI_SCALE_MIN, UI_SCALE_MAX)
	nickname = sanitize_nickname(String(cfg.get_value("profile", "nickname", nickname)))
	faction = String(cfg.get_value("profile", "faction", faction))
	debug_mode = bool(cfg.get_value("game", "debug_mode", debug_mode))
	show_map_hints = bool(cfg.get_value("game", "show_map_hints", show_map_hints))
	graphics_shadow_quality = int(cfg.get_value("graphics", "shadow_quality", graphics_shadow_quality))
	graphics_weather_effects = bool(cfg.get_value("graphics", "weather_effects", graphics_weather_effects))
	graphics_fog = bool(cfg.get_value("graphics", "fog", graphics_fog))
	graphics_clouds = bool(cfg.get_value("graphics", "clouds", graphics_clouds))
	hud_resource_labels = bool(cfg.get_value("hud", "resource_labels", hud_resource_labels))
	hud_progress_bars = bool(cfg.get_value("hud", "progress_bars", hud_progress_bars))
	hud_health_bars = bool(cfg.get_value("hud", "health_bars", hud_health_bars))
	hud_reveal_zoom = clampf(float(cfg.get_value("hud", "reveal_zoom", hud_reveal_zoom)), 12.0, 26.0)
	keys.clear()
	for action: String in ACTIONS:
		var stored: int = int(cfg.get_value("controls", action, 0))
		if stored > 0 and stored != int(DEFAULT_KEYS.get(action, 0)):
			keys[action] = stored
	# --- Этап Б: графика и интерфейс ---
	# Старые settings.cfg (без graphics/preset) получают авто-настройки один раз и
	# сохраняются; дальнейшие явные выборы пользователя не перетираются.
	if not cfg.has_section_key("graphics", "preset"):
		_auto_first_run(path, true)
		return
	graphics_preset = String(cfg.get_value("graphics", "preset", graphics_preset))
	if not ["low", "medium", "high", "custom"].has(graphics_preset):
		graphics_preset = GRAPHICS_PRESET_CUSTOM
	graphics_render_scale = clampf(float(cfg.get_value("graphics", "render_scale", graphics_render_scale)), 0.5, 1.0)
	graphics_draw_distance = clampf(float(cfg.get_value("graphics", "draw_distance", graphics_draw_distance)), 60.0, 120.0)
	graphics_msaa = clampi(int(cfg.get_value("graphics", "msaa", graphics_msaa)), 0, 2)
	graphics_vsync = bool(cfg.get_value("graphics", "vsync", graphics_vsync))
	graphics_fps_limit = int(cfg.get_value("graphics", "fps_limit", graphics_fps_limit))
	window_mode = String(cfg.get_value("video", "window_mode", window_mode))
	if not ["exclusive", "borderless", "windowed"].has(window_mode):
		window_mode = WINDOW_MODE_WINDOWED
	if cfg.has_section_key("video", "window_mode"):
		fullscreen = window_mode == WINDOW_MODE_EXCLUSIVE
	screen_width = maxi(0, int(cfg.get_value("video", "screen_width", screen_width)))
	screen_height = maxi(0, int(cfg.get_value("video", "screen_height", screen_height)))
	ui_scale_auto = bool(cfg.get_value("video", "ui_scale_auto", false))
	sanitize()


## Автовыбор первого запуска/отсутствия нового ключа: пресет по видеоадаптеру
## (GTX 1050 и прочие слабые/неизвестные → Medium; RTX 30/40 → High), нативное
## разрешение, без рамок, UI scale по разрешению экрана. Сохраняет результат,
## чтобы явный выбор пользователя дальше не перетирался.
func _auto_first_run(path: String, persist: bool) -> void:
	var scr: Vector2i = Graphics.screen_size()
	var adapter: String = String(RenderingServer.get_video_adapter_name())
	graphics_preset = Graphics.auto_preset_for_adapter(adapter)
	apply_preset(graphics_preset)
	screen_width = 0
	screen_height = 0
	window_mode = WINDOW_MODE_BORDERLESS
	fullscreen = false
	ui_scale_auto = true
	ui_scale = Graphics.auto_ui_scale_for(scr)
	sanitize()
	if persist and path != "":
		save_to(path)


func save_to(path: String = DEFAULT_PATH) -> void:
	sanitize()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "ui_scale", ui_scale)
	cfg.set_value("video", "ui_scale_auto", ui_scale_auto)
	cfg.set_value("video", "window_mode", window_mode)
	cfg.set_value("video", "screen_width", screen_width)
	cfg.set_value("video", "screen_height", screen_height)
	cfg.set_value("profile", "nickname", nickname)
	cfg.set_value("profile", "faction", faction)
	cfg.set_value("game", "debug_mode", debug_mode)
	cfg.set_value("game", "show_map_hints", show_map_hints)
	cfg.set_value("graphics", "shadow_quality", graphics_shadow_quality)
	cfg.set_value("graphics", "weather_effects", graphics_weather_effects)
	cfg.set_value("graphics", "fog", graphics_fog)
	cfg.set_value("graphics", "clouds", graphics_clouds)
	cfg.set_value("graphics", "preset", graphics_preset)
	cfg.set_value("graphics", "render_scale", graphics_render_scale)
	cfg.set_value("graphics", "draw_distance", graphics_draw_distance)
	cfg.set_value("graphics", "msaa", graphics_msaa)
	cfg.set_value("graphics", "vsync", graphics_vsync)
	cfg.set_value("graphics", "fps_limit", graphics_fps_limit)
	cfg.set_value("hud", "resource_labels", hud_resource_labels)
	cfg.set_value("hud", "progress_bars", hud_progress_bars)
	cfg.set_value("hud", "health_bars", hud_health_bars)
	cfg.set_value("hud", "reveal_zoom", hud_reveal_zoom)
	for action: String in ACTIONS:
		cfg.set_value("controls", action, key_for(action))
	cfg.save(path)


## Привести значения в допустимые пределы (вызывается перед сохранением и применением).
func sanitize() -> void:
	master_volume = clampf(master_volume, 0.0, 1.0)
	music_volume = clampf(music_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)
	ui_scale = clampf(ui_scale, UI_SCALE_MIN, UI_SCALE_MAX)
	nickname = sanitize_nickname(nickname)
	graphics_shadow_quality = clampi(graphics_shadow_quality, GRAPHICS_SHADOW_OFF, GRAPHICS_SHADOW_MAX)
	graphics_render_scale = clampf(graphics_render_scale, 0.5, 1.0)
	graphics_draw_distance = clampf(graphics_draw_distance, 60.0, 120.0)
	graphics_msaa = clampi(graphics_msaa, 0, 2)
	if not GRAPHICS_FPS_LIMITS.has(graphics_fps_limit):
		graphics_fps_limit = 0
	# Совместимость со старым API fullscreen (bool): он главнее window_mode.
	if fullscreen and window_mode != WINDOW_MODE_EXCLUSIVE:
		window_mode = WINDOW_MODE_EXCLUSIVE
	elif not fullscreen and window_mode == WINDOW_MODE_EXCLUSIVE:
		window_mode = WINDOW_MODE_WINDOWED
	fullscreen = window_mode == WINDOW_MODE_EXCLUSIVE
	if not ["low", "medium", "high", "custom"].has(graphics_preset):
		graphics_preset = GRAPHICS_PRESET_CUSTOM
	screen_width = maxi(0, screen_width)
	screen_height = maxi(0, screen_height)
	hud_reveal_zoom = clampf(hud_reveal_zoom, 12.0, 26.0)
	# Клавиши: только известные действия, код клавиши > 0, без повторов.
	var clean: Dictionary = {}
	var used: Array[int] = []
	for action: String in ACTIONS:
		var k: int = int(keys.get(action, 0))
		if k <= 0:
			k = int(DEFAULT_KEYS.get(action, 0))
		if used.has(k):
			k = int(DEFAULT_KEYS.get(action, 0))
		used.append(k)
		clean[action] = k
	keys = clean


## Значение клавиши по умолчанию для действия.
static func default_key(action: String) -> int:
	return int(DEFAULT_KEYS.get(action, 0))


## Текущая клавиша действия (по умолчанию — из DEFAULT_KEYS).
func key_for(action: String) -> int:
	var k: int = int(keys.get(action, 0))
	if k <= 0:
		k = default_key(action)
	return k


## Переназначить клавишу действия. Пусто или занято другим действием — отказ (false).
func set_key(action: String, keycode: int) -> bool:
	if not ACTIONS.has(action) or keycode <= 0:
		return false
	for other: String in ACTIONS:
		if other != action and key_for(other) == keycode:
			return false
	keys[action] = keycode
	return true


## Вернуть все клавиши по умолчанию.
func reset_keys() -> void:
	keys.clear()


## Подпись клавиши для UI (имя кода клавиши Godot: Space, Tab, Escape, Equal...).
static func key_label(keycode: int) -> String:
	return OS.get_keycode_string(keycode as Key)


static func sanitize_nickname(raw: String) -> String:
	var name: String = raw.strip_edges()
	if name.length() > 20:
		name = name.substr(0, 20)
	if name == "":
		name = "Игрок"
	return name


## Применить настройки к движку: громкость шин, режим окна и масштаб интерфейса.
func apply() -> void:
	sanitize()
	_apply_audio()
	# Этап Б: окно/разрешение/vsync/лимит FPS/UI scale/render scale/MSAA + оповещение
	# 3D-видов (группа graphics_listeners) об изменении теней/дальности/MSAA.
	Graphics.apply_engine(self)


## Применить один из пресетов low/medium/high (render scale, тени, MSAA, дальность,
## vsync, лимит FPS). UI scale пресет не меняет — он автоподбирается по разрешению.
func apply_preset(preset: String) -> void:
	if not Graphics.PRESET_VALUES.has(preset):
		graphics_preset = GRAPHICS_PRESET_CUSTOM
		return
	var p: Dictionary = Graphics.PRESET_VALUES[preset]
	graphics_preset = preset
	graphics_render_scale = float(p.get("render_scale", 0.9))
	graphics_shadow_quality = int(p.get("shadow_quality", GRAPHICS_SHADOW_MEDIUM))
	graphics_msaa = int(p.get("msaa", 0))
	graphics_draw_distance = float(p.get("draw_distance", 80.0))
	graphics_vsync = bool(p.get("vsync", true))
	graphics_fps_limit = int(p.get("fps_limit", 0))
	sanitize()


## Пресет по имени видеоадаптера: GTX 1050 / GTX 9xx / Intel / неизвестный → Medium
## (безопасный default); RTX 30/40/50, RX 6xxx/7xxx → High. Не завязано на драйвер.
static func auto_preset_for_adapter(adapter: String) -> String:
	return Graphics.auto_preset_for_adapter(adapter)


## Авто UI scale: 2560×1080/1440p+ → 118%, 1920×1080 → 105%, 1280×720 → 100%.
static func auto_ui_scale_for(screen_px: Vector2i) -> float:
	return Graphics.auto_ui_scale_for(screen_px)


## Пользователь вручную выбрал UI scale — автоподбор больше не перетирает его.
func set_ui_scale_manual(value: float) -> void:
	ui_scale = clampf(value, UI_SCALE_MIN, UI_SCALE_MAX)
	ui_scale_auto = false


## Масштаб окна (интерфейса): content_scale_factor у корневого окна.
## В headless окна нет — тихо пропускаем.
func _apply_ui_scale() -> void:
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return
	loop.root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	loop.root.content_scale_size = Graphics.BASE_UI_SIZE
	loop.root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	loop.root.content_scale_factor = ui_scale


func _apply_audio() -> void:
	_set_bus_volume("Master", master_volume)
	_set_bus_volume("Music", music_volume)
	_set_bus_volume("SFX", sfx_volume)


func _set_bus_volume(bus_name: String, volume: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(idx, volume <= 0.0)


func _apply_video() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Graphics._apply_screen(self)
