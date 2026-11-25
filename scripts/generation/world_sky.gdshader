shader_type sky;

uniform vec4 zenith : source_color = vec4(0.2, 0.4, 0.7, 1.0);
uniform vec4 horizon : source_color = vec4(0.7, 0.8, 0.9, 1.0);
uniform vec4 sun_tint : source_color = vec4(1.0, 0.9, 0.7, 1.0);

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
	vec3 base = mix(horizon.rgb, zenith.rgb, pow(altitude, 0.55));
	vec2 p = EYEDIR.xz * 2.5 / (0.16 + altitude);
	float density = 0.56 * sky_noise(p) + 0.29 * sky_noise(p * 2.03) + 0.15 * sky_noise(p * 4.1);
	float clouds = smoothstep(0.46, 0.72, density) * smoothstep(0.0, 0.18, altitude);
	vec3 cloud_light = mix(horizon.rgb, sun_tint.rgb, 0.48);
	base = mix(base, cloud_light, clouds * 0.76);
	if (LIGHT0_ENABLED) {
		float alignment = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		base += sun_tint.rgb * (0.34 * pow(alignment, 30.0) + 2.6 * smoothstep(0.99978, 0.99991, alignment)) * (1.0 - clouds * 0.8);
	}
	COLOR = base;
}
