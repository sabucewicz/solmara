# Solmara

Oryginalna gra 3D z otwartym światem (widok TPP, klimat tropikalnego neo-noir) budowana w silniku **Godot 4.8-stable (Forward+ / Vulkan 1.4)**.

> **Status:** Etap 3 ukończony — pełna tropikalna wyspa **Isla Solmara (3,6 km × 3,6 km)** z metropolią (Distrito Central + wzorcowa *Avenida del Sol*), portem kontenerowym *Puerto Calma*, górską wioską *Pueblo Vista*, wioską rybacką na palach *Aldea Palmar*, laguną *Cala Esmeralda*, klifem z latarnią *Punta Faro*, masywem *Sierra de Oro* (318 m n.p.m.), **25,8 km sieci dróg** z mostem łukowym oraz interaktywną mapą wyspy (`M`) z teleportacją.

<p align="center">
  <img src="screenshots/island/island_aerial_high_sdfgi.png" alt="Isla Solmara - Panorama wyspy 3.6 x 3.6 km" width="49%" />
  <img src="screenshots/island/downtown_sunset_high_sdfgi.png" alt="Solmara - Distrito Central i Plaza de la Palma" width="49%" />
</p>
<p align="center">
  <img src="screenshots/island/puerto_calma_high_sdfgi.png" alt="Solmara - Port kontenerowy Puerto Calma nocą" width="49%" />
  <img src="screenshots/island/punta_faro_high_sdfgi.png" alt="Solmara - Latarnia morska Punta Faro" width="49%" />
</p>
<p align="center">
  <img src="screenshots/stage2/sunset_high_sdfgi.png" alt="Solmara - Zachód słońca na Avenida del Sol" width="49%" />
  <img src="screenshots/island/map_overlay_high_sdfgi.png" alt="Isla Solmara - Interaktywna mapa wyspy" width="49%" />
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

## Sterowanie (Etap 3 — *Isla Solmara*)

| Klawisz / Akcja | Funkcja |
| :--- | :--- |
| **M** | Otwórz / zamknij **interaktywną mapę wyspy** (kliknij pinezkę lub punkt = teleportacja) |
| **Klik / PPM** | Przechwyć / zwolnij kamerę |
| **WASD + E/Q + Shift** | Swobodne zwiedzanie wyspy (Shift = przyspieszenie) |
| **Kółko myszy** | Płynna regulacja prędkości lotu (`6 – 220 m/s`) |
| **Tab** | Przełącz 13 predefiniowanych ujęć wyspy (miasto, wioski, góry, port, latarnia, panorama) |
| **1 / 2 / 3** | Ustawienia grafiki: **Niskie / Wysokie / Ultra** |
| **F1 / F2** | Zachód słońca / Neonowa noc |
| **F3** | Przełącz tropikalny deszcz i mokry asfalt |
| **F4** | Włącz / zatrzymaj płynny cykl dnia i nocy |
| **F5** | Przełącz GI: **SDFGI ↔ VoxelGI** |
| **H** | Ukryj / pokaż HUD (FPS, VRAM, region, wysokość, presety) |
| **F12** | Zapisz zrzut ekranu do `screenshots/manual/` |
| **ESC** | Zamknij mapę / zwolnij mysz / wyjdź z gry |

## Wydajność 1080p — pełna wyspa 3,6×3,6 km (RTX 3060 Laptop 6 GB, Vulkan 1.4, Wysokie + SDFGI)

| Lokalizacja | Średni FPS (1080p) | VRAM (Godot / BC7) |
| :--- | :---: | :---: |
| **Avenida del Sol (zachód)** | **69,2 FPS** | 1,94 GB |
| **Distrito Central (wieżowce)** | **87,4 FPS** | 1,94 GB |
| **Puerto Calma (port nocą)** | **100,5 FPS** | 1,94 GB |
| **Pueblo Vista (górska wioska)** | **100,4 FPS** | 1,94 GB |
| **Aldea Palmar (wioska na palach)** | **91,4 FPS** | 1,94 GB |
| **Mirador del Sol (panorama 148 m)** | **108,5 FPS** | 1,94 GB |
| **Punta Faro (latarnia nocą)** | **66,7 FPS** | 1,94 GB |
| **Isla Solmara (panorama z lotu ptaka)** | **137,9 FPS** | 1,94 GB |

## Licencje i źródła assetów

Wszystkie zewnętrzne tekstury PBR 2K i modele 3D (Poly Haven CC0) oraz oryginalne zasoby projektu są udokumentowane w [ASSETS.md](ASSETS.md).
