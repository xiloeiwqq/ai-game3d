class_name WorldBuilder
extends Node3D

signal build_completed(stats: Dictionary)
signal exit_reached

const InteriorVisuals := preload("res://scripts/generation/interior_visuals.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const StoryTarget := preload("res://scripts/gameplay/story_target.gd")
const Landmarks := preload("res://scripts/generation/world_landmarks.gd")
const Pyramid := preload("res://scripts/generation/world_pyramid.gd")
const ScenarioScenery := preload("res://scripts/generation/scenario_scenery.gd")
const Animals := preload("res://scripts/generation/builtin_animals.gd")
const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const GeneratedModelVisuals := preload("res://scripts/generation/generated_model_visuals.gd")
const AssetLibrary := preload("res://scripts/generation/asset_library.gd")
const Materials := preload("res://scripts/generation/world_materials.gd")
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
var _spawn_position: Vector3

func _physics_process(_delta: float) -> void:
	if is_instance_valid(player) and player.position.y < -4.0:
		player.position = _spawn_position
		player.velocity = Vector3.ZERO
		player.reset_physics_interpolation()

func build(data: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	world_data = data.duplicate(true)
	_cell_size = float(data.map.cell_size)
	_width = int(data.map.width)
	_depth = int(data.map.depth)
	_ground_texture = AssetLibrary.texture(str(data.ground_texture)) if data.has("ground_texture") else null
	var generated: bool = data.get("schema_version") == GeneratedWorldPlan.VERSION
	if generated:
		_build_generated(world_data)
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
	var floor_id := str(data.environment.floor_id)
	_create_floor(_floor_color(floor_id), Materials.catalog_ground(floor_id), true)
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
	var time: String = palette.get("time", "")
	var ambient := Color("bdc6d0").lerp(sky, 0.22)
	var haze := sky.lerp(ground.lerp(Color("a9afb9"), 0.65), 0.46)
	var sunlight := Color("fff0d9").lerp(light, 0.45)
	var sun_energy := float(palette.sun)
	match time:
		"day":
			sun_energy = maxf(sun_energy, 0.72)
		"dawn", "dusk":
			sunlight = sunlight.lerp(Color("ffc18c") if time == "dawn" else Color("f39976"), 0.66)
			sun_energy = clampf(sun_energy, 0.54, 1.15)
		"night":
			sky = sky.lerp(Color("101d38"), 0.8)
			haze = haze.lerp(sky, 0.70)
			ambient = Color("7b93bd")
			sunlight = Color("b8ccf6")
			sun_energy = minf(sun_energy, 0.35)
	_apply_environment(sky, ambient, sunlight, haze, float(palette.fog) * 0.5, sun_energy, time)
	_create_floor(ground, Materials.generated_ground(palette, data.forms), false, 320.0)
	_create_boundaries("", false)
	var solids := StaticBody3D.new()
	solids.name = "GeneratedGeometry"
	add_child(solids)
	for form in data.forms:
		# Avoid covering the selected floor material with a duplicate ground plane.
		if _is_overlapping_ground(form):
			continue
		_create_form(solids, form)
	var lava_fields: Array = data.forms.filter(func(form): return form.get("surface") == "lava")
	if not lava_fields.is_empty():
		lava_fields.sort_custom(func(a, b): return int(a.w) * int(a.d) > int(b.w) * int(b.d))
		var lava: Dictionary = lava_fields[0]
		var glow := OmniLight3D.new()
		glow.light_color = Color("ff7137").lerp(Color.html(lava.color), 0.45)
		glow.light_energy = 0.9
		glow.omni_range = clampf(minf(lava.w, lava.d) * _cell_size * 0.72, 4.0, 20.0)
		glow.position = _cell_position(int(lava.x), int(lava.z)) + Vector3((float(lava.w) - 1.0) * _cell_size * 0.5, 1.25, (float(lava.d) - 1.0) * _cell_size * 0.5)
		add_child(glow)
	for index in data.collectibles.size():
		var marker: Dictionary = data.collectibles[index]
		var item := COLLECTIBLE_SCENE.instantiate() as Collectible
		item.configure(str(marker.get("kind", "generated")), str(index), Color.html(marker.color), str(marker.get("label", "")),
			marker.get("model", {}), _surface_material)
		item.position = _generated_marker_position(marker)
		add_child(item)
	for discovery in data.get("discoveries", []):
		var note := StoryTarget.new()
		note.configure(-1, {"action": "read", "target": discovery.title, "text": discovery.text, "display": _discovery_display(discovery, data.forms)})
		note.position = _generated_marker_position(discovery)
		add_child(note)
	if data.exit is Dictionary:
		var marker: Dictionary = data.exit
		var facing := 90.0 if marker.get("facing", "x") == "z" else 0.0
		_add_exit("generated", _cell_position(int(marker.x), int(marker.z)), facing, Color.html(marker.color), AppState.can_exit())
	_create_player({"cell_x": data.player_start.x, "cell_z": data.player_start.z})
	if data.has("story"):
		for index in data.story_points.size():
			var marker: Dictionary = data.story_points[index]
			var stage: Dictionary = data.story.stages[index]
			if stage.action == "collect":
				continue
			if stage.action == "read":
				stage = stage.duplicate()
				stage.display = _discovery_display(marker, data.forms)
			var target := StoryTarget.new()
			target.configure(index, stage)
			target.position = _generated_marker_position(marker)
			add_child(target)
		var first: Dictionary = data.story_points[0]
		var focus := _cell_position(int(first.x), int(first.z)) + Vector3.UP * player.position.y
		if not player.position.is_equal_approx(focus):
			player.look_at(focus)
	else:
		var closest_crab: Dictionary = {}
		var closest_model: Dictionary = {}
		for form in data.forms:
			if form.shape == "crab" and (closest_crab.is_empty() or player.position.distance_squared_to(_cell_position(int(form.x), int(form.z))) < player.position.distance_squared_to(_cell_position(int(closest_crab.x), int(closest_crab.z)))):
				closest_crab = form
			if form.has("model") and form.model.get("placement") != "inside" and (closest_model.is_empty() or player.position.distance_squared_to(_form_center(form)) < player.position.distance_squared_to(_form_center(closest_model))):
				closest_model = form
			if form.shape != "pyramid" or Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)).has_point(Vector2i(data.player_start.x, data.player_start.z)):
				continue
			var center := _cell_position(int(form.x), int(form.z))
			center += Vector3((float(form.w) - 1.0) * 0.5 * _cell_size, player.position.y, (float(form.d) - 1.0) * 0.5 * _cell_size)
			player.look_at(center)
			return
		var focus := closest_model if not closest_model.is_empty() else closest_crab
		if not focus.is_empty():
			var nearest := _form_center(focus)
			if not Vector2(nearest.x, nearest.z).is_equal_approx(Vector2(player.position.x, player.position.z)):
				player.look_at(nearest + Vector3.UP * player.position.y)

