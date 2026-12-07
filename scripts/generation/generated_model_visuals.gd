extends RefCounted

const Recipe := preload("res://scripts/generation/generated_model.gd")
const Anatomy := preload("res://scripts/generation/creature_geometry.gd")
const Characters := preload("res://scripts/generation/builtin_characters.gd")
const AssetLibrary := preload("res://scripts/generation/asset_library.gd")

static func build(root: Node3D, model: Dictionary, origin: Vector3, size: Vector3, heading: float, surface_material := Callable()) -> Node3D:
	if model.kind == "creature":
		model = Anatomy.assemble(model, size)
	var mount := Node3D.new()
	mount.name = "GeneratedModel"
	mount.set_meta("subject", model.name)
	mount.set_meta("recipe_id", model.id)
	mount.position = origin
	mount.rotation.y = deg_to_rad(heading)
	root.add_child(mount, true)
	if model.has("avatar"):
		mount.rotate_y(PI)
		var player := Characters.place(mount, model.avatar, size.y)
		player.play(Characters.WALK if model.motion == "walk" else Characters.IDLE)
		return mount
	var figure := Node3D.new()
	mount.add_child(figure)
	var animated: Array[Node3D] = []
	var bounds := Recipe.part_bounds(model, size)
	var main: Dictionary = model.parts[0]
	var main_volume := bounds[0].get_volume()
	for index in model.parts.size():
		var part: Dictionary = model.parts[index]
		var instance := MeshInstance3D.new()
		instance.mesh = _profile(part.outline) if part.mesh == "profile" else _mesh(part.mesh)
		instance.position = Recipe.vector(part.p) * size
		instance.scale = Recipe.vector(part.s) * size
		instance.rotation = Recipe.vector(part.r) * (PI / 180.0)
		instance.set_meta("part", part.label)
		var color := Color.html(part.color)
		if model.kind in ["creature", "character"] and index > 0 and main_volume > 0.0001:
			var detail := bounds[index]
			var small := detail.get_volume() < main_volume * 0.24
			if small and part.color == main.color and part.finish not in ["glass", "glow"]:
				color = color.darkened(0.26 if part.p[1] < 0.52 else 0.14)
			if small and (part.color != main.color or part.finish in ["glass", "glow"]) and main.finish not in ["glass", "water"] and bounds[0].encloses(detail):
				instance.position += _expose_detail(bounds[0], detail, part.finish in ["glass", "glow"])
		instance.material_override = _material(part.finish, color, surface_material)
		if model.placement == "passage" and bounds[index].intersects(AABB(Vector3(-Recipe.PASSAGE_HALF_WIDTH, -128, -128), Vector3(Recipe.PASSAGE_HALF_WIDTH * 2, 128 + Recipe.PASSAGE_HEIGHT, 256))):
			instance.mesh = _cut_passage(instance.mesh, instance.transform)
			if instance.mesh.get_surface_count() == 0:
				instance.free()
				continue
			instance.transform = Transform3D.IDENTITY
		if part.move == "fixed":
			figure.add_child(instance)
			continue
		var joint := Node3D.new()
		joint.position = instance.position
		joint.set_meta("side", 1.0 if part.move == "left" else -1.0)
		instance.position = Vector3.ZERO
		joint.add_child(instance)
		figure.add_child(joint)
		animated.append(joint)
	if model.kind in ["creature", "terrain_form"] and model.placement != "passage":
		_fit_figure(mount, figure, size)
	if model.motion != "still":
		_animate(figure, animated, model.motion, size.y, origin)
	return mount

