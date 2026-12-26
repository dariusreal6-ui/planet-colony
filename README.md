# Planet Colony

Кооперативная RTS (2–4 игрока) с колониями на одной планете: изометрия с «фейковым 3D»,
экономика на конечных ресурсах, стадии развития колоний, туман войны и бой.

**Текущий статус: pre-release `v0.7.0-alpha.4` — промежуточная сборка для тестирования.**
Она не является полным релизом: поверх v0.7.0-alpha.3 (управление, меню игры, настройки клавиш,
масштаб окна, главное меню из трёх спрайтов) добавлены этап 2 UI — панель колониста справа,
отладочный журнал решений на экране, заглушка «Графики (скоро)» — и этап 3: занятость клеток
(юнит не входит в занятую клетку, ждёт `pathfinding.blocked_ticks` тиков и обходит; основатель
`FOUND_SETTLEMENT` переносится в новую клетку с согласованной занятостью обеих клеток).
Расписание и приоритеты пока сохраняются и проверяются,
но поведение колонистов по ним не реализовано (этап B) — колонисты не спят и не работают по графику.
**Не всё, что описано в этом README, реализовано в коде**: нереализованное и непроверенное перечислено
в CHANGELOG («Не сделано») и в разделе «Что осталось / следующие этапы» ниже. Стабильный релиз — v0.6.0.

Ядро этапа 1 и 2 работает как раньше; сверху добавлен интерфейс: главное меню, настройки,
меню подключения к кооперативу с лобби и выбором фракций (люди / дворфы / орки),
игровой экран (сетка сектора + HUD + панель времени как в HOI) и полноценная схема
управления RTS: выделение рамкой, контрольные группы, закладки камеры, очередь приказов
и сетка приказов с иконками фракций (`Q W E R / A S D F / Z X C V`).
Настоящая сеть (ENet) — этап 7; заготовка транспорта (`NetworkTransport`/`LocalTransport`) уже подключена ко всем командам.

---

## Что сделано (этап 1)

- **Планета** (`scripts/core/planet.gd`): сетка секторов `columns × rows` (по умолчанию 6 секторов),
  у сектора есть биом, базовые запасы, уровень угрозы и соседи. Столица — в периферийном секторе
  с наименьшей угрозой, на клетке с проходимой площадкой 3×3 вокруг.
- **Сектор** (`scripts/core/sector.gd`, `sector_cell.gd`): сетка клеток 16×16 (из конфига).
  Клетка хранит тип рельефа, высоту, проходимость, точку ресурса (тип, запас, максимум, вес `m_i`)
  и занятость (юнит/здание).
- **Ресурсы** (`data/resources.json`): дерево (возобновляемое, только в лесных клетках),
  железо и металлы (конечные; металлы закрыты технологией `metallurgy`).
- **Восстановление ресурсов** (`scripts/systems/resource_regen_system.gd`), раз в `regen_cycle_ticks` тиков:

  ```
  P_i = min(1, p_base * m_i * (1 - N_i / N_max))
  ```

  где `p_base` — из `resources.json`, `m_i` — вес точки (`1` обычная, `4` богатая жила),
  `N_i` — текущий запас, `N_max` — максимум клетки. Возобновляемое дерево растёт только в
  существующих лесных точках; конечные ресурсы истощаются до нуля, а новые жилы появляются
  с малой вероятностью `spawn_chance` в подходящих пустых клетках (с учётом множителя биома).
- **Игровой цикл** (`scripts/tick/`): `Simulation` вызывает системы в фиксированном порядке:
  `commands → resources → movement → needs → gather → skills → combat → construction → production → research → colonies`
  (и `state_hash` по расписанию; полный список — в разделе «Что сделано (этап 5)»);
  `GameClock` (`scripts/core/`) даёт паузу и скорость **x1 / x2 / x4** — как в HOI.
  Часы лежат в `WorldState.clock`, поэтому темп **общий на всех игроков**:
  пауза и скорость меняются командой `TIME_CONTROL`, её может подать любой игрок.
  Частота тика — 10 в секунду (`data/config.json`), отрисовка отделена через accumulator pattern.
