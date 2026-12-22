#!/usr/bin/env python3
"""
Generate all original high-craft Solmara procedural textures (botanical palm fronds,
Art Deco neon signs, transit poster, woven striped awnings) and sculpted binary glTF 2.0
(.glb) architectural models, botanical palms, and coastal beachfront props.
"""

from __future__ import annotations

import json
import math
import random
import struct
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glb_builder import GlbBuilder, Vec3, v_add, v_cross, v_len, v_norm, v_scale, v_sub

ROOT = Path(__file__).resolve().parent.parent
TEX_FOLIAGE = ROOT / "assets" / "textures" / "foliage"
TEX_SIGNS = ROOT / "assets" / "textures" / "signs"
TEX_FABRICS = ROOT / "assets" / "textures" / "fabrics"
GEN_MODELS = ROOT / "assets" / "models" / "generated"

FONTS_DIR = Path("C:/Windows/Fonts")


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
# 1. PROCEDURAL BOTANICAL & SIGNAGE TEXTURES (Pillow)
# ============================================================================

def generate_palm_frond_textures() -> list[Path]:
    """
    Generates 1024x1024 botanical pinnate palm frond albedo (RGBA with bled RGB margins),
    tangent-space OpenGL normal map, and waxy leaf roughness map.
    """
    TEX_FOLIAGE.mkdir(parents=True, exist_ok=True)
    S = 1024
    rng = random.Random(42)

    albedo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    height_img = Image.new("L", (S, S), 0)
    rough_img = Image.new("L", (S, S), 110)

    d_alb = ImageDraw.Draw(albedo)
    d_h = ImageDraw.Draw(height_img)
    d_r = ImageDraw.Draw(rough_img)

    # Note: V=0 (top of image, y=0) -> tip OR base?
    # Convention: v=0 at base (stem, y=S-1 -> wait! In glTF UV, v=0 is TOP of image y=0, v=1 is BOTTOM y=S-1).
    # Let's map v=0 (base petiole) at y=S-1 and v=1 (tip) at y=0, OR easier:
    # Base petiole at y=0 (v=0) and tip at y=S-1 (v=1)! Let's place BASE at y=S-1 (v=1) and TIP at y=0 (v=0),
    # and match UV cleanly in build_palm_tree! Even simpler: BASE at y=S-1 (v=1), TIP at y=0 (v=0) so opening the PNG looks natural upright!

    cx = S // 2

    # Draw 66 pairs of serrated, tapered, gracefully arched pinnate leaflets
    n_pairs = 66
    for i in range(n_pairs):
        t = i / (n_pairs - 1)  # 0 = near base, 1 = near tip
        y_base = int(S * (0.95 - 0.90 * t))

        # Envelope for frond width: tapers smoothly at base and tip, lush & full in mid-frond
        env = math.sin(math.pow(t, 0.72) * math.pi)
        env = max(0.14, env)
        max_len = S * 0.45 * env

        for side in (-1, 1):
            # Subtle organic variation
            if rng.random() < 0.035:
                continue  # Occasional natural gap between leaflets
            length = max_len * rng.uniform(0.88, 1.07)
            # Swept forward angle: wider near base (~58 deg), swept sharply toward tip (~18 deg) near apex
            ang_deg = 62.0 - 44.0 * (t ** 1.15) + rng.uniform(-4.0, 4.0)
            ang = math.radians(ang_deg)

            # Build multi-segment gracefully curved lance-shaped leaflet polygon
            segs = 8
            half_w_base = (8.5 - 3.5 * t) * rng.uniform(0.85, 1.15)
            spine_pts: list[tuple[float, float]] = []
            upper_edge: list[tuple[float, float]] = []
            lower_edge: list[tuple[float, float]] = []

            for s in range(segs + 1):
                u = s / segs
                # Slight forward sweep + gentle droop curvature toward tip
                curve_y = -math.cos(ang) * length * u - (length * 0.14) * (u ** 2.1)
                curve_x = side * (math.sin(ang) * length * u + (length * 0.04) * math.sin(u * math.pi))
                px = cx + curve_x
                py = y_base + curve_y
                spine_pts.append((px, py))

                # Perpendicular direction along leaflet
                dx = side * math.sin(ang)
                dy = -math.cos(ang) - 0.25 * u
                ln = math.hypot(dx, dy) + 1e-6
                nx, ny = -dy / ln, dx / ln
                # Taper width: widest around u=0.28, sharp lance tip at u=1.0
                w_profile = math.sin(math.pow(1.0 - u, 0.75) * math.pi * 0.85) * (1.0 - u * 0.88)
                if u < 0.15:
                    w_profile = 0.55 + 0.45 * (u / 0.15)
                hw = max(0.6, half_w_base * w_profile)
                upper_edge.append((px + nx * hw, py + ny * hw))
                lower_edge.append((px - nx * hw, py - ny * hw))

            # Rich tropical green gradient per leaflet (sunlit tips, deeper base)
            base_g = int(rng.uniform(86, 118) + 28 * t)
            base_r = int(base_g * rng.uniform(0.46, 0.58) + 16 * t)
            base_b = int(base_g * rng.uniform(0.24, 0.34))

            # Draw upper half & lower half of V-folded leaflet slightly shaded differently for crisp botanical relief!
            poly_full = upper_edge + list(reversed(lower_edge))
            poly_hi = upper_edge + list(reversed(spine_pts))
            poly_lo = spine_pts + list(reversed(lower_edge))

            d_alb.polygon(poly_full, fill=(base_r, base_g, base_b, 255))
            d_alb.polygon(poly_hi, fill=(min(255, base_r + 14), min(255, base_g + 18), min(255, base_b + 6), 255))
            d_alb.polygon(poly_lo, fill=(max(0, base_r - 12), max(0, base_g - 14), max(0, base_b - 6), 255))
            # Crisp central bright yellow-green vein along each leaflet
            d_alb.line(spine_pts, fill=(min(255, base_r + 36), min(255, base_g + 38), min(255, base_b + 12), 255), width=2)

            # Heightmap for normal relief: folded V ridge peaking at spine_pts
            d_h.polygon(poly_full, fill=125)
            d_h.line(spine_pts, fill=215, width=3)
            # Waxy smooth roughness on leaflet blades (~0.32 -> 82/255)
            d_r.polygon(poly_full, fill=int(rng.uniform(76, 98)))

    # Central woody-green rachis / midrib tapering from base (y=S-1) to apex (y=36)
    for k in range(80):
        u0 = k / 80.0
        u1 = (k + 1) / 80.0
        y0 = S - 1 - int(u0 * (S - 38))
        y1 = S - 1 - int(u1 * (S - 38))
        w = max(2, int(13.0 * (1.0 - 0.85 * u0)))
        col_r = int(112 - 22 * u0)
        col_g = int(134 + 14 * u0)
        col_b = int(52 - 10 * u0)
        d_alb.line([(cx, y0), (cx, y1)], fill=(col_r, col_g, col_b, 255), width=w)
        d_h.line([(cx, y0), (cx, y1)], fill=245, width=w)
        d_r.line([(cx, y0), (cx, y1)], fill=158, width=w)

    # Color-bleed RGB into alpha==0 pixels (prevents dark halos under mipmapping!)
    rgb_only = albedo.convert("RGB")
    alpha = albedo.getchannel("A")
    # Fill background with lush mid-foliage green, composite crisp foliage on top, keep original alpha!
    bg = Image.new("RGB", (S, S), (58, 102, 34))
    bg.paste(rgb_only, mask=alpha)
    bled = bg.filter(ImageFilter.GaussianBlur(radius=3))
    bled.paste(rgb_only, mask=alpha)
    albedo_clean = Image.merge("RGBA", (*bled.split(), alpha))

    # Build OpenGL tangent-space normal map from smoothed heightmap
    h_blur = height_img.filter(ImageFilter.GaussianBlur(radius=1.2))
    h_px = h_blur.load()
    norm_img = Image.new("RGB", (S, S), (128, 128, 255))
    n_px = norm_img.load()
    strength = 2.6
    for y in range(1, S - 1):
        for x in range(1, S - 1):
            dx = (h_px[x + 1, y] - h_px[x - 1, y]) / 255.0 * strength
            dy = (h_px[x, y - 1] - h_px[x, y + 1]) / 255.0 * strength  # OpenGL +Y up
            nx, ny, nz = -dx, -dy, 1.0
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            n_px[x, y] = (
                max(0, min(255, int((nx / ln * 0.5 + 0.5) * 255))),
                max(0, min(255, int((ny / ln * 0.5 + 0.5) * 255))),
                max(0, min(255, int((nz / ln * 0.5 + 0.5) * 255))),
            )

    p_alb = TEX_FOLIAGE / "palm_frond_albedo.png"
    p_nor = TEX_FOLIAGE / "palm_frond_normal.png"
    p_rgh = TEX_FOLIAGE / "palm_frond_roughness.png"
    albedo_clean.save(p_alb)
    norm_img.save(p_nor)
    rough_img.convert("RGB").save(p_rgh)
    return [p_alb, p_nor, p_rgh]


def _draw_neon_text(
    base: Image.Image,
    pos: tuple[float, float],
    text: str,
    font: ImageFont.FreeTypeFont | ImageFont.ImageFont,
    glow_rgb: tuple[int, int, int],
    core_rgb: tuple[int, int, int] = (255, 246, 240),
    anchor: str = "mm",
    blur_wide: float = 12.0,
    blur_mid: float = 4.0,
    stroke_w: int = 2,
) -> Image.Image:
    w, h = base.size
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.text(pos, text, font=font, fill=(*glow_rgb, 235), anchor=anchor, stroke_width=stroke_w + 2, stroke_fill=(*glow_rgb, 235))
    wide = layer.filter(ImageFilter.GaussianBlur(radius=blur_wide))
    # Keep wide halo soft & localized (alpha * 0.55) so background stays dark & letters razor-sharp!
    w_a = wide.getchannel("A").point(lambda a: int(a * 0.52))
    wide.putalpha(w_a)
    mid = layer.filter(ImageFilter.GaussianBlur(radius=blur_mid))

    out = Image.alpha_composite(base, wide)
    out = Image.alpha_composite(out, mid)
    d_out = ImageDraw.Draw(out)
    # Saturated colored neon tube outline + slim warm-tinted core (never solid blown-out white!)
    soft_core = (
        int(glow_rgb[0] * 0.42 + core_rgb[0] * 0.58),
        int(glow_rgb[1] * 0.42 + core_rgb[1] * 0.58),
        int(glow_rgb[2] * 0.42 + core_rgb[2] * 0.58),
    )
    d_out.text(pos, text, font=font, fill=(*glow_rgb, 255), anchor=anchor, stroke_width=stroke_w + 2, stroke_fill=(*glow_rgb, 255))
    d_out.text(pos, text, font=font, fill=(*soft_core, 255), anchor=anchor)
    return out


def _draw_neon_rect(
    base: Image.Image,
    rect: tuple[int, int, int, int],
    glow_rgb: tuple[int, int, int],
    width: int = 5,
    radius: int = 16,
    blur: float = 8.0,
) -> Image.Image:
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle(rect, radius=radius, outline=(*glow_rgb, 230), width=width + 2)
    g1 = layer.filter(ImageFilter.GaussianBlur(radius=blur))
    g1.putalpha(g1.getchannel("A").point(lambda a: int(a * 0.55)))
    out = Image.alpha_composite(base, g1)
    d_out = ImageDraw.Draw(out)
    d_out.rounded_rectangle(rect, radius=radius, outline=(*glow_rgb, 255), width=width)
    return out


