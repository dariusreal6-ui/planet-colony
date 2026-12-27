# Rust-ядро Planet Colony (GDExtension foundation)

Статус: **рабочий вертикальный срез** — Rust-крейт собирается в реальную
GDExtension cdylib, загружается в Godot 4.3 headless, класс `PlanetNative`
доступен через `ClassDB`, RNG/hex/dice совпадают с GDScript-эталоном, игра и
полный набор тестов работают и с Rust, и без него (GDScript fallback).

Игровые системы GDScript **не переписаны** и не изменены: Rust пока вызывается
только из нового моста `RustCore` и тестов. Это заложенный каркас для
последующей миграции, а не замена игры.

## 1. Архитектура

```
                    GDScript-игра (scripts/**, tests/**) — без изменений
                                     │  (новый код/тесты могут звать RustCore)
                                     ▼
                 scripts/core/rust_core.gd  — class_name RustCore
                 статический фасад; выбирает backend при первом вызове
                        │                              │
              backend == "rust"               backend == "gdscript"
                        ▼                              ▼
        ┌────────────────────────────┐    ┌────────────────────────────────┐
        │ PlanetNative (GDExtension) │    │ _gd_* эталон:                  │
        │ rust/planet_core/src/      │    │ DetRng, HexGrid,               │
        │   native.rs                │    │ BuildingFootprint,             │
        │   ├─ rng.rs  (DetRng)      │    │ формула _roll_attack/calc_damage│
        │   ├─ hex.rs  (HexGrid,     │    │ (data/combat.json)             │
        │   │           Footprint)   │    └────────────────────────────────┘
        │   └─ dice.rs (CombatSystem)│
        └────────────────────────────┘
                        ▲
      addons/planet_core/planet_core.gdextension  (entry: gdext_rust_init, 4.3)
      addons/planet_core/bin/planet_core.windows.{debug,release}.x86_64.dll
```

Ключевые свойства:

* **Rust-логика чистая и без Godot.** `rng.rs`, `hex.rs`, `dice.rs` не зависят
  от `godot`; `native.rs` — тонкий слой конвертации типов, `lib.rs` — entry
  point (`#[gdextension] unsafe impl ExtensionLibrary`). Поэтому `cargo test`
  не требует Godot.
* **Fallback обязателен.** Если DLL нет, класс не зарегистрирован или
  `PLANET_CORE_DISABLE_RUST=1`, `RustCore` использует GDScript-эталон; игра,
  smoke и `run_tests.gd` остаются зелёными.
* **Одинаковый контракт.** Публичные методы, типы результатов (включая
  `Dictionary` с ключами `dice_roll`) и семантика граничных случаев совпадают
  у Rust и fallback; это проверяется на фиксированных входах.
* **Godot 4.3 / gdext 0.2.4.** `godot = "=0.2.4"`, фича `api-4-3`, без
  `codegen-full` (минимальный кодоген, сборка быстрее). 0.2.x — линия под
  Godot 4.2/4.3; 0.3+ — под 4.4+.
* **64-битные float через границу.** `Variant::FLOAT` в Godot — f64 даже в
  single-precision сборке; нативный API принимает/возвращает `f64`, поэтому
  формула и `snappedf(..., 0.01)` совпадают с GDScript без f32-дрейфа.

### Загрузка расширения

1. После импорта проекта Godot сам читает `.godot/extension_list.cfg`
   (`res://addons/planet_core/planet_core.gdextension`) и регистрирует
   `PlanetNative`.
2. Если проект запущен без импорта (нет `extension_list.cfg`), но DLL есть,
   `RustCore._get_native()` вызывает
   `GDExtensionManager.load_extension("res://addons/planet_core/planet_core.gdextension")`
   и затем `ClassDB.instantiate("PlanetNative")`. Это проверено smoke-тестом до
   импорта.
3. Если DLL нет или загрузка не удалась — backend `gdscript`, без падения.
   Причина фиксируется в `RustCore.backend_note()`.

## 2. Тулчейн и линковка

В окружении не было ни `cargo`/`rustc`, ни `cl`/`gcc`/`clang`, ни `vswhere`.
Поставлен портативный Rust **1.101.0** с GNU-host:

