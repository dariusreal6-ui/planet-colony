extends Node3D
## Визуальная атмосфера 3D-вида поселения (только отображение, симуляцию не трогает):
##  * солнце: высота/азимут/цвет/энергия каждый кадр выводятся из GameCalendar
##    (frac + light_share): утро → полдень → закат → ночь (луна). Плюс мягкий
##    холодный заполняющий свет — тёплый свет и холодные тени, а не «фонарь»;
##  * погода из календаря: дождь/снег частицами, туман плотнее + плывущие клочья;
##  * Environment: цвет неба, ambient, экспоненциальный туман (GL Compatibility);
##  * слой облаков над островом, плавно проявляющийся при отдалении камеры.
## Настройки графики читаются из GameSettings (тени/погода/туман/облака).

## С какого и до какого масштаба камеры (ortho size = zoom, больше — дальше)
## облака проявляются. При обычном приближении (13.5) их нет.
const CLOUD_ZOOM_START: float = 15.5
const CLOUD_ZOOM_FULL: float = 23.5
const CLOUD_SEED: int = 9173
const MIST_ALPHA: float = 0.15
## Тёплые цвета низкого солнца (рассвет/закат) и холодный заполняющий свет.
const WARM_SUN: Color = Color(1.0, 0.69, 0.44)
const WARM_AMBIENT: Color = Color(0.74, 0.64, 0.63)
const WARM_FILL: Color = Color(0.86, 0.62, 0.62)
const NIGHT_FILL: Color = Color(0.42, 0.54, 0.86)
## Длина плавного перехода «закат → ночь» в долях суток (~18 секунд при x1).
const NIGHT_RAMP: float = 0.06
## frac, если календарь ещё пуст (до постройки мира): нейтральный полдень.
const DEFAULT_DAY_FRAC: float = 0.30
const DEFAULT_LIGHT_SHARE: float = 0.60
## Облака: число кластеров, запас до края суши и амплитуда покачивания у якоря.
const CLOUD_CLUSTER_COUNT: int = 9
const CLOUD_DRIFT: float = 0.24
const CLOUD_EDGE_MARGIN: float = 0.20
const CLOUD_MIN_SAFE_RADIUS: float = 4.9
const CLOUD_MAX_SAFE_RADIUS: float = 9.0
## Запас на высоту плиток: верхушки приподняты (до 2.2 ед.), и в ортокамере их
## экранная проекция сдвинута относительно основания на высоту/tan(35°) ≈ 3.2 ед.
## Держим облака на этом расстоянии от края суши, чтобы они не свисали с обрыва.
const CLOUD_ELEVATION_MARGIN: float = 4.4
## Гекс-плитка (pointy-top, радиус 1, крышка 1.035): точка «над сушей», если она
## внутри хотя бы одного гекса радиуса 1.02 — край облака не свисает с плитки.
## Опора — реальная форма гекса (а не круг), иначе между плитками были бы ложные
## «дыры» на швах, и облака не помещались бы на суше.
const CLOUD_HEX_MARGIN: float = 1.02
## Якоря выбираем в видимой при отдалении зоне вокруг центра камеры (а не на
## далёких соседних островах за кадром); если там мало места — расширяем зону.
const CLOUD_ANCHOR_RADIUS: float = 15.5
const CLOUD_ANCHOR_RADIUS_FAR: float = 22.0
const CLOUD_BUCKET: float = 2.4

var _env: Environment = null
var _sun: DirectionalLight3D = null
## Второй направленный свет без теней: холодная подсветка теневой стороны.
var _fill: DirectionalLight3D = null
var _cam: Camera3D = null
var _fx_root: Node3D = null
var _cloud_root: Node3D = null
var _cloud_mat: StandardMaterial3D = null
var _cloud_clusters: Array[Dictionary] = []
var _rain: CPUParticles3D = null
var _snow: CPUParticles3D = null
var _rain_mat: StandardMaterial3D = null
var _snow_mat: StandardMaterial3D = null
var _mist_root: Node3D = null
var _mist_mat: StandardMaterial3D = null
var _mist_nodes: Array[Dictionary] = []

var _center: Vector3 = Vector3.ZERO
var _radius: float = 10.0
## Эффективный радиус видимой области (остров + соседи велики; облака/осадки
## раскладываем по видимой части, иначе они уезжают за кадр и редеют).
var _spread_radius: float = 16.0
var _built_for_radius: float = -1.0
## Центры клеток суши (текущий сектор + соседние острова) в координатах вида.
## По ним ставятся облака; пусто — запасной компактный вариант.
var _land_tiles: Array = []
var _built_land_sig: int = -1
var _world_ready: bool = false
var _time: float = 0.0

## Текущее сглаженное состояние (плавные переходы погоды/суток/облаков).
var _cur_sun_energy: float = 0.92
var _cur_sun_color: Color = Color(1.0, 0.86, 0.68)
var _cur_sun_elevation: float = 52.0
var _cur_sun_azimuth: float = 23.0
var _cur_ambient_energy: float = 0.25
var _cur_ambient_color: Color = Color(0.46, 0.53, 0.66)
var _cur_fill_energy: float = 0.09
var _cur_fill_color: Color = Color(0.42, 0.52, 0.72)
var _cur_fill_elevation: float = 26.0
var _cur_fill_azimuth: float = 183.0
var _cur_fog_density: float = 0.0080
var _cur_fog_color: Color = Color(0.20, 0.25, 0.29)
var _cur_bg_color: Color = Color(0.04, 0.065, 0.09)
var _cur_night: float = 0.0
var _cur_warm: float = 0.0
var _cur_cloud_t: float = 0.0
var _cur_mist_alpha: float = 0.0
var _applied_shadow_q: int = -1
var _first_apply: bool = true
var _weather_id: String = ""


