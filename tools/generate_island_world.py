#!/usr/bin/env python3
"""
Single Source of Truth generator for the Isla Solmara 3600m x 3600m Open World.

Exports into assets/island/:
  1. island_heightmap.bin  -- 513x513 little-endian float32 exact zero-quantization heightmap
                              (row-major: idx = iz * 513 + ix, X/Z in [-1800, +1800], OCEAN_Y = -1.10)
  2. island_splatmap.png   -- 1024x1024 RGBA8 biome weights (R=sand, G=grass/forest, B=rock/cliff, A=dirt/urban)
  3. island_minimap.png    -- 1024x1024 dark neo-noir topographic & road island map (no baked text)
  4. island_layout.json    -- canonical regions, build pads, bridge spans, conformed road polylines,
                              camera presets, and world telemetry
"""

from __future__ import annotations

import array
import json
import math
import struct
import time
from pathlib import Path
from typing import Any

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "island"

WORLD_SIZE = 3600.0
HALF = 1800.0
OCEAN_Y = -1.10
GRID_N = 513
CELL_SIZE = WORLD_SIZE / (GRID_N - 1)  # 7.03125m


# ============================================================================
# FAST DETERMINISTIC 2D NOISE & MATH HELPERS
# ============================================================================

def _build_perm() -> list[int]:
    p = list(range(256))
    state = 0x501A4A99
    for i in range(255, 0, -1):
        state = (1664525 * state + 1013904223) & 0xFFFFFFFF
        j = state % (i + 1)
        p[i], p[j] = p[j], p[i]
    return p + p


_PERM = _build_perm()
_VAL = [(((_PERM[i] * 73 + 19) & 255) / 255.0) for i in range(512)]


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(e0: float, e1: float, x: float) -> float:
    if e0 == e1:
        return 0.0 if x < e0 else 1.0
    t = (x - e0) / (e1 - e0)
    if t <= 0.0:
        return 0.0
    if t >= 1.0:
        return 1.0
    return t * t * (3.0 - 2.0 * t)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def vnoise(x: float, y: float) -> float:
    perm = _PERM
    val = _VAL
    xi = int(math.floor(x))
    yi = int(math.floor(y))
    xf = x - xi
    yf = y - yi
    u = xf * xf * (3.0 - 2.0 * xf)
    v = yf * yf * (3.0 - 2.0 * yf)
    x0 = xi & 255
    y0 = yi & 255
    x1 = (x0 + 1) & 255
    y1 = (y0 + 1) & 255
    p0 = perm[x0]
    p1 = perm[x1]
    n00 = val[p0 + y0]
    n10 = val[p1 + y0]
    n01 = val[p0 + y1]
    n11 = val[p1 + y1]
    nx0 = n00 + (n10 - n00) * u
    nx1 = n01 + (n11 - n01) * u
    return nx0 + (nx1 - nx0) * v


def fbm4(x: float, y: float) -> float:
    s = 0.0
    a = 0.5
    qx = x
    qy = y
    for _ in range(4):
        s += a * vnoise(qx, qy)
        nx = 0.80 * qx - 0.60 * qy
        ny = 0.60 * qx + 0.80 * qy
        qx = nx * 2.03 + 11.7
        qy = ny * 2.03 + 23.1
        a *= 0.5
    return s


def ridged3(x: float, y: float) -> float:
    s = 0.0
    a = 0.55
    w = 1.0
    qx = x
    qy = y
    for _ in range(3):
        n = 1.0 - abs(vnoise(qx, qy) * 2.0 - 1.0)
        n = n * n * w
        w = clamp(n * 1.4, 0.2, 1.0)
        s += a * n
        nx = 0.80 * qx - 0.60 * qy
        ny = 0.60 * qx + 0.80 * qy
        qx = nx * 2.11 + 17.3
        qy = ny * 2.11 - 9.4
        a *= 0.48
    return s


def rect_sdf(x: float, z: float, x0: float, x1: float, z0: float, z1: float) -> float:
    cx = 0.5 * (x0 + x1)
    cz = 0.5 * (z0 + z1)
    hx = 0.5 * (x1 - x0)
    hz = 0.5 * (z1 - z0)
    dx = abs(x - cx) - hx
    dz = abs(z - cz) - hz
    if dx > 0.0 and dz > 0.0:
        return math.hypot(dx, dz)
    return max(dx, dz)


def ellipse_sdf(x: float, z: float, cx: float, cz: float, rx: float, rz: float, angle_rad: float = 0.0) -> float:
    dx = x - cx
    dz = z - cz
    if angle_rad != 0.0:
        ca = math.cos(angle_rad)
        sa = math.sin(angle_rad)
        rx_p = dx * ca + dz * sa
        rz_p = -dx * sa + dz * ca
        dx, dz = rx_p, rz_p
    nx = dx / rx
    nz = dz / rz
    k = math.hypot(nx, nz)
    return (k - 1.0) * min(rx, rz)


def capsule_sdf(x: float, z: float, x0: float, z0: float, x1: float, z1: float, r: float) -> float:
    vx = x1 - x0
    vz = z1 - z0
    l2 = vx * vx + vz * vz
    if l2 < 1e-6:
        return math.hypot(x - x0, z - z0) - r
    t = clamp(((x - x0) * vx + (z - z0) * vz) / l2, 0.0, 1.0)
    px = x0 + vx * t
    pz = z0 + vz * t
    return math.hypot(x - px, z - pz) - r


def smin(a: float, b: float, k: float) -> float:
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * k * 0.25


def smax(a: float, b: float, k: float) -> float:
    return -smin(-a, -b, k)


def avenida_beach_profile(x: float, z: float) -> float:
    """Matches world/street/avenida_del_sol.gd _beach_height(x, z) inside hero Z in [-100, +100]."""
    if x <= 14.0:
        return 0.0
    if x <= 14.5:
        t = (x - 14.0) / 0.5
        return lerp(-0.34, -0.36, t)
    if x <= 33.0:
        t = (x - 14.5) / 18.5
        return lerp(-0.36, OCEAN_Y, t ** 1.18)
    if x <= 56.0:
        t = (x - 33.0) / 23.0
        return lerp(OCEAN_Y, -4.35, t ** 1.08)
    t = clamp((x - 56.0) / 40.0, 0.0, 1.0)
    return lerp(-4.35, -6.2, t)


# ============================================================================
# 1. CANONICAL ISLAND SILHOUETTE, MOUNTAINS & BUILD PADS
# ============================================================================

