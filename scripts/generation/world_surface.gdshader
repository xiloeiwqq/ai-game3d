shader_type spatial;

uniform vec4 tint : source_color = vec4(1.0);
uniform int surface = 0;
uniform bool masonry = false;
uniform bool ground = false;
uniform bool use_ground_texture = false;
uniform sampler2D ground_texture : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world_point;
varying vec3 world_normal;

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

vec3 brick(vec2 p, vec2 scale, float mortar, float seed) {
	vec2 q = p / scale;
	q.x += floor(q.y) * 0.5;
	vec2 edge = min(fract(q), 1.0 - fract(q));
	float gap = min(edge.x * scale.x, edge.y * scale.y);
	float aa = min(max(fwidth(gap), 0.001), mortar);
	float fade = 1.0 - smoothstep(0.19, 0.7, max(length(dFdx(q)), length(dFdy(q))));
	float face = mix(1.0, smoothstep(mortar - aa, mortar + aa, gap), fade);
	return vec3(face, mix(0.5, hash3(vec3(floor(q), seed)), fade), gap);
}

vec3 relief_normal(vec3 n, vec3 position, float height) {
	vec3 tx = dFdx(position);
	vec3 ty = dFdy(position);
	vec3 across = cross(ty, n);
	vec3 along = cross(n, tx);
	float det = dot(tx, across);
	vec3 gradient = dFdx(height) * across + dFdy(height) * along;
	return normalize(max(abs(det), 0.000001) * n - sign(det) * gradient);
}

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 p = world_point;
	vec3 axis = abs(normalize(world_normal));
	float distance_to_eye = length(VERTEX);
	float detail = 1.0 - smoothstep(25.0, 58.0, distance_to_eye);
	float macro = noise3(p * 0.32);
	float grain = noise3(p * 6.0);
	float wear = noise3(p * 1.7);
	vec3 material_color = tint.rgb * (0.66 + 0.42 * macro + 0.17 * wear);
	float rough = 0.86;
	float metal = 0.0;
	float relief = (wear * 0.035 + grain * 0.015) * detail;
	if (ground) {
		float stains = smoothstep(0.35, 0.7, noise3(p * 0.12) * 0.52 + macro * 0.48);
		vec3 cool_gravel = mix(material_color * 0.65, tint.rgb * vec3(1.32, 1.2, 0.99), stains);
		material_color = cool_gravel + vec3(0.024, 0.021, 0.017) * smoothstep(0.56, 0.80, grain) * detail;
		relief *= 1.6;
		if (use_ground_texture) {
			material_color = texture(ground_texture, p.xz * 0.5).rgb;
			relief *= 0.5;
		}
	} else if (surface == 0 && masonry) {
		vec3 stone = brick(axis.x > axis.z ? p.zy : p.xy, vec2(0.94, 0.42), 0.017, 7.3);
		vec3 cap = brick(p.xz, vec2(0.72, 0.72), 0.013, 4.1);
		stone = mix(stone, cap, smoothstep(0.38, 0.89, axis.y));
		vec3 face_color = tint.rgb * (0.69 + stone.y * 0.52 + wear * 0.16);
		face_color = mix(face_color, vec3(0.29, 0.22, 0.16), smoothstep(0.59, 0.79, macro) * 0.21);
		material_color = mix(tint.rgb * 0.44 + vec3(0.025, 0.022, 0.018), face_color, stone.x);
		relief += stone.x * 0.019 * detail;
	} else if (surface == 1) {
		vec2 plank_uv = axis.y > 0.65 ? p.xz : (axis.x > axis.z ? p.zy : p.xy);
		vec3 board = brick(plank_uv, vec2(2.6, 0.24), 0.009, 9.8);
		float phase = plank_uv.y * 68.0 + 6.0 * noise3(p * vec3(0.27, 3.0, 2.2));
		float grain_coverage = 1.0 - smoothstep(0.35, 2.1, fwidth(phase));
		float fiber = sin(phase) * detail * grain_coverage;
		vec3 board_color = tint.rgb * (0.71 + 0.42 * board.y + 0.12 * fiber + 0.13 * wear);
		material_color = mix(tint.rgb * 0.28, board_color, board.x);
		rough = 0.62 + wear * 0.2;
		relief = (board.x * 0.007 + fiber * 0.0008) * detail;
	} else if (surface == 2) {
		vec2 panel_uv = axis.y > 0.65 ? p.xz : (axis.x > axis.z ? p.zy : p.xy);
		vec3 panel = brick(panel_uv, vec2(1.8, 1.1), 0.012, 2.7);
		float oxide = smoothstep(0.59, 0.81, macro * 0.7 + wear * 0.3);
		material_color = mix(tint.rgb * (0.75 + panel.y * 0.42), vec3(0.31, 0.14, 0.058), oxide * 0.68);
		material_color *= mix(0.49, 1.0, panel.x);
		metal = mix(0.65, 0.18, oxide);
		rough = 0.34 + oxide * 0.39 + grain * 0.10;
		relief = panel.x * 0.012 * detail;
	} else if (surface == 3) {
		float u = p.x * 1.6 + p.z * 0.7 + TIME * 1.13;
		float v = p.z * 2.8 - p.x * 0.53 - TIME * 0.85;
		float angle = abs(dot(normalize(NORMAL), VIEW));
		float reflection = pow(1.0 - angle, 3.0);
		float waves = sin(u + sin(v * 0.43)) + sin(v + cos(u * 0.6));
		material_color = mix(tint.rgb * (0.64 + 0.12 * macro), mix(tint.rgb, vec3(0.25, 0.42, 0.49), 0.5), reflection);
		material_color += vec3(0.04, 0.065, 0.076) * smoothstep(1.1, 1.93, waves) * detail;
		relief = waves * 0.023 * detail;
		rough = 0.16 + wear * 0.18;
		metal = 0.22;
	} else if (surface == 4) {
		material_color = tint.rgb * (0.8 + macro * 0.23 + grain * 0.08);
		relief *= 0.28;
		rough = 0.67;
	}
	if (surface == 5) {
		float pool = noise3(vec3(p.xz * 0.75, TIME * 0.18));
		float crust = smoothstep(0.41, 0.57, pool);
		material_color = mix(vec3(0.045, 0.009, 0.004), tint.rgb, crust);
		EMISSION = material_color * (0.3 + crust * 1.25);
		rough = 0.65;
	}
	ALBEDO = material_color;
	METALLIC = metal;
	ROUGHNESS = rough;
	NORMAL = relief_normal(normalize(NORMAL), VERTEX, relief);
}