## Ссылки на уже созданные ColonyView3D Environment/свет/камеру.
func setup(env: Environment, sun: DirectionalLight3D, cam: Camera3D, fill: DirectionalLight3D = null) -> void:
	_env = env
	_sun = sun
	_cam = cam
	_fill = fill


## Центр и радиус острова (в мировых координатах вида) — для облаков и осадков.
## land_tiles — центры клеток суши (текущий сектор + соседи): облака ставятся
## только над ними и не выходят за контур плиток. Без списка — компактный запас.
func set_world(center: Vector3, radius: float, land_tiles: Array = []) -> void:
	_center = Vector3(center.x, 0.0, center.z)
	_radius = maxf(radius, 4.0)
	_spread_radius = clampf(_radius * 0.55, 10.0, 24.0)
	_land_tiles = land_tiles.duplicate()
	_ensure_fx()
	_fx_root.position = _center
	var land_sig: int = _land_signature(_land_tiles)
	if not _world_ready or absf(_built_for_radius - _radius) > _radius * 0.25 or land_sig != _built_land_sig:
		_clear_fx()
		_build_clouds()
		_build_mist()
		_build_particles()
		_built_for_radius = _radius
		_built_land_sig = land_sig
		_world_ready = true


func _ensure_fx() -> void:
	if _fx_root != null:
		return
	_fx_root = Node3D.new()
	_fx_root.name = "AtmosphereFX"
	add_child(_fx_root)


func _clear_fx() -> void:
	_cloud_clusters.clear()
	_mist_nodes.clear()
	if _cloud_root != null:
		_cloud_root.queue_free()
		_cloud_root = null
	if _mist_root != null:
		_mist_root.queue_free()
		_mist_root = null
	if _rain != null:
		_rain.queue_free()
		_rain = null
	if _snow != null:
		_snow.queue_free()
		_snow = null
	_rain_mat = null
	_snow_mat = null


## Пресет погоды: дневное солнце/ambient/заполняющий свет/луна/туман/фон/облака.
## Дневные значения — для полудня; высота солнца и сумерки добавляются в
## atmosphere_targets() по календарю. Погода меняет яркость и оттенок, но не
## отменяет суточный ход.
static func weather_preset(weather_id: String) -> Dictionary:
	match weather_id:
		"rain":
			return {
				"sun_energy": 0.42, "sun_color": Color(0.62, 0.66, 0.72),
				"warm_gain": 0.30,
				"ambient_energy": 0.36, "ambient_color": Color(0.42, 0.48, 0.56),
				"fill_energy": 0.07, "fill_color": Color(0.42, 0.50, 0.62),
				"moon_energy": 0.34, "moon_color": Color(0.66, 0.74, 0.90),
				"night_ambient_energy": 0.38, "night_ambient_color": Color(0.39, 0.46, 0.61),
				"fog_density": 0.016,
				"fog_color": Color(0.15, 0.18, 0.20), "fog_color_dusk": Color(0.20, 0.16, 0.16), "fog_color_night": Color(0.025, 0.035, 0.055),
				"bg_color": Color(0.045, 0.06, 0.075), "bg_color_dusk": Color(0.055, 0.05, 0.055), "bg_color_night": Color(0.012, 0.018, 0.032),
				"cloud_color": Color(0.36, 0.40, 0.44), "cloud_color_dusk": Color(0.38, 0.32, 0.32), "cloud_color_night": Color(0.16, 0.19, 0.26), "cloud_alpha": 0.82,
			}
		"snow":
			return {
				"sun_energy": 0.58, "sun_color": Color(0.78, 0.80, 0.84),
				"warm_gain": 0.40,
				"ambient_energy": 0.36, "ambient_color": Color(0.48, 0.52, 0.60),
				"fill_energy": 0.08, "fill_color": Color(0.46, 0.54, 0.68),
				"moon_energy": 0.40, "moon_color": Color(0.68, 0.76, 0.90),
				"night_ambient_energy": 0.40, "night_ambient_color": Color(0.40, 0.47, 0.61),
				"fog_density": 0.012,
				"fog_color": Color(0.24, 0.28, 0.32), "fog_color_dusk": Color(0.34, 0.28, 0.27), "fog_color_night": Color(0.03, 0.04, 0.06),
				"bg_color": Color(0.10, 0.12, 0.15), "bg_color_dusk": Color(0.11, 0.09, 0.10), "bg_color_night": Color(0.018, 0.024, 0.038),
				"cloud_color": Color(0.66, 0.69, 0.74), "cloud_color_dusk": Color(0.68, 0.56, 0.52), "cloud_color_night": Color(0.20, 0.23, 0.30), "cloud_alpha": 0.80,
			}
		"fog":
			return {
				"sun_energy": 0.46, "sun_color": Color(0.74, 0.68, 0.56),
				"warm_gain": 0.25,
				"ambient_energy": 0.38, "ambient_color": Color(0.44, 0.46, 0.43),
				"fill_energy": 0.09, "fill_color": Color(0.44, 0.50, 0.58),
				"moon_energy": 0.34, "moon_color": Color(0.66, 0.72, 0.82),
				"night_ambient_energy": 0.38, "night_ambient_color": Color(0.38, 0.44, 0.55),
				"fog_density": 0.022,
				"fog_color": Color(0.26, 0.27, 0.24), "fog_color_dusk": Color(0.32, 0.25, 0.20), "fog_color_night": Color(0.03, 0.035, 0.045),
				"bg_color": Color(0.11, 0.12, 0.11), "bg_color_dusk": Color(0.10, 0.08, 0.07), "bg_color_night": Color(0.015, 0.02, 0.03),
				"cloud_color": Color(0.56, 0.57, 0.55), "cloud_color_dusk": Color(0.58, 0.48, 0.40), "cloud_color_night": Color(0.20, 0.22, 0.26), "cloud_alpha": 0.62,
			}
		_:
			return {
				"sun_energy": 0.92, "sun_color": Color(1.0, 0.86, 0.68),
				"warm_gain": 0.85,
				"ambient_energy": 0.25, "ambient_color": Color(0.46, 0.53, 0.66),
				"fill_energy": 0.09, "fill_color": Color(0.42, 0.52, 0.72),
				"moon_energy": 0.40, "moon_color": Color(0.70, 0.78, 0.94),
				"night_ambient_energy": 0.40, "night_ambient_color": Color(0.41, 0.49, 0.66),
				"fog_density": 0.0080,
				"fog_color": Color(0.20, 0.25, 0.29), "fog_color_dusk": Color(0.40, 0.29, 0.24), "fog_color_night": Color(0.028, 0.04, 0.065),
				"bg_color": Color(0.04, 0.065, 0.09), "bg_color_dusk": Color(0.085, 0.065, 0.07), "bg_color_night": Color(0.014, 0.022, 0.04),
				"cloud_color": Color(0.62, 0.64, 0.66), "cloud_color_dusk": Color(0.72, 0.52, 0.42), "cloud_color_night": Color(0.20, 0.24, 0.32), "cloud_alpha": 0.68,
			}