def compute_base_height(x: float, z: float) -> float:
    """
    Evaluates the sculpted tropical volcanic landmass, bays, mountains, cliffs,
    and flat/terraced build pads at world (x, z) prior to road carving.
    """
    # Multi-scale domain warp for natural volcanic island shoreline
    wx = (fbm4(x * 0.00145 + 3.1, z * 0.00145 - 2.4) - 0.5) * 165.0
    wz = (fbm4(x * 0.00145 - 7.3, z * 0.00145 + 5.9) - 0.5) * 165.0
    wx += (vnoise(x * 0.0052 + 1.2, z * 0.0052 + 4.8) - 0.5) * 42.0
    wz += (vnoise(x * 0.0052 - 3.9, z * 0.0052 - 1.7) - 0.5) * 42.0

    # Reduce warp right near engineered harbor quay edges, Avenida del Sol & bridge inlet
    eng_avenida = 1.0 - smoothstep(0.0, 85.0, rect_sdf(x, z, -55.0, 60.0, -110.0, 110.0))
    eng_pcalma = 1.0 - smoothstep(0.0, 80.0, rect_sdf(x, z, -515.0, 92.0, 550.0, 1055.0))
    eng_pnorte = 1.0 - smoothstep(0.0, 80.0, rect_sdf(x, z, -30.0, 470.0, -1175.0, -850.0))
    eng_inlet = 1.0 - smoothstep(0.0, 125.0, capsule_sdf(x, z, 540.0, -610.0, 850.0, -610.0, 55.0))
    eng_mask = max(eng_avenida, eng_pcalma, eng_pnorte, eng_inlet)
    warp_scale = lerp(1.0, 0.10, eng_mask)
    px = x + wx * warp_scale
    pz = z + wz * warp_scale

    # --- Positive Landmass Lobes (negative SDF = inside land) ---
    d_core = ellipse_sdf(px, pz, -330.0, 175.0, 475.0, 555.0)
    d_harbor_s = rect_sdf(x, z, -518.0, 82.0, 520.0, 1042.0)  # Puerto Calma crisp harbor quay
    d_sierra = ellipse_sdf(px, pz, -255.0, -455.0, 565.0, 490.0, -0.18)
    d_west_n = ellipse_sdf(px, pz, -830.0, -180.0, 430.0, 460.0, 0.16)
    d_west_mid = ellipse_sdf(px, pz, -935.0, 340.0, 325.0, 325.0, -0.14)  # Aldea Palmar peninsula
    d_west_sw = ellipse_sdf(px, pz, -820.0, 745.0, 365.0, 315.0, 0.34)    # SW headland curving to Puerto Calma
    d_nw_cliff = ellipse_sdf(px, pz, -775.0, -650.0, 455.0, 435.0, -0.25)
    d_east_coast = ellipse_sdf(px, pz, 355.0, -415.0, 405.0, 230.0, -0.40)
    d_faro_pen = ellipse_sdf(px, pz, 825.0, -810.0, 265.0, 185.0, -0.16)
    d_norte = rect_sdf(x, z, -30.0, 495.0, -1162.0, -820.0)               # Puerto Norte quay
    d_lagoon_rim = ellipse_sdf(px, pz, -475.0, -960.0, 390.0, 245.0)

    d_land = smin(d_core, d_harbor_s, 95.0)
    d_land = smin(d_land, d_sierra, 155.0)
    d_land = smin(d_land, d_west_n, 145.0)
    d_land = smin(d_land, d_west_mid, 125.0)
    d_land = smin(d_land, d_west_sw, 130.0)
    d_land = smin(d_land, d_nw_cliff, 140.0)
    d_land = smin(d_land, d_east_coast, 110.0)
    d_land = smin(d_land, d_faro_pen, 85.0)
    d_land = smin(d_land, d_norte, 95.0)
    d_land = smin(d_land, d_lagoon_rim, 105.0)

    # --- Carve the 6 Canonical Bays & Inlets ---
    # 1. East Bay (Playa Solmara & Playa Dorada)
    if z < -100.0:
        t_ne = clamp((-100.0 - z) / 415.0, 0.0, 1.0)
        east_shore_x = 33.0 + 705.0 * (t_ne ** 1.08)
    elif z <= 100.0:
        east_shore_x = 33.0
    elif z <= 560.0:
        t_se = (z - 100.0) / 460.0
        east_shore_x = 33.0 + 52.0 * (t_se * t_se * (3.0 - 2.0 * t_se))
    else:
        east_shore_x = 85.0
    d_east_bay = smax(east_shore_x - x, -525.0 - z, 38.0)
    d_land = smax(d_land, -d_east_bay, 26.0)

    # 2. Continuous Open-Ocean Turquoise Inlet flowing cleanly under Coastal Arch Bridge ((+680,-540)->(+700,-680))
    #    Single continuous capsule channel from inner turquoise bay (+530,-610) straight out to east ocean (+1150,-600)
    d_inlet_chan = capsule_sdf(x, z, 520.0, -610.0, 1220.0, -595.0, 56.0)
    d_inlet_basin = ellipse_sdf(x, z, 545.0, -610.0, 95.0, 68.0)
    d_inlet = smin(d_inlet_chan, d_inlet_basin, 34.0)
    d_land = smax(d_land, -d_inlet, 20.0)

    # 3. South Harbor Bay (Puerto Calma): deep water for Z > +1045 (only east of X=-540 so SW coast curves naturally!)
    d_south_harbor = smax(1045.0 - z, -565.0 - x, 65.0)
    d_land = smax(d_land, -d_south_harbor, 14.0)

    # 4. West Fishing Cove (Aldea Palmar): sheltered crescent bay curving into (-1185, +360)
    d_west_cove = ellipse_sdf(px, pz, -1255.0, 360.0, 118.0, 96.0)
    d_land = smax(d_land, -d_west_cove, 28.0)

    # 5. North Emerald Lagoon (Cala Esmeralda): crescent cove at (-480, -1060) opening north
    d_lagoon_bowl = ellipse_sdf(x, z, -480.0, -1075.0, 115.0, 84.0)
    d_lagoon_mouth = rect_sdf(x, z, -565.0, -395.0, -1680.0, -1075.0)
    d_lagoon = smin(d_lagoon_bowl, d_lagoon_mouth, 40.0)
    d_land = smax(d_land, -d_lagoon, 24.0)

    # 6. North Harbor Bay (Puerto Norte): wide bay opening north of Z < -1165
    d_north_bay = smax(z + 1165.0, max(-95.0 - x, x - 525.0), 38.0)
    d_land = smax(d_land, -d_north_bay, 16.0)

    # Outer world ocean safety margin so map perimeter near ±1800m is deep ocean
    r_edge = max(abs(x), abs(z))
    if r_edge > 1420.0:
        d_land = max(d_land, r_edge - 1420.0)

    # --- Convert Signed Distance to Base Elevation (Seabed -> Shore -> Hills) ---
    if d_land > 0.0:
        t_shallow = smoothstep(0.0, 125.0, d_land)
        t_deep = smoothstep(85.0, 560.0, d_land)
        bed = OCEAN_Y - 0.15 - 5.2 * t_shallow - 15.5 * t_deep
        bed += (fbm4(x * 0.004, z * 0.004) - 0.5) * 2.4 * t_shallow
        if d_inlet < 22.0:
            inlet_core = 1.0 - smoothstep(-10.0, 20.0, d_inlet)
            bed = min(bed, lerp(-3.2, -8.5, inlet_core))
        h = bed
    else:
        inland = -d_land
        coast_rise = smoothstep(0.0, 95.0, inland)
        h = OCEAN_Y + 0.18 + 10.5 * (coast_rise ** 0.85)
        hills_macro = fbm4(x * 0.0016 + 5.4, z * 0.0016 - 3.2)
        hills_med = fbm4(x * 0.0048 - 2.1, z * 0.0048 + 8.6)
        h += (hills_macro * 42.0 + hills_med * 12.0) * smoothstep(25.0, 210.0, inland)

    # --- Sculpt Major Volcanic Mountains, Ridges & Coastal Headlands ---
    land_gate = 1.0 - smoothstep(-24.0, 32.0, d_land)

    # 1. Pico Solmara (Main Peak: (-220, -440), calibrated cleanly to peak at +318.0m!)
    dx_ps = x + 220.0
    dz_ps = z + 440.0
    r_ps = math.hypot(dx_ps, dz_ps)
    if r_ps < 640.0:
        ang_ps = math.atan2(dz_ps, dx_ps)
        ridge_spokes = 0.84 + 0.16 * math.cos(ang_ps * 4.0 + 0.55) + 0.08 * math.sin(ang_ps * 3.0 - 0.8)
        r_eff = r_ps / max(0.64, ridge_spokes)
        volc_ridge = ridged3(x * 0.0048 + 1.2, z * 0.0048 - 4.7)
        # Smooth mountain envelope targeting exact +318m summit without overshooting!
        peak_env = math.exp(-((r_eff / 275.0) ** 1.65))
        peak_target = 316.0 * peak_env + 28.0 * volc_ridge * peak_env * (1.0 - math.exp(-((r_ps / 85.0) ** 2.0)))
        peak_target = min(peak_target, 318.0)
        h = smax(h, lerp(h, peak_target, clamp(peak_env * 1.45, 0.0, 1.0)), 18.0) * land_gate + h * (1.0 - land_gate)

    # 2. Cerro Bruma (West Peak: (-560, -620), calibrated cleanly to +235.0m!)
    dx_cb = x + 560.0
    dz_cb = z + 620.0
    r_cb = math.hypot(dx_cb, dz_cb)
    if r_cb < 520.0:
        ang_cb = math.atan2(dz_cb, dx_cb)
        spoke_cb = 0.86 + 0.14 * math.cos(ang_cb * 3.0 - 0.4)
        r_eff_cb = r_cb / max(0.66, spoke_cb)
        ridge_cb = ridged3(x * 0.0054 - 6.1, z * 0.0054 + 2.3)
        cb_env = math.exp(-((r_eff_cb / 225.0) ** 1.65))
        cb_target = 233.0 * cb_env + 24.0 * ridge_cb * cb_env * (1.0 - math.exp(-((r_cb / 70.0) ** 2.0)))
        cb_target = min(cb_target, 235.0)
        h = smax(h, lerp(h, cb_target, clamp(cb_env * 1.45, 0.0, 1.0)), 16.0) * land_gate + h * (1.0 - land_gate)

    # Connecting mountain saddle between Pico Solmara & Cerro Bruma (~+148m)
    d_saddle = ellipse_sdf(x, z, -395.0, -535.0, 190.0, 95.0, 0.48)
    if d_saddle < 155.0:
        s_w = 1.0 - smoothstep(-25.0, 155.0, d_saddle)
        h = max(h, lerp(h, 152.0, s_w * s_w * land_gate))

    # 3. Mirador del Sol Mountain Spur ((+95, -420), +148m)
    r_mir = math.hypot(x - 95.0, z + 420.0)
    if r_mir < 285.0:
        mir_w = math.exp(-((r_mir / 140.0) ** 1.8))
        h = max(h, lerp(h, 150.0, mir_w) * land_gate + h * (1.0 - land_gate))

    # 4. Cala Esmeralda Dramatic Crescent Cliffs (+82..+105m framing W, S, E of (-480, -1060))
    dx_ce = x + 480.0
    dz_ce = z + 1055.0
    r_ce = math.hypot(dx_ce, dz_ce)
    if 85.0 < r_ce < 305.0 and z > -1155.0:
        ring_env = math.exp(-(((r_ce - 165.0) / 66.0) ** 2.0))
        south_arc = smoothstep(-1145.0, -1020.0, z)
        cliff_n = ridged3(x * 0.0085 + 9.2, z * 0.0085 - 3.3)
        h = max(h, lerp(h, 82.0 + 24.0 * cliff_n, ring_env * south_arc * land_gate))

    # 5. Punta Faro Eastern Volcanic Headland ((+920, -820), dramatic cliff plateau at +48m)
    r_pf = math.hypot(x - 920.0, z + 820.0)
    if r_pf < 275.0:
        pf_bluff = 1.0 - smoothstep(115.0, 225.0, r_pf)
        h = lerp(h, 48.0, pf_bluff * land_gate)

    # 6. Turquoise Inlet Bridge Headland Abutments ((+680, -540) and (+700, -680) at ~+14m)
    r_ab_s = math.hypot(x - 680.0, z + 522.0)
    if r_ab_s < 140.0 and d_inlet > -4.0:
        w_as = (1.0 - smoothstep(26.0, 125.0, r_ab_s)) * smoothstep(-6.0, 16.0, d_inlet)
        h = lerp(h, 14.0, w_as)
    r_ab_n = math.hypot(x - 700.0, z + 698.0)
    if r_ab_n < 145.0 and d_inlet > -4.0:
        w_an = (1.0 - smoothstep(26.0, 130.0, r_ab_n)) * smoothstep(-6.0, 16.0, d_inlet)
        h = lerp(h, 14.0, w_an)

    # 7. Western Rolling Foothills behind Pueblo Vista
    r_wh = math.hypot(x + 930.0, z + 510.0)
    if r_wh < 310.0:
        h = max(h, lerp(h, 92.0, math.exp(-((r_wh / 180.0) ** 1.8)) * land_gate))

    # --- Apply Canonical Flat / Terraced Build Pads (Smooth Cosine Blends) ---
    # A. Distrito Central (Downtown Core): X in [-620, -56], Z in [-180, +500], Y = 0.4
    d_dc = rect_sdf(x, z, -620.0, -56.0, -180.0, 500.0)
    if d_dc < 145.0:
        w = 1.0 - smoothstep(0.0, 145.0, d_dc)
        h = lerp(h, 0.4, w)

    # B. Puerto Calma (South Harbor Quay): X in [-500, +80], Z in [+560, +1040], Y = 0.2
    d_pc = rect_sdf(x, z, -500.0, 80.0, 560.0, 1040.0)
    if d_pc < 110.0 and z <= 1042.0 and x <= 82.0:
        w = 1.0 - smoothstep(0.0, 105.0, max(d_pc, 0.0))
        h = lerp(h, 0.2, w)
    if -530.0 < x < 190.0 and 1035.0 < z < 1190.0:
        drop_z = smoothstep(1041.0, 1056.0, z) * (1.0 - smoothstep(1120.0, 1185.0, z))
        in_x = smoothstep(-530.0, -490.0, x) * (1.0 - smoothstep(85.0, 160.0, x))
        h = lerp(h, -8.2, drop_z * in_x)
    if 550.0 < z < 1120.0 and 76.0 < x < 195.0:
        drop_x = smoothstep(81.0, 96.0, x) * (1.0 - smoothstep(140.0, 195.0, x))
        in_z = smoothstep(552.0, 575.0, z) * (1.0 - smoothstep(1060.0, 1120.0, z))
        h = lerp(h, -8.2, drop_x * in_z)

    # C. Puerto Norte (Northern Harbor Town): X in [-20, +460], Z in [-1160, -860], Y = 1.2
    d_pn = rect_sdf(x, z, -20.0, 460.0, -1160.0, -860.0)
    if d_pn < 130.0 and z >= -1162.0:
        w = 1.0 - smoothstep(0.0, 130.0, max(d_pn, 0.0))
        h = lerp(h, 1.2, w)
    if -60.0 < x < 510.0 and -1310.0 < z < -1156.0:
        drop_n = smoothstep(-1160.0, -1174.0, z) * (1.0 - smoothstep(-1255.0, -1310.0, z))
        in_xn = smoothstep(-60.0, -15.0, x) * (1.0 - smoothstep(465.0, 510.0, x))
        h = lerp(h, -8.0, drop_n * in_xn)

    # D. Punta Faro Plateau: Center (+920, -820), radius 125m, Y = 48.0m
    if r_pf < 200.0:
        w = 1.0 - smoothstep(115.0, 198.0, r_pf)
        h = lerp(h, 48.0, w)

    # E. Mirador del Sol Scenic Overlook: Center (+95, -420), radius 48m, Y = 148.0m
    if r_mir < 112.0:
        w = 1.0 - smoothstep(46.0, 110.0, r_mir)
        h = lerp(h, 148.0, w)
    # Clear unobstructed sightline south from Mirador del Sol toward Bahía Solmara & ocean
    if -40.0 < x < 230.0 and -345.0 < z < -120.0:
        t_sl = clamp((z + 345.0) / 225.0, 0.0, 1.0)
        max_sight_y = lerp(112.0, 16.0, t_sl)
        w_sl = smoothstep(-40.0, 25.0, x) * (1.0 - smoothstep(165.0, 230.0, x)) * smoothstep(-345.0, -295.0, z)
        if h > max_sight_y:
            h = lerp(h, max_sight_y, w_sl * 0.85)

    # F. Pico Solmara Summit: Exact peak 318.0m ridge with 22m flat radio-tower pad at Y = 315.0m
    if r_ps < 90.0:
        ridge_crown = 318.0 - 0.24 * abs(r_ps - 28.0)
        w_crown = 1.0 - smoothstep(32.0, 88.0, r_ps)
        h = lerp(h, ridge_crown, w_crown)
        w_pad = 1.0 - smoothstep(20.0, 32.0, r_ps)
        h = lerp(h, 315.0, w_pad)

    # G. Cerro Bruma Peak: Exact peak +235.0m
    if r_cb < 76.0:
        w_cb = 1.0 - smoothstep(10.0, 74.0, r_cb)
        h = lerp(h, 235.0 - 0.26 * r_cb, w_cb)

    # H. Pueblo Vista (Hillside Village): Center (-760, -290), radius 125m, Y = 64.0m
    r_pv = math.hypot(x + 760.0, z + 290.0)
    if r_pv < 215.0:
        w = 1.0 - smoothstep(115.0, 212.0, r_pv)
        h = lerp(h, 64.0, w)

    # I. Valle Verde (Countryside Crossroads): Center (-680, +240), radius 105m, Y = 18.0m
    r_vv = math.hypot(x + 680.0, z - 240.0)
    if r_vv < 195.0:
        w = 1.0 - smoothstep(98.0, 192.0, r_vv)
        h = lerp(h, 18.0, w)

    # J. Aldea Palmar (Western Fishing Village): Center (-1050, +360), radius 110m, Y = 2.2m
    #    Slopes smoothly into sheltered sandy cove for X < -1135
    r_ap = math.hypot(x + 1050.0, z - 360.0)
    if r_ap < 195.0:
        w = 1.0 - smoothstep(102.0, 192.0, r_ap)
        if x >= -1135.0:
            target_ap = 2.2
        else:
            t_cove = clamp((-1135.0 - x) / 68.0, 0.0, 1.0)
            target_ap = lerp(2.2, -3.8, t_cove ** 1.15)
        h = lerp(h, target_ap, w)

    # K. Cala Esmeralda (Lagoon Beach): Center (-480, -1040), gentle beach basin Y = -0.5..+2.0m
    r_ceb = math.hypot(x + 480.0, z + 1040.0)
    if r_ceb < 135.0:
        t_lag = clamp((-975.0 - z) / 130.0, 0.0, 1.0)
        lag_y = lerp(2.0, -4.6, t_lag ** 1.1)
        w = 1.0 - smoothstep(68.0, 132.0, r_ceb)
        h = lerp(h, lag_y, w)

    # L. Avenida del Sol (Hero Benchmark Street — HIGHEST PRIORITY EXACT FIT!)
    d_hero_z = max(abs(z) - 100.0, 0.0)
    if d_hero_z < 85.0 and -115.0 < x < 120.0:
        wz_hero = 1.0 - smoothstep(0.0, 82.0, d_hero_z)
        if x <= 14.0:
            wx_hero = smoothstep(-105.0, -48.0, x)
            h = lerp(h, 0.0, wx_hero * wz_hero)
        else:
            wx_beach = 1.0 - smoothstep(68.0, 118.0, x)
            h = lerp(h, avenida_beach_profile(x, z), wx_beach * wz_hero)

    # Hard physical ceiling so volcanic noise never exceeds Pico Solmara (+318.2m)
    return min(h, 318.2)


