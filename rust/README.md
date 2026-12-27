# Planet Colony: Rust core (`planet_core`)

Нативный детерминированный каркас ядра Planet Colony для Godot 4.3 через
GDExtension (`godot`/gdext **0.2.4**, API **4.3**). Это фундамент миграции:
крейт, собранная cdylib, класс `PlanetNative`, GDScript-мост `RustCore` и
тесты паритета с GDScript-эталоном. Игровая логика GDScript пока не переведена
на Rust — игра работает и без нативной библиотеки (fallback).

Полная документация: [docs/RUST_CORE.md](../docs/RUST_CORE.md).

## Состав

```
rust/
├── Cargo.toml                  # workspace
├── Cargo.lock                  # зафиксированные версии зависимостей
└── planet_core/
    ├── Cargo.toml              # godot = "=0.2.4", features = ["api-4-3"]
    └── src/
        ├── lib.rs              # модули, entry point GDExtension, self_test()
        ├── rng.rs              # DetRng (xorshift32) — порт scripts/core/det_rng.gd
        ├── hex.rs              # HexGrid + BuildingFootprint (axial/offset/footprint 1..6)
        ├── dice.rs             # d20 hit/crit/miss + d6 + calc_damage (CombatSystem)
        └── native.rs           # #[derive(GodotClass)] PlanetNative -> Godot
```

Собираемые артефакты кладутся в `addons/planet_core/bin/`:

| Файл | Назначение |
| --- | --- |
| `planet_core.windows.debug.x86_64.dll` | debug cdylib |
| `planet_core.windows.release.x86_64.dll` | release cdylib |

Метаданные расширения: `addons/planet_core/planet_core.gdextension`
(`entry_symbol = "gdext_rust_init"`, `compatibility_minimum/maximum = "4.3"`).
GDScript-мост: `scripts/core/rust_core.gd` (`class_name RustCore`).

## Тулчейн (как установлено в этой рабочей копии)

Системного Rust, MSVC, MinGW и `vswhere` в окружении не было. Установлен
**портативный** тулчейн (не system-wide, не в репозиторий; `.tools/` лежит вне
`planet-colony`):

| Что | Где / версия |
| --- | --- |
| `RUSTUP_HOME` | `<workspace>/.tools/rustup` |
| `CARGO_HOME` | `<workspace>/.tools/cargo` |
| `rustc` / `cargo` | **1.101.0** (2026-12-22 / 2026-12-16), host `x86_64-pc-windows-gnu` |
| `rustup-init.exe` | `<workspace>/.tools/downloads/rustup-init.exe` |
| линкер | встроенный в toolchain `lib/rustlib/x86_64-pc-windows-gnu/bin/self-contained/x86_64-w64-mingw32-gcc.exe` + self-contained MinGW libs; внешний MinGW/MSVC **не нужен** |

Команды установки (PowerShell; `<workspace>` =
`C:\Users\Dariu\OneDrive\Documents\deepseek-harness\default-workspace`):

```powershell
$ws = '<workspace>'
$env:RUSTUP_HOME = "$ws\.tools\rustup"
$env:CARGO_HOME  = "$ws\.tools\cargo"
New-Item -ItemType Directory -Force -Path "$ws\.tools\downloads","$ws\.tools\rustup","$ws\.tools\cargo" | Out-Null
curl.exe -sS -L -o "$ws\.tools\downloads\rustup-init.exe" https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-gnu/rustup-init.exe
& "$ws\.tools\downloads\rustup-init.exe" -y --default-host x86_64-pc-windows-gnu `
    --default-toolchain stable-x86_64-pc-windows-gnu --profile minimal --no-modify-path
