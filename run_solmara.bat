@echo off
setlocal
cd /d "%~dp0"
set "GODOT=%~dp0.tools\godot\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
    echo [ERROR] Nie znaleziono Godot 4.8 pod sciezka: %GODOT%
    pause
    exit /b 1
)
"%GODOT%" --path "%~dp0" --fullscreen --resolution 1920x1080 %*
