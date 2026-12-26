#!/usr/bin/env python3
"""
Generate the complete 3.6km x 3.6km Isla Solmara Open-World Modular Architectural,
Village, Harbor, Countryside & Iconic Landmark .glb Kit (20 sculpted binary glTF 2.0
models) plus 5 high-contrast dark-enamel island neon/harbor signage PNGs.
"""

from __future__ import annotations

import json
import math
import struct
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glb_builder import GlbBuilder, MATERIAL_LIBRARY, Vec3

ROOT = Path(__file__).resolve().parent.parent
OUT_MODELS = ROOT / "assets" / "models" / "generated_island"
OUT_SIGNS = ROOT / "assets" / "textures" / "signs"
FONTS_DIR = Path("C:/Windows/Fonts")

# Extend MATERIAL_LIBRARY in memory (without touching glb_builder.py) for new island materials
MATERIAL_LIBRARY.update({
    "mat_roof_terracotta": {"color": (0.70, 0.29, 0.17, 1.0), "rough": 0.78, "metal": 0.0},
    "mat_stucco_ochre": {"color": (0.88, 0.72, 0.44, 1.0), "rough": 0.80, "metal": 0.0},
    "mat_wood_weathered": {"color": (0.44, 0.36, 0.27, 1.0), "rough": 0.84, "metal": 0.0},
    "mat_roof_thatch": {"color": (0.62, 0.50, 0.30, 1.0), "rough": 0.92, "metal": 0.0, "double": True},
    "mat_corrugated": {"color": (0.48, 0.52, 0.55, 1.0), "rough": 0.52, "metal": 0.68},
    "mat_container": {"color": (0.86, 0.86, 0.87, 1.0), "rough": 0.48, "metal": 0.45},
    "mat_crane_red": {"color": (0.84, 0.26, 0.14, 1.0), "rough": 0.40, "metal": 0.55},
    "mat_tower_red": {"color": (0.88, 0.16, 0.14, 1.0), "rough": 0.38, "metal": 0.62},
    "mat_tower_white": {"color": (0.94, 0.94, 0.92, 1.0), "rough": 0.46, "metal": 0.15},
    "mat_beacon_red": {"color": (1.0, 0.12, 0.10, 1.0), "rough": 0.15, "metal": 0.0, "emissive": (1.0, 0.10, 0.08)},
    "mat_water_fountain": {"color": (0.14, 0.76, 0.80, 0.86), "rough": 0.06, "metal": 0.05, "emissive": (0.06, 0.42, 0.48), "alpha": "BLEND"},
    "mat_hull_blue": {"color": (0.16, 0.44, 0.58, 1.0), "rough": 0.52, "metal": 0.05},
    "mat_hull_red": {"color": (0.74, 0.20, 0.18, 1.0), "rough": 0.55, "metal": 0.05},
    "mat_helipad": {"color": (0.26, 0.28, 0.31, 1.0), "rough": 0.82, "metal": 0.0},
    "mat_lighthouse_beacon": {"color": (1.0, 0.96, 0.82, 1.0), "rough": 0.10, "metal": 0.0, "emissive": (1.0, 0.94, 0.72)},
})


def load_font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        ["bahnschrift.ttf", "arialbd.ttf", "corbelb.ttf", "calibrib.ttf", "segoeuib.ttf"]
        if bold
        else ["bahnschrift.ttf", "corbel.ttf", "arial.ttf", "calibri.ttf"]
    )
    for name in candidates:
        p = FONTS_DIR / name
        if p.exists():
            try:
                return ImageFont.truetype(str(p), size=size)
            except Exception:
                pass
    return ImageFont.load_default()


# ============================================================================
# SHARED ARCHITECTURAL GEOMETRY HELPERS
# ============================================================================

def add_window_all_sides(
    b: GlbBuilder,
    hx: float,
    hz: float,
    y0: float,
    y1: float,
    margin_x: float,
    margin_z: float,
    cols_x: float,
    cols_z: float,
    rows: float = 1.0,
    inset: float = 0.06,
    mat: str = "mat_window_parallax",
) -> None:
    """Places room-UV-mapped parallax window bands cleanly on all 4 facades (+/-X and +/-Z)."""
    # +X (facing East: bl=+Z, br=-Z)
    b.add_quad_oriented(mat, (hx + inset, y0, hz - margin_z), (hx + inset, y0, -hz + margin_z), (hx + inset, y1, -hz + margin_z), (hx + inset, y1, hz - margin_z), uv_rect=(0.0, 0.0, cols_z, rows))
    # -X (facing West: bl=-Z, br=+Z)
    b.add_quad_oriented(mat, (-hx - inset, y0, -hz + margin_z), (-hx - inset, y0, hz - margin_z), (-hx - inset, y1, hz - margin_z), (-hx - inset, y1, -hz + margin_z), uv_rect=(0.0, 0.0, cols_z, rows))
    # +Z (facing South: bl=-X, br=+X)
    b.add_quad_oriented(mat, (-hx + margin_x, y0, hz + inset), (hx - margin_x, y0, hz + inset), (hx - margin_x, y1, hz + inset), (-hx + margin_x, y1, hz + inset), uv_rect=(0.0, 0.0, cols_x, rows))
    # -Z (facing North: bl=+X, br=-X)
    b.add_quad_oriented(mat, (hx - margin_x, y0, -hz - inset), (-hx + margin_x, y0, -hz - inset), (-hx + margin_x, y1, -hz - inset), (hx - margin_x, y1, -hz - inset), uv_rect=(0.0, 0.0, cols_x, rows))


def add_gable_roof(
    b: GlbBuilder,
    x0: float,
    x1: float,
    z0: float,
    z1: float,
    y_eave: float,
    ridge_h: float,
    overhang: float = 0.55,
    ridge_along_z: bool = True,
    roof_mat: str = "mat_roof_terracotta",
    gable_mat: str = "mat_stucco_cream",
    trim_mat: str = "mat_wood_teak",
) -> None:
    """Adds a genuine 3D pitched gable roof with overhanging eaves, thick fascia edge, rafters & closed gables."""
    ox0, ox1 = x0 - overhang, x1 + overhang
    oz0, oz1 = z0 - overhang, z1 + overhang
    y_top = y_eave + ridge_h
    th = 0.16

    if ridge_along_z:
        xm = 0.5 * (x0 + x1)
        # +X slope top & underside
        b.add_quad_oriented(roof_mat, (ox1, y_eave + th, oz1), (ox1, y_eave + th, oz0), (xm, y_top + th, oz0), (xm, y_top + th, oz1), uv_scale=0.55)
        b.add_quad_oriented(trim_mat, (xm, y_top, oz1), (xm, y_top, oz0), (ox1, y_eave, oz0), (ox1, y_eave, oz1), uv_scale=0.55)
        # -X slope top & underside
        b.add_quad_oriented(roof_mat, (xm, y_top + th, oz1), (xm, y_top + th, oz0), (ox0, y_eave + th, oz0), (ox0, y_eave + th, oz1), uv_scale=0.55)
        b.add_quad_oriented(trim_mat, (ox0, y_eave, oz1), (ox0, y_eave, oz0), (xm, y_top, oz0), (xm, y_top, oz1), uv_scale=0.55)
        # Fascia edge lips (+X and -X)
        b.add_box(trim_mat, ox1 - 0.06, y_eave - 0.04, oz0, ox1 + 0.04, y_eave + th, oz1)
        b.add_box(trim_mat, ox0 - 0.04, y_eave - 0.04, oz0, ox0 + 0.06, y_eave + th, oz1)
        # Ridge tile beam
        b.add_box(roof_mat, xm - 0.16, y_top + th - 0.02, oz0 - 0.04, xm + 0.16, y_top + th + 0.14, oz1 + 0.04, uv_scale=0.7)
        # Triangular stucco gable walls at z0 (-Z) and z1 (+Z)
        b.add_tri(gable_mat, (x0, y_eave, z1), (x1, y_eave, z1), (xm, y_top, z1), uv_scale=0.33)
        b.add_tri(gable_mat, (x1, y_eave, z0), (x0, y_eave, z0), (xm, y_top, z0), uv_scale=0.33)
        # Exposed carved wooden rafter tails along eaves
        n_raf = max(4, int((z1 - z0) / 1.1))
        for i in range(n_raf + 1):
            zr = z0 + (z1 - z0) * (i / n_raf)
            b.add_box(trim_mat, ox0 + 0.05, y_eave - 0.08, zr - 0.045, x0 + 0.1, y_eave + 0.04, zr + 0.045)
            b.add_box(trim_mat, x1 - 0.1, y_eave - 0.08, zr - 0.045, ox1 - 0.05, y_eave + 0.04, zr + 0.045)
    else:
        zm = 0.5 * (z0 + z1)
        # +Z slope
        b.add_quad_oriented(roof_mat, (ox0, y_eave + th, oz1), (ox1, y_eave + th, oz1), (ox1, y_top + th, zm), (ox0, y_top + th, zm), uv_scale=0.55)
        b.add_quad_oriented(trim_mat, (ox0, y_top, zm), (ox1, y_top, zm), (ox1, y_eave, oz1), (ox0, y_eave, oz1), uv_scale=0.55)
        # -Z slope
        b.add_quad_oriented(roof_mat, (ox1, y_eave + th, oz0), (ox0, y_eave + th, oz0), (ox0, y_top + th, zm), (ox1, y_top + th, zm), uv_scale=0.55)
        b.add_quad_oriented(trim_mat, (ox1, y_top, zm), (ox0, y_top, zm), (ox0, y_eave, oz0), (ox1, y_eave, oz0), uv_scale=0.55)
        # Fascia edge lips
        b.add_box(trim_mat, ox0, y_eave - 0.04, oz1 - 0.06, ox1, y_eave + th, oz1 + 0.04)
        b.add_box(trim_mat, ox0, y_eave - 0.04, oz0 - 0.04, ox1, y_eave + th, oz0 + 0.06)
        b.add_box(roof_mat, ox0 - 0.04, y_top + th - 0.02, zm - 0.16, ox1 + 0.04, y_top + th + 0.14, zm + 0.16, uv_scale=0.7)
        # Triangular gables at x1 (+X) and x0 (-X)
        b.add_tri(gable_mat, (x1, y_eave, z1), (x1, y_eave, z0), (x1, y_top, zm), uv_scale=0.33)
        b.add_tri(gable_mat, (x0, y_eave, z0), (x0, y_eave, z1), (x0, y_top, zm), uv_scale=0.33)


def add_hipped_roof(
    b: GlbBuilder,
    x0: float,
    x1: float,
    z0: float,
    z1: float,
    y_eave: float,
    ridge_h: float,
    overhang: float = 0.50,
    roof_mat: str = "mat_roof_terracotta",
    trim_mat: str = "mat_wood_teak",
) -> None:
    """Adds a Mediterranean 4-slope hipped terracotta roof with overhanging eaves."""
    ox0, ox1 = x0 - overhang, x1 + overhang
    oz0, oz1 = z0 - overhang, z1 + overhang
    dx, dz = ox1 - ox0, oz1 - oz0
    y_top = y_eave + ridge_h
    th = 0.15

    # Determine ridge endpoints (shorter axis collapses to ridge center)
    if dz >= dx:
        xm = 0.5 * (ox0 + ox1)
        inset = min(dx * 0.45, dz * 0.35)
        r0 = (xm, y_top + th, oz0 + inset)
        r1 = (xm, y_top + th, oz1 - inset)
        # +X slope, -X slope, +Z hip triangle, -Z hip triangle
        b.add_quad_oriented(roof_mat, (ox1, y_eave + th, oz1), (ox1, y_eave + th, oz0), r0, r1, uv_scale=0.55)
        b.add_quad_oriented(roof_mat, (ox0, y_eave + th, oz0), (ox0, y_eave + th, oz1), r1, r0, uv_scale=0.55)
        b.add_tri(roof_mat, (ox0, y_eave + th, oz1), (ox1, y_eave + th, oz1), r1, uv_scale=0.55)
        b.add_tri(roof_mat, (ox1, y_eave + th, oz0), (ox0, y_eave + th, oz0), r0, uv_scale=0.55)
    else:
        zm = 0.5 * (oz0 + oz1)
        inset = min(dz * 0.45, dx * 0.35)
        r0 = (ox0 + inset, y_top + th, zm)
        r1 = (ox1 - inset, y_top + th, zm)
        b.add_quad_oriented(roof_mat, (ox0, y_eave + th, oz1), (ox1, y_eave + th, oz1), r1, r0, uv_scale=0.55)
        b.add_quad_oriented(roof_mat, (ox1, y_eave + th, oz0), (ox0, y_eave + th, oz0), r0, r1, uv_scale=0.55)
        b.add_tri(roof_mat, (ox1, y_eave + th, oz1), (ox1, y_eave + th, oz0), r1, uv_scale=0.55)
        b.add_tri(roof_mat, (ox0, y_eave + th, oz0), (ox0, y_eave + th, oz1), r0, uv_scale=0.55)

    # Eaves fascia & underside soffit box
    b.add_box(trim_mat, ox0, y_eave - 0.05, oz0, ox1, y_eave + th, oz1, uv_scale=0.5)


def add_shuttered_window_side(
    b: GlbBuilder,
    face: str,
    coord_wall: float,
    u_center: float,
    y_bot: float,
    w: float,
    h: float,
    shutter_mat: str = "mat_stucco_teal",
    frame_mat: str = "mat_wood_teak",
    sill_mat: str = "mat_limestone",
) -> None:
    """Adds a projecting sill, timber frame, parallax window pane, and flanking wooden shutters on +/-X or +/-Z."""
    hw = w * 0.5
    sw = min(0.55, w * 0.42)
    if face == "px":
        b.add_recessed_window_px(coord_wall, u_center, y_bot, w, h, depth=0.28, frame_mat=frame_mat, sill_mat=sill_mat, mullion_v=1, mullion_h=1)
        b.add_box(shutter_mat, coord_wall, y_bot + 0.04, u_center + hw + 0.04, coord_wall + 0.08, y_bot + h - 0.04, u_center + hw + 0.04 + sw)
        b.add_box(shutter_mat, coord_wall, y_bot + 0.04, u_center - hw - 0.04 - sw, coord_wall + 0.08, y_bot + h - 0.04, u_center - hw - 0.04)
    elif face == "nx":
        x = coord_wall
        b.add_box(sill_mat, x - 0.16, y_bot - 0.10, u_center - hw - 0.10, x + 0.04, y_bot + 0.02, u_center + hw + 0.10)
        b.add_box(frame_mat, x - 0.09, y_bot, u_center - hw - 0.05, x + 0.02, y_bot + h, u_center + hw + 0.05)
        b.add_quad_oriented("mat_window_parallax", (x - 0.10, y_bot + 0.04, u_center - hw), (x - 0.10, y_bot + 0.04, u_center + hw), (x - 0.10, y_bot + h - 0.04, u_center + hw), (x - 0.10, y_bot + h - 0.04, u_center - hw), uv_rect=(0.0, 0.0, 1.0, 1.0))
        b.add_box(shutter_mat, x - 0.08, y_bot + 0.04, u_center + hw + 0.04, x, y_bot + h - 0.04, u_center + hw + 0.04 + sw)
        b.add_box(shutter_mat, x - 0.08, y_bot + 0.04, u_center - hw - 0.04 - sw, x, y_bot + h - 0.04, u_center - hw - 0.04)
    elif face == "pz":
        z = coord_wall
        b.add_box(sill_mat, u_center - hw - 0.10, y_bot - 0.10, z - 0.04, u_center + hw + 0.10, y_bot + 0.02, z + 0.16)
        b.add_box(frame_mat, u_center - hw - 0.05, y_bot, z - 0.02, u_center + hw + 0.05, y_bot + h, z + 0.09)
        b.add_quad_oriented("mat_window_parallax", (u_center - hw, y_bot + 0.04, z + 0.10), (u_center + hw, y_bot + 0.04, z + 0.10), (u_center + hw, y_bot + h - 0.04, z + 0.10), (u_center - hw, y_bot + h - 0.04, z + 0.10), uv_rect=(0.0, 0.0, 1.0, 1.0))
        b.add_box(shutter_mat, u_center - hw - 0.04 - sw, y_bot + 0.04, z, u_center - hw - 0.04, y_bot + h - 0.04, z + 0.08)
        b.add_box(shutter_mat, u_center + hw + 0.04, y_bot + 0.04, z, u_center + hw + 0.04 + sw, y_bot + h - 0.04, z + 0.08)
    elif face == "nz":
        z = coord_wall
        b.add_box(sill_mat, u_center - hw - 0.10, y_bot - 0.10, z - 0.16, u_center + hw + 0.10, y_bot + 0.02, z + 0.04)
        b.add_box(frame_mat, u_center - hw - 0.05, y_bot, z - 0.09, u_center + hw + 0.05, y_bot + h, z + 0.02)
        b.add_quad_oriented("mat_window_parallax", (u_center + hw, y_bot + 0.04, z - 0.10), (u_center - hw, y_bot + 0.04, z - 0.10), (u_center - hw, y_bot + h - 0.04, z - 0.10), (u_center + hw, y_bot + h - 0.04, z - 0.10), uv_rect=(0.0, 0.0, 1.0, 1.0))
        b.add_box(shutter_mat, u_center - hw - 0.04 - sw, y_bot + 0.04, z - 0.08, u_center - hw - 0.04, y_bot + h - 0.04, z)
        b.add_box(shutter_mat, u_center + hw + 0.04, y_bot + 0.04, z - 0.08, u_center + hw + 0.04 + sw, y_bot + h - 0.04, z)


