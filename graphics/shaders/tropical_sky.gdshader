shader_type sky;

// Solmara — Physically-inspired Coastal Tropical Sky (Godot 4.8 Forward+)
// Driven by LIGHT0_DIRECTION (Sun) and LIGHT1_DIRECTION (Moon), with animated
// multi-layer cumulus & wispy cirrus clouds, Mie sunset scattering, twinkling
// stars, cratered moon, and coastal neon horizon bounce.

global uniform float solmara_wind;

uniform float sunset_glow : hint_range(0.0, 2.0) = 1.0;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.42;
uniform float storm_darkness : hint_range(0.0, 1.0) = 0.0;
uniform float city_horizon_glow : hint_range(0.0, 2.0) = 0.75;
uniform float star_visibility : hint_range(0.0, 1.0) = 0.25;
uniform float cloud_speed : hint_range(0.0, 0.15) = 0.012;
uniform float sun_disc_scale : hint_range(0.5, 3.0) = 1.15;
uniform float moon_disc_scale : hint_range(0.5, 3.0) = 1.0;
uniform vec3 city_neon_color_a : source_color = vec3(1.0, 0.20, 0.52);
uniform vec3 city_neon_color_b : source_color = vec3(0.08, 0.82, 0.94);
uniform bool use_explicit_celestial_dirs = false;
uniform vec3 explicit_sun_dir = vec3(0.684, 0.143, -0.716);
uniform vec3 explicit_moon_dir = vec3(0.54, 0.53, -0.65);

float hash21_int(ivec2 p) {
	uvec2 q = uvec2(p) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	return float(n & 0x00FFFFFFu) / 16777216.0;
}

vec3 hash33_int(ivec3 p) {
	uvec3 q = uvec3(p) * uvec3(1597334677u, 3812015801u, 2798796415u);
	q = (q.x ^ q.y ^ q.z) * uvec3(1597334677u, 3812015801u, 2798796415u);
	q = (q ^ (q >> 16u)) * 2246822519u;
	return vec3(q & uvec3(0x00FFFFFFu)) / 16777216.0;
}