| Переменная/путь | Значение |
| --- | --- |
| `RUSTUP_HOME` | `C:\Users\Dariu\OneDrive\Documents\deepseek-harness\default-workspace\.tools\rustup` |
| `CARGO_HOME` | `C:\Users\Dariu\OneDrive\Documents\deepseek-harness\default-workspace\.tools\cargo` |
| toolchain | `stable-x86_64-pc-windows-gnu`, rustc 1.101.0 (4fe83d837 2026-12-22), cargo 1.101.0 |
| rustup-init | `<workspace>\.tools\downloads\rustup-init.exe` |

Установка (подробнее в [rust/README.md](../rust/README.md)):

```powershell
$ws = '<workspace>'
$env:RUSTUP_HOME = "$ws\.tools\rustup"; $env:CARGO_HOME = "$ws\.tools\cargo"
curl.exe -sS -L -o "$ws\.tools\downloads\rustup-init.exe" https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-gnu/rustup-init.exe
& "$ws\.tools\downloads\rustup-init.exe" -y --default-host x86_64-pc-windows-gnu `
    --default-toolchain stable-x86_64-pc-windows-gnu --profile minimal --no-modify-path
```

**Линкер.** Toolchain 1.101 `windows-gnu` self-contained: в нём есть
`lib\rustlib\x86_64-pc-windows-gnu\bin\self-contained\x86_64-w64-mingw32-gcc.exe`
и self-contained библиотеки; `rust-lld` тоже в поставке. Внешние MSVC Build
Tools, winlibs MinGW, `vswhere` **не устанавливались и не нужны** — проверено
на hello-world и на gdext cdylib.

**Нюанс `%TEMP%`.** Первый `cargo test` упал при линковке proc-macro:

```
error: linking with `x86_64-w64-mingw32-gcc` failed: exit code: 3
  = note: Cannot create temporary file in C:\Users\Dariu\AppData\Local\Temp\: Permission denied
```

Помогло перенаправление `TMP`/`TEMP` в `rust\target\tmp` (внутри
игнорируемого `target/`). `tools/build_rust.ps1` делает это автоматически;
после этого `cargo test`, debug и release собрались. Для ручной сборки задайте
`TMP`/`TEMP` так же. Это особенность среды, а не крейта.

## 3. Сборка

```powershell
# из корня репозитория: debug + release + cargo test + Godot smoke (native+fallback)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_rust.ps1 -Test -Smoke
```

Флаги: `-Debug`, `-Release` (по умолчанию собираются оба), `-Test` (cargo test),
`-Smoke` (Godot headless, native и fallback), `-NoCopy`. Есть обёртка
`tools\build_rust.cmd`. Для `-Smoke` берётся `GODOT_BIN`, иначе
`%TEMP%\g43copy\Godot_v4.3-stable_win64_console.exe`; копия
`<workspace>/.tools/godot/...console.exe` в этой среде падает с `signal 11`
при старте (не открывает `user://logs`) — это дефект той копии Godot, не
Rust-расширения; smoke с `%TEMP%\g43copy` проходит.

Вручную (из `rust/`):

```powershell
$env:TMP = "$PWD\target\tmp"; $env:TEMP = $env:TMP; New-Item -ItemType Directory -Force -Path $env:TMP | Out-Null
cargo test -p planet_core
cargo build -p planet_core
cargo build -p planet_core --release
```

Артефакты и метаданные:

| Файл | Роль |
| --- | --- |
| `rust/planet_core/src/{lib,native,rng,hex,dice}.rs` | крейт |
| `rust/Cargo.toml`, `rust/Cargo.lock` | workspace и зафиксированные версии |
| `addons/planet_core/planet_core.gdextension` | `entry_symbol = "gdext_rust_init"`, `compatibility_minimum/maximum = "4.3"`, `reloadable = true` |
| `addons/planet_core/bin/planet_core.windows.release.x86_64.dll` | release cdylib; в репозитории только он |
| debug cdylib | собирается локально `tools/build_rust.ps1`; в git не входит, debug-слот `.gdextension` указывает на release |
| `scripts/core/rust_core.gd` | мост `RustCore` + fallback |
| `tests/test_rust_core.gd` | набор в `run_tests.gd` |
| `tests/rust_core_smoke.gd` | самостоятельный smoke (SceneTree, exit 0/1) |
| `tools/build_rust.ps1`, `.cmd` | сборка/копирование/тесты/smoke |
| `.github/workflows/rust.yml` | CI: cargo test/build на ubuntu + windows |

