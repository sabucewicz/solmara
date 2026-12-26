#!/usr/bin/env python3
"""
Procedural Ambient Audio Generator for Solmara (Original / Solmara).
Generates 4 rich, seamlessly looping 44.1 kHz 16-bit stereo WAV files in audio/sfx/:
  1. ocean_waves_loop.wav    (12.0 s) — tropical Atlantic coastal surf & foam wash
  2. tropical_rain_loop.wav  (10.0 s) — stereo rain curtain + asphalt/palm-leaf droplets
  3. night_city_hum_loop.wav (12.0 s) — nocturnal coastal air, warm distant city hum & breeze
  4. mountain_breeze_loop.wav (12.0 s) — Sierra de Oro ridge wind & tropical canopy rustle

Uses pure Python standard library only (array, math, os, random, wave).
"""

from array import array
import math
import os
import random
import wave

SAMPLE_RATE = 44100
CHANNELS = 2
SAMPLE_WIDTH = 2  # 16-bit signed PCM
TWO_PI = 2.0 * math.pi


class PinkNoise:
    """Paul Kellet's 7-pole pink noise filter (~ -3 dB/octave)."""

    __slots__ = ("_rng", "_b0", "_b1", "_b2", "_b3", "_b4", "_b5", "_b6")

    def __init__(self, seed: int) -> None:
        self._rng = random.Random(seed)
        self._b0 = 0.0
        self._b1 = 0.0
        self._b2 = 0.0
        self._b3 = 0.0
        self._b4 = 0.0
        self._b5 = 0.0
        self._b6 = 0.0

    def next(self) -> float:
        white = self._rng.uniform(-1.0, 1.0)
        self._b0 = 0.99886 * self._b0 + white * 0.0555179
        self._b1 = 0.99332 * self._b1 + white * 0.0750759
        self._b2 = 0.96900 * self._b2 + white * 0.1538520
        self._b3 = 0.86650 * self._b3 + white * 0.3104856
        self._b4 = 0.55000 * self._b4 + white * 0.5329522
        self._b5 = -0.7616 * self._b5 - white * 0.0168980
        pink = (
            self._b0
            + self._b1
            + self._b2
            + self._b3
            + self._b4
            + self._b5
            + self._b6
            + white * 0.5362
        )
        self._b6 = white * 0.115926
        return pink * 0.11


class OnePoleLP:
    """Smooth one-pole low-pass filter."""

    __slots__ = ("_z",)

    def __init__(self) -> None:
        self._z = 0.0

    def process(self, x: float, cutoff_hz: float) -> float:
        alpha = 1.0 - math.exp(-TWO_PI * cutoff_hz / SAMPLE_RATE)
        self._z += alpha * (x - self._z)
        return self._z


class OnePoleHP:
    """DC-blocking / one-pole high-pass filter."""

    __slots__ = ("_lp",)

    def __init__(self) -> None:
        self._lp = OnePoleLP()

    def process(self, x: float, cutoff_hz: float) -> float:
        return x - self._lp.process(x, cutoff_hz)


def equal_power_loop_stitch(
    raw_l: list[float],
    raw_r: list[float],
    loop_frames: int,
    xfade_frames: int,
) -> tuple[list[float], list[float]]:
    """
    Seamlessly stitches a buffer of length (loop_frames + xfade_frames) into
    exactly loop_frames using an equal-power raised-sine/cosine crossfade.
    """
    out_l = raw_l[:loop_frames]
    out_r = raw_r[:loop_frames]
    half_pi = 0.5 * math.pi
    inv_xfade = 1.0 / float(xfade_frames)
    for i in range(xfade_frames):
        t = i * inv_xfade
        # Equal-power crossfade preserves noise energy without dipping at loop seam
        g_head = math.sin(half_pi * t)
        g_tail = math.cos(half_pi * t)
        out_l[i] = out_l[i] * g_head + raw_l[loop_frames + i] * g_tail
        out_r[i] = out_r[i] * g_head + raw_r[loop_frames + i] * g_tail
    return out_l, out_r


