#!/usr/bin/env python3
"""
Download real CC0 2K PBR textures and 3D glTF models from Poly Haven for Solmara.
Records full attribution metadata (authors, URLs, licenses, local paths) into
assets/polyhaven_manifest.json for ASSETS.md.
"""

from __future__ import annotations

import concurrent.futures
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
ASSETS_DIR = ROOT / "assets"
TEX_DIR = ASSETS_DIR / "textures"
MODEL_DIR = ASSETS_DIR / "models" / "polyhaven"
MANIFEST_PATH = ASSETS_DIR / "polyhaven_manifest.json"

USER_AGENT = "SolmaraAssetPipeline/1.0 (Godot 4.8 CC0 Coastal Noir Project)"

TEXTURES = [
    ("asphalt_02", "Nawierzchnia asfaltowa Avenida del Sol (mokra droga)"),
    ("concrete_pavers_02", "Chodniki i nadmorska promenada Paseo Coral"),
    ("beige_wall_001", "Kremowy tynk Art Deco (Hotel Solmara, budynki)"),
    ("clay_plaster", "Pastelowy koralowo-terakotowy tynk (Casa Coral, Cafe Palma)"),
    ("blue_plaster_wall", "Morski turkusowy tynk Art Deco (Club Brisa, detale)"),
    ("coral_fort_wall_01", "Nadmorski wapień — falochron, balustrady, cokoły"),
    ("coast_sand_01", "Piaszczysta plaża i mokry pas przyboju"),
    ("bark_brown_02", "Kora pni palm tropikalnych"),
]

# (id, resolution_pref, usage_pl, fallbacks)
MODELS = [
    ("street_lamp_01", "2k", "Ozdobne latarnie uliczne wzdłuż Avenida del Sol i Paseo Coral", ["street_lamp_02"]),
    ("painted_wooden_bench", "2k", "Ławki nadmorskie na promenadzie Paseo Coral", ["wooden_bench_01", "modular_street_seating"]),
    ("outdoor_table_chair_set_01", "2k", "Stoliki i krzesła ogródka Café Palma", ["bistro_table", "folding_wooden_chair"]),
    ("metal_trash_can", "1k", "Kosze uliczne przy chodniku i promenadzie", ["trash_can_01", "garbage_bin_01"]),
    ("fire_hydrant", "1k", "Hydrant przeciwpożarowy przy krawężniku", ["fire_hydrant_01"]),
    ("utility_box_01", "1k", "Skrzynka techniczna / elektryczna na chodniku", ["electrical_box_01"]),
    ("water_manhole_cover", "1k", "Włazy kanalizacyjne w nawierzchni asfaltowej", ["manhole_cover_01"]),
    ("exterior_aircon_unit", "1k", "Zewnętrzne jednostki klimatyzacji na elewacjach i dachach", ["ac_unit_01"]),
    ("industrial_wall_sconce", "1k", "Kinkiety ścienne na kolumnach Café Palma i elewacjach", ["wall_lamp_01", "outdoor_wall_lamp"]),
    ("potted_plant_01", "1k", "Rośliny doniczkowe przy wejściu Hotel Solmara i Café Palma", ["potted_plant_04"]),
    ("potted_plant_02", "1k", "Rośliny doniczkowe na patio i promenadzie", ["potted_plant_04"]),
    ("fern_02", "1k", "Paprocie tropikalne w rabatach przy palmach", ["fern_01"]),
    ("calathea_orbifolia_01", "1k", "Tropikalna roślinność ozdobna w donicach i rabatach", ["monstera_deliciosa"]),
    ("shrub_01", "1k", "Krzewy przybrzeżne przy falochronie i plaży", ["shrub_02", "fern_02"]),
    ("coast_rocks_01", "2k", "Głazy nadmorskie na północnym i południowym krańcu plaży", ["rock_01"]),
    ("coast_rocks_02", "2k", "Formacje skalne przy linii brzegowej", ["rock_04"]),
    ("modular_wooden_pier", "2k", "Drewniane molo wchodzące w ocean na plaży", []),
    ("security_camera_01", "1k", "Kamery monitoringu na elewacjach i przy wejściu do klubu", []),
]


def http_get_json(url: str, retries: int = 3) -> dict[str, Any]:
    last_err: Exception | None = None
    for attempt in range(retries):
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except Exception as e:
            last_err = e
            time.sleep(1.0 * (attempt + 1))
    raise RuntimeError(f"Failed JSON GET {url}: {last_err}")


