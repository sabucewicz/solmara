#!/usr/bin/env python3
"""
Generates high-craft, game-ready (~260-850 tris) botanical tropical trees,
Sierra de Oro highland pines, and ornate Art Deco boulevard streetlamps for
60+ FPS MultiMesh instancing across the 3.6 km Isla Solmara island.
"""

from __future__ import annotations

import math
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))

from glb_builder import GlbBuilder, MATERIAL_LIBRARY  # noqa: E402

OUT_MODELS = ROOT / "assets" / "models" / "generated_island"
OUT_FOLIAGE = ROOT / "assets" / "textures" / "foliage"
OUT_MODELS.mkdir(parents=True, exist_ok=True)
OUT_FOLIAGE.mkdir(parents=True, exist_ok=True)


def _register_extra_materials() -> None:
    MATERIAL_LIBRARY["mat_tree_leaf"] = {"color": (0.20, 0.46, 0.16, 1.0), "rough": 0.52, "metal": 0.0}
    MATERIAL_LIBRARY["mat_pine_needle"] = {"color": (0.11, 0.30, 0.13, 1.0), "rough": 0.58, "metal": 0.0}
    MATERIAL_LIBRARY["mat_lamp_glass"] = {"color": (1.0, 0.86, 0.64, 0.85), "rough": 0.22, "metal": 0.04}
    MATERIAL_LIBRARY["mat_lamp_bulb"] = {"color": (1.0, 0.90, 0.72, 1.0), "rough": 0.18, "metal": 0.0}


def generate_foliage_textures() -> None:
    """Create crisp 512x512 alpha-masked botanical tropical leaf cluster & pine bough textures."""
    sz = 512
    alb = Image.new("RGBA", (sz, sz), (24, 64, 22, 0))
    draw = ImageDraw.Draw(alb)
    rng = random.Random(4021)

    cx, cy = sz // 2, sz - 28
    for ang_deg, length in [(-42, 230), (-18, 310), (0, 360), (20, 305), (44, 225)]:
        ang = math.radians(ang_deg - 90.0)
        ex = cx + math.cos(ang) * length
        ey = cy + math.sin(ang) * length
        draw.line([(cx, cy), (ex, ey)], fill=(54, 42, 28, 255), width=6)

    for _ in range(92):
        t = rng.uniform(0.16, 0.96)
        spread = math.sin(t * math.pi) * 188.0 + 36.0
        lx = cx + rng.uniform(-spread, spread)
        ly = cy - t * 415.0 + rng.uniform(-22, 22)
        if math.hypot(lx - cx, (ly - (cy - 220)) * 1.05) > 218:
            continue
        ang = math.atan2(ly - (cy - 60), lx - cx) + rng.uniform(-0.65, 0.65)
        lw = rng.uniform(36, 70)
        lh = rng.uniform(16, 29)
        shade = rng.uniform(0.68, 1.22)
        r = int(min(255, max(16, 34 * shade + rng.uniform(-6, 10))))
        g = int(min(255, max(48, 108 * shade + rng.uniform(-10, 14))))
        b = int(min(255, max(14, 28 * shade + rng.uniform(-5, 8))))

        pts = []
        for k in range(10):
            u = k / 10.0 * math.tau
            px = math.cos(u) * lw * 0.5
            py = math.sin(u) * lh * 0.5 * (1.0 - 0.25 * math.cos(u))
            rx = lx + px * math.cos(ang) - py * math.sin(ang)
            ry = ly + px * math.sin(ang) + py * math.cos(ang)
            pts.append((rx, ry))
        draw.polygon(pts, fill=(r, g, b, 255))
        mx0 = lx - math.cos(ang) * lw * 0.42
        my0 = ly - math.sin(ang) * lw * 0.42
        mx1 = lx + math.cos(ang) * lw * 0.40
        my1 = ly + math.sin(ang) * lw * 0.40
        draw.line([(mx0, my0), (mx1, my1)], fill=(min(255, r + 26), min(255, g + 34), min(255, b + 16), 255), width=2)

    rgb_bg = Image.new("RGB", (sz, sz), (32, 92, 26))
    rgb_bg.paste(alb.convert("RGB"), mask=alb.split()[3])
    out = Image.merge("RGBA", (*rgb_bg.split(), alb.split()[3]))
    out.save(OUT_FOLIAGE / "tropical_leaf_albedo.png")

    palb = Image.new("RGBA", (sz, sz), (16, 46, 20, 0))
    pdraw = ImageDraw.Draw(palb)
    rng2 = random.Random(8812)
    pdraw.line([(cx, sz - 18), (cx, 54)], fill=(58, 38, 24, 255), width=8)
    for branch_y in range(85, sz - 50, 24):
        span = 45 + (branch_y / float(sz)) * 188.0
        for side in (-1.0, 1.0):
            bx = cx + side * span
            by = branch_y + rng2.uniform(-10, 16)
            pdraw.line([(cx, branch_y + 10), (bx, by)], fill=(52, 36, 22, 255), width=4)
            for s_i in range(20):
                ft = (s_i + 0.5) / 20.0
                nx = cx + (bx - cx) * ft
                ny = (branch_y + 10) + (by - (branch_y + 10)) * ft
                for _ in range(4):
                    na = rng2.uniform(-1.35, 1.35) + (0.0 if side > 0 else math.pi)
                    nl = rng2.uniform(22, 48)
                    sh = rng2.uniform(0.72, 1.24)
                    col = (int(20 * sh), int(72 * sh), int(28 * sh), 255)
                    pdraw.line([(nx, ny), (nx + math.cos(na) * nl, ny + math.sin(na) * nl)], fill=col, width=3)

    prgb = Image.new("RGB", (sz, sz), (20, 68, 26))
    prgb.paste(palb.convert("RGB"), mask=palb.split()[3])
    pout = Image.merge("RGBA", (*prgb.split(), palb.split()[3]))
    pout.save(OUT_FOLIAGE / "pine_bough_albedo.png")