# ============================================================================
# 2. MASTER INTERCONNECTED ROAD NETWORK (~26+ KM, MAX GRADE <= 13.5%)
# ============================================================================

def catmull_rom_resample(
    waypoints: list[tuple[float, float, float | None]],
    step_m: float = 9.0,
    tension: float = 0.5,
) -> tuple[list[tuple[float, float]], list[tuple[int, float]]]:
    n = len(waypoints)
    if n < 2:
        return [(waypoints[0][0], waypoints[0][1])], []

    pts_2d = [(w[0], w[1]) for w in waypoints]
    ext = [
        (2.0 * pts_2d[0][0] - pts_2d[1][0], 2.0 * pts_2d[0][1] - pts_2d[1][1]),
        *pts_2d,
        (2.0 * pts_2d[-1][0] - pts_2d[-2][0], 2.0 * pts_2d[-1][1] - pts_2d[-2][1]),
    ]

    dense: list[tuple[float, float]] = []
    wp_dense_indices: list[tuple[int, float | None]] = []

    for seg in range(n - 1):
        p0 = ext[seg]
        p1 = ext[seg + 1]
        p2 = ext[seg + 2]
        p3 = ext[seg + 3]
        seg_len = math.hypot(p2[0] - p1[0], p2[1] - p1[1])
        steps = max(2, int(math.ceil(seg_len / step_m)))
        wp_dense_indices.append((len(dense), waypoints[seg][2]))
        for s in range(steps):
            t = s / steps
            t2 = t * t
            t3 = t2 * t
            x = tension * (
                (2.0 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2.0 * p0[0] - 5.0 * p1[0] + 4.0 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3.0 * p1[0] - 3.0 * p2[0] + p3[0]) * t3
            )
            z = tension * (
                (2.0 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2.0 * p0[1] - 5.0 * p1[1] + 4.0 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3.0 * p1[1] - 3.0 * p2[1] + p3[1]) * t3
            )
            dense.append((x, z))

    wp_dense_indices.append((len(dense), waypoints[-1][2]))
    dense.append(pts_2d[-1])

    pins = [(idx, float(y)) for idx, y in wp_dense_indices if y is not None]
    return dense, pins