def remove_dc_and_normalize(
    left: list[float], right: list[float], target_peak: float
) -> tuple[list[float], list[float]]:
    """Removes any residual DC offset and scales cleanly to target_peak."""
    n = len(left)
    mean_l = sum(left) / n
    mean_r = sum(right) / n
    peak = 1e-9
    for i in range(n):
        lv = left[i] - mean_l
        rv = right[i] - mean_r
        left[i] = lv
        right[i] = rv
        a = abs(lv)
        if a > peak:
            peak = a
        b = abs(rv)
        if b > peak:
            peak = b
    gain = target_peak / peak
    for i in range(n):
        left[i] *= gain
        right[i] *= gain
    return left, right


def soft_limit(x: float) -> float:
    """Gentle tanh soft-clipper for warm analog-like headroom."""
    return math.tanh(x)


def write_stereo_wav(path: str, left: list[float], right: list[float]) -> dict:
    """Writes stereo 44.1 kHz 16-bit PCM WAV and returns diagnostic metrics."""
    n = len(left)
    pcm = array("h")
    pcm_append = pcm.append
    sum_sq = 0.0
    peak_abs = 0.0
    for i in range(n):
        lv = max(-0.999, min(0.999, left[i]))
        rv = max(-0.999, min(0.999, right[i]))
        sum_sq += lv * lv + rv * rv
        peak_abs = max(peak_abs, abs(lv), abs(rv))
        pcm_append(int(round(lv * 32767.0)))
        pcm_append(int(round(rv * 32767.0)))

    with wave.open(path, "wb") as wf:
        wf.setnchannels(CHANNELS)
        wf.setsampwidth(SAMPLE_WIDTH)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(pcm.tobytes())

    rms = math.sqrt(sum_sq / (2.0 * n))
    peak_dbfs = 20.0 * math.log10(max(peak_abs, 1e-9))
    rms_dbfs = 20.0 * math.log10(max(rms, 1e-9))
    seam_jump = max(abs(left[-1] - left[0]), abs(right[-1] - right[0]))
    return {
        "path": path,
        "frames": n,
        "duration_s": round(n / SAMPLE_RATE, 3),
        "bytes": os.path.getsize(path),
        "peak_dbfs": round(peak_dbfs, 2),
        "rms_dbfs": round(rms_dbfs, 2),
        "seam_jump": round(seam_jump, 5),
    }


def _wave_envelope(phase_0_1: float) -> tuple[float, float]:
    """
    Returns (swell_body, foam_crest) for an asymmetric coastal wave cycle in [0, 1).
    Fast build-up, rolling crest around phase 0.34, slow shimmering recede.
    """
    p = phase_0_1 % 1.0
    # Asymmetric surge shape using warped cosine
    if p < 0.34:
        u = p / 0.34
        swell = 0.5 - 0.5 * math.cos(math.pi * u)
        swell = swell ** 1.35
    else:
        u = (p - 0.34) / 0.66
        swell = 0.5 + 0.5 * math.cos(math.pi * u)
        swell = swell ** 1.65

    # Foam crest trails slightly behind peak surge (receding wash over sand)
    if 0.22 <= p <= 0.86:
        u = (p - 0.22) / 0.64
        foam = math.sin(math.pi * u) ** 1.8
    else:
        foam = 0.0

    return swell, foam