def _add_tapered_tube(
    b: GlbBuilder,
    mat: str,
    pts: list[tuple[float, float, float, float]],
    sides: int = 7,
    uv_v_scale: float = 0.5,
) -> None:
    rings: list[list[tuple[float, float, float]]] = []
    v_acc = 0.0
    v_coords: list[float] = []
    for i, (px, py, pz, rad) in enumerate(pts):
        if i > 0:
            dx = px - pts[i - 1][0]
            dy = py - pts[i - 1][1]
            dz = pz - pts[i - 1][2]
            v_acc += math.sqrt(dx * dx + dy * dy + dz * dz) * uv_v_scale
        v_coords.append(v_acc)
        if i == 0:
            tx, ty, tz = pts[1][0] - px, pts[1][1] - py, pts[1][2] - pz
        elif i == len(pts) - 1:
            tx, ty, tz = px - pts[i - 1][0], py - pts[i - 1][1], pz - pts[i - 1][2]
        else:
            tx, ty, tz = pts[i + 1][0] - pts[i - 1][0], pts[i + 1][1] - pts[i - 1][1], pts[i + 1][2] - pts[i - 1][2]
        tl = math.sqrt(tx * tx + ty * ty + tz * tz) or 1.0
        tx, ty, tz = tx / tl, ty / tl, tz / tl
        up = (1.0, 0.0, 0.0) if abs(ty) > 0.9 else (0.0, 1.0, 0.0)
        s1x = ty * up[2] - tz * up[1]
        s1y = tz * up[0] - tx * up[2]
        s1z = tx * up[1] - ty * up[0]
        s1l = math.sqrt(s1x * s1x + s1y * s1y + s1z * s1z) or 1.0
        s1x, s1y, s1z = s1x / s1l, s1y / s1l, s1z / s1l
        s2x = ty * s1z - tz * s1y
        s2y = tz * s1x - tx * s1z
        s2z = tx * s1y - ty * s1x

        ring = []
        for k in range(sides):
            a = (k / float(sides)) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            ring.append((
                px + (s1x * ca + s2x * sa) * rad,
                py + (s1y * ca + s2y * sa) * rad,
                pz + (s1z * ca + s2z * sa) * rad,
            ))
        rings.append(ring)

    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        v0, v1 = v_coords[i], v_coords[i + 1]
        for k in range(sides):
            kn = (k + 1) % sides
            u0 = k / float(sides)
            u1 = (k + 1) / float(sides)
            b.add_quad_oriented(mat, r0[k], r0[kn], r1[kn], r1[k], uv_rect=(u0, v1, u1, v0))