## 4. API

### 4.1 `RustCore` (GDScript-фасад, `scripts/core/rust_core.gd`)

| Метод | Результат | Семантика |
| --- | --- | --- |
| `rust_available()` | `bool` | загружен ли `PlanetNative` |
| `backend()` | `"rust"` / `"gdscript"` | выбранный backend |
| `version()` | `String` | `planet_core 0.1.0 (gdext 0.2.4, Godot API 4.3)` или fallback-строка |
| `health()` | `bool` | self-test golden-векторов (Rust) / проверка эталона |
| `backend_note()` | `String` | почему выбран backend (диагностика) |
| `native_instance()` | `Object` / `null` | экземпляр `PlanetNative` |
| `reset_backend_cache()` | `void` | сброс кэша выбора (тесты) |
| `rng_seed_state(seed)` | `int` | `DetRng.new(seed).get_state()` |
| `rng_next(seed)` | `int` | первое `next_u32()` |
| `rng_sequence(seed, count)` | `Array[int]` | `count` значений `next_u32()` |
| `rng_randf(seed)` | `float` | первое `randf()` |
| `rng_range(seed, from, to)` | `int` | `randi_range(from, to)` |
| `rng_chance(seed, probability)` | `bool` | `chance(probability)` |
| `rng_pick_weighted(seed, weights)` | `int` | `pick_weighted(weights)` |
| `rng_fork_state(seed, salt)` | `int` | состояние `fork(salt)` |
| `hex_distance(a, b)` | `int` | cube distance по axial `Vector2i` |
| `hex_offset_distance(col_a, row_a, col_b, row_b)` | `int` | distance по offset-координатам |
| `hex_neighbors(hex)` | `Array[Vector2i]` | 6 соседей в порядке `HexGrid.DIRECTIONS` |
| `offset_to_axial(col, row)` | `Vector2i` | odd-r offset → axial |
| `axial_to_offset(hex)` | `Vector2i` | axial → odd-r offset |
| `footprint_offsets(size)` | `Array[Vector2i]` | axial-оффсеты формы 1..6 (clamp), центр первым |
| `footprint_cells(center, size)` | `Array[Vector2i]` | клетки footprint в offset-координатах |
| `dice_roll(seed, accuracy=4.0, damage=2.0, evasion=0.0, armor=0.0, resist=0.0)` | `Dictionary` | один бросок атаки; ключи `roll, hit, crit, damage_die, raw, resist, damage, dc, accuracy, armor` |
| `dice_damage(damage, damage_die, crit, armor=0.0, resist=0.0)` | `float` | чистый `calc_damage` |
| `combat_config()` | `Dictionary` | 8 констант боя из Rust/JSON для сверки дрейфа |

Env-переключатели: `PLANET_CORE_DISABLE_RUST=1` — принудительный fallback;
`PLANET_CORE_REQUIRE_RUST=1` — тест падает, если Rust не загрузился.

### 4.2 `PlanetNative` (Rust, `RefCounted`)

Экспортированы: `version()`, `backend() -> "rust"`, `health() -> bool`,
`rng_seed_state`, `rng_next`, `rng_sequence` (`PackedInt64Array`), `rng_randf`,
`rng_range`, `rng_chance`, `rng_pick_weighted` (`PackedFloat64Array`),
`rng_fork_state`, `hex_distance`, `hex_offset_distance`, `hex_neighbors`,
`offset_to_axial`, `axial_to_offset`, `footprint_offsets`, `footprint_cells`,
`dice_roll`, `dice_damage`, `combat_config`.

```gdscript
if RustCore.rust_available():
    var roll: Dictionary = RustCore.dice_roll(42, 4.0, 2.0)  # roll 10, hit, die 5, damage 7
    var cells: Array[Vector2i] = RustCore.footprint_cells(Vector2i(3, 4), 6)
    var n: int = RustCore.rng_next(42)                       # 1369506609

# прямой доступ к нативному классу (после загрузки расширения)
if ClassDB.class_exists("PlanetNative"):
    var native: Object = ClassDB.instantiate("PlanetNative")
    print(native.version(), " ", native.health())
```