def generate_ocean_waves(out_path: str) -> dict:
    """
    12.0 s seamless stereo tropical coastal surf.
    Two primary rolling waves + softer secondary undertow with stereo shoreline travel.
    """
    duration_s = 12.0
    xfade_s = 2.0
    warmup_s = 1.0

    loop_frames = int(duration_s * SAMPLE_RATE)
    xfade_frames = int(xfade_s * SAMPLE_RATE)
    warmup_frames = int(warmup_s * SAMPLE_RATE)
    total_frames = warmup_frames + loop_frames + xfade_frames

    pink_l = PinkNoise(1011)
    pink_r = PinkNoise(2027)
    pink_c = PinkNoise(3037)  # Shared center bed for natural stereo cohesion

    # Filters per channel
    deep_lp_l1, deep_lp_l2 = OnePoleLP(), OnePoleLP()
    deep_lp_r1, deep_lp_r2 = OnePoleLP(), OnePoleLP()
    surf_lp_l, surf_lp_r = OnePoleLP(), OnePoleLP()
    surf_hp_l, surf_hp_r = OnePoleHP(), OnePoleHP()
    foam_hp_l, foam_hp_r = OnePoleHP(), OnePoleHP()
    foam_lp_l, foam_lp_r = OnePoleLP(), OnePoleLP()
    bed_lp_l, bed_lp_r = OnePoleLP(), OnePoleLP()
    dc_l, dc_r = OnePoleHP(), OnePoleHP()

    raw_l: list[float] = []
    raw_r: list[float] = []
    raw_l_append = raw_l.append
    raw_r_append = raw_r.append

    inv_sr = 1.0 / SAMPLE_RATE
    # 2 main waves per 12s (6.0s period) + 3 softer secondary ripples per 12s (4.0s period)
    main_rate = 2.0 / duration_s
    sub_rate = 3.0 / duration_s
    # Slight shoreline stereo travel (~0.32s offset between L and R wave arrival)
    lr_phase_offset = 0.32 * main_rate

    for idx in range(total_frames):
        t = (idx - warmup_frames) * inv_sr

        pl = pink_l.next()
        pr = pink_r.next()
        pc = pink_c.next()

        # Correlated stereo blend (natural open-air coastal width)
        src_l = 0.72 * pl + 0.28 * pc
        src_r = 0.72 * pr + 0.28 * pc

        # Wave envelopes (exact integer cycles over 12s)
        swell_l1, foam_l1 = _wave_envelope(t * main_rate)
        swell_r1, foam_r1 = _wave_envelope(t * main_rate - lr_phase_offset)
        swell_l2, foam_l2 = _wave_envelope(t * sub_rate + 0.19)
        swell_r2, foam_r2 = _wave_envelope(t * sub_rate + 0.11)

        swell_l = 0.76 * swell_l1 + 0.24 * swell_l2
        swell_r = 0.76 * swell_r1 + 0.24 * swell_r2
        foam_l = 0.78 * foam_l1 + 0.22 * foam_l2
        foam_r = 0.78 * foam_r1 + 0.22 * foam_r2

        # 1) Deep rolling low-frequency ocean rumble (110 Hz -> 280 Hz)
        deep_cut_l = 120.0 + 165.0 * swell_l
        deep_cut_r = 120.0 + 165.0 * swell_r
        deep_l = deep_lp_l2.process(deep_lp_l1.process(src_l, deep_cut_l), deep_cut_l)
        deep_r = deep_lp_r2.process(deep_lp_r1.process(src_r, deep_cut_r), deep_cut_r)

        # 2) Mid-band breaking surf sweep (420 Hz -> 2350 Hz at crest)
        surf_cut_l = 420.0 + 1950.0 * (swell_l ** 1.2)
        surf_cut_r = 420.0 + 1950.0 * (swell_r ** 1.2)
        surf_l = surf_hp_l.process(surf_lp_l.process(src_l, surf_cut_l), 140.0)
        surf_r = surf_hp_r.process(surf_lp_r.process(src_r, surf_cut_r), 140.0)

        # 3) Shimmering sand foam sizzle (1.9 kHz - 6.8 kHz)
        f_l = foam_lp_l.process(foam_hp_l.process(pl, 1850.0), 6800.0)
        f_r = foam_lp_r.process(foam_hp_r.process(pr, 1850.0), 6800.0)

        # 4) Constant distant sea horizon bed
        bed_l = bed_lp_l.process(src_l, 520.0)
        bed_r = bed_lp_r.process(src_r, 520.0)

        out_l = (
            deep_l * (0.95 + 1.35 * swell_l)
            + surf_l * (0.20 + 0.92 * swell_l)
            + f_l * (0.04 + 0.34 * foam_l)
            + bed_l * 0.28
        )
        out_r = (
            deep_r * (0.95 + 1.35 * swell_r)
            + surf_r * (0.20 + 0.92 * swell_r)
            + f_r * (0.04 + 0.34 * foam_r)
            + bed_r * 0.28
        )

        # Sub-28 Hz DC cleanup + soft saturation
        out_l = soft_limit(dc_l.process(out_l, 28.0) * 0.95)
        out_r = soft_limit(dc_r.process(out_r, 28.0) * 0.95)

        if idx >= warmup_frames:
            raw_l_append(out_l)
            raw_r_append(out_r)

    loop_l, loop_r = equal_power_loop_stitch(raw_l, raw_r, loop_frames, xfade_frames)
    loop_l, loop_r = remove_dc_and_normalize(loop_l, loop_r, target_peak=0.68)
    return write_stereo_wav(out_path, loop_l, loop_r)


