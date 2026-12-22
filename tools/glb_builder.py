#!/usr/bin/env python3
"""
Clean, self-contained Binary glTF 2.0 (.glb) mesh builder for Solmara.
Generates multi-material meshes with exact CCW winding, smooth/hard vertex normals,
world-scaled or explicit UVs, and analytic VEC4 tangents for crisp PBR normal maps
and parallax interior shaders in Godot 4.8 Forward+.
"""

from __future__ import annotations

import json
import math
import struct
from pathlib import Path
from typing import Iterable

Vec2 = tuple[float, float]
Vec3 = tuple[float, float, float]


def v_add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def v_sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def v_scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def v_dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def v_cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def v_len(a: Vec3) -> float:
    return math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


def v_norm(a: Vec3) -> Vec3:
    l = v_len(a)
    if l < 1e-9:
        return (0.0, 1.0, 0.0)
    return (a[0] / l, a[1] / l, a[2] / l)


# Default PBR material specs embedded in GLB (also used as fallback before Godot overrides)
MATERIAL_LIBRARY: dict[str, dict] = {
    "mat_stucco_cream": {"color": (0.91, 0.87, 0.79, 1.0), "rough": 0.78, "metal": 0.0},
    "mat_stucco_coral": {"color": (0.91, 0.63, 0.54, 1.0), "rough": 0.76, "metal": 0.0},
    "mat_stucco_teal": {"color": (0.28, 0.62, 0.62, 1.0), "rough": 0.72, "metal": 0.0},
    "mat_stucco_mint": {"color": (0.62, 0.84, 0.78, 1.0), "rough": 0.75, "metal": 0.0},
    "mat_stucco_terracotta": {"color": (0.76, 0.43, 0.32, 1.0), "rough": 0.82, "metal": 0.0},
    "mat_limestone": {"color": (0.78, 0.74, 0.66, 1.0), "rough": 0.84, "metal": 0.0},
    "mat_concrete_dark": {"color": (0.36, 0.37, 0.39, 1.0), "rough": 0.85, "metal": 0.0},
    "mat_trim_bronze": {"color": (0.42, 0.31, 0.20, 1.0), "rough": 0.32, "metal": 0.88},
    "mat_trim_brass": {"color": (0.78, 0.61, 0.30, 1.0), "rough": 0.25, "metal": 0.92},
    "mat_trim_chrome": {"color": (0.82, 0.85, 0.88, 1.0), "rough": 0.16, "metal": 0.96},
    "mat_iron_dark": {"color": (0.12, 0.13, 0.15, 1.0), "rough": 0.42, "metal": 0.82},
    "mat_glass_dark": {"color": (0.07, 0.12, 0.16, 0.72), "rough": 0.08, "metal": 0.1, "alpha": "BLEND"},
    "mat_glass_balcony": {"color": (0.14, 0.30, 0.34, 0.48), "rough": 0.08, "metal": 0.1, "alpha": "BLEND", "double": True},
    "mat_glass_block": {"color": (0.55, 0.82, 0.84, 1.0), "rough": 0.22, "metal": 0.05, "emissive": (0.28, 0.56, 0.62)},
    "mat_window_parallax": {"color": (0.12, 0.16, 0.20, 1.0), "rough": 0.10, "metal": 0.15},
    "mat_neon_coral": {"color": (1.0, 0.30, 0.44, 1.0), "rough": 0.15, "metal": 0.0, "emissive": (1.0, 0.28, 0.42)},
    "mat_neon_cyan": {"color": (0.14, 0.92, 1.0, 1.0), "rough": 0.15, "metal": 0.0, "emissive": (0.12, 0.90, 1.0)},
    "mat_neon_gold": {"color": (1.0, 0.76, 0.28, 1.0), "rough": 0.15, "metal": 0.0, "emissive": (1.0, 0.74, 0.26)},
    "mat_neon_mint": {"color": (0.26, 0.98, 0.72, 1.0), "rough": 0.15, "metal": 0.0, "emissive": (0.22, 0.95, 0.68)},
    "mat_soffit_warm": {"color": (1.0, 0.88, 0.68, 1.0), "rough": 0.25, "metal": 0.0, "emissive": (1.0, 0.82, 0.54)},
    "mat_awning_stripe_teal": {"color": (0.22, 0.56, 0.58, 1.0), "rough": 0.86, "metal": 0.0, "double": True},
    "mat_awning_stripe_coral": {"color": (0.86, 0.42, 0.34, 1.0), "rough": 0.86, "metal": 0.0, "double": True},
    "mat_wood_teak": {"color": (0.48, 0.31, 0.18, 1.0), "rough": 0.62, "metal": 0.0},
    "mat_palm_bark": {"color": (0.42, 0.34, 0.26, 1.0), "rough": 0.92, "metal": 0.0},
    "mat_palm_crown": {"color": (0.22, 0.42, 0.18, 1.0), "rough": 0.55, "metal": 0.0},
    "mat_palm_frond": {"color": (0.20, 0.44, 0.17, 1.0), "rough": 0.38, "metal": 0.0, "double": True, "alpha": "MASK"},
    "mat_coconut": {"color": (0.34, 0.24, 0.13, 1.0), "rough": 0.78, "metal": 0.0},
    "mat_fabric_towel": {"color": (0.94, 0.92, 0.86, 1.0), "rough": 0.92, "metal": 0.0},
    "mat_fabric_umbrella": {"color": (0.90, 0.46, 0.38, 1.0), "rough": 0.82, "metal": 0.0, "double": True},
    "mat_sign_face": {"color": (1.0, 1.0, 1.0, 1.0), "rough": 0.22, "metal": 0.0, "emissive": (0.8, 0.8, 0.8)},
    "mat_poster_transit": {"color": (1.0, 1.0, 1.0, 1.0), "rough": 0.18, "metal": 0.0, "emissive": (0.65, 0.62, 0.58)},
    "mat_roof_tar": {"color": (0.20, 0.21, 0.23, 1.0), "rough": 0.88, "metal": 0.0},
    "mat_carpet_runner": {"color": (0.10, 0.40, 0.42, 1.0), "rough": 0.90, "metal": 0.0},
}


