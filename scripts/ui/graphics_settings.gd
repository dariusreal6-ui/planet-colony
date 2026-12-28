class_name GraphicsSettings
extends RefCounted
## Этап Б: пресеты графики, автоподбор и применение настроек к движку.
## Хранение/санитайз — в GameSettings (user://settings.cfg), здесь — таблицы
## пресетов, автовыбор по адаптеру/разрешению и применение к Window/DisplayServer.
##
## UI Scale: content_scale_mode = CANVAS_ITEMS, base 1280×720, aspect = EXPAND,
## content_scale_factor = ui_scale. Масштабируется только интерфейс; 3D-вид
## (ColonyView3D) живёт в SubViewportContainer со stretch=true и PRESET_FULL_RECT:
## он занимает 100% окна при любом разрешении/UI Scale (без серой полосы), а
## 3D Render Scale применяется к внутреннему буферу (scaling_3d_scale).

const PRESET_LOW: String = "low"
const PRESET_MEDIUM: String = "medium"
const PRESET_HIGH: String = "high"
const PRESET_CUSTOM: String = "custom"
const PRESET_ORDER: Array[String] = ["low", "medium", "high"]
const PRESET_TITLES: Dictionary = {"low": "Низкое", "medium": "Среднее", "high": "Высокое", "custom": "Настраиваемое"}
## Пресет задаёт: 3D render scale, качество теней (0..3), MSAA (0/1/2 → выкл/2x/4x),
## дальность камеры/теней, VSync, лимит FPS (0 — без лимита). UI scale — отдельно,
## автоподбор по разрешению экрана (см. auto_ui_scale_for).
const PRESET_VALUES: Dictionary = {
	"low": {"render_scale": 0.65, "shadow_quality": 0, "msaa": 0, "draw_distance": 60.0, "vsync": true, "fps_limit": 60},
	"medium": {"render_scale": 0.9, "shadow_quality": 2, "msaa": 0, "draw_distance": 80.0, "vsync": true, "fps_limit": 0},
	"high": {"render_scale": 1.0, "shadow_quality": 3, "msaa": 1, "draw_distance": 120.0, "vsync": true, "fps_limit": 0},
}
## Фиксированные разрешения окна (нативное — 0×0 — добавляется в UI первым пунктом).
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080)]
const WINDOW_MODES: Array[String] = ["exclusive", "borderless", "windowed"]
const WINDOW_TITLES: Array[String] = ["Полный экран", "Без рамок", "В окне"]
const MSAA_TITLES: Array[String] = ["Выкл", "2x", "4x"]
const FPS_LIMITS: Array[int] = [30, 60, 120, 0]
const FPS_TITLES: Array[String] = ["30", "60", "120", "Без лимита"]
const BASE_UI_SIZE: Vector2i = Vector2i(1280, 720)


## Автопресет по имени видеоадаптера. GTX 1050 / GTX 9xx / Intel / неизвестный → Medium
## (безопасный default); RTX 30/40/50 и RX 6xxx/7xxx/9xxx → High. Строка адаптера не
## привязана к версии драйвера; при отсутствии данных — Medium.
static func auto_preset_for_adapter(adapter: String) -> String:
	var a: String = adapter.to_lower()
	if a.contains("rtx 30") or a.contains("rtx 40") or a.contains("rtx 50") \
			or a.contains("rx 6") or a.contains("rx 7") or a.contains("rx 9"):
		return PRESET_HIGH
	return PRESET_MEDIUM


## Авто UI scale по разрешению экрана: 2560×1080/1440p+ → 118%,
## 1920×1080 → 105%, 1280×720 → 100% (диапазон слайдера 80–140%).
static func auto_ui_scale_for(screen_px: Vector2i) -> float:
	if screen_px.x >= 2560 or screen_px.y >= 1440:
		return 1.18
	if screen_px.y >= 1080 or screen_px.x >= 1920:
		return 1.05
	return 1.0


## Размер экрана; в headless/missing — размер корневого окна, иначе 1280×720.
static func screen_size() -> Vector2i:
	var s: Vector2i = DisplayServer.screen_get_size()
	if s.x > 0 and s.y > 0:
		return s
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null and loop.root.size.x > 0 and loop.root.size.y > 0:
		return loop.root.size
	return Vector2i(1280, 720)


## Применить настройки к движку. В headless меняем только безопасные свойства
## канваса (content_scale); разрешение/режим окна/vsync/лимит FPS не трогаем.
static func apply_engine(gs) -> void:
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null:
		var root: Window = loop.root
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_size = BASE_UI_SIZE
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.content_scale_factor = clampf(float(gs.ui_scale), float(gs.UI_SCALE_MIN), float(gs.UI_SCALE_MAX))
		root.scaling_3d_scale = clampf(float(gs.graphics_render_scale), 0.5, 1.0)
		var msaa_i: int = clampi(int(gs.graphics_msaa), 0, 2)
		root.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][msaa_i]
	if DisplayServer.get_name() == "headless":
		return
	_apply_screen(gs)
	Engine.max_fps = maxi(0, int(gs.graphics_fps_limit))
	if loop != null:
		# 3D-виды (ColonyView3D) получают тени/дальность/MSAA/масштаб рендера.
		loop.call_group("graphics_listeners", "apply_graphics_settings")


## Режим окна, разрешение, VSync. Безопасно вызывать повторно (идемпотентно).
static func _apply_screen(gs) -> void:
	var mode_name: String = String(gs.window_mode)
	var win_mode: int = DisplayServer.WINDOW_MODE_WINDOWED
	if mode_name == "exclusive":
		win_mode = DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	elif mode_name == "borderless":
		win_mode = DisplayServer.WINDOW_MODE_FULLSCREEN
	# В headless/без экрана DisplayServer.screen_get_size может быть 0 — гард.
	var screen_id: int = DisplayServer.window_get_current_screen()
	var scr: Vector2i = DisplayServer.screen_get_size(screen_id)
	var target: Vector2i = Vector2i(maxi(0, int(gs.screen_width)), maxi(0, int(gs.screen_height)))
	if target.x <= 0 or target.y <= 0:
		target = scr
	if target.x <= 0 or target.y <= 0:
		target = Vector2i(1280, 720)
	var cur_mode: int = DisplayServer.window_get_mode()
	if mode_name == "windowed":
		if cur_mode != win_mode:
			DisplayServer.window_set_mode(win_mode)
		if scr.x > 0:
			target.x = mini(target.x, scr.x)
		if scr.y > 0:
			target.y = mini(target.y, scr.y)
		if DisplayServer.window_get_size() != target:
			DisplayServer.window_set_size(target)
			if scr.x > 0 and scr.y > 0:
				DisplayServer.window_set_position(Vector2i(maxi(0, (scr.x - target.x) / 2), maxi(0, (scr.y - target.y) / 2)))
	elif mode_name == "borderless":
		# Без рамок = полноэкранный нативный режим; выбранное разрешение не применяется
		# (в этом режиме используется разрешение экрана), но сохраняется для windowed.
		if cur_mode != win_mode:
			DisplayServer.window_set_mode(win_mode)
		if scr.x > 0 and scr.y > 0 and DisplayServer.window_get_size() != scr:
			DisplayServer.window_set_size(scr)
	else:
		if DisplayServer.window_get_size() != target:
			DisplayServer.window_set_size(target)
		if cur_mode != win_mode:
			DisplayServer.window_set_mode(win_mode)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(gs.graphics_vsync) else DisplayServer.VSYNC_DISABLED)
