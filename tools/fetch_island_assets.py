#!/usr/bin/env python3
"""
Download extra CC0 2K PBR biome/architecture textures and 1K glTF 3D models from
Poly Haven for the Isla Solmara open-world island expansion.

Saves textures to assets/textures/<id>/ (diff.jpg, nor_gl.png, rough.jpg, ao.jpg)
and models to assets/models/polyhaven/<id>/ (with all included .bin & textures).
Records attribution metadata in assets/island/polyhaven_island_manifest.json and
appends new CC0 entries cleanly into ASSETS.md.
"""

from __future__ import annotations

import concurrent.futures
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
ASSETS_DIR = ROOT / "assets"
TEX_DIR = ASSETS_DIR / "textures"
MODEL_DIR = ASSETS_DIR / "models" / "polyhaven"
ISLAND_DIR = ASSETS_DIR / "island"
MANIFEST_PATH = ISLAND_DIR / "polyhaven_island_manifest.json"
ASSETS_MD_PATH = ROOT / "ASSETS.md"

USER_AGENT = "SolmaraIslandPipeline/1.0 (Godot 4.8 CC0 Open-World Project)"

ISLAND_TEXTURES: list[tuple[str, str]] = [
    ("cliff_side", "Wulkaniczne klify nadmorskie i ściany górskie Sierra de Oro"),
    ("aerial_grass_rock", "Bujne tropikalne zbocza górskie, doliny Valle Verde i wyżyny"),
    ("gravel_road", "Wiejskie drogi szutrowe, szlak na Pico Solmara i uliczki wiosek"),
    ("clay_roof_tiles_02", "Terakotowe dachówki domów w Pueblo Vista i wioskach nadmorskich"),
    ("corrugated_iron_02", "Kontenery morskie i magazyny portowe w Puerto Calma"),
    ("cobblestone_pavement", "Kamienny bruk placu i uliczek górskiej wioski Pueblo Vista"),
]

