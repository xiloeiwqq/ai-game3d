shader_type sky;

uniform vec4 zenith : source_color = vec4(0.2, 0.4, 0.7, 1.0);
uniform vec4 horizon : source_color = vec4(0.7, 0.8, 0.9, 1.0);
uniform vec4 sun_tint : source_color = vec4(1.0, 0.9, 0.7, 1.0);
uniform bool twilight = false;
uniform bool night = false;

float sky_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float sky_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(sky_hash(i), sky_hash(i + vec2(1.0, 0.0)), f.x),
	           mix(sky_hash(i + vec2(0.0, 1.0)), sky_hash(i + vec2(1.0)), f.x), f.y);
}
void sky() {
	float altitude = max(EYEDIR.y, 0.0);
	float alignment = LIGHT0_ENABLED ? max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0) : 0.0;
	vec3 base = mix(horizon.rgb, zenith.rgb, pow(altitude, 0.55));
	float twilight_glow = pow(alignment, 5.0) * (1.0 - smoothstep(0.06, 0.60, altitude));
	if (twilight) {
		base = mix(base, sun_tint.rgb, 0.68 * twilight_glow);
	}
	vec2 p = EYEDIR.xz * 3.6 / (0.2 + altitude);
	float density = 0.54 * sky_noise(p) + 0.27 * sky_noise(p * 2.03) + 0.13 * sky_noise(p * 4.1) + 0.06 * sky_noise(p * 8.3);
	float clouds = smoothstep(0.49, 0.68, density) * smoothstep(0.015, 0.18, altitude);
	float cloud_edge = clamp((density - sky_noise(p + vec2(0.14, 0.08)) * 0.8) * 2.8, 0.0, 1.0);
	float cloud_warmth = twilight ? 0.16 + 0.52 * twilight_glow : 0.35;
	vec3 cloud_light = mix(horizon.rgb * 0.81, sun_tint.rgb, cloud_warmth + cloud_edge * 0.26);
	base = mix(base, cloud_light, clouds * (night ? 0.12 : 0.76));
	if (LIGHT0_ENABLED) {
		float disk = smoothstep(0.99978, 0.99991, alignment);
		float halo = pow(alignment, 22.0);
		base += sun_tint.rgb * (night ? 0.035 * halo + 0.72 * disk : 0.30 * halo + 2.3 * disk) * (1.0 - clouds * 0.87);
	}
	if (night && !AT_CUBEMAP_PASS) {
		vec2 star_grid = EYEDIR.xz * 220.0 / (0.55 + altitude);
		vec2 cell = floor(star_grid);
		float star = sky_hash(cell + vec2(27.1, 49.5));
		vec2 offset = vec2(sky_hash(cell), sky_hash(cell + vec2(17.5, 31.7))) * 0.5 + 0.25;
		float dot_shape = 1.0 - smoothstep(0.04, 0.17, length(fract(star_grid) - offset));
		base += vec3(0.71, 0.81, 1.0) * dot_shape * smoothstep(0.968, 1.0, star) * (1.0 - clouds) * smoothstep(0.07, 0.65, altitude);
	}
	COLOR = base;
}