## 5. Что портировано и с какой точностью

### RNG (`rng.rs` ← `scripts/core/det_rng.gd`)

`state = (seed ^ 0x9E3779B9) & 0xFFFFFFFF`; `0 → 0x6D2B79F5`;
xorshift32 `(<<13, >>17, <<5)`; `randf = next_u32 / 2^32`; `randi_range`:
`from + next_u32 % (to-from+1)`, при `to <= from` возвращает `from` **не
расходуя** состояние; `chance` с short-circuit для `<=0`/`>=1`;
`pick_weighted` (отрицательные веса = 0; сумма 0 → 0 без расхода);
`fork(salt)` = `next_u32() ^ (salt*2654435761 low32)` → child `new(s)`.

Проверка: golden-последовательности 6 seed (0, 1, 42, 123456789, 20261225,
4294967295) по 8 значений — в Rust unit-тестах; в Godot — сверка на 13 seed
(`-5`, `2147483647`, `4294967295` включены) по state/next/sequence(16)/randf/
range/chance/fork/pick. Для seed 42 golden: `1369506609, 1227121042, ...`.

### Hex (`hex.rs` ← `hex_grid.gd`, `building_footprint.gd`)

`offset_to_axial`: `(col - (row - (row & 1)) / 2, row)`; обратное — `(q + (r -
(r & 1)) / 2, r)`; `distance = (|dq| + |dq+dr| + |dr|) / 2`; соседи в
фиксированном порядке `[(1,0),(1,-1),(0,-1),(-1,0),(-1,1),(0,1)]`;
`footprint_offsets(size)` — формы 1..6 как в `SHAPES`, `clampi(size, 1, 6)`;
`footprint_cells(center, size)` — центр offset→axial, + offsets, обратно.

Проверка: 100 точек (все пары) на distance/симметрию/offset_distance/соседей;
14×14 offset-roundtrip; 100 центров × размеры 0..8 на offsets/cells; golden
клетки `(3,4)` для size 1..6 и `(-2,1)` size 4; clamp `0/99`.

Не портировано: `placement_reason`/`is_valid`/`move_reason`/`upgrade_reason`,
`in_island`, работа с `Sector`/`WorldState` — только чистая геометрия.

### Dice (`dice.rs` ← `combat_system.gd`, `data/combat.json`)

Последовательность `_roll_attack` с `DetRng`:
1. `roll = rng.randi_range(1, dice_sides)` (20);
2. `roll == crit_face (20)` → hit+crit; иначе `roll != miss_face (1)` и
   `roll + accuracy >= hit_dc (10) + evasion` → hit;
3. только при попадании `d6 = rng.randi_range(1, damage_dice)` (6);
4. `raw = max((damage + d6) * (crit ? crit_multiplier (2) : 1), 0)`;
5. `resist = clamp(resist, 0, 0.99)`; `after = raw * (1 - resist)`;
   `armor_total = max(armor,0) * armor_absorb (1)`; `final = max(after - armor_total,
   min_damage (1))`; `damage = snappedf(final, 0.01)`;
6. `raw <= 0` → `damage = 0` (не min_damage).

Проверка: golden-броски (seed 42 → roll 10, hit, d6 5, raw/damage 7; seed 7 →
miss; seed 0 → roll 14, d6 1, damage 3 и т.д.); 21 seed × 7 наборов статов
(accuracy/damage/evasion/armor/resist) — все 10 полей против GDScript-эталона;
покрыты крит (натуральная 20), промах (1), обычное попадание; `dice_damage`
на сетке 8×6×2×4×5 значений против `calc_damage`; golden
`calc_damage(2, die 4, crit, armor 1, resist 0.25) == 8.0`; `resist=5.0`
клампится к 0.99; отрицательная броня = 0; `raw<=0` → 0.

Константы боя скомпилированы из `data/combat.json` v1.1.0:
`dice_sides=20, miss_face=1, crit_face=20, crit_multiplier=2, damage_dice=6,
hit_dc=10, armor_absorb=1, min_damage=1`. `combat_config()` возвращает их, а
тест сверяет с живым JSON — при изменении данных тест упадёт до обновления
`CombatConfig::default()` в `dice.rs`.