## Положение светила по календарю (frac — доля суток, light_share — светлая доля).
## День: высота 22° на восходе → 60° в полдень → 22° на закате, азимут с востока
## (+72°) через юг на запад (-52°). Ночь: дуга луны; night плавно растёт после
## заката (NIGHT_RAMP), warm — доля «золотого» света у горизонта.
static func solar_state(frac: float, light_share: float) -> Dictionary:
	var share: float = clampf(light_share, 0.05, 0.95)
	var f: float = fposmod(frac, 1.0)
	var night: float = 0.0
	var nu: float = 0.0
	if f >= share:
		nu = clampf((f - share) / maxf(1.0 - share, 0.001), 0.0, 1.0)
		night = clampf((f - share) / NIGHT_RAMP, 0.0, 1.0)
	var u: float = clampf(f / share, 0.0, 1.0)
	var h: float = clampf(sin(u * PI), 0.0, 1.0)
	var day_elev: float = lerpf(24.0, 52.0, pow(h, 0.58))
	var day_az: float = lerpf(84.0, -38.0, smoothstep(0.0, 1.0, u))
	var warm: float = (1.0 - smoothstep(0.05, 0.48, h)) * (1.0 - night)
	var mh: float = clampf(sin(nu * PI), 0.0, 1.0)
	var moon_elev: float = lerpf(24.0, 56.0, pow(mh, 0.65))
	var moon_az: float = lerpf(52.0, -34.0, smoothstep(0.0, 1.0, nu))
	var elev: float = lerpf(day_elev, moon_elev, night)
	var az: float = rad_to_deg(lerp_angle(deg_to_rad(day_az), deg_to_rad(moon_az), night))
	return {
		"night": night, "warm": warm, "day_u": u, "height": h, "moon_height": mh,
		"elevation": elev, "azimuth": az,
		"day_elevation": day_elev, "day_azimuth": day_az,
		"moon_elevation": moon_elev, "moon_azimuth": moon_az,
	}


## Полные цели атмосферы: погода + время суток. Возвращает энергии/цвета света,
## ambient, заполняющего света, тумана, фона, облаков и направление светила.
static func atmosphere_targets(weather_id: String, frac: float, light_share: float) -> Dictionary:
	var w: Dictionary = weather_preset(weather_id)
	var s: Dictionary = solar_state(frac, light_share)
	var n: float = float(s["night"])
	# В дождь/снег/туман солнце почти не видно — «золотой час» выражен слабее,
	# иначе старт в тумане на рассвете уходил в сплошную сепию.
	var warm: float = float(s["warm"]) * float(w.get("warm_gain", 1.0))
	var h: float = float(s["height"])
	var mh: float = float(s["moon_height"])
	# Солнце: днём тёплый белый, у горизонта — золотой; ночью его сменяет луна.
	var sun_e_day: float = float(w["sun_energy"]) * lerpf(0.84, 1.06, smoothstep(0.0, 0.85, h))
	var sun_c_day: Color = (w["sun_color"] as Color).lerp(WARM_SUN, warm * 0.76)
	var moon_e: float = float(w["moon_energy"]) * lerpf(0.82, 1.06, mh)
	var moon_c: Color = w["moon_color"] as Color
	var amb_e: float = lerpf(float(w["ambient_energy"]), float(w["night_ambient_energy"]), n)
	var amb_c: Color = (w["ambient_color"] as Color).lerp(WARM_AMBIENT, warm * 0.22).lerp(w["night_ambient_color"] as Color, n)
	# v18: ночью чуть больше холодного заполняющего света — видны силуэты/юниты/
	# подписи, ночь остаётся мрачной (проверено на clear/fog/rain/snow).
	var fill_e: float = lerpf(float(w["fill_energy"]) + warm * 0.06, 0.20, n)
	var fill_c: Color = (w["fill_color"] as Color).lerp(WARM_FILL, warm * 0.5).lerp(NIGHT_FILL, n)
	var fog_c: Color = (w["fog_color"] as Color).lerp(w["fog_color_dusk"] as Color, warm * 0.78).lerp(w["fog_color_night"] as Color, n)
	var bg_c: Color = (w["bg_color"] as Color).lerp(w["bg_color_dusk"] as Color, warm * 0.78).lerp(w["bg_color_night"] as Color, n)
	var cloud_c: Color = (w["cloud_color"] as Color).lerp(w["cloud_color_dusk"] as Color, warm * 0.85).lerp(w["cloud_color_night"] as Color, n * 0.9)
	var sun_az: float = float(s["azimuth"])
	return {
		"sun_energy": maxf(lerpf(sun_e_day, moon_e, n), 0.04),
		"sun_color": sun_c_day.lerp(moon_c, n),
		"sun_elevation": float(s["elevation"]), "sun_azimuth": sun_az,
		"ambient_energy": amb_e, "ambient_color": amb_c,
		"fill_energy": fill_e, "fill_color": fill_c,
		"fill_elevation": 26.0, "fill_azimuth": fposmod(sun_az + 160.0, 360.0),
		"fog_density": float(w["fog_density"]) * lerpf(1.0, 1.1, n),
		"fog_color": fog_c, "bg_color": bg_c,
		"cloud_color": cloud_c, "cloud_alpha": float(w["cloud_alpha"]) * lerpf(1.0, 0.88, n),
		"night": n, "warm": warm,
	}