def build_road_definitions() -> list[dict[str, Any]]:
    """
    Defines every canonical road spline of Isla Solmara (~26.5 km total).
    Every mountain climb has proper switchback horizontal length so max grade <= 13.5%!
    Waypoints are (x, z, pinned_y_or_None). Only critical junctions/landmarks are pinned!
    """
    roads: list[dict[str, Any]] = [
        # 1A. Autopista del Mar — South Coastal 4-Lane Highway (Avenida del Sol North -> Bridge South Abutment)
        {
            "id": "autopista_del_mar_south",
            "name": "Autopista del Mar (Południe)",
            "surface": "asphalt",
            "width": 14.0,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 15.0,
            "waypoints": [
                (0.0, -95.0, 0.0),
                (0.0, -140.0, None),
                (38.0, -178.0, None),
                (115.0, -202.0, None),
                (180.0, -220.0, 3.0),
                (320.0, -300.0, None),
                (460.0, -380.0, 6.0),
                (585.0, -455.0, None),
                (660.0, -500.0, 11.2),
                (680.0, -540.0, 14.0),
            ],
        },
        # 1B. Autopista del Mar — Coastal Arch Bridge over Turquoise Inlet
        {
            "id": "autopista_del_mar_bridge",
            "name": "Most Łukowy Zatoki Szmaragdowej",
            "surface": "asphalt",
            "width": 14.0,
            "is_bridge": True,
            "has_guardrail": True,
            "embankment": 0.0,
            "waypoints": [
                (680.0, -540.0, 14.0),
                (685.0, -575.0, 15.1),
                (690.0, -610.0, 15.6),
                (695.0, -645.0, 15.1),
                (700.0, -680.0, 14.0),
            ],
        },
        # 1C. Autopista del Mar — North Coastal Section (Bridge North Abutment -> Puerto Norte)
        {
            "id": "autopista_del_mar_north",
            "name": "Autopista del Mar (Północ)",
            "surface": "asphalt",
            "width": 14.0,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 15.0,
            "waypoints": [
                (700.0, -680.0, 14.0),
                (688.0, -755.0, None),
                (645.0, -820.0, 10.5),
                (565.0, -890.0, None),
                (460.0, -935.0, 1.5),
                (320.0, -945.0, 1.2),
                (160.0, -960.0, 1.2),
                (-20.0, -960.0, 1.2),
            ],
        },
        # 2. Punta Faro Cliff Spur (Autopista del Mar -> Lighthouse Plateau Y=48m, ~520m climb -> ~7.2% avg grade)
        {
            "id": "punta_faro_spur",
            "name": "Droga na Przylądek Punta Faro",
            "surface": "asphalt",
            "width": 9.0,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 13.0,
            "waypoints": [
                (645.0, -820.0, 10.5),
                (725.0, -755.0, None),
                (835.0, -735.0, None),
                (935.0, -760.0, None),
                (975.0, -825.0, None),
                (920.0, -820.0, 48.0),
            ],
        },
        # 3. Ruta Sierra — Iconic Winding Mountain Switchback Pass (~3.8 km, avg grade ~9.5%, max <= 13%)
        {
            "id": "ruta_sierra",
            "name": "Ruta Sierra (Przełęcz Górska)",
            "surface": "asphalt",
            "width": 10.0,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 12.0,
            "waypoints": [
                (-180.0, -170.0, 0.4),
                (-280.0, -210.0, 10.0),
                (-205.0, -250.0, None),
                (-45.0, -245.0, None),
                (110.0, -268.0, None),
                (170.0, -315.0, None),
                (55.0, -338.0, None),
                (-85.0, -342.0, None),
                (-100.0, -392.0, None),
                (15.0, -408.0, None),
                (95.0, -420.0, 148.0),    # Mirador del Sol scenic overlook!
                (125.0, -482.0, None),
                (45.0, -538.0, None),
                (-35.0, -595.0, None),
                (-120.0, -640.0, 175.0),  # High Sierra Ridge Pass!
                (-245.0, -692.0, None),
                (-205.0, -748.0, None),
                (-45.0, -742.0, None),
                (115.0, -758.0, None),
                (175.0, -808.0, None),
                (60.0, -834.0, None),
                (-70.0, -850.0, None),
                (-60.0, -898.0, None),
                (35.0, -922.0, None),
                (80.0, -940.0, 1.2),      # Joins Puerto Norte!
            ],
        },
        # 4. Sierra Summit Trail — Wide Sweeping Off-Road Dirt Spiral up to Pico Solmara (315m, ~1.6 km, ~9% grade!)
        {
            "id": "sierra_summit_trail",
            "name": "Szlak Szczytowy Pico Solmara",
            "surface": "dirt",
            "width": 6.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 9.5,
            "waypoints": [
                (-120.0, -640.0, 175.0),
                (-245.0, -625.0, None),
                (-355.0, -565.0, None),
                (-398.0, -455.0, None),
                (-355.0, -335.0, None),
                (-225.0, -285.0, None),
                (-105.0, -355.0, None),
                (-95.0, -475.0, None),
                (-185.0, -540.0, None),
                (-282.0, -495.0, None),
                (-278.0, -415.0, None),
                (-220.0, -440.0, 315.0),
            ],
        },
        # 5. Carretera Oeste — West Island Loop Highway (~3.15 km)
        {
            "id": "carretera_oeste",
            "name": "Carretera Oeste (Zachodnia Obwodnica)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 14.0,
            "waypoints": [
                (-540.0, 740.0, 0.2),
                (-665.0, 680.0, None),
                (-745.0, 560.0, None),
                (-750.0, 405.0, None),
                (-680.0, 240.0, 18.0),    # Valle Verde!
                (-695.0, 70.0, None),
                (-790.0, -95.0, None),
                (-760.0, -290.0, 64.0),   # Pueblo Vista!
                (-880.0, -445.0, None),
                (-915.0, -645.0, None),
                (-780.0, -825.0, None),
                (-625.0, -915.0, None),
                (-480.0, -920.0, 60.0),   # Cala Esmeralda Cliff Overlook!
                (-325.0, -915.0, 42.0),
                (-175.0, -942.0, None),
                (-20.0, -960.0, 1.2),     # Puerto Norte!
            ],
        },
        # 6. Aldea Palmar Road (Valle Verde -> Western Fishing Village Aldea Palmar)
        {
            "id": "aldea_palmar_road",
            "name": "Droga do Wioski Aldea Palmar",
            "surface": "dirt",
            "width": 8.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-680.0, 240.0, 18.0),
                (-805.0, 272.0, None),
                (-935.0, 315.0, None),
                (-1050.0, 360.0, 2.2),
                (-1108.0, 370.0, 2.2),
            ],
        },
        # 7. Pueblo Sierra Link (Pueblo Vista -> Ruta Sierra Southern Foothills)
        {
            "id": "pueblo_sierra_link",
            "name": "Łącznik Górski Pueblo Vista – Sierra",
            "surface": "asphalt",
            "width": 8.5,
            "is_bridge": False,
            "has_guardrail": True,
            "embankment": 12.0,
            "waypoints": [
                (-760.0, -290.0, 64.0),
                (-630.0, -325.0, 68.0),
                (-495.0, -315.0, None),
                (-375.0, -260.0, None),
                (-280.0, -210.0, 10.0),
            ],
        },
        # 8. Cerro Bruma Mountain Dirt Switchback Trail (~1.65 km climb from 68m -> 233m => ~10% smooth grade!)
        {
            "id": "cerro_bruma_trail",
            "name": "Szlak Górski na Cerro Bruma",
            "surface": "dirt",
            "width": 6.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 9.5,
            "waypoints": [
                (-630.0, -325.0, 68.0),
                (-540.0, -385.0, None),
                (-665.0, -445.0, None),
                (-760.0, -520.0, None),
                (-745.0, -640.0, None),
                (-665.0, -735.0, None),
                (-535.0, -745.0, None),
                (-460.0, -660.0, None),
                (-495.0, -565.0, None),
                (-580.0, -575.0, None),
                (-560.0, -620.0, 232.0),
            ],
        },
        # 9. Cala Esmeralda Lagoon Trail (wide smooth switchback descent 42m -> 2.0m over ~420m => ~9.5% grade!)
        {
            "id": "cala_esmeralda_trail",
            "name": "Zjazd do Laguny Cala Esmeralda",
            "surface": "dirt",
            "width": 6.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 9.0,
            "waypoints": [
                (-325.0, -915.0, 42.0),
                (-275.0, -965.0, None),
                (-345.0, -988.0, None),
                (-425.0, -996.0, None),
                (-480.0, -1005.0, 2.0),
            ],
        },
        # 10. Costa Oeste Sur (Scenic SW bluff track: Aldea Palmar -> SW headland -> Carretera Oeste)
        {
            "id": "costa_oeste_sur",
            "name": "Trakt Południowo-Zachodniego Wybrzeża",
            "surface": "dirt",
            "width": 7.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-1050.0, 360.0, 2.2),
                (-1045.0, 520.0, None),
                (-980.0, 710.0, None),
                (-840.0, 815.0, None),
                (-685.0, 760.0, None),
                (-665.0, 680.0, None),
            ],
        },
        # 11. Playa Dorada Scenic Beach Loop (Branches off Autopista del Mar along the golden bay!)
        {
            "id": "playa_dorada_drive",
            "name": "Promenada Playa Dorada",
            "surface": "asphalt",
            "width": 8.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (180.0, -220.0, 3.0),
                (290.0, -345.0, None),
                (405.0, -455.0, None),
                (520.0, -515.0, None),
                (660.0, -500.0, 11.2),
            ],
        },
        # 12. Valle Verde Countryside Farm Loop (Scenic rural loop through the green valley)
        {
            "id": "valle_verde_loop",
            "name": "Pętla Wiejska Valle Verde",
            "surface": "dirt",
            "width": 7.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 10.0,
            "waypoints": [
                (-680.0, 240.0, 18.0),
                (-775.0, 175.0, None),
                (-855.0, 70.0, None),
                (-875.0, -60.0, None),
                (-790.0, -95.0, None),
            ],
        },
        # 13. Pueblo Vista Village Plaza Ring (Hillside village loop)
        {
            "id": "pueblo_vista_ring",
            "name": "Rondo Wioski Pueblo Vista",
            "surface": "dirt",
            "width": 7.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 10.0,
            "waypoints": [
                (-760.0, -290.0, 64.0),
                (-825.0, -255.0, 64.0),
                (-845.0, -325.0, 64.0),
                (-775.0, -365.0, 64.0),
                (-705.0, -335.0, 64.0),
                (-760.0, -290.0, 64.0),
            ],
        },
        # 14. Avenida del Sol South Extension & Puerto Calma Waterfront Quay Ring
        {
            "id": "avenida_puerto_calma_quay",
            "name": "Nabrzeże Portowe Puerto Calma",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (0.0, 95.0, 0.0),
                (0.0, 270.0, 0.4),
                (0.0, 560.0, 0.2),
                (0.0, 860.0, 0.2),
                (0.0, 980.0, 0.2),
                (-150.0, 980.0, 0.2),
                (-280.0, 980.0, 0.2),
                (-410.0, 980.0, 0.2),
                (-540.0, 980.0, 0.2),
            ],
        },
        # 15. Puerto Calma East Container Pier Apron
        {
            "id": "puerto_calma_east_pier",
            "name": "Pirs Kontenerowy Puerto Calma",
            "surface": "asphalt",
            "width": 11.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 10.0,
            "waypoints": [
                (55.0, 560.0, 0.2),
                (55.0, 740.0, 0.2),
                (55.0, 980.0, 0.2),
                (0.0, 980.0, 0.2),
            ],
        },
        # 16. Puerto Norte Harbor Town Waterfront Loop & Central Avenue
        {
            "id": "puerto_norte_waterfront",
            "name": "Nabrzeże Puerto Norte",
            "surface": "asphalt",
            "width": 10.5,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (20.0, -960.0, 1.2),
                (20.0, -1120.0, 1.2),
                (220.0, -1120.0, 1.2),
                (420.0, -1120.0, 1.2),
                (420.0, -935.0, 1.2),
            ],
        },
        {
            "id": "puerto_norte_mid_ave",
            "name": "Aleja Centralna Puerto Norte",
            "surface": "asphalt",
            "width": 10.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 10.0,
            "waypoints": [
                (220.0, -950.0, 1.2),
                (220.0, -1120.0, 1.2),
            ],
        },
        # 17. Downtown Grid — East-West Urban Avenues (Z = -120, +10, +140, +270, +400, +640, +860)
        {
            "id": "downtown_ew_n120",
            "name": "Calle Norte (-120)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [(-580.0, -120.0, 0.4), (-280.0, -120.0, 0.4), (-56.0, -120.0, 0.2), (-10.0, -120.0, 0.0)],
        },
        {
            "id": "downtown_ew_p10",
            "name": "Avenida Central (+10)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-735.0, 10.0, None),
                (-620.0, 10.0, None),
                (-540.0, 10.0, 0.4),
                (-280.0, 10.0, 0.4),
                (-56.0, 10.0, 0.2),
                (-10.0, 10.0, 0.0),
            ],
        },
        {
            "id": "downtown_ew_p140",
            "name": "Avenida Palmas (+140)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-690.0, 140.0, None),
                (-580.0, 140.0, None),
                (-410.0, 140.0, 0.4),
                (-150.0, 140.0, 0.4),
                (0.0, 140.0, 0.4),
            ],
        },
        {
            "id": "downtown_ew_p270",
            "name": "Avenida Valle Verde (+270)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-680.0, 240.0, 18.0),
                (-580.0, 270.0, None),
                (-410.0, 270.0, 0.4),
                (-150.0, 270.0, 0.4),
                (0.0, 270.0, 0.4),
            ],
        },
        {
            "id": "downtown_ew_p400",
            "name": "Avenida Bahía (+400)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-750.0, 405.0, None),
                (-580.0, 400.0, None),
                (-410.0, 400.0, 0.4),
                (-150.0, 400.0, 0.4),
                (0.0, 400.0, 0.4),
            ],
        },
        {
            "id": "downtown_ew_p640",
            "name": "Avenida Portowa Północ (+640)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-690.0, 640.0, None),
                (-540.0, 640.0, 0.3),
                (-280.0, 640.0, 0.2),
                (0.0, 640.0, 0.2),
                (55.0, 640.0, 0.2),
            ],
        },
        {
            "id": "downtown_ew_p860",
            "name": "Avenida Portowa Południe (+860)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [
                (-540.0, 860.0, 0.2),
                (-280.0, 860.0, 0.2),
                (0.0, 860.0, 0.2),
                (55.0, 860.0, 0.2),
            ],
        },
        # 18. Downtown Grid — North-South Urban Avenues (X = -540, -410, -280, -150)
        {
            "id": "downtown_ns_w540",
            "name": "Aleja Zachodnia (-540)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [(-540.0, -160.0, 0.4), (-540.0, 140.0, 0.4), (-540.0, 560.0, 0.3), (-540.0, 980.0, 0.2)],
        },
        {
            "id": "downtown_ns_w410",
            "name": "Aleja Handlowa (-410)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [(-410.0, -160.0, 0.4), (-410.0, 140.0, 0.4), (-410.0, 560.0, 0.3), (-410.0, 980.0, 0.2)],
        },
        {
            "id": "downtown_ns_w280",
            "name": "Aleja Solmara (-280)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [(-280.0, -160.0, 0.4), (-280.0, 140.0, 0.4), (-280.0, 560.0, 0.3), (-280.0, 980.0, 0.2)],
        },
        {
            "id": "downtown_ns_w150",
            "name": "Aleja Koralowa (-150)",
            "surface": "asphalt",
            "width": 12.0,
            "is_bridge": False,
            "has_guardrail": False,
            "embankment": 11.0,
            "waypoints": [(-150.0, -160.0, 0.4), (-150.0, 140.0, 0.4), (-150.0, 560.0, 0.3), (-150.0, 980.0, 0.2)],
        },
    ]
    return roads