def generate_tropical_rain(out_path: str) -> dict:
    """
    10.0 s seamless stereo tropical downpour:
    - Silky band-shaped stereo rain curtain
    - Warm low-mid rain body / wet road ambience
    - Cyclic stereo micro-droplets on asphalt and palm fronds
    """
    duration_s = 10.0
    xfade_s = 1.8
    warmup_s = 0.8

    loop_frames = int(duration_s * SAMPLE_RATE)
    xfade_frames = int(xfade_s * SAMPLE_RATE)
    warmup_frames = int(warmup_s * SAMPLE_RATE)
    total_frames = warmup_frames + loop_frames + xfade_frames

    pink_l = PinkNoise(4111)
    pink_r = PinkNoise(5227)
    pink_c = PinkNoise(6337)

    # Rain curtain & warm body filters
    body_lp_l, body_lp_r = OnePoleLP(), OnePoleLP()
    body_hp_l, body_hp_r = OnePoleHP(), OnePoleHP()
    curtain_lp_l, curtain_lp_r = OnePoleLP(), OnePoleLP()
    curtain_hp_l, curtain_hp_r = OnePoleHP(), OnePoleHP()
    air_hp_l, air_hp_r = OnePoleHP(), OnePoleHP()
    air_lp_l, air_lp_r = OnePoleLP(), OnePoleLP()
    dc_l, dc_r = OnePoleHP(), OnePoleHP()

    raw_l: list[float] = []
    raw_r: list[float] = []
    raw_l_append = raw_l.append
    raw_r_append = raw_r.append

    inv_sr = 1.0 / SAMPLE_RATE

    for idx in range(total_frames):
        t = (idx - warmup_frames) * inv_sr
        # Subtle coastal wind-driven rain sheet modulation (integer cycles over 10s)
        sheet_l = 1.0 + 0.08 * math.sin(TWO_PI * (1.0 / duration_s) * t) + 0.04 * math.sin(
            TWO_PI * (2.0 / duration_s) * t + 0.6
        )
        sheet_r = 1.0 + 0.08 * math.sin(TWO_PI * (1.0 / duration_s) * t + 0.55) + 0.04 * math.sin(
            TWO_PI * (2.0 / duration_s) * t + 1.9
        )

        pl = pink_l.next()
        pr = pink_r.next()
        pc = pink_c.next()

        src_l = 0.82 * pl + 0.18 * pc
        src_r = 0.82 * pr + 0.18 * pc

        # 1) Warm low-mid rain rumble / distant pavement wash (70 Hz - 420 Hz)
        body_l = body_hp_l.process(body_lp_l.process(src_l, 420.0), 70.0)
        body_r = body_hp_r.process(body_lp_r.process(src_r, 420.0), 70.0)

        # 2) Lush mid-high rain curtain (480 Hz - 4.4 kHz)
        curt_l = curtain_hp_l.process(curtain_lp_l.process(src_l, 4400.0), 480.0)
        curt_r = curtain_hp_r.process(curtain_lp_r.process(src_r, 4400.0), 480.0)

        # 3) Fine tropical mist spray (3.5 kHz - 9.5 kHz)
        air_l = air_lp_l.process(air_hp_l.process(pl, 3500.0), 9500.0)
        air_r = air_lp_r.process(air_hp_r.process(pr, 3500.0), 9500.0)

        mix_l = (body_l * 0.62 + curt_l * 0.78 + air_l * 0.24) * sheet_l
        mix_r = (body_r * 0.62 + curt_r * 0.78 + air_r * 0.24) * sheet_r

        mix_l = dc_l.process(mix_l, 35.0)
        mix_r = dc_r.process(mix_r, 35.0)

        if idx >= warmup_frames:
            raw_l_append(mix_l)
            raw_r_append(mix_r)

    loop_l, loop_r = equal_power_loop_stitch(raw_l, raw_r, loop_frames, xfade_frames)

    # 4) Overlay cyclic stereo droplet impacts (wraps modulo loop_frames -> exact seamless loop!)
    rng = random.Random(7451)

    # 4a) Fine crisp asphalt/puddle ticks (~220 drops/sec = 2200 drops over 10s)
    for _ in range(2200):
        start = rng.randrange(loop_frames)
        freq = rng.uniform(2100.0, 6400.0)
        decay_s = rng.uniform(0.0014, 0.0042)
        amp = rng.uniform(0.035, 0.13)
        pan = rng.uniform(0.08, 0.92)
        g_l = math.cos(0.5 * math.pi * pan) * amp
        g_r = math.sin(0.5 * math.pi * pan) * amp
        drop_len = int(decay_s * 5.0 * SAMPLE_RATE)
        w = TWO_PI * freq * inv_sr
        inv_tau = 1.0 / (decay_s * SAMPLE_RATE)
        for k in range(drop_len):
            # Subtle upward pitch chirp characteristic of water droplet bubble resonance
            env = math.exp(-k * inv_tau) * (1.0 - math.exp(-k * 0.35))
            val = math.sin(w * k * (1.0 + 0.00025 * k)) * env
            pos = (start + k) % loop_frames
            loop_l[pos] += val * g_l
            loop_r[pos] += val * g_r

    # 4b) Larger warm palm-leaf & awning plinks (~55 drops/sec = 550 drops over 10s)
    for _ in range(550):
        start = rng.randrange(loop_frames)
        freq = rng.uniform(780.0, 2150.0)
        decay_s = rng.uniform(0.005, 0.013)
        amp = rng.uniform(0.045, 0.145)
        pan = rng.uniform(0.05, 0.95)
        g_l = math.cos(0.5 * math.pi * pan) * amp
        g_r = math.sin(0.5 * math.pi * pan) * amp
        drop_len = int(decay_s * 5.0 * SAMPLE_RATE)
        w = TWO_PI * freq * inv_sr
        inv_tau = 1.0 / (decay_s * SAMPLE_RATE)
        for k in range(drop_len):
            env = math.exp(-k * inv_tau) * (1.0 - math.exp(-k * 0.18))
            val = (0.78 * math.sin(w * k) + 0.22 * math.sin(2.13 * w * k)) * env
            pos = (start + k) % loop_frames
            loop_l[pos] += val * g_l
            loop_r[pos] += val * g_r

    # Gentle soft limit + normalize
    for i in range(loop_frames):
        loop_l[i] = soft_limit(loop_l[i] * 1.15)
        loop_r[i] = soft_limit(loop_r[i] * 1.15)

    loop_l, loop_r = remove_dc_and_normalize(loop_l, loop_r, target_peak=0.62)
    return write_stereo_wav(out_path, loop_l, loop_r)