## Совместимость со старым API (ночь/сумерки без frac): оцениваем frac по долям.
static func blended_targets(weather_id: String, night: float, dusk: float) -> Dictionary:
	var n: float = clampf(night, 0.0, 1.0)
	var d: float = clampf(dusk, 0.0, 1.0)
	var frac: float = DEFAULT_DAY_FRAC
	if n > 0.0:
		frac = lerpf(0.6, 0.95, n)
	elif d > 0.0:
		frac = lerpf(DEFAULT_DAY_FRAC, 0.585, d)
	return atmosphere_targets(weather_id, frac, DEFAULT_LIGHT_SHARE)


## Доля проявления облаков по масштабу камеры: 0 — близко, 1 — максимально далеко.
static func cloud_factor(zoom: float) -> float:
	return smoothstep(CLOUD_ZOOM_START, CLOUD_ZOOM_FULL, zoom)


## Главный вызов из ColonyView3D.sync_units: cal — GameCalendar.info(...), gs — GameSettings.
func update(delta: float, cal: Dictionary, zoom: float, gs) -> void:
	if _env == null or _sun == null:
		return
	_time += delta
	var wid: String = "clear"
	var frac: float = DEFAULT_DAY_FRAC
	var share: float = DEFAULT_LIGHT_SHARE
	if not cal.is_empty():
		wid = String(cal.get("weather_id", "clear"))
		share = clampf(float(cal.get("light_share", DEFAULT_LIGHT_SHARE)), 0.05, 0.95)
		frac = float(cal.get("frac", 0.0))
	_weather_id = wid
	var shadow_q: int = GameSettings.GRAPHICS_SHADOW_MEDIUM
	var weather_on: bool = true
	var fog_on: bool = true
	var clouds_on: bool = true
	if gs != null:
		shadow_q = int(gs.graphics_shadow_quality)
		weather_on = bool(gs.graphics_weather_effects)
		fog_on = bool(gs.graphics_fog)
		clouds_on = bool(gs.graphics_clouds)

	# --- Тени: качество (выкл/низкое/среднее/высокое) ---
	if shadow_q != _applied_shadow_q:
		_apply_shadows(shadow_q)

	# Время суток из GameCalendar: солнце/луна, ambient, заполняющий свет, туман,
	# фон и облака. Никакого ручного ввода — только frac/light_share календаря.
	var tgt: Dictionary = atmosphere_targets(wid, frac, share)
	var k: float = 1.0 if _first_apply else clampf(1.0 - exp(-delta * 2.6), 0.0, 1.0)
	_cur_sun_energy = lerpf(_cur_sun_energy, float(tgt["sun_energy"]), k)
	_cur_sun_color = _cur_sun_color.lerp(tgt["sun_color"] as Color, k)
	_cur_sun_elevation = lerpf(_cur_sun_elevation, float(tgt["sun_elevation"]), k)
	_cur_sun_azimuth = rad_to_deg(lerp_angle(deg_to_rad(_cur_sun_azimuth), deg_to_rad(float(tgt["sun_azimuth"])), k))
	_cur_ambient_energy = lerpf(_cur_ambient_energy, float(tgt["ambient_energy"]), k)
	_cur_ambient_color = _cur_ambient_color.lerp(tgt["ambient_color"] as Color, k)
	_cur_fill_energy = lerpf(_cur_fill_energy, float(tgt["fill_energy"]), k)
	_cur_fill_color = _cur_fill_color.lerp(tgt["fill_color"] as Color, k)
	_cur_fill_elevation = lerpf(_cur_fill_elevation, float(tgt["fill_elevation"]), k)
	_cur_fill_azimuth = rad_to_deg(lerp_angle(deg_to_rad(_cur_fill_azimuth), deg_to_rad(float(tgt["fill_azimuth"])), k))
	_cur_fog_density = lerpf(_cur_fog_density, float(tgt["fog_density"]) if fog_on else 0.0, k)
	_cur_fog_color = _cur_fog_color.lerp(tgt["fog_color"] as Color, k)
	_cur_bg_color = _cur_bg_color.lerp(tgt["bg_color"] as Color, k)
	_cur_night = lerpf(_cur_night, float(tgt["night"]), k)
	_cur_warm = lerpf(_cur_warm, float(tgt["warm"]), k)

	_sun.light_energy = _cur_sun_energy
	_sun.light_color = _cur_sun_color
	# Направление солнца: rotation_degrees = (-высота, азимут, 0) — свет идёт от
	# светила к сцене. far=120 у ортокамеры и PSSM-тени не трогаем.
	_sun.rotation_degrees = Vector3(-_cur_sun_elevation, _cur_sun_azimuth, 0.0)
	if _fill != null:
		_fill.light_energy = _cur_fill_energy
		_fill.light_color = _cur_fill_color
		_fill.rotation_degrees = Vector3(-_cur_fill_elevation, _cur_fill_azimuth, 0.0)
	_env.ambient_light_energy = _cur_ambient_energy
	_env.ambient_light_color = _cur_ambient_color
	_env.background_color = _cur_bg_color
	_env.fog_enabled = _cur_fog_density > 0.0002
	_env.fog_density = _cur_fog_density
	_env.fog_light_color = _cur_fog_color
	_env.fog_light_energy = 1.0

	# --- Погодные частицы ---
	var rain_on: bool = weather_on and wid == "rain"
	var snow_on: bool = weather_on and wid == "snow"
	if _rain != null:
		_rain.visible = rain_on
	if _snow != null:
		_snow.visible = snow_on
	# Частицы днём светлые, ночью — приглушённые, чтобы не «светиться» в темноте.
	if _snow_mat != null:
		_snow_mat.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.58, 0.66, 0.86), _cur_night * 0.8)
	if _rain_mat != null:
		_rain_mat.albedo_color = Color(0.72, 0.85, 1.0, 0.62).lerp(Color(0.42, 0.52, 0.72, 0.5), _cur_night * 0.8)
	var mist_target: float = MIST_ALPHA if (weather_on and wid == "fog") else 0.0
	_cur_mist_alpha = lerpf(_cur_mist_alpha, mist_target, k)
	if _mist_mat != null:
		var mc: Color = Color(0.86, 0.90, 0.94).lerp(WARM_AMBIENT.lightened(0.2), _cur_warm * 0.6).lerp(Color(0.42, 0.50, 0.66), _cur_night * 0.85)
		mc.a = _cur_mist_alpha
		_mist_mat.albedo_color = mc
	if _mist_root != null:
		_mist_root.visible = _cur_mist_alpha > 0.004
		if _mist_root.visible:
			for m: Dictionary in _mist_nodes:
				var n: Node3D = m.get("node") as Node3D
				if n == null or not is_instance_valid(n):
					continue
				var base: Vector3 = m.get("base", Vector3.ZERO) as Vector3
				var ph: float = float(m.get("phase", 0.0))
				n.position = base + Vector3(sin(_time * 0.11 + ph) * 1.4, sin(_time * 0.3 + ph) * 0.12, cos(_time * 0.09 + ph) * 1.0)

	# --- Облака: плавно по мере отдаления камеры ---
	var cloud_t: float = cloud_factor(zoom) if clouds_on else 0.0
	_cur_cloud_t = lerpf(_cur_cloud_t, cloud_t, k)
	if _cloud_mat != null and _cloud_root != null:
		var cc: Color = tgt["cloud_color"] as Color
		var ca: float = _cur_cloud_t * float(tgt["cloud_alpha"])
		_cloud_mat.albedo_color = Color(cc.r, cc.g, cc.b, ca)
		_cloud_root.visible = _cur_cloud_t > 0.01
		if _cloud_root.visible:
			# Облака привязаны к клеткам суши. Ортокамера проецирует высокий кластер
			# со сдвигом по горизонтали — компенсируем параллакс, чтобы на экране
			# облако оставалось над своей сушей (и при повороте камеры тоже).
			# Дрейф заменён на ограниченное покачивание у якоря в пределах суши.
			_cloud_root.position = Vector3.ZERO
			var fwd: Vector3 = _camera_forward()
			var denom: float = maxf(absf(fwd.y), 0.05)
			for cl: Dictionary in _cloud_clusters:
				var cn: Node3D = cl.get("node") as Node3D
				if cn == null or not is_instance_valid(cn):
					continue
				var anchor: Vector3 = cl.get("anchor", Vector3.ZERO) as Vector3
				var hy: float = float(cl.get("hy", 5.0))
				var ph2: float = float(cl.get("phase", 0.0))
				var amp: float = float(cl.get("amp", 0.2))
				var gx: float = anchor.x + sin(_time * 0.11 + ph2) * amp
				var gz: float = anchor.z + cos(_time * 0.083 + ph2 * 1.7) * amp
				cn.position = Vector3(gx - fwd.x * (hy / denom), 0.0, gz - fwd.z * (hy / denom))
	_first_apply = false