func _form_center(form: Dictionary) -> Vector3:
	return _cell_position(int(form.x), int(form.z)) + Vector3((float(form.w) - 1.0) * _cell_size * 0.5, 0, (float(form.d) - 1.0) * _cell_size * 0.5)

func _generated_marker_position(marker: Dictionary) -> Vector3:
	var position := _cell_position(int(marker.x), int(marker.z))
	position.y = Stairs.level_height(int(marker.get("floor", 1)))
	return position

func _discovery_display(marker: Dictionary, forms: Array) -> String:
	if marker.get("display") == "inscription":
		return "inscription"
	var cell := Vector2i(int(marker.x), int(marker.z))
	for form in forms:
		var interior = form.get("interior")
		if interior is Dictionary:
			var area := Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
			if area.has_point(cell):
				if form.shape == "pyramid":
					return "inscription"
				if interior.furnishing == "workshop":
					return "workbench"
	return ""

func _is_overlapping_ground(form: Dictionary) -> bool:
	return form.shape == "box" and not form.solid and form.y == 0.0 and form.h <= 0.3 \
		and form.get("surface", "stone") in ["stone", "matte"] and form.x == 0 and form.z == 0 \
		and form.w == _width and form.d == _depth

func _create_form(solids: StaticBody3D, form: Dictionary) -> void:
	var size := Vector3(float(form.w) * _cell_size, float(form.h), float(form.d) * _cell_size)
	var position := _cell_position(int(form.x), int(form.z))
	position += Vector3((size.x - _cell_size) * 0.5, float(form.y) + size.y * 0.5, (size.z - _cell_size) * 0.5)
	position.y += Stairs.level_height(int(form.get("floor", 1)))
	var color := Color.html(form.color)
	var surface: String = form.get("surface", "stone")
	if form.has("model"):
		_create_generated_model(solids, form, size, position, color)
		return
	if form.shape in Animals.KINDS:
		Animals.place(solids, form.shape, position - Vector3.UP * size.y * 0.5, _cell_size, form.get("animal_action", "idle"))
		return
	match form.shape:
		"crab":
			ScenarioScenery.crab(solids, position - Vector3.UP * size.y * 0.5, color)
			return
		"rabbit":
			ScenarioScenery.rabbit(solids, position - Vector3.UP * size.y * 0.5, color)
			return
		"stump":
			ScenarioScenery.stump(solids, position, size.y, color)
			return
		"dune":
			position.y = float(form.y)
			size.y *= 2.0
			surface = "sand"
	if form.shape == "pyramid":
		var stone := _surface_material(color, surface, true)
		stone.set_shader_parameter("sloped_masonry", true)
		Pyramid.build(solids, form, size, position - Vector3.UP * size.y * 0.5, _cell_size, stone)
		if form.get("interior") is Dictionary:
			var floor := _surface_material(color.darkened(0.20), surface, true)
			InteriorVisuals.build(solids, form, position - size * 0.5, _cell_size, _surface_material(color, surface, true), floor, _interior_occupied(form))
		return
	if form.shape in GeneratedWorldPlan.NATURE:
		VisualFactory.build_nature(solids, form.shape, size, position, color, form.get("glow", false))
		if form.solid:
			var footprint := size * Vector3(0.35, 1, 0.35) if form.shape in ["tree", "pine"] else size
			VisualFactory.add_collision_box(solids, footprint, position)
		return
	if form.get("interior") is Dictionary:
		var corner := position - size * 0.5
		var wall := _surface_material(color, str(form.get("surface", "stone")), true)
		var floor := _surface_material(color.lerp(Color("886547"), 0.54), "wood")
		InteriorVisuals.build(solids, form, corner, _cell_size, wall, floor, _interior_occupied(form))
		if form.shape in ["observatory", "greenhouse"]:
			Landmarks.build_roof(solids, form.shape, size, corner + Vector3(size.x * 0.5, 0, size.z * 0.5), color)
		elif form.shape == "building" and surface == "wood":
			Landmarks.build_roof(solids, "cabin", size, corner + Vector3(size.x * 0.5, 0, size.z * 0.5), color)
		elif form.shape in ["castle", "tower"]:
			Landmarks.build(solids, form.shape, size, position, color, int(form.get("beacon_after", 0)))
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
	if form.get("surface") == "water" and form.shape in ["box", "island_sea"] and not form.solid:
		var plane := PlaneMesh.new()
		var island: bool = form.shape == "island_sea"
		plane.size = Vector2(size.x, size.z) + (Vector2.ONE * 640.0 if island else Vector2.ZERO)
		var coast := false
		if not island and form.d == _depth and form.w < _width and (form.x == 0 or form.x + form.w == _width):
			plane.size += Vector2(320, 640)
			position.x += -160.0 if form.x == 0 else 160.0
			coast = true
		elif not island and form.w == _width and form.d < _depth and (form.z == 0 or form.z + form.d == _depth):
			plane.size += Vector2(640, 320)
			position.z += -160.0 if form.z == 0 else 160.0
			coast = true
		var water := MeshInstance3D.new()
		water.mesh = plane
		water.position = position + Vector3.UP * size.y * 0.5
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var material := _surface_material(color, "water")
		material.set_shader_parameter("water_half_size", plane.size * 0.5 if coast else Vector2(size.x, size.z) * (0.48 if island else 0.5))
		material.set_shader_parameter("surrounds_island", island)
		var inland: bool = form.x > 0 and form.z > 0 and form.x + form.w < _width and form.z + form.d < _depth
		material.set_shader_parameter("water_corner", minf(size.x, size.z) * 0.21 if inland or island else 0.0)
		water.material_override = material
		solids.add_child(water)
		return
	if form.shape == "boulder":
		_create_rock(solids, size, position, _surface_material(color, surface), form.solid)
		return
	var mesh: MeshInstance3D
	var is_landmark: bool = form.shape in GeneratedWorldPlan.LANDMARKS
	if is_landmark:
		Landmarks.build(solids, form.shape, size, position, color, int(form.get("beacon_after", 0)))
	match form.shape:
		"box", "building", "station", "market", "greenhouse", "observatory", "castle":
			mesh = VisualFactory.add_box(solids, size, position, color)
		"tower":
			mesh = VisualFactory.add_cylinder(solids, 0.34, 0.5, size.y, position, color)
			mesh.scale = Vector3(size.x, 1, size.z)
		"sphere", "dune":
			mesh = VisualFactory.add_sphere(solids, 0.5, position, color, size)
		"cylinder", "cone":
			mesh = VisualFactory.add_cylinder(solids, 0.0 if form.shape == "cone" else 0.5, 0.5, size.y, position, color)
			mesh.scale = Vector3(size.x, 1, size.z)
	if mesh.mesh is CylinderMesh:
		mesh.mesh.radial_segments = 32
	elif mesh.mesh is SphereMesh and form.shape == "sphere":
		mesh.mesh.radial_segments = 32
		mesh.mesh.rings = 16
	mesh.material_override = _surface_material(color, surface, is_landmark or (form.shape == "box" and size.y < 0.25))
	if not form.solid:
		if size.y <= 0.15:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return
	if mesh.mesh is BoxMesh:
		VisualFactory.add_collision_box(solids, size, position)
		return
	var points: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for index in points.size():
		points[index] = mesh.transform.basis * points[index]
	_add_convex_shape(solids, points, position)