ISLAND_MODELS: list[tuple[str, str, str]] = [
    ("island_tree_01", "1k", "Tropikalne drzewa leśne wyspy Isla Solmara (lasy i zbocza)"),
    ("island_tree_02", "1k", "Tropikalne drzewa wyspiarskie w dolinach i nad zatokami"),
    ("tree_small_02", "1k", "Mniejsze drzewa i zarośla przy drogach i wioskach"),
    ("pine_tree_01", "1k", "Sosny górskie na wyższych partiach Sierra de Oro"),
    ("wooden_barrels_01", "1k", "Drewniane beczki na nabrzeżach portowych i w wiosce rybackiej"),
    ("wooden_crate_01", "1k", "Drewniane skrzynie ładunkowe w Puerto Calma i Puerto Norte"),
    ("concrete_road_barrier", "1k", "Betonowe bariery drogowe na estakadach, porcie i serpentynach"),
    ("modular_electricity_poles", "1k", "Drewniane i betonowe słupy energetyczne wzdłuż dróg pozamiejskich"),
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
            with urllib.request.urlopen(req, timeout=90) as resp:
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


def pick_map_entry(
    files: dict[str, Any],
    candidates: list[str],
    res_order: list[str],
    fmt_order: list[str],
) -> tuple[str, str, dict[str, Any]] | None:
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

    specs = [
        ("diff", ["Diffuse", "col", "albedo", "BaseColor"], ["2k", "1k"], ["jpg", "png"]),
        ("nor_gl", ["nor_gl", "NormalGL", "nor_dx"], ["2k", "1k"], ["png", "jpg"]),
        ("rough", ["Rough", "roughness", "rough_ao", "arm"], ["2k", "1k"], ["jpg", "png"]),
        ("ao", ["AO", "ao"], ["2k", "1k"], ["jpg", "png"]),
    ]

    downloaded: dict[str, str] = {}
    chosen_res = "2k"
    for target_name, cand_keys, res_order, fmt_order in specs:
        picked = pick_map_entry(files, cand_keys, res_order, fmt_order)
        if not picked:
            if target_name != "ao":
                print(f"[WARN] Texture {asset_id}: missing {target_name} (keys={list(files.keys())})")
            continue
        real_key, fmt, meta = picked
        dest = out_dir / f"{target_name}.{fmt}"
        if not download_file(meta["url"], dest, meta.get("size")):
            raise RuntimeError(f"Could not download {asset_id} {real_key}")
        downloaded[target_name] = dest.relative_to(ROOT).as_posix()

    for req in ("diff", "nor_gl", "rough"):
        if req not in downloaded:
            raise RuntimeError(f"Texture {asset_id} missing required map '{req}'")

    print(f"[TEX OK] {asset_id}: {sorted(downloaded.keys())}")
    return {
        "id": asset_id,
        "name": info.get("name", asset_id),
        "authors": format_authors(info),
        "url": f"https://polyhaven.com/a/{asset_id}",
        "license": "CC0 1.0",
        "resolution": chosen_res,
        "usage": usage,
        "local_dir": out_dir.relative_to(ROOT).as_posix(),
        "files": downloaded,
    }


def fetch_model(asset_id: str, res_pref: str, usage: str) -> dict[str, Any] | None:
    try:
        info = http_get_json(f"https://api.polyhaven.com/info/{asset_id}")
        files = http_get_json(f"https://api.polyhaven.com/files/{asset_id}")
        gltf_root = files.get("gltf")
        if not isinstance(gltf_root, dict):
            print(f"[SKIP] Model '{asset_id}': no glTF files available on Poly Haven.")
            return None

        res_order = [res_pref, "1k", "2k", "4k"]
        chosen_res = None
        gltf_entry = None
        for r in res_order:
            if r in gltf_root and isinstance(gltf_root[r], dict) and "gltf" in gltf_root[r]:
                chosen_res = r
                gltf_entry = gltf_root[r]["gltf"]
                break

        if not gltf_entry:
            print(f"[SKIP] Model '{asset_id}': no supported glTF resolution found.")
            return None

        out_dir = MODEL_DIR / asset_id
        out_dir.mkdir(parents=True, exist_ok=True)

        main_url = gltf_entry["url"]
        main_name = Path(urllib.parse.urlparse(main_url).path).name
        main_dest = out_dir / main_name
        if not download_file(main_url, main_dest, gltf_entry.get("size")):
            print(f"[SKIP] Model '{asset_id}': failed downloading main glTF.")
            return None

        includes = gltf_entry.get("include", {})
        inc_count = 0
        for rel_path, inc_meta in includes.items():
            inc_dest = out_dir / rel_path
            if not download_file(inc_meta["url"], inc_dest, inc_meta.get("size")):
                print(f"[SKIP] Model '{asset_id}': failed downloading include '{rel_path}'.")
                return None
            inc_count += 1

        with main_dest.open("r", encoding="utf-8") as f:
            gltf_json = json.load(f)
        if "asset" not in gltf_json:
            print(f"[SKIP] Model '{asset_id}': invalid glTF JSON.")
            return None

        print(f"[MDL OK] {asset_id} ({chosen_res}, +{inc_count} includes) -> {main_dest.relative_to(ROOT).as_posix()}")
        return {
            "id": asset_id,
            "name": info.get("name", asset_id),
            "authors": format_authors(info),
            "url": f"https://polyhaven.com/a/{asset_id}",
            "license": "CC0 1.0",
            "resolution": chosen_res,
            "usage": usage,
            "gltf_path": main_dest.relative_to(ROOT).as_posix(),
            "local_dir": out_dir.relative_to(ROOT).as_posix(),
            "include_count": inc_count,
        }
    except Exception as e:
        print(f"[SKIP] Model '{asset_id}' skipped due to error: {e}", file=sys.stderr)
        return None


def update_assets_md(tex_results: list[dict[str, Any]], mdl_results: list[dict[str, Any]]) -> None:
    if not ASSETS_MD_PATH.exists():
        print(f"[WARN] {ASSETS_MD_PATH} not found; skipping ASSETS.md update.")
        return

    text = ASSETS_MD_PATH.read_text(encoding="utf-8")
    lines = text.splitlines()

    new_tex_rows: list[str] = []
    for t in tex_results:
        if t["url"] in text:
            continue
        file_names = ", ".join(f"`{Path(p).name}`" for p in t["files"].values())
        row = (
            f"| {t['name']} (`{t['id']}`, 2K) | {t['authors']} | {t['url']} | "
            f"{t['license']} | {t['usage']} | `{t['local_dir']}/` ({file_names}) |"
        )
        new_tex_rows.append(row)

    new_mdl_rows: list[str] = []
    for m in mdl_results:
        if m["url"] in text:
            continue
        res_upper = str(m.get("resolution", "1k")).upper()
        row = (
            f"| {m['name']} (`{m['id']}`, {res_upper}) | {m['authors']} | {m['url']} | "
            f"{m['license']} | {m['usage']} | `{m['gltf_path']}` |"
        )
        new_mdl_rows.append(row)

    # Insert new texture rows at the end of section 1 table (right before "## 2.")
    if new_tex_rows:
        insert_idx = None
        for i, line in enumerate(lines):
            if line.startswith("## 2."):
                # Walk backwards past empty lines to end of table
                j = i - 1
                while j > 0 and lines[j].strip() == "":
                    j -= 1
                insert_idx = j + 1
                break
        if insert_idx is not None:
            lines = lines[:insert_idx] + new_tex_rows + lines[insert_idx:]
        else:
            lines.extend(["", *new_tex_rows])

    # Insert new model rows at the end of section 3A table (right before "### 3B.")
    if new_mdl_rows:
        insert_idx = None
        for i, line in enumerate(lines):
            if line.startswith("### 3B."):
                j = i - 1
                while j > 0 and lines[j].strip() == "":
                    j -= 1
                insert_idx = j + 1
                break
        if insert_idx is not None:
            lines = lines[:insert_idx] + new_mdl_rows + lines[insert_idx:]
        else:
            lines.extend(["", *new_mdl_rows])

    if new_tex_rows or new_mdl_rows:
        ASSETS_MD_PATH.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"[ASSETS.md] Appended {len(new_tex_rows)} texture rows and {len(new_mdl_rows)} model rows.")
    else:
        print("[ASSETS.md] All downloaded assets already recorded.")


