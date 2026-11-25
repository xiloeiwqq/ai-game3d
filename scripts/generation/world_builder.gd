class_name WorldBuilder
extends Node3D

signal build_completed(stats: Dictionary)
signal exit_reached

const StoryTarget := preload("res://scripts/gameplay/story_target.gd")
const Landmarks := preload("res://scripts/generation/world_landmarks.gd")
const SKY_SHADER := preload("res://scripts/generation/world_sky.gdshader")
const SURFACE_SHADER := preload("res://scripts/generation/world_surface.gdshader")
const SURFACES := ["stone", "wood", "metal", "water", "matte"]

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

func build(data: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	world_data = data.duplicate(true)
	_cell_size = float(data.map.cell_size)
	_width = int(data.map.width)
	_depth = int(data.map.depth)
	var generated: bool = data.get("schema_version") == GeneratedWorldPlan.VERSION
	if generated:
		_build_generated(data)
	else:
		_build_catalog_world(data)
	var elapsed := (Time.get_ticks_usec() - started) / 1000.0
	var object_count: int = data.forms.size() if generated else data.objects.size()
	var stats := {"build_ms": elapsed, "objects": object_count, "map_cells": _width * _depth}
	build_completed.emit(stats)
	return stats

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
	_apply_environment(sky, sky.lerp(light, 0.58).lerp(Color("9eaec5"), 0.35), light, sky, float(palette.fog), float(palette.sun), true)
	_create_floor(Color.html(palette.ground), false)
	_create_boundaries("", false)
	var solids := StaticBody3D.new()
	solids.name = "GeneratedGeometry"
	add_child(solids)
	for form in data.forms:
		_create_form(solids, form)
	for index in data.collectibles.size():
		var marker: Dictionary = data.collectibles[index]
		var item := COLLECTIBLE_SCENE.instantiate() as Collectible
		item.configure("generated", str(index), Color.html(marker.color))
		item.position = _cell_position(int(marker.x), int(marker.z))
		add_child(item)
	if data.exit is Dictionary:
		var marker: Dictionary = data.exit
		_add_exit("generated", _cell_position(int(marker.x), int(marker.z)), 0.0, Color.html(marker.color), data.collectibles.is_empty())
	_create_player({"cell_x": data.player_start.x, "cell_z": data.player_start.z})
	if data.has("story"):
		for index in data.story_points.size():
			var marker: Dictionary = data.story_points[index]
			var target := StoryTarget.new()
			target.configure(index, data.story.stages[index])
			target.position = _cell_position(int(marker.x), int(marker.z))
			add_child(target)
		var first: Dictionary = data.story_points[0]
		player.look_at(_cell_position(int(first.x), int(first.z)) + Vector3.UP * player.position.y)


func _create_form(solids: StaticBody3D, form: Dictionary) -> void:
	var size := Vector3(float(form.w) * _cell_size, float(form.h), float(form.d) * _cell_size)
	var position := _cell_position(int(form.x), int(form.z))
	position += Vector3((size.x - _cell_size) * 0.5, float(form.y) + size.y * 0.5, (size.z - _cell_size) * 0.5)
	var color := Color.html(form.color)
	var mesh: MeshInstance3D
	if form.shape in GeneratedWorldPlan.LANDMARKS:
		Landmarks.build(solids, form.shape, size, position, color)
	match form.shape:
		"box", "building", "station", "market", "greenhouse", "observatory":
			mesh = VisualFactory.add_box(solids, size, position, color)
		"sphere":
			mesh = VisualFactory.add_sphere(solids, 0.5, position, color, size)
		"cylinder", "cone":
			mesh = VisualFactory.add_cylinder(solids, 0.0 if form.shape == "cone" else 0.5, 0.5, size.y, position, color)
			mesh.scale = Vector3(size.x, 1, size.z)
	if mesh.mesh is CylinderMesh:
		mesh.mesh.radial_segments = 32
	elif mesh.mesh is SphereMesh:
		mesh.mesh.radial_segments = 32
		mesh.mesh.rings = 16
	mesh.material_override = _surface_material(color, str(form.get("surface", "stone")))
	if not form.solid:
		return
	if mesh.mesh is BoxMesh:
		VisualFactory.add_collision_box(solids, size, position)
		return
	var points: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for index in points.size():
		points[index] *= mesh.scale
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = position
	solids.add_child(collision)

func _surface_material(color: Color, surface: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE_SHADER
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter("surface", SURFACES.find(surface))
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
	env.ambient_light_energy = 0.52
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
	floor_mesh.material_override = _surface_material(floor_color, "stone")
	var draw_grid := show_grid and maxi(_width, _depth) <= 40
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
	return to_global(_cell_position(int(point.x), int(point.z)))

func _placement_position(placement: Dictionary) -> Vector3:
	var base := _cell_position(int(placement.cell_x), int(placement.cell_z))
	var footprint := ResourceCatalog.footprint(str(placement.resource_id), int(placement.rotation))
	base.x += (footprint.x - 1) * _cell_size * 0.5
	base.z += (footprint.y - 1) * _cell_size * 0.5
	return base

func _cell_position(x: int, z: int) -> Vector3:
	return Vector3((x - _width / 2.0 + 0.5) * _cell_size, 0.0, (z - _depth / 2.0 + 0.5) * _cell_size)