static func _fit_figure(mount: Node3D, figure: Node3D, size: Vector3) -> void:
	# Individual coordinates may be valid even when their rotated meshes as a
	# whole extend several cells beyond the footprint reserved by the plan.
	var bounds := AssetLibrary.mesh_bounds(figure)
	if not bounds.has_volume():
		return
	var available := size / bounds.size
	var factor := minf(1.0, minf(available.x, minf(available.y, available.z)))
	var center := bounds.get_center() * factor
	var slack := (size - bounds.size * factor).max(Vector3.ZERO) * 0.5
	var target := Vector3(clampf(center.x, -slack.x, slack.x), clampf(center.y, size.y * 0.5 - slack.y, size.y * 0.5 + slack.y), clampf(center.z, -slack.z, slack.z))
	var offset := target - center
	if is_equal_approx(factor, 1.0) and offset.is_zero_approx():
		return
	var fitted := Node3D.new()
	fitted.scale = Vector3.ONE * factor
	fitted.position = offset
	mount.add_child(fitted)
	figure.reparent(fitted, false)

static func _mesh(kind: String) -> PrimitiveMesh:
	match kind:
		"ellipsoid":
			var sphere := SphereMesh.new()
			sphere.radial_segments = 24
			sphere.rings = 12
			return sphere
		"cylinder", "cone":
			var cylinder := CylinderMesh.new()
			cylinder.height = 1.0
			cylinder.top_radius = 0.0 if kind == "cone" else 0.5
			cylinder.radial_segments = 20
			return cylinder
		"capsule":
			var capsule := CapsuleMesh.new()
			capsule.height = 1.0
			capsule.radius = 0.28
			capsule.radial_segments = 16
			capsule.rings = 8
			return capsule
		"torus":
			var torus := TorusMesh.new()
			torus.inner_radius = 0.37
			torus.outer_radius = 0.50
			torus.rings = 24
			torus.ring_segments = 12
			return torus
		"wedge":
			var wedge := PrismMesh.new()
			wedge.size = Vector3.ONE
			return wedge
	return BoxMesh.new()

static func _profile(outline: Array) -> ArrayMesh:
	var points := Recipe.outline(outline)
	var triangles := Geometry2D.triangulate_polygon(points)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(0, triangles.size(), 3):
		var a := points[triangles[index]]
		var b := points[triangles[index + 1]]
		var c := points[triangles[index + 2]]
		_triangle(surface, [Vector3(a.x, a.y, 0.5), Vector3(c.x, c.y, 0.5), Vector3(b.x, b.y, 0.5)])
		_triangle(surface, [Vector3(a.x, a.y, -0.5), Vector3(b.x, b.y, -0.5), Vector3(c.x, c.y, -0.5)])
	for index in points.size():
		var a := points[index]
		var b := points[(index + 1) % points.size()]
		var front_a := Vector3(a.x, a.y, 0.5)
		var front_b := Vector3(b.x, b.y, 0.5)
		var back_a := Vector3(a.x, a.y, -0.5)
		var back_b := Vector3(b.x, b.y, -0.5)
		_triangle(surface, [front_a, front_b, back_b])
		_triangle(surface, [front_a, back_b, back_a])
	surface.generate_normals()
	return surface.commit()

static func _triangle(surface: SurfaceTool, vertices: Array) -> void:
	for vertex: Vector3 in vertices:
		surface.set_uv(Vector2(vertex.x, vertex.y) + Vector2.ONE * 0.5)
		surface.add_vertex(vertex)

static func _cut_passage(mesh: Mesh, transform: Transform3D) -> ArrayMesh:
	var faces := mesh.get_faces()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var width := Recipe.PASSAGE_HALF_WIDTH
	var headroom := Recipe.PASSAGE_HEIGHT
	var emitted := false
	for index in range(0, faces.size(), 3):
		var polygon := PackedVector3Array([transform * faces[index], transform * faces[index + 1], transform * faces[index + 2]])
		var first := _clip_polygon(polygon, 0, -width, -1.0)
		var second := _clip_polygon(polygon, 0, width, 1.0)
		var over := _clip_polygon(polygon, 1, headroom, 1.0)
		over = _clip_polygon(_clip_polygon(over, 0, -width, 1.0), 0, width, -1.0)
		for piece in [first, second, over]:
			for triangle in range(1, piece.size() - 1):
				_triangle(surface, [piece[0], piece[triangle], piece[triangle + 1]])
				emitted = true
	if emitted:
		surface.generate_normals()
		return surface.commit()
	return ArrayMesh.new()