def sample_heightmap(hm: array.array, x: float, z: float) -> float:
    gx = clamp((x + HALF) / CELL_SIZE, 0.0, GRID_N - 1.0001)
    gz = clamp((z + HALF) / CELL_SIZE, 0.0, GRID_N - 1.0001)
    ix = int(gx)
    iz = int(gz)
    fx = gx - ix
    fz = gz - iz
    row0 = iz * GRID_N
    row1 = row0 + GRID_N
    h00 = hm[row0 + ix]
    h10 = hm[row0 + ix + 1]
    h01 = hm[row1 + ix]
    h11 = hm[row1 + ix + 1]
    return (h00 + (h10 - h00) * fx) * (1.0 - fz) + (h01 + (h11 - h01) * fx) * fz


def solve_road_elevations(
    pts_2d: list[tuple[float, float]],
    pins: list[tuple[int, float]],
    hm: array.array,
    is_bridge: bool,
    max_grade: float = 0.132,
) -> list[float]:
    """
    Computes smooth, drivable road elevation along polyline points using arc-length
    parameterization between pinned landmarks, blended softly with terrain contour
    and strictly clamped to <= max_grade (13.2%).
    """
    n = len(pts_2d)
    pin_map = {idx: y for idx, y in pins}

    # Compute cumulative horizontal arc-length s[i]
    s = [0.0] * n
    for i in range(n - 1):
        s[i + 1] = s[i] + max(0.5, math.hypot(pts_2d[i + 1][0] - pts_2d[i][0], pts_2d[i + 1][1] - pts_2d[i][1]))

    sorted_pins = sorted(pin_map.items())

    ys = [0.0] * n
    for i in range(n):
        if i in pin_map:
            ys[i] = pin_map[i]
            continue
        prev_p = None
        next_p = None
        for pidx, py in sorted_pins:
            if pidx <= i:
                prev_p = (pidx, py)
            if pidx >= i and next_p is None:
                next_p = (pidx, py)
        if prev_p and next_p and s[next_p[0]] > s[prev_p[0]]:
            t = (s[i] - s[prev_p[0]]) / (s[next_p[0]] - s[prev_p[0]])
            pin_interp = lerp(prev_p[1], next_p[1], t)
        elif prev_p:
            pin_interp = prev_p[1]
        elif next_p:
            pin_interp = next_p[1]
        else:
            pin_interp = sample_heightmap(hm, pts_2d[i][0], pts_2d[i][1])

        if is_bridge:
            ys[i] = pin_interp
        else:
            terr_y = sample_heightmap(hm, pts_2d[i][0], pts_2d[i][1])
            # Gentle 22% terrain contour hug when bounded by pins; full terrain when unpinned
            y_val = lerp(pin_interp, terr_y, 0.22) if (prev_p and next_p) else terr_y
            x, z = pts_2d[i]
            in_low_city = (-560.0 <= x <= 80.0 and -160.0 <= z <= 1040.0)
            min_y = 0.0 if in_low_city else (OCEAN_Y + 1.35)
            ys[i] = max(y_val, min_y)

    if is_bridge:
        for _ in range(14):
            nxt = ys[:]
            for i in range(1, n - 1):
                if i not in pin_map:
                    nxt[i] = 0.25 * ys[i - 1] + 0.50 * ys[i] + 0.25 * ys[i + 1]
            ys = nxt
        return ys

    # Iterative Laplacian smoothing + strict bidirectional grade enforcement
    ds = [max(0.5, s[i + 1] - s[i]) for i in range(n - 1)]
    for _ in range(48):
        nxt = ys[:]
        for i in range(1, n - 1):
            if i not in pin_map:
                nxt[i] = 0.30 * ys[i - 1] + 0.40 * ys[i] + 0.30 * ys[i + 1]
        ys = nxt
        for i in range(n - 1):
            max_dy = max_grade * ds[i]
            dy = ys[i + 1] - ys[i]
            if abs(dy) > max_dy:
                if (i + 1) not in pin_map:
                    ys[i + 1] = ys[i] + math.copysign(max_dy, dy)
        for i in range(n - 2, -1, -1):
            max_dy = max_grade * ds[i]
            dy = ys[i] - ys[i + 1]
            if abs(dy) > max_dy:
                if i not in pin_map:
                    ys[i] = ys[i + 1] + math.copysign(max_dy, dy)

    return ys


def carve_roads_into_heightmap(hm: array.array, built_roads: list[dict[str, Any]]) -> None:
    """
    Carves and smoothly blends every non-bridge roadbed into the 513x513 heightmap.
    Uses tight closest-segment dominance so steep mountain hairpin switchbacks carve
    distinct terraced shelves cleanly without averaging upper & lower tiers together.
    """
    n_cells = GRID_N * GRID_N
    w_sum = array.array("f", [0.0]) * n_cells
    wy_sum = array.array("f", [0.0]) * n_cells
    max_blend = array.array("f", [0.0]) * n_cells
    best_dist = array.array("f", [1e9]) * n_cells

    for road in built_roads:
        if road["is_bridge"]:
            continue
        pts = road["points"]
        half_w = road["width"] * 0.5 + 3.8
        emb = float(road.get("embankment", 12.0))
        outer_r = half_w + emb
        outer_r2 = outer_r * outer_r

        for i in range(len(pts) - 1):
            x0, y0, z0 = pts[i]
            x1, y1, z1 = pts[i + 1]
            vx = x1 - x0
            vz = z1 - z0
            seg_len2 = vx * vx + vz * vz
            if seg_len2 < 1e-6:
                continue

            min_x = min(x0, x1) - outer_r
            max_x = max(x0, x1) + outer_r
            min_z = min(z0, z1) - outer_r
            max_z = max(z0, z1) + outer_r

            ix0 = max(0, int(math.floor((min_x + HALF) / CELL_SIZE)))
            ix1 = min(GRID_N - 1, int(math.ceil((max_x + HALF) / CELL_SIZE)))
            iz0 = max(0, int(math.floor((min_z + HALF) / CELL_SIZE)))
            iz1 = min(GRID_N - 1, int(math.ceil((max_z + HALF) / CELL_SIZE)))

            for iz in range(iz0, iz1 + 1):
                gz = -HALF + iz * CELL_SIZE
                row = iz * GRID_N
                for ix in range(ix0, ix1 + 1):
                    gx = -HALF + ix * CELL_SIZE
                    t = ((gx - x0) * vx + (gz - z0) * vz) / seg_len2
                    if t < 0.0:
                        t = 0.0
                    elif t > 1.0:
                        t = 1.0
                    cx = x0 + vx * t
                    cz = z0 + vz * t
                    dx = gx - cx
                    dz = gz - cz
                    d2 = dx * dx + dz * dz
                    if d2 >= outer_r2:
                        continue
                    d = math.sqrt(d2)
                    if d <= half_w:
                        blend = 1.0
                    else:
                        u = (d - half_w) / emb
                        blend = 0.5 * (1.0 + math.cos(math.pi * u))

                    idx = row + ix
                    if blend > max_blend[idx]:
                        max_blend[idx] = blend

                    prio = math.exp(-d * 0.34) * blend
                    y_seg = y0 + (y1 - y0) * t
                    if d < best_dist[idx] - 3.5:
                        best_dist[idx] = d
                        w_sum[idx] = prio
                        wy_sum[idx] = prio * y_seg
                    elif d <= best_dist[idx] + 3.5:
                        if d < best_dist[idx]:
                            best_dist[idx] = d
                        w_sum[idx] += prio
                        wy_sum[idx] += prio * y_seg

    for idx in range(n_cells):
        mb = max_blend[idx]
        if mb > 0.0 and w_sum[idx] > 1e-8:
            road_y = wy_sum[idx] / w_sum[idx]
            hm[idx] = lerp(hm[idx], road_y, mb)

    # Re-lock Hero Avenida del Sol road/beach exact profile
    for iz in range(GRID_N):
        z = -HALF + iz * CELL_SIZE
        if abs(z) > 102.0:
            continue
        row = iz * GRID_N
        for ix in range(GRID_N):
            x = -HALF + ix * CELL_SIZE
            if -48.0 <= x <= 14.0:
                hm[row + ix] = 0.0
            elif 14.0 < x <= 56.0:
                hm[row + ix] = avenida_beach_profile(x, z)