def download_file(url: str, dest: Path, expected_size: int | None = None, retries: int = 3) -> bool:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists() and dest.stat().st_size > 0:
        if expected_size is None or dest.stat().st_size == expected_size:
            return True
    last_err: Exception | None = None
    for attempt in range(retries):
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            if not data:
                raise RuntimeError("Empty response")
            tmp = dest.with_suffix(dest.suffix + ".tmp")
            tmp.write_bytes(data)
            tmp.replace(dest)
            return True
        except Exception as e:
            last_err = e
            time.sleep(1.0 * (attempt + 1))
    print(f"[WARN] Failed download {url} -> {dest}: {last_err}", file=sys.stderr)
    return False


def format_authors(info: dict[str, Any]) -> str:
    authors = info.get("authors")
    if isinstance(authors, dict) and authors:
        return ", ".join(authors.keys())
    if isinstance(authors, list) and authors:
        return ", ".join(str(a) for a in authors)
    return "Poly Haven"


def pick_map_entry(files: dict[str, Any], candidates: list[str], res_order: list[str], fmt_order: list[str]) -> tuple[str, str, dict[str, Any]] | None:
    lower_map = {k.lower(): k for k in files.keys()}
    for cand in candidates:
        real_key = lower_map.get(cand.lower())
        if not real_key:
            continue
        node = files[real_key]
        if not isinstance(node, dict):
            continue
        for res in res_order:
            if res in node and isinstance(node[res], dict):
                for fmt in fmt_order:
                    if fmt in node[res] and isinstance(node[res][fmt], dict) and "url" in node[res][fmt]:
                        return real_key, fmt, node[res][fmt]
    return None


def fetch_texture(asset_id: str, usage: str) -> dict[str, Any]:
    info = http_get_json(f"https://api.polyhaven.com/info/{asset_id}")
    files = http_get_json(f"https://api.polyhaven.com/files/{asset_id}")

    out_dir = TEX_DIR / asset_id
    out_dir.mkdir(parents=True, exist_ok=True)

    # Prefer 2k, fallback 1k; prefer png for normal maps (lossless!) and jpg for diffuse/roughness/ao
    specs = [
        ("diff", ["Diffuse", "col", "albedo", "BaseColor"], ["2k", "1k"], ["jpg", "png"]),
        ("nor_gl", ["nor_gl", "NormalGL", "nor_dx"], ["2k", "1k"], ["png", "jpg"]),
        ("rough", ["Rough", "roughness", "rough_ao", "arm"], ["2k", "1k"], ["jpg", "png"]),
        ("ao", ["AO", "ao"], ["2k", "1k"], ["jpg", "png"]),
    ]

    downloaded: dict[str, str] = {}
    for target_name, cand_keys, res_order, fmt_order in specs:
        picked = pick_map_entry(files, cand_keys, res_order, fmt_order)
        if not picked:
            if target_name != "ao":
                print(f"[WARN] Texture {asset_id}: missing {target_name} (available: {list(files.keys())})")
            continue
        real_key, fmt, meta = picked
        dest = out_dir / f"{target_name}.{fmt}"
        ok = download_file(meta["url"], dest, meta.get("size"))
        if ok:
            downloaded[target_name] = dest.relative_to(ROOT).as_posix()
        else:
            raise RuntimeError(f"Could not download {asset_id} {real_key}")

    # Verify required maps exist
    for req in ("diff", "nor_gl", "rough"):
        if req not in downloaded:
            raise RuntimeError(f"Texture {asset_id} missing required map '{req}'")

    print(f"[TEX OK] {asset_id}: {list(downloaded.keys())}")
    return {
        "id": asset_id,
        "name": info.get("name", asset_id),
        "authors": format_authors(info),
        "url": f"https://polyhaven.com/a/{asset_id}",
        "license": "CC0 1.0",
        "usage": usage,
        "local_dir": out_dir.relative_to(ROOT).as_posix(),
        "files": downloaded,
    }


