@echo off
rem Wrapper for tools/build_rust.ps1 (see docs/RUST_CORE.md).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_rust.ps1" %*
exit /b %ERRORLEVEL%
