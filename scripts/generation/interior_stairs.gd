extends RefCounted

const FLOOR_HEIGHT := 2.65
const MINIMUM_EXTENT := 5
const MINIMUM_HEIGHT := 5.3
const MAX_FLOORS := 8
const STYLES := ["straight", "spiral"]

static func level_height(floor: int) -> float:
	return (floor - 1) * FLOOR_HEIGHT

static func style(form: Dictionary) -> String:
	return form.get("interior", {}).get("stairs", "straight")

static func minimum_extent(form: Dictionary) -> int:
	if form.interior.layout == "rooms":
		return 8
	return 6 if style(form) == "spiral" else MINIMUM_EXTENT

static func fit_dimensions(form: Dictionary) -> void:
	var minimum := minimum_extent(form)
	form.w = maxi(int(form.w), minimum)
	form.d = maxi(int(form.d), minimum)
	form.h = maxf(float(form.h), level_height(int(form.interior.floors) + 1))

static func opening(footprint: Rect2i, entrance: String, style := "straight") -> Rect2i:
	if style == "spiral":
		# The shaft leaves the centreline from each entrance free.
		return Rect2i(footprint.position + Vector2i.ONE, Vector2i(2, 2))
	var gap := Rect2i(footprint.position + Vector2i.ONE, Vector2i(1, 2))
	var west_entry := footprint.position + Vector2i(1, footprint.size.y / 2)
	if entrance == "west" and gap.has_point(west_entry):
		gap.position += Vector2i.RIGHT
	return gap

static func lower_approach(gap: Rect2i, style: String) -> Vector2i:
	return upper_landing(gap, style) if style == "spiral" else gap.position + Vector2i.RIGHT

static func upper_landing(gap: Rect2i, style: String) -> Vector2i:
	return Vector2i(gap.position.x + (1 if style == "spiral" else 0), gap.end.y)

static func build(root: StaticBody3D, corner: Vector3, footprint: Rect2i, cell_size: float, floor_material: Material, trim: Color, entrance: String, style := "straight", final_flight := true, open_shaft := false) -> void:
	var gap := opening(footprint, entrance, style)
	var local := gap.position - footprint.position
	var lo := Vector2(local) * cell_size
	var hi := lo + Vector2(gap.size) * cell_size
	var extent := Vector2(footprint.size) * cell_size
	if not open_shaft or final_flight:
		_deck(root, corner, Vector2.ZERO, Vector2(lo.x, extent.y), floor_material)
		_deck(root, corner, Vector2(hi.x, 0), extent, floor_material)
		_deck(root, corner, Vector2(lo.x, 0), Vector2(hi.x, lo.y), floor_material)
		_deck(root, corner, Vector2(lo.x, hi.y), Vector2(hi.x, extent.y), floor_material)
	if style == "spiral":
		_build_spiral(root, corner, lo, hi, floor_material, trim, final_flight)
		return

	var width := hi.x - lo.x
	var middle_x := (lo.x + hi.x) * 0.5
	# The lower landing can be entered from its side at the center of the
	# approach cell. Leave enough flat ground before the slope for the capsule.
	var lower_landing := cell_size * 0.5 + 0.25
	var ramp_start := lo.y + lower_landing
	var run := hi.y - ramp_start
	_deck(root, corner - Vector3.UP * FLOOR_HEIGHT, lo, Vector2(hi.x, ramp_start), floor_material)
	var support := Vector3(middle_x, FLOOR_HEIGHT * 0.5, (ramp_start + hi.y) * 0.5)
	var angle := atan2(FLOOR_HEIGHT, run)
	var rotation := Vector3(-angle, 0, 0)
	var under := Basis.from_euler(rotation) * Vector3.DOWN * 0.055
	var ramp := VisualFactory.add_collision_box(root, Vector3(width, 0.11, Vector2(run, FLOOR_HEIGHT).length()), corner + support + under)
	ramp.name = "StairSlope"
	ramp.rotation = rotation
	var steps := 15
	for index in steps:
		var tread := Vector3(width - 0.06, 0.17, run / steps)
		var y := float(index) * FLOOR_HEIGHT / steps
		var at := corner + Vector3(middle_x, y - 0.085, ramp_start + (index + 0.5) * tread.z)
		var mesh := VisualFactory.add_box(root, tread, at, trim)
		mesh.material_override = floor_material
		var riser := VisualFactory.add_box(root, Vector3(tread.x, 0.19, 0.043), at + Vector3(0, 0.18, tread.z * 0.5), trim.darkened(0.3))
		riser.name = "StairRiser"
	# Protect the sides of the opening while keeping both ends open.
	var rail_start := lo.y if final_flight else ramp_start
	var rail_length := hi.y - rail_start
	for side_x in [lo.x + 0.05, hi.x - 0.05]:
		var railing := corner + Vector3(float(side_x), FLOOR_HEIGHT + 0.47, (rail_start + hi.y) * 0.5)
		VisualFactory.add_collision_box(root, Vector3(0.10, 0.94, rail_length), railing)
		VisualFactory.add_box(root, Vector3(0.12, 0.09, rail_length), railing + Vector3.UP * 0.42, trim)
		for index in 3:
			VisualFactory.add_box(root, Vector3(0.08, 0.9, 0.08), railing + Vector3.BACK * (index - 1) * (rail_length * 0.46), trim)