# ============================================================================
# GROUP 1 — DOWNTOWN FINANCIAL & COASTAL SKYSCRAPERS (DISTRITO CENTRAL)
# ============================================================================

def build_skyscraper_artdeco_tall() -> dict:
    """96m tiered tropical Art Deco setback skyscraper (28m x 28m base) with fluted ribs & neon crown."""
    b = GlbBuilder("skyscraper_artdeco_tall")

    # Grounding foundation skirt (-3.2..0m) + monumental limestone podium (0..8m)
    b.add_box("mat_limestone", -14.2, -3.2, -14.2, 14.2, 8.2, 14.2, uv_scale=0.25)
    # Grand recessed bronze lobby portals on +X and +Z
    b.add_curved_canopy_px("mat_stucco_cream", "mat_trim_brass", "mat_soffit_warm", 14.2, -5.2, 5.2, 5.8, 6.7, proj=2.8, corner_r=1.1, segs=8)
    b.add_quad_oriented("mat_window_parallax", (14.26, 0.3, 5.0), (14.26, 0.3, -5.0), (14.26, 5.7, -5.0), (14.26, 5.7, 5.0), uv_rect=(0.0, 0.0, 3.0, 1.0))
    for zd in (-5.0, -2.5, 0.0, 2.5, 5.0):
        b.add_box("mat_trim_brass", 14.15, 0.0, zd - 0.14, 14.45, 5.8, zd + 0.14)
    # +Z secondary grand lobby portal
    b.add_quad_oriented("mat_window_parallax", (-4.8, 0.3, 14.26), (4.8, 0.3, 14.26), (4.8, 5.7, 14.26), (-4.8, 5.7, 14.26), uv_rect=(0.0, 0.0, 3.0, 1.0))
    b.add_box("mat_trim_brass", -5.2, 5.7, 14.1, 5.2, 6.4, 16.4)
    b.add_quad_oriented("mat_soffit_warm", (-4.8, 5.68, 16.1), (4.8, 5.68, 16.1), (4.8, 5.68, 14.3), (-4.8, 5.68, 14.3))

    # 3 Major Setback Tiers: (half_w, y0, y1, wall_mat, rib_count, cols)
    tiers = [
        (14.0, 8.0, 48.0, "mat_stucco_cream", 5, 7.0),
        (10.5, 48.0, 70.0, "mat_stucco_cream", 4, 5.0),
        (7.0, 70.0, 83.0, "mat_stucco_teal", 3, 3.0),
    ]
    for hw, y0, y1, wmat, n_ribs, cols in tiers:
        # Recessed glass core slightly inside outer fluted limestone shell
        b.add_box(wmat, -hw + 0.45, y0, -hw + 0.45, hw - 0.45, y1, hw - 0.45, uv_scale=0.18)
        # Corner monumental Art Deco fluted corner piers
        for sx in (-1, 1):
            for sz in (-1, 1):
                b.add_box("mat_limestone", sx * hw - 1.55, y0, sz * hw - 1.55, sx * hw + 0.35, y1 + 1.4, sz * hw + 0.35, uv_scale=0.22)
        # Vertical projecting fluted limestone ribs along all 4 faces
        for i in range(n_ribs):
            u = -hw + 3.2 + (2.0 * (hw - 3.2)) * (i / max(1, n_ribs - 1))
            b.add_box("mat_stucco_cream", hw - 0.45, y0, u - 0.42, hw + 0.28, y1 + 0.85, u + 0.42, uv_scale=0.24)
            b.add_box("mat_stucco_cream", -hw - 0.28, y0, u - 0.42, -hw + 0.45, y1 + 0.85, u + 0.42, uv_scale=0.24)
            b.add_box("mat_stucco_cream", u - 0.42, y0, hw - 0.45, u + 0.42, y1 + 0.85, hw + 0.28, uv_scale=0.24)
            b.add_box("mat_stucco_cream", u - 0.42, y0, -hw - 0.28, u + 0.42, y1 + 0.85, -hw + 0.45, uv_scale=0.24)

        # Horizontal bronze spandrel belts + deeply recessed parallax room strips every 4.0m
        n_floors = int((y1 - y0) / 4.0)
        for fl in range(n_floors):
            fy = y0 + fl * 4.0
            b.add_box("mat_trim_bronze", -hw - 0.08, fy, -hw - 0.08, hw + 0.08, fy + 0.95, hw + 0.08)
            add_window_all_sides(b, hw - 0.35, hw - 0.35, fy + 1.0, fy + 3.9, 1.5, 1.5, cols, cols, 1.0, inset=0.05)

        # Stepped Art Deco setback cornice cap
        b.add_box("mat_limestone", -hw - 0.55, y1 - 0.35, -hw - 0.55, hw + 0.55, y1 + 0.55, hw + 0.55, uv_scale=0.25)

    # Stepped Ziggurat Pinnacle Crown (Y = 83..90m) + Chrome Spire to 96m + Aviation Beacon!
    b.add_box("mat_stucco_cream", -4.6, 83.0, -4.6, 4.6, 87.2, 4.6, uv_scale=0.25)
    b.add_box("mat_trim_brass", -2.6, 87.2, -2.6, 2.6, 90.0, 2.6)
    b.add_cylinder_y("mat_trim_chrome", 0.0, 0.0, 90.0, 96.0, 0.42, 0.07, segs=10)
    b.add_sphere("mat_beacon_red", (0.0, 96.2, 0.0), 0.38, 0.38, 0.38, stacks=6, slices=8)

    # Iconic Glowing Cyan & Coral Neon Crown Bands wrapping the setbacks!
    for yy, r, nmat in [(48.6, 14.65, "mat_neon_gold"), (70.6, 11.15, "mat_neon_cyan"), (83.6, 7.65, "mat_neon_coral"), (87.4, 4.82, "mat_neon_cyan")]:
        pts = [(r, yy, -r), (r, yy, r), (-r, yy, r), (-r, yy, -r), (r, yy, -r)]
        b.add_tube(nmat, pts, radius=0.18, segs=6)
    # Vertical glowing neon crown fins on all 4 centerlines
    for (fx, fz) in [(7.25, 0.0), (-7.25, 0.0), (0.0, 7.25), (0.0, -7.25)]:
        b.add_tube("mat_neon_coral", [(fx, 70.5, fz), (fx, 86.5, fz)], radius=0.16, segs=6)

    return b.export_glb(OUT_MODELS / "skyscraper_artdeco_tall.glb")


def build_skyscraper_glass_curved() -> dict:
    """78m sleek tropical curved-corner glass-curtain financial tower (32m x 24m) with helipad & gold neon."""
    b = GlbBuilder("skyscraper_glass_curved")
    HX, HZ = 12.0, 16.0  # 24m along X, 32m along Z
    CR = 3.2

    # Grounding plinth (-3.2..0.2m) + Double-height Recessed Glass Atrium Lobby (0..7.6m)
    b.add_box("mat_limestone", -HX, -3.2, -HZ, HX, 0.3, HZ, uv_scale=0.25)
    # Recessed lobby glass core
    b.add_box("mat_glass_dark", -HX + 2.2, 0.3, -HZ + 2.2, HX - 2.2, 7.6, HZ - 2.2)
    add_window_all_sides(b, HX - 2.15, HZ - 2.15, 0.5, 7.4, 0.4, 0.4, 6.0, 8.0, 2.0, inset=0.04)
    # Perimeter structural chrome-trimmed lobby columns & warm atrium ceiling soffit
    for sx in (-1, 1):
        for zc in (-13.0, -6.5, 0.0, 6.5, 13.0):
            b.add_cylinder_y("mat_stucco_cream", sx * (HX - 0.8), zc, 0.2, 7.6, 0.55, 0.55, segs=10)
    b.add_quad_oriented("mat_soffit_warm", (-HX + 0.5, 7.52, -HZ + 0.5), (HX - 0.5, 7.52, -HZ + 0.5), (HX - 0.5, 7.52, HZ - 0.5), (-HX + 0.5, 7.52, HZ - 0.5))

    # Main 18-story Curved-Corner Curtain Wall Shaft (Y = 7.6..72.4m)
    H_SHAFT = 72.4
    b.add_box("mat_concrete_dark", -HX + CR, 7.6, -HZ + 0.35, HX - CR, H_SHAFT, HZ - 0.35, faces="px,nx,pz,nz,py")
    b.add_box("mat_concrete_dark", -HX + 0.35, 7.6, -HZ + CR, HX - 0.35, H_SHAFT, HZ - CR, faces="px,nx,pz,nz,py")
    # Rounded glass & structural corners
    for sx, sz, a0 in [(1, 1, 0.0), (-1, 1, math.pi * 0.5), (-1, -1, math.pi), (1, -1, -math.pi * 0.5)]:
        cx, cz = sx * (HX - CR), sz * (HZ - CR)
        b.add_cylinder_y("mat_window_parallax", cx, cz, 7.6, H_SHAFT, CR - 0.25, CR - 0.25, segs=6, cap_bottom=False, cap_top=True, uv_scale=0.28, angle_start=a0, angle_span=math.pi * 0.5)

    # Sweeping white horizontal floor-slab balconies + parallax curtain glass per story (3.6m/floor)
    n_floors = 18
    for fl in range(n_floors):
        fy = 7.6 + fl * 3.6
        # Horizontal floor slab projecting +0.85m
        b.add_box("mat_stucco_cream", -HX - 0.75, fy - 0.22, -HZ + CR, HX + 0.75, fy + 0.16, HZ - CR, uv_scale=0.35)
        b.add_box("mat_stucco_cream", -HX + CR, fy - 0.22, -HZ - 0.75, HX - CR, fy + 0.16, HZ + 0.75, uv_scale=0.35)
        for sx, sz, a0 in [(1, 1, 0.0), (-1, 1, math.pi * 0.5), (-1, -1, math.pi), (1, -1, -math.pi * 0.5)]:
            b.add_cylinder_y("mat_stucco_cream", sx * (HX - CR), sz * (HZ - CR), fy - 0.22, fy + 0.16, CR + 0.75, CR + 0.75, segs=6, angle_start=a0, angle_span=math.pi * 0.5)
        # Reflective parallax curtain-wall window band on flat sides
        add_window_all_sides(b, HX - 0.25, HZ - 0.25, fy + 0.18, fy + 3.36, CR, CR, 5.0, 7.0, 1.0, inset=0.05)

    # Vertical sleek brushed-chrome mullion fins on front & rear facades
    for zf in (-11.0, -5.5, 0.0, 5.5, 11.0):
        b.add_box("mat_trim_chrome", HX - 0.25, 7.6, zf - 0.12, HX + 0.30, H_SHAFT + 0.4, zf + 0.12)
        b.add_box("mat_trim_chrome", -HX - 0.30, 7.6, zf - 0.12, -HX + 0.25, H_SHAFT + 0.4, zf + 0.12)

    # Penthouse Crown (Y = 72.4..77.6m) + Rooftop Helipad Deck & Gold Neon Strip!
    b.add_box("mat_stucco_cream", -HX + 2.2, H_SHAFT, -HZ + 3.0, HX - 2.2, 77.6, HZ - 3.0, uv_scale=0.25)
    add_window_all_sides(b, HX - 2.15, HZ - 2.95, 73.2, 76.8, 0.8, 0.8, 4.0, 5.0, 1.0, inset=0.05)
    # Rooftop helipad pad + crisp yellow-gold 'H' & landing circle
    b.add_cylinder_y("mat_helipad", 0.0, 0.0, 77.6, 78.05, 7.6, 7.6, segs=20)
    b.add_cylinder_y("mat_neon_gold", 0.0, 0.0, 78.05, 78.10, 6.2, 6.2, segs=20)
    b.add_cylinder_y("mat_helipad", 0.0, 0.0, 78.06, 78.12, 5.7, 5.7, segs=20)
    # Crisp 'H' bars on helipad
    b.add_box("mat_neon_gold", -2.4, 78.08, -2.8, -1.7, 78.15, 2.8)
    b.add_box("mat_neon_gold", 1.7, 78.08, -2.8, 2.4, 78.15, 2.8)
    b.add_box("mat_neon_gold", -2.0, 78.08, -0.38, 2.0, 78.15, 0.38)

    # Warm gold rooftop neon crown strip + corner red beacons
    pts_g = [(HX + 0.8, 72.6, -HZ + CR), (HX + 0.8, 72.6, HZ - CR), (-HX - 0.8, 72.6, HZ - CR), (-HX - 0.8, 72.6, -HZ + CR), (HX + 0.8, 72.6, -HZ + CR)]
    b.add_tube("mat_neon_gold", pts_g, radius=0.18, segs=6)
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.add_sphere("mat_beacon_red", (sx * (HX - 2.4), 78.1, sz * (HZ - 3.2)), 0.32, 0.32, 0.32, stacks=6, slices=8)

    return b.export_glb(OUT_MODELS / "skyscraper_glass_curved.glb")