def fetch_model(asset_id: str, res_pref: str, usage: str, fallbacks: list[str]) -> dict[str, Any]:
    candidates = [asset_id] + fallbacks
    last_error = None
    for cid in candidates:
        try:
            info = http_get_json(f"https://api.polyhaven.com/info/{cid}")
            files = http_get_json(f"https://api.polyhaven.com/files/{cid}")
            gltf_root = files.get("gltf")
            if not isinstance(gltf_root, dict):
                raise RuntimeError(f"No gltf section in {cid}")

            res_order = [res_pref, "1k", "2k", "4k"]
            chosen_res = None
            gltf_entry = None
            for r in res_order:
                if r in gltf_root and isinstance(gltf_root[r], dict) and "gltf" in gltf_root[r]:
                    chosen_res = r
                    gltf_entry = gltf_root[r]["gltf"]
                    break
            if not gltf_entry:
                raise RuntimeError(f"No gltf resolution found in {cid}")

            out_dir = MODEL_DIR / cid
            out_dir.mkdir(parents=True, exist_ok=True)

            # Main .gltf file
            main_url = gltf_entry["url"]
            main_name = Path(urllib.request.urlparse(main_url).path).name
            main_dest = out_dir / main_name
            if not download_file(main_url, main_dest, gltf_entry.get("size")):
                raise RuntimeError(f"Failed downloading main gltf for {cid}")

            # Included .bin and textures
            includes = gltf_entry.get("include", {})
            inc_count = 0
            for rel_path, inc_meta in includes.items():
                inc_dest = out_dir / rel_path
                if not download_file(inc_meta["url"], inc_dest, inc_meta.get("size")):
                    raise RuntimeError(f"Failed downloading include {rel_path} for {cid}")
                inc_count += 1

            # Validate gltf JSON is parseable
            with main_dest.open("r", encoding="utf-8") as f:
                gltf_json = json.load(f)
            if "asset" not in gltf_json:
                raise RuntimeError(f"Invalid glTF JSON in {main_dest}")

            print(f"[MDL OK] {cid} ({chosen_res}, +{inc_count} includes) -> {main_dest.relative_to(ROOT).as_posix()}")
            return {
                "requested_id": asset_id,
                "id": cid,
                "name": info.get("name", cid),
                "authors": format_authors(info),
                "url": f"https://polyhaven.com/a/{cid}",
                "license": "CC0 1.0",
                "resolution": chosen_res,
                "usage": usage,
                "gltf_path": main_dest.relative_to(ROOT).as_posix(),
                "local_dir": out_dir.relative_to(ROOT).as_posix(),
                "include_count": inc_count,
            }
        except Exception as e:
            last_error = e
            print(f"[WARN] Candidate model '{cid}' failed: {e}", file=sys.stderr)

    raise RuntimeError(f"All candidates failed for {asset_id}: {last_error}")


def main() -> int:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    MODEL_DIR.mkdir(parents=True, exist_ok=True)

    tex_results: list[dict[str, Any]] = []
    mdl_results: list[dict[str, Any]] = []
    errors: list[str] = []

    print("=== Downloading Poly Haven 2K PBR Textures ===")
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futs = {pool.submit(fetch_texture, tid, usage): tid for tid, usage in TEXTURES}
        for fut in concurrent.futures.as_completed(futs):
            tid = futs[fut]
            try:
                tex_results.append(fut.result())
            except Exception as e:
                errors.append(f"Texture {tid}: {e}")
                print(f"[ERR] Texture {tid}: {e}", file=sys.stderr)

    print("\n=== Downloading Poly Haven CC0 3D glTF Models ===")
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futs = {pool.submit(fetch_model, mid, res, usage, fb): mid for mid, res, usage, fb in MODELS}
        for fut in concurrent.futures.as_completed(futs):
            mid = futs[fut]
            try:
                mdl_results.append(fut.result())
            except Exception as e:
                errors.append(f"Model {mid}: {e}")
                print(f"[ERR] Model {mid}: {e}", file=sys.stderr)

    # Sort deterministically by original order
    tex_order = {tid: i for i, (tid, _) in enumerate(TEXTURES)}
    mdl_order = {mid: i for i, (mid, _, _, _) in enumerate(MODELS)}
    tex_results.sort(key=lambda x: tex_order.get(x["id"], 999))
    mdl_results.sort(key=lambda x: mdl_order.get(x["requested_id"], 999))

    manifest = {
        "textures": tex_results,
        "models": mdl_results,
        "errors": errors,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"\nManifest saved to {MANIFEST_PATH}")
    print(f"Summary: {len(tex_results)}/{len(TEXTURES)} textures, {len(mdl_results)}/{len(MODELS)} models, {len(errors)} errors")
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