## Применить качество теней: 0 — выкл, 1 — 1 каскад, 2 — 2 каскада, 3 — 4 каскада.
func _apply_shadows(q: int) -> void:
	_applied_shadow_q = clampi(q, GameSettings.GRAPHICS_SHADOW_OFF, GameSettings.GRAPHICS_SHADOW_MAX)
	if _sun == null:
		return
	if _applied_shadow_q <= GameSettings.GRAPHICS_SHADOW_OFF:
		_sun.shadow_enabled = false
		return
	_sun.shadow_enabled = true
	if _applied_shadow_q == GameSettings.GRAPHICS_SHADOW_LOW:
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	elif _applied_shadow_q == GameSettings.GRAPHICS_SHADOW_MEDIUM:
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	else:
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		RenderingServer.directional_shadow_atlas_set_size(4096, true)


# ---------------------------------------------------------------- Сборка эффектов

func _build_clouds() -> void:
	_cloud_mat = StandardMaterial3D.new()
	_cloud_mat.albedo_color = Color(0.95, 0.97, 1.0, 0.0)
	_cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cloud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_cloud_mat.roughness = 1.0
	_cloud_mat.metallic = 0.0
	_cloud_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_cloud_mat.disable_receive_shadows = true
	_cloud_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cloud_mat.emission_enabled = true
	_cloud_mat.emission = Color(0.55, 0.62, 0.72)
	_cloud_mat.emission_energy_multiplier = 0.2
	_cloud_root = Node3D.new()
	_cloud_root.name = "Clouds"
	_cloud_root.visible = false
	_fx_root.add_child(_cloud_root)
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("atmosphere|clouds|%d" % CLOUD_SEED))
	# Якоря — только над клетками суши (текущий сектор + соседние острова), причём
	# вокруг якоря гарантирован круг суши с запасом на покачивание и размер клубов.
	var anchors: Array = _cloud_anchor_candidates(rng)
	for ai: int in range(anchors.size()):
		var ad: Dictionary = anchors[ai] as Dictionary
		var anchor: Vector3 = ad["anchor"] as Vector3
		var allowed: float = maxf(float(ad["safe"]) - CLOUD_DRIFT - CLOUD_EDGE_MARGIN - CLOUD_ELEVATION_MARGIN, 0.28)
		var hy: float = 5.0 + rng.randf() * 2.0
		var cluster: Node3D = Node3D.new()
		cluster.position = Vector3(anchor.x, 0.0, anchor.z)
		cluster.rotation.y = rng.randf() * TAU
		_cloud_root.add_child(cluster)
		var puffs: int = 6 + int(rng.randf() * 2.99)
		for j: int in range(puffs):
			var pr: float = minf(0.78 + rng.randf() * 0.62, maxf(allowed * 0.62, 0.28))
			var pm: SphereMesh = SphereMesh.new()
			pm.radius = 1.0
			pm.height = 0.66
			pm.radial_segments = 12
			pm.rings = 5
			var puff: MeshInstance3D = MeshInstance3D.new()
			puff.mesh = pm
			puff.material_override = _cloud_mat
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Клуб целиком внутри безопасного круга суши (с учётом радиуса pr).
			# Смещения ограничены и сверху (1.5–2.2), чтобы облако читалось плотной
			# «кучкой», а не россыпью отдельных дисков по всей безопасной зоне.
			var max_off: float = maxf(minf(allowed - pr, 1.5 + rng.randf() * 0.7), 0.0)
			var oa: float = rng.randf() * TAU
			var od: float = sqrt(rng.randf()) * max_off
			# Разброс по высоте небольшой: он даёт остаточный параллакс ~±0.12,
			# который уже учтён в CLOUD_EDGE_MARGIN.
			var oy: float = (rng.randf() - 0.5) * 0.24
			# Вытянутая «тучка»: кластер повёрнут случайно, поэтому ориентация разная.
			puff.position = Vector3(cos(oa) * od, hy + oy, sin(oa) * od * 0.70)
			puff.scale = Vector3(pr, pr * (0.62 + rng.randf() * 0.22), pr)
			cluster.add_child(puff)
		_cloud_clusters.append({
			"node": cluster, "anchor": anchor, "hy": hy,
			"phase": rng.randf() * TAU, "amp": 0.14 + rng.randf() * 0.08,
		})


