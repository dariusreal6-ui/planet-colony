class_name GameCalendar
extends RefCounted
## Календарь для отображения (data/calendar.json): день недели, дата, сезон,
## фаза света/ночи и погода. Только чтение ticking-а: ничего не пишет в WorldState.
## Свет: доля суток light_share (0.6) — светло, остальное — ночь.
## Погода детерминирована по (seed мира, номер дня) через DetRng — не симуляция.

const DEFAULT_LIGHT_SHARE: float = 0.6
const DEFAULT_WEEKDAYS: Array = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
const DEFAULT_WEATHER: Array = [{"id": "clear", "title": "Ясно", "weight": 1.0}]


## Минуты от полуночи по тику: floor((tick mod ticks_per_day) * 1440 / ticks_per_day) + start_hour*60.
## v18: start_hour (calendar.json, по умолчанию 0) — партия стартует утром (tick 0 = 08:00).
## Только целые числа (tick >= 0, ticks_per_day >= 1), поэтому деление = floor.
static func minutes_of_day(tick: int, tpd: int, start_hour: int = 0) -> int:
	var day_ticks: int = maxi(1, tpd)
	var t: int = tick % day_ticks
	if t < 0:
		t += day_ticks
	return ((t * 1440) / day_ticks + clampi(start_hour, 0, 23) * 60) % 1440


## Время суток «ЧЧ:ММ» по тику: час = m / 60, минуты = m mod 60.
static func time_text(tick: int, tpd: int, start_hour: int = 0) -> String:
	var m: int = minutes_of_day(tick, tpd, start_hour)
	return "%02d:%02d" % [m / 60, m % 60]


## Дней в году (сумма days сезонов из calendar.json; по умолчанию 1).
static func days_per_year(cal: Dictionary) -> int:
	var total: int = 0
	for s: Variant in (cal.get("seasons", []) as Array):
		total += maxi(1, int((s as Dictionary).get("days", 1)))
	return maxi(total, 1)


## Всё, что нужно верхней панели и ночному затемнению.
static func info(data: GameData, world_seed: int, tick: int) -> Dictionary:
	var cal: Dictionary = data.calendar_cfg()
	var tpd: int = maxi(1, data.ticks_per_day())
	var start_hour: int = clampi(int(cal.get("start_hour", 0)), 0, 23)
	# Сдвиг: tick0 = start_hour:00. Сутки/неделя/сезон перекатываются в полночь.
	var off: int = (start_hour * tpd) / 24
	var shifted: int = tick + off
	var day_index: int = int(shifted / tpd)
	var frac: float = float(posmod(shifted, tpd)) / float(tpd)
	var weekdays: Array = cal.get("weekdays", DEFAULT_WEEKDAYS) as Array
	var dweek: int = maxi(1, int(cal.get("days_per_week", weekdays.size())))
	var weekday: String = String(weekdays[day_index % mini(dweek, weekdays.size())])
	var season: Dictionary = season_for(cal, day_index)
	var share: float = clampf(float(cal.get("light_share", DEFAULT_LIGHT_SHARE)), 0.05, 0.95)
	var is_night: bool = frac >= share
	var weather: Dictionary = weather_for(cal, world_seed, day_index)
	var mins: int = minutes_of_day(tick, tpd, start_hour)
	var time_str: String = "%02d:%02d" % [mins / 60, mins % 60]
	var year_days: int = days_per_year(cal)
	return {
		"day": day_index + 1,
		"weekday": weekday,
		"date": "День %d" % (day_index + 1),
		"season_id": String(season.get("id", "")),
		"season": String(season.get("title", "")),
		"frac": frac,
		"is_night": is_night,
		"phase": "Ночь" if is_night else "Свет",
		"light_share": share,
		"start_hour": start_hour,
		"weather_id": String(weather.get("id", "clear")),
		"weather": String(weather.get("title", "Ясно")),
		# Время суток: «Пн 06:25» и составляющие.
		"minutes": mins,
		"hour": mins / 60,
		"minute": mins % 60,
		"time": time_str,
		"clock": "%s %s" % [weekday, time_str],
		# Год и номер дня в году (цикл сезонов calendar.json).
		"year": day_index / year_days + 1,
		"day_of_year": day_index % year_days + 1,
	}


## Сезон по номеру дня: цикл seasons[].days (по кругу, если дни вышли за цикл).
static func season_for(cal: Dictionary, day_index: int) -> Dictionary:
	var seasons: Array = cal.get("seasons", []) as Array
	if seasons.is_empty():
		return {}
	var total: int = 0
	for s: Variant in seasons:
		total += maxi(1, int((s as Dictionary).get("days", 1)))
	var d: int = day_index % maxi(total, 1)
	var acc: int = 0
	for s: Variant in seasons:
		acc += maxi(1, int((s as Dictionary).get("days", 1)))
		if d < acc:
			return s as Dictionary
	return seasons[0] as Dictionary


## Погода дня: взвешенный выбор DetRng по (seed, день). Визуальный слой, не симуляция.
static func weather_for(cal: Dictionary, world_seed: int, day_index: int) -> Dictionary:
	var wcfg: Dictionary = cal.get("weather", {}) as Dictionary
	var types: Array = wcfg.get("types", DEFAULT_WEATHER) as Array
	if types.is_empty():
		return DEFAULT_WEATHER[0] as Dictionary
	# Первый день — ясно: старт в 08:00 не должен выглядеть «ночью» из-за
	# случайно выпавшего тумана/дождя; далее погода детерминирована как раньше.
	if day_index == 0:
		for t0: Variant in types:
			if String((t0 as Dictionary).get("id", "")) == "clear":
				return t0 as Dictionary
	var weights: Array = []
	for t: Variant in types:
		weights.append(float((t as Dictionary).get("weight", 1.0)))
	var rng: DetRng = DetRng.new(WorldState.fnv1a_32("%d|weather|%d" % [world_seed, day_index]))
	return types[rng.pick_weighted(weights)] as Dictionary


## Короткая подпись фазы для верхней панели.
static func phase_label(info: Dictionary) -> String:
	var frac: float = float(info.get("frac", 0.0))
	var share: float = float(info.get("light_share", DEFAULT_LIGHT_SHARE))
	if frac >= share:
		return "Ночь"
	if frac < 0.1 or frac > share - 0.1:
		return "Рассвет/закат"
	return "Свет"


## Доля ночи для затемнения карты (0..1): плавные сумерки у границ дня.
static func night_factor(info: Dictionary) -> float:
	var frac: float = float(info.get("frac", 0.0))
	var share: float = clampf(float(info.get("light_share", DEFAULT_LIGHT_SHARE)), 0.05, 0.95)
	if frac < share:
		return 0.0
	var ramp: float = clampf((1.0 - share) * 0.15, 0.01, 0.08)
	var t: float = (frac - share) / maxf(ramp, 0.001)
	return clampf(t, 0.0, 1.0)


## Строка верхней панели: «Пн, День 3 • Лето • Свет • Дождь».
static func bar_text(info: Dictionary) -> String:
	return "%s, %s  •  %s  •  %s  •  %s" % [
		String(info.get("weekday", "")), String(info.get("date", "")),
		String(info.get("season", "")), phase_label(info), String(info.get("weather", "")),
	]