class SurfaceBucket:
    def __init__(self, mat_name: str) -> None:
        self.mat_name = mat_name
        self.positions: list[Vec3] = []
        self.normals: list[Vec3] = []
        self.uvs: list[Vec2] = []
        self.indices: list[int] = []

    def add_vertex(self, p: Vec3, n: Vec3, uv: Vec2) -> int:
        idx = len(self.positions)
        self.positions.append(p)
        self.normals.append(v_norm(n))
        self.uvs.append(uv)
        return idx

    def add_tri_raw(self, p0: Vec3, p1: Vec3, p2: Vec3,
                    n0: Vec3, n1: Vec3, n2: Vec3,
                    uv0: Vec2, uv1: Vec2, uv2: Vec2) -> None:
        i0 = self.add_vertex(p0, n0, uv0)
        i1 = self.add_vertex(p1, n1, uv1)
        i2 = self.add_vertex(p2, n2, uv2)
        self.indices.extend((i0, i1, i2))

    def compute_tangents(self) -> list[tuple[float, float, float, float]]:
        n_verts = len(self.positions)
        tan1 = [[0.0, 0.0, 0.0] for _ in range(n_verts)]
        tan2 = [[0.0, 0.0, 0.0] for _ in range(n_verts)]

        for t in range(0, len(self.indices), 3):
            i0, i1, i2 = self.indices[t], self.indices[t + 1], self.indices[t + 2]
            p0, p1, p2 = self.positions[i0], self.positions[i1], self.positions[i2]
            w0, w1, w2 = self.uvs[i0], self.uvs[i1], self.uvs[i2]

            x1, y1, z1 = p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]
            x2, y2, z2 = p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2]
            s1, t1 = w1[0] - w0[0], w1[1] - w0[1]
            s2, t2 = w2[0] - w0[0], w2[1] - w0[1]

            denom = s1 * t2 - s2 * t1
            if abs(denom) < 1e-8:
                continue
            r = 1.0 / denom
            sdir = ((t2 * x1 - t1 * x2) * r, (t2 * y1 - t1 * y2) * r, (t2 * z1 - t1 * z2) * r)
            tdir = ((s1 * x2 - s2 * x1) * r, (s1 * y2 - s2 * y1) * r, (s1 * z2 - s2 * z1) * r)

            for idx in (i0, i1, i2):
                tan1[idx][0] += sdir[0]
                tan1[idx][1] += sdir[1]
                tan1[idx][2] += sdir[2]
                tan2[idx][0] += tdir[0]
                tan2[idx][1] += tdir[1]
                tan2[idx][2] += tdir[2]

        out: list[tuple[float, float, float, float]] = []
        for i in range(n_verts):
            n = self.normals[i]
            t1 = (tan1[i][0], tan1[i][1], tan1[i][2])
            t2 = (tan2[i][0], tan2[i][1], tan2[i][2])
            # Gram-Schmidt orthogonalize
            dot_nt = v_dot(n, t1)
            orth = v_sub(t1, v_scale(n, dot_nt))
            if v_len(orth) < 1e-6:
                # Pick deterministic fallback orthogonal vector
                up = (0.0, 1.0, 0.0) if abs(n[1]) < 0.9 else (1.0, 0.0, 0.0)
                orth = v_norm(v_cross(up, n))
                w = 1.0
            else:
                orth = v_norm(orth)
                w = -1.0 if v_dot(v_cross(n, orth), t2) < 0.0 else 1.0
            out.append((orth[0], orth[1], orth[2], w))
        return out


