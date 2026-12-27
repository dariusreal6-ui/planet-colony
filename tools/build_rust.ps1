#requires -Version 5.1
<#
.SYNOPSIS
  Собирает Rust-ядро Planet Colony (GDExtension cdylib) и кладёт DLL в addons/planet_core/bin.

.DESCRIPTION
  По умолчанию собирает debug и release. Тулчейн ищется в PATH, а если его нет —
  используется портативный из <workspace>/.tools/{cargo,rustup} (см. docs/RUST_CORE.md).

  Временные файлы линкера в этой среде не создаются в %TEMP% ("Cannot create
  temporary file ... Permission denied"), поэтому TMP/TEMP перенаправляются в
  rust/target/tmp (внутри игнорируемого target/).

.PARAMETER Debug
  Собрать только debug-библиотеку.
.PARAMETER Release
  Собрать только release-библиотеку.
.PARAMETER Test
  Дополнительно выполнить `cargo test` (pure Rust unit tests).
.PARAMETER Smoke
  Дополнительно выполнить Godot headless smoke: нативный backend и fallback.
.PARAMETER NoCopy
  Не копировать DLL в addons/planet_core/bin.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_rust.ps1 -Test -Smoke
  powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_rust.ps1 -Release
#>
# NOTE: no [CmdletBinding()] here: it would add the common -Debug switch and
# collide with our own -Debug switch. Plain param() is intentional.
param(
    [switch]$Debug,
    [switch]$Release,
    [switch]$Test,
    [switch]$Smoke,
    [switch]$NoCopy
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$wsRoot = Split-Path -Parent $repoRoot
$rustDir = Join-Path $repoRoot 'rust'
$manifest = Join-Path $rustDir 'Cargo.toml'
$binDir = Join-Path $repoRoot 'addons\planet_core\bin'
$originalTemp = $env:TEMP

function Write-Step([string]$text) {
    Write-Host ""
    Write-Host "==> $text" -ForegroundColor Cyan
}

function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Command failed (exit $LASTEXITCODE): $Exe $($Arguments -join ' ')"
    }
}

# --- Toolchain: PATH or portable workspace .tools ---------------------------------
if (-not $env:CARGO_HOME -and (Test-Path (Join-Path $wsRoot '.tools\cargo'))) {
    $env:CARGO_HOME = Join-Path $wsRoot '.tools\cargo'
}
if (-not $env:RUSTUP_HOME -and (Test-Path (Join-Path $wsRoot '.tools\rustup'))) {
    $env:RUSTUP_HOME = Join-Path $wsRoot '.tools\rustup'
}
if ($env:CARGO_HOME) {
    $cargoBin = Join-Path $env:CARGO_HOME 'bin'
    if (Test-Path (Join-Path $cargoBin 'cargo.exe')) {
        $env:PATH = "$cargoBin;$env:PATH"
    }
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw "cargo не найден. Установите Rust или портативный тулчейн: см. docs/RUST_CORE.md."
}
if (-not (Get-Command rustc -ErrorAction SilentlyContinue)) {
    throw "rustc не найден рядом с cargo. Проверьте RUSTUP_HOME/CARGO_HOME."
}

# --- Temp dir for linker (works around %TEMP% permission denial) -------------------
$buildTmp = Join-Path $rustDir 'target\tmp'
New-Item -ItemType Directory -Force -Path $buildTmp | Out-Null
$env:TMP = $buildTmp
$env:TEMP = $buildTmp

Write-Step "Toolchain"
Write-Host ("cargo: " + ((& cargo --version) -join ' '))
Write-Host ("rustc: " + ((& rustc --version) -join ' '))
Write-Host ("CARGO_HOME=$env:CARGO_HOME  RUSTUP_HOME=$env:RUSTUP_HOME")

$buildDebug = $Debug -or (-not $Release)
$buildRelease = $Release -or (-not $Debug)
if ($Debug -and $Release) {
    $buildDebug = $true
    $buildRelease = $true
}

