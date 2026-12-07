extends Node

const INPUT := "res://tests/world_benchmark_prompts.json"
const OUTPUT := "res://build/world-benchmark-r4"
const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const StoryTarget := preload("res://scripts/gameplay/story_target.gd")

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(INPUT))
	var service := LLMWorldService.new()
	add_child(service)
	var output := OS.get_environment("AI_WORLD_BENCHMARK_OUTPUT")
	if output.is_empty():
		output = OUTPUT
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "render":
		await _render_saved_case(output, int(args[1]))
		return
	if args.size() == 2 and args[0] == "verify":
		await _verify_saved_case(output, int(args[1]))
		return
	await service.refresh_local_connection()
	var first := int(args[0]) if args.size() == 2 else 1
	var last := int(args[1]) if args.size() == 2 else cases.size()
	var indices := range(first - 1, last)
	if not args.is_empty() and args[0] == "cases":
		indices = []
		for id in args.slice(1):
			if id.is_valid_int() and int(id) >= 1 and int(id) <= cases.size():
				indices.append(int(id) - 1)
	for index in indices:
		var spec: Dictionary = cases[index]
		print("START %02d %s" % [spec.id, spec.label])
		var started := Time.get_ticks_msec()
		var options := {"size": "small", "density": "low", "difficulty": "normal"}
		options.merge(spec.get("options", {}), true)
		var result := await service.generate_world(spec.prompt, options)
		var record := {"id": spec.id, "label": spec.label, "prompt": spec.prompt, "model": service.model, "attempts": result.attempts,
			"seconds": (Time.get_ticks_msec() - started) / 1000.0, "run": output.get_file(), "options": options}
		if result.ok:
			var world: Dictionary = result.world
			record.valid = GeneratedWorldPlan.validate(world).valid
			var builder := WorldBuilder.new()
			AppState.begin_world(world, spec.prompt, "ai")
			add_child(builder)
			var stats := builder.build(world)
			record.built = is_instance_valid(builder.player) and stats.objects == world.forms.size()
			record.objective = AppState.objective_text()
			record.world = world
			record.visual_brief = result.get("visual_brief", {})
			var geometry: Array = world.forms.map(func(form): return [form.shape, form.x, form.z, form.w, form.d, form.h, form.get("interior")])
			geometry.sort_custom(func(a, b): return JSON.stringify(a) < JSON.stringify(b))
			record.layout_fingerprint = JSON.stringify([world.map, geometry]).sha256_text()
			builder.queue_free()
			await get_tree().process_frame
			AppState.clear_world()
		else:
			record.error = result.error
		var file := FileAccess.open(output.path_join("%02d.json" % spec.id), FileAccess.WRITE)
		if file == null:
			push_error("Cannot save benchmark result")
			get_tree().quit(1)
			return
		file.store_string(JSON.stringify(record, "  "))
		file.close()
		print("DONE %02d %.1fs %s" % [spec.id, record.seconds, "BUILT" if record.get("built", false) else record.get("error", "INVALID")])
	get_tree().quit()

func _verify_saved_case(output: String, index: int) -> void:
	var filename := output.path_join("%02d.json" % index)
	var record = JSON.parse_string(FileAccess.get_file_as_string(filename))
	if not record is Dictionary or not record.get("world") is Dictionary:
		get_tree().quit(1)
		return
	var world: Dictionary = record.world
	var builder := WorldBuilder.new()
	AppState.begin_world(world, str(record.prompt), "ai")
	add_child(builder)
	builder.build(world)
	for frame in 4:
		await get_tree().physics_frame
	var tested := {}
	for form in world.forms:
		var interior = form.get("interior")
		if not interior is Dictionary:
			continue
		if form.shape == "pyramid":
			tested.pyramid_entry = await _verify_pyramid_entry(builder, world, form)
		if interior.has("gate_after"):
			tested.gate = await _verify_gate(builder, world, form)
		if interior.get("floors", 1) == 2:
			tested.stairs = await _verify_stairs(builder, world, form)
	if world.exit is Dictionary and not world.collectibles.is_empty():
		var follows_count := not builder.exit_portal.active
		for item_index in world.collectibles.size():
			var marker: Dictionary = world.collectibles[item_index]
			AppState.collect("%s_%d" % [marker.get("kind", "generated"), item_index])
			follows_count = follows_count and builder.exit_portal.active == (item_index == world.collectibles.size() - 1)
		tested.exit_unlock = follows_count
	if world.has("story"):
		for target in builder.get_children():
			if not target is StoryTarget or target.step < 0 or target.target.action != "talk":
				continue
			if "сестр" not in str(target.target.target).to_lower():
				continue
			tested.sister = _verify_sister(builder, target)
			break
	record.runtime = tested
	var file := FileAccess.open(filename, FileAccess.WRITE)
	file.store_string(JSON.stringify(record, "  "))
	file.close()
	print("PHYSICS %02d %s" % [index, JSON.stringify(tested)])
	get_tree().quit(0 if tested.values().all(func(value): return value) and not tested.is_empty() else 1)