func _create_generated_model(root: StaticBody3D, form: Dictionary, area: Vector3, center: Vector3, color: Color) -> void:
	var recipe: Dictionary = form.model
	if recipe.interaction > 0:
		return
	var origin := center - Vector3.UP * area.y * 0.5
	var model_size := GeneratedModel.vector(recipe.size)
	var heading := int(form.heading)
	var turned := heading % 180 != 0
	var limit := Vector3(area.z, area.y, area.x) if turned else area
	if form.get("interior") is Dictionary:
		var corner := center - area * 0.5
		InteriorVisuals.build(root, form, corner, _cell_size, _surface_material(color, form.surface, true), _surface_material(color.darkened(0.20), "wood"), _interior_occupied(form))
		model_size = Vector3(limit.x, clampf(model_size.y * 0.52, 1.5, 8.0), limit.z)
		GeneratedModelVisuals.build(root, recipe, origin + Vector3.UP * area.y, model_size, heading, _surface_material)
		return
	model_size = limit if recipe.kind == "structure" else model_size.min(limit)
	GeneratedModelVisuals.build(root, recipe, origin, model_size, heading, _surface_material)
	if recipe.placement == "passage":
		for part in GeneratedModel.passage_bounds(recipe, model_size, float(heading)):
			VisualFactory.add_collision_box(root, part.size, origin + part.get_center())
	elif form.solid:
		var collision_size := Vector3(model_size.z, model_size.y, model_size.x) if turned else model_size
		VisualFactory.add_collision_box(root, collision_size * Vector3(0.86, 0.95, 0.86), origin + Vector3.UP * collision_size.y * 0.5)