Push-Location $rustDir
try {
    if ($Test) {
        Write-Step "cargo test (pure Rust unit tests)"
        Invoke-Checked 'cargo' @('test', '--manifest-path', $manifest, '-p', 'planet_core')
    }
    if ($buildDebug) {
        Write-Step "cargo build (debug)"
        Invoke-Checked 'cargo' @('build', '--manifest-path', $manifest, '-p', 'planet_core')
    }
    if ($buildRelease) {
        Write-Step "cargo build (release)"
        Invoke-Checked 'cargo' @('build', '--manifest-path', $manifest, '-p', 'planet_core', '--release')
    }
} finally {
    Pop-Location
}

if (-not $NoCopy) {
    Write-Step "Copy GDExtension libraries -> addons/planet_core/bin"
    New-Item -ItemType Directory -Force -Path $binDir | Out-Null
    $copies = @(
        @{ Src = (Join-Path $rustDir 'target\debug\planet_core.dll'); Dst = (Join-Path $binDir 'planet_core.windows.debug.x86_64.dll') },
        @{ Src = (Join-Path $rustDir 'target\release\planet_core.dll'); Dst = (Join-Path $binDir 'planet_core.windows.release.x86_64.dll') }
    )
    foreach ($c in $copies) {
        if (Test-Path $c.Src) {
            Copy-Item -Path $c.Src -Destination $c.Dst -Force
            $hash = (Get-FileHash -Path $c.Dst -Algorithm SHA256).Hash
            $item = Get-Item $c.Dst
            Write-Host ("{0} ({1:N0} bytes, sha256 {2})" -f $item.Name, $item.Length, $hash)
        } else {
            Write-Host ("not built, skipped: " + $c.Src) -ForegroundColor Yellow
        }
    }
}

if ($Smoke) {
    Write-Step "Godot headless smoke (native + fallback)"
    $godot = $null
    if ($env:GODOT_BIN -and (Test-Path $env:GODOT_BIN)) {
        $godot = $env:GODOT_BIN
    } else {
        # ВАЖНО: сначала рабочий %TEMP%\g43copy (проверен). Копия в
        # <workspace>/.tools/godot в этой среде падает с signal 11 при старте
        # (не может открыть user://logs), поэтому она — только запасной вариант.
        $candidates = @(
            (Join-Path $originalTemp 'g43copy\Godot_v4.3-stable_win64_console.exe'),
            (Join-Path $wsRoot '.tools\godot\Godot_v4.3-stable_win64_console.exe')
        )
        foreach ($cand in $candidates) {
            if (Test-Path $cand) { $godot = $cand; break }
        }
    }
    if (-not $godot) {
        throw "Godot 4.3 console exe не найден. Задайте GODOT_BIN=<path>."
    }
    Write-Host "godot: $godot"
    $savedDisable = $env:PLANET_CORE_DISABLE_RUST
    $savedRequire = $env:PLANET_CORE_REQUIRE_RUST
    try {
        Remove-Item Env:PLANET_CORE_DISABLE_RUST -ErrorAction SilentlyContinue
        $env:PLANET_CORE_REQUIRE_RUST = '1'
        & $godot --headless --path $repoRoot --script 'res://tests/rust_core_smoke.gd'
        $nativeExit = $LASTEXITCODE

        $env:PLANET_CORE_DISABLE_RUST = '1'
        Remove-Item Env:PLANET_CORE_REQUIRE_RUST -ErrorAction SilentlyContinue
        & $godot --headless --path $repoRoot --script 'res://tests/rust_core_smoke.gd'
        $fallbackExit = $LASTEXITCODE
    } finally {
        if ($null -eq $savedDisable) { Remove-Item Env:PLANET_CORE_DISABLE_RUST -ErrorAction SilentlyContinue } else { $env:PLANET_CORE_DISABLE_RUST = $savedDisable }
        if ($null -eq $savedRequire) { Remove-Item Env:PLANET_CORE_REQUIRE_RUST -ErrorAction SilentlyContinue } else { $env:PLANET_CORE_REQUIRE_RUST = $savedRequire }
    }
    if ($nativeExit -ne 0 -or $fallbackExit -ne 0) {
        throw "Godot smoke failed: native exit=$nativeExit, fallback exit=$fallbackExit"
    }
    Write-Host "Smoke OK: native exit=0, fallback exit=0" -ForegroundColor Green
}

Write-Host ""
Write-Host "build_rust: OK" -ForegroundColor Green