def build_skyscraper_hotel_twin() -> dict:
    """64m stepped coastal resort twin-wing high-rise (36m x 22m) with skybridge, rooftop pool & neon truss."""
    b = GlbBuilder("skyscraper_hotel_twin")
    HX, HZ = 11.0, 18.0  # 22m deep along X, 36m wide along Z

    # Shared Coastal Resort Podium (Y = -3.0..12.0m) + Curved Entrance Marquee & Rooftop Pool Deck!
    b.add_box("mat_limestone", -HX, -3.0, -HZ, HX, 2.2, HZ, uv_scale=0.3)
    b.add_box("mat_stucco_cream", -HX, 2.2, -HZ, HX, 12.0, HZ, uv_scale=0.25)
    b.add_curved_canopy_px("mat_stucco_cream", "mat_trim_chrome", "mat_soffit_warm", HX, -6.5, 6.5, 4.6, 5.5, proj=3.0, corner_r=1.2, segs=8)
    add_window_all_sides(b, HX, HZ, 2.8, 10.8, 2.2, 2.2, 5.0, 8.0, 2.0, inset=0.06)
    # Glowing turquoise rooftop resort pool between the twin wings at Y=12.0m!
    b.add_box("mat_limestone", -6.8, 12.0, -5.0, 7.6, 12.6, 5.0, uv_scale=0.5)
    b.add_quad_oriented("mat_water_fountain", (-6.0, 12.62, 4.2), (6.8, 12.62, 4.2), (6.8, 12.62, -4.2), (-6.0, 12.62, -4.2))

    # Twin Stepped Ocean-View Resort Wings (Left Z=-17.5..-4.5, Right Z=+4.5..+17.5, Y=12..58m)
    for sign_z in (-1, 1):
        z0 = sign_z * 4.5
        z1 = sign_z * 17.5
        za, zb = min(z0, z1), max(z0, z1)
        zm = 0.5 * (za + zb)
        wing_h = 58.0 if sign_z > 0 else 54.0

        b.add_box("mat_stucco_coral", -HX + 1.0, 12.0, za, HX - 1.0, wing_h, zb, uv_scale=0.24)
        # Vertical pastel cream Art Deco stucco fins framing oceanfront +X facade
        for zf in (za + 0.5, zm, zb - 0.5):
            b.add_box("mat_stucco_cream", HX - 1.0, 12.0, zf - 0.45, HX + 0.65, wing_h + 2.4, zf + 0.45, uv_scale=0.3)

        # Cantilevered oceanfront balconies & parallax rooms every 3.8m
        n_fl = int((wing_h - 12.0) / 3.8)
        for fl in range(n_fl):
            fy = 12.4 + fl * 3.8
            # Balconies on +X oceanfront and -X city side
            b.add_box("mat_stucco_cream", HX - 1.0, fy - 0.22, za + 0.3, HX + 1.25, fy + 0.08, zb - 0.3, uv_scale=0.35)
            b.add_box("mat_trim_bronze", HX + 1.15, fy + 0.96, za + 0.35, HX + 1.25, fy + 1.06, zb - 0.35)
            b.add_quad_oriented("mat_glass_balcony", (HX + 1.20, fy + 0.08, zb - 0.35), (HX + 1.20, fy + 0.08, za + 0.35), (HX + 1.20, fy + 0.96, za + 0.35), (HX + 1.20, fy + 0.96, zb - 0.35), uv_rect=(0.0, 0.0, 3.0, 1.0))
            # Parallax hotel suites (+X, -X, outer Z end)
            b.add_quad_oriented("mat_window_parallax", (HX - 0.94, fy + 0.15, zb - 0.8), (HX - 0.94, fy + 0.15, za + 0.8), (HX - 0.94, fy + 3.25, za + 0.8), (HX - 0.94, fy + 3.25, zb - 0.8), uv_rect=(0.0, 0.0, 4.0, 1.0))
            b.add_quad_oriented("mat_window_parallax", (-HX + 0.94, fy + 0.15, za + 0.8), (-HX + 0.94, fy + 0.15, zb - 0.8), (-HX + 0.94, fy + 3.25, zb - 0.8), (-HX + 0.94, fy + 3.25, za + 0.8), uv_rect=(0.0, 0.0, 4.0, 1.0))

        # Stepped wing crown penthouse + neon edge trim
        b.add_box("mat_stucco_cream", -HX + 2.8, wing_h, za + 1.6, HX - 2.8, wing_h + 4.2, zb - 1.6, uv_scale=0.3)
        b.add_tube("mat_neon_coral", [(HX + 0.68, wing_h + 0.2, za), (HX + 0.68, wing_h + 0.2, zb)], radius=0.16, segs=6)
        b.add_tube("mat_neon_cyan", [(HX - 2.6, wing_h + 4.3, za + 1.6), (HX - 2.6, wing_h + 4.3, zb - 1.6)], radius=0.14, segs=6)

    # Glazed Coastal Skybridge linking the twin wings (Y = 34..40m, Z = -4.5..+4.5)
    b.add_box("mat_stucco_cream", -5.2, 34.0, -4.6, 6.2, 34.8, 4.6)
    b.add_box("mat_stucco_cream", -5.2, 39.4, -4.6, 6.2, 40.2, 4.6)
    b.add_quad_oriented("mat_window_parallax", (6.22, 34.8, 4.5), (6.22, 34.8, -4.5), (6.22, 39.4, -4.5), (6.22, 39.4, 4.5), uv_rect=(0.0, 0.0, 3.0, 1.0))
    b.add_quad_oriented("mat_window_parallax", (-5.22, 34.8, -4.5), (-5.22, 34.8, 4.5), (-5.22, 39.4, 4.5), (-5.22, 39.4, -4.5), uv_rect=(0.0, 0.0, 3.0, 1.0))
    b.add_tube("mat_neon_cyan", [(6.30, 34.4, -4.5), (6.30, 34.4, 4.5)], radius=0.12, segs=6)

    # Rooftop Steel Neon Truss Signboard Frame crowning taller right wing (Y = 58..64m, ready for SOLMARA TOWER!)
    b.add_box("mat_iron_dark", 6.8, 58.0, 6.5, 7.3, 64.0, 6.9)
    b.add_box("mat_iron_dark", 6.8, 58.0, 15.1, 7.3, 64.0, 15.5)
    b.add_tube("mat_iron_dark", [(7.0, 63.2, 6.7), (4.2, 58.0, 6.7)], radius=0.14, segs=6)
    b.add_tube("mat_iron_dark", [(7.0, 63.2, 15.3), (4.2, 58.0, 15.3)], radius=0.14, segs=6)
    b.add_quad_oriented("mat_sign_face", (7.38, 58.8, 15.4), (7.38, 58.8, 6.6), (7.38, 63.6, 6.6), (7.38, 63.6, 15.4), uv_rect=(0.0, 0.0, 1.0, 1.0))

    return b.export_glb(OUT_MODELS / "skyscraper_hotel_twin.glb")


def build_midrise_city_block_a() -> dict:
    """26m 6-story corner mixed-use Art Deco city block (24m x 20m) with arcade, awnings, balconies & rooftop tank."""
    b = GlbBuilder("midrise_city_block_a")
    HX, HZ = 10.0, 12.0  # 20m along X, 24m along Z
    H = 24.4

    # Grounding plinth (-2.6..0.9m) & recessed shopfront ground floor
    b.add_box("mat_limestone", -HX, -2.6, -HZ, HX, 0.9, HZ, uv_scale=0.35)
    b.add_box("mat_stucco_cream", -HX, 0.9, -HZ, HX - 0.4, H, HZ, uv_scale=0.28, faces="nx,py,pz,nz")
    b.add_box("mat_roof_tar", -HX + 0.4, H - 0.1, -HZ + 0.4, HX - 0.4, H + 0.06, HZ - 0.4)

    # Perforated +X front facade with 4 storefront bays + 5 upper stories
    openings = []
    for zc in (-8.4, -2.8, 2.8, 8.4):
        openings.append((zc - 2.0, zc + 2.0, 0.9, 4.1))
    floor_ys = [5.2, 9.0, 12.8, 16.6, 20.4]
    for fy in floor_ys:
        for zc in (-8.4, -2.8, 2.8, 8.4):
            openings.append((zc - 1.3, zc + 1.3, fy + 0.3, fy + 2.7))
    b.add_perforated_wall_px("mat_stucco_cream", HX, 0.9, H, -HZ, HZ, openings, uv_scale=0.28)

    # Ground-floor recessed shopfront windows + sloped teal striped awnings!
    for zc in (-8.4, -2.8, 2.8, 8.4):
        b.add_recessed_window_px(HX, zc, 0.9, 4.0, 3.2, depth=0.40, frame_mat="mat_trim_brass", mullion_v=2, mullion_h=1, room_cols=2.0)
        b.add_quad_oriented("mat_awning_stripe_teal", (HX + 1.65, 2.95, zc + 2.15), (HX + 1.65, 2.95, zc - 2.15), (HX + 0.02, 4.05, zc - 2.15), (HX + 0.02, 4.05, zc + 2.15), uv_rect=(0.0, 0.0, 2.0, 1.0))
        b.add_quad_oriented("mat_awning_stripe_teal", (HX + 1.65, 2.65, zc + 2.15), (HX + 1.65, 2.65, zc - 2.15), (HX + 1.65, 2.95, zc - 2.15), (HX + 1.65, 2.95, zc + 2.15), uv_rect=(0.0, 0.0, 2.0, 0.2))

    # Upper floors recessed windows, eyebrows, corner balconies & side elevation windows!
    for fy in floor_ys:
        b.add_box("mat_stucco_teal", HX - 0.05, fy - 0.14, -HZ - 0.08, HX + 0.42, fy + 0.12, HZ + 0.08, uv_scale=0.45)
        for zc in (-8.4, -2.8, 2.8, 8.4):
            b.add_recessed_window_px(HX, zc, fy + 0.3, 2.6, 2.4, depth=0.36, frame_mat="mat_trim_bronze", mullion_v=1, mullion_h=1, add_eyebrow=True, eyebrow_proj=0.52)
        b.add_balcony_px(HX, -4.4, 4.4, fy + 0.12, proj=1.15, rail_h=0.98, slab_mat="mat_limestone", rail_mat="mat_iron_dark", glass_mat=None)
        # Side & rear windows (+Z, -Z, -X)
        b.add_quad_oriented("mat_window_parallax", (-HX + 2.0, fy + 0.35, HZ + 0.05), (HX - 2.0, fy + 0.35, HZ + 0.05), (HX - 2.0, fy + 2.65, HZ + 0.05), (-HX + 2.0, fy + 2.65, HZ + 0.05), uv_rect=(0.0, 0.0, 4.0, 1.0))
        b.add_quad_oriented("mat_window_parallax", (HX - 2.0, fy + 0.35, -HZ - 0.05), (-HX + 2.0, fy + 0.35, -HZ - 0.05), (-HX + 2.0, fy + 2.65, -HZ - 0.05), (HX - 2.0, fy + 2.65, -HZ - 0.05), uv_rect=(0.0, 0.0, 4.0, 1.0))
        b.add_quad_oriented("mat_window_parallax", (-HX - 0.05, fy + 0.35, -HZ + 2.0), (-HX - 0.05, fy + 0.35, HZ - 2.0), (-HX - 0.05, fy + 2.65, HZ - 2.0), (-HX - 0.05, fy + 2.65, -HZ + 2.0), uv_rect=(0.0, 0.0, 5.0, 1.0))

    # Stepped parapet + corner pediment reaching 26.2m
    b.add_box("mat_stucco_cream", -HX, H, -HZ, HX + 0.25, H + 1.15, HZ, uv_scale=0.35)
    # Corner stepped Art Deco pediment reaching 26.2m
    b.add_box("mat_stucco_teal", HX - 5.5, H + 1.15, HZ - 5.5, HX + 0.35, 26.2, HZ + 0.35, uv_scale=0.4)
    b.add_tube("mat_neon_cyan", [(HX + 0.42, H + 1.18, -HZ + 0.4), (HX + 0.42, H + 1.18, HZ + 0.4)], radius=0.065, segs=6)
    b.add_tube("mat_neon_gold", [(HX + 0.42, 4.75, -HZ + 0.4), (HX + 0.42, 4.75, HZ + 0.4)], radius=0.055, segs=6)

    # Rooftop mechanical penthouse + coastal elevated wooden water tank silhouette!
    b.add_box("mat_concrete_dark", -7.5, H, -7.5, -1.5, H + 2.8, -2.5)
    b.add_cylinder_y("mat_wood_weathered", -5.2, 5.2, H + 1.8, H + 5.0, 1.65, 1.65, segs=12)
    b.add_cylinder_y("mat_roof_tar", -5.2, 5.2, H + 5.0, H + 6.1, 1.85, 0.08, segs=12)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            b.add_box("mat_iron_dark", -5.2 + sx - 0.1, H, 5.2 + sz - 0.1, -5.2 + sx + 0.1, H + 1.8, 5.2 + sz + 0.1)

    return b.export_glb(OUT_MODELS / "midrise_city_block_a.glb")


def build_midrise_city_block_b() -> dict:
    """19m 4-story pastel coastal block (22m x 18m) with arched ground storefronts, shutters & cornice neon."""
    b = GlbBuilder("midrise_city_block_b")
    HX, HZ = 9.0, 11.0  # 18m along X, 22m along Z
    H_GR = 4.6
    H = 17.8

    # Plinth + rear/upper body in warm pastel coral stucco
    b.add_box("mat_limestone", -HX, -2.6, -HZ, HX - 2.0, 0.85, HZ, uv_scale=0.35)
    b.add_box("mat_stucco_coral", -HX, 0.85, -HZ, HX - 2.0, H_GR, HZ, uv_scale=0.30, faces="nx,pz,nz")
    b.add_box("mat_stucco_coral", -HX, H_GR, -HZ, HX - 0.38, H, HZ, uv_scale=0.30, faces="nx,py,pz,nz")

    # 4 Sculpted Semi-Circular Ground-Floor Arches on +X creating covered storefront arcade!
    arch_zs = [-7.8, -2.6, 2.6, 7.8]
    for zc in arch_zs:
        b.add_arched_opening_px(HX - 0.65, HX, zc, 0.0, 2.65, 1.65, H_GR, 0.95, "mat_stucco_cream", "mat_limestone", segs=12)
        b.add_quad_oriented("mat_window_parallax", (HX - 1.95, 0.6, zc + 1.65), (HX - 1.95, 0.6, zc - 1.65), (HX - 1.95, 3.8, zc - 1.65), (HX - 1.95, 3.8, zc + 1.65), uv_rect=(0.0, 0.0, 1.0, 1.0))
        # Coral striped fabric awning over each arch
        b.add_quad_oriented("mat_awning_stripe_coral", (HX + 1.65, 2.75, zc + 1.9), (HX + 1.65, 2.75, zc - 1.9), (HX + 0.02, 3.82, zc - 1.9), (HX + 0.02, 3.82, zc + 1.9), uv_rect=(0.0, 0.0, 2.0, 1.0))
    b.add_quad_oriented("mat_limestone", (HX - 2.0, 0.02, HZ), (HX, 0.02, HZ), (HX, 0.02, -HZ), (HX - 2.0, 0.02, -HZ))
    b.add_quad_oriented("mat_soffit_warm", (HX, H_GR - 0.15, HZ - 0.6), (HX - 1.9, H_GR - 0.15, HZ - 0.6), (HX - 1.9, H_GR - 0.15, -HZ + 0.6), (HX, H_GR - 0.15, -HZ + 0.6))

    # Upper 3 floors perforated wall + shuttered French windows + Juliet balconies!
    floor_ys = [5.4, 9.6, 13.8]
    u_open = []
    for fy in floor_ys:
        for zc in arch_zs:
            u_open.append((zc - 1.0, zc + 1.0, fy, fy + 2.8))
    b.add_perforated_wall_px("mat_stucco_coral", HX, H_GR, H, -HZ, HZ, u_open, uv_scale=0.30)
    for fy in floor_ys:
        for zc in arch_zs:
            add_shuttered_window_side(b, "px", HX, zc, fy, 2.0, 2.8, shutter_mat="mat_stucco_teal", frame_mat="mat_trim_bronze")
            b.add_balcony_px(HX, zc - 1.25, zc + 1.25, fy - 0.06, proj=0.72, rail_h=0.92, slab_mat="mat_stucco_cream", rail_mat="mat_iron_dark", glass_mat=None)
        # Side & rear windows
        for xc in (-4.5, 2.5):
            add_shuttered_window_side(b, "pz", HZ, xc, fy, 1.8, 2.4)
            add_shuttered_window_side(b, "nz", -HZ, xc, fy, 1.8, 2.4)

    # Terracotta eaves cornice + stepped parapet to 19.0m + warm neon trim
    b.add_box("mat_roof_terracotta", -HX - 0.25, H - 0.35, -HZ - 0.25, HX + 0.65, H + 0.22, HZ + 0.25, uv_scale=0.45)
    b.add_box("mat_stucco_cream", -HX, H + 0.22, -HZ, HX + 0.2, 19.0, HZ, uv_scale=0.35)
    b.add_tube("mat_neon_gold", [(HX + 0.70, H + 0.10, -HZ + 0.3), (HX + 0.70, H + 0.10, HZ - 0.3)], radius=0.058, segs=6)
    b.add_tube("mat_neon_mint", [(HX + 0.25, H_GR + 0.12, -HZ + 0.3), (HX + 0.25, H_GR + 0.12, HZ - 0.3)], radius=0.052, segs=6)

    return b.export_glb(OUT_MODELS / "midrise_city_block_b.glb")