- **Поиск пути** (`scripts/systems/pathfinding.gd`): собственный A* на 4/8 соседях с двоичной кучей.
  Учитывает проходимость, занятость клеток, перепад высот `max_climb` и стоимость подъёма
  `climb_cost_penalty`; диагонали не срезают углы препятствий.
- **Слой команд** (`scripts/commands/`): `Command` (сериализуется в `Dictionary`) и
  `CommandProcessor` — единственная точка изменения мира. На этапе 1 работали только `MOVE` и `STOP`;
  сейчас работает большинство команд (см. разделы этапов 4–6), а заглушки (`SEND_RESOURCES`, `SET_ALLIANCE`)
  честно возвращают отказ `not_implemented` с причиной.
- **Генерация мира** — только по `seed` через `DetRng` (xorshift32) и `ValueNoise`; глобальные
  `randf()/randi()` в ядре не используются, поэтому одинаковый seed даёт одинаковую планету.
  `DetRng.chance()` и `DetRng.pick_weighted()` вызывают `self.randf()` явно: без `self` внутри
  класса срабатывал встроенный `randf()` движка, и генерация переставала быть детерминированной
  (тесты это ловят — см. «ГПСЧ (детерминизм)»).

## Запуск

Нужен Godot 4.3+ (используется только `gl_compatibility`, внешних зависимостей нет).

```bash
# игра (headless-вывод состояния планеты в консоль)
godot --headless --path . --quit-after 60
# или с окном: графики на этапе 1 нет, в консоли печатается состояние мира
godot --path .

# тесты ядра
godot --headless --path . --script res://tests/run_tests.gd
```

Код возврата тестов: `0` — всё прошло, `1` — есть провалы.

Управление: в меню клик по пунктам; в игре — см. раздел «Управление» ниже
(`Space` — пауза, `=` / `−` — скорость, `Esc` — назад в меню). Аргумент `-- --seed=12345` задаёт seed.

Панель времени сверху экрана (как в HOI): `◀` медленнее, `пауза/плей`, `▶` быстрее и
кнопки **x1 / x2 / x4**. Темп общий: любой игрок может поставить паузу и ускорить игру,
изменение сразу действует на всех.

## Сборка

Пресеты экспорта лежат в `export_presets.cfg` (Linux и Windows Desktop, x86_64). Нужны
экспортные шаблоны Godot 4.3 (`Godot_v4.3-stable_export_templates.tpz` → распаковать в
`~/.local/share/godot/export_templates/4.3.stable/`).

```bash
# Linux: build/linux/planet-colony.x86_64 + planet-colony.pck
godot --headless --path . --export-release "Linux" build/linux/planet-colony.x86_64

# Windows: build/windows/planet-colony.exe (+ .console.exe для вывода в консоль) + .pck
godot --headless --path . --export-release "Windows Desktop" build/windows/planet-colony.exe
```

Запуск собранной Linux-версии: `./planet-colony.x86_64 --headless --quit-after 90 -- --seed=777`
(файл `.pck` должен лежать рядом с бинарником). Кнопка `Planet Colony` в CI или вручную —
`.github/workflows/build.yml` прогоняет тесты, собирает обе платформы и прикладывает архивы
к релизу по тегу `v*`.

### Зеркальная проверка без Godot

`tools/verify_mirror.html` — не часть игры: это повтор математики `det_rng`, `pathfinding` и
формулы регенерации на JavaScript, чтобы проверить алгоритмы там, где нет бинарника Godot.
Откройте файл в браузере — результат печатается в `<pre>` и в консоль.

## Структура

