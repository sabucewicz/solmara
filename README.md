# Solmara

Oryginalna gra 3D z otwartym światem (widok TPP, klimat tropikalnego neo-noir) budowana w silniku **Godot 4.8-stable (Forward+ / Vulkan 1.4)**.

> **Status:** Etap 2 ukończony — wzorcowa ulica nadmorska *Avenida del Sol* (finalne oświetlenie, materiały PBR, mokry asfalt z odbiciami, ocean Gerstnera, cykl dnia i nocy, wolumetryczna mgła, deszcz, presety grafiki Niskie/Wysokie/Ultra).

<p align="center">
  <img src="screenshots/stage2/sunset_high_sdfgi.png" alt="Solmara - Zachód słońca na Avenida del Sol" width="49%" />
  <img src="screenshots/stage2/rain_night_high_sdfgi.png" alt="Solmara - Tropikalny deszcz nocą" width="49%" />
</p>
<p align="center">
  <img src="screenshots/stage2/night_high_sdfgi.png" alt="Solmara - Neonowa noc" width="49%" />
  <img src="screenshots/stage2/beach_sunset_high_sdfgi.png" alt="Solmara - Paseo Coral i Playa Solmara" width="49%" />
</p>

## Szybkie uruchomienie po `git clone` (Windows)

```powershell
git clone https://github.com/sabucewicz/solmara.git
cd solmara
.\run_solmara.bat
```

Skrypt `run_solmara.bat` automatycznie sprawdzi, czy przenośny **Godot 4.8-stable** znajduje się w `.tools\godot\`. Jeśli nie ma go jeszcze na tym komputerze (np. po świeżym `git clone`), pobierze oficjalną paczkę ~70 MB z GitHub Releases bezpośrednio do `.tools\godot\` (bez instalacji w systemie) i od razu uruchomi grę w **1920×1080**.

### Ręcznie z PowerShell
```powershell
cd C:\sciezka\do\solmara
.\.tools\godot\Godot_v4.8-stable_win64.exe --path "." --fullscreen --resolution 1920x1080
```

## Sterowanie (Etap 2 — *Avenida del Sol*)

| Klawisz / Akcja | Funkcja |
| :--- | :--- |
| **Klik / PPM** | Przechwyć / zwolnij kamerę |
| **WASD + E/Q + Shift** | Swobodne zwiedzanie ulicy (Shift = przyspieszenie) |
| **1 / 2 / 3** | Ustawienia grafiki: **Niskie / Wysokie / Ultra** |
| **F1 / F2** | Zachód słońca / Neonowa noc |
| **F3** | Przełącz tropikalny deszcz i mokry asfalt |
| **F4** | Włącz / zatrzymaj płynny cykl dnia i nocy |
| **F5** | Przełącz GI: **SDFGI ↔ VoxelGI** |
| **Tab** | Przełącz 6 predefiniowanych ujęć kamery |
| **H** | Ukryj / pokaż HUD (FPS, VRAM, presety) |
| **F12** | Zapisz zrzut ekranu do `screenshots/manual/` |
| **ESC** | Zwolnij mysz / wyjdź z gry |

## Wydajność 1080p (NVIDIA GeForce RTX 3060 Laptop 6 GB, Vulkan 1.4)

| Preset | Zachód słońca | Noc | Deszcz nocą | VRAM (Godot) |
| :--- | :---: | :---: | :---: | :---: |
| **Niskie** | 130,0 FPS | 143,6 FPS | 131,0 FPS | 1,83 GB |
| **Wysokie (SDFGI)** *(domyślny)* | **76,0 FPS** | **75,4 FPS** | **69,8 FPS** | **2,28 GB** |
| **Ultra (SDFGI + MSAA 2x + SSIL)** | 49,2 FPS | 47,7 FPS | 45,9 FPS | 2,65 GB |

## Licencje i źródła assetów

Wszystkie zewnętrzne tekstury PBR 2K i modele 3D (Poly Haven CC0) oraz oryginalne zasoby projektu są udokumentowane w [ASSETS.md](ASSETS.md).