def build_plaza_fountain() -> dict:
    """14m diameter sculpted tiered coastal limestone fountain with illuminated turquoise water & bronze finial."""
    b = GlbBuilder("plaza_fountain")
    # Stepped circular limestone base skirt (-1.5..0.28m)
    b.add_cylinder_y("mat_limestone", 0.0, 0.0, -1.5, 0.25, 7.2, 7.1, segs=24, uv_scale=0.4)
    # Sculpted basin rim wall (R_out=6.8, R_in=6.05, Y=0.25..0.95) built from 24 stone segments
    segs = 24
    r_out, r_in = 6.85, 6.05
    y0, y1 = 0.25, 0.96
    for i in range(segs):
        a0, a1 = (i / segs) * math.tau, ((i + 1) / segs) * math.tau
        c0, s0, c1, s1 = math.cos(a0), math.sin(a0), math.cos(a1), math.sin(a1)
        # Outer rim wall
        b.add_quad_oriented("mat_limestone", (r_out * c1, y0, r_out * s1), (r_out * c0, y0, r_out * s0), (r_out * c0, y1, r_out * s0), (r_out * c1, y1, r_out * s1), uv_scale=0.6)
        # Inner basin wall
        b.add_quad_oriented("mat_stucco_teal", (r_in * c0, y0, r_in * s0), (r_in * c1, y0, r_in * s1), (r_in * c1, y1, r_in * s1), (r_in * c0, y1, r_in * s0), uv_scale=0.6)
        # Wide rounded seating coping top (+Y)
        b.add_quad_oriented("mat_stucco_cream", (r_in * c0, y1, r_in * s0), (r_out * c0, y1, r_out * s0), (r_out * c1, y1, r_out * s1), (r_in * c1, y1, r_in * s1), uv_scale=0.6)

    # Basin floor & glowing turquoise illuminated water surface!
    b.add_cylinder_y("mat_stucco_teal", 0.0, 0.0, 0.25, 0.35, 6.1, 6.1, segs=20)
    b.add_cylinder_y("mat_water_fountain", 0.0, 0.0, 0.72, 0.80, 6.08, 6.08, segs=24)

    # Central fluted coastal limestone pedestal & two sculpted cascading bowls
    b.add_cylinder_y("mat_limestone", 0.0, 0.0, 0.3, 1.85, 1.45, 0.95, segs=16)
    b.add_cylinder_y("mat_stucco_cream", 0.0, 0.0, 1.75, 2.25, 2.4, 3.55, segs=20)
    b.add_cylinder_y("mat_water_fountain", 0.0, 0.0, 2.18, 2.27, 3.25, 3.25, segs=20)
    b.add_cylinder_y("mat_limestone", 0.0, 0.0, 2.2, 3.35, 0.85, 0.58, segs=16)
    b.add_cylinder_y("mat_stucco_cream", 0.0, 0.0, 3.25, 3.65, 1.15, 1.85, segs=18)
    b.add_cylinder_y("mat_water_fountain", 0.0, 0.0, 3.58, 3.67, 1.62, 1.62, segs=18)

    # Bronze central finial & 8 graceful arched water-jet plumes!
    b.add_cylinder_y("mat_trim_bronze", 0.0, 0.0, 3.6, 4.65, 0.28, 0.12, segs=10)
    b.add_sphere("mat_trim_brass", (0.0, 4.78, 0.0), 0.26, 0.32, 0.26, stacks=6, slices=10)
    for j in range(8):
        a = (j / 8.0) * math.tau
        ca, sa = math.cos(a), math.sin(a)
        arc = [(ca * (0.4 + t * 4.2), 3.6 + 1.2 * math.sin(t * math.pi) - 2.8 * (t ** 1.7), sa * (0.4 + t * 4.2)) for t in [0.0, 0.25, 0.5, 0.75, 1.0]]
        b.add_tube("mat_water_fountain", arc, radius=0.045, segs=6)

    return b.export_glb(OUT_MODELS / "plaza_fountain.glb")


# ============================================================================
# GROUP 2 — HILLSIDE & FISHING VILLAGE KIT (PUEBLO VISTA & ALDEA PALMAR)
# ============================================================================

def build_village_house_a() -> dict:
    """2-story whitewashed coastal hillside village house (10m x 9m, 8.5m) with terracotta gable roof & shutters."""
    b = GlbBuilder("village_house_a")
    HX, HZ = 4.5, 5.0  # 9m deep along X, 10m wide along Z
    H_WALL = 6.2

    # Heavy hillside stone foundation plinth (-2.8..0.85m)
    b.add_box("mat_limestone", -HX - 0.12, -2.8, -HZ - 0.12, HX + 0.12, 0.85, HZ + 0.12, uv_scale=0.45)
    # Whitewashed stucco body (perforated +X front wall for genuine recessed windows/door!)
    b.add_box("mat_stucco_cream", -HX, 0.85, -HZ, HX - 0.30, H_WALL, HZ, uv_scale=0.36, faces="nx,pz,nz,py")
    openings = [
        (-0.85, 0.85, 0.0, 2.55),     # Recessed arched entrance door
        (-3.65, -2.05, 1.15, 2.55),   # Ground right window
        (2.05, 3.65, 1.15, 2.55),     # Ground left window
        (-3.55, -1.95, 3.65, 5.35),   # 2nd floor right
        (-0.85, 0.85, 3.55, 5.45),    # 2nd floor balcony French door
        (1.95, 3.55, 3.65, 5.35),     # 2nd floor left
    ]
    b.add_perforated_wall_px("mat_stucco_cream", HX, 0.85, H_WALL, -HZ, HZ, openings, uv_scale=0.36)
    # Recessed wooden door + limestone entry steps & arched surround
    b.add_box("mat_wood_teak", HX - 0.34, 0.0, -0.86, HX - 0.18, 2.55, 0.86)
    b.add_box("mat_limestone", HX - 0.1, -0.4, -1.25, HX + 0.95, 0.22, 1.25, uv_scale=0.6)
    b.add_box("mat_limestone", HX - 0.05, 2.55, -1.05, HX + 0.22, 2.82, 1.05, uv_scale=0.6)

    # Shuttered windows & wrought-iron Juliet balcony on 2nd floor!
    for zc in (-2.85, 2.85):
        add_shuttered_window_side(b, "px", HX, zc, 1.15, 1.6, 1.4, shutter_mat="mat_stucco_teal")
        add_shuttered_window_side(b, "px", HX, zc, 3.65, 1.6, 1.7, shutter_mat="mat_stucco_teal")
    b.add_recessed_window_px(HX, 0.0, 3.55, 1.7, 1.9, depth=0.30, frame_mat="mat_wood_teak", mullion_v=1, mullion_h=1)
    b.add_balcony_px(HX, -1.35, 1.35, 3.50, proj=0.82, rail_h=0.95, slab_mat="mat_limestone", rail_mat="mat_iron_dark", glass_mat=None)

    # Side & rear shuttered windows so village houses look detailed from all 360 degrees!
    for xc in (-1.8, 1.8):
        add_shuttered_window_side(b, "pz", HZ, xc, 3.7, 1.4, 1.5, shutter_mat="mat_stucco_teal")
        add_shuttered_window_side(b, "nz", -HZ, xc, 3.7, 1.4, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "nx", -HX, 0.0, 3.7, 1.6, 1.5, shutter_mat="mat_stucco_teal")

    # Sloped Terracotta Gable Roof + Chimney!
    add_gable_roof(b, -HX, HX, -HZ, HZ, H_WALL, 2.35, overhang=0.60, ridge_along_z=True)
    b.add_box("mat_stucco_cream", -2.2, H_WALL + 0.8, 2.6, -1.1, H_WALL + 2.9, 3.6, uv_scale=0.5)
    b.add_box("mat_roof_terracotta", -2.35, H_WALL + 2.85, 2.45, -0.95, H_WALL + 3.08, 3.75)

    return b.export_glb(OUT_MODELS / "village_house_a.glb")


def build_village_house_b() -> dict:
    """1.5-story L-shaped courtyard villa (12m x 8.5m) with ochre/coral plaster, hipped terracotta roofs & shaded wooden porch."""
    b = GlbBuilder("village_house_b")
    # Grounding stone terrace plinth (-2.8..0.55m) under entire L-footprint
    b.add_box("mat_limestone", -4.4, -2.8, -6.0, 4.4, 0.55, 6.0, uv_scale=0.45)

    # Main 2-story rear/north wing (X=-4.2..1.6, Z=-5.8..5.8, Y=0.55..5.8)
    b.add_box("mat_stucco_ochre", -4.2, 0.55, -5.8, 1.6, 5.8, 5.8, uv_scale=0.35)
    add_hipped_roof(b, -4.2, 1.6, -5.8, 5.8, 5.8, 2.2, overhang=0.55)

    # Projecting 1-story L-wing on south side (X=1.6..4.3, Z=0.8..5.8, Y=0.55..3.8)
    b.add_box("mat_stucco_coral", 1.6, 0.55, 0.8, 4.3, 3.8, 5.8, uv_scale=0.35)
    add_hipped_roof(b, 1.6, 4.3, 0.8, 5.8, 3.8, 1.45, overhang=0.48)

    # Shaded Wooden Porch Colonnade tucked into the front courtyard L-corner (X=1.6..4.2, Z=-5.6..0.8)!
    for zp in (-5.4, -3.4, -1.4, 0.6):
        b.add_box("mat_limestone", 3.72, 0.55, zp - 0.22, 4.22, 1.25, zp + 0.22)
        b.add_box("mat_wood_teak", 3.88, 1.25, zp - 0.11, 4.06, 3.35, zp + 0.11)
    # Sloped terracotta porch roof & beams
    b.add_quad_oriented("mat_roof_terracotta", (4.55, 3.25, 0.9), (4.55, 3.25, -5.85), (1.55, 4.15, -5.85), (1.55, 4.15, 0.9), uv_scale=0.55)
    b.add_box("mat_wood_teak", 3.85, 3.20, -5.65, 4.10, 3.42, 0.85)
    # Exterior wide stone entry steps descending from courtyard porch
    for s in range(3):
        b.add_box("mat_limestone", 4.3 + s * 0.40, -0.8, -3.6, 4.75 + s * 0.40, 0.52 - s * 0.17, -1.2, uv_scale=0.6)

    # Recessed wooden door + shuttered parallax windows on all faces
    b.add_box("mat_wood_teak", 1.56, 0.55, -3.1, 1.72, 2.85, -1.7)
    add_shuttered_window_side(b, "px", 1.6, -4.4, 1.35, 1.4, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "px", 1.6, -2.4, 3.9, 1.5, 1.4, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "px", 1.6, 2.8, 3.9, 1.5, 1.4, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "px", 4.3, 3.3, 1.35, 1.6, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "pz", 5.8, -1.2, 1.35, 1.5, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "nz", -5.8, -1.2, 1.35, 1.5, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "nx", -4.2, -2.2, 3.6, 1.5, 1.5, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "nx", -4.2, 2.2, 3.6, 1.5, 1.5, shutter_mat="mat_stucco_teal")

    return b.export_glb(OUT_MODELS / "village_house_b.glb")


