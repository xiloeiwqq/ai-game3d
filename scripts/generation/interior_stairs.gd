extends RefCounted

const FLOOR_HEIGHT := 2.65
const MINIMUM_EXTENT := 5
const MINIMUM_HEIGHT := 5.3

static func opening(footprint: Rect2i) -> Rect2i:
	return Rect2i(footprint.position + Vector2i.ONE, Vector2i(1, 2))

static func build(root: StaticBody3D, corner: Vector3, footprint: Rect2i, cell_size: float, floor_material: Material, trim: Color) -> void:
	var gap := opening(footprint)
	var local := gap.position - footprint.position
	var lo := Vector2(local) * cell_size
	var hi := lo + Vector2(gap.size) * cell_size
	var extent := Vector2(footprint.size) * cell_size
	_deck(root, corner, Vector2.ZERO, Vector2(lo.x, extent.y), floor_material)
	_deck(root, corner, Vector2(hi.x, 0), extent, floor_material)
	_deck(root, corner, Vector2(lo.x, 0), Vector2(hi.x, lo.y), floor_material)
	_deck(root, corner, Vector2(lo.x, hi.y), Vector2(hi.x, extent.y), floor_material)

	var width := hi.x - lo.x
	var middle_x := (lo.x + hi.x) * 0.5
	var run := hi.y - lo.y
	var support := Vector3(middle_x, FLOOR_HEIGHT * 0.5, (lo.y + hi.y) * 0.5)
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
		var at := corner + Vector3(middle_x, y - 0.085, lo.y + (index + 0.5) * tread.z)
		var mesh := VisualFactory.add_box(root, tread, at, trim)
		mesh.material_override = floor_material
		var riser := VisualFactory.add_box(root, Vector3(tread.x, 0.19, 0.043), at + Vector3(0, 0.18, tread.z * 0.5), trim.darkened(0.3))
		riser.name = "StairRiser"
	# Protect the sides of the opening while keeping both ends open.
	for side_x in [lo.x + 0.05, hi.x - 0.05]:
		var railing := corner + Vector3(float(side_x), FLOOR_HEIGHT + 0.47, (lo.y + hi.y) * 0.5)
		VisualFactory.add_collision_box(root, Vector3(0.10, 0.94, run), railing)
		VisualFactory.add_box(root, Vector3(0.12, 0.09, run), railing + Vector3.UP * 0.42, trim)
		for index in 3:
			VisualFactory.add_box(root, Vector3(0.08, 0.9, 0.08), railing + Vector3.BACK * (index - 1) * (run * 0.46), trim)

static func _deck(root: StaticBody3D, corner: Vector3, lo: Vector2, hi: Vector2, material: Material) -> void:
	var extent := hi - lo
	var middle := (lo + hi) * 0.5
	var position := corner + Vector3(middle.x, FLOOR_HEIGHT - 0.09, middle.y)
	var size := Vector3(extent.x, 0.18, extent.y)
	var mesh := VisualFactory.add_box(root, size, position, Color.WHITE)
	mesh.material_override = material
	VisualFactory.add_collision_box(root, size, position)
