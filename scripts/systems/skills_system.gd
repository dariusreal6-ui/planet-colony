class_name SkillsSystem
extends SimSystem
## Навыки (этап 5, раздел 3 шаг 5 и раздел 4.3): опыт, обучение (TEACH), разовые задания.
##  - TEACH: учитель с приказом ORDER_TEACH (order_task_id = id ученика, order_skill = навык)
##    стоящий рядом с учеником (Чебышёв <= 1) даёт ученику опыт:
##    skill_xp_to_next(навык, уровень ученика) * teaching.xp_factor_per_second * dt
##    (кривая опыта из skills.json: xp_base * xp_growth^level, т.е. 100 * 1.6^(L-1));
##  - разовые задания ORDER_ODD_JOB (needs.json odd_jobs): опыт в навык задания,
##    пока уровень ниже odd_jobs[job].max_level; работа идёт, пока колонист не занят другим.
## Навык с уровня 0 растёт (порог = xp_base * xp_growth^level — см. Unit.add_skill_xp).

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "skills"


func tick(world: WorldState, dt: float) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key] as Unit
		if u == null:
			continue
		if u.order_kind == Unit.ORDER_TEACH:
			_tick_teach(world, u, dt)
		elif u.order_kind == Unit.ORDER_ODD_JOB:
			_tick_odd_job(u, dt)


## Учитель учит ученика, если стоит рядом.
func _tick_teach(world: WorldState, teacher: Unit, dt: float) -> void:
	var student: Unit = world.units.get(teacher.order_task_id, null) as Unit
	if student == null:
		teacher.clear_work_order()
		return
	var skill: String = teacher.order_skill
	if skill == "" or _data.skill_entry(skill).is_empty():
		teacher.clear_work_order()
		return
	# Ученик должен быть в том же поселении и отставать по уровню (4.3).
	var teaching: Dictionary = _data.needs_cfg("teaching")
	var min_gap: int = int(teaching.get("min_level_gap", 2))
	if teacher.skill_level(skill) - student.skill_level(skill) < min_gap:
		teacher.clear_work_order()
		return
	if maxi(absi(teacher.cell.x - student.cell.x), absi(teacher.cell.y - student.cell.y)) > 1:
		return  # ещё идёт к ученику
	var factor: float = float(teaching.get("xp_factor_per_second", 0.02))
	var xp: float = _data.skill_xp_to_next(skill, student.skill_level(skill)) * factor * dt
	student.add_skill_xp(skill, xp, _data)


## Разовое задание: опыт в навык задания до порога уровня из needs.json.
func _tick_odd_job(u: Unit, dt: float) -> void:
	var jobs: Dictionary = _data.needs_cfg("odd_jobs")
	var entry: Dictionary = jobs.get(u.order_job, {}) as Dictionary
	if entry.is_empty():
		u.clear_work_order()
		return
	var skill: String = String(entry.get("skill", ""))
	var max_level: int = int(entry.get("max_level", 1))
	if skill == "" or u.skill_level(skill) >= max_level:
		u.clear_work_order()
		return
	var factor: float = float(entry.get("xp_per_second_factor", 0.01))
	var xp: float = _data.skill_xp_to_next(skill, u.skill_level(skill)) * factor * dt
	u.add_skill_xp(skill, xp, _data)