```

Важно: без `--default-host x86_64-pc-windows-gnu` rustup выбирал MSVC-host и
падал на сети/предпосылках; с явным host установка прошла. Для сборки вручную
добавьте в `PATH` `$env:CARGO_HOME\bin`.

### Линковка и `%TEMP%`

Toolchain 1.101 для `windows-gnu` self-contained: `rust-lld` и встроенный
MinGW-линкер, отдельные winlibs/MSVC не потребовались. Hello-world и gdext
cdylib собрались без внешнего компилятора C.

Однако первый `cargo test` упал на сборке proc-macro крейтов:

```
error: linking with `x86_64-w64-mingw32-gcc` failed: exit code: 3
  = note: Cannot create temporary file in C:\Users\Dariu\AppData\Local\Temp\: Permission denied
```

Обход: направить `TMP`/`TEMP` в `rust/target/tmp` (внутри игнорируемого
`target/`). `tools/build_rust.ps1` делает это автоматически. При ручной сборке:

```powershell
$env:TMP  = '<repo>\rust\target\tmp'
$env:TEMP = $env:TMP
New-Item -ItemType Directory -Force -Path $env:TMP | Out-Null
```

## Сборка

Из корня репозитория (PowerShell 5.1+):

```powershell
# debug + release + cargo test + Godot smoke (native и fallback)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_rust.ps1 -Test -Smoke

# только release
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_rust.ps1 -Release

# то же через cmd-обёртку
tools\build_rust.cmd -Test -Smoke
```

Скрипт сам находит портативный тулчейн (`<workspace>/.tools/cargo|rustup`) или
`cargo` из `PATH`, собирает `-p planet_core`, копирует DLL в
`addons/planet_core/bin/` и печатает SHA-256. Флаги: `-Debug`, `-Release`,
`-Test`, `-Smoke`, `-NoCopy`. Для `-Smoke` Godot 4.3 console exe ищется в
`GODOT_BIN`, затем `%TEMP%\g43copy\`, затем `<workspace>/.tools/godot/`.
Используйте `%TEMP%\g43copy\Godot_v4.3-stable_win64_console.exe`: копия в
`.tools/godot` в этой среде падает с `signal 11` при старте (не открывает
`user://logs`), это не связано с Rust-расширением.

Вручную:

```powershell
$repo = (Get-Location).Path
$ws = Split-Path -Parent $repo
$env:RUSTUP_HOME = "$ws\.tools\rustup"; $env:CARGO_HOME = "$ws\.tools\cargo"
$env:PATH = "$env:CARGO_HOME\bin;$env:PATH"
$env:TMP = "$repo\rust\target\tmp"; $env:TEMP = $env:TMP; New-Item -ItemType Directory -Force -Path $env:TMP | Out-Null
Set-Location "$repo\rust"
cargo test -p planet_core
cargo build -p planet_core
cargo build -p planet_core --release
Copy-Item target\debug\planet_core.dll   ..\addons\planet_core\bin\planet_core.windows.debug.x86_64.dll -Force
Copy-Item target\release\planet_core.dll ..\addons\planet_core\bin\planet_core.windows.release.x86_64.dll -Force
```

## Тесты

```powershell
# 1) Pure Rust (без Godot): 14 unit-тестов
cd rust; cargo test -p planet_core

# 2) Godot smoke: нативный backend (exit 0 обязателен; требует собранную DLL)
$godot = "$env:TEMP\g43copy\Godot_v4.3-stable_win64_console.exe"
& $godot --headless --path . --script res://tests/rust_core_smoke.gd

# 3) Godot smoke fallback: тот же скрипт без Rust (exit 0)
$env:PLANET_CORE_DISABLE_RUST = '1'
& $godot --headless --path . --script res://tests/rust_core_smoke.gd
Remove-Item Env:PLANET_CORE_DISABLE_RUST

# 4) Полный набор (Rust-набор добавлен в tests/run_tests.gd)
& $godot --headless --path . --script res://tests/run_tests.gd

# 5) Полный набор в режиме fallback (без Rust)
$env:PLANET_CORE_DISABLE_RUST = '1'
& $godot --headless --path . --script res://tests/run_tests.gd
```

`PLANET_CORE_REQUIRE_RUST=1` заставляет `tests/test_rust_core.gd` упасть, если
нативный backend не загрузился. `PLANET_CORE_DISABLE_RUST=1` принудительно
включает GDScript-эталон.