```
project.godot
data/            config.json, resources.json, terrain.json, biomes.json, factions.json, skills.json,
                 needs.json, recipes.json, items.json, combat.json, tech_tree.json, colony.json,
                 buildings.json, settlement_actions.json, calendar.json, visual.json,
                 schedule.json, work_priorities.json, colonists.json, names.json
scripts/core/    det_rng, value_noise, game_data, sector_cell, sector, planet, unit, colony, building,
                 stockpile, work_task, world_state, game_clock, game_bootstrap
scripts/tick/    sim_system, simulation, game_session
scripts/systems/ planet_generator, pathfinding, resource_regen_system, movement_system, gather_system,
                 needs_system, skills_system, combat_system (минимальный), construction_system, production_system,
                 research_system, colony_system
scripts/commands/ command, command_processor
scripts/ui/      ui_theme, menu_background, main_menu, settings_screen, coop_screen,
                 lobby_screen, game_screen, game_settings, time_icon_button,
                 selection_model, icon_library, command_slot_button, view_host, global_map_screen,
                 visual_assets, game_calendar
assets/icons/    humans/, dwarves/, orcs/ — иконки фракций (128×128 PNG)
scripts/net/     lobby_player, lobby_state (лобби 2–4 игроков), local_transport, network_transport (заглушка)
scripts/main.gd  корневая сцена: переключение экранов (меню -> настройки/кооператив -> лобби -> игра)
scenes/main.tscn
tests/           mini_test, run_tests, test_core, test_ui, test_stage5, test_views, test_visual, test_schedule
tools/           verify_mirror.html (зеркальная проверка алгоритмов), screenshot.gd
docs/screenshots/ colony_view.png, global_map.png
```

### Новые файлы этапа 5

- `data/needs.json` — пороги сытости, еда, m(S), потеря здоровья, рост, TEACH, разовые задания.
- `data/recipes.json` — рецепты (grow_food, planks, iron_ingot, craft_iron_sword, craft_iron_armor, research_report), поле `bill` (лимит склада), `scrap`, `requires`.
- `data/items.json` — экипировка: слот, `requires`, модификаторы (урон, броня, скорость работы), стоимость.
- `data/combat.json` — параметры боя (базовый урон, броня, `xp_per_damage`).
- `scripts/core/stockpile.gd` — склад поселения (`player_id`), общий словарь с `Colony.stock`.
- `scripts/commands/command_queue.gd` — очередь команд, индексированная по `execute_tick`.
- `scripts/net/network_transport.gd`, `scripts/net/local_transport.gd` — интерфейс транспорта и локальная реализация.
- `scripts/systems/{needs,skills,production,research}_system.gd` — новые системы тика.
- `tests/test_stage5.gd` — 9 наборов этапа 5 (99 проверок в текущем прогоне).

## Архитектура (правила, которых держимся дальше)

- Состояние мира — чистые `RefCounted`-классы (`scripts/core`), без узлов сцены и без `_process`.
- Логика идёт фиксированным тиком `1 / rate` секунд; отрисовка только читает состояние.
- Изменять мир можно только через `CommandProcessor` (подготовка к сети: команды сериализуемы).
- Все числа баланса — в `data/*.json`; в коде только структура и формулы.
- Случайность — только `DetRng` с явным seed.

## Принятые допущения (этап 1)

| Тема | Решение |
|---|---|
| Размер сектора | 16×16 клеток (`sector.width/height` в конфиге) |
| Раскладка секторов | сетка `ceil(sqrt(N)) × ceil(N / cols)`; 6 секторов → 3×2 |
| Соседи сектора | только по сторонам (север/юг/запад/восток), без диагоналей |
| Угроза сектора | `threat` биома × случайный разброс 0.6–1.4, обрезано до `[0, 1]` |
| Столица | периферийный сектор (≥55% радиуса от центра сетки) с наименьшей угрозой; клетка не у края, с проходимой площадкой 3×3, без ресурса |
| Лес | отдельный шум (`forest_noise_threshold`), формируется только на высоте «равнина» |
| Проходимость | `water` непроходима; `lowland/land/forest/hills/mountain` проходимы, высота 0..3 |
| Перепад высот | `max_climb = 1` (подъём/спуск больше 1 клетки высоты запрещён), подъём дороже на `climb_cost_penalty` |
| Диагонали | разрешены, но только если обе смежные ортогональные клетки проходимы (углы не срезаются) |
| Занятость клетки | `occupant_id` (0 — свободна); юнит входит в клетку только когда она свободна; цель может быть занята (`allow_occupied_goal`) |
| Скорость юнита | 2 клетки/с по умолчанию (поле `speed` в `Unit`) |
| Дерево | только в клетках `forest` с уже существующей точкой; на пустых клетках не появляется |
| Железо/металлы | появляются в пустых подходящих клетках с вероятностью `spawn_chance × множитель биома` |
| Металлы | не восстанавливаются и не появляются, пока не открыта технология `metallurgy` |
| Регенерация | один цикл раз в `regen_cycle_ticks = 50` тиков (5 с при 10 тиках/с); при успехе запас +`regen_amount` |
| Запас ресурса | всегда в `[0, N_max]`; `take_resource` списывает не больше, чем есть |
| Технологии | дерево у каждого игрока своё (`shared: false` в `tech_tree.json`, см. этап 5) |
| Тик | 10 в секунду, `max_ticks_per_frame = 5`, «долг» времени обрезается до 5 тиков |

