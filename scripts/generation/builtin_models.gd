extends RefCounted

const AssetLibrary := preload("res://scripts/generation/asset_library.gd")
const TINT_SHADER := preload("res://scripts/generation/world_model_tint.gdshader")
const SCENES := {
	"tree": [preload("res://assets/builtin/models/CommonTree_1.gltf"), preload("res://assets/builtin/models/CommonTree_3.gltf")],
	"pine": [preload("res://assets/builtin/models/Pine_1.gltf"), preload("res://assets/builtin/models/Pine_3.gltf")],
	"mushroom": [preload("res://assets/builtin/models/Mushroom_Common.gltf"), preload("res://assets/builtin/models/Mushroom_RedCap.gltf")],
	"boulder": [preload("res://assets/builtin/models/Rock_Big_1.gltf"), preload("res://assets/builtin/models/Rock_Big_2.gltf")],
}
const PROPS := {
	"bookshelf": preload("res://assets/builtin/props/Bookshelf.glb"),
	"table": preload("res://assets/builtin/props/Table_RoundSmall.glb"),
	"desk_lamp": preload("res://assets/builtin/props/Light_Desk.glb"),
	"barrel": preload("res://assets/builtin/props/Barrel.glb"),
	"crate": preload("res://assets/builtin/props/Crate.glb"),
	"bed": preload("res://assets/builtin/props/Bed_Single.glb"),
	"chair": preload("res://assets/builtin/props/Chair_2.glb"),
	"armchair": preload("res://assets/builtin/props/Chair_3.glb"),
	"sink": preload("res://assets/builtin/props/Kitchen_Sink.glb"),
	"cabinet": preload("res://assets/builtin/props/Kitchen_Cabinet1.glb"),
	"stool": preload("res://assets/builtin/props/Stool.glb"),
	"chest": preload("res://assets/builtin/props/Chest.glb"),
	"torch": preload("res://assets/builtin/props/Torch.glb"),
}

# Keep the model centered in the footprint used by the world plan.
static func place(parent: Node3D, kind: String, size: Vector3, center: Vector3, color := Color.TRANSPARENT, glow := false) -> Node3D:
	var choices: Array = SCENES.get(kind, [])
	if choices.is_empty():
		return null
	var index := posmod(hash([parent.position, center]), choices.size())
	if kind == "mushroom" and (glow or (color.a > 0.0 and color.s >= 0.3)):
		# The red-cap texture has a clear colour mask for vivid requested caps.
		index = 1
	var model := _fit_scene(parent, choices[index], kind, size, center)
	if color.a > 0.0:
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for surface in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(surface) as StandardMaterial3D
				if not source or not source.albedo_texture:
					continue
				if kind == "mushroom" or source.resource_name.begins_with("Leaves"):
					var material := ShaderMaterial.new()
					material.shader = TINT_SHADER
					material.set_shader_parameter("tint", color)
					material.set_shader_parameter("diffuse_texture", source.albedo_texture)
					material.set_shader_parameter("mushroom", kind == "mushroom")
					material.set_shader_parameter("cap_emission", 0.85 if glow else 0.0)
					mesh.set_surface_override_material(surface, material)
	return model

static func place_prop(parent: Node3D, kind: String, size: Vector3, center: Vector3, yaw := 0.0) -> Node3D:
	var model := _fit_scene(parent, PROPS[kind], kind, size, center)
	model.rotation.y = yaw
	return model

static func _fit_scene(parent: Node3D, packed: PackedScene, kind: String, size: Vector3, center: Vector3) -> Node3D:
	var scene := packed.instantiate() as Node3D
	var bounds := AssetLibrary.mesh_bounds(scene)
	var model := Node3D.new()
	model.name = "Builtin" + kind.capitalize()
	model.position = center
	var fitted := Node3D.new()
	var scale := size / bounds.size
	fitted.scale = scale
	fitted.position = -bounds.get_center() * scale
	fitted.add_child(scene)
	model.add_child(fitted)
	parent.add_child(model, true)
	return model
