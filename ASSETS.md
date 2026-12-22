# Solmara — Rejestr Assetów (ASSETS.md)

Wszystkie zewnętrzne zasoby (tekstury PBR, HDRI, modele 3D, dźwięki) użyte w projekcie **Solmara** pochodzą z darmowych źródeł z licencją zezwalającą na użycie (**CC0** lub **CC-BY** z pełnym oznaczeniem autora). Zasoby oryginalne stworzone proceduralnie w projekcie są oznaczone jako `Original (Solmara)`.

---

## 1. Tekstury PBR (Materiały)

| Nazwa assetu | Autor | Źródło | Licencja | Zastosowanie | Ścieżka lokalna |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Asphalt 02 (`asphalt_02`, 2K) | Rob Tuytel | https://polyhaven.com/a/asphalt_02 | CC0 1.0 | Nawierzchnia asfaltowa Avenida del Sol (mokra droga) | `assets/textures/asphalt_02/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Concrete Pavers 02 (`concrete_pavers_02`, 2K) | Amal Kumar | https://polyhaven.com/a/concrete_pavers_02 | CC0 1.0 | Chodniki i nadmorska promenada Paseo Coral | `assets/textures/concrete_pavers_02/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Beige Wall 001 (`beige_wall_001`, 2K) | Dimitrios Savva, Rico Cilliers | https://polyhaven.com/a/beige_wall_001 | CC0 1.0 | Kremowy tynk Art Deco (Hotel Solmara, budynki) | `assets/textures/beige_wall_001/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Clay Plaster (`clay_plaster`, 2K) | Amal Kumar | https://polyhaven.com/a/clay_plaster | CC0 1.0 | Pastelowy koralowo-terakotowy tynk (Casa Coral, Café Palma) | `assets/textures/clay_plaster/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Blue Plaster Wall (`blue_plaster_wall`, 2K) | Dimitrios Savva | https://polyhaven.com/a/blue_plaster_wall | CC0 1.0 | Morski turkusowy tynk Art Deco (Club Brisa, detale) | `assets/textures/blue_plaster_wall/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Coral Fort Wall 01 (`coral_fort_wall_01`, 2K) | Dimitrios Savva, Rico Cilliers | https://polyhaven.com/a/coral_fort_wall_01 | CC0 1.0 | Nadmorski wapień — falochron, balustrady, cokoły, krawężniki | `assets/textures/coral_fort_wall_01/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Coast Sand 01 (`coast_sand_01`, 2K) | Rob Tuytel | https://polyhaven.com/a/coast_sand_01 | CC0 1.0 | Piaszczysta plaża Playa Solmara i mokry pas przyboju | `assets/textures/coast_sand_01/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Bark Brown 02 (`bark_brown_02`, 2K) | Rob Tuytel | https://polyhaven.com/a/bark_brown_02 | CC0 1.0 | Kora pni palm tropikalnych | `assets/textures/bark_brown_02/` (`diff.jpg`, `nor_gl.png`, `rough.jpg`, `ao.jpg`) |
| Palm Frond Botanical PBR (1K) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Liście palmowe z kanałem alfa, mapą normalnych i chropowatości | `assets/textures/foliage/` (`palm_frond_albedo.png`, `palm_frond_normal.png`, `palm_frond_roughness.png`) |
| Solmara Neon Signage & Transit Poster | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Neony `HOTEL SOLMARA`, `BRISA LOUNGE`, `CAFÉ PALMA`, `BAHÍA 24H` oraz plakat wiaty `SOLMARA TRANSIT` | `assets/textures/signs/` (`sign_hotel_solmara.png`, `sign_brisa_lounge.png`, `sign_cafe_palma.png`, `sign_bahia_24h.png`, `poster_solmara_transit.png`) |
| Coastal Striped Canvas Fabrics | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Pasiaste tkaniny markiz Café Palma / Bahía 24H oraz parasoli plażowych | `assets/textures/fabrics/` (`awning_stripe_teal.png`, `awning_stripe_coral.png`, `umbrella_stripe_coral.png`) |

## 2. HDRI / Mapy środowiskowe

| Nazwa assetu | Autor | Źródło | Licencja | Zastosowanie | Ścieżka lokalna |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Tropical Coastal Sky Shader | Solmara Graphics Pipeline | Original (Solmara) | Original (Solmara) | Dynamiczne niebo proceduralne z chmurami, zachodem słońca, nocą i gwiazdami | `graphics/shaders/tropical_sky.gdshader` |

## 3. Modele 3D (Środowisko, Rekwizyty, Postacie, Pojazdy)

### 3A. Zewnętrzne modele CC0 (Poly Haven — glTF)