def generate_sign_and_poster_textures() -> list[Path]:
    TEX_SIGNS.mkdir(parents=True, exist_ok=True)
    saved: list[Path] = []

    # 1. HOTEL SOLMARA — Vertical Art Deco Blade Sign (512x1024 RGBA, deep charcoal metal backing!)
    W, H = 512, 1024
    img = Image.new("RGBA", (W, H), (8, 10, 18, 255))
    d = ImageDraw.Draw(img)
    for x in range(28, W - 28, 18):
        d.line([(x, 28), (x, H - 28)], fill=(12, 15, 26, 255), width=2)
    d.rounded_rectangle((12, 12, W - 12, H - 12), radius=24, outline=(138, 104, 48, 255), width=8)
    img = _draw_neon_rect(img, (30, 30, W - 30, H - 30), (30, 224, 255), width=5, radius=18, blur=9.0)
    # Sunburst Art Deco crown emblem at top
    crown_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dc = ImageDraw.Draw(crown_layer)
    for ang_deg in range(-70, 71, 20):
        a = math.radians(ang_deg - 90)
        dc.line([(W // 2, 124), (W // 2 + math.cos(a) * 90, 124 + math.sin(a) * 58)], fill=(255, 184, 52, 255), width=5)
    img = Image.alpha_composite(img, crown_layer.filter(ImageFilter.GaussianBlur(5)))
    img = Image.alpha_composite(img, crown_layer)
    img = _draw_neon_text(img, (W // 2, 162), "H O T E L", load_font(56, True), (255, 184, 52), blur_wide=11, blur_mid=3, stroke_w=2)
    img = _draw_neon_rect(img, (72, 204, W - 72, 211), (255, 62, 122), width=4, radius=4, blur=7)
    letters = list("SOLMARA")
    f_big = load_font(96, True)
    for idx, ch in enumerate(letters):
        yy = 278 + idx * 96
        img = _draw_neon_text(img, (W // 2, yy), ch, f_big, (255, 58, 124), blur_wide=14, blur_mid=4, stroke_w=3)
    img = _draw_neon_text(img, (W // 2, 956), "•  COSTA DEL SOL  •", load_font(26, True), (36, 228, 255), blur_wide=7, blur_mid=2, stroke_w=1)
    p = TEX_SIGNS / "sign_hotel_solmara.png"
    img.save(p)
    saved.append(p)

    # 2. BRISA LOUNGE — Horizontal Iconic Nightclub Marquee Sign (1024x512 RGBA)
    W, H = 1024, 512
    img = Image.new("RGBA", (W, H), (7, 10, 18, 255))
    d = ImageDraw.Draw(img)
    for i in range(-10, 11):
        d.line([(W // 2, H), (W // 2 + i * 95, 0)], fill=(11, 16, 28, 255), width=2)
    d.rounded_rectangle((12, 12, W - 12, H - 12), radius=34, outline=(132, 146, 164, 255), width=7)
    img = _draw_neon_rect(img, (28, 28, W - 28, H - 28), (24, 226, 255), width=6, radius=26, blur=10)
    img = _draw_neon_rect(img, (46, 46, W - 46, H - 46), (255, 54, 148), width=4, radius=20, blur=8)
    wave = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dw = ImageDraw.Draw(wave)
    pts = [(90 + i * 16, 286 + math.sin(i * 0.45) * 14) for i in range(53)]
    dw.line(pts, fill=(28, 232, 255, 255), width=6)
    img = Image.alpha_composite(img, wave.filter(ImageFilter.GaussianBlur(6)))
    img = Image.alpha_composite(img, wave)
    img = _draw_neon_text(img, (W // 2, 178), "B R I S A", load_font(154, True), (24, 228, 255), blur_wide=14, blur_mid=4, stroke_w=3)
    img = _draw_neon_text(img, (W // 2, 370), "L O U N G E", load_font(88, True), (255, 52, 148), blur_wide=13, blur_mid=4, stroke_w=2)
    p = TEX_SIGNS / "sign_brisa_lounge.png"
    img.save(p)
    saved.append(p)

    # 3. CAFÉ PALMA — Warm Coastal Amber & Mint Neon Sign (1024x512 RGBA)
    W, H = 1024, 512
    img = Image.new("RGBA", (W, H), (8, 14, 16, 255))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((14, 14, W - 14, H - 14), radius=30, outline=(146, 114, 56, 255), width=7)
    img = _draw_neon_rect(img, (32, 32, W - 32, H - 32), (255, 180, 48), width=6, radius=22, blur=10)
    img = _draw_neon_rect(img, (50, 50, W - 50, H - 50), (42, 238, 164), width=3, radius=16, blur=7)
    img = _draw_neon_text(img, (W // 2, 192), "CAFÉ PALMA", load_font(126, True), (255, 176, 44), blur_wide=14, blur_mid=4, stroke_w=3)
    img = _draw_neon_text(img, (W // 2, 344), "ESPRESSO  •  COCKTAILS  •  TERRAZA", load_font(40, True), (46, 242, 168), blur_wide=9, blur_mid=3, stroke_w=1)
    p = TEX_SIGNS / "sign_cafe_palma.png"
    img.save(p)
    saved.append(p)

    # 4. BAHÍA 24H — Corner Bodega Turquoise & Coral Neon (1024x512 RGBA)
    W, H = 1024, 512
    img = Image.new("RGBA", (W, H), (8, 12, 18, 255))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((14, 14, W - 14, H - 14), radius=24, outline=(168, 86, 62, 255), width=7)
    img = _draw_neon_rect(img, (30, 30, W - 30, H - 30), (32, 228, 218), width=6, radius=18, blur=9)
    img = _draw_neon_text(img, (365, 215), "BAHÍA", load_font(148, True), (32, 232, 224), blur_wide=13, blur_mid=4, stroke_w=3)
    img = _draw_neon_text(img, (790, 215), "24H", load_font(152, True), (255, 86, 54), blur_wide=14, blur_mid=4, stroke_w=3)
    img = _draw_neon_rect(img, (75, 320, W - 75, 327), (255, 114, 62), width=4, radius=4, blur=7)
    img = _draw_neon_text(img, (W // 2, 396), "MERCADO  •  FRUTA FRESCA  •  COLD DRINKS", load_font(36, True), (255, 196, 76), blur_wide=8, blur_mid=2, stroke_w=1)
    p = TEX_SIGNS / "sign_bahia_24h.png"
    img.save(p)
    saved.append(p)

    # 5. SOLMARA TRANSIT — Retro-Modern Illuminated Bus Shelter Poster (768x1024 RGB)
    W, H = 768, 1024
    img = Image.new("RGB", (W, H), (20, 26, 46))
    px = img.load()
    # Sunset sky gradient -> deep turquoise ocean
    for y in range(H):
        t = y / H
        if t < 0.56:
            k = t / 0.56
            # Deep violet-indigo zenith -> warm magenta -> fiery coral-amber horizon
            r = int(26 + 229 * (k ** 1.15))
            g = int(28 + 130 * (k ** 1.7))
            b = int(78 + 50 * math.sin(k * math.pi) - 25 * k)
        else:
            k = (t - 0.56) / 0.44
            # Turquoise shimmering ocean -> deep coastal teal
            r = int(32 * (1.0 - k) + 12 * k)
            g = int(142 * (1.0 - k * 0.62) + 20)
            b = int(156 * (1.0 - k * 0.52) + 28)
        for x in range(W):
            px[x, y] = (max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))

    d = ImageDraw.Draw(img)
    # Glowing Art Deco stylized sun disc sinking cleanly into ocean horizon!
    hor_y = int(H * 0.56)
    sun_cx, sun_cy, sun_r = W // 2, hor_y - 24, 178
    sun_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(sun_layer)
    ds.ellipse((sun_cx - sun_r, sun_cy - sun_r, sun_cx + sun_r, sun_cy + sun_r), fill=(255, 214, 112, 255))
    # Horizontal retro sunset stripes ONLY above horizon inside the sun
    for sy in range(sun_cy + 28, hor_y, 16):
        ds.rectangle((sun_cx - sun_r - 4, sy, sun_cx + sun_r + 4, sy + 5), fill=(240, 102, 82, 255))
    # Clip sun strictly above horizon line!
    ds.rectangle((0, hor_y, W, H), fill=(0, 0, 0, 0))
    img = Image.alpha_composite(img.convert("RGBA"), sun_layer).convert("RGB")
    d = ImageDraw.Draw(img)

    # Shimmering golden sun reflection bars on ocean water
    for i in range(10):
        yy = hor_y + 12 + i * 13
        hw = max(26, int(146 * (1.0 - i / 11.0)))
        d.rounded_rectangle((sun_cx - hw, yy, sun_cx + hw, yy + 5), radius=3, fill=(255, 198, 108))

    # Art Deco silhouette skyline on left side of horizon
    sil = (20, 22, 46)
    d.rectangle((48, hor_y - 190, 148, hor_y), fill=sil)
    d.rectangle((70, hor_y - 235, 126, hor_y - 190), fill=sil)
    d.rectangle((92, hor_y - 275, 104, hor_y - 235), fill=sil)
    d.rectangle((158, hor_y - 135, 244, hor_y), fill=sil)
    d.rectangle((176, hor_y - 160, 226, hor_y - 135), fill=sil)
    # Warm lit windows in both silhouette buildings
    for wy in range(hor_y - 170, hor_y - 20, 20):
        for wx in range(62, 138, 18):
            d.rectangle((wx, wy, wx + 8, wy + 10), fill=(255, 210, 120))
    for wy in range(hor_y - 118, hor_y - 18, 20):
        for wx in range(170, 234, 18):
            d.rectangle((wx, wy, wx + 8, wy + 10), fill=(72, 232, 228) if (wx + wy) % 3 == 0 else (255, 202, 118))

    # Silhouetted curving palm tree on right with graceful arched feathered fronds!
    trunk_pts = []
    for k in range(16):
        u = k / 15.0
        tx = W - 64 - 130 * (u ** 1.25) - 18 * math.sin(u * math.pi)
        ty = hor_y + 85 - 315 * u
        trunk_pts.append((tx, ty))
    for k in range(len(trunk_pts) - 1):
        w_tr = max(6, int(19 * (1.0 - 0.55 * (k / 15.0))))
        d.line([trunk_pts[k], trunk_pts[k + 1]], fill=(16, 20, 40), width=w_tr)
    top_x, top_y = trunk_pts[-1]
    for a_deg, flen, droop_v in [(-165, 145, 58), (-138, 155, 42), (-108, 130, 18), (-72, 125, 16), (-36, 150, 44), (-6, 155, 65), (28, 140, 75), (155, 135, 68)]:
        a = math.radians(a_deg)
        spine = []
        for s in range(12):
            u = s / 11.0
            fx = top_x + math.cos(a) * flen * u
            fy = top_y + math.sin(a) * flen * u + droop_v * (u ** 2.0)
            spine.append((fx, fy))
        d.line(spine, fill=(16, 20, 40), width=5)
        for s in range(2, 11):
            u = s / 11.0
            sx, sy = spine[s]
            lx = math.cos(a) * 10
            ly = 24 * (1.0 - 0.55 * u)
            d.line([(sx, sy), (sx - lx * 0.4, sy + ly)], fill=(16, 20, 40), width=3)

    # Sleek lower dark transit card overlay
    d.rounded_rectangle((46, int(H * 0.69), W - 46, H - 46), radius=24, fill=(12, 22, 36), outline=(56, 222, 228), width=4)
    # Route line diagram
    ly = int(H * 0.79)
    d.line([(106, ly), (W - 106, ly)], fill=(255, 92, 114), width=8)
    stops = ["PLAYA NORTE", "AVENIDA DEL SOL", "PASEO CORAL", "MARINA SUR"]
    f_sm = load_font(20, True)
    for idx, st in enumerate(stops):
        sx = int(116 + idx * ((W - 232) / 3.0))
        fill_c = (255, 220, 100) if idx == 1 else (56, 235, 232)
        d.ellipse((sx - 13, ly - 13, sx + 13, ly + 13), fill=fill_c, outline=(12, 22, 36), width=3)
        d.text((sx, ly + 32 + (idx % 2) * 24), st, font=f_sm, fill=(235, 242, 246), anchor="mm")

    # Header & footer typography
    d.rounded_rectangle((22, 22, W - 22, H - 22), radius=20, outline=(245, 206, 126), width=5)
    d.text((W // 2, 105), "SOLMARA", font=load_font(104, True), fill=(255, 248, 236), anchor="mm")
    d.text((W // 2, 178), "COASTAL TRANSIT  •  LÍNEA 1", font=load_font(34, True), fill=(72, 240, 236), anchor="mm")
    d.text((W // 2, int(H * 0.735)), "PARADA: AVENIDA DEL SOL / HOTEL SOLMARA", font=load_font(26, True), fill=(255, 206, 108), anchor="mm")
    d.text((W // 2, H - 84), "EVERY 10 MIN  •  06:00 – 02:00  •  COSTA DEL SOL", font=load_font(22, False), fill=(176, 212, 218), anchor="mm")

    p = TEX_SIGNS / "poster_solmara_transit.png"
    img.save(p)
    saved.append(p)
    return saved


def generate_fabric_textures() -> list[Path]:
    TEX_FABRICS.mkdir(parents=True, exist_ok=True)
    specs = [
        ("awning_stripe_teal.png", (28, 122, 124), (240, 232, 214), 64),
        ("awning_stripe_coral.png", (214, 92, 74), (244, 235, 218), 64),
        ("umbrella_stripe_coral.png", (226, 102, 78), (248, 242, 228), 51),
    ]
    saved: list[Path] = []
    rng = random.Random(101)
    for fname, col_a, col_b, stripe_w in specs:
        S = 512
        img = Image.new("RGB", (S, S))
        px = img.load()
        for y in range(S):
            weft = ((y % 4) - 1.5) * 3.0
            for x in range(S):
                warp = ((x % 4) - 1.5) * 3.0
                base = col_a if ((x // stripe_w) % 2 == 0) else col_b
                # Thin gold accent pinstripe along edges of stripe
                rem = x % stripe_w
                if rem in (0, 1, stripe_w - 1):
                    base = (218, 182, 118)
                n = rng.uniform(-5, 5) + weft + warp
                px[x, y] = (
                    max(0, min(255, int(base[0] + n))),
                    max(0, min(255, int(base[1] + n))),
                    max(0, min(255, int(base[2] + n))),
                )
        p = TEX_FABRICS / fname
        img.save(p)
        saved.append(p)
    return saved


# ============================================================================
# 2. BOTANICAL 3D PALM TREES (Curved ringed trunks + V-folded multi-segment fronds)
# ============================================================================

def build_palm_tree(
    name: str,
    height: float,
    lean_x: float,
    lean_z: float,
    s_curve: float,
    base_r: float,
    top_r: float,
    n_fronds: int,
    frond_len: float,
    crownshaft_h: float,
    seed: int,
) -> dict:
    rng = random.Random(seed)
    b = GlbBuilder(name)

    # Build curved segmented ringed trunk (32 vertical rings, 12-sided, subtle coconut ring ridges!)
    rings = 32
    sides = 12
    trunk_pts: list[Vec3] = []
    trunk_radii: list[float] = []
    for i in range(rings + 1):
        t = i / rings
        # Smooth organic S-curve + coastal breeze lean
        x = lean_x * (t ** 1.45) + s_curve * math.sin(t * math.pi * 1.15)
        z = lean_z * (t ** 1.45) + s_curve * 0.45 * math.sin(t * math.pi * 1.4)
        y = height * t - 0.15  # Bury 0.15m into soil bed
        # Slender root flare near base + graceful taper + leaf-scar ring ridges
        flare = 0.105 * math.exp(-t * 14.0)
        ridge = 0.013 * (0.5 + 0.5 * math.sin(i * math.pi * 1.5)) * (1.0 - 0.5 * t)
        r = base_r * (1.0 - t) + top_r * t + flare + ridge
        trunk_pts.append((x, y, z))
        trunk_radii.append(r)

    bk = b.bucket("mat_palm_bark")
    ring_verts: list[list[int]] = []
    cum_v = 0.0
    for i in range(rings + 1):
        p = trunk_pts[i]
        r = trunk_radii[i]
        if i == 0:
            tang = v_norm(v_sub(trunk_pts[1], trunk_pts[0]))
        elif i == rings:
            tang = v_norm(v_sub(trunk_pts[-1], trunk_pts[-2]))
        else:
            tang = v_norm(v_sub(trunk_pts[i + 1], trunk_pts[i - 1]))
        if i > 0:
            cum_v += v_len(v_sub(trunk_pts[i], trunk_pts[i - 1]))

        right = v_norm(v_cross(tang, (0.0, 0.0, 1.0)))
        fwd = v_norm(v_cross(right, tang))
        row: list[int] = []
        for s in range(sides + 1):
            u = s / sides
            ang = u * math.tau
            ca, sa = math.cos(ang), math.sin(ang)
            n = v_add(v_scale(right, ca), v_scale(fwd, sa))
            pos = v_add(p, v_scale(n, r))
            row.append(bk.add_vertex(pos, n, (u * 2.0, cum_v * 0.65)))
        ring_verts.append(row)

    for i in range(rings):
        r0, r1 = ring_verts[i], ring_verts[i + 1]
        for s in range(sides):
            bk.indices.extend((r0[s], r0[s + 1], r1[s + 1], r0[s], r1[s + 1], r1[s]))

    # Smooth green crownshaft at top of trunk
    top_p = trunk_pts[-1]
    top_tang = v_norm(v_sub(trunk_pts[-1], trunk_pts[-3]))
    cs_base = v_add(top_p, v_scale(top_tang, -0.15))
    cs_top = v_add(top_p, v_scale(top_tang, crownshaft_h))
    cs_mid = v_add(top_p, v_scale(top_tang, crownshaft_h * 0.55))
    b.add_cylinder_y("mat_palm_crown", cs_base[0], cs_base[2], cs_base[1], cs_top[1], top_r * 1.08, top_r * 0.78, segs=12)

    # Cluster of 8 realistic 3D hanging coconuts tucked under the frond crown
    for c in range(8):
        ang = (c / 8.0) * math.tau + rng.uniform(-0.18, 0.18)
        rad = top_r * 1.15 + rng.uniform(0.02, 0.08)
        cy = cs_base[1] + crownshaft_h * rng.uniform(0.45, 0.78)
        cx = cs_mid[0] + math.cos(ang) * rad
        cz = cs_mid[2] + math.sin(ang) * rad
        b.add_sphere("mat_coconut", (cx, cy, cz), 0.11, 0.14, 0.11, stacks=6, slices=8)

    # Multi-layered crown of arched, 3D V-folded multi-segment fronds!
    crown_origin = (cs_top[0], cs_top[1] - 0.12, cs_top[2])
    bf = b.bucket("mat_palm_frond")

    # 3 natural whorls: upper upright young fronds, mid lush arch, lower mature drooping
    whorls = [
        (max(5, n_fronds // 4), 0.72, 0.78, 0.35),        # Upper upright
        (max(8, n_fronds // 2), 0.34, 1.05, 0.62),        # Middle sweeping
        (n_fronds - max(5, n_fronds // 4) - max(8, n_fronds // 2), -0.05, 0.96, 0.85),  # Lower drooping
    ]

    for w_idx, (count, elev_base, len_mul, droop_mul) in enumerate(whorls):
        for f in range(count):
            az = ((f + 0.37 * w_idx) / max(1, count)) * math.tau + rng.uniform(-0.22, 0.22)
            elev = elev_base + rng.uniform(-0.14, 0.14)
            flen = frond_len * len_mul * rng.uniform(0.88, 1.14)
            fwidth = flen * rng.uniform(0.32, 0.40)
            droop = flen * droop_mul * rng.uniform(0.48, 0.68)
            roll = rng.uniform(-0.22, 0.22)

            dir_h = (math.cos(az), 0.0, math.sin(az))
            side_h = (-math.sin(az), 0.0, math.cos(az))
            # Apply slight roll around frond axis
            c_rl, s_rl = math.cos(roll), math.sin(roll)

            segs = 9
            # 3 columns per segment: left edge (u=0), center rachis (u=0.5), right edge (u=1) -> V-folded 3D volume!
            rows: list[tuple[int, int, int]] = []
            for s in range(segs + 1):
                t = s / segs  # 0 at stem base (UV v=1.0), 1 at frond tip (UV v=0.0)
                horiz = flen * t
                vert = math.sin(elev) * horiz - droop * (t ** 2.15)
                cx = crown_origin[0] + dir_h[0] * horiz
                cy = crown_origin[1] + vert + 0.06 * w_idx
                cz = crown_origin[2] + dir_h[2] * horiz

                # Frond tangent for local up/normal
                dh = flen
                dv = math.sin(elev) * flen - droop * 2.15 * (max(t, 0.02) ** 1.15)
                tang = v_norm((dir_h[0] * dh, dv, dir_h[2] * dh))
                up_local = v_norm(v_cross(side_h, tang))
                # Rolled lateral & up basis
                lat = v_add(v_scale(side_h, c_rl), v_scale(up_local, s_rl))
                upv = v_add(v_scale(up_local, c_rl), v_scale(side_h, -s_rl))

                hw = fwidth * 0.5
                v_drop = hw * 0.34  # V-fold downward angle of left/right blades for genuine 3D thickness!
                p_mid = (cx, cy, cz)
                p_left = v_add(v_add(p_mid, v_scale(lat, -hw)), v_scale(upv, -v_drop))
                p_right = v_add(v_add(p_mid, v_scale(lat, hw)), v_scale(upv, -v_drop))

                n_mid = upv
                n_left = v_norm(v_add(upv, v_scale(lat, -0.35)))
                n_right = v_norm(v_add(upv, v_scale(lat, 0.35)))

                uv_v = 1.0 - t  # v=1 base petiole, v=0 tip (matches palm_frond_albedo.png!)
                il = bf.add_vertex(p_left, n_left, (0.0, uv_v))
                im = bf.add_vertex(p_mid, n_mid, (0.5, uv_v))
                ir = bf.add_vertex(p_right, n_right, (1.0, uv_v))
                rows.append((il, im, ir))

            for s in range(segs):
                l0, m0, r0 = rows[s]
                l1, m1, r1 = rows[s + 1]
                # Left blade strip & right blade strip
                bf.indices.extend((l0, m0, m1, l0, m1, l1))
                bf.indices.extend((m0, r0, r1, m0, r1, m1))

    return b.export_glb(GEN_MODELS / f"{name}.glb")


# ============================================================================
# 3. HERO SCULPTED ART DECO BUILDINGS (Front facade at X=0 facing +X!)
# ============================================================================

def build_hotel_solmara() -> dict:
    """
    Grand 4-story + 23.5m stepped ziggurat corner Art Deco oceanfront hotel.
    Width: 24m (Z=-12..+12), Depth: 16m (X=-16..0), Front facade at X=0 facing +X.
    """
    b = GlbBuilder("hotel_solmara")
    W_HALF = 12.0
    DEPTH = 16.0
    H_MAIN = 18.0
    CORNER_R = 1.6

    # 1. Foundation plinth + limestone rusticated base (-0.35 to 1.05m)
    b.add_box("mat_limestone", -DEPTH, -0.35, -W_HALF, -0.02, 1.05, W_HALF, uv_scale=0.45)

    # 2. Main rear/side building volume (from X=-DEPTH to X=-0.38 so front facade at X=0 has real recessed depth!)
    b.add_box("mat_stucco_cream", -DEPTH, 1.05, -W_HALF, -0.38, H_MAIN, W_HALF, uv_scale=0.32, faces="nx,py,pz,nz")
    b.add_box("mat_roof_tar", -DEPTH + 0.5, H_MAIN - 0.1, -W_HALF + 0.5, -0.5, H_MAIN + 0.05, W_HALF - 0.5, uv_scale=0.25)

    # 3. Front facade openings list (z_min, z_max, y_min, y_max) for genuine perforated masonry at X=0!
    openings: list[tuple[float, float, float, float]] = []
    # Grand double-height recessed lobby opening (Z=-3.8..+3.8, Y=0.0..4.5)
    openings.append((-3.8, 3.8, 0.0, 4.5))
    # Ground-floor flanking showcase windows
    for zc in (-8.4, -5.8, 5.8, 8.4):
        openings.append((zc - 1.0, zc + 1.0, 1.05, 3.85))
    # Upper floors (floors 2, 3, 4) — 6 sculpted window bays per floor
    floor_ys = [5.2, 9.2, 13.2]
    upper_bays = [-9.2, -6.4, -2.5, 2.5, 6.4, 9.2]
    for fy in floor_ys:
        for zc in upper_bays:
            w = 2.0 if abs(zc) < 4.0 else 1.85
            openings.append((zc - w * 0.5, zc + w * 0.5, fy + 0.35, fy + 2.85))

    # Perforated main front masonry wall at X=0 (between rounded corner bays Z=-10.6..+10.6)
    b.add_perforated_wall_px("mat_stucco_cream", 0.0, 0.0, H_MAIN, -W_HALF + CORNER_R, W_HALF - CORNER_R, openings, uv_scale=0.32)

    # Rounded Streamline Art Deco corner bays at Z=-12+R and Z=+12-R
    for sign_z in (-1, 1):
        cz = sign_z * (W_HALF - CORNER_R)
        cx = -CORNER_R
        # Quarter-cylinder facing +X and sign_z*Z
        a_start = 0.0 if sign_z > 0 else -math.pi * 0.5
        b.add_cylinder_y("mat_stucco_cream", cx, cz, 1.05, H_MAIN, CORNER_R, CORNER_R, segs=10, cap_bottom=False, cap_top=True, uv_scale=0.35, angle_start=a_start, angle_span=math.pi * 0.5)
        b.add_cylinder_y("mat_limestone", cx, cz, -0.35, 1.05, CORNER_R + 0.06, CORNER_R + 0.06, segs=10, cap_bottom=False, cap_top=True, uv_scale=0.45, angle_start=a_start, angle_span=math.pi * 0.5)
        # Wrap-around horizontal Art Deco eyebrow sun-visors on every floor around rounded corners!
        for ey in (4.85, 8.85, 12.85, 16.85):
            b.add_cylinder_y("mat_stucco_cream", cx, cz, ey, ey + 0.24, CORNER_R + 0.62, CORNER_R + 0.56, segs=10, uv_scale=0.45, angle_start=a_start, angle_span=math.pi * 0.5)
            b.add_cylinder_y("mat_stucco_teal", cx, cz, ey + 0.24, ey + 0.34, CORNER_R + 0.52, CORNER_R + 0.52, segs=10, uv_scale=0.5, angle_start=a_start, angle_span=math.pi * 0.5)

    # 4. Grand Recessed Double-Height Lobby Entrance (X=-2.2..0, Z=-3.8..+3.8, Y=0..4.5)
    b.add_box("mat_limestone", -2.3, 0.0, -3.95, 0.0, 4.5, -3.8)  # Right reveal
    b.add_box("mat_limestone", -2.3, 0.0, 3.8, 0.0, 4.5, 3.95)    # Left reveal
    b.add_quad_oriented("mat_soffit_warm", (0.0, 4.5, 3.8), (-2.2, 4.5, 3.8), (-2.2, 4.5, -3.8), (0.0, 4.5, -3.8))  # Warm lobby ceiling
    b.add_quad_oriented("mat_limestone", (-2.2, 0.02, 3.8), (0.0, 0.02, 3.8), (0.0, 0.02, -3.8), (-2.2, 0.02, -3.8))  # Marble lobby floor
    # Teal entrance carpet runner extending slightly out onto sidewalk
    b.add_box("mat_carpet_runner", -2.1, 0.01, -1.35, 2.35, 0.035, 1.35)
    # Recessed lobby glass storefront + brass revolving/double entrance doors
    b.add_quad_oriented("mat_window_parallax", (-2.15, 0.1, 3.7), (-2.15, 0.1, -3.7), (-2.15, 4.4, -3.7), (-2.15, 4.4, 3.7), uv_rect=(0.0, 0.0, 2.0, 1.0))
    for zd in (-3.7, -1.6, -0.05, 0.05, 1.6, 3.7):
        b.add_box("mat_trim_brass", -2.18, 0.0, zd - 0.05, -2.02, 4.45, zd + 0.05)
    b.add_box("mat_trim_brass", -2.18, 2.65, -3.75, -2.02, 2.80, 3.75)
    # Brass push bars on lobby double doors
    b.add_box("mat_trim_brass", -2.02, 1.05, -1.25, -1.92, 1.13, -0.25)
    b.add_box("mat_trim_brass", -2.02, 1.05, 0.25, -1.92, 1.13, 1.25)
    # Two grand fluted limestone entrance columns flanking the canopy
    for zc in (-3.6, 3.6):
        b.add_cylinder_y("mat_limestone", 0.35, zc, 0.0, 4.35, 0.34, 0.30, segs=12)
        b.add_box("mat_trim_brass", -0.05, 0.0, zc - 0.42, 0.78, 0.28, zc + 0.42)
        b.add_box("mat_trim_brass", -0.05, 4.18, zc - 0.40, 0.76, 4.36, zc + 0.40)

    # Sweeping curved chrome-trimmed Art Deco hotel entrance marquee canopy (+2.6m over sidewalk!)
    b.add_curved_canopy_px("mat_stucco_cream", "mat_trim_chrome", "mat_soffit_warm", 0.0, -4.4, 4.4, 4.25, 4.88, proj=2.55, corner_r=1.05, segs=10)
    # Coral neon speedline wrapping canopy front edge!
    canopy_neon = [
        (0.2, 4.95, 4.25), (1.8, 4.95, 4.25), (2.52, 4.95, 3.45),
        (2.58, 4.95, 0.0), (2.52, 4.95, -3.45), (1.8, 4.95, -4.25), (0.2, 4.95, -4.25)
    ]
    b.add_tube("mat_neon_coral", canopy_neon, radius=0.048, segs=8)

    # 5. Recessed ground-floor showcase windows & upper-floor parallax hotel rooms
    for zc in (-8.4, -5.8, 5.8, 8.4):
        b.add_recessed_window_px(0.0, zc, 1.05, 2.0, 2.8, depth=0.38, frame_mat="mat_trim_brass", mullion_v=1, mullion_h=1, add_eyebrow=True, eyebrow_proj=0.65)
    for fy in floor_ys:
        for zc in upper_bays:
            w = 2.0 if abs(zc) < 4.0 else 1.85
            b.add_recessed_window_px(0.0, zc, fy + 0.35, w, 2.5, depth=0.36, frame_mat="mat_trim_bronze", mullion_v=1, mullion_h=1, add_eyebrow=True, eyebrow_proj=0.62)

    # Continuous horizontal Art Deco eyebrow sun-visors & pastel teal relief spandrel bands across facade
    for ey in (4.85, 8.85, 12.85, 16.85):
        b.add_box("mat_stucco_cream", -0.05, ey, -W_HALF + CORNER_R, 0.60, ey + 0.24, W_HALF - CORNER_R, uv_scale=0.4)
        b.add_box("mat_stucco_teal", -0.02, ey + 0.24, -W_HALF + CORNER_R, 0.42, ey + 0.36, W_HALF - CORNER_R, uv_scale=0.5)

    # 6. Cantilevered Art Deco balconies on 2nd, 3rd & 4th floors flanking the central tower
    for fy in floor_ys:
        b.add_balcony_px(0.0, -10.3, -5.1, fy + 0.22, proj=1.35, rail_h=1.05, slab_mat="mat_stucco_cream", rail_mat="mat_trim_bronze", glass_mat="mat_glass_balcony")
        b.add_balcony_px(0.0, 5.1, 10.3, fy + 0.22, proj=1.35, rail_h=1.05, slab_mat="mat_stucco_cream", rail_mat="mat_trim_bronze", glass_mat="mat_glass_balcony")

    # 7. Fluted vertical Art Deco pilasters framing central tower & rising above parapet
    for zp in (-4.4, -0.35, 0.35, 4.4):
        pw = 0.42 if abs(zp) > 1.0 else 0.26
        top_h = 21.8 if abs(zp) < 1.0 else 19.6
        b.add_box("mat_stucco_cream", -0.05, 4.85, zp - pw, 0.48, top_h, zp + pw, uv_scale=0.4)
        # Fluted vertical ribs + bronze cap
        b.add_box("mat_stucco_teal", 0.46, 5.0, zp - pw * 0.45, 0.56, top_h - 0.3, zp + pw * 0.45, uv_scale=0.5)
        b.add_box("mat_trim_brass", -0.05, top_h, zp - pw - 0.04, 0.54, top_h + 0.22, zp + pw + 0.04)

    # 8. Stepped Art Deco Parapet & Iconic 23.5m Central Ziggurat Crown Tower!
    b.add_box("mat_stucco_cream", -DEPTH, H_MAIN, -W_HALF, 0.22, H_MAIN + 1.15, W_HALF, uv_scale=0.35)
    b.add_box("mat_stucco_coral", -0.05, H_MAIN + 0.35, -W_HALF + 0.8, 0.32, H_MAIN + 0.72, W_HALF - 0.8, uv_scale=0.45)
    # Ziggurat tier 1 (Y=18..20.8, Z=-4.6..+4.6)
    b.add_box("mat_stucco_cream", -7.5, H_MAIN, -4.6, 0.38, 20.8, 4.6, uv_scale=0.35)
    # Ziggurat tier 2 (Y=20.8..22.6, Z=-3.1..+3.1)
    b.add_box("mat_stucco_cream", -6.2, 20.8, -3.1, 0.26, 22.6, 3.1, uv_scale=0.35)
    # Ziggurat tier 3 & Art Deco vertical neon spire fin (Y=22.6..25.0)
    b.add_box("mat_stucco_teal", -4.8, 22.6, -1.6, 0.18, 23.8, 1.6, uv_scale=0.4)
    b.add_box("mat_trim_brass", -3.2, 23.8, -0.32, 0.55, 25.4, 0.32)

    # Signature vertical & stepped horizontal 3D NEON ACCENT TUBES on Hotel Solmara!
    # Vertical twin coral & cyan neon fins up central tower
    b.add_tube("mat_neon_coral", [(0.62, 5.2, -0.62), (0.62, 21.8, -0.62)], radius=0.055, segs=8)
    b.add_tube("mat_neon_coral", [(0.62, 5.2, 0.62), (0.62, 21.8, 0.62)], radius=0.055, segs=8)
    b.add_tube("mat_neon_cyan", [(0.66, 6.0, 0.0), (0.66, 25.1, 0.0)], radius=0.06, segs=8)
    # Stepped horizontal crown neon trim (warm gold + cyan)
    b.add_tube("mat_neon_gold", [(0.42, 19.25, -10.8), (0.42, 19.25, 10.8)], radius=0.052, segs=8)
    b.add_tube("mat_neon_cyan", [(0.45, 20.85, -4.65), (0.45, 20.85, 4.65)], radius=0.055, segs=8)
    b.add_tube("mat_neon_coral", [(0.34, 22.65, -3.15), (0.34, 22.65, 3.15)], radius=0.055, segs=8)

    # 9. Side elevation recessed windows (Z=±12) so oblique boulevard views show full detail!
    for sign_z in (-1, 1):
        z_wall = sign_z * W_HALF
        for fy in floor_ys:
            for xw in (-4.8, -8.8, -12.8):
                # Frame & parallax pane facing +/-Z
                x0, x1 = xw - 0.9, xw + 0.9
                y0, y1 = fy + 0.45, fy + 2.75
                b.add_box("mat_limestone", x0 - 0.12, y0 - 0.12, z_wall - 0.05, x1 + 0.12, y0 + 0.02, z_wall + sign_z * 0.18)
                b.add_box("mat_trim_bronze", x0 - 0.06, y0, z_wall - 0.02, x1 + 0.06, y1, z_wall + sign_z * 0.08)
                zp = z_wall + sign_z * 0.09
                if sign_z > 0:
                    b.add_quad_oriented("mat_window_parallax", (x0, y0, zp), (x1, y0, zp), (x1, y1, zp), (x0, y1, zp), uv_rect=(0.0, 0.0, 1.0, 1.0))
                else:
                    b.add_quad_oriented("mat_window_parallax", (x1, y0, zp), (x0, y0, zp), (x0, y1, zp), (x1, y1, zp), uv_rect=(0.0, 0.0, 1.0, 1.0))

    # Rooftop mechanical penthouse & coastal water tower silhouette
    b.add_box("mat_concrete_dark", -14.2, H_MAIN, -8.5, -9.5, H_MAIN + 2.8, -3.5)
    b.add_box("mat_trim_bronze", -14.0, H_MAIN + 2.8, -8.3, -9.7, H_MAIN + 3.0, -3.7)

    return b.export_glb(GEN_MODELS / "hotel_solmara.glb")


def build_club_brisa() -> dict:
    """
    2-story sultry coastal Art Deco nightclub & lounge (18m wide Z=-9..+9, 14m deep, 10.8m + 12.6m pediment).
    Deep teal stucco, fluted travertine piers, curved chrome marquee, circular portholes, sunburst neon!
    """
    b = GlbBuilder("club_brisa")
    W_HALF = 9.0
    DEPTH = 14.0
    H_MAIN = 10.8

    # Base limestone plinth
    b.add_box("mat_limestone", -DEPTH, -0.35, -W_HALF, -0.02, 0.95, W_HALF, uv_scale=0.45)
    # Rear/side body in rich coastal teal stucco
    b.add_box("mat_stucco_teal", -DEPTH, 0.95, -W_HALF, -0.38, H_MAIN, W_HALF, uv_scale=0.32, faces="nx,py,pz,nz")
    b.add_box("mat_roof_tar", -DEPTH + 0.4, H_MAIN - 0.1, -W_HALF + 0.4, -0.4, H_MAIN + 0.05, W_HALF - 0.4)

    # Perforated front facade openings: recessed VIP entrance alcove + upper strip windows
    openings = [
        (-2.8, 2.8, 0.0, 4.25),   # Recessed entrance alcove
        (-6.8, -4.4, 5.8, 8.6),   # Upper right lounge window
        (-2.6, 2.6, 5.8, 8.6),    # Upper center VIP strip window
        (4.4, 6.8, 5.8, 8.6),     # Upper left lounge window
    ]
    b.add_perforated_wall_px("mat_stucco_teal", 0.0, 0.0, H_MAIN, -W_HALF, W_HALF, openings, uv_scale=0.32)

    # Fluted travertine / limestone vertical Art Deco piers dividing the facade
    for zp in (-8.5, -3.5, 3.5, 8.5):
        b.add_box("mat_limestone", -0.06, 0.0, zp - 0.55, 0.36, H_MAIN + 0.8, zp + 0.55, uv_scale=0.4)
        for rib in (-0.30, 0.0, 0.30):
            b.add_box("mat_stucco_cream", 0.34, 0.95, zp + rib - 0.07, 0.48, H_MAIN + 0.5, zp + rib + 0.07, uv_scale=0.5)

    # Recessed VIP Entrance Alcove (X=-1.8..0, Z=-2.8..+2.8)
    b.add_box("mat_limestone", -1.9, 0.0, -2.95, 0.0, 4.25, -2.8)
    b.add_box("mat_limestone", -1.9, 0.0, 2.8, 0.0, 4.25, 2.95)
    b.add_quad_oriented("mat_soffit_warm", (0.0, 4.25, 2.8), (-1.8, 4.25, 2.8), (-1.8, 4.25, -2.8), (0.0, 4.25, -2.8))
    b.add_quad_oriented("mat_concrete_dark", (-1.8, 0.02, 2.8), (0.0, 0.02, 2.8), (0.0, 0.02, -2.8), (-1.8, 0.02, -2.8))
    # Backlit glowing glass-block side columns flanking the velvet-lit entrance doors!
    b.add_box("mat_glass_block", -1.85, 0.35, -2.75, -1.45, 4.1, -1.45, uv_scale=1.2)
    b.add_box("mat_glass_block", -1.85, 0.35, 1.45, -1.45, 4.1, 2.75, uv_scale=1.2)
    # Recessed double VIP club doors with chrome circular Art Deco handles
    b.add_box("mat_iron_dark", -1.82, 0.0, -1.42, -1.68, 3.2, 1.42)
    b.add_quad_oriented("mat_window_parallax", (-1.65, 3.25, 1.4), (-1.65, 3.25, -1.4), (-1.65, 4.15, -1.4), (-1.65, 4.15, 1.4), uv_rect=(0.0, 0.0, 1.0, 0.5))
    b.add_box("mat_trim_chrome", -1.68, 0.0, -0.04, -1.62, 3.2, 0.04)
    for zh in (-0.28, 0.28):
        b.add_cylinder_y("mat_trim_chrome", -1.58, zh, 1.05, 1.75, 0.032, 0.032, segs=8)
    # Velvet magenta/coral backlit portal glow bar around doors
    b.add_tube("mat_neon_coral", [(-1.56, 0.2, -1.45), (-1.56, 3.28, -1.45), (-1.56, 3.28, 1.45), (-1.56, 0.2, 1.45)], radius=0.04, segs=8)

    # Iconic Sweeping Curved Chrome Art Deco Marquee Canopy (+2.45m over sidewalk!)
    b.add_curved_canopy_px("mat_stucco_cream", "mat_trim_chrome", "mat_soffit_warm", 0.0, -5.0, 5.0, 4.25, 5.15, proj=2.45, corner_r=1.15, segs=12)
    # Double electric cyan & magenta neon tubes tracing the sweeping marquee curve!
    marq_pts = [
        (0.15, 4.42, 4.98), (1.5, 4.42, 4.98), (2.38, 4.42, 4.10),
        (2.48, 4.42, 0.0), (2.38, 4.42, -4.10), (1.5, 4.42, -4.98), (0.15, 4.42, -4.98)
    ]
    b.add_tube("mat_neon_cyan", marq_pts, radius=0.052, segs=8)
    marq_top = [(p[0], 5.12, p[2]) for p in marq_pts]
    b.add_tube("mat_neon_coral", marq_top, radius=0.052, segs=8)

    # Signature Miami Art Deco Circular Porthole Windows on lower flanking walls!
    for zc in (-6.0, 6.0):
        b.add_porthole_px(0.0, zc, 2.65, radius=0.92, ring_mat="mat_trim_chrome", glass_mat="mat_glass_block", segs=24)
        # Flanking chrome streamline speedlines
        for dy in (-0.38, 0.0, 0.38):
            b.add_box("mat_trim_chrome", 0.0, 2.65 + dy - 0.035, zc - 2.0, 0.09, 2.65 + dy + 0.035, zc - 1.08)
            b.add_box("mat_trim_chrome", 0.0, 2.65 + dy - 0.035, zc + 1.08, 0.09, 2.65 + dy + 0.035, zc + 2.0)

    # Upper-floor recessed lounge windows with horizontal chrome Art Deco louvers
    b.add_recessed_window_px(0.0, -5.6, 5.8, 2.4, 2.8, depth=0.36, frame_mat="mat_trim_chrome", mullion_v=1, mullion_h=2, add_eyebrow=True, eyebrow_proj=0.68)
    b.add_recessed_window_px(0.0, 0.0, 5.8, 5.2, 2.8, depth=0.38, frame_mat="mat_trim_chrome", mullion_v=3, mullion_h=1, room_cols=2.0, add_eyebrow=True, eyebrow_proj=0.72)
    b.add_recessed_window_px(0.0, 5.6, 5.8, 2.4, 2.8, depth=0.36, frame_mat="mat_trim_chrome", mullion_v=1, mullion_h=2, add_eyebrow=True, eyebrow_proj=0.68)

    # Stepped Geometric Art Deco Sunburst Relief Pediment at Roofline (Y=10.8..12.8)!
    b.add_box("mat_stucco_cream", -DEPTH, H_MAIN, -W_HALF, 0.25, H_MAIN + 0.85, W_HALF, uv_scale=0.4)
    b.add_box("mat_stucco_teal", -2.5, H_MAIN + 0.85, -5.2, 0.32, H_MAIN + 1.65, 5.2, uv_scale=0.4)
    b.add_box("mat_stucco_cream", -2.0, H_MAIN + 1.65, -2.9, 0.42, H_MAIN + 2.35, 2.9, uv_scale=0.4)
    # Radiating raised sunburst Art Deco fins on central pediment
    for i in range(-4, 5):
        zf = i * 0.58
        fh = 2.15 - abs(i) * 0.16
        b.add_box("mat_trim_chrome", 0.32, H_MAIN + 0.9, zf - 0.06, 0.52, H_MAIN + fh, zf + 0.06)

    # Neon trim along roofline & stepped pediment!
    b.add_tube("mat_neon_cyan", [(0.45, H_MAIN + 0.88, -8.8), (0.45, H_MAIN + 0.88, -5.25), (0.45, H_MAIN + 1.68, -5.25), (0.45, H_MAIN + 1.68, -2.95), (0.45, H_MAIN + 2.38, -2.95), (0.45, H_MAIN + 2.38, 2.95), (0.45, H_MAIN + 1.68, 2.95), (0.45, H_MAIN + 1.68, 5.25), (0.45, H_MAIN + 0.88, 5.25), (0.45, H_MAIN + 0.88, 8.8)], radius=0.055, segs=8)
    b.add_tube("mat_neon_coral", [(0.52, 5.4, -3.5), (0.52, H_MAIN + 1.1, -3.5)], radius=0.05, segs=8)
    b.add_tube("mat_neon_coral", [(0.52, 5.4, 3.5), (0.52, H_MAIN + 1.1, 3.5)], radius=0.05, segs=8)

    return b.export_glb(GEN_MODELS / "club_brisa.glb")


def build_cafe_palma() -> dict:
    """
    3-story Mediterranean-Deco Colonnade Café & Apartments (22m wide Z=-11..+11, 14m deep, 14.2m + 16.4m pergola).
    Real 5-arch walkthrough ground colonnade, striped teal awnings, shuttered French balcony windows, rooftop pergola!
    """
    b = GlbBuilder("cafe_palma")
    W_HALF = 11.0
    DEPTH = 14.0
    H_GROUND = 4.65
    H_MAIN = 14.2
    LOGGIA_DEPTH = 2.5

    # Rear building mass behind the ground colonnade & upper stories
    b.add_box("mat_limestone", -DEPTH, -0.35, -W_HALF, -LOGGIA_DEPTH, 0.85, W_HALF, uv_scale=0.45)
    b.add_box("mat_stucco_cream", -DEPTH, 0.85, -W_HALF, -LOGGIA_DEPTH, H_GROUND, W_HALF, uv_scale=0.32, faces="nx,pz,nz")
    b.add_box("mat_stucco_cream", -DEPTH, H_GROUND, -W_HALF, -0.38, H_MAIN, W_HALF, uv_scale=0.32, faces="nx,py,pz,nz")
    b.add_box("mat_roof_tar", -DEPTH + 0.4, H_MAIN - 0.1, -W_HALF + 0.4, -0.4, H_MAIN + 0.05, W_HALF - 0.4)

    # 1. Ground-floor 5-arch real walkthrough colonnade at X = -0.65 .. 0.0!
    bay_w = 4.2
    arch_centers = [-8.4, -4.2, 0.0, 4.2, 8.4]
    for zc in arch_centers:
        b.add_arched_opening_px(
            x_back=-0.65,
            x_front=0.0,
            z_center=zc,
            y_base=0.0,
            spring_y=2.65,
            arch_radius=1.52,
            top_y=H_GROUND,
            pier_half_w=0.58,
            mat="mat_stucco_cream",
            trim_mat="mat_limestone",
            segs=14,
        )
    # End colonnade closure pillars & side arches
    b.add_box("mat_stucco_cream", -0.65, -0.35, -W_HALF, 0.0, H_GROUND, -10.5, uv_scale=0.35)
    b.add_box("mat_stucco_cream", -0.65, -0.35, 10.5, 0.0, H_GROUND, W_HALF, uv_scale=0.35)
    # Colonnade vaulted ceiling + tiled walkway floor + recessed warm glowing café storefront at X=-LOGGIA_DEPTH!
    b.add_quad_oriented("mat_stucco_cream", (0.0, H_GROUND - 0.18, W_HALF), (-LOGGIA_DEPTH, H_GROUND - 0.18, W_HALF), (-LOGGIA_DEPTH, H_GROUND - 0.18, -W_HALF), (0.0, H_GROUND - 0.18, -W_HALF))
    b.add_quad_oriented("mat_limestone", (-LOGGIA_DEPTH, 0.01, W_HALF), (0.0, 0.01, W_HALF), (0.0, 0.01, -W_HALF), (-LOGGIA_DEPTH, 0.01, -W_HALF))
    # Recessed café back wall at X = -LOGGIA_DEPTH with huge glowing warm café windows & French doors!
    cafe_openings = [(zc - 1.55, zc + 1.55, 0.65 if zc != 0.0 else 0.0, 3.85) for zc in arch_centers]
    b.add_perforated_wall_px("mat_stucco_terracotta", -LOGGIA_DEPTH, 0.0, H_GROUND, -W_HALF, W_HALF, cafe_openings, uv_scale=0.35)
    for zc in arch_centers:
        y0 = 0.0 if zc == 0.0 else 0.65
        b.add_recessed_window_px(-LOGGIA_DEPTH, zc, y0, 3.1, 3.85 - y0, depth=0.28, frame_mat="mat_trim_bronze", reveal_mat="mat_stucco_terracotta", mullion_v=2, mullion_h=1, room_cols=1.0)
        # Warm glowing arcade pendant sconce strip inside each arch ceiling!
        b.add_box("mat_soffit_warm", -1.75, H_GROUND - 0.24, zc - 0.45, -1.25, H_GROUND - 0.18, zc + 0.45)

    # 2. Sloped Striped Coastal Teal Fabric Awnings over every ground arch!
    for zc in arch_centers:
        az0, az1 = zc - 1.72, zc + 1.72
        # Main sloped fabric canvas (X=0.02, Y=3.75 -> X=1.85, Y=2.72)
        b.add_quad_oriented("mat_awning_stripe_teal", (1.85, 2.72, az1), (1.85, 2.72, az0), (0.02, 3.75, az0), (0.02, 3.75, az1), uv_rect=(0.0, 0.0, 1.8, 1.0))
        # Front vertical scalloped valance flap (Y=2.40..2.72)
        b.add_quad_oriented("mat_awning_stripe_teal", (1.85, 2.40, az1), (1.85, 2.40, az0), (1.85, 2.72, az0), (1.85, 2.72, az1), uv_rect=(0.0, 0.0, 1.8, 0.22))
        # Side triangular fabric gussets
        b.add_tri("mat_awning_stripe_teal", (0.02, 2.72, az1), (1.85, 2.72, az1), (0.02, 3.75, az1))
        b.add_tri("mat_awning_stripe_teal", (0.02, 2.72, az0), (0.02, 3.75, az0), (1.85, 2.72, az0))
        # Wrought-iron support arms
        for sz in (az0 + 0.06, az1 - 0.06):
            b.add_tube("mat_iron_dark", [(0.0, 2.55, sz), (1.82, 2.70, sz)], radius=0.022, segs=6)

    # 3. Upper Stories (2nd & 3rd floor, Y=4.65..14.2) — Warm cream stucco + terracotta accent belt
    b.add_box("mat_stucco_terracotta", -0.05, H_GROUND - 0.15, -W_HALF - 0.06, 0.35, H_GROUND + 0.28, W_HALF + 0.06, uv_scale=0.45)
    b.add_box("mat_stucco_terracotta", -0.05, 9.15, -W_HALF - 0.06, 0.28, 9.48, W_HALF + 0.06, uv_scale=0.45)

    upper_openings: list[tuple[float, float, float, float]] = []
    for fy in (5.25, 9.65):
        for zc in arch_centers:
            upper_openings.append((zc - 1.05, zc + 1.05, fy, fy + 2.95))
    b.add_perforated_wall_px("mat_stucco_cream", 0.0, H_GROUND, H_MAIN, -W_HALF, W_HALF, upper_openings, uv_scale=0.32)

    for fy in (5.25, 9.65):
        for zc in arch_centers:
            b.add_recessed_window_px(0.0, zc, fy, 2.1, 2.95, depth=0.36, frame_mat="mat_trim_bronze", mullion_v=1, mullion_h=2, add_eyebrow=True, eyebrow_proj=0.48)
            # Coastal teal louvered wooden shutters flanking every French balcony window!
            for sgn in (-1, 1):
                sz0 = zc + sgn * 1.10
                sz1 = zc + sgn * 1.78
                b.add_box("mat_stucco_teal", 0.0, fy + 0.04, min(sz0, sz1), 0.09, fy + 2.92, max(sz0, sz1), uv_scale=0.8)
            # Individual projecting wrought-iron balcony per window bay (continuous look with rhythm!)
            b.add_balcony_px(0.0, zc - 1.55, zc + 1.55, fy - 0.05, proj=1.05, rail_h=0.98, slab_mat="mat_limestone", rail_mat="mat_iron_dark", glass_mat=None)

    # 4. Sculpted Projecting Eaves Cornice + Corbel Brackets
    b.add_box("mat_stucco_terracotta", -0.2, H_MAIN - 0.35, -W_HALF - 0.2, 0.78, H_MAIN + 0.22, W_HALF + 0.2, uv_scale=0.4)
    b.add_box("mat_stucco_cream", -DEPTH, H_MAIN + 0.22, -W_HALF, 0.45, H_MAIN + 0.95, W_HALF, uv_scale=0.35)
    for k in range(-10, 11, 2):
        b.add_box("mat_limestone", 0.0, H_MAIN - 0.72, k - 0.12, 0.56, H_MAIN - 0.35, k + 0.12)

    # 5. Rooftop Timber Pergola (`mat_wood_teak`) + Warm Amber/Mint Neon Accent Trim!
    for zp in (-8.5, -4.25, 0.0, 4.25, 8.5):
        b.add_box("mat_wood_teak", -1.4, H_MAIN, zp - 0.11, -1.18, H_MAIN + 2.45, zp + 0.11)
        b.add_box("mat_wood_teak", -4.8, H_MAIN, zp - 0.11, -4.58, H_MAIN + 2.45, zp + 0.11)
    # Main longitudinal beams
    b.add_box("mat_wood_teak", -1.45, H_MAIN + 2.35, -9.2, -1.15, H_MAIN + 2.58, 9.2)
    b.add_box("mat_wood_teak", -4.85, H_MAIN + 2.35, -9.2, -4.55, H_MAIN + 2.58, 9.2)
    # Slatted cross rafters casting crisp rooftop sun-bars
    for k in range(-18, 19):
        zr = k * 0.50
        b.add_box("mat_wood_teak", -5.2, H_MAIN + 2.55, zr - 0.045, -0.75, H_MAIN + 2.70, zr + 0.045)

    # Subtle warm amber & mint horizontal Art Deco neon strips
    b.add_tube("mat_neon_gold", [(0.42, H_GROUND + 0.12, -10.6), (0.42, H_GROUND + 0.12, 10.6)], radius=0.045, segs=8)
    b.add_tube("mat_neon_mint", [(0.82, H_MAIN + 0.08, -10.8), (0.82, H_MAIN + 0.08, 10.8)], radius=0.045, segs=8)

    return b.export_glb(GEN_MODELS / "cafe_palma.glb")


def build_casa_coral() -> dict:
    """
    4-story Pastel Coral-Peach & Ivory Art Deco boutique apartment block + ground-floor
    corner bodega 'BAHIA 24H' + 19.2m projecting backlit glass-block stairwell tower!
    Width: 20m (Z=-10..+10), Depth: 15m (X=-15..0), Height: 16.8m + 19.2m stairwell tower.
    """
    b = GlbBuilder("casa_coral")
    W_HALF = 10.0
    DEPTH = 15.0
    H_MAIN = 16.8

    # Base limestone plinth & rear mass
    b.add_box("mat_limestone", -DEPTH, -0.35, -W_HALF, -0.02, 0.95, W_HALF, uv_scale=0.45)
    b.add_box("mat_stucco_coral", -DEPTH, 0.95, -W_HALF, -0.38, H_MAIN, W_HALF, uv_scale=0.32, faces="nx,py,pz,nz")
    b.add_box("mat_roof_tar", -DEPTH + 0.4, H_MAIN - 0.1, -W_HALF + 0.4, -0.4, H_MAIN + 0.05, W_HALF - 0.4)

    # Front facade openings: Ground-floor BAHIA 24H wide storefront windows + upper residential windows
    openings = [
        (-9.0, -5.0, 0.85, 3.85),   # Bodega display window 1
        (-4.4, -2.2, 0.0, 3.85),    # Bodega entrance doorway
        (-1.6, 2.4, 0.85, 3.85),    # Bodega display window 2
        (5.4, 7.6, 0.0, 3.75),      # Residential lobby entrance under stairwell tower
    ]
    floor_ys = [5.1, 8.8, 12.5]
    win_zs = [-7.6, -3.6, 0.4]
    for fy in floor_ys:
        for zc in win_zs:
            openings.append((zc - 1.1, zc + 1.1, fy + 0.3, fy + 2.55))

    b.add_perforated_wall_px("mat_stucco_coral", 0.0, 0.0, H_MAIN, -W_HALF, W_HALF, openings, uv_scale=0.32)

    # Ground-floor Bodega 'BAHIA 24H' storefront windows + tiled teal bulkhead + striped coral awning!
    b.add_box("mat_stucco_teal", -0.05, 0.0, -9.4, 0.06, 0.85, 2.8, uv_scale=0.5)
    b.add_recessed_window_px(0.0, -7.0, 0.85, 4.0, 3.0, depth=0.36, frame_mat="mat_trim_brass", reveal_mat="mat_stucco_cream", mullion_v=2, mullion_h=1, room_cols=2.0)
    b.add_recessed_window_px(0.0, -3.3, 0.0, 2.2, 3.85, depth=0.45, frame_mat="mat_trim_brass", reveal_mat="mat_stucco_cream", mullion_v=1, mullion_h=1, room_cols=1.0)
    b.add_recessed_window_px(0.0, 0.4, 0.85, 4.0, 3.0, depth=0.36, frame_mat="mat_trim_brass", reveal_mat="mat_stucco_cream", mullion_v=2, mullion_h=1, room_cols=2.0)
    # Bodega striped coral & cream sloped awning (Z=-9.2..+2.6)
    b.add_quad_oriented("mat_awning_stripe_coral", (1.95, 2.95, 2.65), (1.95, 2.95, -9.25), (0.02, 4.10, -9.25), (0.02, 4.10, 2.65), uv_rect=(0.0, 0.0, 4.5, 1.0))
    b.add_quad_oriented("mat_awning_stripe_coral", (1.95, 2.60, 2.65), (1.95, 2.60, -9.25), (1.95, 2.95, -9.25), (1.95, 2.95, 2.65), uv_rect=(0.0, 0.0, 4.5, 0.22))
    b.add_tri("mat_awning_stripe_coral", (0.02, 2.95, 2.65), (1.95, 2.95, 2.65), (0.02, 4.10, 2.65))
    b.add_tri("mat_awning_stripe_coral", (0.02, 2.95, -9.25), (0.02, 4.10, -9.25), (1.95, 2.95, -9.25))
    # Bodega turquoise & coral neon trim border!
    b.add_tube("mat_neon_cyan", [(0.25, 4.35, -9.2), (0.25, 4.35, 2.65)], radius=0.05, segs=8)
    b.add_tube("mat_neon_coral", [(0.25, 4.62, -9.2), (0.25, 4.62, 2.65)], radius=0.045, segs=8)

    # Upper residential recessed windows + continuous ivory Art Deco eyebrow ledges + balconies
    for fy in floor_ys:
        b.add_box("mat_stucco_cream", -0.05, fy - 0.12, -W_HALF - 0.1, 0.56, fy + 0.14, 4.2, uv_scale=0.4)
        for zc in win_zs:
            b.add_recessed_window_px(0.0, zc, fy + 0.3, 2.2, 2.25, depth=0.35, frame_mat="mat_trim_bronze", reveal_mat="mat_stucco_cream", mullion_v=1, mullion_h=1, add_eyebrow=True, eyebrow_proj=0.58)
        b.add_balcony_px(0.0, -5.0, -2.1, fy + 0.12, proj=1.25, rail_h=1.0, slab_mat="mat_stucco_cream", rail_mat="mat_trim_bronze", glass_mat="mat_glass_balcony")
        # Iconic Art Deco porthole near north bay
        b.add_porthole_px(0.0, 9.0, fy + 1.45, radius=0.58, ring_mat="mat_stucco_cream", glass_mat="mat_glass_block", segs=18)

    # Signature 19.2m Tall Projecting Backlit Glass-Block Stairwell Tower (Z=4.4..8.4)!
    b.add_box("mat_stucco_cream", -0.2, 0.0, 4.3, 0.68, 19.2, 5.15, uv_scale=0.38)
    b.add_box("mat_stucco_cream", -0.2, 0.0, 7.65, 0.68, 19.2, 8.5, uv_scale=0.38)
    b.add_box("mat_stucco_cream", -0.2, 18.4, 4.1, 0.85, 19.4, 8.7, uv_scale=0.38)
    # Recessed lobby entrance at base of tower
    b.add_recessed_window_px(0.0, 6.4, 0.0, 2.2, 3.75, depth=0.45, frame_mat="mat_trim_chrome", reveal_mat="mat_stucco_cream", mullion_v=1, mullion_h=1)
    b.add_curved_canopy_px("mat_stucco_cream", "mat_trim_chrome", "mat_soffit_warm", 0.0, 4.4, 8.4, 3.85, 4.35, proj=1.65, corner_r=0.75, segs=8)
    # Glowing frosted glass-block vertical ribbon (Y=4.4..18.4)!
    b.add_box("mat_glass_block", -0.1, 4.4, 5.15, 0.56, 18.4, 7.65, uv_scale=1.5)
    # Horizontal chrome glass-block divider mullions every 1.4m
    for yy in range(5, 19):
        b.add_box("mat_trim_chrome", 0.52, yy + 0.0, 5.12, 0.62, yy + 0.06, 7.68)
    # Vertical glowing mint & coral neon accent fins flanking stairwell tower!
    b.add_tube("mat_neon_mint", [(0.74, 4.5, 4.72), (0.74, 19.2, 4.72)], radius=0.052, segs=8)
    b.add_tube("mat_neon_mint", [(0.74, 4.5, 8.08), (0.74, 19.2, 8.08)], radius=0.052, segs=8)

    # Scalloped & Stepped Art Deco Parapet Roofline
    b.add_box("mat_stucco_cream", -DEPTH, H_MAIN, -W_HALF, 0.30, H_MAIN + 0.78, W_HALF, uv_scale=0.38)
    for zs in (-7.5, -3.5, 0.5):
        b.add_box("mat_stucco_coral", -0.3, H_MAIN + 0.78, zs - 1.4, 0.32, H_MAIN + 1.45, zs + 1.4, uv_scale=0.4)
        b.add_box("mat_stucco_cream", -0.3, H_MAIN + 1.45, zs - 0.8, 0.35, H_MAIN + 1.85, zs + 0.8, uv_scale=0.4)
    b.add_tube("mat_neon_gold", [(0.36, H_MAIN + 0.76, -9.8), (0.36, H_MAIN + 0.76, 4.2)], radius=0.048, segs=8)

    return b.export_glb(GEN_MODELS / "casa_coral.glb")


# ============================================================================
# 4. COASTAL SKYLINE BACKGROUND TOWERS
# ============================================================================

def build_skyline_tower_a() -> dict:
    """38m tall stepped wedding-cake Art Deco coastal high-rise for dramatic skyline depth."""
    b = GlbBuilder("skyline_tower_a")
    tiers = [
        (9.0, 8.0, 0.0, 18.0, "mat_stucco_cream"),
        (7.0, 6.4, 18.0, 29.0, "mat_stucco_cream"),
        (4.6, 4.2, 29.0, 36.5, "mat_stucco_teal"),
        (2.4, 2.2, 36.5, 40.5, "mat_stucco_cream"),
    ]
    for hx, hz, y0, y1, mat in tiers:
        b.add_box(mat, -hx, y0, -hz, hx, y1, hz, uv_scale=0.22)
        b.add_box("mat_limestone", -hx - 0.35, y1 - 0.35, -hz - 0.35, hx + 0.35, y1 + 0.15, hz + 0.35, uv_scale=0.3)
        # Fluted corner pilasters
        for sx in (-1, 1):
            for sz in (-1, 1):
                b.add_box("mat_stucco_cream", sx * hx - 0.55, y0, sz * hz - 0.55, sx * hx + 0.55, y1 + 0.6, sz * hz + 0.55, uv_scale=0.3)
        # Illuminated parallax window strips on all 4 facades
        rows = max(1, int((y1 - y0 - 2.0) / 3.4))
        for r in range(rows):
            wy = y0 + 1.4 + r * 3.4
            if wy + 2.1 > y1 - 0.5:
                continue
            cols = max(2, int((hz * 2.0 - 2.0) / 2.6))
            # +X and -X facades
            b.add_quad_oriented("mat_window_parallax", (hx + 0.05, wy, hz - 1.1), (hx + 0.05, wy, -hz + 1.1), (hx + 0.05, wy + 2.0, -hz + 1.1), (hx + 0.05, wy + 2.0, hz - 1.1), uv_rect=(0.0, 0.0, float(cols), 1.0))
            b.add_quad_oriented("mat_window_parallax", (-hx - 0.05, wy, -hz + 1.1), (-hx - 0.05, wy, hz - 1.1), (-hx - 0.05, wy + 2.0, hz - 1.1), (-hx - 0.05, wy + 2.0, -hz + 1.1), uv_rect=(0.0, 0.0, float(cols), 1.0))
            # +Z and -Z facades
            b.add_quad_oriented("mat_window_parallax", (-hx + 1.1, wy, hz + 0.05), (hx - 1.1, wy, hz + 0.05), (hx - 1.1, wy + 2.0, hz + 0.05), (-hx + 1.1, wy + 2.0, hz + 0.05), uv_rect=(0.0, 0.0, float(cols), 1.0))
            b.add_quad_oriented("mat_window_parallax", (hx - 1.1, wy, -hz - 0.05), (-hx + 1.1, wy, -hz - 0.05), (-hx + 1.1, wy + 2.0, -hz - 0.05), (hx - 1.1, wy + 2.0, -hz - 0.05), uv_rect=(0.0, 0.0, float(cols), 1.0))

    # Glowing crown accent bands & spire
    for yy, r_x, r_z, nmat in [(29.2, 7.3, 6.7, "mat_neon_gold"), (36.6, 4.9, 4.5, "mat_neon_cyan"), (40.5, 2.6, 2.4, "mat_neon_coral")]:
        pts = [(r_x, yy, -r_z), (r_x, yy, r_z), (-r_x, yy, r_z), (-r_x, yy, -r_z), (r_x, yy, -r_z)]
        b.add_tube(nmat, pts, radius=0.14, segs=6)
    b.add_cylinder_y("mat_trim_chrome", 0.0, 0.0, 40.5, 47.0, 0.28, 0.05, segs=8)
    b.add_sphere("mat_neon_coral", (0.0, 47.1, 0.0), 0.30, 0.30, 0.30, stacks=6, slices=8)
    return b.export_glb(GEN_MODELS / "skyline_tower_a.glb")


def build_skyline_tower_b() -> dict:
    """30m tall coastal modernist terraced condo tower with wrap-around white balconies."""
    b = GlbBuilder("skyline_tower_b")
    hx, hz, H = 7.5, 11.0, 30.0
    b.add_box("mat_stucco_coral", -hx, 0.0, -hz, hx, H, hz, uv_scale=0.24)
    # Recessed glazed bands & wrap-around white slab balconies every 3.4m
    for fl in range(1, 9):
        y = fl * 3.4
        b.add_box("mat_stucco_cream", -hx - 1.05, y - 0.25, -hz - 1.05, hx + 1.05, y + 0.15, hz + 1.05, uv_scale=0.35)
        b.add_quad_oriented("mat_window_parallax", (hx + 0.05, y + 0.2, hz - 0.8), (hx + 0.05, y + 0.2, -hz + 0.8), (hx + 0.05, y + 2.7, -hz + 0.8), (hx + 0.05, y + 2.7, hz - 0.8), uv_rect=(0.0, 0.0, 6.0, 1.0))
        b.add_quad_oriented("mat_window_parallax", (-hx - 0.05, y + 0.2, -hz + 0.8), (-hx - 0.05, y + 0.2, hz - 0.8), (-hx - 0.05, y + 2.7, hz - 0.8), (-hx - 0.05, y + 2.7, -hz + 0.8), uv_rect=(0.0, 0.0, 6.0, 1.0))
        b.add_quad_oriented("mat_window_parallax", (-hx + 0.8, y + 0.2, hz + 0.05), (hx - 0.8, y + 0.2, hz + 0.05), (hx - 0.8, y + 2.7, hz + 0.05), (-hx + 0.8, y + 2.7, hz + 0.05), uv_rect=(0.0, 0.0, 4.0, 1.0))
        b.add_quad_oriented("mat_window_parallax", (hx - 0.8, y + 0.2, -hz - 0.05), (-hx + 0.8, y + 0.2, -hz - 0.05), (-hx + 0.8, y + 2.7, -hz - 0.05), (hx - 0.8, y + 2.7, -hz - 0.05), uv_rect=(0.0, 0.0, 4.0, 1.0))
    # Rooftop penthouse pavilion + warm neon crown
    b.add_box("mat_stucco_cream", -5.2, H, -6.5, 5.2, H + 3.6, 6.5, uv_scale=0.3)
    b.add_tube("mat_neon_coral", [(hx + 1.08, H + 0.25, -hz - 1.08), (hx + 1.08, H + 0.25, hz + 1.08), (-hx - 1.08, H + 0.25, hz + 1.08), (-hx - 1.08, H + 0.25, -hz - 1.08), (hx + 1.08, H + 0.25, -hz - 1.08)], radius=0.14, segs=6)
    return b.export_glb(GEN_MODELS / "skyline_tower_b.glb")


# ============================================================================
# 5. SEAWALL, BEACH STAIRS, BUS SHELTER, BEACH LOUNGERS, NEON SIGNS & DRAINS
# ============================================================================

def build_seawall_segment() -> dict:
    """8m coastal limestone seawall (Y=-1.2..0.28) + decorative Art Deco concrete balustrade (Y=0.28..1.12)."""
    b = GlbBuilder("seawall_segment")
    L_HALF = 4.0
    # Heavy limestone retaining wall extending well below sand level so no seams ever show
    b.add_box("mat_limestone", -0.45, -1.25, -L_HALF, 0.45, 0.22, L_HALF, uv_scale=0.55)
    # Beveled projecting stone coping slab
    b.add_box("mat_stucco_cream", -0.54, 0.22, -L_HALF, 0.54, 0.34, L_HALF, uv_scale=0.6)

    # Stepped carved coastal limestone end pedestals at Z=-4.0 and Z=+4.0 (no plastic teal blocks!)
    for zp in (-L_HALF + 0.26, L_HALF - 0.26):
        b.add_box("mat_limestone", -0.34, 0.34, zp - 0.28, 0.34, 1.14, zp + 0.28, uv_scale=0.65)
        b.add_box("mat_stucco_cream", -0.39, 1.14, zp - 0.33, 0.39, 1.24, zp + 0.33, uv_scale=0.65)
        b.add_box("mat_limestone", -0.31, 1.24, zp - 0.25, 0.31, 1.32, zp + 0.25, uv_scale=0.75)
        b.add_box("mat_trim_bronze", -0.22, 1.32, zp - 0.16, 0.22, 1.35, zp + 0.16, uv_scale=0.9)

    # Molded sculpted cream travertine top & bottom balustrade rails
    b.add_box("mat_limestone", -0.18, 0.34, -L_HALF + 0.52, 0.18, 0.46, L_HALF - 0.52, uv_scale=0.6)
    b.add_box("mat_stucco_cream", -0.23, 0.99, -L_HALF + 0.52, 0.23, 1.12, L_HALF - 0.52, uv_scale=0.6)
    b.add_box("mat_limestone", -0.17, 1.12, -L_HALF + 0.52, 0.17, 1.16, L_HALF - 0.52, uv_scale=0.7)

    # Closely spaced sculpted Art Deco balusters (fluted tapered columns)
    n_bal = 16
    for i in range(n_bal):
        zb = -3.28 + (6.56 * i) / (n_bal - 1)
        b.add_box("mat_stucco_cream", -0.09, 0.46, zb - 0.09, 0.09, 0.56, zb + 0.09)
        b.add_cylinder_y("mat_stucco_cream", 0.0, zb, 0.56, 0.90, 0.068, 0.055, segs=8)
        b.add_box("mat_stucco_cream", -0.09, 0.90, zb - 0.09, 0.09, 1.00, zb + 0.09)

    return b.export_glb(GEN_MODELS / "seawall_segment.glb")


def build_seawall_stairs() -> dict:
    """6m wide stone beach access steps descending cleanly from promenade (X=0, Y=0.16) to beach sand (X=+2.8, Y=-0.65)."""
    b = GlbBuilder("seawall_stairs")
    W_HALF = 3.0
    n_steps = 6
    step_d = 0.44
    step_h = 0.135
    for i in range(n_steps):
        x0 = -0.35 + i * step_d
        x1 = x0 + step_d + 0.05
        y_top = 0.16 - i * step_h
        b.add_box("mat_limestone", x0, -1.25, -W_HALF + 0.55, x1, y_top, W_HALF - 0.55, uv_scale=0.6)
        # Subtle contrasting cream step nosing lip
        b.add_box("mat_stucco_cream", x1 - 0.09, y_top - 0.04, -W_HALF + 0.55, x1 + 0.02, y_top + 0.005, W_HALF - 0.55, uv_scale=0.8)

    # Stepped Art Deco limestone cheek walls flanking both sides of the staircase
    for sign_z in (-1, 1):
        z0 = sign_z * (W_HALF - 0.55)
        z1 = sign_z * W_HALF
        za, zb = min(z0, z1), max(z0, z1)
        b.add_box("mat_limestone", -0.45, -1.25, za, 0.85, 1.16, zb, uv_scale=0.55)
        b.add_box("mat_stucco_cream", -0.50, 1.16, za - 0.04, 0.90, 1.26, zb + 0.04, uv_scale=0.6)
        b.add_box("mat_limestone", 0.85, -1.25, za, 1.95, 0.78, zb, uv_scale=0.55)
        b.add_box("mat_stucco_cream", 0.85, 0.78, za - 0.04, 2.00, 0.88, zb + 0.04, uv_scale=0.6)
        b.add_box("mat_limestone", 1.95, -1.25, za, 2.75, 0.36, zb, uv_scale=0.55)
        b.add_box("mat_trim_bronze", 2.15, 0.36, 0.5 * (za + zb) - 0.14, 2.55, 0.44, 0.5 * (za + zb) + 0.14)

    # Central brushed bronze handrail
    b.add_tube("mat_trim_bronze", [(0.05, 1.05, 0.0), (2.25, 0.38, 0.0)], radius=0.032, segs=8)
    b.add_cylinder_y("mat_trim_bronze", 0.10, 0.0, 0.12, 1.05, 0.028, 0.028, segs=8)
    b.add_cylinder_y("mat_trim_bronze", 2.20, 0.0, -0.52, 0.38, 0.028, 0.028, segs=8)

    return b.export_glb(GEN_MODELS / "seawall_stairs.glb")


def build_bus_shelter_solmara() -> dict:
    """
    Sculpted Art Deco coastal transit shelter facing -X (toward Avenida del Sol traffic!).
    Width: 5.0m along Z, Depth: 2.0m along X, Height: 2.88m.
    Features curved bronze/teal roof, glowing soffit LED strip, tempered glass back wall,
    slatted teak bench, and double-sided illuminated SOLMARA TRANSIT lightbox!
    """
    b = GlbBuilder("bus_shelter_solmara")
    # Structural bronze vertical posts
    for zp in (-2.35, -0.75, 0.85, 2.35):
        b.add_cylinder_y("mat_trim_bronze", 0.78, zp, 0.0, 2.65, 0.065, 0.065, segs=10)
        b.add_cylinder_y("mat_trim_brass", 0.78, zp, 0.0, 0.18, 0.10, 0.08, segs=10)
    # Front slender support pillars at the lightbox end
    b.add_cylinder_y("mat_trim_bronze", -0.68, 2.35, 0.0, 2.65, 0.065, 0.065, segs=10)
    b.add_cylinder_y("mat_trim_bronze", -0.68, -2.35, 0.0, 2.65, 0.055, 0.055, segs=10)

    # Gently arched cantilevered Art Deco roof canopy (X=-0.95..+1.05, Z=-2.6..+2.6)
    segs = 10
    for i in range(segs):
        t0, t1 = i / segs, (i + 1) / segs
        x0 = -0.95 + 2.00 * t0
        x1 = -0.95 + 2.00 * t1
        y0 = 2.60 + 0.26 * math.sin(t0 * math.pi)
        y1 = 2.60 + 0.26 * math.sin(t1 * math.pi)
        th = 0.12
        # Top roof surface (+Y) & underside (-Y)
        b.add_quad_oriented("mat_stucco_teal", (x0, y0 + th, 2.6), (x1, y1 + th, 2.6), (x1, y1 + th, -2.6), (x0, y0 + th, -2.6))
        b.add_quad_oriented("mat_stucco_cream", (x1, y1, 2.6), (x0, y0, 2.6), (x0, y0, -2.6), (x1, y1, -2.6))
        # Side fascia bands
        b.add_quad_oriented("mat_trim_bronze", (x0, y0, 2.6), (x1, y1, 2.6), (x1, y1 + th, 2.6), (x0, y0 + th, 2.6))
        b.add_quad_oriented("mat_trim_bronze", (x1, y1, -2.6), (x0, y0, -2.6), (x0, y0 + th, -2.6), (x1, y1 + th, -2.6))
    # Front & rear bronze fascia lips
    b.add_box("mat_trim_bronze", -1.00, 2.58, -2.62, -0.92, 2.74, 2.62)
    b.add_box("mat_trim_bronze", 1.02, 2.58, -2.62, 1.10, 2.74, 2.62)
    # Glowing cyan Art Deco edge neon & warm ceiling soffit light strip!
    b.add_tube("mat_neon_cyan", [(-1.02, 2.66, -2.56), (-1.02, 2.66, 2.56)], radius=0.032, segs=8)
    b.add_box("mat_soffit_warm", -0.15, 2.79, -2.1, 0.22, 2.83, 2.1)

    # Tempered glass back windbreak panels + bronze base kickplate
    b.add_box("mat_trim_bronze", 0.72, 0.0, -2.35, 0.84, 0.24, 2.35)
    b.add_quad_oriented("mat_glass_balcony", (0.78, 0.24, -2.30), (0.78, 0.24, 2.30), (0.78, 2.55, 2.30), (0.78, 2.55, -2.30), uv_rect=(0.0, 0.0, 1.0, 1.0))

    # Slatted teak wooden waiting bench inside shelter
    for zb in (-1.75, -0.15, 1.25):
        b.add_box("mat_trim_bronze", 0.16, 0.0, zb - 0.04, 0.64, 0.44, zb + 0.04)
    for k in range(5):
        sx = 0.14 + k * 0.115
        b.add_box("mat_wood_teak", sx, 0.44, -1.95, sx + 0.085, 0.49, 1.45)
    for k in range(3):
        sy = 0.62 + k * 0.12
        b.add_box("mat_wood_teak", 0.62, sy, -1.95, 0.67, sy + 0.085, 1.45)

    # Illuminated Double-Sided SOLMARA TRANSIT Lightbox Kiosk at Z = +2.35!
    # Housing box from X = -0.65..+0.72, Y = 0.22..2.52, Z = 2.24..2.46
    b.add_box("mat_trim_bronze", -0.68, 0.16, 2.24, 0.74, 2.54, 2.46)
    # Crisp 0..1 UV backlit poster faces on BOTH +Z (facing south pedestrians) and -Z (facing waiting riders)!
    b.add_quad_oriented("mat_poster_transit", (-0.56, 0.30, 2.47), (0.62, 0.30, 2.47), (0.62, 2.40, 2.47), (-0.56, 2.40, 2.47), uv_rect=(0.0, 0.0, 1.0, 1.0))
    b.add_quad_oriented("mat_poster_transit", (0.62, 0.30, 2.23), (-0.56, 0.30, 2.23), (-0.56, 2.40, 2.23), (0.62, 2.40, 2.23), uv_rect=(0.0, 0.0, 1.0, 1.0))

    return b.export_glb(GEN_MODELS / "bus_shelter_solmara.glb")


def build_beach_lounger_set() -> dict:
    """Twin slatted teak reclining beach loungers with cream towels + side table + tilted 10-panel coastal beach umbrella!"""
    b = GlbBuilder("beach_lounger_set")

    # Build 2 twin slatted teak beach loungers at Z = -0.82 and Z = +0.82 (facing +X toward the ocean!)
    for zc in (-0.82, 0.82):
        # 4 turned teak legs
        for lx in (-0.85, 0.72):
            for lz in (zc - 0.30, zc + 0.30):
                b.add_box("mat_wood_teak", lx - 0.035, 0.0, lz - 0.035, lx + 0.035, 0.30, lz + 0.035)
        # Side rails
        for lz in (zc - 0.31, zc + 0.31):
            b.add_box("mat_wood_teak", -0.95, 0.26, lz - 0.03, 0.88, 0.33, lz + 0.03)
        # Horizontal lower teak bed slats (X=-0.22..+0.88)
        for s in range(11):
            sx = -0.18 + s * 0.10
            b.add_box("mat_wood_teak", sx, 0.32, zc - 0.28, sx + 0.072, 0.35, zc + 0.28)
        # Reclined angled backrest (from X=-0.22, Y=0.34 back to X=-0.92, Y=0.76)
        for s in range(7):
            u = s / 6.0
            bx = -0.24 - 0.68 * u
            by = 0.36 + 0.42 * u
            b.add_box("mat_wood_teak", bx - 0.04, by - 0.02, zc - 0.28, bx + 0.04, by + 0.03, zc + 0.28)
        # Plush cream cushion & folded beach towel
        b.add_box("mat_fabric_towel", -0.22, 0.35, zc - 0.26, 0.84, 0.43, zc + 0.26)
        # Inclined cushion backrest
        b.add_quad_oriented("mat_fabric_towel", (-0.22, 0.42, zc + 0.26), (-0.22, 0.42, zc - 0.26), (-0.88, 0.82, zc - 0.26), (-0.88, 0.82, zc + 0.26))
        # Rolled headrest pillow
        b.add_box("mat_fabric_towel", -0.84, 0.72, zc - 0.22, -0.68, 0.84, zc + 0.22)

    # Small slatted teak beach side table between the loungers
    b.add_box("mat_wood_teak", -0.24, 0.40, -0.22, 0.24, 0.45, 0.22)
    for lx in (-0.18, 0.18):
        for lz in (-0.16, 0.16):
            b.add_box("mat_wood_teak", lx - 0.025, 0.0, lz - 0.025, lx + 0.025, 0.40, lz + 0.025)

    # Tall tilted 10-panel scalloped coastal striped beach umbrella!
    base = (-0.15, 0.0, 0.0)
    top = (-0.42, 2.38, 0.08)
    b.add_tube("mat_wood_teak", [base, top], radius=0.028, segs=8)
    b.add_sphere("mat_trim_brass", (top[0] - 0.01, top[1] + 0.08, top[2]), 0.055, 0.075, 0.055, stacks=6, slices=8)

    # 10-sided scalloped canopy dome (radius 1.48m)
    segs = 10
    r_mid = 0.78
    r_out = 1.48
    apex = (top[0], top[1] + 0.02, top[2])
    bu = b.bucket("mat_fabric_umbrella")
    for i in range(segs):
        a0 = (i / segs) * math.tau
        a1 = ((i + 1) / segs) * math.tau
        c0, s0 = math.cos(a0), math.sin(a0)
        c1, s1 = math.cos(a1), math.sin(a1)
        # Slight tilt toward ocean (+X)
        m0 = (apex[0] + r_mid * c0, apex[1] - 0.16 - 0.07 * c0, apex[2] + r_mid * s0)
        m1 = (apex[0] + r_mid * c1, apex[1] - 0.16 - 0.07 * c1, apex[2] + r_mid * s1)
        o0 = (apex[0] + r_out * c0, apex[1] - 0.48 - 0.14 * c0, apex[2] + r_out * s0)
        o1 = (apex[0] + r_out * c1, apex[1] - 0.48 - 0.14 * c1, apex[2] + r_out * s1)
        v0 = (o0[0], o0[1] - 0.16, o0[2])
        v1 = (o1[0], o1[1] - 0.16, o1[2])

        # Alternating UV stripes across panels!
        u0 = (i % 2) * 0.5
        u1 = u0 + 0.48
        # Upper cone triangle (outward +Y)
        b.add_quad_oriented("mat_fabric_umbrella", m0, m1, apex, apex, uv_rect=(u0, 0.0, u1, 0.5))
        # Lower skirt panel
        b.add_quad_oriented("mat_fabric_umbrella", o0, o1, m1, m0, uv_rect=(u0, 0.5, u1, 0.85))
        # Hanging scalloped valance flap
        b.add_quad_oriented("mat_fabric_umbrella", v0, v1, o1, o0, uv_rect=(u0, 0.85, u1, 1.0))

    return b.export_glb(GEN_MODELS / "beach_lounger_set.glb")


def build_neon_signs_and_drain() -> list[dict]:
    res = []

    # 1. Vertical Double-Sided Art Deco Blade Sign (`neon_blade_sign.glb`)
    # Extends along +X from wall mount (X=0) out to X=+2.05m; height Y=-3.2..+3.2 (6.4m tall!)
    b = GlbBuilder("neon_blade_sign")
    # Dark steel wall mounting brackets & diagonal truss arms
    for ym in (-2.4, 0.0, 2.4):
        b.add_box("mat_iron_dark", -0.05, ym - 0.16, -0.18, 0.06, ym + 0.16, 0.18)
        b.add_box("mat_iron_dark", 0.0, ym - 0.04, -0.04, 0.48, ym + 0.04, 0.04)
    b.add_tube("mat_iron_dark", [(0.02, 3.0, 0.0), (1.45, 2.4, 0.0)], radius=0.032, segs=6)
    b.add_tube("mat_iron_dark", [(0.02, -3.0, 0.0), (1.45, -2.4, 0.0)], radius=0.032, segs=6)
    # Stepped bronze Art Deco cabinet housing (X=0.45..2.05, Y=-3.1..+3.1, Z=-0.16..+0.16)
    b.add_box("mat_trim_bronze", 0.45, -3.10, -0.16, 2.05, 3.10, 0.16)
    b.add_box("mat_trim_brass", 0.65, 3.10, -0.12, 1.85, 3.45, 0.12)
    b.add_box("mat_trim_brass", 0.85, 3.45, -0.08, 1.65, 3.72, 0.08)
    b.add_box("mat_trim_brass", 0.65, -3.35, -0.12, 1.85, -3.10, 0.12)
    # Glowing cyan neon edge tubes along front & top edge of blade!
    b.add_tube("mat_neon_cyan", [(2.08, -3.05, 0.0), (2.08, 3.05, 0.0)], radius=0.042, segs=8)
    # Double-sided backlit sign faces (+Z facing South & -Z facing North, both readable left-to-right!)
    b.add_quad_oriented("mat_sign_face", (0.50, -3.02, 0.175), (2.00, -3.02, 0.175), (2.00, 3.02, 0.175), (0.50, 3.02, 0.175), uv_rect=(0.0, 0.0, 1.0, 1.0))
    b.add_quad_oriented("mat_sign_face", (2.00, -3.02, -0.175), (0.50, -3.02, -0.175), (0.50, 3.02, -0.175), (2.00, 3.02, -0.175), uv_rect=(0.0, 0.0, 1.0, 1.0))
    res.append(b.export_glb(GEN_MODELS / "neon_blade_sign.glb"))

    # 2. Horizontal Marquee / Rooftop Art Deco Neon Sign (`neon_roof_sign.glb`)
    # Faces +X (toward Avenida del Sol!), Width 5.6m along Z (Z=-2.8..+2.8), Height 2.8m (Y=0..2.8)
    b2 = GlbBuilder("neon_roof_sign")
    # Steel A-frame rear support truss
    for zt in (-2.2, 0.0, 2.2):
        b2.add_box("mat_iron_dark", -0.20, 0.0, zt - 0.05, -0.10, 2.75, zt + 0.05)
        b2.add_tube("mat_iron_dark", [(-0.15, 2.55, zt), (-1.25, 0.0, zt)], radius=0.032, segs=6)
        b2.add_tube("mat_iron_dark", [(-0.15, 1.25, zt), (-0.75, 0.0, zt)], radius=0.025, segs=6)
    # Slim dark bronze cabinet frame
    b2.add_box("mat_trim_bronze", -0.14, 0.0, -2.85, 0.10, 2.85, 2.85)
    # Crisp +X facing sign face (bl=+Z, br=-Z -> readable left-to-right from Avenida del Sol!)
    b2.add_quad_oriented("mat_sign_face", (0.115, 0.08, 2.76), (0.115, 0.08, -2.76), (0.115, 2.77, -2.76), (0.115, 2.77, 2.76), uv_rect=(0.0, 0.0, 1.0, 1.0))
    res.append(b2.export_glb(GEN_MODELS / "neon_roof_sign.glb"))

    # 3. Cast-Iron Slotted Gutter Storm Drain Grate (`storm_drain_grate.glb`)
    b3 = GlbBuilder("storm_drain_grate")
    b3.add_box("mat_iron_dark", -0.26, -0.02, -0.44, 0.26, 0.015, 0.44)
    # Recessed dark interior sump + slotted grate bars
    b3.add_box("mat_concrete_dark", -0.20, -0.025, -0.38, 0.20, 0.004, 0.38)
    for k in range(-6, 7):
        z_bar = k * 0.056
        b3.add_box("mat_iron_dark", -0.21, 0.004, z_bar - 0.012, 0.21, 0.022, z_bar + 0.012)
    b3.add_box("mat_iron_dark", -0.02, 0.004, -0.38, 0.02, 0.022, 0.38)
    res.append(b3.export_glb(GEN_MODELS / "storm_drain_grate.glb"))

    return res


def validate_glb(path: Path) -> None:
    data = path.read_bytes()
    assert len(data) > 20, f"GLB too small: {path}"
    magic, version, length = struct.unpack_from("<3I", data, 0)
    assert magic == 0x46546C67, f"Bad GLB magic in {path}"
    assert version == 2, f"Bad GLB version in {path}"
    assert length == len(data), f"GLB length mismatch in {path}: {length} vs {len(data)}"
    jlen, jtype = struct.unpack_from("<2I", data, 12)
    assert jtype == 0x4E4F534A, f"Bad JSON chunk in {path}"
    gltf = json.loads(data[20:20 + jlen].decode("utf-8"))
    assert gltf.get("meshes") and gltf["meshes"][0].get("primitives"), f"Empty mesh in {path}"


def main() -> int:
    print("=== Generating Procedural Botanical & Art Deco Textures ===")
    tex_files = []
    tex_files += generate_palm_frond_textures()
    tex_files += generate_sign_and_poster_textures()
    tex_files += generate_fabric_textures()
    for p in tex_files:
        assert p.exists() and p.stat().st_size > 1000, f"Invalid texture {p}"
        print(f"  [TEX OK] {p.relative_to(ROOT).as_posix()} ({p.stat().st_size // 1024} KB)")

    print("\n=== Generating Sculpted .glb Architecture, Palms & Coastal Props ===")
    models = [
        build_palm_tree("palm_curved_a", height=11.8, lean_x=1.45, lean_z=0.55, s_curve=0.45, base_r=0.205, top_r=0.105, n_fronds=23, frond_len=3.65, crownshaft_h=0.95, seed=11),
        build_palm_tree("palm_curved_b", height=10.4, lean_x=2.15, lean_z=-0.65, s_curve=0.55, base_r=0.19, top_r=0.098, n_fronds=21, frond_len=3.45, crownshaft_h=0.85, seed=22),
        build_palm_tree("palm_tall_royal", height=14.8, lean_x=0.55, lean_z=0.25, s_curve=0.28, base_r=0.245, top_r=0.125, n_fronds=26, frond_len=4.05, crownshaft_h=1.45, seed=33),
        build_hotel_solmara(),
        build_club_brisa(),
        build_cafe_palma(),
        build_casa_coral(),
        build_skyline_tower_a(),
        build_skyline_tower_b(),
        build_seawall_segment(),
        build_seawall_stairs(),
        build_bus_shelter_solmara(),
        build_beach_lounger_set(),
    ]
    models += build_neon_signs_and_drain()

    for m in models:
        p = Path(m["path"])
        validate_glb(p)
        print(f"  [GLB OK] {p.relative_to(ROOT).as_posix():44s} {m['verts']:5d} verts | {m['tris']:5d} tris | {m['bytes'] // 1024:4d} KB | mats={len(m['materials'])}")

    print(f"\nGenerated & validated {len(tex_files)} textures and {len(models)} binary .glb models with 0 errors!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
