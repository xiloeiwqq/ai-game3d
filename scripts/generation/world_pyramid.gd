extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")

static func chamber_height(form: Dictionary) -> float:
	return Stairs.level_height(int(form.interior.floors) + 1) if form.interior.get("floors", 1) > 1 else clampf(form.h, 2.65, 3.25)

static func chamber_inset(cell_size: float) -> float:
	return cell_size * 0.82

static func build(root: StaticBody3D, form: Dictionary, size: Vector3, base: Vector3, cell_size: float, material: ShaderMaterial) -> void:
	var interior := form.get("interior") is Dictionary
	var peak := maxf(size.y, minf(size.x, size.z) * 0.60)
	var entrance_side := -1
	var opening_width := 0.0
	var opening_height := 0.0
	var doorway := Vector3.ZERO
	if interior:
		var plan := InteriorPlan.new(form)
		entrance_side = InteriorPlan.SIDES.find(form.interior.entrance)
		var height := chamber_height(form)
		# Keep the entire chamber, including the ceiling corners, under the sloped shell.
		peak = maxf(peak, (height + 0.25) * maxf(size.x, size.z) * 0.5 / (chamber_inset(cell_size) - 0.12))
		opening_width = cell_size * 0.5
		opening_height = minf(height - 0.22, 2.4)
		var offset := (Vector2(plan.entrance - plan.footprint.position) + Vector2.ONE * 0.5) * cell_size
		doorway = Vector3(offset.x - size.x * 0.5, 0, offset.y - size.z * 0.5)
	var sides := [Vector3.BACK, Vector3.LEFT, Vector3.FORWARD, Vector3.RIGHT]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var apex := Vector3.UP * peak
	for index in sides.size():
		var outward: Vector3 = sides[index]
		var along := Vector3.RIGHT if outward.x == 0.0 else Vector3.BACK
		var center := outward * (size.x * 0.5 if outward.x != 0.0 else size.z * 0.5)
		var half := (size.x * 0.5 if outward.x == 0.0 else size.z * 0.5)
		var left := center - along * half
		var right := center + along * half
		if index != entrance_side:
			_triangle(surface, left, right, apex, outward)
			continue
		var fraction := opening_height / peak
		var high_left := left.lerp(apex, fraction)
		var high_right := right.lerp(apex, fraction)
		var offset := doorway.dot(along)
		var low_gap_left := center + along * (offset - opening_width)
		var low_gap_right := center + along * (offset + opening_width)
		var shift := Vector3.UP * opening_height - center * fraction
		var high_gap_left := low_gap_left + shift
		var high_gap_right := low_gap_right + shift
		_triangle(surface, high_left, high_right, apex, outward)
		_triangle(surface, left, low_gap_left, high_gap_left, outward)
		_triangle(surface, left, high_gap_left, high_left, outward)
		_triangle(surface, low_gap_right, right, high_right, outward)
		_triangle(surface, low_gap_right, high_right, high_gap_right, outward)
	var mesh := surface.commit()
	var shell := MeshInstance3D.new()
	shell.name = "PyramidShell"
	shell.position = base
	shell.mesh = mesh
	shell.material_override = material
	root.add_child(shell, true)
	if form.solid:
		var collision := CollisionShape3D.new()
		collision.name = "PyramidSlopes"
		collision.shape = mesh.create_trimesh_shape()
		collision.position = base
		root.add_child(collision, true)

static func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal.dot(outward) < 0:
		var swap := b
		b = c
		c = swap
		normal = -normal
	for vertex in [a, b, c]:
		surface.set_normal(normal)
		surface.add_vertex(vertex)