def generate_night_city_hum(out_path: str) -> dict:
    """
    12.0 s seamless stereo moody coastal night air:
    - Warm distant boulevard/urban hum
    - Gentle stereo tropical palm breeze
    - Tasteful low-volume nocturnal harmonic air pad (exact integer cycles over 12s)
    - Very faint coastal night insects/shimmer texture
    """
    duration_s = 12.0
    xfade_s = 2.0
    warmup_s = 1.0

    loop_frames = int(duration_s * SAMPLE_RATE)
    xfade_frames = int(xfade_s * SAMPLE_RATE)
    warmup_frames = int(warmup_s * SAMPLE_RATE)
    total_frames = warmup_frames + loop_frames + xfade_frames

    pink_l = PinkNoise(8089)
    pink_r = PinkNoise(9103)
    pink_c = PinkNoise(9907)

    hum_lp_l1, hum_lp_l2 = OnePoleLP(), OnePoleLP()
    hum_lp_r1, hum_lp_r2 = OnePoleLP(), OnePoleLP()
    hum_hp_l, hum_hp_r = OnePoleHP(), OnePoleHP()
    breeze_lp_l, breeze_lp_r = OnePoleLP(), OnePoleLP()
    breeze_hp_l, breeze_hp_r = OnePoleHP(), OnePoleHP()
    dc_l, dc_r = OnePoleHP(), OnePoleHP()

    raw_l: list[float] = []
    raw_r: list[float] = []
    raw_l_append = raw_l.append
    raw_r_append = raw_r.append

    inv_sr = 1.0 / SAMPLE_RATE

    # Noise bed (warm urban air + tropical palm breeze)
    for idx in range(total_frames):
        t = (idx - warmup_frames) * inv_sr
        pl = pink_l.next()
        pr = pink_r.next()
        pc = pink_c.next()

        src_l = 0.68 * pl + 0.32 * pc
        src_r = 0.68 * pr + 0.32 * pc

        # 1) Distant coastal city warmth (52 Hz - 310 Hz)
        hum_l = hum_hp_l.process(hum_lp_l2.process(hum_lp_l1.process(src_l, 310.0), 310.0), 52.0)
        hum_r = hum_hp_r.process(hum_lp_r2.process(hum_lp_r1.process(src_r, 310.0), 310.0), 52.0)

        # 2) Soft tropical night breeze sweeping palms (520 Hz - 1650 Hz, slow stereo drift)
        gust_l = 0.55 + 0.45 * math.sin(TWO_PI * (1.0 / duration_s) * t + 0.3)
        gust_r = 0.55 + 0.45 * math.sin(TWO_PI * (1.0 / duration_s) * t + 1.85)
        br_l = breeze_hp_l.process(breeze_lp_l.process(pl, 1450.0 + 400.0 * gust_l), 520.0)
        br_r = breeze_hp_r.process(breeze_lp_r.process(pr, 1450.0 + 400.0 * gust_r), 520.0)

        out_l = dc_l.process(hum_l * 0.92 + br_l * (0.14 * gust_l), 32.0)
        out_r = dc_r.process(hum_r * 0.92 + br_r * (0.14 * gust_r), 32.0)

        if idx >= warmup_frames:
            raw_l_append(out_l)
            raw_r_append(out_r)

    loop_l, loop_r = equal_power_loop_stitch(raw_l, raw_r, loop_frames, xfade_frames)

    # 3) Add exact-cycle nocturnal harmonic breeze pad & whisper-quiet coastal crickets
    # Every frequency is an exact integer multiple of (1 / 12.0 Hz) -> zero phase discontinuity!
    # Warm Dmaj9/6 voicings: ~73.33 Hz (D2), 110.0 Hz (A2), 165.0 Hz (E3), 185.0 Hz (F#3), 247.5 Hz (B3)
    pad_voices = [
        # (cycles_per_12s, amp, pan_l, pan_r, lfo_cycles, lfo_phase)
        (880, 0.042, 0.92, 0.88, 1, 0.0),      # 73.33 Hz warm low anchor
        (1320, 0.032, 0.82, 0.96, 1, 1.4),     # 110.00 Hz warm fifth
        (1980, 0.020, 0.96, 0.62, 2, 0.7),     # 165.00 Hz airy ninth
        (2220, 0.014, 0.58, 0.95, 1, 2.8),     # 185.00 Hz soft major third
        (2970, 0.009, 0.85, 0.55, 2, 4.1),     # 247.50 Hz distant neon shimmer
    ]

    # Precompute angular speeds
    inv_loop = 1.0 / float(loop_frames)
    voice_params = [
        (TWO_PI * cyc * inv_loop, amp, pl, pr, TWO_PI * lfo * inv_loop, ph)
        for (cyc, amp, pl, pr, lfo, ph) in pad_voices
    ]

    # Distant coastal night cricket shimmer (exact cycles: carrier 4180 Hz -> 50160 cyc/12s, chirp pulse)
    c1_w = TWO_PI * 50160 * inv_loop       # 4180 Hz
    c2_w = TWO_PI * 52920 * inv_loop       # 4410 Hz
    chirp_pulse_w = TWO_PI * 240 * inv_loop  # 20 Hz trills
    chirp_gate1_w = TWO_PI * 5 * inv_loop    # 5 gentle swells per 12s (left-ish)
    chirp_gate2_w = TWO_PI * 4 * inv_loop    # 4 gentle swells per 12s (right-ish)

    for i in range(loop_frames):
        pad_l = 0.0
        pad_r = 0.0
        for w, amp, gl, gr, lfo_w, ph in voice_params:
            breath = 0.62 + 0.38 * math.sin(lfo_w * i + ph)
            s = math.sin(w * i) * amp * breath
            pad_l += s * gl
            pad_r += s * gr

        # Very delicate tropical night cricket air (barely-there nocturnal warmth)
        trill = 0.5 + 0.5 * math.sin(chirp_pulse_w * i)
        g1 = max(0.0, math.sin(chirp_gate1_w * i + 0.4)) ** 3.0
        g2 = max(0.0, math.sin(chirp_gate2_w * i + 2.3)) ** 3.0
        crick_l = math.sin(c1_w * i) * trill * g1 * 0.0065 + math.sin(c2_w * i) * trill * g2 * 0.0020
        crick_r = math.sin(c1_w * i) * trill * g1 * 0.0022 + math.sin(c2_w * i) * trill * g2 * 0.0060

        loop_l[i] = soft_limit((loop_l[i] + pad_l + crick_l) * 1.1)
        loop_r[i] = soft_limit((loop_r[i] + pad_r + crick_r) * 1.1)

    loop_l, loop_r = remove_dc_and_normalize(loop_l, loop_r, target_peak=0.48)
    return write_stereo_wav(out_path, loop_l, loop_r)