func _interior_occupied(form: Dictionary) -> Dictionary:
	var footprint := Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
	var occupied := {}
	var markers := [world_data.player_start, world_data.get("exit")]
	markers.append_array(world_data.get("story_points", []))
	markers.append_array(world_data.get("discoveries", []))
	markers.append_array(world_data.get("collectibles", []))
	var objects: Array = world_data.forms.filter(func(other): return not is_same(form, other) and (other.get("solid", false) or other.has("model")))
	for item in objects + markers:
		if not item is Dictionary:
			continue
		var cell := Vector2i(int(item.x), int(item.z))
		var area := Rect2i(cell, Vector2i(int(item.get("w", 1)), int(item.get("d", 1))))
		if not footprint.intersects(area):
			continue
		var floor := int(item.get("floor", 1))
		if not occupied.has(floor):
			occupied[floor] = []
		occupied[floor].append(area)
	return occupied

func _create_rock(solids: StaticBody3D, size: Vector3, position: Vector3, material: ShaderMaterial, blocking: bool) -> void:
	var rock := VisualFactory.BuiltinModels.place(solids, "boulder", size, position)
	var points := PackedVector3Array()
	for mesh: MeshInstance3D in rock.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		if blocking:
			var transform := solids.global_transform.affine_inverse() * mesh.global_transform
			for index in mesh.mesh.get_surface_count():
				var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]
				for vertex in vertices:
					points.append(transform * vertex - position)
	if blocking:
		_add_convex_shape(solids, points, position)

