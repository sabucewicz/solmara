@echo off
setlocal
cd /d "%~dp0"
set "GODOT=%~dp0.tools\godot\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
    echo [ERROR] Nie znaleziono Godot 4.8 pod sciezka: %GODOT%
    pause
    exit /b 1
)
echo Uruchamianie Solmara (Godot 4.8 Forward+, 1920x1080)...
"%GODOT%" --path "." --fullscreen --resolution 1920x1080 %*
if errorlevel 1 (
    echo.
    echo [ERROR] Gra zakonczyla sie bledem (kod %errorlevel%).
    pause
)
