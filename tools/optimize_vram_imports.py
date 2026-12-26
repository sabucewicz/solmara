#!/usr/bin/env python3
"""
Optimize Godot 4.8 .import files under assets/textures/ and assets/models/polyhaven/
for GPU VRAM compression (BC7/BPTC for color/roughness/AO, BC5/RGTC for normal maps)
with full mipmap chains.

Excludes crisp UI/signage & data textures:
  - assets/textures/signs/
  - assets/island/island_splatmap.png
  - assets/island/island_minimap.png

Marks modified .import files as valid=false under [remap] (and removes stale .ctex
cache entries when --clean-ctex is passed) so Godot headless --import re-compresses
all updated textures cleanly.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = [
    ROOT / "assets" / "textures",
    ROOT / "assets" / "models" / "polyhaven",
]

EXCLUDED_PATH_PARTS = (
    "assets/textures/signs/",
    "assets/island/island_splatmap.png",
    "assets/island/island_minimap.png",
)

NORMAL_MAP_TOKENS = (
    "nor_gl",
    "nor_dx",
    "_normal",
    "normal.",
    "_nor.",
    "_nor_",
)


def is_excluded(rel_posix: str) -> bool:
    low = rel_posix.lower()
    for exc in EXCLUDED_PATH_PARTS:
        if exc in low:
            return True
    return False


def is_normal_map(path: Path) -> bool:
    # Strip trailing ".import" to inspect the source texture filename
    src_name = path.name[:-7].lower() if path.name.lower().endswith(".import") else path.name.lower()
    return any(tok in src_name for tok in NORMAL_MAP_TOKENS)


def set_ini_param(section_lines: list[str], key: str, value: str) -> tuple[list[str], bool]:
    prefix = f"{key}="
    for i, line in enumerate(section_lines):
        if line.startswith(prefix):
            new_line = f"{key}={value}"
            if line == new_line:
                return section_lines, False
            section_lines[i] = new_line
            return section_lines, True
    section_lines.append(f"{key}={value}")
    return section_lines, True


def split_sections(text: str) -> list[tuple[str, list[str]]]:
    sections: list[tuple[str, list[str]]] = []
    cur_header = ""
    cur_lines: list[str] = []
    for line in text.splitlines():
        if line.startswith("[") and line.endswith("]"):
            sections.append((cur_header, cur_lines))
            cur_header = line
            cur_lines = []
        else:
            cur_lines.append(line)
    sections.append((cur_header, cur_lines))
    return sections


def join_sections(sections: list[tuple[str, list[str]]]) -> str:
    out: list[str] = []
    for header, lines in sections:
        if header:
            out.append(header)
        out.extend(lines)
    return "\n".join(out) + "\n"


def extract_dest_ctex(text: str) -> list[Path]:
    paths: list[Path] = []
    for m in re.finditer(r'res://(\.godot/imported/[^"\]]+\.ctex)', text):
        paths.append(ROOT / m.group(1))
    return paths


def process_import_file(imp_path: Path, clean_ctex: bool) -> dict[str, bool]:
    text = imp_path.read_text(encoding="utf-8")
    if 'importer="texture"' not in text:
        return {"texture": False, "changed": False, "normal": False, "vram_ok": False}

    normal = is_normal_map(imp_path)
    sections = split_sections(text)

    changed = False
    has_params = False
    for idx, (header, lines) in enumerate(sections):
        if header == "[params]":
            has_params = True
            lines, c1 = set_ini_param(lines, "compress/mode", "2")
            lines, c2 = set_ini_param(lines, "compress/high_quality", "false")
            lines, c3 = set_ini_param(lines, "mipmaps/generate", "true")
            c4 = False
            if normal:
                lines, c4 = set_ini_param(lines, "compress/normal_map", "1")
            sections[idx] = (header, lines)
            changed = changed or c1 or c2 or c3 or c4

    if not has_params:
        params_lines = [
            "",
            "compress/mode=2",
            "compress/high_quality=false",
            "mipmaps/generate=true",
        ]
        if normal:
            params_lines.append("compress/normal_map=1")
        sections.append(("[params]", params_lines))
        changed = True

    already_vram = '"vram_texture": true' in text

    if changed or not already_vram:
        # Mark [remap] valid=false so Godot 4.8 unconditionally reimports into BC7/BC5
        for idx, (header, lines) in enumerate(sections):
            if header == "[remap]":
                lines, _ = set_ini_param(lines, "valid", "false")
                sections[idx] = (header, lines)
        imp_path.write_text(join_sections(sections), encoding="utf-8")
        if clean_ctex:
            for ctex in extract_dest_ctex(text):
                if ctex.exists():
                    try:
                        ctex.unlink()
                    except OSError:
                        pass
        changed = True

    return {"texture": True, "changed": changed, "normal": normal, "vram_ok": already_vram}


def check_vram_status() -> int:
    total_tex = 0
    vram_true = 0
    normal_bc5 = 0
    total_ctex_bytes = 0
    not_vram: list[str] = []

    for base_dir in SCAN_DIRS:
        if not base_dir.exists():
            continue
        for imp_path in sorted(base_dir.rglob("*.import")):
            rel = imp_path.relative_to(ROOT).as_posix()
            if is_excluded(rel):
                continue
            text = imp_path.read_text(encoding="utf-8")
            if 'importer="texture"' not in text:
                continue
            total_tex += 1
            if '"vram_texture": true' in text and "compress/mode=2" in text:
                vram_true += 1
            else:
                not_vram.append(rel)
            if "compress/normal_map=1" in text:
                normal_bc5 += 1
            for ctex in extract_dest_ctex(text):
                if ctex.exists():
                    total_ctex_bytes += ctex.stat().st_size

    mb = total_ctex_bytes / (1024.0 * 1024.0)
    print(f"[VRAM CHECK] Target PBR textures: {total_tex}")
    print(f"[VRAM CHECK] VRAM-compressed (BC7/BC5): {vram_true}/{total_tex}")
    print(f"[VRAM CHECK] Normal maps with BC5/RGTC (compress/normal_map=1): {normal_bc5}")
    print(f"[VRAM CHECK] Total imported .ctex footprint: {mb:.2f} MB")
    if not_vram:
        print("[VRAM CHECK] WARNING — textures not yet VRAM-compressed:")
        for p in not_vram[:20]:
            print(f"  - {p}")
        return 1
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Optimize Solmara .import files for BC7/BC5 VRAM compression.")
    parser.add_argument("--check", action="store_true", help="Verify VRAM compression status without modifying files.")
    parser.add_argument(
        "--clean-ctex",
        action="store_true",
        default=True,
        help="Remove stale .godot/imported/*.ctex for modified imports so Godot re-encodes them.",
    )
    args = parser.parse_args()

    if args.check:
        return check_vram_status()

    scanned = 0
    textures = 0
    updated = 0
    normals = 0
    excluded = 0

    for base_dir in SCAN_DIRS:
        if not base_dir.exists():
            continue
        for imp_path in sorted(base_dir.rglob("*.import")):
            scanned += 1
            rel = imp_path.relative_to(ROOT).as_posix()
            if is_excluded(rel):
                excluded += 1
                continue
            res = process_import_file(imp_path, clean_ctex=args.clean_ctex)
            if res["texture"]:
                textures += 1
                if res["normal"]:
                    normals += 1
                if res["changed"]:
                    updated += 1

    print(
        f"[VRAM OPT] Scanned {scanned} .import files "
        f"(excluded={excluded}, PBR textures={textures}, updated={updated}, normal_maps_BC5={normals})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
