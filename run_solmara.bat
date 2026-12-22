@echo off
setlocal
cd /d "%~dp0"
set "GODOT_DIR=%~dp0.tools\godot"
set "GODOT=%GODOT_DIR%\Godot_v4.8-stable_win64.exe"
set "GODOT_URL=https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_win64.exe.zip"

if not exist "%GODOT%" (
    echo [INFO] Nie znaleziono lokalnego Godot 4.8 w .tools\godot\
    echo [INFO] Pobieram oficjalna przenosna wersje Godot 4.8-stable ~70 MB...
    if not exist "%GODOT_DIR%" mkdir "%GODOT_DIR%"
    curl.exe -L --fail -o "%GODOT_DIR%\godot.zip" "%GODOT_URL%"
    if errorlevel 1 (
        echo [ERROR] Nie udalo sie pobrac Godot 4.8. Sprawdz polaczenie z internetem.
        pause
        exit /b 1
    )
    powershell -NoProfile -Command "Expand-Archive -Path '%GODOT_DIR%\godot.zip' -DestinationPath '%GODOT_DIR%' -Force; Remove-Item '%GODOT_DIR%\godot.zip' -Force"
    if not exist "%GODOT%" (
        echo [ERROR] Rozpakowanie Godot 4.8 nie powiodlo sie.
        pause
        exit /b 1
    )
)

echo Uruchamianie Solmara - Godot 4.8 Forward+ 1920x1080...
"%GODOT%" --path "." --fullscreen --resolution 1920x1080 %*
if errorlevel 1 (
    echo.
    echo [ERROR] Gra zakonczyla sie bledem, kod: %errorlevel%
    pause
)
