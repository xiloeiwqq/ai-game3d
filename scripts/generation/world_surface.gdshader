shader_type spatial;

uniform vec4 tint : source_color = vec4(1.0);
uniform int surface = 0;
uniform bool masonry = false;
uniform bool sloped_masonry = false;
uniform bool ground = false;
uniform bool use_ground_texture = false;
uniform bool use_material_pack = false;
uniform float pack_tile = 3.0;
uniform float pack_average = 0.35;
uniform sampler2D pack_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pack_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pack_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 water_half_size = vec2(0.0);
uniform float water_corner = 0.0;
uniform bool surrounds_island = false;
uniform sampler2D ground_texture : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 world_point;
varying vec3 world_normal;
varying vec2 local_xz;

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

vec3 normal_detail(vec3 n, vec3 position, vec2 uv, vec2 slope) {
	vec3 a = dFdx(position);
	vec3 b = dFdy(position);
	vec3 across = cross(b, n);
	vec3 along = cross(n, a);
	vec2 x = dFdx(uv);
	vec2 y = dFdy(uv);
	vec3 tangent = x.x * across + y.x * along;
	vec3 bitangent = x.y * across + y.y * along;
	float extent = inversesqrt(max(max(dot(tangent, tangent), dot(bitangent, bitangent)), 0.000001));
	return extent * sign(dot(a, across)) * (slope.x * tangent - slope.y * bitangent);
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
	local_xz = VERTEX.xz;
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
		float stains = noise3(p * 0.09) * 0.64 + macro * 0.36;
		float grit = (smoothstep(0.35, 0.76, grain) - 0.4) * detail;
		float palette_brightness = max(tint.r, max(tint.g, tint.b));
		float highlight_gain = mix(1.0, 0.61, smoothstep(0.48, 0.88, palette_brightness));
		material_color = tint.rgb * highlight_gain * (0.83 + stains * 0.26 + grit * 0.09);
		relief = (wear * 0.008 + grain * 0.002) * detail;
		rough = 0.96;
		if (use_ground_texture) {
			material_color = texture(ground_texture, p.xz * 0.5).rgb;
			relief *= 0.5;
		}
	} else if (surface == 0 && masonry) {
		vec3 stone = brick(axis.x > axis.z ? p.zy : p.xy, vec2(0.94, 0.42), 0.017, 7.3);
		vec3 cap = brick(p.xz, vec2(0.72, 0.72), 0.013, 4.1);
		if (!sloped_masonry) {
			stone = mix(stone, cap, smoothstep(0.38, 0.89, axis.y));
		}
		vec3 face_color = tint.rgb * (0.69 + stone.y * 0.52 + wear * 0.16);
		face_color = mix(face_color, vec3(0.29, 0.22, 0.16), smoothstep(0.59, 0.79, macro) * 0.21);
		material_color = mix(tint.rgb * 0.44 + vec3(0.025, 0.022, 0.018), face_color, stone.x);
		relief += stone.x * 0.019 * detail;
	} else if (surface == 0) {
		float layers = sin((p.y * 5.2 + p.x * 0.44 + p.z * 0.56) + wear * 2.8);
		float mineral = smoothstep(0.35, 0.75, noise3(p * 2.4));
		material_color = tint.rgb * (0.68 + macro * 0.34 + mineral * 0.15 + layers * 0.06);
		relief += layers * 0.007 * detail;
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
		float u = dot(p.xz, vec2(1.41, 0.59)) + TIME * 1.24;
		float v = dot(p.xz, vec2(-0.74, 2.14)) - TIME * 0.93;
		float waves = sin(u + 0.6 * sin(v * 0.38)) + 0.54 * sin(v + 0.7 * cos(u * 0.43));
		float ripples = sin(dot(p.xz, vec2(3.2, -2.4)) + TIME * 1.5 + waves);
		float fresnel = pow(1.0 - clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0), 4.0);
		vec2 shore = water_half_size - abs(local_xz);
		float shore_distance = min(shore.x, shore.y);
		vec2 rounded = vec2(water_corner) - shore;
		shore_distance = water_corner - length(max(rounded, vec2(0.0))) - min(max(rounded.x, rounded.y), 0.0);
		if (surrounds_island) {
			shore_distance = -shore_distance + (noise3(p * 0.10) - 0.5) * 2.5;
		}
		if (water_corner > 0.0 && shore_distance < (wear - 0.5) * 0.26) {
			discard;
		}
		float shallows = (1.0 - smoothstep(0.05, 2.4, shore_distance)) * step(0.001, shore_distance);
		float foam = (1.0 - smoothstep(0.08, 0.4, shore_distance)) * step(0.001, shore_distance);
		foam *= smoothstep(0.43, 0.74, wear + waves * 0.08) * detail;
		vec3 deep_water = tint.rgb * (0.42 + macro * 0.26);
		vec3 shallow_water = tint.rgb * vec3(0.95, 1.03, 1.00) + vec3(0.025, 0.04, 0.035);
		material_color = mix(deep_water, shallow_water, shallows * 0.64 + fresnel * (1.0 - shallows) * 0.51);
		material_color = mix(material_color, vec3(0.69, 0.82, 0.81), foam * 0.58);
		relief = (waves * 0.026 + ripples * 0.006) * detail;
		rough = 0.13 + wear * 0.12;
		metal = 0.10;
	} else if (surface == 4) {
		material_color = tint.rgb * (0.8 + macro * 0.23 + grain * 0.08);
		relief *= 0.28;
		rough = 0.67;
	}
	if (surface == 5) {
		vec2 flow = p.xz + vec2(TIME * 0.13, TIME * -0.07);
		float plates = noise3(vec3(flow * 0.36, 1.2));
		float seams = 1.0 - smoothstep(0.025, 0.14, abs(plates - 0.47) + wear * 0.035);
		float cracks = smoothstep(0.48, 0.81, noise3(vec3(flow * 1.3, 5.3))) * 0.4;
		float heat = max(seams, cracks) * mix(0.64, 1.0, macro);
		vec3 crust = vec3(0.055, 0.022, 0.014) * (0.64 + wear * 0.72);
		vec3 molten = mix(tint.rgb, vec3(1.0, 0.63, 0.24), seams * seams * 0.55);
		material_color = mix(crust, molten * 0.55, heat);
		EMISSION = molten * heat * (0.40 + seams * 1.05);
		relief = (wear * 0.025 - seams * 0.012) * detail;
		rough = 0.65;
	}
	vec3 normal = relief_normal(normalize(NORMAL), VERTEX, relief);
	if (use_material_pack) {
		vec2 projected = ground || (!sloped_masonry && axis.y > 0.65) ? p.xz : (axis.x > axis.z ? p.zy : p.xy);
		vec2 uv = projected / pack_tile;
		vec3 photo = texture(pack_color, uv).rgb;
		vec2 slope = texture(pack_normal, uv).rg * 2.0 - 1.0;
		vec3 properties = texture(pack_arm, uv).rgb;
		if (ground) {
			// A second, differently scaled sample breaks the repeating grid on broad terrain.
			float blend = smoothstep(0.25, 0.73, noise3(p * 0.12));
			vec2 secondary = uv * 1.47 + vec2(0.47, 0.31);
			photo = mix(photo, texture(pack_color, secondary).rgb, blend);
			slope = mix(slope, texture(pack_normal, secondary).rg * 2.0 - 1.0, blend);
			properties = mix(properties, texture(pack_arm, secondary).rgb, blend);
		}
		float value = dot(photo, vec3(0.2126, 0.7152, 0.0722));
		float grain_contrast = clamp((value - pack_average) * 2.3 + 1.0, 0.46, 1.55);
		vec3 chroma = clamp(photo / max(value, 0.03), vec3(0.45), vec3(1.7));
		// The generated palette supplies the overall colour; scans supply surface detail.
		material_color *= grain_contrast * mix(vec3(1.0), chroma, 0.20);
		if (!ground && surface == 0) {
			float pale_stone = smoothstep(0.45, 0.95, min(tint.r, min(tint.g, tint.b)));
			material_color *= mix(1.0, 0.69, pale_stone);
		}
		rough = mix(rough, properties.g, 0.70);
		AO = mix(1.0, properties.r, 0.64);
		normal = normalize(normal + normal_detail(normalize(NORMAL), VERTEX, uv, slope) * (ground ? 0.52 : 0.72) * detail);
	}
	ALBEDO = material_color;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = ground ? 0.20 : 0.5;
	NORMAL = normal;
}