Не портировано: дуэли/ротации/резерв, `Unit.stats()` и словарь сопротивлений,
xp, `round_ticks`; `base_damage`/`accuracy_base` не подставляются — вызывающий
передаёт `accuracy`, `damage`, `evasion`, `armor`, `resist`.

## 6. Тесты и проверки

Команды — в [rust/README.md](../rust/README.md) (раздел «Тесты»).

| Проверка | Результат |
| --- | --- |
| `cargo test -p planet_core` | **14 passed, 0 failed** |
| `godot --headless --script res://tests/rust_core_smoke.gd` | **exit 0**, `RUST_SMOKE_OK backend=rust` (34 проверки) |
| то же с `PLANET_CORE_DISABLE_RUST=1` | **exit 0**, `RUST_SMOKE_OK backend=gdscript` (29 проверок) |
| `test_rust_core.gd` (натив) | **OK: 373 passed, 0 failed** |
| `test_rust_core.gd` с `PLANET_CORE_DISABLE_RUST=1` | **OK: 362 passed, 0 failed** |
| полный `tests/run_tests.gd` (с `PLANET_CORE_REQUIRE_RUST=1`) | **exit 0: 193 набора, 5129 проверок, 0 провалов**; `RustCore: 374/0` |
| release DLL (изолированная копия проекта) | smoke **34/0, exit 0**; `test_rust_core` **373/0, exit 0** |
| DLL физически отсутствует (изолированная копия, `.gdextension` в `extension_list.cfg`) | `backend=gdscript`, note `native library not built`; `test_rust_core` **362/0, exit 0** |

Было до добавления набора: 192 набора / 4755 проверок. Добавлен один набор
`RustCore` (+374 проверки в полном прогоне: 373 обычные + проверка
`PLANET_CORE_REQUIRE_RUST`). Полный прогон 193/5129 — зелёный, exit 0;
`RustCore` в нём шёл через нативный backend (`backend=rust note=native class
already registered`).

Изолированные проверки выполнялись в отдельной копии мини-проекта
(`.tools/ext_check`, вне репозитория), чтобы не трогать основные DLL:
* **DLL отсутствует:** `addons/planet_core/bin/` пуст, но `.gdextension` есть в
  `extension_list.cfg`. Godot при старте печатает `ERROR: Failed loading
  resource: ...planet_core.gdextension` / `Error loading extension` и
  продолжает работу; `RustCore` видит `native library not built`, backend
  `gdscript`, набор 362/0, exit 0. Это и есть «игра работает без DLL»
  (движок логирует ошибку загрузки расширения, но не падает).
* **release DLL:** `planet_core.windows.release.x86_64.dll`
  (sha256 `B7136A5E...DCB96FE`) положена в изолированный проект под именем
  debug-библиотеки; smoke 34/0 и полный RustCore-набор 373/0, exit 0,
  `backend=rust`. Значит release-cdylib валиден и функционально равен debug.
* **Ручная загрузка без импорта:** первый smoke после сборки запускался, когда
  `.godot/extension_list.cfg` ещё не существовал; `RustCore` сам вызвал
  `GDExtensionManager.load_extension(...)`, после чего `PlanetNative` стал
  доступен — smoke 34/0, exit 0.

`tests/rust_core_smoke.gd` — вертикальный срез: `ClassDB.class_exists("PlanetNative")`,
`ClassDB.instantiate("PlanetNative")`, прямой вызов `health/rng_next/
hex_distance/dice_roll`, вызовы через мост, fallback `_gd_*`. Оба режима
возвращают exit 0; Godot не печатает `SCRIPT ERROR`/`Parse Error`.

`tests/test_rust_core.gd` (`class_name TestRustCore`, регистрируется в
`tests/run_tests.gd`) — основной набор паритета:
* RNG: 13 seed × (state/next/sequence/randf/range/chance/fork/pick) + golden;
* hex: расстояния/соседи/roundtrip/footprint — точечно и по сеткам;
* dice: броски против эталона `_roll_attack` (с конфигом из JSON) и сетка
  `calc_damage`; golden-значения; проверка `combat_config() == JSON`;
