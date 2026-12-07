shader_type spatial;
render_mode cull_disabled;

uniform sampler2D diffuse_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool mushroom = false;
uniform float cap_emission = 0.0;

void fragment() {
	vec4 source = texture(diffuse_texture, UV);
	float value = dot(source.rgb, vec3(0.2126, 0.7152, 0.0722));
	float vivid = max(source.r, max(source.g, source.b)) - min(source.r, min(source.g, source.b));
	float mask = mushroom ? smoothstep(0.10, 0.42, vivid) : 1.0;
	float detail = clamp(0.48 + value * 1.7, 0.48, 1.38);
	ALBEDO = mix(source.rgb, tint.rgb * detail, mask * 0.85);
	EMISSION = ALBEDO * mask * max(0.0, cap_emission);
	ROUGHNESS = 0.88;
	ALPHA = source.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