def main() -> int:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    ISLAND_DIR.mkdir(parents=True, exist_ok=True)

    tex_results: list[dict[str, Any]] = []
    mdl_results: list[dict[str, Any]] = []
    tex_errors: list[str] = []
    skipped_models: list[str] = []

    print("=== Downloading 6 New Poly Haven 2K PBR Island Textures ===")
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futs = {pool.submit(fetch_texture, tid, usage): tid for tid, usage in ISLAND_TEXTURES}
        for fut in concurrent.futures.as_completed(futs):
            tid = futs[fut]
            try:
                tex_results.append(fut.result())
            except Exception as e:
                tex_errors.append(f"Texture {tid}: {e}")
                print(f"[ERR] Texture {tid}: {e}", file=sys.stderr)

    print("\n=== Downloading 8 New Poly Haven 1K CC0 Island 3D Models ===")
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        futs = {pool.submit(fetch_model, mid, res, usage): mid for mid, res, usage in ISLAND_MODELS}
        for fut in concurrent.futures.as_completed(futs):
            mid = futs[fut]
            res_obj = fut.result()
            if res_obj is not None:
                mdl_results.append(res_obj)
            else:
                skipped_models.append(mid)

    tex_order = {tid: i for i, (tid, _) in enumerate(ISLAND_TEXTURES)}
    mdl_order = {mid: i for i, (mid, _, _) in enumerate(ISLAND_MODELS)}
    tex_results.sort(key=lambda x: tex_order.get(x["id"], 999))
    mdl_results.sort(key=lambda x: mdl_order.get(x["id"], 999))

    manifest = {
        "textures": tex_results,
        "models": mdl_results,
        "skipped_models": skipped_models,
        "texture_errors": tex_errors,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    update_assets_md(tex_results, mdl_results)

    print(f"\nManifest saved to {MANIFEST_PATH}")
    print(
        f"Summary: {len(tex_results)}/{len(ISLAND_TEXTURES)} textures, "
        f"{len(mdl_results)}/{len(ISLAND_MODELS)} models "
        f"(skipped models: {skipped_models}, texture errors: {len(tex_errors)})"
    )
    return 0 if not tex_errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