class GlbBuilder:
    def __init__(self, name: str) -> None:
        self.name = name
        self.buckets: dict[str, SurfaceBucket] = {}

    def bucket(self, mat_name: str) -> SurfaceBucket:
        if mat_name not in self.buckets:
            self.buckets[mat_name] = SurfaceBucket(mat_name)
        return self.buckets[mat_name]

    def _auto_uv(self, p: Vec3, n: Vec3, uv_scale: float) -> Vec2:
        ax, ay, az = abs(n[0]), abs(n[1]), abs(n[2])
        if ay >= ax and ay >= az:
            return (p[0] * uv_scale, p[2] * uv_scale)
        elif ax >= az:
            # Side facing +/-X: U along -Z (for +X) or +Z (for -X), V along -Y
            u = (-p[2] if n[0] >= 0.0 else p[2]) * uv_scale
            return (u, -p[1] * uv_scale)
        else:
            u = (p[0] if n[2] >= 0.0 else -p[0]) * uv_scale
            return (u, -p[1] * uv_scale)

    def add_quad_oriented(
        self,
        mat: str,
        bl: Vec3,
        br: Vec3,
        tr: Vec3,
        tl: Vec3,
        uv_rect: tuple[float, float, float, float] | None = None,
        uv_scale: float = 0.33,
    ) -> None:
        """
        Adds a CCW outward-facing quad from corners viewed from outside:
        bl (bottom-left), br (bottom-right), tr (top-right), tl (top-left).
        uv_rect=(u0, v0, u1, v1) maps tl=(u0,v0), tr=(u1,v0), br=(u1,v1), bl=(u0,v1).
        """
        n = v_norm(v_cross(v_sub(br, bl), v_sub(tr, bl)))
        b = self.bucket(mat)
        if uv_rect is not None:
            u0, v0, u1, v1 = uv_rect
            uv_bl, uv_br, uv_tr, uv_tl = (u0, v1), (u1, v1), (u1, v0), (u0, v0)
        else:
            uv_bl = self._auto_uv(bl, n, uv_scale)
            uv_br = self._auto_uv(br, n, uv_scale)
            uv_tr = self._auto_uv(tr, n, uv_scale)
            uv_tl = self._auto_uv(tl, n, uv_scale)

        i0 = b.add_vertex(bl, n, uv_bl)
        i1 = b.add_vertex(br, n, uv_br)
        i2 = b.add_vertex(tr, n, uv_tr)
        i3 = b.add_vertex(tl, n, uv_tl)
        b.indices.extend((i0, i1, i2, i0, i2, i3))

    def add_tri(self, mat: str, p0: Vec3, p1: Vec3, p2: Vec3, uv_scale: float = 0.33) -> None:
        n = v_norm(v_cross(v_sub(p1, p0), v_sub(p2, p0)))
        b = self.bucket(mat)
        b.add_tri_raw(
            p0, p1, p2, n, n, n,
            self._auto_uv(p0, n, uv_scale),
            self._auto_uv(p1, n, uv_scale),
            self._auto_uv(p2, n, uv_scale),
        )

    def add_box(
        self,
        mat: str,
        x0: float,
        y0: float,
        z0: float,
        x1: float,
        y1: float,
        z1: float,
        uv_scale: float = 0.33,
        faces: str = "px,nx,py,ny,pz,nz",
    ) -> None:
        if x1 < x0:
            x0, x1 = x1, x0
        if y1 < y0:
            y0, y1 = y1, y0
        if z1 < z0:
            z0, z1 = z1, z0
        fset = set(faces.split(","))
        # +X face (viewer looks -X: left=+Z, right=-Z)
        if "px" in fset:
            self.add_quad_oriented(mat, (x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1), uv_scale=uv_scale)
        # -X face (viewer looks +X: left=-Z, right=+Z)
        if "nx" in fset:
            self.add_quad_oriented(mat, (x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0), uv_scale=uv_scale)
        # +Z face (viewer looks -Z: left=-X, right=+X)
        if "pz" in fset:
            self.add_quad_oriented(mat, (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1), uv_scale=uv_scale)
        # -Z face (viewer looks +Z: left=+X, right=-X)
        if "nz" in fset:
            self.add_quad_oriented(mat, (x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0), uv_scale=uv_scale)
        # +Y top face
        if "py" in fset:
            self.add_quad_oriented(mat, (x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0), uv_scale=uv_scale)
        # -Y bottom face
        if "ny" in fset:
            self.add_quad_oriented(mat, (x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1), uv_scale=uv_scale)

    def add_cylinder_y(
        self,
        mat: str,
        cx: float,
        cz: float,
        y0: float,
        y1: float,
        r0: float,
        r1: float | None = None,
        segs: int = 12,
        cap_bottom: bool = True,
        cap_top: bool = True,
        uv_scale: float = 0.5,
        angle_start: float = 0.0,
        angle_span: float = math.tau,
    ) -> None:
        if r1 is None:
            r1 = r0
        b = self.bucket(mat)
        h = y1 - y0
        dr = r0 - r1
        slope_len = math.hypot(h, dr)
        ny = dr / slope_len if slope_len > 1e-6 else 0.0
        nr = h / slope_len if slope_len > 1e-6 else 1.0
        perim = max(r0, r1) * abs(angle_span)

        ring0: list[int] = []
        ring1: list[int] = []
        for i in range(segs + 1):
            t = i / segs
            ang = angle_start + t * angle_span
            ca, sa = math.cos(ang), math.sin(ang)
            n = (ca * nr, ny, sa * nr)
            u = t * perim * uv_scale
            p0 = (cx + ca * r0, y0, cz + sa * r0)
            p1 = (cx + ca * r1, y1, cz + sa * r1)
            ring0.append(b.add_vertex(p0, n, (u, 0.0)))
            ring1.append(b.add_vertex(p1, n, (u, h * uv_scale)))

        for i in range(segs):
            # Outward CCW for angle increasing from +X toward +Z (Wait: x=cos, z=sin goes CW from +Y! Let's check!)
            # At ang=0: (1,0,0); ang=pi/2: (0,0,1). Tangent d/dang = (-sin, 0, cos).
            # (d/dang) x (+Y) = (-sin,0,cos) x (0,1,0) = (-cos, 0, -sin) = INWARD!
            # Therefore outward CCW is: ring0[i], ring1[i], ring1[i+1] and ring0[i], ring1[i+1], ring0[i+1]!
            if angle_span > 0:
                b.indices.extend((ring0[i], ring1[i], ring1[i + 1], ring0[i], ring1[i + 1], ring0[i + 1]))
            else:
                b.indices.extend((ring0[i], ring0[i + 1], ring1[i + 1], ring0[i], ring1[i + 1], ring1[i]))

        if cap_top and r1 > 1e-5:
            c_idx = b.add_vertex((cx, y1, cz), (0.0, 1.0, 0.0), (0.5, 0.5))
            pts = []
            for i in range(segs + 1):
                ang = angle_start + (i / segs) * angle_span
                ca, sa = math.cos(ang), math.sin(ang)
                pts.append(b.add_vertex((cx + ca * r1, y1, cz + sa * r1), (0.0, 1.0, 0.0), (0.5 + 0.5 * ca, 0.5 + 0.5 * sa)))
            for i in range(segs):
                if angle_span > 0:
                    b.indices.extend((c_idx, pts[i + 1], pts[i]))
                else:
                    b.indices.extend((c_idx, pts[i], pts[i + 1]))

        if cap_bottom and r0 > 1e-5:
            c_idx = b.add_vertex((cx, y0, cz), (0.0, -1.0, 0.0), (0.5, 0.5))
            pts = []
            for i in range(segs + 1):
                ang = angle_start + (i / segs) * angle_span
                ca, sa = math.cos(ang), math.sin(ang)
                pts.append(b.add_vertex((cx + ca * r0, y0, cz + sa * r0), (0.0, -1.0, 0.0), (0.5 + 0.5 * ca, 0.5 + 0.5 * sa)))
            for i in range(segs):
                if angle_span > 0:
                    b.indices.extend((c_idx, pts[i], pts[i + 1]))
                else:
                    b.indices.extend((c_idx, pts[i + 1], pts[i]))

    def add_tube(self, mat: str, points: list[Vec3], radius: float, segs: int = 8, closed_ends: bool = True) -> None:
        """Extrudes a smooth cylindrical tube (e.g. neon tube, handrail, tie-rod) along a 3D polyline."""
        if len(points) < 2:
            return
        b = self.bucket(mat)
        rings: list[list[int]] = []
        dist = 0.0
        prev_up = (0.0, 1.0, 0.0)

        for idx, p in enumerate(points):
            if idx == 0:
                tangent = v_norm(v_sub(points[1], points[0]))
            elif idx == len(points) - 1:
                tangent = v_norm(v_sub(points[-1], points[-2]))
            else:
                tangent = v_norm(v_add(v_norm(v_sub(p, points[idx - 1])), v_norm(v_sub(points[idx + 1], p))))
            if idx > 0:
                dist += v_len(v_sub(p, points[idx - 1]))

            ref = prev_up
            if abs(v_dot(tangent, ref)) > 0.92:
                ref = (1.0, 0.0, 0.0) if abs(tangent[0]) < 0.8 else (0.0, 0.0, 1.0)
            right = v_norm(v_cross(tangent, ref))
            up = v_norm(v_cross(right, tangent))
            prev_up = up

            ring: list[int] = []
            for s in range(segs + 1):
                ang = (s / segs) * math.tau
                ca, sa = math.cos(ang), math.sin(ang)
                n = v_add(v_scale(right, ca), v_scale(up, sa))
                pos = v_add(p, v_scale(n, radius))
                ring.append(b.add_vertex(pos, n, (s / segs, dist)))
            rings.append(ring)

        for r in range(len(rings) - 1):
            r0, r1 = rings[r], rings[r + 1]
            for s in range(segs):
                # Check orientation: right x up = tangent; moving along angle right->up around tangent is CCW when viewed from +tangent,
                # so outward normal points along radial vector: (r0[s], r1[s+1], r1[s])? Let's verify:
                # At s=0: radial=right, d/ds = +up, d/dr = +tangent.
                # (d/dr) x (d/ds) = tangent x up = -right (INWARD!). So (d/ds) x (d/dr) = +right (OUTWARD!).
                # Thus triangle (r0[s], r0[s+1], r1[s+1]) has normal = (r0[s+1]-r0[s]) x (r1[s+1]-r0[s]) = up x tangent = +right (OUTWARD!).
                b.indices.extend((r0[s], r0[s + 1], r1[s + 1], r0[s], r1[s + 1], r1[s]))

    def add_sphere(self, mat: str, center: Vec3, rx: float, ry: float, rz: float, stacks: int = 8, slices: int = 12) -> None:
        b = self.bucket(mat)
        grid: list[list[int]] = []
        for i in range(stacks + 1):
            v = i / stacks
            phi = v * math.pi  # 0 at top (+Y), pi at bottom (-Y)
            sp, cp = math.sin(phi), math.cos(phi)
            row: list[int] = []
            for j in range(slices + 1):
                u = j / slices
                theta = u * math.tau
                ct, st = math.cos(theta), math.sin(theta)
                nx, ny, nz = sp * ct, cp, sp * st
                px = center[0] + rx * nx
                py = center[1] + ry * ny
                pz = center[2] + rz * nz
                n = v_norm((nx / max(rx, 1e-4), ny / max(ry, 1e-4), nz / max(rz, 1e-4)))
                row.append(b.add_vertex((px, py, pz), n, (u, v)))
            grid.append(row)
        for i in range(stacks):
            for j in range(slices):
                a, b0 = grid[i][j], grid[i][j + 1]
                c, d = grid[i + 1][j], grid[i + 1][j + 1]
                # phi increases downward (-Y), theta increases from +X to +Z (CW from +Y)
                # d/dphi = downward, d/dtheta = (-sin, 0, cos) -> downward x d/dtheta = OUTWARD!
                b.indices.extend((a, c, d, a, d, b0))

    def add_recessed_window_px(
        self,
        wall_x: float,
        z_center: float,
        y_bottom: float,
        width: float,
        height: float,
        depth: float = 0.34,
        frame_mat: str = "mat_trim_bronze",
        sill_mat: str = "mat_limestone",
        reveal_mat: str = "mat_stucco_cream",
        glass_mat: str = "mat_window_parallax",
        room_cols: float = 1.0,
        room_rows: float = 1.0,
        mullion_v: int = 1,
        mullion_h: int = 1,
        add_eyebrow: bool = False,
        eyebrow_proj: float = 0.55,
    ) -> None:
        """Adds a richly recessed Art Deco window on a +X-facing facade with sill, reveal, bronze mullions & parallax glass."""
        z0 = z_center - width * 0.5
        z1 = z_center + width * 0.5
        y0 = y_bottom
        y1 = y_bottom + height
        x_in = wall_x - depth

        # Recessed stone reveal box lining (top, bottom, left, right inner reveals)
        self.add_quad_oriented(reveal_mat, (x_in, y0, z0), (wall_x, y0, z0), (wall_x, y1, z0), (x_in, y1, z0))  # inner +Z wall
        self.add_quad_oriented(reveal_mat, (wall_x, y0, z1), (x_in, y0, z1), (x_in, y1, z1), (wall_x, y1, z1))  # inner -Z wall
        self.add_quad_oriented(reveal_mat, (wall_x, y1, z1), (x_in, y1, z1), (x_in, y1, z0), (wall_x, y1, z0))  # soffit -Y
        self.add_quad_oriented(reveal_mat, (x_in, y0, z1), (wall_x, y0, z1), (wall_x, y0, z0), (x_in, y0, z0))  # sill top +Y

        # Projecting carved stone sill
        self.add_box(sill_mat, x_in, y0 - 0.11, z0 - 0.12, wall_x + 0.16, y0 + 0.02, z1 + 0.12, uv_scale=0.5)

        # Optional Art Deco eyebrow sun visor above window
        if add_eyebrow:
            self.add_box(sill_mat, wall_x - 0.05, y1 + 0.04, z0 - 0.22, wall_x + eyebrow_proj, y1 + 0.19, z1 + 0.22, uv_scale=0.4)

        # Outer bronze perimeter frame sitting slightly proud of glass
        f_t = 0.055
        fx0, fx1 = x_in + 0.01, x_in + 0.10
        self.add_box(frame_mat, fx0, y0, z0, fx1, y1, z0 + f_t)
        self.add_box(frame_mat, fx0, y0, z1 - f_t, fx1, y1, z1)
        self.add_box(frame_mat, fx0, y0, z0, fx1, y0 + f_t, z1)
        self.add_box(frame_mat, fx0, y1 - f_t, z0, fx1, y1, z1)

        # Inner mullions
        for i in range(1, mullion_v + 1):
            zm = z0 + (width * i) / (mullion_v + 1)
            self.add_box(frame_mat, fx0, y0 + f_t, zm - 0.022, fx1 - 0.01, y1 - f_t, zm + 0.022)
        for j in range(1, mullion_h + 1):
            ym = y0 + (height * j) / (mullion_h + 1)
            self.add_box(frame_mat, fx0, ym - 0.022, z0 + f_t, fx1 - 0.01, ym + 0.022, z1 - f_t)

        # Parallax glass pane (+X facing: bl=+Z, br=-Z -> u=0..room_cols, v=0..room_rows)
        gx = x_in + 0.03
        self.add_quad_oriented(
            glass_mat,
            (gx, y0 + f_t * 0.5, z1 - f_t * 0.5),
            (gx, y0 + f_t * 0.5, z0 + f_t * 0.5),
            (gx, y1 - f_t * 0.5, z0 + f_t * 0.5),
            (gx, y1 - f_t * 0.5, z1 - f_t * 0.5),
            uv_rect=(0.0, 0.0, room_cols, room_rows),
        )

    def add_porthole_px(
        self,
        wall_x: float,
        z_center: float,
        y_center: float,
        radius: float,
        ring_mat: str = "mat_trim_chrome",
        glass_mat: str = "mat_glass_block",
        segs: int = 20,
    ) -> None:
        """Iconic Miami Art Deco circular porthole window facing +X."""
        r_out = radius + 0.14
        x_back = wall_x - 0.10
        x_front = wall_x + 0.12
        b_ring = self.bucket(ring_mat)
        # Front ring annulus + outer cylindrical rim + inner reveal
        for i in range(segs):
            a0 = (i / segs) * math.tau
            a1 = ((i + 1) / segs) * math.tau
            c0, s0 = math.cos(a0), math.sin(a0)
            c1, s1 = math.cos(a1), math.sin(a1)
            # Coordinates in YZ plane: y = yc + r*sin, z = zc - r*cos (so increasing a goes CCW viewed from +X!)
            p0_in = (x_front, y_center + radius * s0, z_center - radius * c0)
            p1_in = (x_front, y_center + radius * s1, z_center - radius * c1)
            p1_out = (x_front, y_center + r_out * s1, z_center - r_out * c1)
            p0_out = (x_front, y_center + r_out * s0, z_center - r_out * c0)
            self.add_quad_oriented(ring_mat, p0_in, p0_out, p1_out, p1_in, uv_scale=1.0)

            q0_out = (x_back, y_center + r_out * s0, z_center - r_out * c0)
            q1_out = (x_back, y_center + r_out * s1, z_center - r_out * c1)
            self.add_quad_oriented(ring_mat, p0_out, q0_out, q1_out, p1_out, uv_scale=1.0)

            q0_in = (x_back, y_center + radius * s0, z_center - radius * c0)
            q1_in = (x_back, y_center + radius * s1, z_center - radius * c1)
            self.add_quad_oriented(ring_mat, q0_in, p0_in, p1_in, q1_in, uv_scale=1.0)

        # Recessed circular glass disc
        b_g = self.bucket(glass_mat)
        gx = wall_x - 0.04
        c_idx = b_g.add_vertex((gx, y_center, z_center), (1.0, 0.0, 0.0), (0.5, 0.5))
        ring_v = []
        for i in range(segs + 1):
            a = (i / segs) * math.tau
            ca, sa = math.cos(a), math.sin(a)
            ring_v.append(b_g.add_vertex(
                (gx, y_center + radius * sa, z_center - radius * ca),
                (1.0, 0.0, 0.0),
                (0.5 + 0.5 * ca, 0.5 - 0.5 * sa),
            ))
        for i in range(segs):
            b_g.indices.extend((c_idx, ring_v[i], ring_v[i + 1]))

    def add_balcony_px(
        self,
        wall_x: float,
        z0: float,
        z1: float,
        y_floor: float,
        proj: float = 1.45,
        rail_h: float = 1.05,
        slab_mat: str = "mat_stucco_cream",
        rail_mat: str = "mat_trim_bronze",
        glass_mat: str | None = "mat_glass_balcony",
    ) -> None:
        """Cantilevered Art Deco balcony facing +X with slab, molded underside, bronze posts & glass/iron rails."""
        # Slab + stepped Art Deco fascia lip
        self.add_box(slab_mat, wall_x - 0.1, y_floor - 0.24, z0, wall_x + proj, y_floor, z1, uv_scale=0.4)
        self.add_box(slab_mat, wall_x - 0.1, y_floor - 0.32, z0 + 0.12, wall_x + proj - 0.12, y_floor - 0.24, z1 - 0.12, uv_scale=0.4)

        x_front = wall_x + proj - 0.06
        y_top = y_floor + rail_h
        # Top handrail + bottom rail
        self.add_box(rail_mat, x_front - 0.035, y_top - 0.045, z0 + 0.03, x_front + 0.035, y_top, z1 - 0.03)
        self.add_box(rail_mat, x_front - 0.025, y_floor + 0.06, z0 + 0.03, x_front + 0.025, y_floor + 0.10, z1 - 0.03)
        # Side handrails
        self.add_box(rail_mat, wall_x, y_top - 0.045, z0 + 0.03, x_front, y_top, z0 + 0.09)
        self.add_box(rail_mat, wall_x, y_top - 0.045, z1 - 0.09, x_front, y_top, z1 - 0.03)

        # Vertical balusters
        span = z1 - z0 - 0.12
        spacing = 0.72 if glass_mat else 0.18
        n_posts = max(2, int(round(span / spacing)))
        for i in range(n_posts + 1):
            zp = (z0 + 0.06) + span * (i / n_posts)
            r_post = 0.024 if (i == 0 or i == n_posts or glass_mat) else 0.014
            self.add_box(rail_mat, x_front - r_post, y_floor, zp - r_post, x_front + r_post, y_top, zp + r_post)

        # Side balusters
        for side_z in (z0 + 0.06, z1 - 0.06):
            for k in range(1, 5):
                xp = wall_x + (proj - 0.08) * (k / 5.0)
                self.add_box(rail_mat, xp - 0.015, y_floor, side_z - 0.015, xp + 0.015, y_top, side_z + 0.015)

        if glass_mat:
            self.add_quad_oriented(
                glass_mat,
                (x_front, y_floor + 0.10, z1 - 0.08),
                (x_front, y_floor + 0.10, z0 + 0.08),
                (x_front, y_top - 0.06, z0 + 0.08),
                (x_front, y_top - 0.06, z1 - 0.08),
                uv_rect=(0.0, 0.0, 1.0, 1.0),
            )

    def add_arched_opening_px(
        self,
        x_back: float,
        x_front: float,
        z_center: float,
        y_base: float,
        spring_y: float,
        arch_radius: float,
        top_y: float,
        pier_half_w: float,
        mat: str,
        trim_mat: str,
        segs: int = 12,
    ) -> None:
        """Builds a real 3D semi-circular arch bay along Z facing +X (piers + curved intrados + spandrel front/back)."""
        z_left = z_center + arch_radius
        z_right = z_center - arch_radius
        z_outer_l = z_left + pier_half_w
        z_outer_r = z_right - pier_half_w

        # Left and right lower piers (from y_base to spring_y)
        self.add_box(mat, x_back, y_base, z_left, x_front, spring_y, z_outer_l, uv_scale=0.35)
        self.add_box(mat, x_back, y_base, z_outer_r, x_front, spring_y, z_right, uv_scale=0.35)
        # Molded pier capitals & bases
        self.add_box(trim_mat, x_back - 0.05, y_base, z_left - 0.06, x_front + 0.08, y_base + 0.35, z_outer_l + 0.06, uv_scale=0.5)
        self.add_box(trim_mat, x_back - 0.05, y_base, z_outer_r - 0.06, x_front + 0.08, y_base + 0.35, z_right + 0.06, uv_scale=0.5)
        self.add_box(trim_mat, x_back - 0.05, spring_y - 0.16, z_left - 0.07, x_front + 0.08, spring_y + 0.04, z_outer_l + 0.07, uv_scale=0.5)
        self.add_box(trim_mat, x_back - 0.05, spring_y - 0.16, z_outer_r - 0.07, x_front + 0.08, spring_y + 0.04, z_right + 0.07, uv_scale=0.5)

        # Arch spandrel + curved soffit intrados + raised archivolt trim
        for i in range(segs):
            a0 = (i / segs) * math.pi  # 0 (left +Z) -> pi (right -Z)
            a1 = ((i + 1) / segs) * math.pi
            z0 = z_center + math.cos(a0) * arch_radius
            y0 = spring_y + math.sin(a0) * arch_radius
            z1 = z_center + math.cos(a1) * arch_radius
            y1 = spring_y + math.sin(a1) * arch_radius

            # Spandrel top Z anchors
            zt0 = z_outer_l if i == 0 else z0
            zt1 = z_outer_r if i == segs - 1 else z1

            # Front spandrel (+X)
            self.add_quad_oriented(mat, (x_front, y0, z0), (x_front, y1, z1), (x_front, top_y, zt1), (x_front, top_y, zt0), uv_scale=0.35)
            # Back spandrel (-X)
            self.add_quad_oriented(mat, (x_back, y1, z1), (x_back, y0, z0), (x_back, top_y, zt0), (x_back, top_y, zt1), uv_scale=0.35)
            # Curved underside soffit (intrados facing down/inward)
            self.add_quad_oriented(mat, (x_front, y1, z1), (x_front, y0, z0), (x_back, y0, z0), (x_back, y1, z1), uv_scale=0.35)

            # Raised archivolt stone ring on front face
            r_in = arch_radius
            r_out = arch_radius + 0.16
            x_tr = x_front + 0.07
            p0i = (x_tr, spring_y + math.sin(a0) * r_in, z_center + math.cos(a0) * r_in)
            p1i = (x_tr, spring_y + math.sin(a1) * r_in, z_center + math.cos(a1) * r_in)
            p1o = (x_tr, spring_y + math.sin(a1) * r_out, z_center + math.cos(a1) * r_out)
            p0o = (x_tr, spring_y + math.sin(a0) * r_out, z_center + math.cos(a0) * r_out)
            self.add_quad_oriented(trim_mat, p0i, p1i, p1o, p0o, uv_scale=0.5)

        # Left and right spandrel side triangles filling pier corners
        self.add_quad_oriented(mat, (x_front, spring_y, z_outer_l), (x_front, spring_y, z_left), (x_front, top_y, z_left), (x_front, top_y, z_outer_l), uv_scale=0.35)
        self.add_quad_oriented(mat, (x_front, spring_y, z_right), (x_front, spring_y, z_outer_r), (x_front, top_y, z_outer_r), (x_front, top_y, z_right), uv_scale=0.35)
        self.add_quad_oriented(mat, (x_back, spring_y, z_left), (x_back, spring_y, z_outer_l), (x_back, top_y, z_outer_l), (x_back, top_y, z_left), uv_scale=0.35)
        self.add_quad_oriented(mat, (x_back, spring_y, z_outer_r), (x_back, spring_y, z_right), (x_back, top_y, z_right), (x_back, top_y, z_outer_r), uv_scale=0.35)

    def add_perforated_wall_px(
        self,
        mat: str,
        x_front: float,
        y0: float,
        y1: float,
        z0: float,
        z1: float,
        openings: list[tuple[float, float, float, float]],
        uv_scale: float = 0.33,
    ) -> None:
        """
        Builds a +X-facing facade plane at x_front from (y0..y1, z0..z1) with genuine rectangular
        cutout openings (z_min, z_max, y_min, y_max) so recessed windows & lobbies have real 3D depth!
        """
        zs = sorted({z0, z1} | {v for op in openings for v in (op[0], op[1]) if z0 < v < z1})
        ys = sorted({y0, y1} | {v for op in openings for v in (op[2], op[3]) if y0 < v < y1})
        for iz in range(len(zs) - 1):
            za, zb = zs[iz], zs[iz + 1]
            zm = 0.5 * (za + zb)
            for iy in range(len(ys) - 1):
                ya, yb = ys[iy], ys[iy + 1]
                ym = 0.5 * (ya + yb)
                inside = any(op[0] < zm < op[1] and op[2] < ym < op[3] for op in openings)
                if not inside:
                    self.add_quad_oriented(
                        mat,
                        (x_front, ya, zb),
                        (x_front, ya, za),
                        (x_front, yb, za),
                        (x_front, yb, zb),
                        uv_scale=uv_scale,
                    )

    def add_curved_canopy_px(
        self,
        mat: str,
        trim_mat: str,
        soffit_mat: str,
        x_wall: float,
        z0: float,
        z1: float,
        y_bot: float,
        y_top: float,
        proj: float,
        corner_r: float = 0.9,
        segs: int = 8,
    ) -> None:
        """Sweeping streamline Art Deco rounded-corner cantilevered entrance marquee canopy facing +X."""
        r = min(corner_r, proj * 0.8, (z1 - z0) * 0.4)
        # Perimeter polyline in XZ starting from (x_wall, z1) around front-left arc, front edge, front-right arc to (x_wall, z0)
        pts: list[tuple[float, float]] = [(x_wall, z1)]
        # Front-left arc (+Z corner): center at (x_wall + proj - r, z1 - r), angle pi/2 -> 0
        cx_l, cz_l = x_wall + proj - r, z1 - r
        for i in range(segs + 1):
            a = math.pi * 0.5 * (1.0 - i / segs)
            pts.append((cx_l + math.cos(a) * r, cz_l + math.sin(a) * r))
        # Front-right arc (-Z corner): center at (x_wall + proj - r, z0 + r), angle 0 -> -pi/2
        cx_r, cz_r = x_wall + proj - r, z0 + r
        for i in range(segs + 1):
            a = -math.pi * 0.5 * (i / segs)
            pts.append((cx_r + math.cos(a) * r, cz_r + math.sin(a) * r))
        pts.append((x_wall, z0))

        # Fascia vertical wall around perimeter
        for i in range(len(pts) - 1):
            xA, zA = pts[i]
            xB, zB = pts[i + 1]
            # Walking from (x_wall, z1) -> (+X) -> (-Z) -> (x_wall, z0): right-hand normal points OUTWARD!
            # Wait: at front edge, A=(x+proj, z1-r), B=(x+proj, z0+r): B-A = (0, 0, -dz).
            # Quad (bl=A_bot, br=B_bot, tr=B_top, tl=A_top): (B-A) x (+Y) = (0,0,-dz) x (0,+h,0) = (+dz*h, 0, 0) = +X OUTWARD!
            self.add_quad_oriented(mat, (xA, y_bot, zA), (xB, y_bot, zB), (xB, y_top, zB), (xA, y_top, zA), uv_scale=0.5)

        # Chrome streamline speedline bands protruding slightly around fascia
        for frac in (0.28, 0.72):
            yb = y_bot + (y_top - y_bot) * frac
            yt = yb + 0.065
            out = 0.04
            for i in range(len(pts) - 1):
                xA, zA = pts[i]
                xB, zB = pts[i + 1]
                dx, dz = xB - xA, zB - zA
                ln = math.hypot(dx, dz)
                if ln < 1e-5:
                    continue
                nx, nz = -dz / ln, dx / ln  # outward normal
                self.add_quad_oriented(
                    trim_mat,
                    (xA + nx * out, yb, zA + nz * out),
                    (xB + nx * out, yb, zB + nz * out),
                    (xB + nx * out, yt, zB + nz * out),
                    (xA + nx * out, yt, zA + nz * out),
                    uv_scale=1.0,
                )

        # Top roof & underside soffit fan from center (x_wall, mid_z)
        mid_z = 0.5 * (z0 + z1)
        c_top = (x_wall, y_top, mid_z)
        c_bot = (x_wall, y_bot, mid_z)
        for i in range(len(pts) - 1):
            xA, zA = pts[i]
            xB, zB = pts[i + 1]
            # Top (+Y): c_top -> A -> B? Check A=(x+p, z1), B=(x+p, z0): (A-c) = (+p, +dz), (B-c)=(+p, -dz)
            # (A-c) x (B-c) = (0, +p*(-dz) - (+p)*(+dz)... wait: (a_x*b_z - a_z*b_x) is -Y!
            # Cross formula: (a_z*b_x - a_x*b_z) for Y component!
            # a_z = +dz, b_x = +p -> +dz*p; a_x = +p, b_z = -dz -> -(-p*dz) = +2*p*dz > 0 (+Y)!
            self.add_tri(mat, c_top, (xA, y_top, zA), (xB, y_top, zB), uv_scale=0.4)
            # Bottom (-Y): reverse order!
            self.add_tri(mat, c_bot, (xB, y_bot, zB), (xA, y_bot, zA), uv_scale=0.4)

        # Glowing warm recessed soffit light strips on underside
        strip_x0 = x_wall + 0.35
        strip_x1 = x_wall + proj - 0.55
        if strip_x1 > strip_x0:
            for frac in (0.3, 0.7):
                sx = strip_x0 + (strip_x1 - strip_x0) * frac
                self.add_quad_oriented(
                    soffit_mat,
                    (sx - 0.08, y_bot - 0.015, z0 + r * 0.8),
                    (sx + 0.08, y_bot - 0.015, z0 + r * 0.8),
                    (sx + 0.08, y_bot - 0.015, z1 - r * 0.8),
                    (sx - 0.08, y_bot - 0.015, z1 - r * 0.8),
                )

    def export_glb(self, out_path: Path) -> dict:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        non_empty = [b for b in self.buckets.values() if b.indices]
        if not non_empty:
            raise ValueError(f"GlbBuilder '{self.name}' has no geometry!")

        bin_chunks: list[bytes] = []
        buffer_views: list[dict] = []
        accessors: list[dict] = []
        materials: list[dict] = []
        primitives: list[dict] = []

        def push_bytes(raw: bytes, target: int | None = None) -> int:
            # Align to 4 bytes
            offset = sum(len(c) for c in bin_chunks)
            pad = (4 - (offset % 4)) % 4
            if pad:
                bin_chunks.append(b"\x00" * pad)
                offset += pad
            bin_chunks.append(raw)
            bv: dict = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
            if target is not None:
                bv["target"] = target
            bv_idx = len(buffer_views)
            buffer_views.append(bv)
            return bv_idx

        total_tris = 0
        total_verts = 0

        for mat_idx, bucket in enumerate(non_empty):
            spec = MATERIAL_LIBRARY.get(bucket.mat_name, {"color": (0.8, 0.8, 0.8, 1.0), "rough": 0.6, "metal": 0.0})
            g_mat: dict = {
                "name": bucket.mat_name,
                "pbrMetallicRoughness": {
                    "baseColorFactor": list(spec["color"]),
                    "metallicFactor": spec["metal"],
                    "roughnessFactor": spec["rough"],
                },
            }
            if "emissive" in spec:
                g_mat["emissiveFactor"] = list(spec["emissive"])
            if spec.get("double"):
                g_mat["doubleSided"] = True
            if "alpha" in spec:
                g_mat["alphaMode"] = spec["alpha"]
                if spec["alpha"] == "MASK":
                    g_mat["alphaCutoff"] = 0.45
            materials.append(g_mat)

            n_verts = len(bucket.positions)
            n_idx = len(bucket.indices)
            total_verts += n_verts
            total_tris += n_idx // 3

            # Positions
            pos_bytes = bytearray()
            mn = [1e9, 1e9, 1e9]
            mx = [-1e9, -1e9, -1e9]
            for x, y, z in bucket.positions:
                pos_bytes += struct.pack("<3f", x, y, z)
                if x < mn[0]: mn[0] = x
                if y < mn[1]: mn[1] = y
                if z < mn[2]: mn[2] = z
                if x > mx[0]: mx[0] = x
                if y > mx[1]: mx[1] = y
                if z > mx[2]: mx[2] = z
            bv_pos = push_bytes(bytes(pos_bytes), 34962)
            acc_pos = len(accessors)
            accessors.append({
                "bufferView": bv_pos,
                "componentType": 5126,
                "count": n_verts,
                "type": "VEC3",
                "min": mn,
                "max": mx,
            })

            # Normals
            nor_bytes = b"".join(struct.pack("<3f", *n) for n in bucket.normals)
            bv_nor = push_bytes(nor_bytes, 34962)
            acc_nor = len(accessors)
            accessors.append({
                "bufferView": bv_nor,
                "componentType": 5126,
                "count": n_verts,
                "type": "VEC3",
            })

            # UVs
            uv_bytes = b"".join(struct.pack("<2f", u, v) for u, v in bucket.uvs)
            bv_uv = push_bytes(uv_bytes, 34962)
            acc_uv = len(accessors)
            accessors.append({
                "bufferView": bv_uv,
                "componentType": 5126,
                "count": n_verts,
                "type": "VEC2",
            })

            # Tangents (VEC4)
            tangents = bucket.compute_tangents()
            tan_bytes = b"".join(struct.pack("<4f", *t) for t in tangents)
            bv_tan = push_bytes(tan_bytes, 34962)
            acc_tan = len(accessors)
            accessors.append({
                "bufferView": bv_tan,
                "componentType": 5126,
                "count": n_verts,
                "type": "VEC4",
            })

            # Indices (UNSIGNED_INT)
            idx_bytes = b"".join(struct.pack("<I", idx) for idx in bucket.indices)
            bv_idx = push_bytes(idx_bytes, 34963)
            acc_idx = len(accessors)
            accessors.append({
                "bufferView": bv_idx,
                "componentType": 5125,
                "count": n_idx,
                "type": "SCALAR",
            })

            primitives.append({
                "attributes": {
                    "POSITION": acc_pos,
                    "NORMAL": acc_nor,
                    "TEXCOORD_0": acc_uv,
                    "TANGENT": acc_tan,
                },
                "indices": acc_idx,
                "material": mat_idx,
                "mode": 4,
            })

        bin_blob = b"".join(bin_chunks)
        bin_pad = (4 - (len(bin_blob) % 4)) % 4
        if bin_pad:
            bin_blob += b"\x00" * bin_pad

        gltf = {
            "asset": {"version": "2.0", "generator": "Solmara GlbBuilder 1.0"},
            "scene": 0,
            "scenes": [{"name": self.name, "nodes": [0]}],
            "nodes": [{"name": self.name, "mesh": 0}],
            "meshes": [{"name": self.name, "primitives": primitives}],
            "materials": materials,
            "bufferViews": buffer_views,
            "accessors": accessors,
            "buffers": [{"byteLength": len(bin_blob)}],
        }

        json_bytes = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
        json_pad = (4 - (len(json_bytes) % 4)) % 4
        if json_pad:
            json_bytes += b" " * json_pad

        total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_blob)
        header = struct.pack("<3I", 0x46546C67, 2, total_len)
        json_chunk = struct.pack("<2I", len(json_bytes), 0x4E4F534A) + json_bytes
        bin_chunk = struct.pack("<2I", len(bin_blob), 0x004E4942) + bin_blob

        out_path.write_bytes(header + json_chunk + bin_chunk)
        return {
            "path": str(out_path),
            "bytes": total_len,
            "verts": total_verts,
            "tris": total_tris,
            "materials": [b.mat_name for b in non_empty],
        }