## Подпись набора клеток суши (для пересборки облаков при смене сектора/островов).
static func _land_signature(tiles: Array) -> int:
	var h: int = 17
	for t: Variant in tiles:
		var p: Vector3 = t as Vector3
		h = (h * 31 + int(round(p.x * 32.0)) * 73856093) & 0x7FFFFFFF
		h = (h * 31 + int(round(p.z * 32.0)) * 19349663) & 0x7FFFFFFF
	return h


## Ведра-корзины (2.4×2.4) по клеткам суши — быстрый поиск «точка над сушей?».
static func _cloud_land_buckets(tiles: Array) -> Dictionary:
	var buckets: Dictionary = {}
	for t: Variant in tiles:
		var p: Vector3 = t as Vector3
		var key: Vector2i = Vector2i(int(floor(p.x / CLOUD_BUCKET)), int(floor(p.z / CLOUD_BUCKET)))
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(p)
	return buckets


## Точка внутри pointy-top гекса радиуса 1 (вершины на ±Z) с запасом margin.
static func _in_hex(dx: float, dz: float) -> bool:
	var ax: float = absf(dx)
	var az: float = absf(dz)
	var lim: float = CLOUD_HEX_MARGIN
	if ax > 0.8660254 * lim or az > lim:
		return false
	return 0.5 * ax + 0.8660254 * az <= 0.8660254 * lim


## Точка (x,z) лежит над клеткой суши? Проверяем гексы в 3×3 соседних ведрах.
static func _point_on_land(x: float, z: float, buckets: Dictionary) -> bool:
	var cx: int = int(floor(x / CLOUD_BUCKET))
	var cz: int = int(floor(z / CLOUD_BUCKET))
	for ox: int in range(-1, 2):
		for oz: int in range(-1, 2):
			var arr: Variant = buckets.get(Vector2i(cx + ox, cz + oz))
			if arr == null:
				continue
			for t: Variant in (arr as Array):
				var p: Vector3 = t as Vector3
				if _in_hex(x - p.x, z - p.z):
					return true
	return false


## Весь диск радиуса r вокруг центра клетки лежит на суше (кольца сэмплов).
static func _disk_on_land(x: float, z: float, r: float, buckets: Dictionary) -> bool:
	if not _point_on_land(x, z, buckets):
		return false
	for ring: float in [1.0, 0.66, 0.33]:
		var rr: float = r * ring
		var dirs: int = 12 if ring >= 0.9 else 8
		for k: int in range(dirs):
			var a: float = TAU * float(k) / float(dirs)
			if not _point_on_land(x + cos(a) * rr, z + sin(a) * rr, buckets):
				return false
	return true


## Максимальный гарантированный радиус суши вокруг клетки (с шагом 0.25).
static func _cloud_safe_radius(anchor: Vector3, buckets: Dictionary, max_r: float) -> float:
	var r: float = max_r
	while r >= 0.5:
		if _disk_on_land(anchor.x, anchor.z, r, buckets):
			return r
		r -= 0.25
	return 0.0