## Что сделано (этап 3)

- **Фракции** (`data/factions.json`): люди (`human`), дворфы (`dwarf`), орки (`orc`) —
  название, цвет, описание и бонус. Бонусы пока **выключены** (`bonuses_active: false`),
  модификаторы включим в экономике позже.
- **Настройки** (`GameSettings`): громкость общей/музыки/эффектов, полноэкранный режим,
  ник, фракция по умолчанию; `user://settings.cfg`, `sanitize()` / `apply()`.
- **Лобби** (`LobbyState`, `LobbyPlayer`): до 4 игроков, слоты, выбор фракции, готовность,
  `can_start()`. Модель готова к синхронизации по сети на этапе 7.
- **Экраны** (`scripts/ui/`): главное меню (Одиночная игра / Кооператив / Настройки / Выход),
  настройки, меню подключения (создать лобби / подключиться по адресу-заглушке), лобби,
  игровой экран. Тема и фон рисуются кодом (`UiTheme`, `MenuBackground`).
- **Игровой экран**: сетка сектора (цвет рельефа из `terrain.json`, ресурсы, здания, юниты,
  колонии), HUD (tick, скорость, запас ресурсов). Только читает `WorldState`.
- **Панель времени** (как в HOI): `◀ пауза/плей ▶` и кнопки `x1 / x2 / x4` в верхней панели;
  стрелками шаг по ступеням, шаг скорости снимает паузу. Команда `TIME_CONTROL` меняет
  общие часы мира (`WorldState.clock`), поэтому темп одинаков для всех игроков.
- **Тесты**: `tests/test_ui.gd` — фракции, `GameSettings`, `LobbyState`, дымовой тест экранов.

## Управление (этап 4)

| Клавиши | Действие |
|---|---|
| ЛКМ по юниту | выбрать |
| ЛКМ рамкой | выделить всех в рамке |
| `Shift` + ЛКМ / рамка | добавить к выделению (или снять по юниту) |
| `Ctrl` + ЛКМ / двойной клик | все юниты того же типа на экране |
| ПКМ по клетке | умное действие: ресурс → добыча, иначе движение |
| `A` + ЛКМ | атака-марш: идти в точку, атакуя врагов на пути |
| `M` + ЛКМ | движение без вступления в бой |
| `S` | стоп: остановить и снять все приказы (путь, работу, очередь) |
| `H` | держать позицию (не преследовать врагов) |
| `P` + ЛКМ | патруль между текущей клеткой и указанной точкой |
| `Q` | добыча (колонист) — укажите клетку с ресурсом |
| `D` / `F` | построить дом / ферму (укажите клетку стройки) |
| `V` | основать колонию |
| `Ctrl` + `1..9` | назначить выбранных в контрольную группу |
| `Shift` + `1..9` | добавить выбранных к существующей группе |
| `1..9` | выбрать группу; **двойное нажатие** — перенести камеру к группе |
| `Shift` + приказ | приказ в очередь (цепочка приказов: маршрут, стройка подряд) |
| `Tab` | переключить подгруппу (тип юнитов) внутри выделения |
| `F1` / `.` / `,` | выбрать бездействующего (свободного) рабочего |
| `Ctrl` + `F2..F8` | сохранить закладку камеры (сектор, панорама, зум) |
| `F2..F8` | прыжок к сохранённой закладке |
| `C` | перенести камеру к выделению |
| колесо мыши / СКМ / стрелки | зум / панорама / сдвиг камеры |
| `PageUp` / `PageDown` | предыдущий / следующий сектор |
| `Space` | пауза (общий темп; пока оставляем как есть) |
| `=` / `−` | быстрее / медленнее (x1 / x2 / x4) |
| `Esc` | отменить режим цели, иначе — в меню |

