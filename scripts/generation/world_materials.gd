extends RefCounted

const GROUND_TYPES := ["forest", "sand", "snow", "terrain"]
# Diffuse, OpenGL normal and packed ambient occlusion/roughness/metalness.
# Each texture repeats at the given width in world metres.
const PACK := {
	"forest": [
		preload("res://assets/builtin/textures/forest_floor_diff_1k.jpg"),
		preload("res://assets/builtin/textures/forest_floor_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/forest_floor_arm_1k.jpg"),
		4.0, 0.25
	],
	"sand": [
		preload("res://assets/builtin/textures/sand_01_diff_1k.jpg"),
		preload("res://assets/builtin/textures/sand_01_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/sand_01_arm_1k.jpg"),
		5.5, 0.45
	],
	"snow": [
		preload("res://assets/builtin/textures/snow_02_diff_1k.jpg"),
		preload("res://assets/builtin/textures/snow_02_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/snow_02_arm_1k.jpg"),
		5.0, 0.83
	],
	"terrain": [
		preload("res://assets/builtin/textures/rocky_terrain_02_diff_1k.jpg"),
		preload("res://assets/builtin/textures/rocky_terrain_02_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/rocky_terrain_02_arm_1k.jpg"),
		7.5, 0.31
	],
	"stone": [
		preload("res://assets/builtin/textures/rock_boulder_dry_diff_1k.jpg"),
		preload("res://assets/builtin/textures/rock_boulder_dry_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/rock_boulder_dry_arm_1k.jpg"),
		2.4, 0.46
	],
	"wood": [
		preload("res://assets/builtin/textures/wood_planks_grey_diff_1k.jpg"),
		preload("res://assets/builtin/textures/wood_planks_grey_nor_gl_1k.jpg"),
		preload("res://assets/builtin/textures/wood_planks_grey_arm_1k.jpg"),
		2.1, 0.47
	],
}

static func catalog_ground(floor_id: String) -> String:
	match floor_id:
		"forest_ground": return "forest"
		"sand_ground", "mars_dust": return "sand"
		"snow_ground", "ice_floor": return "snow"
		"castle_stone", "temple_stone": return "stone"
	return "terrain"

static func generated_ground(environment: Dictionary, forms: Array) -> String:
	var requested: String = environment.get("ground_material", "")
	if requested in GROUND_TYPES:
		return requested
	# Existing saves have a palette and the placed forms, but no ground material.
	var color := Color.html(environment.ground)
	if color.r > 0.62 and color.s < 0.22 and color.b >= color.r:
		return "snow"
	if color.r > color.g * 1.08 and color.g > color.b * 1.15:
		return "sand"
	if color.g > color.r and forms.any(func(form): return form.shape in ["tree", "pine", "mushroom"]):
		return "forest"
	return "terrain"

static func apply(material: ShaderMaterial, kind: String) -> void:
	if not PACK.has(kind):
		return
	var maps: Array = PACK[kind]
	material.set_shader_parameter("use_material_pack", true)
	material.set_shader_parameter("pack_color", maps[0])
	material.set_shader_parameter("pack_normal", maps[1])
	material.set_shader_parameter("pack_arm", maps[2])
	material.set_shader_parameter("pack_tile", maps[3])
	material.set_shader_parameter("pack_average", maps[4])