## Якоря облаков: только клетки суши с безопасным радиусом, равномерно по углам.
## Если суша крошечная — берём лучшие клетки и облака пропорционально меньше.
func _cloud_anchor_candidates(rng: DetRng) -> Array:
	var out: Array = []
	var tiles: Array = _land_tiles
	if tiles.is_empty():
		# Запасной путь (set_world без клеток): компактное кольцо внутри радиуса.
		var rad: float = clampf(_radius * 0.34, 2.0, 7.0)
		for i: int in range(6):
			var ang: float = TAU * float(i) / 6.0 + 0.3
			out.append({"anchor": Vector3(cos(ang) * rad, 0.0, sin(ang) * rad), "safe": clampf(rad * 0.5, 1.4, 3.4)})
		return out
	var buckets: Dictionary = _cloud_land_buckets(tiles)
	var scored: Array = []
	for t: Variant in tiles:
		var p: Vector3 = t as Vector3
		var safe: float = _cloud_safe_radius(p, buckets, CLOUD_MAX_SAFE_RADIUS)
		if safe >= CLOUD_MIN_SAFE_RADIUS:
			scored.append({"p": p, "safe": safe})
	if scored.size() < 3:
		# Маленький/узкий остров: берём лучшие клетки (даже с меньшим запасом), но
		# только сушу. Облака при этом строятся пропорционально меньше.
		scored.clear()
		for t2: Variant in tiles:
			var p2: Vector3 = t2 as Vector3
			var safe2: float = _cloud_safe_radius(p2, buckets, CLOUD_MAX_SAFE_RADIUS)
			scored.append({"p": p2, "safe": safe2})
		scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["safe"]) > float(b["safe"]))
		scored = scored.slice(0, mini(CLOUD_CLUSTER_COUNT, scored.size()))
	# Предпочитаем якоря в видимой при отдалении зоне вокруг центра камеры (0,0):
	# иначе облака уедут на дальние соседние острова за кадром. Если в зоне мало
	# суши — расширяем её, затем берём всё.
	var near: Array = []
	var far: Array = []
	for si: int in range(scored.size()):
		var sd: Dictionary = scored[si] as Dictionary
		var sp: Vector3 = sd["p"] as Vector3
		var d0: float = Vector2(sp.x, sp.z).length()
		if d0 <= CLOUD_ANCHOR_RADIUS:
			near.append(sd)
		elif d0 <= CLOUD_ANCHOR_RADIUS_FAR:
			far.append(sd)
	var pool: Array = near
	if pool.size() < 4:
		pool = near + far
	if pool.size() < 3:
		pool = scored
	# Равномерно по углу вокруг центра камеры, чтобы облака покрывали весь остров.
	var ordered: Array = []
	for pi: int in range(pool.size()):
		var pd: Dictionary = pool[pi] as Dictionary
		var pp: Vector3 = pd["p"] as Vector3
		ordered.append({"p": pp, "safe": float(pd["safe"]), "angle": atan2(pp.z, pp.x)})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["angle"]) < float(b["angle"]))
	var n: int = mini(CLOUD_CLUSTER_COUNT, ordered.size())
	for i2: int in range(n):
		var frac: float = (float(i2) + 0.5 + (rng.randf() - 0.5) * 0.4) / float(n)
		var idx: int = clampi(int(floor(frac * float(ordered.size()))), 0, ordered.size() - 1)
		var cand: Dictionary = ordered[idx] as Dictionary
		var cp: Vector3 = cand["p"] as Vector3
		var rel: Vector3 = cp - _center
		rel.y = 0.0
		out.append({"anchor": rel, "safe": float(cand["safe"])})
	return out


## Направление взгляда камеры (для компенсации ортографического параллакса).
func _camera_forward() -> Vector3:
	if _cam != null and is_instance_valid(_cam):
		var z: Vector3 = _cam.global_transform.basis.z
		if z.length_squared() > 0.0001:
			var f: Vector3 = -z.normalized()
			if absf(f.y) > 0.05:
				return f
	# Запасной вариант — ортокамера вида поселения по умолчанию (az 45°, elev 35°).
	var elev: float = 0.61548
	var az: float = 0.7853982
	return Vector3(-sin(az) * cos(elev), -sin(elev), -cos(az) * cos(elev)).normalized()


## Отладочная проверка границ облаков: все ли клубы (центр + край) визуально над
## сушей при текущей камере. Используется в рендер-проверке, на геймплей не влияет.
func cloud_bounds_report() -> Dictionary:
	var fwd: Vector3 = _camera_forward()
	var denom: float = maxf(absf(fwd.y), 0.05)
	# 1) Над сушей вообще (не над водой/пустотой) — по клеткам суши в плане.
	var land_buckets: Dictionary = _cloud_land_buckets(_land_tiles)
	# 2) Над видимой поверхностью плиток: верхушка на высоте h проецируется как
	# точка земли p + fwd.xz * (h / |fwd.y|). Из-за перепадов высот на стыках
	# часть точек может попасть на грани уступов (это всё ещё суша, не вода).
	# Экранная проекция верхушек плиток: верхушка на высоте h проецируется как
	# точка земли p + fwd.xz * (h / |fwd.y|). Облако должно лежать над этой
	# проекцией (видимой поверхностью плиток), а не над основанием у воды.
	var tops: Array = []
	for t: Variant in _land_tiles:
		var tp: Vector3 = t as Vector3
		tops.append(Vector3(tp.x + fwd.x * (tp.y / denom), 0.0, tp.z + fwd.z * (tp.y / denom)))
	var top_buckets: Dictionary = _cloud_land_buckets(tops)
	var total: int = 0
	var outside: int = 0
	var top_outside: int = 0
	var clusters: int = 0
	for cl: Dictionary in _cloud_clusters:
		var cn: Node3D = cl.get("node") as Node3D
		if cn == null or not is_instance_valid(cn):
			continue
		clusters += 1
		for ch: Node in cn.get_children():
			var puff: MeshInstance3D = ch as MeshInstance3D
			if puff == null:
				continue
			var pr: float = puff.scale.x
			# Кластер может быть повёрнут вокруг Y — берём смещение клуба в осях вида.
			var local: Vector3 = cn.basis * puff.position
			var py: float = local.y
			# Экранная проекция клуба на землю: G = P + fwd * (P.y / |fwd.y|).
			# Координаты вида: кластеры локальны для _fx_root, сдвинутого в _center,
			# а клетки суши (_land_tiles) — в мировых координатах вида.
			var gx: float = _center.x + cn.position.x + local.x + fwd.x * (py / denom)
			var gz: float = _center.z + cn.position.z + local.z + fwd.z * (py / denom)
			total += 1
			if not _point_on_land(gx, gz, land_buckets):
				outside += 1
			if not _point_on_land(gx, gz, top_buckets):
				top_outside += 1
			for k: int in range(8):
				var a: float = TAU * float(k) / 8.0
				total += 1
				if not _point_on_land(gx + cos(a) * pr * 0.98, gz + sin(a) * pr * 0.98, land_buckets):
					outside += 1
				if not _point_on_land(gx + cos(a) * pr * 0.98, gz + sin(a) * pr * 0.98, top_buckets):
					top_outside += 1
	return {
		"land_tiles": _land_tiles.size(), "clusters": clusters,
		"checks": total, "outside": outside, "top_outside": top_outside,
		"ok": outside == 0 and total > 0,
	}