def generate_mountain_breeze(out_path: str) -> dict:
    """
    12.0 s seamless stereo open-air tropical mountain ridge breeze (Sierra de Oro).
    - Wide stereophonic slow mountain wind gusts sweeping across ridges
    - Warm low-mid air pressure swell (90 Hz - 420 Hz)
    - Soft rustling pine/tropical cloud-forest foliage shimmer (900 Hz - 3.6 kHz)
    """
    duration_s = 12.0
    xfade_s = 2.0
    warmup_s = 1.0

    loop_frames = int(duration_s * SAMPLE_RATE)
    xfade_frames = int(xfade_s * SAMPLE_RATE)
    warmup_frames = int(warmup_s * SAMPLE_RATE)
    total_frames = warmup_frames + loop_frames + xfade_frames

    pink_l = PinkNoise(11213)
    pink_r = PinkNoise(12347)
    pink_c = PinkNoise(13451)

    air_lp_l1, air_lp_l2 = OnePoleLP(), OnePoleLP()
    air_lp_r1, air_lp_r2 = OnePoleLP(), OnePoleLP()
    air_hp_l, air_hp_r = OnePoleHP(), OnePoleHP()

    gust_lp_l, gust_lp_r = OnePoleLP(), OnePoleLP()
    gust_hp_l, gust_hp_r = OnePoleHP(), OnePoleHP()

    leaf_lp_l, leaf_lp_r = OnePoleLP(), OnePoleLP()
    leaf_hp_l, leaf_hp_r = OnePoleHP(), OnePoleHP()

    dc_l, dc_r = OnePoleHP(), OnePoleHP()

    raw_l: list[float] = []
    raw_r: list[float] = []
    raw_l_append = raw_l.append
    raw_r_append = raw_r.append

    inv_sr = 1.0 / SAMPLE_RATE
    # Exact integer cycles over 12s for seamless looping
    w1 = TWO_PI * (1.0 / duration_s)
    w2 = TWO_PI * (2.0 / duration_s)
    w3 = TWO_PI * (3.0 / duration_s)

    for idx in range(total_frames):
        t = (idx - warmup_frames) * inv_sr
        pl = pink_l.next()
        pr = pink_r.next()
        pc = pink_c.next()

        src_l = 0.76 * pl + 0.24 * pc
        src_r = 0.76 * pr + 0.24 * pc

        # Sweeping ridge gusts (phase-offset L/R for spatial movement across mountain ridge)
        gust_l = (
            0.52
            + 0.28 * math.sin(w1 * t + 0.2)
            + 0.14 * math.sin(w2 * t + 1.1)
            + 0.06 * math.sin(w3 * t + 2.4)
        )
        gust_r = (
            0.52
            + 0.28 * math.sin(w1 * t + 1.35)
            + 0.14 * math.sin(w2 * t + 2.5)
            + 0.06 * math.sin(w3 * t + 0.7)
        )

        # 1) Open-air low mountain pressure bed (75 Hz - 340 Hz)
        air_cut_l = 180.0 + 180.0 * gust_l
        air_cut_r = 180.0 + 180.0 * gust_r
        air_l = air_hp_l.process(air_lp_l2.process(air_lp_l1.process(src_l, air_cut_l), air_cut_l), 72.0)
        air_r = air_hp_r.process(air_lp_r2.process(air_lp_r1.process(src_r, air_cut_r), air_cut_r), 72.0)

        # 2) Silky mid-band ridge wind breath (320 Hz -> 1450 Hz)
        mid_cut_l = 480.0 + 960.0 * (gust_l ** 1.2)
        mid_cut_r = 480.0 + 960.0 * (gust_r ** 1.2)
        mid_l = gust_hp_l.process(gust_lp_l.process(src_l, mid_cut_l), 280.0)
        mid_r = gust_hp_r.process(gust_lp_r.process(src_r, mid_cut_r), 280.0)

        # 3) High canopy rustle shimmer (1.2 kHz - 4.2 kHz)
        leaf_l = leaf_lp_l.process(leaf_hp_l.process(pl, 1200.0), 4200.0)
        leaf_r = leaf_lp_r.process(leaf_hp_r.process(pr, 1200.0), 4200.0)

        out_l = (
            air_l * (0.70 + 0.55 * gust_l)
            + mid_l * (0.35 + 0.65 * gust_l)
            + leaf_l * (0.06 + 0.24 * (gust_l ** 1.6))
        )
        out_r = (
            air_r * (0.70 + 0.55 * gust_r)
            + mid_r * (0.35 + 0.65 * gust_r)
            + leaf_r * (0.06 + 0.24 * (gust_r ** 1.6))
        )

        out_l = soft_limit(dc_l.process(out_l, 32.0) * 1.05)
        out_r = soft_limit(dc_r.process(out_r, 32.0) * 1.05)

        if idx >= warmup_frames:
            raw_l_append(out_l)
            raw_r_append(out_r)

    loop_l, loop_r = equal_power_loop_stitch(raw_l, raw_r, loop_frames, xfade_frames)
    loop_l, loop_r = remove_dc_and_normalize(loop_l, loop_r, target_peak=0.52)
    return write_stereo_wav(out_path, loop_l, loop_r)


def main() -> None:
    script_dir = os.path.dirname(os.path.abspath(__file__))
    sfx_dir = os.path.join(script_dir, "sfx")
    os.makedirs(sfx_dir, exist_ok=True)

    jobs = [
        ("ocean_waves_loop.wav", generate_ocean_waves),
        ("tropical_rain_loop.wav", generate_tropical_rain),
        ("night_city_hum_loop.wav", generate_night_city_hum),
        ("mountain_breeze_loop.wav", generate_mountain_breeze),
    ]

    print("Generating Solmara procedural stereo ambient loops (44.1 kHz, 16-bit PCM)...")
    for filename, generator in jobs:
        out_path = os.path.join(sfx_dir, filename)
        info = generator(out_path)
        print(
            f"  [OK] {filename}: {info['duration_s']}s | {info['bytes']:,} bytes | "
            f"peak {info['peak_dbfs']} dBFS | RMS {info['rms_dbfs']} dBFS | "
            f"seam delta {info['seam_jump']}"
        )


if __name__ == "__main__":
    main()