def build_village_chapel() -> dict:
    """19m Spanish-colonial whitewashed hillside church 'Iglesia San Mateo' (14m x 20m) with belfry, bronze bell & rose window."""
    b = GlbBuilder("village_chapel")
    # Oriented with grand entrance facade facing +X (X=+10.0), nave extending X=-10..+10, width Z=-7..+7!
    HX, HZ = 10.0, 7.0
    H_NAVE = 8.4

    # Heavy limestone plinth (-3.0..0.9m) + broad welcoming colonial front steps!
    b.add_box("mat_limestone", -HX - 0.3, -3.0, -HZ - 0.3, HX + 0.3, 0.9, HZ + 0.3, uv_scale=0.4)
    for st in range(4):
        b.add_box("mat_limestone", HX + 0.2 + st * 0.55, -1.2, -3.8 - st * 0.25, HX + 0.8 + st * 0.55, 0.88 - st * 0.21, 3.8 + st * 0.25, uv_scale=0.55)

    # Whitewashed stucco nave body & stepped colonial side buttresses
    b.add_box("mat_stucco_cream", -HX, 0.9, -HZ, HX, H_NAVE, HZ, uv_scale=0.30)
    for xb in (-7.2, -2.4, 2.4, 7.2):
        for sz in (-1, 1):
            b.add_box("mat_stucco_cream", xb - 0.45, 0.9, sz * HZ, xb + 0.45, H_NAVE - 0.8, sz * (HZ + 0.95), uv_scale=0.38)
            b.add_box("mat_roof_terracotta", xb - 0.50, H_NAVE - 0.8, sz * HZ, xb + 0.50, H_NAVE - 0.5, sz * (HZ + 1.05))
    # Nave terracotta pitched roof along X axis
    add_gable_roof(b, -HX, HX - 0.6, -HZ, HZ, H_NAVE, 3.6, overhang=0.65, ridge_along_z=False)

    # Sculpted Front Facade (+X = +10.0): Carved Stone Portal, Arched Timber Double Doors & Glowing Rose Window!
    b.add_box("mat_limestone", HX - 0.1, 0.9, -2.4, HX + 0.48, 5.2, -1.75, uv_scale=0.5)
    b.add_box("mat_limestone", HX - 0.1, 0.9, 1.75, HX + 0.48, 5.2, 2.4, uv_scale=0.5)
    b.add_box("mat_limestone", HX - 0.1, 4.9, -2.65, HX + 0.62, 5.65, 2.65, uv_scale=0.5)
    b.add_box("mat_wood_teak", HX - 0.12, 0.9, -1.75, HX + 0.12, 4.9, 1.75)
    b.add_box("mat_trim_bronze", HX + 0.10, 0.9, -0.06, HX + 0.18, 4.9, 0.06)
    # Glowing Rose Window centered above portal!
    b.add_porthole_px(HX + 0.02, 0.0, 8.2, radius=1.55, ring_mat="mat_limestone", glass_mat="mat_glass_block", segs=24)

    # Iconic Curved Spanish-Colonial Bell Gable (Espadaña) on Front Facade + Corner Belfry Tower reaching 19.0m!
    b.add_box("mat_stucco_cream", HX - 0.8, H_NAVE, -HZ, HX + 0.25, 11.4, HZ, uv_scale=0.32)
    b.add_box("mat_stucco_cream", HX - 0.7, 11.4, -4.4, HX + 0.25, 13.4, 4.4, uv_scale=0.35)
    b.add_box("mat_stucco_cream", HX - 0.6, 13.4, -2.2, HX + 0.25, 14.8, 2.2, uv_scale=0.35)
    b.add_box("mat_roof_terracotta", HX - 0.85, 14.8, -2.5, HX + 0.40, 15.1, 2.5)

    # Corner Belfry Tower (South-East corner Z=+4.2..+8.4, X=+5.8..+10.2, rising to 19.0m!)
    tx0, tx1, tz0, tz1 = 5.8, 10.2, 4.2, 8.4
    tcx, tcz = 0.5 * (tx0 + tx1), 0.5 * (tz0 + tz1)
    b.add_box("mat_stucco_cream", tx0, 0.9, tz0, tx1, 12.2, tz1, uv_scale=0.32)
    b.add_box("mat_limestone", tx0 - 0.22, 12.0, tz0 - 0.22, tx1 + 0.22, 12.6, tz1 + 0.22, uv_scale=0.45)
    # Open 4-pillar belfry chamber (Y=12.6..16.2) with sculpted 3D bronze church bell inside!
    for sx in (tx0 + 0.45, tx1 - 0.45):
        for sz in (tz0 + 0.45, tz1 - 0.45):
            b.add_box("mat_stucco_cream", sx - 0.42, 12.6, sz - 0.42, sx + 0.42, 16.2, sz + 0.42)
    b.add_box("mat_limestone", tx0 - 0.25, 16.0, tz0 - 0.25, tx1 + 0.25, 16.65, tz1 + 0.25)
    # Domed terracotta belfry cupola + wrought-iron cross finial at 19.0m!
    b.add_cylinder_y("mat_roof_terracotta", tcx, tcz, 16.65, 17.85, 2.15, 0.75, segs=12)
    b.add_cylinder_y("mat_trim_bronze", tcx, tcz, 17.85, 19.15, 0.08, 0.06, segs=8)
    b.add_box("mat_trim_bronze", tcx - 0.06, 18.55, tcz - 0.52, tcx + 0.06, 18.67, tcz + 0.52)
    # Sculpted 3D Bronze Bell suspended inside belfry!
    b.add_box("mat_wood_teak", tcx - 0.14, 15.5, tz0 + 0.5, tcx + 0.14, 15.75, tz1 - 0.5)
    b.add_cylinder_y("mat_trim_bronze", tcx, tcz, 14.1, 15.4, 0.68, 0.34, segs=12)

    # Arched nave side windows
    for xw in (-4.8, 0.0, 4.8):
        add_shuttered_window_side(b, "pz", HZ, xw, 3.2, 1.5, 2.8, shutter_mat="mat_wood_teak")
        add_shuttered_window_side(b, "nz", -HZ, xw, 3.2, 1.5, 2.8, shutter_mat="mat_wood_teak")

    return b.export_glb(OUT_MODELS / "village_chapel.glb")


def build_village_cantina() -> dict:
    """2-story hillside tavern 'Cantina El Mirador' (15m x 11m) with wooden pergola veranda, terracotta roof & neon sign."""
    b = GlbBuilder("village_cantina")
    HX, HZ = 5.5, 7.5  # 11m deep along X, 15m wide along Z
    H_WALL = 7.6

    # Stone plinth (-2.8..0.6m) including front veranda deck (+3.2m along +X!)
    b.add_box("mat_limestone", -HX, -2.8, -HZ, HX + 3.2, 0.6, HZ, uv_scale=0.4)
    # Main 2-story warm terracotta-coral stucco body
    b.add_box("mat_stucco_terracotta", -HX, 0.6, -HZ, HX - 0.35, H_WALL, HZ, uv_scale=0.34, faces="nx,pz,nz,py")
    openings = [
        (-1.2, 1.2, 0.6, 3.1),      # Wide open cantina entry
        (-5.6, -2.4, 1.2, 3.1),     # Glowing bar window right
        (2.4, 5.6, 1.2, 3.1),       # Glowing bar window left
        (-5.5, -3.5, 4.4, 6.4),     # Upper windows
        (-1.0, 1.0, 4.4, 6.4),
        (3.5, 5.5, 4.4, 6.4),
    ]
    b.add_perforated_wall_px("mat_stucco_terracotta", HX, 0.6, H_WALL, -HZ, HZ, openings, uv_scale=0.34)
    b.add_recessed_window_px(HX, -4.0, 1.2, 3.2, 1.9, depth=0.34, frame_mat="mat_wood_teak", mullion_v=2, mullion_h=1, room_cols=2.0)
    b.add_recessed_window_px(HX, 4.0, 1.2, 3.2, 1.9, depth=0.34, frame_mat="mat_wood_teak", mullion_v=2, mullion_h=1, room_cols=2.0)
    b.add_recessed_window_px(HX, 0.0, 0.6, 2.4, 2.5, depth=0.40, frame_mat="mat_wood_teak", mullion_v=1, mullion_h=1)

    for zc in (-4.5, 0.0, 4.5):
        add_shuttered_window_side(b, "px", HX, zc, 4.4, 2.0, 2.0, shutter_mat="mat_stucco_teal")

    # Deep Shaded Wooden Pergola Front Veranda (X=HX..HX+3.1, Z=-7.2..+7.2) + Upper Balcony Deck!
    for zp in (-7.0, -3.5, 0.0, 3.5, 7.0):
        b.add_box("mat_limestone", HX + 2.55, 0.6, zp - 0.25, HX + 3.1, 1.45, zp + 0.25)
        b.add_box("mat_wood_teak", HX + 2.72, 1.45, zp - 0.12, HX + 2.94, 3.95, zp + 0.12)
    b.add_box("mat_wood_teak", HX + 2.68, 3.78, -7.2, HX + 2.98, 4.05, 7.2)
    # Slatted pergola roof rafters + warm soffit strip underneath!
    for k in range(-14, 15):
        zr = k * 0.50
        b.add_box("mat_wood_teak", HX - 0.1, 4.02, zr - 0.055, HX + 3.35, 4.18, zr + 0.055)
    b.add_box("mat_soffit_warm", HX + 1.3, 3.92, -6.2, HX + 1.65, 4.00, 6.2)

    # Rustic wooden balcony railing above veranda
    b.add_box("mat_wood_teak", HX + 2.75, 5.05, -7.1, HX + 2.95, 5.18, 7.1)
    for k in range(-14, 15):
        b.add_box("mat_wood_teak", HX + 2.80, 4.15, k * 0.5 - 0.035, HX + 2.90, 5.08, k * 0.5 + 0.035)

    # Sloped terracotta gable roof & mounted Neon Signboard (`sign_cantina_mirador.png`)!
    add_gable_roof(b, -HX, HX, -HZ, HZ, H_WALL, 2.75, overhang=0.65, ridge_along_z=True, gable_mat="mat_stucco_terracotta")
    b.add_box("mat_trim_bronze", HX + 2.92, 3.95, -3.1, HX + 3.12, 5.65, 3.1)
    b.add_quad_oriented("mat_sign_face", (HX + 3.14, 4.02, 3.02), (HX + 3.14, 4.02, -3.02), (HX + 3.14, 5.58, -3.02), (HX + 3.14, 5.58, 3.02), uv_rect=(0.0, 0.0, 1.0, 1.0))

    return b.export_glb(OUT_MODELS / "village_cantina.glb")


def build_market_stall() -> dict:
    """4.2m x 2.8m colorful village wooden market stall with striped cloth canopy & display counter."""
    b = GlbBuilder("market_stall")
    # 4 corner timber posts (Y=-0.5..2.85 front, 2.45 rear)
    for sx, h_p in [(1.25, 2.85), (-1.25, 2.45)]:
        for sz in (-2.0, 2.0):
            b.add_box("mat_wood_weathered", sx - 0.06, -0.5, sz - 0.06, sx + 0.06, h_p, sz + 0.06)
    # Cross beams & corner diagonal braces
    b.add_box("mat_wood_weathered", 1.19, 2.76, -2.08, 1.31, 2.88, 2.08)
    b.add_box("mat_wood_weathered", -1.31, 2.36, -2.08, -1.19, 2.48, 2.08)
    for sz in (-2.0, 2.0):
        b.add_tube("mat_wood_weathered", [(-1.25, 2.42, sz), (1.25, 2.82, sz)], radius=0.045, segs=6)
    # Slatted wooden display counter (X=0.25..1.35, Y=0.0..0.95, Z=-1.95..+1.95) + tilted produce crates
    b.add_box("mat_wood_weathered", 0.25, 0.0, -1.95, 1.35, 0.92, 1.95, uv_scale=0.8)
    b.add_box("mat_wood_teak", 0.15, 0.92, -2.05, 1.45, 1.02, 2.05, uv_scale=0.8)
    for zc in (-1.3, 0.0, 1.3):
        b.add_box("mat_wood_teak", 0.45, 1.02, zc - 0.48, 1.25, 1.28, zc + 0.48)
    # Sloped colorful striped canvas roof canopy + scalloped valance
    b.add_quad_oriented("mat_awning_stripe_coral", (1.62, 2.88, 2.25), (1.62, 2.88, -2.25), (-1.55, 2.38, -2.25), (-1.55, 2.38, 2.25), uv_rect=(0.0, 0.0, 2.2, 1.0))
    b.add_quad_oriented("mat_awning_stripe_coral", (1.62, 2.52, 2.25), (1.62, 2.52, -2.25), (1.62, 2.88, -2.25), (1.62, 2.88, 2.25), uv_rect=(0.0, 0.0, 2.2, 0.2))
    # Warm hanging stall bulb
    b.add_sphere("mat_soffit_warm", (0.75, 2.42, 0.0), 0.09, 0.11, 0.09, stacks=6, slices=8)
    return b.export_glb(OUT_MODELS / "market_stall.glb")


def build_fishing_stilt_hut() -> dict:
    """8m x 7m waterfront Aldea Palmar stilt cabin with -3.5m timber pilings, plank veranda & palm-thatch roof."""
    b = GlbBuilder("fishing_stilt_hut")
    # 12 weathered driftwood timber stilts plunging from Y=-3.5m up to deck Y=+0.85m!
    for sx in (-3.2, -0.8, 1.6, 3.6):
        for sz in (-3.2, 0.0, 3.2):
            b.add_cylinder_y("mat_wood_weathered", sx, sz, -3.5, 0.88, 0.16, 0.14, segs=8)
    # Cross-bracing timbers under deck
    for sz in (-3.2, 3.2):
        b.add_tube("mat_wood_weathered", [(-3.2, -1.2, sz), (1.6, 0.75, sz)], radius=0.075, segs=6)
        b.add_tube("mat_wood_weathered", [(3.6, -1.2, sz), (-0.8, 0.75, sz)], radius=0.075, segs=6)

    # Plank veranda deck (X=-3.5..+4.0, Z=-3.5..+3.5, Y=0.80..0.98)
    b.add_box("mat_wood_weathered", -3.5, 0.78, -3.5, 4.0, 0.98, 3.5, uv_scale=0.6)
    # Rustic front & side porch railings
    for zp in (-3.35, 3.35):
        b.add_box("mat_wood_weathered", 1.8, 1.85, zp - 0.05, 3.92, 1.95, zp + 0.05)
        b.add_box("mat_wood_weathered", 3.84, 0.98, zp - 0.08, 3.98, 3.55, zp + 0.08)
    b.add_box("mat_wood_weathered", 3.85, 1.85, -3.35, 3.96, 1.95, -1.0)
    b.add_box("mat_wood_weathered", 3.85, 1.85, 1.0, 3.96, 1.95, 3.35)

    # Cozy whitewashed/driftwood cabin (X=-3.2..+1.8, Z=-3.0..+3.0, Y=0.98..3.85)
    b.add_box("mat_stucco_cream", -3.2, 0.98, -3.0, 1.8, 3.85, 3.0, uv_scale=0.4)
    b.add_box("mat_wood_weathered", -3.25, 0.98, -3.05, 1.85, 1.85, 3.05, uv_scale=0.6)  # Timber wainscot
    # Door & glowing coastal cottage windows
    b.add_box("mat_wood_teak", 1.75, 0.98, -0.68, 1.90, 3.05, 0.68)
    add_shuttered_window_side(b, "px", 1.8, -1.9, 1.85, 1.1, 1.15, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "px", 1.8, 1.9, 1.85, 1.1, 1.15, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "pz", 3.0, -0.7, 1.85, 1.3, 1.15, shutter_mat="mat_stucco_teal")
    add_shuttered_window_side(b, "nz", -3.0, -0.7, 1.85, 1.3, 1.15, shutter_mat="mat_stucco_teal")

    # Steep overhanging Palm-Thatch Coastal Roof covering cabin & front veranda!
    add_gable_roof(b, -3.2, 3.9, -3.2, 3.2, 3.65, 2.45, overhang=0.65, ridge_along_z=True, roof_mat="mat_roof_thatch", gable_mat="mat_wood_weathered", trim_mat="mat_wood_weathered")
    # Warm veranda lantern hanging under thatch eave
    b.add_sphere("mat_soffit_warm", (3.25, 3.15, 0.0), 0.11, 0.14, 0.11, stacks=6, slices=8)

    return b.export_glb(OUT_MODELS / "fishing_stilt_hut.glb")