* backend: `rust_available/backend/version/health`, `ClassDB.class_exists/instantiate`,
  прямые вызовы `PlanetNative` (при активном Rust);
* fallback: `_gd_*`-функции проверяются **всегда**, даже при активном Rust;
  отдельный прогон с `PLANET_CORE_DISABLE_RUST=1` проверяет маршрутизацию
  публичного API в fallback.

## 7. CI

`.github/workflows/rust.yml` (новый; существующие workflow не тронуты):
`cargo test --workspace`, debug и release сборка на `ubuntu-latest` и
`windows-latest`, выгрузка Windows DLL артефактом. Godot на раннере не
установлен, поэтому Godot smoke в CI не входит — он выполняется локально
(команды выше) и при необходимости добавляется отдельным job'ом.

## 8. Ограничения и известные нюансы

* **Только Windows x86_64.** В `.gdextension` только `windows.debug/release.x86_64`.
  Для Linux/macOS нужны сборка и добавление ключей `linux.*`/`macos.*`.
* **Только Godot 4.3** (gdext 0.2.4). 0.3/0.4 — другая линия API; обновление
  потребует смены версии `godot` и, возможно, `#[class]`-атрибутов.
* **Не подключено к игровым системам.** `RustCore` — новый фасад; существующие
  `DetRng`, `HexGrid`, `BuildingFootprint`, `CombatSystem` не изменялись.
  Миграция вызовов — следующий шаг.
* **RNG без состояния.** API принимает seed и возвращает первые значения;
  для длинных потоков нужен stateful `PlanetRng` (или передача состояния).
* **Константы боя зашиты.** `data/combat.json` не читается Rust во время
  работы; синхронизация — через `CombatConfig::default()` и тест.
* **Не все типы статов.** `dice_roll` принимает скаляры, а не `Unit.stats()`;
  типы урона/сопротивления сведены к одному `resist`.
* **Экспорт игры не менялся.** `export_presets.cfg` не включает/не исключает
  `addons/planet_core`; для релизной сборки нужно добавить расширение и
  release-DLL, а также проверить экспорт. Сейчас проверено в headless-запуске
  из исходников.
* **`.godot/` не версионируется**: `extension_list.cfg` и кэш классов
  создаются импортом; мост умеет загрузить расширение и без него.
* **Бинарники.** В `addons/planet_core/bin/` в git лежит только release DLL
  (5,2 МБ); debug DLL (35+ МБ) в `.gitignore` и собирается локально. При
  отсутствии DLL мост автоматически уходит в GDScript-fallback.
  Сборка воспроизводима `tools/build_rust.ps1`.
* **CI не запускает Godot.** Покрытие — компиляция/unit-тесты; Godot smoke
  проверен локально на Windows.
* **`health()`** — быстрый golden self-test, не полноценная диагностика.

## 9. Следующий шаг

1. **Stateful RNG в Rust** (`PlanetRng` с `next_u32/randf/randi_range/chance/
   fork/get_state/set_state`) и переключение `DetRng`-вызовов на него по
   модулям; сверять `state_hash` и реплеи.
2. **Боевые броски:** перевести `CombatSystem._roll_attack`/`calc_raw`/
   `calc_damage` на `RustCore.dice_roll`/`dice_damage` (за флагом), синхронно
   передавать конфиг/статы; существующие тесты `TestCombatPairs` — критерий.
3. **Геометрия:** заменить чистые `HexGrid.distance/neighbors/offset_*` и
   `BuildingFootprint.offsets/cells` на `RustCore`; затем решать, портировать
   ли валидацию размещения (ей нужны `Sector`/`WorldState`).
4. **Батчевые API** (`footprint_cells` уже батч; для RNG — `rng_sequence`) и
   бенчмарки (criterion) против GDScript, чтобы измерить выгоду и накладные
   расходы вызовов GDExtension.
5. **Расширение области:** `value_noise`/worldgen → save/state_hash → системы;
   на каждом шаге сохранять fallback и parity-тесты.
6. **CI/релизы:** Godot 4.3 headless job (Linux/Windows), сборки под Linux/macOS,
   включение расширения в export presets.