def _add_arched_foliage_card(
    b: GlbBuilder,
    mat: str,
    origin: tuple[float, float, float],
    yaw: float,
    pitch: float,
    roll: float,
    width: float,
    length: float,
    arch_drop: float,
) -> None:
    cy, sy = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    cr, sr = math.cos(roll), math.sin(roll)

    def xform(lx: float, ly: float, lz: float) -> tuple[float, float, float]:
        x1 = lx * cr - ly * sr
        y1 = lx * sr + ly * cr
        z1 = lz
        y2 = y1 * cp - z1 * sp
        z2 = y1 * sp + z1 * cp
        x2 = x1
        x3 = x2 * cy + z2 * sy
        z3 = -x2 * sy + z2 * cy
        return (origin[0] + x3, origin[1] + y2, origin[2] + z3)

    hw = width * 0.5
    s0_l = xform(-hw * 0.65, 0.08, 0.0)
    s0_m = xform(0.0, 0.0, 0.0)
    s0_r = xform(hw * 0.65, 0.08, 0.0)

    s1_l = xform(-hw, 0.16 - arch_drop * 0.25, length * 0.52)
    s1_m = xform(0.0, 0.28 - arch_drop * 0.18, length * 0.52)
    s1_r = xform(hw, 0.16 - arch_drop * 0.25, length * 0.52)

    s2_l = xform(-hw * 0.72, -arch_drop, length)
    s2_m = xform(0.0, 0.10 - arch_drop * 0.85, length)
    s2_r = xform(hw * 0.72, -arch_drop, length)

    # uv_rect=(u0, v0_top, u1, v1_bottom): tip has v=0, stem base has v=1 (matches invert_uv_y=true!)
    b.add_quad_oriented(mat, s0_l, s0_m, s1_m, s1_l, uv_rect=(0.0, 0.5, 0.5, 1.0))
    b.add_quad_oriented(mat, s0_m, s0_r, s1_r, s1_m, uv_rect=(0.5, 0.5, 1.0, 1.0))
    b.add_quad_oriented(mat, s1_l, s1_m, s2_m, s2_l, uv_rect=(0.0, 0.0, 0.5, 0.5))
    b.add_quad_oriented(mat, s1_m, s1_r, s2_r, s2_m, uv_rect=(0.5, 0.0, 1.0, 0.5))


def build_tropical_tree(filename: str, seed: int, height: float, crown_spread: float) -> int:
    rng = random.Random(seed)
    b = GlbBuilder(filename.replace(".glb", ""))

    trunk_pts = [
        (0.0, -0.8, 0.0, 0.44),
        (0.02, 0.5, -0.02, 0.30),
        (0.10, height * 0.32, 0.06, 0.24),
        (0.16, height * 0.58, 0.12, 0.19),
        (0.12, height * 0.78, 0.08, 0.12),
    ]
    _add_tapered_tube(b, "mat_palm_bark", trunk_pts, sides=7, uv_v_scale=0.45)

    crown_base = (0.14, height * 0.58, 0.10)
    for bi in range(5):
        ang = bi * (math.tau / 5.0) + rng.uniform(-0.22, 0.22)
        blen = crown_spread * rng.uniform(0.75, 1.05)
        bh = height * rng.uniform(0.76, 0.96)
        tip = (
            crown_base[0] + math.cos(ang) * blen * 0.68,
            bh,
            crown_base[2] + math.sin(ang) * blen * 0.68,
        )
        mid = (
            (crown_base[0] + tip[0]) * 0.5,
            (crown_base[1] + tip[1]) * 0.52 + 0.35,
            (crown_base[2] + tip[2]) * 0.5,
        )
        _add_tapered_tube(
            b, "mat_palm_bark",
            [(crown_base[0], crown_base[1], crown_base[2], 0.14), (mid[0], mid[1], mid[2], 0.10), (tip[0], tip[1], tip[2], 0.05)],
            sides=5, uv_v_scale=0.6
        )
        for k in range(4):
            fyaw = ang + (k - 1.5) * 0.92 + rng.uniform(-0.25, 0.25)
            fpitch = rng.uniform(-0.35, 0.22)
            froll = rng.uniform(-0.35, 0.35)
            fw = crown_spread * rng.uniform(0.68, 0.92)
            fl = crown_spread * rng.uniform(0.72, 1.02)
            _add_arched_foliage_card(b, "mat_tree_leaf", tip, fyaw, fpitch, froll, fw, fl, fl * 0.28)

    top_pos = (0.12, height * 0.86, 0.08)
    for k in range(5):
        fyaw = k * (math.tau / 5.0) + rng.uniform(-0.2, 0.2)
        _add_arched_foliage_card(
            b, "mat_tree_leaf", top_pos, fyaw, rng.uniform(-0.25, 0.15), rng.uniform(-0.25, 0.25),
            crown_spread * 0.85, crown_spread * 0.88, crown_spread * 0.22
        )

    info = b.export_glb(OUT_MODELS / filename)
    return int(info.get("triangles", 0))