func _add_convex_shape(solids: StaticBody3D, points: PackedVector3Array, position: Vector3) -> void:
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
	else:
		Materials.apply(material, surface)
	return material

func _setup_environment(theme: String) -> void:
	var palettes := {
		"fantasy_forest": {"sky": Color("718eb0"), "ambient": Color("afbecd"), "sun": Color("ffcb98"), "fog": Color("9cabb4")},
		"abandoned_castle": {"sky": Color("171b2d"), "ambient": Color("6c7794"), "sun": Color("b9c6e4"), "fog": Color("252b3e")},
		"mars_station": {"sky": Color("3e1718"), "ambient": Color("c8785f"), "sun": Color("ffbe85"), "fog": Color("6b2f28")},
		"ancient_temple": {"sky": Color("171817"), "ambient": Color("9d875c"), "sun": Color("ffd98a"), "fog": Color("302c20")},
		"ice_cave": {"sky": Color("0b2138"), "ambient": Color("77b5db"), "sun": Color("d7f3ff"), "fog": Color("1b4861")}
	}
	var palette: Dictionary = palettes.get(theme, palettes.fantasy_forest)
	_apply_environment(palette.sky, palette.ambient, palette.sun, palette.fog, 0.013 if theme == "ice_cave" else 0.007, 1.15, "dawn" if theme == "fantasy_forest" else "")

func _apply_environment(sky: Color, ambient: Color, sunlight: Color, fog: Color, fog_density: float, sun_energy: float, time := "") -> void:
	var env := Environment.new()
	var twilight := time in ["dawn", "dusk"]
	var night := time == "night"
	var horizon := sky.lerp(sunlight, 0.35 if twilight else (0.08 if night else 0.18))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient
	env.ambient_light_energy = 0.40 if night else clampf(0.64 - sun_energy * 0.1, 0.44, 0.62)
	var sky_material := ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky_material.set_shader_parameter("zenith", sky)
	sky_material.set_shader_parameter("horizon", horizon)
	sky_material.set_shader_parameter("sun_tint", sunlight)
	sky_material.set_shader_parameter("twilight", twilight)
	sky_material.set_shader_parameter("night", night)
	env.sky = Sky.new()
	env.sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.86
	env.fog_enabled = fog_density > 0.0
	env.fog_light_color = fog.lerp(horizon, 0.35) if twilight else fog
	env.fog_light_energy = 0.75
	env.fog_density = fog_density
	env.fog_sky_affect = 0.12
	env.fog_sun_scatter = 0.14 if twilight else 0.0
	var world_environment := WorldEnvironment.new()
	world_environment.environment = env
	add_child(world_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-12.0 if twilight else -52.0, 150.0 if time == "dusk" else -28.0, 0)
	sun.light_color = sunlight
	sun.light_energy = sun_energy * 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)

func _floor_color(floor_id: String) -> Color:
	var colors := {
		"forest_ground": Color("233d2e"), "castle_stone": Color("45474c"), "mars_dust": Color("7a3e2e"),
		"temple_stone": Color("5e5745"), "ice_floor": Color("4f829a"), "snow_ground": Color("b8d4db"), "sand_ground": Color("8d7047")
	}
	return colors.get(floor_id, Color("3e4548"))

func _create_floor(floor_color: Color, material_kind: String, show_grid: bool, visual_margin := 0.0) -> void:
	var size := Vector3(_width * _cell_size, 0.4, _depth * _cell_size)
	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.collision_layer = 1
	add_child(floor_body)
	var floor_mesh := VisualFactory.add_box(floor_body, size + Vector3(visual_margin, 0, visual_margin), Vector3(0, -0.2, 0), floor_color)
	floor_mesh.material_override = _surface_material(floor_color, material_kind, false, true)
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
	_spawn_position = _cell_position(int(start.cell_x), int(start.cell_z)) + Vector3(0, 0.08, 0)
	player.position = _spawn_position
	add_child(player)

func story_position(index: int) -> Vector3:
	if world_data.story.stages[index].action == "collect":
		var closest: Collectible
		var distance := INF
		for child in get_children():
			if child is Collectible and not child.was_collected:
				var candidate := player.global_position.distance_squared_to(child.global_position)
				if candidate < distance:
					distance = candidate
					closest = child
		if is_instance_valid(closest):
			return closest.global_position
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