# ============================================================================
# 3. BIOME SPLATMAP (1024x1024 RGBA8) & NEO-NOIR MINIMAP (1024x1024 RGB)
# ============================================================================

def world_to_px(x: float, z: float, size: int = 1024) -> tuple[float, float]:
    u = (x + HALF) / WORLD_SIZE
    v = (z + HALF) / WORLD_SIZE
    return (u * (size - 1), v * (size - 1))


def generate_splatmap(hm: array.array, built_roads: list[dict[str, Any]]) -> Image.Image:
    r_buf = bytearray(GRID_N * GRID_N)
    g_buf = bytearray(GRID_N * GRID_N)
    b_buf = bytearray(GRID_N * GRID_N)
    a_buf = bytearray(GRID_N * GRID_N)

    inv_2cell = 1.0 / (2.0 * CELL_SIZE)
    for iz in range(GRID_N):
        z = -HALF + iz * CELL_SIZE
        iz_m = iz - 1 if iz > 0 else 0
        iz_p = iz + 1 if iz < GRID_N - 1 else GRID_N - 1
        row = iz * GRID_N
        row_m = iz_m * GRID_N
        row_p = iz_p * GRID_N
        for ix in range(GRID_N):
            x = -HALF + ix * CELL_SIZE
            ix_m = ix - 1 if ix > 0 else 0
            ix_p = ix + 1 if ix < GRID_N - 1 else GRID_N - 1
            h = hm[row + ix]
            dhdx = (hm[row + ix_p] - hm[row + ix_m]) * inv_2cell
            dhdz = (hm[row_p + ix] - hm[row_m + ix]) * inv_2cell
            slope_deg = math.degrees(math.atan(math.hypot(dhdx, dhdz)))

            bn = (vnoise(x * 0.012, z * 0.012) - 0.5) * 2.2
            w_sand = 1.0 - smoothstep(1.2 + bn * 0.6, 5.8 + bn * 0.9, h)
            w_rock_slope = smoothstep(23.0 + bn * 2.0, 41.0 + bn * 2.0, slope_deg)
            w_rock_alt = smoothstep(175.0 + bn * 8.0, 255.0 + bn * 10.0, h)
            w_rock = max(w_rock_slope, w_rock_alt)

            w_urban = 0.0
            d_dc = rect_sdf(x, z, -620.0, 14.0, -180.0, 500.0)
            if d_dc < 35.0:
                w_urban = max(w_urban, 1.0 - smoothstep(0.0, 35.0, d_dc))
            d_pc = rect_sdf(x, z, -500.0, 80.0, 560.0, 1040.0)
            if d_pc < 28.0:
                w_urban = max(w_urban, 1.0 - smoothstep(0.0, 28.0, d_pc))
            d_pn = rect_sdf(x, z, -20.0, 460.0, -1160.0, -860.0)
            if d_pn < 30.0:
                w_urban = max(w_urban, 1.0 - smoothstep(0.0, 30.0, d_pn))
            r_pv = math.hypot(x + 760.0, z + 290.0)
            if r_pv < 125.0:
                w_urban = max(w_urban, (1.0 - smoothstep(65.0, 125.0, r_pv)) * 0.72)
            r_mir = math.hypot(x - 95.0, z + 420.0)
            if r_mir < 56.0:
                w_urban = max(w_urban, (1.0 - smoothstep(28.0, 56.0, r_mir)) * 0.85)
            r_pf = math.hypot(x - 920.0, z + 820.0)
            if r_pf < 85.0:
                w_urban = max(w_urban, (1.0 - smoothstep(42.0, 85.0, r_pf)) * 0.55)

            if x > 14.0 and abs(z) < 120.0:
                w_urban = 0.0
            if h < OCEAN_Y + 0.3:
                w_urban = 0.0
                w_sand = max(w_sand, 0.85)

            w_sand *= (1.0 - w_rock * 0.85) * (1.0 - w_urban * 0.90)
            w_grass = max(0.0, 1.0 - w_rock - w_sand - w_urban)

            tot = w_sand + w_grass + w_rock + w_urban
            if tot <= 1e-6:
                w_grass = 1.0
                tot = 1.0
            inv_t = 255.0 / tot
            idx = row + ix
            r_buf[idx] = int(clamp(round(w_sand * inv_t), 0, 255))
            g_buf[idx] = int(clamp(round(w_grass * inv_t), 0, 255))
            b_buf[idx] = int(clamp(round(w_rock * inv_t), 0, 255))
            a_buf[idx] = int(clamp(round(w_urban * inv_t), 0, 255))

    r_img = Image.frombytes("L", (GRID_N, GRID_N), bytes(r_buf)).resize((1024, 1024), Image.Resampling.BILINEAR)
    g_img = Image.frombytes("L", (GRID_N, GRID_N), bytes(g_buf)).resize((1024, 1024), Image.Resampling.BILINEAR)
    b_img = Image.frombytes("L", (GRID_N, GRID_N), bytes(b_buf)).resize((1024, 1024), Image.Resampling.BILINEAR)
    a_img = Image.frombytes("L", (GRID_N, GRID_N), bytes(a_buf)).resize((1024, 1024), Image.Resampling.BILINEAR)

    road_mask = Image.new("L", (1024, 1024), 0)
    rd = ImageDraw.Draw(road_mask)
    px_per_m = 1024.0 / WORLD_SIZE
    for road in built_roads:
        if road["is_bridge"]:
            continue
        poly = [world_to_px(p[0], p[2], 1024) for p in road["points"]]
        if len(poly) < 2:
            continue
        w_px = max(3, int(round((road["width"] + 7.5) * px_per_m)))
        rd.line(poly, fill=215 if road["surface"] == "dirt" else 230, width=w_px, joint="curve")
    road_mask = road_mask.filter(ImageFilter.GaussianBlur(radius=1.2))

    rb = bytearray(r_img.tobytes())
    gb = bytearray(g_img.tobytes())
    bb = bytearray(b_img.tobytes())
    ab = bytearray(a_img.tobytes())
    rm = road_mask.tobytes()

    out = bytearray(1024 * 1024 * 4)
    for i in range(1024 * 1024):
        m = rm[i]
        r = rb[i]
        g = gb[i]
        b = bb[i]
        a = ab[i]
        if m > 0:
            keep = 255 - m
            r = (r * keep) >> 8
            g = (g * keep) >> 8
            b = (b * keep) >> 8
            a = min(255, ((a * keep) >> 8) + m)
        s = r + g + b + a
        if s == 0:
            g = 255
            s = 255
        if s != 255:
            scale = 255.0 / s
            r = int(r * scale)
            g = int(g * scale)
            b = int(b * scale)
            a = max(0, 255 - r - g - b)
        j = i * 4
        out[j] = r
        out[j + 1] = g
        out[j + 2] = b
        out[j + 3] = a

    return Image.frombytes("RGBA", (1024, 1024), bytes(out))