static func _build_spiral(root: StaticBody3D, corner: Vector3, lo: Vector2, hi: Vector2, material: Material, trim: Color, final_flight: bool) -> void:
	var middle := (lo + hi) * 0.5
	var origin := corner + Vector3(middle.x, 0, middle.y)
	var radius := minf(hi.x - lo.x, hi.y - lo.y) * 0.5 - 0.04
	var inner := 0.43
	var steps := 24
	var ramp := SurfaceTool.new()
	ramp.begin(Mesh.PRIMITIVE_TRIANGLES)
	var treads := SurfaceTool.new()
	treads.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in steps:
		var a := TAU * index / steps
		var b := TAU * (index + 1) / steps
		var low := FLOOR_HEIGHT * index / steps
		var high := FLOOR_HEIGHT * (index + 1) / steps
		var ia := _radial(a, inner, low)
		var oa := _radial(a, radius, low)
		var ib := _radial(b, inner, high)
		var ob := _radial(b, radius, high)
		_quad(ramp, ia, oa, ob, ib)
		_quad(treads, ia, oa, ob - Vector3.UP * (high - low), ib - Vector3.UP * (high - low))
		_quad(treads, ib - Vector3.UP * (high - low), ob - Vector3.UP * (high - low), ob, ib)
		_quad(treads, ia - Vector3.UP * 0.13, ib - Vector3.UP * 0.13, ob - Vector3.UP * 0.13, oa - Vector3.UP * 0.13)
		_quad(treads, oa, oa - Vector3.UP * 0.13, ob - Vector3.UP * 0.13, ob)
		if index >= 2 and index < steps - 2:
			var start := origin + oa + Vector3.UP * 0.91
			var end := origin + ob + Vector3.UP * 0.91
			var span := end - start
			var rail := VisualFactory.add_box(root, Vector3(0.06, 0.06, span.length()), (start + end) * 0.5, trim)
			rail.basis = Basis.looking_at(span)
			var guard := VisualFactory.add_collision_box(root, Vector3(0.08, 0.92, span.length() + 0.04), rail.position - Vector3.UP * 0.44)
			guard.basis = rail.basis
			if index % 3 == 0:
				VisualFactory.add_box(root, Vector3(0.06, 0.91, 0.06), origin + oa + Vector3.UP * 0.455, trim)
	_spiral_landing(ramp, treads, 0.0, inner + 0.44, radius, hi.y - middle.y + 0.10)
	if final_flight:
		_spiral_landing(ramp, treads, FLOOR_HEIGHT, inner + 0.44, radius, hi.y - middle.y + 0.10)
	var ramp_shape := ramp.commit().create_trimesh_shape()
	ramp_shape.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.name = "SpiralSlope"
	collision.shape = ramp_shape
	collision.position = origin
	root.add_child(collision, true)
	treads.generate_normals()
	var surface := MeshInstance3D.new()
	surface.mesh = treads.commit()
	surface.material_override = material
	surface.position = origin
	root.add_child(surface)
	VisualFactory.add_cylinder(root, 0.28, 0.28, FLOOR_HEIGHT, origin + Vector3.UP * FLOOR_HEIGHT * 0.5, trim.darkened(0.2))
	VisualFactory.add_collision_box(root, Vector3(0.50, FLOOR_HEIGHT, 0.50), origin + Vector3.UP * FLOOR_HEIGHT * 0.5)
static func _spiral_landing(ramp: SurfaceTool, treads: SurfaceTool, height: float, inner: float, outer: float, end: float) -> void:
	# Continue the helix slope across the threshold before meeting the flat deck.
	var inner_left := Vector3(-0.68, height - 0.30, inner)
	var inner_right := Vector3(0.68, height + 0.12, inner)
	var outer_left := Vector3(-0.68, height - 0.17, outer)
	var outer_right := Vector3(0.68, height + 0.12, outer)
	for surface in [ramp, treads]:
		_quad(surface, inner_left, outer_left, outer_right, inner_right)
		_quad(surface, outer_left, Vector3(-0.68, height, end), Vector3(0.68, height, end), outer_right)

static func _radial(angle: float, radius: float, height: float) -> Vector3:
	return Vector3(sin(angle) * radius, height, cos(angle) * radius)

static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point in [a, c, b, a, d, c]:
		surface.set_uv(Vector2(point.x, point.z))
		surface.add_vertex(point)

static func _deck(root: StaticBody3D, corner: Vector3, lo: Vector2, hi: Vector2, material: Material) -> void:
	var extent := hi - lo
	var middle := (lo + hi) * 0.5
	var position := corner + Vector3(middle.x, FLOOR_HEIGHT - 0.09, middle.y)
	var size := Vector3(extent.x, 0.18, extent.y)
	var mesh := VisualFactory.add_box(root, size, position, Color.WHITE)
	mesh.material_override = material
	VisualFactory.add_collision_box(root, size, position)