def build_fishing_boat_wooden() -> dict:
    """7.5m sculpted curved-hull coastal wooden fishing boat with gunwales, thwarts, wheelhouse & mast."""
    b = GlbBuilder("fishing_boat_wooden")
    # Boat oriented along Z (stern Z=-3.6, pointed bow Z=+3.9)
    stations = [
        (-3.6, 0.92, 0.12, 0.92),  # Flat transom stern
        (-2.4, 1.18, -0.18, 0.88),
        (-0.8, 1.30, -0.28, 0.85),
        (0.8, 1.24, -0.24, 0.92),
        (2.2, 0.94, -0.06, 1.08),
        (3.3, 0.42, 0.25, 1.28),
        (3.9, 0.04, 0.55, 1.42),   # Pointed flared prow!
    ]
    # Build curved lower red hull & upper blue freeboard strips on both port (-X) and starboard (+X)
    for i in range(len(stations) - 1):
        z0, w0, k0, g0 = stations[i]
        z1, w1, k1, g1 = stations[i + 1]
        m0 = 0.5 * (k0 + g0) + 0.08
        m1 = 0.5 * (k1 + g1) + 0.08
        wm0, wm1 = w0 * 0.84, w1 * 0.84

        # Starboard (+X) lower red bottom + upper blue hull
        b.add_quad_oriented("mat_hull_red", (0.0, k0, z0), (wm0, m0, z0), (wm1, m1, z1), (0.0, k1, z1), uv_scale=0.6)
        b.add_quad_oriented("mat_hull_blue", (wm0, m0, z0), (w0, g0, z0), (w1, g1, z1), (wm1, m1, z1), uv_scale=0.6)
        # Port (-X) lower red bottom + upper blue hull
        b.add_quad_oriented("mat_hull_red", (-wm0, m0, z0), (0.0, k0, z0), (0.0, k1, z1), (-wm1, m1, z1), uv_scale=0.6)
        b.add_quad_oriented("mat_hull_blue", (-w0, g0, z0), (-wm0, m0, z0), (-wm1, m1, z1), (-w1, g1, z1), uv_scale=0.6)
        # Inner wooden deck floor
        b.add_quad_oriented("mat_wood_weathered", (-wm0 * 0.85, m0, z1), (wm0 * 0.85, m0, z1), (wm0 * 0.85, m0, z0), (-wm0 * 0.85, m0, z0), uv_scale=0.7)
        # Raised cream gunwale trim rail
        b.add_tube("mat_stucco_cream", [(w0, g0, z0), (w1, g1, z1)], radius=0.065, segs=6)
        b.add_tube("mat_stucco_cream", [(-w0, g0, z0), (-w1, g1, z1)], radius=0.065, segs=6)

    # Transom stern plate (-Z)
    b.add_quad_oriented("mat_hull_blue", (0.92, 0.12, -3.6), (-0.92, 0.12, -3.6), (-0.92, 0.92, -3.6), (0.92, 0.92, -3.6))
    # Wooden thwarts (benches) across interior
    for zt, wt in [(-2.6, 1.05), (-1.1, 1.18), (2.2, 0.82)]:
        b.add_box("mat_wood_teak", -wt, 0.62, zt - 0.18, wt, 0.70, zt + 0.18)

    # Compact Painted Coastal Wheelhouse Cabin (Z=-0.4..+1.5, Y=0.4..2.35)
    b.add_box("mat_stucco_cream", -0.82, 0.45, -0.35, 0.82, 1.32, 1.45, uv_scale=0.8)
    b.add_box("mat_stucco_cream", -0.88, 2.22, -0.48, 0.88, 2.38, 1.62, uv_scale=0.8)
    for sx in (-0.78, 0.78):
        for sz in (-0.30, 1.40):
            b.add_box("mat_stucco_cream", sx - 0.05, 1.32, sz - 0.05, sx + 0.05, 2.22, sz + 0.05)
    # Wraparound wheelhouse windows
    b.add_quad_oriented("mat_glass_dark", (-0.76, 1.32, 1.42), (0.76, 1.32, 1.42), (0.76, 2.22, 1.42), (-0.76, 2.22, 1.42))
    b.add_quad_oriented("mat_glass_dark", (0.80, 1.32, 1.38), (0.80, 1.32, -0.28), (0.80, 2.22, -0.28), (0.80, 2.22, 1.38))
    b.add_quad_oriented("mat_glass_dark", (-0.80, 1.32, -0.28), (-0.80, 1.32, 1.38), (-0.80, 2.22, 1.38), (-0.80, 2.22, -0.28))

    # Slender wooden rigging mast + cross-spar & deck lantern!
    b.add_cylinder_y("mat_wood_weathered", 0.0, 1.05, 2.35, 5.15, 0.065, 0.032, segs=8)
    b.add_box("mat_wood_weathered", -0.75, 4.35, 1.01, 0.75, 4.42, 1.09)
    b.add_sphere("mat_soffit_warm", (0.0, 2.55, 1.52), 0.09, 0.11, 0.09, stacks=6, slices=8)

    return b.export_glb(OUT_MODELS / "fishing_boat_wooden.glb")


# ============================================================================
# GROUP 3 — COUNTRYSIDE, HARBOR & ICONIC ISLAND LANDMARKS
# ============================================================================

def build_gas_station_diner() -> dict:
    """28m x 18m Retro Coastal Fuel Station & Art Deco Roadside Diner ('Estación Ruta 7 & Diner El Sol')."""
    b = GlbBuilder("gas_station_diner")

    # Concrete forecourt apron slab extending -2.4m down for hillside grounding!
    b.add_box("mat_concrete_dark", -9.0, -2.4, -14.0, 9.0, 0.16, 14.0, uv_scale=0.22)

    # 1. Retro Cantilevered Fuel Canopy (South half Z=-12.5..+0.5, X=-4.5..+6.5, Y=4.5..5.45)
    b.add_box("mat_stucco_cream", -4.5, 4.55, -12.5, 6.5, 5.45, 0.5, uv_scale=0.35)
    b.add_box("mat_stucco_teal", -4.62, 4.88, -12.62, 6.62, 5.16, 0.62, uv_scale=0.5)
    # Glowing cyan & coral retro neon speedlines wrapping all 4 canopy edges!
    pts_c = [(6.68, 5.38, -12.65), (6.68, 5.38, 0.65), (-4.68, 5.38, 0.65), (-4.68, 5.38, -12.65), (6.68, 5.38, -12.65)]
    b.add_tube("mat_neon_cyan", pts_c, radius=0.075, segs=8)
    pts_r = [(p[0], 4.62, p[2]) for p in pts_c]
    b.add_tube("mat_neon_coral", pts_r, radius=0.075, segs=8)
    # Bright glowing recessed canopy ceiling light panels
    for z_pan in (-9.6, -6.0, -2.4):
        b.add_quad_oriented("mat_soffit_warm", (-2.6, 4.53, z_pan - 0.9), (4.6, 4.53, z_pan - 0.9), (4.6, 4.53, z_pan + 0.9), (-2.6, 4.53, z_pan + 0.9))

    # Twin concrete pump islands + 2 structural canopy columns + 4 sculpted retro fuel pumps!
    for x_isl in (-1.2, 3.6):
        b.add_box("mat_limestone", x_isl - 0.65, 0.16, -10.5, x_isl + 0.65, 0.36, -1.5, uv_scale=0.6)
        b.add_cylinder_y("mat_stucco_cream", x_isl, -6.0, 0.36, 4.58, 0.42, 0.36, segs=12)
        b.add_cylinder_y("mat_trim_chrome", x_isl, -6.0, 1.8, 2.2, 0.44, 0.44, segs=12)
        for zp in (-8.8, -3.2):
            # Sculpted retro rounded-top fuel dispenser
            b.add_box("mat_stucco_coral", x_isl - 0.36, 0.36, zp - 0.28, x_isl + 0.36, 1.85, zp + 0.28)
            b.add_box("mat_trim_chrome", x_isl - 0.40, 1.85, zp - 0.30, x_isl + 0.40, 2.04, zp + 0.30)
            b.add_box("mat_soffit_warm", x_isl - 0.28, 1.25, zp - 0.30, x_isl + 0.28, 1.65, zp + 0.30)
            # Protective yellow-gold steel crash bollards at island ends
            b.add_cylinder_y("mat_neon_gold", x_isl, zp + (1.1 if zp > -6 else -1.1), 0.16, 1.15, 0.08, 0.08, segs=8)

    # 2. Adjacent Retro Streamline Art Deco Roadside Diner (North half Z=+2.2..+12.8, X=-7.2..+4.2, Y=0.16..5.2)
    b.add_box("mat_limestone", -7.2, 0.16, 2.2, 4.2, 1.15, 12.8, uv_scale=0.45)
    b.add_box("mat_stucco_cream", -7.2, 1.15, 2.2, 4.2, 5.2, 12.8, uv_scale=0.35)
    # Brushed chrome horizontal diner trim speedlines & overhanging chrome cornice
    b.add_box("mat_trim_chrome", -7.5, 4.15, 1.9, 4.7, 4.85, 13.1)
    b.add_tube("mat_neon_coral", [(4.76, 4.95, 1.9), (4.76, 4.95, 13.1), (-7.56, 4.95, 13.1)], radius=0.075, segs=8)
    # Wide glowing wraparound diner showcase windows (+X and -Z facing pumps!)
    b.add_quad_oriented("mat_window_parallax", (4.26, 1.2, 12.1), (4.26, 1.2, 2.9), (4.26, 3.85, 2.9), (4.26, 3.85, 12.1), uv_rect=(0.0, 0.0, 3.0, 1.0))
    b.add_quad_oriented("mat_window_parallax", (3.6, 1.2, 2.14), (-6.4, 1.2, 2.14), (-6.4, 3.85, 2.14), (3.6, 3.85, 2.14), uv_rect=(0.0, 0.0, 3.0, 1.0))
    # Rooftop steel truss & bold RUTA 7 GAS & DINER neon sign (`mat_sign_face`)!
    b.add_box("mat_iron_dark", 3.6, 5.2, 4.5, 3.9, 8.2, 4.7)
    b.add_box("mat_iron_dark", 3.6, 5.2, 10.3, 3.9, 8.2, 10.5)
    b.add_box("mat_trim_bronze", 3.7, 5.5, 4.2, 4.05, 8.3, 10.8)
    b.add_quad_oriented("mat_sign_face", (4.08, 5.6, 10.7), (4.08, 5.6, 4.3), (4.08, 8.2, 4.3), (4.08, 8.2, 10.7), uv_rect=(0.0, 0.0, 1.0, 1.0))

    return b.export_glb(OUT_MODELS / "gas_station_diner.glb")


def build_lighthouse_solmara() -> dict:
    """32.5m Iconic Punta Faro Cliff Lighthouse ('Faro de Solmara') with striped stone tower, gallery, glowing lantern & keeper's cottage."""
    b = GlbBuilder("lighthouse_solmara")

    # Heavy circular coastal cliff stone plinth (-4.5..1.0m, R=6.2m) anchoring firmly to Punta Faro cliff!
    b.add_cylinder_y("mat_limestone", 0.0, 0.0, -4.5, 1.0, 6.4, 5.8, segs=18, uv_scale=0.35)
    # Tapered 16-sided coastal lighthouse tower in 5 alternating coral-red & white maritime stripes (Y=1.0..25.5m)!
    bands = [
        (1.0, 6.0, 4.35, 3.92, "mat_tower_white"),
        (6.0, 11.0, 3.92, 3.50, "mat_tower_red"),
        (11.0, 16.0, 3.50, 3.08, "mat_tower_white"),
        (16.0, 21.0, 3.08, 2.66, "mat_tower_red"),
        (21.0, 25.4, 2.66, 2.30, "mat_tower_white"),
    ]
    for y0, y1, r0, r1, mat in bands:
        b.add_cylinder_y(mat, 0.0, 0.0, y0, y1, r0, r1, segs=16, cap_bottom=False, cap_top=False, uv_scale=0.35)
    # Tiny recessed spiral staircase windows up the tower
    for wy, ang in [(8.5, 0.0), (13.5, 1.4), (18.5, 2.8), (23.0, 4.2)]:
        r_at = 4.35 - (wy - 1.0) * 0.084
        wx, wz = math.cos(ang) * r_at, math.sin(ang) * r_at
        b.add_box("mat_iron_dark", wx - 0.35, wy - 0.55, wz - 0.35, wx + 0.35, wy + 0.55, wz + 0.35)

    # Cantilevered stone corbel gallery walkway deck (Y=25.0..26.0m, R=3.35m) + wrought-iron railing!
    b.add_cylinder_y("mat_limestone", 0.0, 0.0, 24.8, 25.5, 2.32, 3.35, segs=16)
    b.add_cylinder_y("mat_stucco_cream", 0.0, 0.0, 25.5, 25.95, 3.40, 3.40, segs=16)
    n_posts = 16
    rail_pts = []
    for i in range(n_posts + 1):
        a = (i / n_posts) * math.tau
        px, pz = math.cos(a) * 3.22, math.sin(a) * 3.22
        rail_pts.append((px, 27.05, pz))
        if i < n_posts:
            b.add_cylinder_y("mat_iron_dark", px, pz, 25.95, 27.05, 0.04, 0.04, segs=6)
    b.add_tube("mat_iron_dark", rail_pts, radius=0.045, segs=6)

    # Faceted 12-sided Glass Lantern Room (Y=25.95..29.4m) + Radiant Golden Fresnel Beacon Core!
    b.add_cylinder_y("mat_tower_red", 0.0, 0.0, 25.95, 26.85, 2.18, 2.18, segs=12)
    b.add_cylinder_y("mat_glass_balcony", 0.0, 0.0, 26.85, 29.45, 2.08, 2.08, segs=12)
    # Bronze lantern mullions
    for i in range(12):
        a = (i / 12.0) * math.tau
        b.add_cylinder_y("mat_trim_bronze", math.cos(a) * 2.12, math.sin(a) * 2.12, 26.85, 29.50, 0.055, 0.055, segs=6)
    # Radiant glowing Fresnel Beacon Core inside lantern glass!
    b.add_cylinder_y("mat_lighthouse_beacon", 0.0, 0.0, 27.25, 29.05, 0.95, 0.95, segs=12)
    # Domed bronze cupola roof + lightning finial to 32.5m!
    b.add_cylinder_y("mat_trim_bronze", 0.0, 0.0, 29.45, 30.85, 2.35, 0.65, segs=12)
    b.add_sphere("mat_trim_brass", (0.0, 31.1, 0.0), 0.42, 0.42, 0.42, stacks=6, slices=8)
    b.add_cylinder_y("mat_trim_bronze", 0.0, 0.0, 31.3, 32.5, 0.07, 0.02, segs=6)

    # Attached Keeper's Cottage nestled against west side of tower (X=-10.2..-3.2, Z=-3.8..+3.8)!
    b.add_box("mat_limestone", -10.3, -4.5, -3.9, -3.0, 1.0, 3.9, uv_scale=0.45)
    b.add_box("mat_stucco_cream", -10.2, 1.0, -3.8, -3.2, 4.4, 3.8, uv_scale=0.35)
    add_gable_roof(b, -10.2, -3.2, -3.8, 3.8, 4.4, 1.9, overhang=0.50, ridge_along_z=False)
    add_shuttered_window_side(b, "pz", 3.8, -6.8, 1.8, 1.5, 1.5, shutter_mat="mat_tower_red")
    add_shuttered_window_side(b, "nz", -3.8, -6.8, 1.8, 1.5, 1.5, shutter_mat="mat_tower_red")
    add_shuttered_window_side(b, "nx", -10.2, 0.0, 1.8, 1.6, 1.5, shutter_mat="mat_tower_red")

    return b.export_glb(OUT_MODELS / "lighthouse_solmara.glb")


