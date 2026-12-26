class_name GameSettings
extends RefCounted
## Настройки игры: звук, режим окна, ник и выбранная фракция.
## Хранятся в user://settings.cfg (ConfigFile). UI меняет поля и вызывает apply().
## Также: режим отладки, масштаб окна и настройки клавиш (действие -> код клавиши).

const DEFAULT_PATH: String = "user://settings.cfg"

## Масштаб интерфейса (окно): 1.0 — обычный, 0.75..1.5.
const UI_SCALE_MIN: float = 0.75
const UI_SCALE_MAX: float = 1.5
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
	if cfg.load(path) != OK:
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


func save_to(path: String = DEFAULT_PATH) -> void:
	sanitize()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "ui_scale", ui_scale)
	cfg.set_value("profile", "nickname", nickname)
	cfg.set_value("profile", "faction", faction)
	cfg.set_value("game", "debug_mode", debug_mode)
	cfg.set_value("game", "show_map_hints", show_map_hints)
	cfg.set_value("graphics", "shadow_quality", graphics_shadow_quality)
	cfg.set_value("graphics", "weather_effects", graphics_weather_effects)
	cfg.set_value("graphics", "fog", graphics_fog)
	cfg.set_value("graphics", "clouds", graphics_clouds)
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
	_apply_video()
	_apply_ui_scale()


## Масштаб окна (интерфейса): content_scale_factor у корневого окна.
## В headless окна нет — тихо пропускаем.
func _apply_ui_scale() -> void:
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return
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
	var mode: int = DisplayServer.window_get_mode()
	if fullscreen and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not fullscreen and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
