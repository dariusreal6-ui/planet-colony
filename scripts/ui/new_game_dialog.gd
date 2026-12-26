extends Control
## Экран параметров новой игры: создаёт WorldGenSettings и возвращает его в Main.

signal start_requested(gen_settings: WorldGenSettings)
signal cancelled

var _seed: SpinBox = null
var _hexes: SpinBox = null
var _amount_min: SpinBox = null
var _amount_max: SpinBox = null
var _types: SpinBox = null
var _forest_freq: SpinBox = null
var _forest_cluster: SpinBox = null
var _error: Label = null


func open(current: WorldGenSettings = null) -> void:
	var s: WorldGenSettings = current if current != null else WorldGenSettings.defaults()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.03, 0.05, 0.08, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(590.0, 0.0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	var title: Label = UiTheme.label("Новая игра — параметры мира", 22, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var sub: Label = UiTheme.label("Мир строится детерминированно из seed. Ресурсы — конечные гексы; лес проходим, но замедляет движение.", 12, UiTheme.TEXT_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(540, 0)
	col.add_child(sub)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	col.add_child(grid)
	_seed = _spin(grid, "Сид мира", s.world_seed, 0.0, 2147483000.0, 1.0, 0)
	_hexes = _spin(grid, "Ресурсных гексов на сектор (0–12)", s.resource_hexes_per_sector, 0.0, 12.0, 1.0, 0)
	_types = _spin(grid, "Максимум типов ресурсов на сектор (1–4)", s.max_resource_types_per_sector, 1.0, 4.0, 1.0, 0)
	_amount_min = _spin(grid, "Минимальный запас гекса (доля 0.05–1)", s.resource_amount_min, 0.05, 1.0, 0.05, 2)
	_amount_max = _spin(grid, "Максимальный запас гекса (доля 0.05–1)", s.resource_amount_max, 0.05, 1.0, 0.05, 2)
	_forest_freq = _spin(grid, "Частота лесов (0–2)", s.forest_frequency, 0.0, 2.0, 0.1, 1)
	_forest_cluster = _spin(grid, "Кучность леса (0–1)", s.forest_cluster, 0.0, 1.0, 0.05, 2)
	_error = UiTheme.label("", 12, UiTheme.WARN)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.custom_minimum_size = Vector2(540, 0)
	col.add_child(_error)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	col.add_child(buttons)
	var cancel: Button = UiTheme.button("Отмена", 38)
	cancel.custom_minimum_size = Vector2(170, 38)
	cancel.pressed.connect(func() -> void:
		cancelled.emit()
		queue_free())
	buttons.add_child(cancel)
	var start: Button = UiTheme.button("Начать игру", 38)
	start.custom_minimum_size = Vector2(220, 38)
	start.pressed.connect(_on_start)
	buttons.add_child(start)


func _spin(grid: GridContainer, title: String, value: float, lo: float, hi: float, step: float, decimals: int) -> SpinBox:
	var l: Label = UiTheme.label(title, 13, UiTheme.TEXT)
	grid.add_child(l)
	var sp: SpinBox = SpinBox.new()
	sp.min_value = lo
	sp.max_value = hi
	sp.step = step
	sp.value = value
	sp.custom_minimum_size = Vector2(180, 30)
	sp.rounded = decimals == 0
	grid.add_child(sp)
	return sp


func _read() -> WorldGenSettings:
	var s: WorldGenSettings = WorldGenSettings.from_dict({
		"world_seed": int(_seed.value), "resource_hexes_per_sector": int(_hexes.value),
		"resource_amount_min": _amount_min.value, "resource_amount_max": _amount_max.value,
		"max_resource_types_per_sector": int(_types.value),
		"forest_frequency": _forest_freq.value, "forest_cluster": _forest_cluster.value,
	})
	return s


func _on_start() -> void:
	var s: WorldGenSettings = _read()
	var errs: Array[String] = s.validate()
	if not errs.is_empty():
		_error.text = "Проверьте параметры: " + ", ".join(errs)
		return
	if _amount_max.value < _amount_min.value:
		_error.text = "Максимальный запас не может быть меньше минимального."
		return
	start_requested.emit(s)
	queue_free()