def build_radio_tower_summit() -> dict:
    """52m Mountain Summit Broadcast & Microwave Lattice Tower ('Torre Pico Solmara') with bunker, dishes & beacons."""
    b = GlbBuilder("radio_tower_summit")

    # Concrete summit equipment bunker (-4.2..3.6m so it embeds solidly on 315m mountain peak!)
    b.add_box("mat_concrete_dark", -5.2, -4.2, -4.4, 5.2, 3.6, 4.4, uv_scale=0.35)
    b.add_box("mat_limestone", -5.4, 3.4, -4.6, 5.4, 3.85, 4.6, uv_scale=0.4)
    b.add_box("mat_iron_dark", 5.15, 0.0, -1.0, 5.32, 2.35, 1.0)  # Steel blast door
    b.add_box("mat_corrugated", -3.0, 3.85, -2.5, 0.5, 5.0, 1.0)  # Rooftop HVAC housing

    # Tapering 4-Leg Open Steel Lattice Mast in 8 alternating Aviation Red & White bays (Y=3.8..47.8m)!
    n_bays = 8
    y_start, y_end = 3.8, 47.8
    r_base, r_top = 2.65, 0.52
    for i in range(n_bays):
        t0, t1 = i / n_bays, (i + 1) / n_bays
        y0 = y_start + (y_end - y_start) * t0
        y1 = y_start + (y_end - y_start) * t1
        r0 = r_base * (1.0 - t0) + r_top * t0
        r1 = r_base * (1.0 - t1) + r_top * t1
        mat = "mat_tower_red" if (i % 2 == 0) else "mat_tower_white"

        corners0 = [(r0, y0, r0), (-r0, y0, r0), (-r0, y0, -r0), (r0, y0, -r0)]
        corners1 = [(r1, y1, r1), (-r1, y1, r1), (-r1, y1, -r1), (r1, y1, -r1)]
        for c in range(4):
            cn = (c + 1) % 4
            # Corner leg column
            b.add_tube(mat, [corners0[c], corners1[c]], radius=0.11 - 0.04 * t0, segs=6)
            # Horizontal ring strut
            b.add_tube(mat, [corners1[c], corners1[cn]], radius=0.065, segs=6)
            # Diagonal X-bracing on all 4 faces
            b.add_tube(mat, [corners0[c], corners1[cn]], radius=0.045, segs=6)
            b.add_tube(mat, [corners0[cn], corners1[c]], radius=0.045, segs=6)

    # Maintenance gallery decks & 4 large cylindrical microwave relay drum dishes at Y=25.8m and Y=36.8m!
    for dy, dr in [(25.8, 2.4), (36.8, 1.85)]:
        b.add_box("mat_iron_dark", -dr, dy - 0.15, -dr, dr, dy + 0.08, dr)
        # 2 Microwave dish drums per platform facing outward
        for side_x, side_z in [(dr + 0.3, 0.0), (0.0, dr + 0.3)]:
            b.add_box("mat_tower_white", side_x - 0.75, dy + 0.3, side_z - 0.75, side_x + 0.75, dy + 1.8, side_z + 0.75)
            b.add_sphere("mat_tower_white", (side_x * 1.12, dy + 1.05, side_z * 1.12), 0.78, 0.78, 0.25 if abs(side_z) > 0.1 else 0.78, stacks=6, slices=10)
        b.add_sphere("mat_beacon_red", (dr, dy + 0.45, dr), 0.28, 0.28, 0.28, stacks=6, slices=8)
        b.add_sphere("mat_beacon_red", (-dr, dy + 0.45, -dr), 0.28, 0.28, 0.28, stacks=6, slices=8)

    # Top vertical broadcast whip antenna to 52.0m + glowing summit aviation beacon!
    b.add_cylinder_y("mat_tower_red", 0.0, 0.0, 47.8, 52.0, 0.18, 0.05, segs=8)
    b.add_sphere("mat_beacon_red", (0.0, 52.2, 0.0), 0.44, 0.44, 0.44, stacks=8, slices=10)

    return b.export_glb(OUT_MODELS / "radio_tower_summit.glb")


def build_mirador_overlook() -> dict:
    """26m x 14m Mountain Cliffside Scenic Overlook ('Mirador del Sol') with -10.5m curved stone bastion & shade pergola."""
    b = GlbBuilder("mirador_overlook")
    # Semi-circular cliff-hugging stone bastion projecting toward +X (Z=-13..+13, X=-4..+10), plunging down to Y=-10.5m!
    segs = 18
    r_deck = 12.2
    cx = -2.2
    # Curved outer bastion retaining wall + curved floor terrace + Art Deco stone balustrade rim!
    b.add_cylinder_y("mat_limestone", cx, 0.0, -10.5, 0.0, r_deck + 0.45, r_deck, segs=segs, cap_bottom=False, cap_top=True, uv_scale=0.25, angle_start=-math.pi * 0.5, angle_span=math.pi)
    b.add_box("mat_limestone", -5.2, -10.5, -r_deck - 0.4, cx, 0.0, r_deck + 0.4, uv_scale=0.25)
    # Warm tiled upper viewing terrace slab
    b.add_cylinder_y("mat_stucco_cream", cx, 0.0, 0.0, 0.16, r_deck - 0.1, r_deck - 0.1, segs=segs, angle_start=-math.pi * 0.5, angle_span=math.pi)

    # Art Deco curved stone balustrade railing & stepped pedestals around cliff rim!
    for i in range(segs + 1):
        a = -math.pi * 0.5 + (i / segs) * math.pi
        ca, sa = math.cos(a), math.sin(a)
        px, pz = cx + ca * (r_deck - 0.42), sa * (r_deck - 0.42)
        if i % 3 == 0:
            # Stepped stone pedestal with bronze accent cap
            b.add_box("mat_limestone", px - 0.34, 0.16, pz - 0.34, px + 0.34, 1.18, pz + 0.34)
            b.add_box("mat_stucco_cream", px - 0.38, 1.18, pz - 0.38, px + 0.38, 1.28, pz + 0.38)
            b.add_box("mat_trim_bronze", px - 0.22, 1.28, pz - 0.22, px + 0.22, 1.34, pz + 0.22)
        else:
            b.add_cylinder_y("mat_stucco_cream", px, pz, 0.22, 1.06, 0.08, 0.07, segs=8)
    # Continuous curved stone coping rail along rim
    rim_pts = [(cx + math.cos(-math.pi * 0.5 + (i / segs) * math.pi) * (r_deck - 0.42), 1.08, math.sin(-math.pi * 0.5 + (i / segs) * math.pi) * (r_deck - 0.42)) for i in range(segs + 1)]
    b.add_tube("mat_stucco_cream", rim_pts, radius=0.14, segs=8)

    # Architectural Curved Timber & Bronze Shade Pergola along rear terrace arc!
    for i in range(7):
        a = -math.pi * 0.36 + (i / 6.0) * (math.pi * 0.72)
        ca, sa = math.cos(a), math.sin(a)
        p_in = (cx + ca * 4.5, 0.16, sa * 4.5)
        p_out = (cx + ca * 8.2, 0.16, sa * 8.2)
        b.add_cylinder_y("mat_limestone", p_in[0], p_in[2], 0.16, 3.65, 0.22, 0.18, segs=10)
        b.add_cylinder_y("mat_trim_bronze", p_out[0], p_out[2], 0.16, 3.45, 0.11, 0.10, segs=8)
        b.add_tube("mat_wood_teak", [(cx + ca * 4.1, 3.68, sa * 4.1), (cx + ca * 8.8, 3.48, sa * 8.8)], radius=0.11, segs=6)
    # Curved pergola cross-slats
    for r_slat in (4.8, 5.6, 6.4, 7.2, 8.0):
        slat_pts = [(cx + math.cos(-math.pi * 0.38 + (k / 12.0) * math.pi * 0.76) * r_slat, 3.66 - (r_slat - 4.8) * 0.05, math.sin(-math.pi * 0.38 + (k / 12.0) * math.pi * 0.76) * r_slat) for k in range(13)]
        b.add_tube("mat_wood_teak", slat_pts, radius=0.06, segs=6)

    # Twin pedestal brass tourist scenic binoculars overlooking Isla Solmara!
    for zb in (-3.2, 3.2):
        bx = cx + r_deck - 1.5
        b.add_cylinder_y("mat_iron_dark", bx, zb, 0.16, 1.38, 0.08, 0.06, segs=8)
        b.add_box("mat_trim_brass", bx - 0.18, 1.38, zb - 0.16, bx + 0.26, 1.54, zb + 0.16)

    return b.export_glb(OUT_MODELS / "mirador_overlook.glb")


def build_harbor_warehouse() -> dict:
    """34m x 18m Puerto Calma industrial shipping warehouse with corrugated siding, loading dock, roll-up doors & clerestory windows."""
    b = GlbBuilder("harbor_warehouse")
    HX, HZ = 9.0, 17.0  # 18m deep along X, 34m long along Z
    H_WALL = 8.8

    # Raised concrete loading dock plinth (-2.5..1.1m) + wide +X loading apron (+2.6m)
    b.add_box("mat_concrete_dark", -HX, -2.5, -HZ, HX + 2.6, 1.1, HZ, uv_scale=0.25)
    # Main corrugated steel warehouse body
    b.add_box("mat_corrugated", -HX, 1.1, -HZ, HX, H_WALL, HZ, uv_scale=0.35)
    # Shallow industrial pitched corrugated gable roof (Y=8.8..11.2m) + rooftop ridge vent!
    add_gable_roof(b, -HX, HX, -HZ, HZ, H_WALL, 2.35, overhang=0.65, ridge_along_z=True, roof_mat="mat_corrugated", gable_mat="mat_corrugated", trim_mat="mat_iron_dark")
    b.add_box("mat_iron_dark", -1.4, H_WALL + 2.1, -12.0, 1.4, H_WALL + 2.95, 12.0)

    # Structural exterior dark-steel vertical H-beam frames along both long sides
    for i in range(9):
        zb = -16.5 + i * 4.125
        b.add_box("mat_iron_dark", HX - 0.05, 1.1, zb - 0.16, HX + 0.28, H_WALL + 0.1, zb + 0.16)
        b.add_box("mat_iron_dark", -HX - 0.28, 1.1, zb - 0.16, -HX + 0.05, H_WALL + 0.1, zb + 0.16)

    # 4 Huge Industrial Roll-Up Cargo Bay Doors on +X loading dock + steel loading canopy & warm dock lights!
    for zd in (-12.4, -4.1, 4.1, 12.4):
        b.add_box("mat_iron_dark", HX - 0.02, 1.1, zd - 2.15, HX + 0.18, 5.15, zd + 2.15)
        b.add_box("mat_concrete_dark", HX + 0.08, 1.15, zd - 1.95, HX + 0.22, 4.95, zd + 1.95)
        # Yellow safety dock bumpers & bollards
        b.add_box("mat_neon_gold", HX + 2.42, 0.45, zd - 2.15, HX + 2.66, 1.12, zd - 1.85)
        b.add_box("mat_neon_gold", HX + 2.42, 0.45, zd + 1.85, HX + 2.66, 1.12, zd + 2.15)
    # Continuous overhanging steel loading canopy
    b.add_box("mat_iron_dark", HX, 5.55, -16.6, HX + 3.2, 5.85, 16.6)
    for zs in (-12.4, -4.1, 4.1, 12.4):
        b.add_box("mat_soffit_warm", HX + 1.2, 5.48, zs - 1.1, HX + 1.8, 5.56, zs + 1.1)

    # High Continuous Glowing Industrial Clerestory Factory Windows on BOTH +X and -X!
    b.add_quad_oriented("mat_window_parallax", (HX + 0.06, 6.45, 16.0), (HX + 0.06, 6.45, -16.0), (HX + 0.06, 8.25, -16.0), (HX + 0.06, 8.25, 16.0), uv_rect=(0.0, 0.0, 8.0, 1.0))
    b.add_quad_oriented("mat_window_parallax", (-HX - 0.06, 6.45, -16.0), (-HX - 0.06, 6.45, 16.0), (-HX - 0.06, 8.25, 16.0), (-HX - 0.06, 8.25, -16.0), uv_rect=(0.0, 0.0, 8.0, 1.0))

    # Puerto Calma Industrial Warehouse Signboard centered on front facade (`sign_puerto_calma.png`)
    b.add_box("mat_iron_dark", HX + 0.05, 6.0, -4.2, HX + 0.25, 8.6, 4.2)
    b.add_quad_oriented("mat_sign_face", (HX + 0.27, 6.08, 4.12), (HX + 0.27, 6.08, -4.12), (HX + 0.27, 8.52, -4.12), (HX + 0.27, 8.52, 4.12), uv_rect=(0.0, 0.0, 1.0, 1.0))

    return b.export_glb(OUT_MODELS / "harbor_warehouse.glb")


def build_shipping_container() -> dict:
    """12.2m x 2.44m x 2.6m ISO 40ft corrugated steel shipping container with 3D ribs, corner castings & lock bars."""
    b = GlbBuilder("shipping_container")
    HX, HY, HZ = 1.22, 2.60, 6.10  # 2.44m wide, 2.6m tall, 12.2m long

    # Core structural box
    b.add_box("mat_container", -HX + 0.05, 0.04, -HZ + 0.06, HX - 0.05, HY - 0.04, HZ - 0.06, uv_scale=0.5)
    # Top & bottom steel frame rails
    b.add_box("mat_container", -HX, 0.0, -HZ, HX, 0.16, HZ, uv_scale=0.5)
    b.add_box("mat_container", -HX, HY - 0.16, -HZ, HX, HY, HZ, uv_scale=0.5)
    # 20 Genuine 3D Corrugated Vertical Ribs along both long sides (+/-X)
    for i in range(20):
        zr = -5.65 + (11.30 * i) / 19.0
        b.add_box("mat_container", HX - 0.05, 0.18, zr - 0.13, HX + 0.02, HY - 0.18, zr + 0.13, uv_scale=0.8)
        b.add_box("mat_container", -HX - 0.02, 0.18, zr - 0.13, -HX + 0.05, HY - 0.18, zr + 0.13, uv_scale=0.8)
    # 8 Heavy dark-iron ISO corner castings + vertical corner posts
    for sx in (-1, 1):
        for sz in (-1, 1):
            b.add_box("mat_container", sx * HX - 0.14 * sx, 0.0, sz * HZ - 0.14 * sz, sx * HX + 0.02 * sx, HY, sz * HZ + 0.02 * sz)
            b.add_box("mat_iron_dark", sx * HX - 0.16 * sx, 0.0, sz * HZ - 0.16 * sz, sx * HX + 0.03 * sx, 0.22, sz * HZ + 0.03 * sz)
            b.add_box("mat_iron_dark", sx * HX - 0.16 * sx, HY - 0.22, sz * HZ - 0.16 * sz, sx * HX + 0.03 * sx, HY + 0.02, sz * HZ + 0.03 * sz)
    # Recessed Double End Doors (+Z) with 4 Vertical Steel Locking Bars!
    b.add_box("mat_iron_dark", -0.02, 0.18, HZ - 0.06, 0.02, HY - 0.18, HZ + 0.01)
    for xl in (-0.82, -0.32, 0.32, 0.82):
        b.add_cylinder_y("mat_trim_chrome", xl, HZ + 0.01, 0.24, HY - 0.24, 0.024, 0.024, segs=6)

    return b.export_glb(OUT_MODELS / "shipping_container.glb")