def generate_minimap(hm: array.array, built_roads: list[dict[str, Any]], build_pads: list[dict[str, Any]]) -> Image.Image:
    rgb_513 = bytearray(GRID_N * GRID_N * 3)
    coast_513 = bytearray(GRID_N * GRID_N)
    inv_2cell = 1.0 / (2.0 * CELL_SIZE)
    lx, ly, lz = -0.58, 0.62, -0.53

    for iz in range(GRID_N):
        iz_m = iz - 1 if iz > 0 else 0
        iz_p = iz + 1 if iz < GRID_N - 1 else GRID_N - 1
        row = iz * GRID_N
        row_m = iz_m * GRID_N
        row_p = iz_p * GRID_N
        for ix in range(GRID_N):
            ix_m = ix - 1 if ix > 0 else 0
            ix_p = ix + 1 if ix < GRID_N - 1 else GRID_N - 1
            h = hm[row + ix]
            dhdx = (hm[row + ix_p] - hm[row + ix_m]) * inv_2cell
            dhdz = (hm[row_p + ix] - hm[row_m + ix]) * inv_2cell
            nlen = math.sqrt(dhdx * dhdx + 1.0 + dhdz * dhdz)
            nx, ny, nz = -dhdx / nlen, 1.0 / nlen, -dhdz / nlen
            shade = clamp(nx * lx + ny * ly + nz * lz, 0.0, 1.0)
            relief = 0.72 + 0.56 * shade

            if h >= OCEAN_Y:
                if (
                    hm[row + ix_m] < OCEAN_Y
                    or hm[row + ix_p] < OCEAN_Y
                    or hm[row_m + ix] < OCEAN_Y
                    or hm[row_p + ix] < OCEAN_Y
                ):
                    coast_513[row + ix] = 255

                if h < 2.3:
                    t = clamp((h - OCEAN_Y) / 3.4, 0.0, 1.0)
                    cr = lerp(96.0, 158.0, t) * 0.72
                    cg = lerp(116.0, 138.0, t) * 0.74
                    cb = lerp(92.0, 88.0, t) * 0.72
                elif h < 115.0:
                    t = clamp((h - 2.3) / 112.7, 0.0, 1.0)
                    cr = lerp(24.0, 38.0, t)
                    cg = lerp(64.0, 84.0, t)
                    cb = lerp(58.0, 62.0, t)
                elif h < 220.0:
                    t = clamp((h - 115.0) / 105.0, 0.0, 1.0)
                    cr = lerp(38.0, 76.0, t)
                    cg = lerp(84.0, 80.0, t)
                    cb = lerp(62.0, 88.0, t)
                else:
                    t = clamp((h - 220.0) / 98.0, 0.0, 1.0)
                    cr = lerp(76.0, 144.0, t)
                    cg = lerp(80.0, 128.0, t)
                    cb = lerp(88.0, 136.0, t)

                cr *= relief
                cg *= relief
                cb *= relief

                if h > 6.0:
                    c_mod = abs(((h + 12.5) % 25.0) - 12.5)
                    slope_m = max(0.08, math.hypot(dhdx, dhdz))
                    dist_m = c_mod / slope_m
                    if dist_m < 2.1:
                        cf = 1.0 - dist_m / 2.1
                        is_major = abs(((h + 50.0) % 100.0) - 50.0) < 3.0
                        boost = 0.36 if is_major else 0.19
                        cr = lerp(cr, 110.0, cf * boost)
                        cg = lerp(cg, 210.0, cf * boost)
                        cb = lerp(cb, 225.0, cf * boost)
            else:
                depth = OCEAN_Y - h
                t_sh = math.exp(-depth * 0.24)
                t_mid = math.exp(-depth * 0.075)
                cr = lerp(7.0, lerp(11.0, 22.0, t_sh), t_mid)
                cg = lerp(18.0, lerp(44.0, 114.0, t_sh), t_mid)
                cb = lerp(36.0, lerp(72.0, 126.0, t_sh), t_mid)
                if depth < 12.0:
                    b_mod = abs(((depth + 2.0) % 4.0) - 2.0)
                    if b_mod < 0.20:
                        cr += 4.0
                        cg += 14.0
                        cb += 18.0

            j = (row + ix) * 3
            rgb_513[j] = int(clamp(cr, 0, 255))
            rgb_513[j + 1] = int(clamp(cg, 0, 255))
            rgb_513[j + 2] = int(clamp(cb, 0, 255))

    base = Image.frombytes("RGB", (GRID_N, GRID_N), bytes(rgb_513)).resize((1024, 1024), Image.Resampling.BICUBIC)
    base = base.convert("RGBA")

    pad_overlay = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pad_overlay)
    for pad in build_pads:
        kind = pad["kind"]
        color = (56, 72, 92, 112) if pad.get("urban", True) else (76, 86, 74, 82)
        if kind == "rect":
            p0 = world_to_px(pad["x_min"], pad["z_min"], 1024)
            p1 = world_to_px(pad["x_max"], pad["z_max"], 1024)
            pd.rectangle([p0[0], p0[1], p1[0], p1[1]], fill=color)
        elif kind == "circle":
            cx, cz = world_to_px(pad["cx"], pad["cz"], 1024)
            rp = pad["radius"] * (1024.0 / WORLD_SIZE)
            pd.ellipse([cx - rp, cz - rp, cx + rp, cz + rp], fill=color)
    base = Image.alpha_composite(base, pad_overlay)

    coast_img = Image.frombytes("L", (GRID_N, GRID_N), bytes(coast_513)).resize((1024, 1024), Image.Resampling.BILINEAR)
    coast_glow = coast_img.filter(ImageFilter.GaussianBlur(radius=3.8))
    glow_layer = Image.new("RGBA", (1024, 1024), (24, 224, 240, 0))
    glow_layer.putalpha(coast_glow.point(lambda p: int(min(255, p * 0.72))))
    base = Image.alpha_composite(base, glow_layer)

    sharp_coast = Image.new("RGBA", (1024, 1024), (110, 245, 255, 0))
    sharp_coast.putalpha(coast_img.point(lambda p: int(min(255, p * 0.95))))
    base = Image.alpha_composite(base, sharp_coast)

    grid_layer = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grid_layer)
    for coord in (-1200.0, -600.0, 0.0, 600.0, 1200.0):
        px, _ = world_to_px(coord, 0.0, 1024)
        _, py = world_to_px(0.0, coord, 1024)
        gd.line([(px, 0), (px, 1023)], fill=(120, 220, 240, 18), width=1)
        gd.line([(0, py), (1023, py)], fill=(120, 220, 240, 18), width=1)
    base = Image.alpha_composite(base, grid_layer)

    road_glow = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    road_core = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    rg = ImageDraw.Draw(road_glow)
    rc = ImageDraw.Draw(road_core)

    av0 = world_to_px(0.0, -95.0, 1024)
    av1 = world_to_px(0.0, 95.0, 1024)
    rg.line([av0, av1], fill=(255, 110, 140, 195), width=10)
    rc.line([av0, av1], fill=(255, 215, 170, 255), width=4)

    for road in built_roads:
        poly = [world_to_px(p[0], p[2], 1024) for p in road["points"]]
        if len(poly) < 2:
            continue
        if road["is_bridge"]:
            rg.line(poly, fill=(40, 240, 255, 210), width=10, joint="curve")
            rc.line(poly, fill=(195, 252, 255, 255), width=4, joint="curve")
        elif road["surface"] == "dirt":
            rg.line(poly, fill=(196, 148, 86, 95), width=4, joint="curve")
            rc.line(poly, fill=(214, 178, 120, 215), width=2, joint="curve")
        elif road["width"] >= 12.0:
            rg.line(poly, fill=(255, 132, 74, 145), width=7, joint="curve")
            rc.line(poly, fill=(255, 194, 118, 245), width=3, joint="curve")
        else:
            rg.line(poly, fill=(248, 152, 86, 120), width=5, joint="curve")
            rc.line(poly, fill=(248, 206, 142, 230), width=2, joint="curve")

    road_glow = road_glow.filter(ImageFilter.GaussianBlur(radius=2.2))
    base = Image.alpha_composite(base, road_glow)
    base = Image.alpha_composite(base, road_core)

    return base.convert("RGB")


# ============================================================================
# 4. MAIN GENERATION PIPELINE
# ============================================================================