**Сетка приказов (Grid Layout)** — 4×3 иконок фракции в правом нижнем углу; буквы левой
части клавиатуры зеркалят расположение иконок:

```
Q  W  E  R      добыча    движение   держать   патруль
A  S  D  F      атака-марш  стоп     дом       ферма
Z  X  C  V      рабочий   тот же тип камера    колония
```

## Что сделано (этап 4)

- **Иконки** пользовательского архива: `assets/icons/{humans,dwarves,orcs}/*.png` (69 PNG,
  128×128, ~1.9 МБ) — атака, стоп, добыча, патруль, check/destroy, навыки, `ui_*`, логотипы.
  Доступ — `IconLibrary` (`scripts/ui/icon_library.gd`): набор своей фракции → запасной
  «люди» → `null`, смысловые подмены, кэш текстур.
- **Приказы юнитам**: `ATTACK_MOVE`, `HOLD_POSITION` (новые), `MOVE`, `STOP`, `PATROL`, `GATHER`,
  `BUILD`, `FOUND_COLONY`. В `Unit` — `ORDER_MOVE / ORDER_ATTACK_MOVE / ORDER_HOLD`,
  поле очереди `order_queue`. Очередь наполняется при `params["append"] = true` (Shift) и
  разбирается в `MovementSystem._take_queued_order`, когда путь закончен.
- **Выделение и группы**: `SelectionModel` (`scripts/ui/selection_model.gd`) — выделение,
  контрольные группы 1..9, закладки камеры, подгруппы (Tab), `prune()` чистит погибших.
- **Игровой экран** (`scripts/ui/game_screen.gd`): клик/рамка/модификаторы, режимы цели,
  камера (панорама, зум, закладки, центрирование), сетка приказов с иконками фракции
  (`CommandSlotButton` рисует букву-подсказку), карточка выделения, полоски здоровья.
- **Тесты**: 4 новых набора в `tests/test_ui.gd` (148 проверок).


### Этап 5: клавиши

- Новых клавиш нет: схема управления этапа 4 без изменений (`Space` — пауза через `TIME_CONTROL`).
- Карточка колониста и панель исследований (раздел 4.8 ТЗ) в этой версии не реализованы в `game_screen.gd`
  — это первый пункт «Что осталось».

## Что сделано (этап 5 — вертикальный срез)

- **Потребности и еда**: `data/needs.json`; `S` уменьшается на `consumption / ticks_per_day` каждый тик
  (`ticks_per_day` в `config.json`: сейчас 3000; в v0.5.0 было 600); ниже `hunger_threshold` колонист идёт к складу и ест
  (`eat_resume` возвращает прежний приказ); при `S = 0` теряется здоровье (`hp_loss_per_second_at_zero`).
  Единая функция `Unit.satiety_multiplier(data)` даёт `m(S)`, она же используется в работе (`stats()["work_speed"]`)
  и в бою (`stats()["damage"]`). Рост населения — только если на складе лежит `food_days_required` дней еды.
  Ферма (`farm`) производит еду рецептом `grow_food` и требует работника.
- **Навыки RimWorld** (`data/skills.json`): 12 навыков (`shooting, melee, construction, mining, cooking, plants,
  animals, crafting, artistic, medicine, social, intellectual`), `max_level = 10` (в v0.5.0 было 20), у каждого `icon`, `title`,
  `rate_per_level`, `xp_per_level`, `description`. Миграция старых сейвов/юнитов: `gather -> mining`, `build -> construction`
  (`Unit.SKILL_MIGRATION`), значения сохраняются.
- **Правило уровня 0**: у работ в данных есть `"requires": {"skill": ..., "min_level": N}` (ресурсы, здания, рецепты,
  предметы, стройка, добыча); `CommandProcessor` отказывает с причиной вида `skill_too_low: intellectual 0 < 1`.
  Рост с нуля: `TEACH` (учитель ≥ 3, разница ≥ 2, одна колония) и разовые задания `ODD_JOB` (`odd_carry` — social,
  `odd_clean` — construction, до порога из `needs.json`).
