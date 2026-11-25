shader_type spatial;

uniform vec4 tint : source_color = vec4(1.0);
uniform int surface = 0;
varying vec3 world_point;

float hash3(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec3 j = vec3(1.0, 0.0, 0.0);
	return mix(mix(mix(hash3(cell), hash3(cell + j.xyy), f.x),
	               mix(hash3(cell + j.yxy), hash3(cell + j.xxy), f.x), f.y),
	           mix(mix(hash3(cell + j.yyx), hash3(cell + j.xyx), f.x),
	               mix(hash3(cell + j.yxx), hash3(cell + vec3(1.0)), f.x), f.y), f.z);
}

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 p = world_point;
	float grain = noise3(p * 2.8);
	float variation = 0.76 + 0.35 * noise3(p * 0.3) + 0.15 * grain;
	float rough = 0.86;
	float metal = 0.0;
	if (surface == 1) {
		float rings = sin(p.x * 9.0 + p.y * 4.0 + 7.0 * noise3(p * 0.32));
		variation = 0.84 + 0.16 * rings + 0.09 * grain;
		rough = 0.68;
	} else if (surface == 2) {
		variation = 0.92 + 0.12 * grain;
		metal = 0.78;
		rough = 0.29 + 0.12 * grain;
	} else if (surface == 3) {
		float u = p.x * 1.7 + p.z + TIME * 1.15;
		float v = p.z * 2.4 - p.x * 0.5 - TIME * 0.83;
		float fade = exp(-length(fwidth(p)) * 1.4);
		variation = 0.94 + 0.12 * (sin(u) + sin(v)) * fade;
		NORMAL = normalize(NORMAL + (mat3(VIEW_MATRIX) * vec3(cos(u), 0.0, cos(v))) * 0.12 * fade);
		rough = 0.14;
	} else if (surface == 4) {
		variation = 0.98 + 0.04 * grain;
		rough = 0.65;
	}
	ALBEDO = tint.rgb * variation;
	METALLIC = metal;
	ROUGHNESS = rough;
}
