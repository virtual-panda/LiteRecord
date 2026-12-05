@echo off
rem Double-click launcher for package-channel.ps1
rem Kept ASCII-only on purpose: the .bat encoding can then never garble.
chcp 65001 >nul
cd /d "%~dp0.."
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0package-channel.ps1"
echo.
pause