def build_mountain_pine(filename: str, seed: int, height: float) -> int:
    rng = random.Random(seed)
    b = GlbBuilder(filename.replace(".glb", ""))

    trunk_pts = [
        (0.0, -0.8, 0.0, 0.36),
        (0.0, 0.8, 0.0, 0.26),
        (0.04, height * 0.45, -0.03, 0.18),
        (0.02, height * 0.78, 0.02, 0.10),
        (0.0, height * 0.96, 0.0, 0.04),
    ]
    _add_tapered_tube(b, "mat_palm_bark", trunk_pts, sides=6, uv_v_scale=0.4)

    tiers = [
        (0.28, 3.8, 6),
        (0.42, 3.3, 6),
        (0.56, 2.7, 5),
        (0.70, 2.1, 5),
        (0.83, 1.5, 4),
        (0.93, 0.95, 4),
    ]
    for frac_y, radius, count in tiers:
        y = height * frac_y
        base_rot = rng.uniform(0.0, math.tau)
        for k in range(count):
            ang = base_rot + k * (math.tau / count) + rng.uniform(-0.18, 0.18)
            _add_arched_foliage_card(
                b, "mat_pine_needle", (0.0, y, 0.0),
                ang, rng.uniform(0.10, 0.26), rng.uniform(-0.15, 0.15),
                radius * 0.85, radius * 1.15, radius * 0.32
            )

    info = b.export_glb(OUT_MODELS / filename)
    return int(info.get("triangles", 0))


def build_boulevard_lamp_lod(filename: str) -> int:
    b = GlbBuilder(filename.replace(".glb", ""))
    b.add_cylinder_y("mat_iron_dark", 0.0, 0.0, 0.0, 0.56, 0.20, 0.14, segs=8)
    b.add_cylinder_y("mat_iron_dark", 0.0, 0.0, 0.52, 3.74, 0.11, 0.065, segs=8)
    b.add_box("mat_iron_dark", -0.29, 3.29, -0.028, 0.29, 3.35, 0.028)
    b.add_cylinder_y("mat_iron_dark", 0.0, 0.0, 3.70, 3.79, 0.15, 0.19, segs=6)
    b.add_cylinder_y("mat_lamp_glass", 0.0, 0.0, 3.79, 4.26, 0.17, 0.22, segs=6)
    b.add_cylinder_y("mat_iron_dark", 0.0, 0.0, 4.25, 4.47, 0.26, 0.03, segs=6)
    b.add_cylinder_y("mat_iron_dark", 0.0, 0.0, 4.45, 4.63, 0.035, 0.015, segs=6)
    info = b.export_glb(OUT_MODELS / filename)
    return int(info.get("triangles", 0))


def main() -> None:
    _register_extra_materials()
    generate_foliage_textures()
    t1 = build_tropical_tree("tropical_tree_a.glb", seed=101, height=9.2, crown_spread=4.4)
    t2 = build_tropical_tree("tropical_tree_b.glb", seed=202, height=7.8, crown_spread=5.1)
    t3 = build_mountain_pine("mountain_pine.glb", seed=303, height=13.5)
    t4 = build_boulevard_lamp_lod("boulevard_lamp_lod.glb")
    print(f"Generated game-ready foliage & lamp LODs: tree_a={t1} tris, tree_b={t2} tris, pine={t3} tris, lamp_lod={t4} tris")


if __name__ == "__main__":
    main()