float value_noise(vec2 p) {
	vec2 fl = floor(p);
	ivec2 i = ivec2(fl);
	vec2 f = p - fl;
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21_int(i);
	float b = hash21_int(i + ivec2(1, 0));
	float c = hash21_int(i + ivec2(0, 1));
	float d = hash21_int(i + ivec2(1, 1));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm_clouds(vec2 p, int octaves) {
	vec2 q = p;
	float value = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 6; i++) {
		if (i >= octaves) {
			break;
		}
		value += amp * value_noise(q);
		q = rot * q * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return value;
}

vec3 compute_stars(vec3 dir, float vis) {
	if (vis <= 0.01 || dir.y <= 0.015) {
		return vec3(0.0);
	}
	vec3 total = vec3(0.0);

	// Layer 1: Crisp bright primary stars
	vec3 p1 = dir * 185.0;
	vec3 id1 = floor(p1);
	vec3 f1 = p1 - id1 - 0.5;
	vec3 r1 = hash33_int(ivec3(id1));
	if (r1.x > 0.892) {
		vec3 offset1 = (r1 - 0.5) * 0.56;
		float d1 = length(f1 - offset1);
		float size1 = mix(0.06, 0.145, r1.y);
		float star1 = smoothstep(size1, 0.0, d1);
		float twinkle1 = 0.74 + 0.26 * sin(TIME * (1.8 + r1.z * 3.8) + r1.x * 90.0);
		vec3 tint1 = mix(vec3(0.76, 0.88, 1.0), vec3(1.0, 0.92, 0.74), r1.z);
		total += tint1 * star1 * star1 * twinkle1 * 4.2;
	}

	// Layer 2: Rich background starfield
	vec3 p2 = dir * 330.0 + vec3(13.7, 29.1, 7.3);
	vec3 id2 = floor(p2);
	vec3 f2 = p2 - id2 - 0.5;
	vec3 r2 = hash33_int(ivec3(id2));
	if (r2.x > 0.880) {
		vec3 offset2 = (r2 - 0.5) * 0.54;
		float d2 = length(f2 - offset2);
		float star2 = smoothstep(0.12, 0.0, d2);
		float twinkle2 = 0.78 + 0.22 * sin(TIME * (2.5 + r2.y * 4.0) + r2.z * 120.0);
		vec3 tint2 = mix(vec3(0.74, 0.86, 1.0), vec3(1.0, 0.95, 0.86), r2.y);
		total += tint2 * star2 * twinkle2 * 2.1;
	}

	float horizon_fade = smoothstep(0.03, 0.22, dir.y);
	return total * vis * horizon_fade;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = dir.y;
	float up = max(elev, 0.0);

	vec3 sun_dir = use_explicit_celestial_dirs
		? normalize(explicit_sun_dir)
		: (LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(explicit_sun_dir));
	vec3 moon_dir = use_explicit_celestial_dirs
		? normalize(explicit_moon_dir)
		: (LIGHT1_ENABLED ? normalize(LIGHT1_DIRECTION) : normalize(explicit_moon_dir));

	float sun_y = sun_dir.y;
	float day_w = smoothstep(-0.06, 0.30, sun_y);
	float sunset_w = smoothstep(-0.14, 0.05, sun_y) * (1.0 - smoothstep(0.12, 0.40, sun_y)) * sunset_glow;
	float twilight_w = smoothstep(-0.24, -0.02, sun_y) * (1.0 - smoothstep(0.04, 0.22, sun_y));
	float night_w = 1.0 - smoothstep(-0.16, 0.06, sun_y);
	float storm = clamp(storm_darkness, 0.0, 1.0);

	// 1. Base Rayleigh atmospheric gradient (Day / Sunset / Twilight / Night)
	float zen_t = pow(up, 0.52);
	float mid_t = pow(up, 0.28);

	vec3 day_zenith = vec3(0.075, 0.27, 0.68);
	vec3 day_mid = vec3(0.24, 0.56, 0.86);
	vec3 day_horizon = vec3(0.70, 0.85, 0.93);
	vec3 col_day = mix(day_horizon, mix(day_mid, day_zenith, zen_t), mid_t);

	vec3 sunset_zenith = vec3(0.032, 0.038, 0.175);
	vec3 sunset_mid = vec3(0.48, 0.12, 0.27);
	vec3 sunset_horizon = vec3(1.22, 0.37, 0.085);
	vec3 col_sunset = mix(sunset_horizon, mix(sunset_mid, sunset_zenith, pow(up, 0.52)), pow(up, 0.28));

	vec3 twi_zenith = vec3(0.014, 0.020, 0.082);
	vec3 twi_mid = vec3(0.12, 0.065, 0.19);
	vec3 twi_horizon = vec3(0.45, 0.14, 0.18);
	vec3 col_twilight = mix(twi_horizon, mix(twi_mid, twi_zenith, zen_t), pow(up, 0.28));

	// Deep velvety tropical midnight indigo sky (neo-noir contrast for stars & neons)
	vec3 night_zenith = vec3(0.004, 0.009, 0.028);
	vec3 night_horizon = vec3(0.015, 0.030, 0.064);
	vec3 col_night = mix(night_horizon, night_zenith, pow(up, 0.44));

	vec3 sky_col = mix(col_night, col_day, day_w);
	sky_col = mix(sky_col, col_twilight, clamp(twilight_w * 0.85, 0.0, 1.0));
	sky_col = mix(sky_col, col_sunset, clamp(sunset_w * 0.95, 0.0, 1.0));

	// 2. Azimuthal Mie Sunset Glow & Belt of Venus
	float sun_cos = dot(dir, sun_dir);
	float sun_fwd = max(sun_cos, 0.0);
	float horizon_band = exp(-up * 5.8);
	float sun_visible_band = smoothstep(-0.18, 0.08, sun_y);

	float mie_broad = pow(sun_fwd, 6.0) * 0.42;
	float mie_tight = pow(sun_fwd, 40.0) * 0.95;
	vec3 mie_tint = mix(vec3(1.18, 0.36, 0.09), vec3(1.05, 0.92, 0.72), smoothstep(0.08, 0.34, sun_y));
	sky_col += mie_tint * (mie_broad * horizon_band + mie_tight * exp(-up * 2.2)) * sun_visible_band * (1.0 - storm * 0.84) * mix(0.65, 1.25, clamp(sunset_w, 0.0, 1.0));

	// Soft warm-rose glow opposite the sun during sunset (Belt of Venus)
	float anti_sun = pow(max(-sun_cos, 0.0), 2.2) * exp(-up * 5.2);
	sky_col += vec3(0.34, 0.15, 0.32) * anti_sun * clamp(sunset_w, 0.0, 1.0) * (1.0 - storm * 0.75);

	// Tropical storm darkening / humid atmospheric overcast (deep brooding indigo at night)
	vec3 storm_zenith = mix(vec3(0.007, 0.011, 0.024), vec3(0.14, 0.17, 0.23), day_w);
	vec3 storm_horizon = mix(vec3(0.016, 0.026, 0.046), vec3(0.24, 0.27, 0.32), day_w);
	vec3 storm_sky = mix(storm_horizon, storm_zenith, pow(up, 0.48));
	sky_col = mix(sky_col, storm_sky, storm * 0.82);

	// 3. Stars (before clouds so clouds occlude stars cleanly)
	if (!AT_CUBEMAP_PASS && star_visibility > 0.02) {
		float moon_glare = pow(max(dot(dir, moon_dir), 0.0), 12.0);
		float eff_star_vis = star_visibility * (1.0 - storm * 0.92) * (1.0 - moon_glare * 0.75);
		sky_col += compute_stars(dir, eff_star_vis);
	}

	// 4. Sun Disc & Soft Corona
	float sun_above = smoothstep(-0.025, 0.012, elev) * smoothstep(-0.08, 0.02, sun_y);
	if (sun_above > 0.001 && storm < 0.95) {
		float sun_ang = acos(clamp(sun_cos, -1.0, 1.0));
		float disc_radius = 0.0145 * sun_disc_scale;
		float disc = 1.0 - smoothstep(disc_radius * 0.72, disc_radius * 1.05, sun_ang);
		float corona = exp(-sun_ang * 14.0) * 0.85 + exp(-sun_ang * 42.0) * 1.6;
		vec3 sun_core_col = mix(vec3(1.0, 0.52, 0.20), vec3(1.0, 0.96, 0.88), smoothstep(0.03, 0.28, sun_y));
		float sun_atten = sun_above * (1.0 - storm * 0.90);
		sky_col += sun_core_col * (disc * 9.0 + corona * 1.35) * sun_atten;
	}

	// 5. Moon Disc + Lunar Surface Shading + Silver-Blue Halo
	float moon_above = smoothstep(-0.02, 0.02, elev) * smoothstep(-0.06, 0.08, moon_dir.y);
	if (moon_above > 0.001 && night_w > 0.05) {
		float moon_cos = dot(dir, moon_dir);
		float moon_ang = acos(clamp(moon_cos, -1.0, 1.0));
		float m_rad = 0.0175 * moon_disc_scale;
		float m_halo = exp(-moon_ang * 9.0) * 0.16 + exp(-moon_ang * 28.0) * 0.35;
		float moon_atten = moon_above * smoothstep(0.05, 0.55, night_w) * (1.0 - storm * 0.82);
		sky_col += vec3(0.45, 0.62, 0.92) * m_halo * moon_atten;

		if (moon_ang < m_rad * 1.15) {
			float m_disc = 1.0 - smoothstep(m_rad * 0.86, m_rad * 1.04, moon_ang);
			vec3 m_ref = abs(moon_dir.y) > 0.98 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
			vec3 m_right = normalize(cross(m_ref, moon_dir));
			vec3 m_up = normalize(cross(moon_dir, m_right));
			vec2 m_uv = vec2(dot(dir - moon_dir, m_right), dot(dir - moon_dir, m_up)) / max(m_rad, 0.001);
			float r2 = clamp(dot(m_uv, m_uv), 0.0, 1.0);
			float m_z = sqrt(max(0.0, 1.0 - r2));
			vec3 m_norm = normalize(vec3(m_uv, m_z));
			// Subtle lunar maria & gibbous/crescent lighting
			float maria = value_noise(m_uv * 3.4 + vec2(4.2, 1.9)) * 0.65 + value_noise(m_uv * 7.8) * 0.35;
			float phase = smoothstep(-0.22, 0.38, dot(m_norm, normalize(vec3(0.68, 0.25, 0.68))));
			vec3 moon_surface = mix(vec3(0.68, 0.76, 0.88), vec3(0.96, 0.98, 1.0), maria);
			sky_col = mix(sky_col, moon_surface * (0.14 + 2.25 * phase), m_disc * moon_atten);
		}
	}

	// 6. Layered Animated Clouds (High Wispy Cirrus + Volumetric-Feel Tropical Cumulus)
	if (elev > -0.015) {
		float wind_scale = mix(0.6, 2.2, clamp(solmara_wind, 0.0, 1.0));
		vec2 drift = vec2(-0.85, 0.45) * TIME * cloud_speed * wind_scale;
		// Smooth curved sky dome projection avoiding horizon singularity
		vec2 dome_uv = dir.xz / (up + 0.165);
		float horizon_mask = smoothstep(-0.005, 0.15, elev);
		int cum_oct = AT_CUBEMAP_PASS ? 3 : 5;
		int cir_oct = AT_CUBEMAP_PASS ? 2 : 4;

		// 6a. High Wispy Cirrus Layer
		vec2 cir_uv = dome_uv * vec2(0.42, 0.28) + drift * 0.65;
		float warp = value_noise(cir_uv * 1.4 + vec2(3.1, 7.4));
		float cirrus_n = fbm_clouds(cir_uv + vec2(warp * 0.65, -warp * 0.35), cir_oct);
		float cirrus_mask = smoothstep(0.56 - storm * 0.12, 0.84, cirrus_n) * horizon_mask * (0.35 + 0.65 * cloud_coverage);

		vec3 cirrus_day = vec3(0.95, 0.97, 1.0);
		vec3 cirrus_sunset = vec3(1.35, 0.56, 0.36);
		vec3 cirrus_night = vec3(0.11, 0.16, 0.27);
		vec3 cirrus_col = mix(cirrus_night, cirrus_day, day_w);
		cirrus_col = mix(cirrus_col, cirrus_sunset, clamp(sunset_w * 1.1 + twilight_w * 0.55, 0.0, 1.0));
		cirrus_col = mix(cirrus_col, storm_horizon * 1.25, storm * 0.72);
		sky_col = mix(sky_col, cirrus_col, cirrus_mask * 0.52);

		// 6b. Lower Tropical Cumulus Deck
		float eff_cov = clamp(cloud_coverage + storm * 0.40, 0.0, 0.96);
		if (eff_cov > 0.02) {
			vec2 cum_uv = dome_uv * 0.95 + drift * 1.25;
			float n_base = fbm_clouds(cum_uv, cum_oct);
			float n_detail = value_noise(cum_uv * 3.4 - drift * 0.7);
			float raw_c = n_base * 0.80 + n_detail * 0.20;
			float thresh = mix(0.68, 0.28, eff_cov);
			float cloud_dens = smoothstep(thresh, thresh + 0.22, raw_c) * horizon_mask;

			if (cloud_dens > 0.002) {
				// Directional lighting approximation toward active key celestial body
				vec3 key_dir = (day_w + sunset_w > 0.15) ? sun_dir : moon_dir;
				vec2 light_step = key_dir.xz * 0.18;
				float n_lit = fbm_clouds(cum_uv + light_step, AT_CUBEMAP_PASS ? 2 : 3);
				float self_shadow = clamp((raw_c - n_lit) * 3.4 + 0.48, 0.0, 1.0);
				float edge_rim = pow(1.0 - cloud_dens, 1.5);
				float fwd_scatter = pow(max(dot(dir, key_dir), 0.0), 4.0);

				// Day cloud palette
				vec3 c_day_lit = vec3(1.0, 0.98, 0.95);
				vec3 c_day_dark = vec3(0.42, 0.52, 0.66);
				vec3 c_day = mix(c_day_dark, c_day_lit, self_shadow);

				// Sunset cloud palette: glowing golden-amber undersides + deep violet backs
				vec3 c_sun_lit = vec3(1.52, 0.56, 0.16) + vec3(0.50, 0.18, 0.05) * fwd_scatter;
				vec3 c_sun_mid = vec3(0.68, 0.21, 0.34);
				vec3 c_sun_dark = vec3(0.09, 0.07, 0.20);
				vec3 c_sun = mix(c_sun_dark, mix(c_sun_mid, c_sun_lit, self_shadow), clamp(self_shadow * 0.84 + edge_rim * 0.52, 0.0, 1.0));

				// Night cloud palette: dark midnight core + subtle silver-blue moonlight rim
				vec3 c_night_dark = vec3(0.009, 0.015, 0.034);
				vec3 c_night_rim = vec3(0.15, 0.24, 0.40) * (0.40 + 0.85 * fwd_scatter);
				vec3 c_night = mix(c_night_dark, c_night_rim, clamp(self_shadow * 0.50 + edge_rim * 0.60, 0.0, 1.0));

				vec3 cloud_col = mix(c_night, c_day, day_w);
				cloud_col = mix(cloud_col, c_sun, clamp(sunset_w * 1.15 + twilight_w * 0.45, 0.0, 1.0));

				// Storm cloud brooding deck
				vec3 storm_cloud = mix(vec3(0.012, 0.019, 0.034), vec3(0.20, 0.23, 0.28), day_w * 0.75 + self_shadow * 0.25);
				cloud_col = mix(cloud_col, storm_cloud, storm * 0.82);

				// Localized city neon under-glow strictly toward coastal city skyline (-X)
				float city_side = smoothstep(0.15, -0.78, dir.x);
				vec3 neon_under = mix(city_neon_color_b * 0.65, city_neon_color_a, 0.58 + 0.42 * sin(dir.z * 2.2 + 0.6));
				cloud_col += neon_under * 0.048 * city_horizon_glow * night_w * city_side * (1.0 - self_shadow * 0.5);

				// Blend clouds seamlessly into coastal horizon haze
				float dist_haze = smoothstep(0.0, 0.22, elev);
				cloud_col = mix(sky_col, cloud_col, dist_haze);
				sky_col = mix(sky_col, cloud_col, cloud_dens * mix(0.84, 0.95, storm));
			}
		}
	}

	// 7. Localized Coastal Neon Horizon Bounce (subtle toward city -X, zero flat cyan strip over ocean)
	float neon_band = exp(-abs(elev) * 14.0);
	float city_azimuth = smoothstep(0.20, -0.72, dir.x);
	float neon_mix = 0.55 + 0.45 * sin(dir.z * 2.4 + 1.1);
	vec3 neon_haze = mix(city_neon_color_b * 0.55, city_neon_color_a * 0.85, neon_mix);
	float neon_strength = city_horizon_glow * (night_w * 0.85 + twilight_w * 0.35)
		* (0.10 + 0.90 * city_azimuth) * (1.0 - storm * 0.72);
	sky_col += neon_haze * neon_band * neon_strength * 0.14;

	// 8. Smooth Ground / Ocean Nadir Hemisphere (eliminates harsh horizon seams in SSR/SDFGI)
	if (elev < 0.0) {
		float nadir_t = smoothstep(0.0, -0.32, elev);
		vec3 gnd_day = vec3(0.08, 0.22, 0.28);
		vec3 gnd_sunset = vec3(0.16, 0.11, 0.14);
		vec3 gnd_night = vec3(0.008, 0.014, 0.030) + neon_haze * 0.015 * city_horizon_glow * (1.0 - storm * 0.5);
		vec3 ground_col = mix(gnd_night, gnd_day, day_w);
		ground_col = mix(ground_col, gnd_sunset, clamp(sunset_w + twilight_w * 0.5, 0.0, 1.0));
		ground_col = mix(ground_col, vec3(0.014, 0.020, 0.030), storm * 0.65);
		sky_col = mix(sky_col, ground_col, nadir_t);
	}

	COLOR = max(sky_col, vec3(0.0));
}