| Nazwa assetu | Autor | Źródło | Licencja | Zastosowanie | Ścieżka lokalna |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Street Lamp 01 (`street_lamp_01`, 2K) | Josh Dean | https://polyhaven.com/a/street_lamp_01 | CC0 1.0 | Ozdobne latarnie uliczne wzdłuż Avenida del Sol i Paseo Coral | `assets/models/polyhaven/street_lamp_01/street_lamp_01_2k.gltf` |
| Painted Wooden Bench (`painted_wooden_bench`, 2K) | Kirill Sannikov | https://polyhaven.com/a/painted_wooden_bench | CC0 1.0 | Ławki nadmorskie na promenadzie Paseo Coral | `assets/models/polyhaven/painted_wooden_bench/painted_wooden_bench_2k.gltf` |
| Outdoor Table Chair Set 01 (`outdoor_table_chair_set_01`, 2K) | James Ray Cock | https://polyhaven.com/a/outdoor_table_chair_set_01 | CC0 1.0 | Stoliki i krzesła ogródka Café Palma | `assets/models/polyhaven/outdoor_table_chair_set_01/outdoor_table_chair_set_01_2k.gltf` |
| Metal Trash Can (`metal_trash_can`, 1K) | GurJas Studios | https://polyhaven.com/a/metal_trash_can | CC0 1.0 | Kosze uliczne przy chodniku i promenadzie | `assets/models/polyhaven/metal_trash_can/metal_trash_can_1k.gltf` |
| Fire Hydrant (`fire_hydrant`, 1K) | Gonçalo Felício | https://polyhaven.com/a/fire_hydrant | CC0 1.0 | Hydranty przeciwpożarowe przy krawężniku | `assets/models/polyhaven/fire_hydrant/fire_hydrant_1k.gltf` |
| Utility Box 01 (`utility_box_01`, 1K) | James Ray Cock | https://polyhaven.com/a/utility_box_01 | CC0 1.0 | Skrzynki techniczne / elektryczne przy zaułkach | `assets/models/polyhaven/utility_box_01/utility_box_01_1k.gltf` |
| Water Manhole Cover (`water_manhole_cover`, 1K) | Raunox | https://polyhaven.com/a/water_manhole_cover | CC0 1.0 | Włazy kanalizacyjne w nawierzchni asfaltowej | `assets/models/polyhaven/water_manhole_cover/water_manhole_cover_1k.gltf` |
| Exterior Aircon Unit (`exterior_aircon_unit`, 1K) | Monsta3D | https://polyhaven.com/a/exterior_aircon_unit | CC0 1.0 | Zewnętrzne jednostki klimatyzacji na elewacjach w zaułkach | `assets/models/polyhaven/exterior_aircon_unit/exterior_aircon_unit_1k.gltf` |
| Industrial Wall Sconce (`industrial_wall_sconce`, 1K) | Ulan Cabanilla | https://polyhaven.com/a/industrial_wall_sconce | CC0 1.0 | Kinkiety ścienne na kolumnach Café Palma i w zaułkach | `assets/models/polyhaven/industrial_wall_sconce/industrial_wall_sconce_1k.gltf` |
| Potted Plant 01 (`potted_plant_01`, 1K) | Rico Cilliers | https://polyhaven.com/a/potted_plant_01 | CC0 1.0 | Rośliny doniczkowe przy wejściu Hotel Solmara, Club Brisa i Café Palma | `assets/models/polyhaven/potted_plant_01/potted_plant_01_1k.gltf` |
| Potted Plant 02 (`potted_plant_02`, 1K) | Rico Cilliers | https://polyhaven.com/a/potted_plant_02 | CC0 1.0 | Rośliny doniczkowe na patio i przy przystanku | `assets/models/polyhaven/potted_plant_02/potted_plant_02_1k.gltf` |
| Fern 02 (`fern_02`, 1K) | Rob Tuytel, Rico Cilliers | https://polyhaven.com/a/fern_02 | CC0 1.0 | Paprocie tropikalne w rabatach u podstawy palm | `assets/models/polyhaven/fern_02/fern_02_1k.gltf` |
| Calathea Orbifolia 01 (`calathea_orbifolia_01`, 1K) | Rob Tuytel, Rico Cilliers | https://polyhaven.com/a/calathea_orbifolia_01 | CC0 1.0 | Tropikalna roślinność ozdobna w rabatach palmowych | `assets/models/polyhaven/calathea_orbifolia_01/calathea_orbifolia_01_1k.gltf` |
| Shrub 01 (`shrub_01`, 1K) | Rico Cilliers | https://polyhaven.com/a/shrub_01 | CC0 1.0 | Krzewy przybrzeżne u stóp falochronu na plaży | `assets/models/polyhaven/shrub_01/shrub_01_1k.gltf` |
| Coast Rocks 01 (`coast_rocks_01`, 2K) | Rob Tuytel, Rico Cilliers | https://polyhaven.com/a/coast_rocks_01 | CC0 1.0 | Głazy nadmorskie na północnym i południowym krańcu plaży | `assets/models/polyhaven/coast_rocks_01/coast_rocks_01_2k.gltf` |
| Coast Rocks 02 (`coast_rocks_02`, 2K) | Rob Tuytel, Rico Cilliers | https://polyhaven.com/a/coast_rocks_02 | CC0 1.0 | Formacje skalne przy linii brzegowej | `assets/models/polyhaven/coast_rocks_02/coast_rocks_02_2k.gltf` |
| Modular Wooden Pier (`modular_wooden_pier`, 2K) | Rico Cilliers | https://polyhaven.com/a/modular_wooden_pier | CC0 1.0 | Drewniane molo wchodzące w ocean na plaży Playa Solmara | `assets/models/polyhaven/modular_wooden_pier/modular_wooden_pier_2k.gltf` |
| Security Camera 01 (`security_camera_01`, 1K) | Alexander Otterbeck, Yann Kervran | https://polyhaven.com/a/security_camera_01 | CC0 1.0 | Kamery monitoringu przy wejściu do klubu i sklepu narożnego | `assets/models/polyhaven/security_camera_01/security_camera_01_1k.gltf` |

