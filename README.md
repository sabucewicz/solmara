# Solmara

Oryginalna, prywatna gra 3D z otwartym światem w klimacie tropikalnego neo-noir (Godot 4.8 Forward+ / Vulkan 1.4).

## Uruchomienie

### Szybki start (Windows — zalecane)
Uruchom dwuklikiem lub z terminala:
```bat
run_solmara.bat
```
Skrypt uruchamia przenośny silnik Godot 4.8-stable z katalogu `.tools/godot/` w rozdzielczości **1920x1080**.

### Ręcznie z PowerShell (z dowolnego katalogu)
```powershell
cd C:\Users\stana\Projects\gta_preview
.\.tools\godot\Godot_v4.8-stable_win64.exe --path "." --fullscreen --resolution 1920x1080
```

### Sterowanie w scenie Etapu 2 (Ulica Wzorcowa — *Avenida del Sol*)
- **WASD** + **Mysz** (PPM / kliknięcie w okno przełącza kamerę) — swobodne zwiedzanie ulicy, **Shift** — przyspieszenie, **E / Q** — góra / dół
- **1 / 2 / 3** — ustawienia grafiki: **Niskie / Wysokie / Ultra**
- **F1** — Zachód słońca (Golden Hour)
- **F2** — Noc neonowa
- **F3** — Przełącz deszcz i mokry asfalt
- **F4** — Włącz / zatrzymaj płynny cykl dnia i nocy
- **F5** — Przełącz GI: SDFGI ↔ VoxelGI (do porównania jakości i wydajności)
- **Tab** — Przełącz predefiniowane punkty widzenia kamery (Bulwar / Plaża / Neony / Zaułek)
- **H** — Ukryj / pokaż HUD z telemetrią FPS i VRAM
- **F12** — Zapisz zrzut ekranu
- **ESC** — Zakończ
