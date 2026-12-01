class_name WorldBuilder
extends Node3D

signal build_completed(stats: Dictionary)
signal exit_reached

const InteriorVisuals := preload("res://scripts/generation/interior_visuals.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const StoryTarget := preload("res://scripts/gameplay/story_target.gd")
const Landmarks := preload("res://scripts/generation/world_landmarks.gd")
const AssetLibrary := preload("res://scripts/generation/asset_library.gd")
const SKY_SHADER := preload("res://scripts/generation/world_sky.gdshader")
const SURFACE_SHADER := preload("res://scripts/generation/world_surface.gdshader")
const SURFACES := ["stone", "wood", "metal", "water", "matte", "lava"]

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const OBJECT_SCENE := preload("res://scenes/objects/resource_object.tscn")
const COLLECTIBLE_SCENE := preload("res://scenes/objects/collectible.tscn")
const EXIT_SCENE := preload("res://scenes/objects/exit_portal.tscn")

var world_data: Dictionary
var player: FPSPlayer
var exit_portal: ExitPortal
var _cell_size := 2.5
var _width := 20
var _depth := 20
var _ground_texture: ImageTexture

func build(data: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	world_data = data.duplicate(true)
	_cell_size = float(data.map.cell_size)
	_width = int(data.map.width)
	_depth = int(data.map.depth)
	_ground_texture = AssetLibrary.texture(str(data.ground_texture)) if data.has("ground_texture") else null
	var generated: bool = data.get("schema_version") == GeneratedWorldPlan.VERSION
	if generated:
		_build_generated(data)
	else:
		_build_catalog_world(data)
	for placement in data.get("asset_placements", []):
		_create_imported_model(placement)
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	var object_count: int = data.forms.size() if generated else data.objects.size()
	var stats := {"build_ms": elapsed, "objects": object_count, "map_cells": _width * _depth}
	build_completed.emit(stats)
	return stats

func _create_imported_model(placement: Dictionary) -> void:
	var imported := AssetLibrary.instantiate_model(placement.id)
	if imported.is_empty():
		AppLogger.warning("Не удалось загрузить сохранённую модель %s." % placement.id)
		return
	var scene: Node3D = imported.scene
	var bounds: AABB = imported.bounds
	var footprint := maxf(bounds.size.x, bounds.size.z)
	var factor := minf(_cell_size * 0.82 / maxf(footprint, 0.001), _cell_size * 1.25 / maxf(bounds.size.y, 0.001))
	var center := bounds.get_center()
	for camera in scene.find_children("*", "Camera3D", true, false):
		camera.current = false
	for light in scene.find_children("*", "Light3D", true, false):
		light.light_energy = 0.0
	for collider in scene.find_children("*", "CollisionObject3D", true, false):
		collider.collision_layer = 0
		collider.collision_mask = 0
	var model := StaticBody3D.new()
	model.name = "ImportedModel"
	model.set_meta("asset_id", placement.id)
	model.position = _cell_position(int(placement.x), int(placement.z))
	model.rotation_degrees.y = float(placement.rotation)
	var transform := Node3D.new()
	transform.position = -Vector3(center.x, bounds.position.y, center.z) * factor
	transform.scale = Vector3.ONE * factor
	model.add_child(transform)
	transform.add_child(scene)
	var dimensions := (bounds.size * factor).max(Vector3.ONE * 0.03)
	VisualFactory.add_collision_box(model, dimensions, Vector3.UP * dimensions.y * 0.5)
	add_child(model, true)

func _build_catalog_world(data: Dictionary) -> void:
	_setup_environment(str(data.theme_id))
	_create_floor(_floor_color(str(data.environment.floor_id)), true)
	_create_boundaries(str(data.theme_id), true)
	for placement in data.objects:
		_create_object(placement)
	for index in data.collectibles.size():
		_create_collectible(data.collectibles[index], index)
	_create_exit(data.exit)
	_create_player(data.player_start)

func _build_generated(data: Dictionary) -> void:
	var palette: Dictionary = data.environment
	var sky := Color.html(palette.sky)
	var light := Color.html(palette.light)
	var ground := Color.html(palette.ground)
	var ambient := sky.lerp(light, 0.38).lerp(Color("acb6c5"), 0.62)
	var haze := sky.lerp(ground.lerp(Color("828793"), 0.52), 0.62)
	var sunlight := light.lerp(Color("eaded0"), 0.22)
	_apply_environment(sky, ambient, sunlight, haze, float(palette.fog) * 0.62, float(palette.sun), true)
	_create_floor(ground, false)
	var terrain_extent := Vector3(_width * _cell_size + 320.0, 0.1, _depth * _cell_size + 320.0)
	var terrain := VisualFactory.add_box(self, terrain_extent, Vector3(0, -0.052, 0), ground)
	terrain.material_override = _surface_material(ground, "stone", false, true)
	_create_boundaries("", false)
	var solids := StaticBody3D.new()
	solids.name = "GeneratedGeometry"
	add_child(solids)
	for form in data.forms:
		_create_form(solids, form)
	for index in data.collectibles.size():
		var marker: Dictionary = data.collectibles[index]
		var item := COLLECTIBLE_SCENE.instantiate() as Collectible
		item.configure(str(marker.get("kind", "generated")), str(index), Color.html(marker.color), str(marker.get("label", "")))
		item.position = _cell_position(int(marker.x), int(marker.z))
		add_child(item)
	for discovery in data.get("discoveries", []):
		var note := StoryTarget.new()
		note.configure(-1, {"action": "read", "target": discovery.title, "text": discovery.text, "display": _discovery_display(discovery, data.forms)})
		note.position = _generated_marker_position(discovery)
		add_child(note)
	if data.exit is Dictionary:
		var marker: Dictionary = data.exit
		var facing := 90.0 if marker.get("facing", "x") == "z" else 0.0
		_add_exit("generated", _cell_position(int(marker.x), int(marker.z)), facing, Color.html(marker.color), data.collectibles.is_empty())
	_create_player({"cell_x": data.player_start.x, "cell_z": data.player_start.z})
	if data.has("story"):
		for index in data.story_points.size():
			var marker: Dictionary = data.story_points[index]
			var target := StoryTarget.new()
			target.configure(index, data.story.stages[index])
			target.position = _generated_marker_position(marker)
			add_child(target)
		var first: Dictionary = data.story_points[0]
		player.look_at(_cell_position(int(first.x), int(first.z)) + Vector3.UP * player.position.y)


func _generated_marker_position(marker: Dictionary) -> Vector3:
	var position := _cell_position(int(marker.x), int(marker.z))
	if marker.get("floor", 1) == 2:
		position.y = Stairs.FLOOR_HEIGHT
	return position

func _discovery_display(marker: Dictionary, forms: Array) -> String:
	var cell := Vector2i(int(marker.x), int(marker.z))
	for form in forms:
		var interior = form.get("interior")
		if interior is Dictionary and interior.furnishing == "workshop":
			var area := Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
			if area.has_point(cell):
				return "workbench"
	return ""

func _create_form(solids: StaticBody3D, form: Dictionary) -> void:
	var size := Vector3(float(form.w) * _cell_size, float(form.h), float(form.d) * _cell_size)
	var position := _cell_position(int(form.x), int(form.z))
	position += Vector3((size.x - _cell_size) * 0.5, float(form.y) + size.y * 0.5, (size.z - _cell_size) * 0.5)
	var color := Color.html(form.color)
	if form.get("interior") is Dictionary:
		var corner := position - size * 0.5
		var wall := _surface_material(color, str(form.get("surface", "stone")), true)
		var floor := _surface_material(color.lerp(Color("886547"), 0.54), "wood")
		InteriorVisuals.build(solids, form, corner, _cell_size, wall, floor)
		if form.shape in ["observatory", "greenhouse"]:
			Landmarks.build_roof(solids, form.shape, size, corner + Vector3(size.x * 0.5, 0, size.z * 0.5), color)
		return
	if form.shape == "canopy":
		_create_canopy(solids, size, position, color)
		return
	if form.shape == "ring":
		_create_ring(solids, size, position, color, str(form.get("surface", "metal")))
		if form.solid:
			VisualFactory.add_collision_box(solids, size, position)
		return
	if form.get("surface") == "lava":
		var lava := VisualFactory.add_cylinder(solids, 0.5, 0.5, size.y, position, color)
		lava.scale = Vector3(size.x, 1, size.z)
		lava.mesh.radial_segments = 48
		lava.material_override = _surface_material(color, "lava")
		return
	var mesh: MeshInstance3D
	var is_landmark: bool = form.shape in GeneratedWorldPlan.LANDMARKS
	if is_landmark:
		Landmarks.build(solids, form.shape, size, position, color)
	match form.shape:
		"box", "building", "station", "market", "greenhouse", "observatory", "tower":
			mesh = VisualFactory.add_box(solids, size, position, color)
		"sphere", "boulder":
			mesh = VisualFactory.add_sphere(solids, 0.5, position, color, size)
			if form.shape == "boulder":
				mesh.mesh.radial_segments = 9
				mesh.mesh.rings = 5
				mesh.rotation.y = fmod(float(int(form.x) * 11 + int(form.z) * 7), TAU)
		"cylinder", "cone":
			mesh = VisualFactory.add_cylinder(solids, 0.0 if form.shape == "cone" else 0.5, 0.5, size.y, position, color)
			mesh.scale = Vector3(size.x, 1, size.z)
	if mesh.mesh is CylinderMesh:
		mesh.mesh.radial_segments = 32
	elif mesh.mesh is SphereMesh and form.shape == "sphere":
		mesh.mesh.radial_segments = 32
		mesh.mesh.rings = 16
	mesh.material_override = _surface_material(color, str(form.get("surface", "stone")), is_landmark or (form.shape == "box" and size.y < 0.25))
	if not form.solid:
		return
	if mesh.mesh is BoxMesh:
		VisualFactory.add_collision_box(solids, size, position)
		return
	var points: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for index in points.size():
		points[index] = mesh.transform.basis * points[index]
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = position
	solids.add_child(collision)

func _create_canopy(root: StaticBody3D, size: Vector3, position: Vector3, color: Color) -> void:
	var material := _surface_material(color, "wood")
	var roof := VisualFactory.add_box(root, Vector3(size.x, 0.19, size.z), position + Vector3.UP * (size.y * 0.5 - 0.095), color)
	roof.material_override = material
	for side_x in [-1, 1]:
		for side_z in [-1, 1]:
			var offset := Vector3(float(side_x) * (size.x * 0.5 - 0.17), 0, float(side_z) * (size.z * 0.5 - 0.17))
			var post := Vector3(0.21, size.y, 0.21)
			VisualFactory.add_box(root, post, position + offset, color.darkened(0.13)).material_override = material
			VisualFactory.add_collision_box(root, post, position + offset)

func _create_ring(root: Node3D, size: Vector3, position: Vector3, color: Color, surface: String) -> void:
	var radius := minf(size.x, size.z) * 0.105
	var material := _surface_material(color, surface)
	for index in 16:
		var angle := TAU * index / 16.0
		var offset := Vector3(cos(angle) * (size.x * 0.5 - radius), 0, sin(angle) * (size.z * 0.5 - radius))
		var cylinder := VisualFactory.add_cylinder(root, radius * 0.88, radius, size.y, position + offset, color, 0.65)
		cylinder.mesh.radial_segments = 12
		cylinder.material_override = material

func _surface_material(color: Color, surface: String, masonry := false, ground := false) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE_SHADER
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter("surface", SURFACES.find(surface))
	material.set_shader_parameter("masonry", masonry)
	material.set_shader_parameter("ground", ground)
	if ground and _ground_texture:
		material.set_shader_parameter("use_ground_texture", true)
		material.set_shader_parameter("ground_texture", _ground_texture)
	return material

func _setup_environment(theme: String) -> void:
	var palettes := {
		"fantasy_forest": {"sky": Color("132a3a"), "ambient": Color("78a9a0"), "sun": Color("ffe0ad"), "fog": Color("173d3e")},
		"abandoned_castle": {"sky": Color("171b2d"), "ambient": Color("6c7794"), "sun": Color("b9c6e4"), "fog": Color("252b3e")},
		"mars_station": {"sky": Color("3e1718"), "ambient": Color("c8785f"), "sun": Color("ffbe85"), "fog": Color("6b2f28")},
		"ancient_temple": {"sky": Color("171817"), "ambient": Color("9d875c"), "sun": Color("ffd98a"), "fog": Color("302c20")},
		"ice_cave": {"sky": Color("0b2138"), "ambient": Color("77b5db"), "sun": Color("d7f3ff"), "fog": Color("1b4861")}
	}
	var palette: Dictionary = palettes.get(theme, palettes.fantasy_forest)
	_apply_environment(palette.sky, palette.ambient, palette.sun, palette.fog, 0.013 if theme == "ice_cave" else 0.007, 1.15, true)

func _apply_environment(sky: Color, ambient: Color, sunlight: Color, fog: Color, fog_density: float, sun_energy: float, gradient_sky := false) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient
	env.ambient_light_energy = clampf(0.64 - sun_energy * 0.11, 0.44, 0.62)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if gradient_sky:
		var sky_material := ShaderMaterial.new()
		sky_material.shader = SKY_SHADER
		sky_material.set_shader_parameter("zenith", sky)
		sky_material.set_shader_parameter("horizon", sky.lerp(sunlight, 0.35))
		sky_material.set_shader_parameter("sun_tint", sunlight)
		env.sky = Sky.new()
		env.sky.sky_material = sky_material
		env.background_mode = Environment.BG_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = fog_density > 0.0
	env.fog_light_color = fog
	env.fog_light_energy = 0.75
	env.fog_density = fog_density
	env.fog_sky_affect = 0.55
	var world_environment := WorldEnvironment.new()
	world_environment.environment = env
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_color = sunlight
	sun.light_energy = sun_energy * 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)

func _floor_color(floor_id: String) -> Color:
	var colors := {
		"forest_ground": Color("233d2e"), "castle_stone": Color("45474c"), "mars_dust": Color("7a3e2e"),
		"temple_stone": Color("5e5745"), "ice_floor": Color("4f829a"), "snow_ground": Color("b8d4db"), "sand_ground": Color("8d7047")
	}
	return colors.get(floor_id, Color("3e4548"))

func _create_floor(floor_color: Color, show_grid: bool) -> void:
	var size := Vector3(_width * _cell_size, 0.4, _depth * _cell_size)
	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.collision_layer = 1
	add_child(floor_body)
	var floor_mesh := VisualFactory.add_box(floor_body, size, Vector3(0, -0.2, 0), floor_color)
	floor_mesh.material_override = _surface_material(floor_color, "stone", false, true)
	var draw_grid := show_grid and _ground_texture == null and maxi(_width, _depth) <= 40
	VisualFactory.add_collision_box(floor_body, size, Vector3(0, -0.2, 0))
	if not draw_grid:
		return
	# A sparse inlaid grid makes scale and paths readable without expensive textures.
	var line_color := floor_color.lightened(0.08)
	for x in range(0, _width + 1, 2):
		var px := (x - _width / 2.0) * _cell_size
		VisualFactory.add_box(floor_body, Vector3(0.025, 0.012, _depth * _cell_size), Vector3(px, 0.012, 0), line_color)
	for z in range(0, _depth + 1, 2):
		var pz := (z - _depth / 2.0) * _cell_size
		VisualFactory.add_box(floor_body, Vector3(_width * _cell_size, 0.012, 0.025), Vector3(0, 0.012, pz), line_color)

func _create_boundaries(theme: String, show_walls: bool) -> void:
	var width_world := _width * _cell_size
	var depth_world := _depth * _cell_size
	var wall_color := Color("24313c")
	if theme == "mars_station": wall_color = Color("603329")
	elif theme == "ice_cave": wall_color = Color("37647a")
	elif theme == "fantasy_forest": wall_color = Color("18382c")
	var boundary := StaticBody3D.new()
	boundary.name = "WorldBoundary"
	boundary.collision_layer = 1
	add_child(boundary)
	var thickness := 1.0
	var height := 4.5
	for item in [
		[Vector3(width_world + thickness * 2.0, height, thickness), Vector3(0, height / 2.0, -depth_world / 2.0 - thickness / 2.0)],
		[Vector3(width_world + thickness * 2.0, height, thickness), Vector3(0, height / 2.0, depth_world / 2.0 + thickness / 2.0)],
		[Vector3(thickness, height, depth_world), Vector3(-width_world / 2.0 - thickness / 2.0, height / 2.0, 0)],
		[Vector3(thickness, height, depth_world), Vector3(width_world / 2.0 + thickness / 2.0, height / 2.0, 0)]]:
		if show_walls:
			VisualFactory.add_box(boundary, item[0], item[1], wall_color)
		VisualFactory.add_collision_box(boundary, item[0], item[1])

func _create_object(placement: Dictionary) -> void:
	var node := OBJECT_SCENE.instantiate() as ResourceObject
	node.configure(str(placement.resource_id))
	node.position = _placement_position(placement)
	node.rotation_degrees.y = float(placement.rotation)
	add_child(node)

func _create_collectible(placement: Dictionary, index: int) -> void:
	var node := COLLECTIBLE_SCENE.instantiate() as Collectible
	node.configure(str(placement.resource_id), str(index))
	node.position = _placement_position(placement)
	node.rotation_degrees.y = float(placement.rotation)
	add_child(node)

func _create_exit(placement: Dictionary) -> void:
	_add_exit(str(placement.resource_id), _placement_position(placement), float(placement.rotation))

func _add_exit(id: String, position_in_world: Vector3, rotation_y: float, tint := Color.TRANSPARENT, initially_active := false) -> void:
	exit_portal = EXIT_SCENE.instantiate() as ExitPortal
	exit_portal.configure(id, tint)
	exit_portal.position = position_in_world
	exit_portal.rotation_degrees.y = rotation_y
	exit_portal.reached.connect(func(): exit_reached.emit())
	AppState.exit_activation_changed.connect(exit_portal.set_active)
	add_child(exit_portal)
	exit_portal.set_active(initially_active)

func _create_player(start: Dictionary) -> void:
	player = PLAYER_SCENE.instantiate() as FPSPlayer
	player.position = _cell_position(int(start.cell_x), int(start.cell_z)) + Vector3(0, 0.08, 0)
	add_child(player)

func story_position(index: int) -> Vector3:
	var point: Dictionary = world_data.story_points[index]
	return to_global(_generated_marker_position(point))

func _placement_position(placement: Dictionary) -> Vector3:
	var base := _cell_position(int(placement.cell_x), int(placement.cell_z))
	var footprint := ResourceCatalog.footprint(str(placement.resource_id), int(placement.rotation))
	base.x += (footprint.x - 1) * _cell_size * 0.5
	base.z += (footprint.y - 1) * _cell_size * 0.5
	return base

func _cell_position(x: int, z: int) -> Vector3:
	return Vector3((x - _width / 2.0 + 0.5) * _cell_size, 0.0, (z - _depth / 2.0 + 0.5) * _cell_size)