static func _clip_polygon(polygon: PackedVector3Array, axis: int, boundary: float, sign_value: float) -> PackedVector3Array:
	var output := PackedVector3Array()
	if polygon.is_empty():
		return output
	var before := polygon[-1]
	var previous_distance := (before[axis] - boundary) * sign_value
	for vertex in polygon:
		var distance := (vertex[axis] - boundary) * sign_value
		if (previous_distance >= 0.0) != (distance >= 0.0):
			output.append(before.lerp(vertex, previous_distance / (previous_distance - distance)))
		if distance >= 0.0:
			output.append(vertex)
		before = vertex
		previous_distance = distance
	return output

static func _expose_detail(shell: AABB, detail: AABB, translucent: bool) -> Vector3:
	var from := detail.get_center()
	var delta := Vector3.ZERO
	var faces := [
		{ "axis": 2, "sign": -1, "distance": from.z - shell.position.z },
		{ "axis": 0, "sign": -1, "distance": from.x - shell.position.x },
		{ "axis": 0, "sign": 1, "distance": shell.end.x - from.x },
		{ "axis": 1, "sign": 1, "distance": shell.end.y - from.y },
		{ "axis": 2, "sign": 1, "distance": shell.end.z - from.z }
	]
	if not translucent or from.z >= shell.get_center().z - shell.size.z * 0.12:
		faces.sort_custom(func(a, b): return a.distance < b.distance)
	var face: Dictionary = faces[0]
	var axis: int = face.axis
	var offset: float = detail.size[axis] * (0.50 if translucent else 0.15)
	delta[axis] = float(face.sign) * (float(face.distance) + offset)
	return delta

static func _material(finish: String, color: Color, surface_material: Callable) -> Material:
	match finish:
		"glow":
			return VisualFactory.material(color, 0.0, 0.58, 0.72)
		"glass":
			color.a = 0.76
			return VisualFactory.material(color, 0.20, 0.20, 0.12, true)
		"water":
			color.a = 0.58
			return VisualFactory.material(color, 0.20, 0.20, 0.0, true)
		"wood", "stone", "metal":
			if surface_material.is_valid():
				return surface_material.call(color, finish)
	color.v = minf(color.v, 0.84)
	return VisualFactory.material(color.darkened(0.15 if color.s > 0.58 else 0.06), 0.0, 0.88)

static func _animate(figure: Node3D, joints: Array[Node3D], motion: String, height: float, origin: Vector3) -> void:
	var offset := float(posmod(hash(origin), 40)) * 0.17
	var tween := figure.create_tween().set_loops()
	var period: float = {"breathe": 3.2, "walk": 2.6, "fly": 2.0, "swim": 3.4}[motion]
	tween.tween_method(func(phase: float) -> void:
		var cycle := phase + offset
		match motion:
			"breathe":
				figure.scale.y = 1.0 + sin(cycle) * 0.016
			"walk":
				figure.position.x = sin(cycle) * 0.25
				figure.position.y = absf(sin(cycle * 4.0)) * minf(0.09, height * 0.04)
			"fly":
				figure.position.y = (sin(cycle) + 1.0) * minf(0.28, height * 0.12)
			"swim":
				figure.position.x = sin(cycle) * 0.32
				figure.rotation.y = sin(cycle) * 0.36
		for joint in joints:
			var side: float = joint.get_meta("side")
			if motion == "fly":
				joint.rotation.z = side * sin(cycle * 3.0) * 0.38
			elif motion == "walk":
				joint.rotation.x = side * sin(cycle * 4.0) * 0.24
			elif motion == "swim":
				joint.rotation.y = side * sin(cycle * 2.0) * 0.19
	, 0.0, TAU, period)
