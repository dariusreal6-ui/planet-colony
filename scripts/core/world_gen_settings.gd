class_name WorldGenSettings
extends RefCounted
## Настройки процедурной генерации мира (экран «Новая игра» → PlanetGenerator).
## Объект сериализуется в обычный Dictionary и может храниться в профиле/сейве.

var world_seed: int = 20261225
## Размер глобальной карты — число секторов. 7 — legacy-значение (старые партии/тесты),
## новая игра: 14 («маленькая») .. 64 («большая») или своё значение в этом диапазоне.
var sector_count: int = 7
## Сколько гексов с ресурсами стараться разместить в каждом секторе (кроме столицы).
var resource_hexes_per_sector: int = 4
## Запас ресурса в одном гексе: доля от cell_max из resources.json.
var resource_amount_min: float = 0.45
var resource_amount_max: float = 1.0
## Максимум разных типов ресурсов в одном секторе (не более 2 по правилам мира).
var max_resource_types_per_sector: int = 2
## Частота появления лесов: 1.0 — как в базовой генерации.
var forest_frequency: float = 1.0
## Кучность леса: 0.0 — рассеянный, 1.0 — плотные массивы.
var forest_cluster: float = 0.55


static func defaults() -> WorldGenSettings:
	return WorldGenSettings.new()


static func from_dict(d: Dictionary) -> WorldGenSettings:
	var s: WorldGenSettings = WorldGenSettings.new()
	s.world_seed = int(d.get("world_seed", s.world_seed))
	s.sector_count = int(d.get("sector_count", s.sector_count))
	s.resource_hexes_per_sector = int(d.get("resource_hexes_per_sector", s.resource_hexes_per_sector))
	s.resource_amount_min = float(d.get("resource_amount_min", s.resource_amount_min))
	s.resource_amount_max = float(d.get("resource_amount_max", s.resource_amount_max))
	s.max_resource_types_per_sector = int(d.get("max_resource_types_per_sector", s.max_resource_types_per_sector))
	s.forest_frequency = float(d.get("forest_frequency", s.forest_frequency))
	s.forest_cluster = float(d.get("forest_cluster", s.forest_cluster))
	if d.has("sector_count"):
		s.sector_count = int(d.get("sector_count", s.sector_count))
	s.clamp_values()
	return s


func to_dict() -> Dictionary:
	return {
		"world_seed": world_seed,
		"sector_count": sector_count,
		"resource_hexes_per_sector": resource_hexes_per_sector,
		"resource_amount_min": resource_amount_min,
		"resource_amount_max": resource_amount_max,
		"max_resource_types_per_sector": max_resource_types_per_sector,
		"forest_frequency": forest_frequency,
		"forest_cluster": forest_cluster,
	}


func clamp_values() -> void:
	world_seed = maxi(0, world_seed)
	# 7 — совместимость со старыми партиями/тестами; остальное — 14..64.
	if sector_count != 7:
		sector_count = clampi(sector_count, 14, 64)
	resource_hexes_per_sector = clampi(resource_hexes_per_sector, 0, 12)
	resource_amount_min = clampf(resource_amount_min, 0.05, 1.0)
	resource_amount_max = clampf(resource_amount_max, resource_amount_min, 1.0)
	max_resource_types_per_sector = clampi(max_resource_types_per_sector, 1, 4)
	forest_frequency = clampf(forest_frequency, 0.0, 2.0)
	forest_cluster = clampf(forest_cluster, 0.0, 1.0)


## Проверка перед запуском генерации. Пустой массив — настройки корректны.
func validate() -> Array[String]:
	var errors: Array[String] = []
	if world_seed < 0:
		errors.append("seed must be >= 0")
	if sector_count != 7 and (sector_count < 14 or sector_count > 64):
		errors.append("sector_count must be 7 (legacy) or 14..64")
	if resource_hexes_per_sector < 0 or resource_hexes_per_sector > 12:
		errors.append("resource_hexes_per_sector must be 0..12")
	if resource_amount_min <= 0.0 or resource_amount_min > 1.0:
		errors.append("resource_amount_min must be 0.05..1.0")
	if resource_amount_max < resource_amount_min or resource_amount_max > 1.0:
		errors.append("resource_amount_max must be >= min and <= 1.0")
	if max_resource_types_per_sector < 1 or max_resource_types_per_sector > 4:
		errors.append("max_resource_types_per_sector must be 1..4")
	if forest_frequency < 0.0 or forest_frequency > 2.0:
		errors.append("forest_frequency must be 0..2")
	if forest_cluster < 0.0 or forest_cluster > 1.0:
		errors.append("forest_cluster must be 0..1")
	return errors