func _verify_sister(builder: WorldBuilder, target: StoryTarget) -> bool:
	var opened: Array[Dictionary] = []
	AppState.story_opened.connect(func(stage): opened.append(stage))
	target.interact(builder.player)
	if not opened.is_empty():
		return false
	for index in target.step:
		AppState.advance_story()
	target.interact(builder.player)
	return opened.size() == 1 and is_same(opened[0], target.target) and target.model.get_child_count() > 0 and target.global_position.is_equal_approx(builder.story_position(target.step))

func _verify_gate(builder: WorldBuilder, world: Dictionary, form: Dictionary) -> bool:
	var plan := InteriorPlan.new(form)
	var cell_size := float(world.map.cell_size)
	var direction := Vector2(plan.approach - plan.entrance)
	var edge := _cell_position(world, Vector2(plan.entrance) + Vector2.ONE * 0.5) + Vector3(direction.x, 0, direction.y) * (cell_size * 0.5 - 0.12)
	var step := Vector3(direction.x, 0.0, direction.y) * 0.8
	var query := PhysicsRayQueryParameters3D.create(edge + step + Vector3.UP, edge - step + Vector3.UP, 1)
	var space := builder.get_world_3d().direct_space_state
	var hit := space.intersect_ray(query)
	var closed: bool = not hit.is_empty() and hit.collider.name == "StoryGate"
	for index in int(form.interior.gate_after):
		AppState.advance_story()
	for frame in 3:
		await get_tree().physics_frame
	return closed and space.intersect_ray(query).is_empty()

func _verify_stairs(builder: WorldBuilder, world: Dictionary, form: Dictionary) -> bool:
	var plan := InteriorPlan.new(form)
	var opening := Stairs.opening(plan.footprint, form.interior.entrance)
	var scale := float(world.map.cell_size)
	var player := builder.player
	player.rotation = Vector3.ZERO
	player.position = _cell_position(world, Vector2(opening.position) + Vector2(0.5, -0.24)) + Vector3.UP * 0.025
	player.velocity = Vector3.ZERO
	for frame in 4:
		await get_tree().physics_frame
	Input.action_press("move_back")
	for frame in 150:
		await get_tree().physics_frame
		if player.position.y > Stairs.FLOOR_HEIGHT - 0.03 and player.is_on_floor() and player.position.z > _cell_position(world, Vector2(opening.end)).z + scale * 0.25:
			break
	Input.action_release("move_back")
	return absf(player.position.y - Stairs.FLOOR_HEIGHT) < 0.15 and player.is_on_floor()

func _verify_pyramid_entry(builder: WorldBuilder, world: Dictionary, form: Dictionary) -> bool:
	var shell := builder.find_child("PyramidShell", true, false) as MeshInstance3D
	var plan := InteriorPlan.new(form)
	var inward := Vector3(plan.entrance.x - plan.approach.x, 0, plan.entrance.y - plan.approach.y)
	var cell_size := float(world.map.cell_size)
	var player := builder.player
	player.position = _cell_position(world, Vector2(plan.approach) + Vector2.ONE * 0.5) + Vector3.UP * 0.025
	player.look_at(player.position + inward)
	player.velocity = Vector3.ZERO
	for frame in 4:
		await get_tree().physics_frame
	var back := plan.rooms[-1]
	if (plan.rooms[0].get_center() - plan.entrance).length_squared() > (back.get_center() - plan.entrance).length_squared():
		back = plan.rooms[0]
	Input.action_press("move_forward")
	var reached := false
	for frame in 360:
		await get_tree().physics_frame
		var map_point := Vector2(player.position.x, player.position.z) / cell_size + Vector2(world.map.width, world.map.depth) * 0.5
		if back.has_point(Vector2i(map_point.floor())):
			reached = true
			break
	Input.action_release("move_forward")
	return shell != null and shell.mesh.get_aabb().size.y > float(form.h) * 0.8 and reached

func _cell_position(world: Dictionary, cell: Vector2) -> Vector3:
	var center := Vector2(float(world.map.width), float(world.map.depth)) * 0.5
	var position := (cell - center) * float(world.map.cell_size)
	return Vector3(position.x, 0.0, position.y)

func _render_saved_case(output: String, index: int) -> void:
	var result = JSON.parse_string(FileAccess.get_file_as_string(output.path_join("%02d.json" % index)))
	if not result is Dictionary or not result.get("world") is Dictionary:
		push_error("No assembled world for this sample.")
		get_tree().quit(1)
		return
	var world: Dictionary = result.world
	var builder := WorldBuilder.new()
	AppState.begin_world(world, str(result.prompt), "ai")
	add_child(builder)
	builder.build(world)
	builder.player.set_control_enabled(false)
	var camera := Camera3D.new()
	add_child(camera)
	var span := Vector2(float(world.map.width), float(world.map.depth)) * float(world.map.cell_size)
	camera.position = Vector3(span.x * 0.32, maxf(6.0, minf(span.x, span.y) * 0.22), span.y * 0.39)
	camera.look_at(Vector3(0, 0.8, 0))
	camera.make_current()
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	get_tree().quit(image.save_png(ProjectSettings.globalize_path(output.path_join("%02d.png" % index))))