func _build_mist() -> void:
	_mist_mat = StandardMaterial3D.new()
	_mist_mat.albedo_color = Color(0.86, 0.90, 0.94, 0.0)
	_mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mist_mat.disable_receive_shadows = true
	_mist_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mist_root = Node3D.new()
	_mist_root.name = "Mist"
	_mist_root.visible = false
	_fx_root.add_child(_mist_root)
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("atmosphere|mist|%d" % CLOUD_SEED))
	for i: int in range(11):
		var pm: SphereMesh = SphereMesh.new()
		pm.radius = 1.0
		pm.height = 1.0
		pm.radial_segments = 12
		pm.rings = 5
		var puff: MeshInstance3D = MeshInstance3D.new()
		puff.mesh = pm
		puff.material_override = _mist_mat
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang: float = TAU * float(i) / 11.0 + rng.randf() * 0.5
		var rad: float = _spread_radius * (0.1 + 0.9 * rng.randf())
		var base: Vector3 = Vector3(cos(ang) * rad, 1.0 + rng.randf() * 1.4, sin(ang) * rad)
		var pr: float = 2.0 + rng.randf() * 1.8
		puff.position = base
		puff.scale = Vector3(pr, pr * 0.27, pr * (0.8 + rng.randf() * 0.4))
		_mist_root.add_child(puff)
		_mist_nodes.append({"node": puff, "base": base, "phase": rng.randf() * TAU})


func _build_particles() -> void:
	var reach: float = _spread_radius + 5.0
	# --- Дождь: тонкие полупрозрачные штрихи, летят вниз с наклоном. ---
	var rain_mat: StandardMaterial3D = StandardMaterial3D.new()
	rain_mat.albedo_color = Color(0.72, 0.85, 1.0, 0.62)
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rain_mat.disable_receive_shadows = true
	_rain_mat = rain_mat
	var rain_mesh: BoxMesh = BoxMesh.new()
	rain_mesh.size = Vector3(0.034, 0.62, 0.034)
	rain_mesh.material = rain_mat
	_rain = CPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 560
	_rain.lifetime = 0.85
	_rain.preprocess = 0.8
	_rain.local_coords = true
	_rain.mesh = rain_mesh
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(reach, 0.4, reach)
	_rain.position = Vector3(0.0, 9.5, 0.0)
	_rain.direction = Vector3(0.14, -1.0, 0.06)
	_rain.spread = 5.0
	_rain.gravity = Vector3(2.5, -15.0, 1.0)
	_rain.initial_velocity_min = 11.0
	_rain.initial_velocity_max = 16.0
	_rain.scale_amount_min = 0.7
	_rain.scale_amount_max = 1.3
	_rain.particle_flag_align_y = true
	_rain.visible = false
	_fx_root.add_child(_rain)

	# --- Снег: мелкие белые хлопья, медленно кружатся и падают. ---
	var snow_mat: StandardMaterial3D = StandardMaterial3D.new()
	snow_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	snow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	snow_mat.disable_receive_shadows = true
	_snow_mat = snow_mat
	var snow_mesh: SphereMesh = SphereMesh.new()
	snow_mesh.radius = 0.06
	snow_mesh.height = 0.12
	snow_mesh.radial_segments = 6
	snow_mesh.rings = 3
	snow_mesh.material = snow_mat
	_snow = CPUParticles3D.new()
	_snow.name = "Snow"
	_snow.amount = 340
	_snow.lifetime = 6.5
	_snow.preprocess = 5.0
	_snow.local_coords = true
	_snow.mesh = snow_mesh
	_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_snow.emission_box_extents = Vector3(reach, 0.4, reach)
	_snow.position = Vector3(0.0, 8.8, 0.0)
	_snow.direction = Vector3(0.2, -1.0, 0.1)
	_snow.spread = 22.0
	_snow.gravity = Vector3(0.5, -0.45, 0.25)
	_snow.initial_velocity_min = 0.7
	_snow.initial_velocity_max = 1.7
	_snow.damping_min = 0.05
	_snow.damping_max = 0.15
	_snow.scale_amount_min = 0.5
	_snow.scale_amount_max = 1.2
	_snow.visible = false
	_fx_root.add_child(_snow)


## Короткая сводка для проверок/отладки (не влияет на рендер).
func debug_state() -> Dictionary:
	return {
		"weather": _weather_id,
		"sun_energy": _cur_sun_energy,
		"sun_elevation": _cur_sun_elevation,
		"sun_azimuth": _cur_sun_azimuth,
		"ambient_energy": _cur_ambient_energy,
		"fill_energy": _cur_fill_energy,
		"night": _cur_night,
		"warm": _cur_warm,
		"fog_density": _cur_fog_density,
		"cloud_t": _cur_cloud_t,
		"mist_alpha": _cur_mist_alpha,
		"shadow_quality": _applied_shadow_q,
		"rain_visible": _rain != null and _rain.visible,
		"snow_visible": _snow != null and _snow.visible,
		"clouds_visible": _cloud_root != null and _cloud_root.visible,
		"cloud_clusters": _cloud_clusters.size(),
		"land_tiles": _land_tiles.size(),
	}
