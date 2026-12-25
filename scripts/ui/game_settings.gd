class_name GameSettings
extends RefCounted
## Настройки игры: звук, режим окна, ник и выбранная фракция.
## Хранятся в user://settings.cfg (ConfigFile). UI меняет поля и вызывает apply().

const DEFAULT_PATH: String = "user://settings.cfg"

var master_volume: float = 0.8
var music_volume: float = 0.6
var sfx_volume: float = 0.8
var fullscreen: bool = false
var nickname: String = "Игрок"
var faction: String = "human"


func load_from(path: String = DEFAULT_PATH) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(path) != OK:
		return
	master_volume = clampf(float(cfg.get_value("audio", "master", master_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("video", "fullscreen", fullscreen))
	nickname = sanitize_nickname(String(cfg.get_value("profile", "nickname", nickname)))
	faction = String(cfg.get_value("profile", "faction", faction))


func save_to(path: String = DEFAULT_PATH) -> void:
	sanitize()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("profile", "nickname", nickname)
	cfg.set_value("profile", "faction", faction)
	cfg.save(path)


## Привести значения в допустимые пределы (вызывается перед сохранением и применением).
func sanitize() -> void:
	master_volume = clampf(master_volume, 0.0, 1.0)
	music_volume = clampf(music_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)
	nickname = sanitize_nickname(nickname)


static func sanitize_nickname(raw: String) -> String:
	var name: String = raw.strip_edges()
	if name.length() > 20:
		name = name.substr(0, 20)
	if name == "":
		name = "Игрок"
	return name


## Применить настройки к движку: громкость шин и режим окна.
func apply() -> void:
	sanitize()
	_apply_audio()
	_apply_video()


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