def main() -> int:
    t0 = time.perf_counter()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    print(f"[ISLAND] Generating {GRID_N}x{GRID_N} base heightmap ({WORLD_SIZE:.0f}m x {WORLD_SIZE:.0f}m)...")
    hm = array.array("f", [0.0]) * (GRID_N * GRID_N)
    for iz in range(GRID_N):
        z = -HALF + iz * CELL_SIZE
        row = iz * GRID_N
        for ix in range(GRID_N):
            x = -HALF + ix * CELL_SIZE
            hm[row + ix] = compute_base_height(x, z)
    t1 = time.perf_counter()
    print(f"[ISLAND] Base heightmap built in {t1 - t0:.2f}s (base range [{min(hm):.2f}m, +{max(hm):.2f}m])")

    print("[ISLAND] Solving road splines, grades & bridge profiles...")
    raw_defs = build_road_definitions()
    built_roads: list[dict[str, Any]] = []
    for rdef in raw_defs:
        step = 7.5 if rdef["is_bridge"] or rdef["id"] in ("ruta_sierra", "sierra_summit_trail", "cerro_bruma_trail") else 9.5
        pts_2d, pins = catmull_rom_resample(rdef["waypoints"], step_m=step)
        ys = solve_road_elevations(pts_2d, pins, hm, is_bridge=rdef["is_bridge"], max_grade=0.132)
        pts_3d = [[round(pts_2d[i][0], 2), round(ys[i], 3), round(pts_2d[i][1], 2)] for i in range(len(pts_2d))]
        built_roads.append({
            "id": rdef["id"],
            "name": rdef["name"],
            "surface": rdef["surface"],
            "width": float(rdef["width"]),
            "is_bridge": bool(rdef["is_bridge"]),
            "has_guardrail": bool(rdef["has_guardrail"]),
            "embankment": float(rdef["embankment"]),
            "points": pts_3d,
        })

    print("[ISLAND] Carving roadbeds & embankments into heightmap...")
    carve_roads_into_heightmap(hm, built_roads)

    # Re-bake conformed road Y heights directly from carved heightmap, verify max grade <= 14%,
    # and enforce final micro-grade polish so terrain & road ribbons match within centimeters!
    total_road_m = 0.0
    max_grade_pct = 0.0
    worst_grade_road = ""
    bridge_spans: list[dict[str, Any]] = []

    for road in built_roads:
        pts = road["points"]
        if not road["is_bridge"]:
            # Blend 85% carved terrain height + 15% engineered spline Y (keeps exact flush ground contact & zero spikes)
            for p in pts:
                terr_y = sample_heightmap(hm, p[0], p[2])
                p[1] = round(lerp(p[1], terr_y, 0.85), 3)
            # Final bidirectional 13.8% grade safety clamp + micro-smoothing
            if len(pts) >= 4:
                for _ in range(6):
                    for i in range(1, len(pts) - 1):
                        pts[i][1] = round(0.24 * pts[i - 1][1] + 0.52 * pts[i][1] + 0.24 * pts[i + 1][1], 3)
                    for i in range(len(pts) - 1):
                        horiz = max(0.5, math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][2] - pts[i][2]))
                        max_dy = 0.136 * horiz
                        dy = pts[i + 1][1] - pts[i][1]
                        if abs(dy) > max_dy:
                            pts[i + 1][1] = round(pts[i][1] + math.copysign(max_dy, dy), 3)
                    for i in range(len(pts) - 2, -1, -1):
                        horiz = max(0.5, math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][2] - pts[i][2]))
                        max_dy = 0.136 * horiz
                        dy = pts[i][1] - pts[i + 1][1]
                        if abs(dy) > max_dy:
                            pts[i][1] = round(pts[i + 1][1] + math.copysign(max_dy, dy), 3)

        road_len = 0.0
        road_max_g = 0.0
        for i in range(len(pts) - 1):
            dx = pts[i + 1][0] - pts[i][0]
            dy = pts[i + 1][1] - pts[i][1]
            dz = pts[i + 1][2] - pts[i][2]
            horiz = math.hypot(dx, dz)
            road_len += math.sqrt(dx * dx + dy * dy + dz * dz)
            if horiz > 1.0 and not road["is_bridge"]:
                g = abs(dy) / horiz * 100.0
                if g > road_max_g:
                    road_max_g = g
                if g > max_grade_pct:
                    max_grade_pct = g
                    worst_grade_road = road["id"]
        road["length_m"] = round(road_len, 1)
        total_road_m += road_len

        if road["is_bridge"]:
            mid = pts[len(pts) // 2]
            bridge_spans.append({
                "road_id": road["id"],
                "name": road["name"],
                "start": pts[0],
                "end": pts[-1],
                "mid_deck": mid,
                "width": road["width"],
                "seabed_y": round(sample_heightmap(hm, mid[0], mid[2]), 2),
                "length_m": road["length_m"],
            })

    # Re-carve lightly once with final grade-clamped road heights so heightmap matches ribbon to < 0.05m everywhere!
    carve_roads_into_heightmap(hm, built_roads)

    total_road_km = (total_road_m + 190.0) / 1000.0

    # Diagnostics
    h_min = min(hm)
    h_max = max(hm)
    h_hero = sample_heightmap(hm, 0.0, 0.0)
    h_pico = sample_heightmap(hm, -220.0, -440.0)
    h_cb = sample_heightmap(hm, -560.0, -620.0)
    h_mir = sample_heightmap(hm, 95.0, -420.0)
    h_faro = sample_heightmap(hm, 920.0, -820.0)
    h_inlet = sample_heightmap(hm, 690.0, -610.0)
    t2 = time.perf_counter()
    print(
        f"[ISLAND] Road carving done in {t2 - t1:.2f}s | Height range: [{h_min:.2f}m, +{h_max:.2f}m] | "
        f"Roads: {len(built_roads)} splines ({total_road_km:.2f} km), max grade: {max_grade_pct:.1f}% ({worst_grade_road})"
    )
    print(
        f"[ISLAND] Landmarks -> Avenida(0,0)={h_hero:.2f}m | PicoSolmara={h_pico:.2f}m | CerroBruma={h_cb:.2f}m | "
        f"Mirador={h_mir:.2f}m | PuntaFaro={h_faro:.2f}m | BridgeInletSeabed={h_inlet:.2f}m"
    )

    hm_path = OUT_DIR / "island_heightmap.bin"
    hm_path.write_bytes(struct.pack(f"<{GRID_N * GRID_N}f", *hm))
    print(f"[WRITE] {hm_path} ({hm_path.stat().st_size:,} bytes)")

    build_pads = [
        {"id": "avenida_del_sol", "kind": "rect", "x_min": -48.0, "x_max": 14.0, "z_min": -100.0, "z_max": 100.0, "target_y": 0.0, "urban": True},
        {"id": "distrito_central", "kind": "rect", "x_min": -620.0, "x_max": -56.0, "z_min": -180.0, "z_max": 500.0, "target_y": 0.4, "urban": True},
        {"id": "puerto_calma", "kind": "rect", "x_min": -500.0, "x_max": 80.0, "z_min": 560.0, "z_max": 1040.0, "target_y": 0.2, "urban": True},
        {"id": "puerto_norte", "kind": "rect", "x_min": -20.0, "x_max": 460.0, "z_min": -1160.0, "z_max": -860.0, "target_y": 1.2, "urban": True},
        {"id": "punta_faro", "kind": "circle", "cx": 920.0, "cz": -820.0, "radius": 125.0, "target_y": 48.0, "urban": False},
        {"id": "mirador_del_sol", "kind": "circle", "cx": 95.0, "cz": -420.0, "radius": 48.0, "target_y": 148.0, "urban": True},
        {"id": "pico_solmara_summit", "kind": "circle", "cx": -220.0, "cz": -440.0, "radius": 22.0, "target_y": 315.0, "urban": False},
        {"id": "pueblo_vista", "kind": "circle", "cx": -760.0, "cz": -290.0, "radius": 125.0, "target_y": 64.0, "urban": True},
        {"id": "valle_verde", "kind": "circle", "cx": -680.0, "cz": 240.0, "radius": 105.0, "target_y": 18.0, "urban": False},
        {"id": "aldea_palmar", "kind": "circle", "cx": -1050.0, "cz": 360.0, "radius": 110.0, "target_y": 2.2, "urban": True},
        {"id": "cala_esmeralda", "kind": "circle", "cx": -480.0, "cz": -1040.0, "radius": 80.0, "target_y": 0.5, "urban": False},
    ]

    regions = [
        {"id": "avenida_del_sol", "name": "Avenida del Sol", "subtitle": "Nadmorski Bulwar Art Deco", "center": [0.0, 0.0, 0.0], "radius": 115.0, "priority": 10},
        {"id": "playa_solmara", "name": "Playa Solmara", "subtitle": "Złota Plaża Wschodniej Zatoki", "center": [42.0, -0.5, 0.0], "radius": 110.0, "priority": 8},
        {"id": "distrito_central", "name": "Distrito Central", "subtitle": "Śródmieście Metropolii Solmara", "center": [-335.0, 0.4, 160.0], "radius": 380.0, "priority": 5},
        {"id": "puerto_calma", "name": "Puerto Calma", "subtitle": "Południowy Port Kontenerowy", "center": [-210.0, 0.2, 800.0], "radius": 340.0, "priority": 7},
        {"id": "puerto_norte", "name": "Puerto Norte", "subtitle": "Północne Miasteczko Portowe", "center": [220.0, 1.2, -1010.0], "radius": 270.0, "priority": 7},
        {"id": "punta_faro", "name": "Punta Faro", "subtitle": "Wschodni Klif z Latarnią Morską", "center": [920.0, 48.0, -820.0], "radius": 185.0, "priority": 8},
        {"id": "mirador_del_sol", "name": "Mirador del Sol", "subtitle": "Górski Taras Widokowy", "center": [95.0, 148.0, -420.0], "radius": 95.0, "priority": 9},
        {"id": "pico_solmara", "name": "Sierra de Oro — Pico Solmara", "subtitle": "Szczyt Wulkaniczny (318 m)", "center": [-220.0, 315.0, -440.0], "radius": 265.0, "priority": 6},
        {"id": "cerro_bruma", "name": "Cerro Bruma", "subtitle": "Zachodni Szczyt Mgieł (235 m)", "center": [-560.0, 235.0, -620.0], "radius": 215.0, "priority": 6},
        {"id": "pueblo_vista", "name": "Pueblo Vista", "subtitle": "Górska Wioska na Wzgórzu", "center": [-760.0, 64.0, -290.0], "radius": 175.0, "priority": 8},
        {"id": "valle_verde", "name": "Valle Verde", "subtitle": "Zielona Dolina i Rozdroża", "center": [-680.0, 18.0, 240.0], "radius": 175.0, "priority": 7},
        {"id": "aldea_palmar", "name": "Aldea Palmar", "subtitle": "Zachodnia Wioska Rybacka", "center": [-1050.0, 2.2, 360.0], "radius": 170.0, "priority": 8},
        {"id": "cala_esmeralda", "name": "Cala Esmeralda", "subtitle": "Szmaragdowa Laguna Północna", "center": [-480.0, 0.5, -1040.0], "radius": 165.0, "priority": 8},
        {"id": "playa_dorada", "name": "Playa Dorada", "subtitle": "Wschodnie Wybrzeże i Most Łukowy", "center": [520.0, 6.0, -460.0], "radius": 245.0, "priority": 5},
    ]

    camera_presets = {
        "avenida_del_sol": {"pos": [3.5, 2.6, 48.0], "look_at": [-3.0, 4.2, -18.0], "label": "Avenida del Sol"},
        "mirador_del_sol": {"pos": [108.0, 154.0, -405.0], "look_at": [15.0, 14.0, 20.0], "label": "Mirador del Sol"},
        "pico_solmara": {"pos": [-192.0, 326.0, -412.0], "look_at": [-50.0, 20.0, 80.0], "label": "Szczyt Pico Solmara"},
        "punta_faro": {"pos": [965.0, 62.0, -765.0], "look_at": [690.0, 16.0, -610.0], "label": "Latarnia Punta Faro"},
        "coastal_bridge": {"pos": [770.0, 34.0, -545.0], "look_at": [685.0, 12.0, -615.0], "label": "Most Łukowy"},
        "pueblo_vista": {"pos": [-685.0, 84.0, -210.0], "look_at": [-775.0, 66.0, -305.0], "label": "Pueblo Vista"},
        "puerto_calma": {"pos": [52.0, 42.0, 1085.0], "look_at": [-220.0, 8.0, 790.0], "label": "Port Puerto Calma"},
        "puerto_norte": {"pos": [340.0, 38.0, -1195.0], "look_at": [160.0, 10.0, -980.0], "label": "Puerto Norte"},
        "cala_esmeralda": {"pos": [-425.0, 56.0, -920.0], "look_at": [-485.0, 0.0, -1065.0], "label": "Cala Esmeralda"},
        "aldea_palmar": {"pos": [-1155.0, 24.0, 445.0], "look_at": [-1035.0, 4.0, 355.0], "label": "Aldea Palmar"},
        "island_overview": {"pos": [1280.0, 680.0, 1180.0], "look_at": [-180.0, 40.0, -160.0], "label": "Panorama Wyspy Solmara"},
    }

    print("[ISLAND] Generating 1024x1024 RGBA8 biome splatmap...")
    splat = generate_splatmap(hm, built_roads)
    splat_path = OUT_DIR / "island_splatmap.png"
    splat.save(splat_path, compress_level=6)
    print(f"[WRITE] {splat_path} ({splat_path.stat().st_size:,} bytes)")

    print("[ISLAND] Generating 1024x1024 dark neo-noir topographic minimap...")
    minimap = generate_minimap(hm, built_roads, build_pads)
    minimap_path = OUT_DIR / "island_minimap.png"
    minimap.save(minimap_path, compress_level=6)
    print(f"[WRITE] {minimap_path} ({minimap_path.stat().st_size:,} bytes)")

    clean_roads = [
        {
            "id": r["id"],
            "name": r["name"],
            "surface": r["surface"],
            "width": r["width"],
            "is_bridge": r["is_bridge"],
            "has_guardrail": r["has_guardrail"],
            "length_m": r["length_m"],
            "points": r["points"],
        }
        for r in built_roads
    ]

    layout = {
        "world": {
            "name": "Isla Solmara",
            "size": WORLD_SIZE,
            "half_size": HALF,
            "ocean_y": OCEAN_Y,
            "grid_size": GRID_N,
            "cell_size": CELL_SIZE,
            "min_height": round(float(h_min), 3),
            "max_height": round(float(h_max), 3),
            "total_road_km": round(total_road_km, 2),
            "max_road_grade_pct": round(max_grade_pct, 2),
        },
        "hero_avenida_bounds": {
            "x_min": -48.0,
            "x_max": 14.0,
            "z_min": -100.0,
            "z_max": 100.0,
            "suppress_x_min": -13.5,
            "suppress_x_max": 54.0,
            "suppress_z_min": -94.0,
            "suppress_z_max": 94.0,
        },
        "regions": regions,
        "build_pads": build_pads,
        "bridge_spans": bridge_spans,
        "camera_presets": camera_presets,
        "roads": clean_roads,
    }

    layout_path = OUT_DIR / "island_layout.json"
    layout_path.write_text(json.dumps(layout, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[WRITE] {layout_path} ({layout_path.stat().st_size:,} bytes)")
    print(f"[ISLAND] Generation complete in {time.perf_counter() - t0:.2f}s!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