### 3B. Oryginalne modele architektoniczne, botaniczne i nadmorskie Solmara (`.glb`)

| Nazwa assetu | Autor | Źródło | Licencja | Zastosowanie | Ścieżka lokalna |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Hotel Solmara (`hotel_solmara.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | 4-piętrowy nadmorski hotel Art Deco z narożną wieżą ziggurat, wygiętym zadaszeniem, balkonami i neonami | `assets/models/generated/hotel_solmara.glb` |
| Club Brisa (`club_brisa.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | 2-piętrowy klub Art Deco w morskim turkusie z chromowaną markizą, bulajami i zwieńczeniem sunburst | `assets/models/generated/club_brisa.glb` |
| Café Palma (`cafe_palma.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | 3-piętrowa kamienica z 5-łukową kolumnadą, pasiaste markizy, okiennice, balkony i pergola dachowa | `assets/models/generated/cafe_palma.glb` |
| Casa Coral (`casa_coral.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | 4-piętrowy koralowy budynek narożny z podświetlaną wieżą z luksferów i sklepem Bahía 24H | `assets/models/generated/casa_coral.glb` |
| Skyline Towers A & B (`skyline_tower_a/b.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Wieżowce Art Deco i tarasowe apartamentowce dalszej panoramy metropolii Solmara | `assets/models/generated/skyline_tower_a.glb`, `assets/models/generated/skyline_tower_b.glb` |
| Botanical Tropical Palms (`palm_curved_a/b`, `palm_tall_royal`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Rzeźbione palmy tropikalne z pierścieniowymi pniami, kokosami i 20–26 wielosegmentowymi liśćmi 3D | `assets/models/generated/palm_curved_a.glb`, `palm_curved_b.glb`, `palm_tall_royal.glb` |
| Seawall & Beach Stairs (`seawall_segment.glb`, `seawall_stairs.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Nadmorski falochron wapienny z balustradą Art Deco i szerokie schody na plażę | `assets/models/generated/seawall_segment.glb`, `assets/models/generated/seawall_stairs.glb` |
| Solmara Transit Bus Shelter (`bus_shelter_solmara.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Wiata przystankowa Art Deco na Paseo Coral z podświetlanym kasetonem reklamowym | `assets/models/generated/bus_shelter_solmara.glb` |
| Beach Lounger & Umbrella Set (`beach_lounger_set.glb`) | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Podwójne leżaki z drewna tekowego, ręczniki i pasiasty parasol plażowy | `assets/models/generated/beach_lounger_set.glb` |
| Neon Blade/Roof Signs & Gutter Drains | Solmara Pipeline (`generate_solmara_assets.py`) | Original (Solmara) | Original (Solmara) | Stalowe konstrukcje kratownicowe szyldów neonowych oraz żeliwne kratki ściekowe przy krawężniku | `assets/models/generated/neon_blade_sign.glb`, `neon_roof_sign.glb`, `storm_drain_grate.glb` |

## 4. Audio (SFX i muzyka / tło)

| Nazwa assetu | Autor | Źródło | Licencja | Zastosowanie | Ścieżka lokalna |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Ocean Waves Ambient Loop (44.1 kHz Stereo WAV, 12s) | Solmara Audio Pipeline (`generate_ambient_audio.py`) | Original (Solmara) | Original (Solmara) | Zapętlony szum fal tropikalnego oceanu przy plaży Playa Solmara | `audio/sfx/ocean_waves_loop.wav` |
| Tropical Rain Ambient Loop (44.1 kHz Stereo WAV, 10s) | Solmara Audio Pipeline (`generate_ambient_audio.py`) | Original (Solmara) | Original (Solmara) | Zapętlony dźwięk tropikalnego deszczu na asfalcie i liściach palm | `audio/sfx/tropical_rain_loop.wav` |
| Night City Hum Ambient Loop (44.1 kHz Stereo WAV, 12s) | Solmara Audio Pipeline (`generate_ambient_audio.py`) | Original (Solmara) | Original (Solmara) | Subtelne nocne tło nadmorskiego bulwaru i morskiej bryzy | `audio/sfx/night_city_hum_loop.wav` |