- **Производство**: `ProductionSystem`, рецепты из `recipes.json`, `bill.max_stock`, шанс брака и качество от уровня
  навыка, статус простоя здания (`Building.idle_reason`): `no recipe`, `tech required`, `no worker`, `no input`, `stock full`.
  Вход списывается со склада игрока в начале цикла (`WorldState.player_pay`).
- **Экипировка**: 4 слота (`weapon`, `armour`, `tool`, `headwear`); `EQUIP_ITEM` / `UNEQUIP_ITEM`; отказы
  `no item`, `skill_too_low: ...`, `slot_occupied: <slot>`, `in_combat`. Характеристики — одна функция `Unit.stats(data)`
  (база + навыки + предметы + m(S)). При смерти предметы остаются на клетке (`SectorCell.dropped_items`).
- **Исследования и технологии**: `research_center` требует работника с `intellectual`, потребляет `wood` и производит
  `research` (рецепт `research_report`); `tech_tree.json` с `shared: false`; прогресс хранится по `player_id`
  (`WorldState.research`), `START_RESEARCH` проверяет существование технологии, пререквизиты, наличие research и
  отсутствие другой активной технологии (очереди нет). Металлы (`metal`) открываются только владельцу после `metallurgy`.
- **Мультиплеер-заготовки**: команда несёт `player_id, target_id, target_type, params, issued_tick, execute_tick, seq`;
  `CommandQueue` индексирована по тикам; `execute_tick = issued_tick + input_delay` (`config.json`, 2); опоздавшая команда
  отклоняется с `"late_command"`; чужая сущность — `"not_owner"`; `NetworkTransport` / `LocalTransport`; сид каждой
  системы — FNV-1a от сида мира и имени системы (`WorldState.rng_for_system`); `WorldState.state_hash()` раз в
  `hash_interval` тиков; лобби-слоты дают одинаковый стартовый мир (`GameBootstrap.apply_slots`).
- **Порядок систем тика** (в коде `Simulation._init` и в шапке `tests/test_core.gd`):
  `0 commands -> 1 resources -> 2 movement -> 3 needs -> 4 gather -> 5 skills -> 6 combat -> 7 construction ->
  8 production -> 9 research -> 10 colonies -> 11 state_hash по расписанию`.
- **Иконки**: путь = префикс фракции (`factions.json`: люди `""`, орки `"orc_"`, дворфы `"dwarf_"`) + `icon`;
  файлы `dwarf_icon_skill_*.png` / `orc_icon_skill_*.png`; если у фракции файла нет — `IconLibrary` берёт набор людей
  и не падает (`IconLibrary.icon_source` возвращает `own`/`fallback`). У дворфов нет artistic, medicine, social, intellectual.
- **Интерфейс**: НЕ сделано в этой версии — карточка колониста (сытость, навыки с иконками, слоты экипировки) и
  панель исследований остались в плане. Вся логика для них уже есть в ядре (`GameSession.command_start_research`,
  `command_equip_item`, `command_unequip_item`, `WorldState.player_state_hash`), не хватает только отрисовки.
  Состояние по-прежнему только читается UI, команды идут через `CommandProcessor.enqueue()`.
- **Тесты**: 9 новых наборов в `tests/test_stage5.gd` (на момент этапа — 92 проверки), всего на момент этапа было 456.
  Фактическое число в текущем прогоне — 50 наборов, 857 проверок (см. «Тесты» ниже).

## Скриншоты

| Вид колонии (ColonyView) | Карта планеты (GlobalMapScreen) |
|---|---|
| ![Вид колонии](docs/screenshots/colony_view.png) | ![Карта планеты](docs/screenshots/global_map.png) |

Сняты через `xvfb-run` и `get_viewport().get_texture()` (скрипт `tools/screenshot.gd`):

```bash
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 --script res://tools/screenshot.gd
```

## Что сделано (этап 6 — глобальная карта, визуал и виды)