## Что портировано

* **RNG** — `DetRng`: xorshift32, seed-xor `0x9E3779B9`, zero-fallback
  `0x6D2B79F5`, `randf`, `randi_range`, `chance`, `pick_weighted`, `fork`.
  Побитовое совпадение с GDScript (golden-векторы + сверка на 13 seed).
* **Hex** — odd-r offset↔axial, cube distance, 6 соседей в порядке
  `HexGrid.DIRECTIONS`, формы footprint 1..6, clamp 1..6, клетки footprint.
  Валидация размещения/занятости (`BuildingFootprint.placement_reason` и т.п.)
  **не** портирована — только геометрия.
* **Dice** — `calc_raw`, `calc_damage`, бросок d20 hit/crit/miss + d6 по
  формуле `CombatSystem._roll_attack`. Константы — из `data/combat.json`
  v1.1.0 (скомпилированы в `dice.rs`; `combat_config()` и тест ловят дрейф).

Не портированы: состояние боя/дуэли, раунды/ротации, статы юнитов, урон по
типам/сопротивлениям как словарь, worldgen, save/state_hash, системы, UI.

## API `RustCore`

`scripts/core/rust_core.gd` (`class_name RustCore`) — статический фасад.
При активном Rust вызывает `PlanetNative`, иначе — `_gd_*`-эталон на
`DetRng`/`HexGrid`/`BuildingFootprint`/формуле боя. Возвращаемые типы
одинаковые.

```
rust_available() -> bool            backend() -> "rust"|"gdscript"
version() -> String                 health() -> bool
backend_note() -> String            native_instance() -> Object|null

rng_seed_state(seed) -> int         rng_next(seed) -> int
rng_sequence(seed, count) -> Array[int]
rng_randf(seed) -> float            rng_range(seed, from, to) -> int
rng_chance(seed, probability) -> bool
rng_pick_weighted(seed, weights: Array) -> int
rng_fork_state(seed, salt) -> int

hex_distance(a: Vector2i, b: Vector2i) -> int
hex_offset_distance(col_a, row_a, col_b, row_b) -> int
hex_neighbors(hex: Vector2i) -> Array[Vector2i]
offset_to_axial(col, row) -> Vector2i    axial_to_offset(hex) -> Vector2i
footprint_offsets(size) -> Array[Vector2i]
footprint_cells(center: Vector2i, size) -> Array[Vector2i]

dice_roll(seed, accuracy=4.0, damage=2.0, evasion=0.0, armor=0.0, resist=0.0) -> Dictionary
dice_damage(damage, damage_die, crit, armor=0.0, resist=0.0) -> float
combat_config() -> Dictionary
```

Нативный класс `PlanetNative` (`RefCounted`) экспортирует те же операции
(`version`, `backend`, `health`, `rng_*`, `hex_*`, `offset_to_axial`,
`axial_to_offset`, `footprint_*`, `dice_*`, `combat_config`) и доступен через
`ClassDB.instantiate("PlanetNative")`.

## Ограничения

* Только Windows x86_64: в `.gdextension` прописаны только `windows.*`
  библиотеки; Linux/macOS нужно собирать и добавлять отдельно.
* Цель — Godot 4.3 (`compatibility_minimum/maximum = "4.3"`), gdext 0.2.4.
  Для 4.4+ нужен переход на gdext 0.3/0.4 и другой `api-*`.
* Rust-ядро пока не подключено к игровым системам — это foundation +
  вертикальный срез; GDScript-игра не изменена (кроме регистрации теста).
* RNG API stateless (seed → результат); для долгих циклов нужен stateful-класс
  или передача состояния.
* Константы боя зашиты в Rust; при изменении `data/combat.json` обновите
  `CombatConfig::default()` и тест.
* CI (`.github/workflows/rust.yml`) гоняет `cargo test`/сборку на
  ubuntu/windows, но **не** запускает Godot smoke (нет Godot на раннере).