def build_harbor_gantry_crane() -> dict:
    """34m tall, 26m+ span Puerto Calma Ship-to-Shore Container Gantry Crane with lattice portal, cab & spreader boom."""
    b = GlbBuilder("harbor_gantry_crane")

    # Twin rail bogie bases (X=-6.2 and X=+6.2, Z=-8.0..+8.0, anchored -1.5..0.9m)
    for sx in (-6.2, 6.2):
        b.add_box("mat_iron_dark", sx - 0.85, -1.5, -8.5, sx + 0.85, 0.95, 8.5)
        for sz in (-7.2, -5.8, 5.8, 7.2):
            b.add_cylinder_y("mat_concrete_dark", sx, sz, -0.3, 0.85, 0.62, 0.62, segs=8)

    # 4 Towering Inclined Steel Portal Legs (rising from X=±6.2, Z=±6.8 up to X=±4.5, Z=±5.4 at Y=23.5m)
    legs_bot = [(6.2, 0.9, 6.8), (6.2, 0.9, -6.8), (-6.2, 0.9, 6.8), (-6.2, 0.9, -6.8)]
    legs_top = [(4.6, 23.5, 5.4), (4.6, 23.5, -5.4), (-4.6, 23.5, 5.4), (-4.6, 23.5, -5.4)]
    for lb, lt in zip(legs_bot, legs_top):
        b.add_tube("mat_crane_red", [lb, lt], radius=0.46, segs=8)

    # Heavy Portal Horizontal Cross-Beams (allowing trucks/containers to drive underneath at Y=11.5m & Y=22.8m!)
    for y_beam, rx, rz in [(11.5, 5.4, 6.1), (22.8, 4.6, 5.4)]:
        b.add_box("mat_crane_red", rx - 0.45, y_beam - 0.55, -rz, rx + 0.45, y_beam + 0.55, rz)
        b.add_box("mat_crane_red", -rx - 0.45, y_beam - 0.55, -rz, -rx + 0.45, y_beam + 0.55, rz)
        b.add_box("mat_crane_red", -rx, y_beam - 0.55, rz - 0.45, rx, y_beam + 0.55, rz + 0.45)
        b.add_box("mat_crane_red", -rx, y_beam - 0.55, -rz - 0.45, rx, y_beam + 0.55, -rz + 0.45)

    # Diagonal Steel X-Bracing between upper portal sections
    b.add_tube("mat_crane_red", [(5.4, 11.5, 6.1), (4.6, 22.8, -5.4)], radius=0.22, segs=6)
    b.add_tube("mat_crane_red", [(5.4, 11.5, -6.1), (4.6, 22.8, 5.4)], radius=0.22, segs=6)
    b.add_tube("mat_crane_red", [(-5.4, 11.5, 6.1), (-4.6, 22.8, -5.4)], radius=0.22, segs=6)
    b.add_tube("mat_crane_red", [(-5.4, 11.5, -6.1), (-4.6, 22.8, 5.4)], radius=0.22, segs=6)

    # Upper A-Frame Apex Mast rising from Y=23.5m to Y=34.2m!
    for sz in (-5.4, 5.4):
        b.add_tube("mat_crane_red", [(4.6, 23.5, sz), (0.0, 34.2, sz * 0.65)], radius=0.36, segs=8)
        b.add_tube("mat_crane_red", [(-4.6, 23.5, sz), (0.0, 34.2, sz * 0.65)], radius=0.36, segs=8)
    b.add_box("mat_crane_red", -0.55, 33.6, -3.9, 0.55, 34.6, 3.9)

    # Long Overhanging Horizontal Container Boom (X=-11.0 .. +25.0m at Y=23.5m — 36m total girder jutting over ships!)
    for sz in (-2.4, 2.4):
        b.add_box("mat_crane_red", -11.0, 22.7, sz - 0.35, 25.0, 24.3, sz + 0.35)
    for xb in range(-10, 26, 4):
        b.add_box("mat_crane_red", xb - 0.2, 23.8, -2.4, xb + 0.2, 24.3, 2.4)
    # High-tension steel forestay & backstay suspension cables from 34m apex to boom tip & tail!
    for sz, az in [(-2.4, -3.5), (2.4, 3.5)]:
        b.add_tube("mat_iron_dark", [(0.0, 34.2, az), (23.5, 24.2, sz)], radius=0.11, segs=6)
        b.add_tube("mat_iron_dark", [(0.0, 34.2, az), (12.5, 24.2, sz)], radius=0.10, segs=6)
        b.add_tube("mat_iron_dark", [(0.0, 34.2, az), (-10.2, 24.2, sz)], radius=0.12, segs=6)

    # Machinery House on upper deck + Glass-Fronted Operator Cab & Suspended Container Spreader!
    b.add_box("mat_tower_white", -6.5, 24.3, -3.4, 2.5, 27.6, 3.4, uv_scale=0.35)
    # Trolley + Operator Cab positioned out over shipping quay at X = +13.5m
    b.add_box("mat_iron_dark", 11.8, 21.8, -2.5, 15.2, 22.8, 2.5)
    b.add_box("mat_tower_white", 12.2, 19.6, -1.3, 14.8, 21.8, 1.3)
    b.add_quad_oriented("mat_glass_dark", (14.84, 19.9, 1.15), (14.84, 19.9, -1.15), (14.84, 21.5, -1.15), (14.84, 21.5, 1.15))
    b.add_box("mat_soffit_warm", 12.6, 21.4, -0.9, 14.4, 21.7, 0.9)
    # Suspended Yellow-Gold Spreader Beam on 4 steel hoist cables at Y=12.5m!
    for cx_c in (12.4, 14.6):
        for cz_c in (-1.8, 1.8):
            b.add_tube("mat_iron_dark", [(cx_c, 21.8, cz_c), (cx_c, 12.6, cz_c)], radius=0.045, segs=6)
    b.add_box("mat_neon_gold", 12.1, 12.0, -2.1, 14.9, 12.65, 2.1)

    # Top Red Aviation Warning Beacons
    b.add_sphere("mat_beacon_red", (0.0, 35.0, -3.5), 0.36, 0.36, 0.36, stacks=6, slices=8)
    b.add_sphere("mat_beacon_red", (0.0, 35.0, 3.5), 0.36, 0.36, 0.36, stacks=6, slices=8)
    b.add_sphere("mat_beacon_red", (25.0, 24.6, 0.0), 0.32, 0.32, 0.32, stacks=6, slices=8)

    return b.export_glb(OUT_MODELS / "harbor_gantry_crane.glb")


# ============================================================================
# GROUP 4 — 5 HIGH-CONTRAST DARK-ENAMEL ISLAND NEON & HARBOR SIGN TEXTURES
# ============================================================================

def _draw_crisp_neon_text(
    base: Image.Image,
    pos: tuple[float, float],
    text: str,
    font: ImageFont.FreeTypeFont | ImageFont.ImageFont,
    glow_rgb: tuple[int, int, int],
    blur_wide: float = 12.0,
    blur_mid: float = 4.0,
    stroke_w: int = 3,
) -> Image.Image:
    w, h = base.size
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.text(pos, text, font=font, fill=(*glow_rgb, 235), anchor="mm", stroke_width=stroke_w + 2, stroke_fill=(*glow_rgb, 235))
    wide = layer.filter(ImageFilter.GaussianBlur(radius=blur_wide))
    wide.putalpha(wide.getchannel("A").point(lambda a: int(a * 0.50)))
    mid = layer.filter(ImageFilter.GaussianBlur(radius=blur_mid))

    out = Image.alpha_composite(base, wide)
    out = Image.alpha_composite(out, mid)
    d_out = ImageDraw.Draw(out)
    core = (int(glow_rgb[0] * 0.42 + 148), int(glow_rgb[1] * 0.42 + 145), int(glow_rgb[2] * 0.42 + 142))
    d_out.text(pos, text, font=font, fill=(*glow_rgb, 255), anchor="mm", stroke_width=stroke_w + 1, stroke_fill=(*glow_rgb, 255))
    d_out.text(pos, text, font=font, fill=(*core, 255), anchor="mm")
    return out


def _draw_crisp_neon_border(base: Image.Image, rect: tuple[int, int, int, int], rgb: tuple[int, int, int], width: int = 6, radius: int = 22) -> Image.Image:
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle(rect, radius=radius, outline=(*rgb, 230), width=width + 2)
    g = layer.filter(ImageFilter.GaussianBlur(radius=9.0))
    g.putalpha(g.getchannel("A").point(lambda a: int(a * 0.52)))
    out = Image.alpha_composite(base, g)
    ImageDraw.Draw(out).rounded_rectangle(rect, radius=radius, outline=(*rgb, 255), width=width)
    return out


def generate_island_signs() -> list[Path]:
    OUT_SIGNS.mkdir(parents=True, exist_ok=True)
    saved: list[Path] = []
    W, H = 1024, 512

    # 1. SOLMARA TOWER — Bold Gold & Electric Cyan Rooftop Skyline Neon
    img = Image.new("RGBA", (W, H), (8, 10, 18, 255))
    ImageDraw.Draw(img).rounded_rectangle((12, 12, W - 12, H - 12), radius=24, outline=(140, 112, 54, 255), width=8)
    img = _draw_crisp_neon_border(img, (28, 28, W - 28, H - 28), (28, 224, 255), width=6, radius=18)
    img = _draw_crisp_neon_text(img, (W // 2, 185), "SOLMARA", load_font(154, True), (255, 188, 52), blur_wide=13, blur_mid=4, stroke_w=3)
    img = _draw_crisp_neon_border(img, (86, 278, W - 86, 286), (255, 62, 124), width=4, radius=4)
    img = _draw_crisp_neon_text(img, (W // 2, 376), "T O W E R", load_font(94, True), (32, 228, 255), blur_wide=12, blur_mid=4, stroke_w=2)
    p = OUT_SIGNS / "sign_solmara_tower.png"
    img.save(p)
    saved.append(p)

    # 2. CANTINA EL MIRADOR — Warm Amber & Coral Village Cantina Neon
    img = Image.new("RGBA", (W, H), (10, 9, 14, 255))
    ImageDraw.Draw(img).rounded_rectangle((14, 14, W - 14, H - 14), radius=28, outline=(168, 96, 52, 255), width=8)
    img = _draw_crisp_neon_border(img, (30, 30, W - 30, H - 30), (255, 174, 46), width=6, radius=20)
    img = _draw_crisp_neon_text(img, (W // 2, 146), "CANTINA", load_font(104, True), (255, 92, 64), blur_wide=12, blur_mid=4, stroke_w=3)
    img = _draw_crisp_neon_text(img, (W // 2, 286), "EL MIRADOR", load_font(124, True), (255, 184, 52), blur_wide=13, blur_mid=4, stroke_w=3)
    img = _draw_crisp_neon_text(img, (W // 2, 408), "TAPAS  •  MEZCAL  •  VISTA AL MAR", load_font(36, True), (48, 236, 176), blur_wide=8, blur_mid=3, stroke_w=1)
    p = OUT_SIGNS / "sign_cantina_mirador.png"
    img.save(p)
    saved.append(p)

    # 3. RUTA 7 • GAS & DINER — Classic Retro Coastal Turquoise & Red Roadside Neon
    img = Image.new("RGBA", (W, H), (8, 12, 18, 255))
    ImageDraw.Draw(img).rounded_rectangle((14, 14, W - 14, H - 14), radius=34, outline=(176, 186, 196, 255), width=8)
    img = _draw_crisp_neon_border(img, (32, 32, W - 32, H - 32), (30, 228, 234), width=6, radius=24)
    img = _draw_crisp_neon_border(img, (50, 50, W - 50, H - 50), (255, 64, 58), width=4, radius=18)
    img = _draw_crisp_neon_text(img, (W // 2, 176), "RUTA  7", load_font(154, True), (255, 70, 58), blur_wide=14, blur_mid=4, stroke_w=4)
    img = _draw_crisp_neon_text(img, (W // 2, 344), "GAS  •  DINER  24H", load_font(76, True), (32, 232, 236), blur_wide=11, blur_mid=4, stroke_w=2)
    p = OUT_SIGNS / "sign_ruta7_gas.png"
    img.save(p)
    saved.append(p)

    # 4. MARISCOS BAHÍA — Vibrant Coastal Seafood Bar Neon for Puerto Norte
    img = Image.new("RGBA", (W, H), (7, 13, 20, 255))
    ImageDraw.Draw(img).rounded_rectangle((14, 14, W - 14, H - 14), radius=28, outline=(72, 164, 168, 255), width=8)
    img = _draw_crisp_neon_border(img, (30, 30, W - 30, H - 30), (36, 232, 224), width=6, radius=20)
    img = _draw_crisp_neon_text(img, (W // 2, 162), "MARISCOS", load_font(124, True), (34, 234, 226), blur_wide=13, blur_mid=4, stroke_w=3)
    img = _draw_crisp_neon_text(img, (W // 2, 304), "B A H Í A", load_font(112, True), (255, 86, 114), blur_wide=13, blur_mid=4, stroke_w=3)
    img = _draw_crisp_neon_text(img, (W // 2, 418), "PUERTO NORTE  •  CEVICHE  •  BAR", load_font(36, True), (255, 192, 66), blur_wide=8, blur_mid=3, stroke_w=1)
    p = OUT_SIGNS / "sign_puerto_norte.png"
    img.save(p)
    saved.append(p)

    # 5. PUERTO CALMA • MUELLE 4 — Crisp Industrial Stenciled Harbor Sign
    img = Image.new("RGBA", (W, H), (14, 19, 26, 255))
    d = ImageDraw.Draw(img)
    # Industrial safety yellow/black hazard stripe bar along bottom & top edges
    d.rectangle((14, 14, W - 14, H - 14), outline=(228, 174, 48, 255), width=10)
    for x in range(24, W - 24, 64):
        d.polygon([(x, H - 56), (x + 32, H - 56), (x + 14, H - 24), (x - 18, H - 24)], fill=(224, 168, 42, 255))
    img = _draw_crisp_neon_text(img, (W // 2, 165), "PUERTO CALMA", load_font(118, True), (235, 240, 244), blur_wide=7, blur_mid=2, stroke_w=2)
    img = _draw_crisp_neon_border(img, (72, 256, W - 72, 264), (242, 178, 44), width=5, radius=3)
    img = _draw_crisp_neon_text(img, (W // 2, 344), "MUELLE 4  •  CARGA MARÍTIMA", load_font(54, True), (246, 184, 48), blur_wide=8, blur_mid=2, stroke_w=1)
    p = OUT_SIGNS / "sign_puerto_calma.png"
    img.save(p)
    saved.append(p)

    return saved


def validate_glb(path: Path) -> tuple[list[float], list[float]]:
    data = path.read_bytes()
    assert len(data) > 20, f"GLB too small: {path}"
    magic, version, length = struct.unpack_from("<3I", data, 0)
    assert magic == 0x46546C67 and version == 2 and length == len(data), f"Invalid GLB header: {path}"
    jlen, jtype = struct.unpack_from("<2I", data, 12)
    assert jtype == 0x4E4F534A, f"Invalid JSON chunk: {path}"
    gltf = json.loads(data[20:20 + jlen].decode("utf-8"))
    mn = [1e9, 1e9, 1e9]
    mx = [-1e9, -1e9, -1e9]
    for prim in gltf["meshes"][0]["primitives"]:
        acc = gltf["accessors"][prim["attributes"]["POSITION"]]
        for i in range(3):
            mn[i] = min(mn[i], acc["min"][i])
            mx[i] = max(mx[i], acc["max"][i])
    return mn, mx


def main() -> int:
    OUT_MODELS.mkdir(parents=True, exist_ok=True)
    print("=== Generating 5 Island Neon & Landmark Signs ===")
    signs = generate_island_signs()
    for p in signs:
        assert p.exists() and p.stat().st_size > 2000
        print(f"  [SIGN OK] {p.relative_to(ROOT).as_posix():44s} ({p.stat().st_size // 1024} KB)")

    print("\n=== Generating 20 Isla Solmara Open-World Architectural & Landmark .glb Models ===")
    builders = [
        build_skyscraper_artdeco_tall,
        build_skyscraper_glass_curved,
        build_skyscraper_hotel_twin,
        build_midrise_city_block_a,
        build_midrise_city_block_b,
        build_plaza_fountain,
        build_village_house_a,
        build_village_house_b,
        build_village_chapel,
        build_village_cantina,
        build_market_stall,
        build_fishing_stilt_hut,
        build_fishing_boat_wooden,
        build_gas_station_diner,
        build_lighthouse_solmara,
        build_radio_tower_summit,
        build_mirador_overlook,
        build_harbor_warehouse,
        build_shipping_container,
        build_harbor_gantry_crane,
    ]
    all_mats: set[str] = set()
    for fn in builders:
        m = fn()
        p = Path(m["path"])
        mn, mx = validate_glb(p)
        sz = [round(mx[i] - mn[i], 1) for i in range(3)]
        all_mats.update(m["materials"])
        print(f"  [GLB OK] {p.name:30s} size={str(sz):18s} y=[{mn[1]:5.1f}..{mx[1]:5.1f}] tris={m['tris']:5d} mats={len(m['materials']):2d}")

    print(f"\nGenerated & validated {len(signs)} signs + {len(builders)} .glb models (0 errors).")
    print(f"Unique material slots ({len(all_mats)}): {sorted(all_mats)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