- **Тайлы** (`scripts/ui/visual_assets.gd`): процедурные текстуры 32×32 из палитры `data/visual.json`,
  3 вариации на тип рельефа/биом (`variant_for(seed, x, y, salt)` на FNV-1a), переходы между типами —
  маска краёв `edge_mask(sector, x, y)` (N/E/S/W). Если в `assets/tiles/` есть `<terrain>_<n>.png` /
  `<terrain>.png` / `biome_<biome>.png`, берутся они. TileMap/автотайл не используется.
- **Спрайты**: дерево/руда/ягоды/камни, здания и поселение, колонист (тело, голова, цвет волос, одежда по
  фракции, видимая экипировка, ребёнок меньше, 4 кадра движения), маркер поселения на карте, тени под объектами.
- **Виды без загрузки** (`scripts/ui/view_host.gd`, `ViewHost`): `GameScreen` (колония) и `GlobalMapScreen`
  создаются один раз, переключение только видимостью; модель выделения общая, камера и `sector_id` сохраняются.
  `Enter`/`Esc` — карта ↔ колония, двойной клик по своему сектору — вход в поселение. Скрытый вид не двигает мир.
  При переходе в другой сектор выделение сбрасывается (контрольные группы сохраняются), есть кнопка
  «Колонисты сектора».
- **Карта планеты** (`scripts/ui/global_map_screen.gd`): биомные тайлы, туман на неразведанных секторах,
  граница фракции, маркер и имя поселения, список секторов, масштаб колесом, сдвиг СКМ, подсказка под курсором.
- **Меню ПКМ** строится только из `query_actions(player_id, sector_id)` (`enabled`, `reason`, `cost`,
  `needs_confirm`); UI ничего не решает и отправляет команды через `Command.make_*` → `CommandProcessor.enqueue`.
- **Визуал только читает состояние**: тест «Визуал: чтение состояния и кадр» — `state_hash` до и после
  отрисовки кадров совпадает (карта и колония), переключение видов hash не меняет.
- **Защита при грабеже**: защитник — колонист с боевым навыком (`melee`/`shooting`) выше 0
  (`data/settlement_actions.json → loot.defence_skills`, `CommandProcessor.defenders_in_sector`).
- **Конфиг**: `found.min_distance` → `found.min_sector_hops = 2`, неиспользуемые поля удалены.
- **Календарь и погода в HUD** (`scripts/ui/game_calendar.gd`, `data/calendar.json`): день/неделя/сезон, фаза
  суток, погода; ночное затемнение, тёплый свет поселений ночью, дождь/снег/туман на карте колонии.
- **Тесты**: 456 → 576 на момент этапа 6 (+26 в `tests/test_visual.gd` и наборы этапа 6 в `tests/test_views.gd`).
  Фактическое число в текущем прогоне (pre-release v0.7.0-alpha.4) — **50 наборов, 857 проверок, 0 провалов**.
- **Ограничения**: `send_resources` и `set_alliance` — заглушки (выключены с причиной); захват сектора боем,
  ИИ-фракции, туман войны по клеткам, ENet — следующие этапы.

## Что сделано (этап A — расписание и приоритеты работ, pre-release v0.7.0-alpha.1)

- **Данные**: `data/schedule.json` (блоки `sleep/work/rest/free`, `min_sleep_hours_per_day = 6`, шаблоны будней и
  выходных, `weekend_weekday_index = 6`), `data/work_priorities.json` (10 работ, приоритет 0..4, `requires` по навыку),
  `data/colonists.json` (профили, пол, `age_range`), `data/names.json` (пулы имён).
- **Unit**: поля `name/gender/age/schedule/priorities` и помощники `hour_of_day`, `day_kind_at`, `schedule_block_at`,
  `priority_of`, `sleep_hours`; `to_dict`/`from_dict`; строки `state_hash`/`player_state_hash`.
- **Команды**: `SET_PRIORITY` и `SET_SCHEDULE` (`CommandProcessor._do_set_priority` / `_do_set_schedule`) с проверками
  и отказами `not_owner`, `unknown work type`, `bad_priority`, `unknown day kind`, `bad_hour`, `unknown block`,
  `sleep_below_min`, `skill_too_low: <навык> <есть> < <нужно>`.
- **Профиль колониста**: `WorldState.spawn_colonist` / `_assign_profile` выбирает имя, пол и возраст детерминированно
  от seed мира.
- **Тесты**: `tests/test_schedule.gd` — 6 наборов, 144 проверки (данные 55, колонист 19, `SET_PRIORITY` 24,
  `SET_SCHEDULE` 21, сериализация 16, хеш 9).
- **Важно**: это **только этап A**. Расписание и приоритеты сохраняются, проверяются и входят в хеш состояния,
  но выбор задачи по ним не реализован (этап B) — `NeedsSystem` и `GatherSystem` их не читают, колонисты не спят
  и не работают по графику. Подробности — в CHANGELOG, раздел v0.7.0-alpha.1.

## Тесты (последний прогон, pre-release v0.7.0-alpha.4)

`godot --headless --path . --script res://tests/run_tests.gd` → **50 наборов, 857 проверок, 0 провалов**, код возврата 0.
Разбивка по файлам: `test_core.gd` 135, `test_ui.gd` 254, `test_stage5.gd` 99, `test_views.gd` 87,
`test_visual.gd` 26, `test_schedule.gd` 144, `test_control.gd` 112 (этап 1: управление, время, меню игры,
настройки клавиш; этап 2 UI: панель колониста, отладочный журнал, заглушка «Графики»).

Календарь (`scripts/ui/game_calendar.gd`) автотестами не покрыт — проверен вручную headless-скриптом.

## Что осталось / следующие этапы

- ~~Этап 2 (доделать): стартовая колония и колонисты в `GameBootstrap`~~ — сделано в этапе 5 (колония, склад и колонисты стартуют из слотов лобби).
- ~~Этап 3: бой минимальный~~ — `CombatSystem` есть в тике (урон, броня, `m(S)`, опыт), но тесты покрывают только `stats()["damage"]`, отказ экипировки в бою и приказ `INVADE`; урон в тике тестами не проверен. Дальности/укрытий нет; туман войны не сделан.
- Этап B (следующий): выбор задачи по расписанию и приоритетам, сон и работа по графику. Правка `data/needs.json` (разделы `rest`, `cargo`) лежит в `git stash` и в v0.7.0-alpha.1 не входит.
- Не сделано в UI: карточка колониста, график работы, панель приоритетов, HUD с настройками клиента (масштаб UI), вкладки глобальной карты, миникарта, чат, селектор скорости на глобальной карте, игровое время на HUD вместо тиков, исправление отклика `Esc` и кнопок паузы.
- Не сделано в игре: настроение (`mood`), гексовая карта, сеть ENet (`NetworkTransport` — пустая заглушка), полноценный бой, захват секторов боем, туман войны по клеткам, таверна, найм, `SEND_RESOURCES` и `SET_ALLIANCE` (заглушки, `not_implemented`).
- Камера: `Space` — прыжок к последнему событию (пока оставляем паузой по договорённости).
- Позже: бонусы фракций в экономике (`bonuses_active: true`), настоящее сетевое лобби (этап 7).
- ~~Этап 5: экономика и исследования~~ — сделано (см. «Что сделано (этап 5)»). Не сделано: ENet-транспорт, межпоселенческая логистика, таверна и найм, союзы, захват сектора боем, туман войны, порча еды, очередь исследований, полноценный редактор рецептов.
- Этап 6: ИИ-фракции и цели. Этап 7: кооператив (ENet).
- Заглушки иконок: у дворфов нет `artistic/medicine/social/intellectual` — `IconLibrary` подставляет набор людей.

## Примечание к истории документации

Старые записи CHANGELOG (v0.5.0 и раньше) не переписаны: их значения были верны для своих тегов
(например, `ticks_per_day = 600` и `max_level = 20` на v0.5.0). В этом README противоречия с текущим кодом
исправлены и помечены: порядок систем тика, `combat_system`/`construction_system` (не заглушки), `shared: false`,
`ticks_per_day = 3000`, `max_level = 10`, число тестов (857 проверок, 50 наборов на v0.7.0-alpha.4; на v0.7.0-alpha.3 было 802 проверки, 48 наборов).
