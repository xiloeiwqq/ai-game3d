extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const StoryGate := preload("res://scripts/gameplay/story_gate.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const THICKNESS := 0.24

static func build(root: StaticBody3D, form: Dictionary, corner: Vector3, cell_size: float, wall_material: Material, floor_material: Material) -> void:
	var plan := InteriorPlan.new(form)
	var height := float(form.h)
	var extent := Vector2(plan.footprint.size) * cell_size
	var center := corner + Vector3(extent.x * 0.5, 0, extent.y * 0.5)
	var color := Color.html(form.color)
	var trim := color.lerp(Color("ab9374"), 0.5)
	var floor := VisualFactory.add_box(root, Vector3(extent.x, 0.035, extent.y), center, color)
	floor.material_override = floor_material
	_panel(root, Vector3(extent.x + 0.22, 0.22, extent.y + 0.22), center + Vector3.UP * (height + 0.06), wall_material)
	VisualFactory.add_box(root, Vector3(extent.x + 0.36, 0.085, extent.y + 0.36), center + Vector3.UP * (height + 0.175), trim.darkened(0.32))
	for segment in plan.segments:
		var rect: Rect2i = segment.rect
		var local := rect.position - plan.footprint.position
		var lo := Vector2(local) * cell_size
		var hi := lo + Vector2(rect.size) * cell_size
		var horizontal: bool = segment.horizontal
		var outward := Vector3.ZERO
		if horizontal:
			if local.y == 0:
				outward = Vector3.FORWARD
				hi.y = lo.y + THICKNESS
			elif rect.end.y == plan.footprint.end.y:
				outward = Vector3.BACK
				lo.y = hi.y - THICKNESS
			else:
				lo.y += (cell_size - THICKNESS) * 0.5
				hi.y = lo.y + THICKNESS
				if local.x == 1:
					lo.x -= cell_size
				if rect.end.x == plan.footprint.end.x - 1:
					hi.x += cell_size
		else:
			if local.x == 0:
				outward = Vector3.LEFT
				hi.x = lo.x + THICKNESS
			elif rect.end.x == plan.footprint.end.x:
				outward = Vector3.RIGHT
				lo.x = hi.x - THICKNESS
			else:
				lo.x += (cell_size - THICKNESS) * 0.5
				hi.x = lo.x + THICKNESS
			if local.y == 1:
				lo.y -= cell_size
			if rect.end.y == plan.footprint.end.y - 1:
				hi.y += cell_size
		var middle := (lo + hi) * 0.5
		var span := hi - lo
		var position := corner + Vector3(middle.x, height * 0.5, middle.y)
		_panel(root, Vector3(span.x, height, span.y), position, wall_material)
		VisualFactory.add_box(root, Vector3(span.x + 0.045, 0.09, span.y + 0.045), position - Vector3.UP * (height * 0.5 - 0.06), trim.darkened(0.37))
		if outward != Vector3.ZERO:
			_facade(root, position, span.x if horizontal else span.y, outward, height, trim)

	var doorway := Vector2(plan.entrance - plan.footprint.position) * cell_size + Vector2.ONE * (cell_size * 0.5)
	var outside := Vector2(plan.approach - plan.entrance)
	doorway += outside * (cell_size * 0.5 - THICKNESS * 0.5)
	var opening_height := minf(height - 0.22, 2.4)
	var wide_along_x := outside.y != 0.0
	var lintel := Vector3(cell_size, height - opening_height, THICKNESS)
	if not wide_along_x:
		lintel = Vector3(lintel.z, lintel.y, lintel.x)
	var door := corner + Vector3(doorway.x, 0, doorway.y)
	_panel(root, lintel, door + Vector3.UP * ((opening_height + height) * 0.5), wall_material)
	var jamb := Vector3(0.10, opening_height, 0.38) if wide_along_x else Vector3(0.38, opening_height, 0.10)
	var tangent := Vector3.RIGHT if wide_along_x else Vector3.BACK
	for side in [-1, 1]:
		VisualFactory.add_box(root, jamb, door + tangent * (cell_size * 0.5 - 0.04) * float(side) + Vector3.UP * (opening_height * 0.5), trim)
	if form.interior.has("gate_after"):
		var gate := StoryGate.new()
		gate.name = "StoryGate"
		gate.position = door
		gate.collision_layer = 1
		gate.configure(int(form.interior.gate_after), Vector3(cell_size, opening_height, THICKNESS) if wide_along_x else Vector3(THICKNESS, opening_height, cell_size), wide_along_x, trim)
		root.add_child(gate)
	var sign_position := door + Vector3(outside.x, 0, outside.y) * 0.24 + Vector3.UP * (opening_height + 0.12)
	var label := Label3D.new()
	label.text = "ВХОД"
	label.font_size = 54
	label.pixel_size = 0.003
	label.modulate = Color("f3cf8c")
	label.visibility_range_end = 28.0
	root.add_child(label)
	label.position = sign_position
	label.rotation.y = atan2(outside.x, outside.y)
	var two_floors: bool = form.interior.get("floors", 1) == 2
	if two_floors:
		Stairs.build(root, corner, plan.footprint, cell_size, floor_material, trim)
	for index in plan.rooms.size():
		var room := plan.rooms[index]
		var local_center := Vector2(room.position - plan.footprint.position) + Vector2(room.size) * 0.5
		var ceiling := Stairs.FLOOR_HEIGHT if two_floors else height
		var lamp_position := corner + Vector3(local_center.x * cell_size, ceiling - 0.28, local_center.y * cell_size)
		VisualFactory.add_box(root, Vector3(0.75, 0.16, 0.32), lamp_position, Color("ffdd9f"), Vector3.ZERO, 0.13, 0.85)
		VisualFactory.add_box(root, Vector3(0.13, 0.26, 0.13), lamp_position + Vector3.UP * 0.17, trim)
		var lamp := OmniLight3D.new()
		lamp.position = lamp_position - Vector3.UP * 0.25
		lamp.light_color = Color("ffcf94")
		lamp.light_energy = 1.65
		lamp.omni_range = clampf(Vector2(room.size).length() * cell_size * 0.62, 4.5, 9.5)
		root.add_child(lamp)
		if not two_floors:
			_furnish(root, room.position - plan.footprint.position, corner, cell_size, str(form.interior.furnishing), trim)
		else:
			var upstairs_light := lamp.duplicate() as OmniLight3D
			upstairs_light.position.y = height - 0.43
			root.add_child(upstairs_light)

static func _facade(root: Node3D, middle: Vector3, width: float, outward: Vector3, height: float, trim: Color) -> void:
	var windows := clampi(int(width / 2.6), 1, 6)
	var span := width / windows
	var rotation := Vector3(0, atan2(outward.x, outward.z), 0)
	var tangent := Vector3.RIGHT if outward.x == 0.0 else Vector3.BACK
	var pane_width := minf(span * 0.55, 1.3)
	var pane_height := minf(height * 0.33, 1.35)
	for index in windows:
		var center := middle + tangent * ((index + 0.5) * span - width * 0.5)
		center += outward * (THICKNESS * 0.5 + 0.045)
		VisualFactory.add_box(root, Vector3(pane_width + 0.15, pane_height + 0.14, 0.09), center, trim.darkened(0.18), rotation)
		for side in [-1, 1]:
			var pane := center + tangent * (float(side) * pane_width * 0.25) + outward * 0.051
			VisualFactory.add_box(root, Vector3(pane_width * 0.44, pane_height, 0.027), pane, Color("a28f75"), rotation, 0.12, 0.22)

static func _panel(root: StaticBody3D, size: Vector3, position: Vector3, material: Material) -> void:
	var mesh := VisualFactory.add_box(root, size, position, Color.WHITE)
	mesh.material_override = material
	VisualFactory.add_collision_box(root, size, position)

static func _furnish(root: Node3D, local: Vector2i, corner: Vector3, cell_size: float, kind: String, accent: Color) -> void:
	var back := corner + Vector3(float(local.x) * cell_size - 0.32, 0, (float(local.y) + 0.5) * cell_size)
	var brown := Color("6c4c35").lerp(accent, 0.22)
	match kind:
		"archive":
			VisualFactory.add_box(root, Vector3(0.32, 1.85, 1.46), back + Vector3(-0.18, 0.925, 0), brown.darkened(0.45))
			for row in 3:
				var shelf := back + Vector3(0, 0.23 + row * 0.56, 0)
				VisualFactory.add_box(root, Vector3(0.46, 0.065, 1.42), shelf, brown)
				for volume in 5:
					var cover: Color = [Color("65473d"), Color("47585b"), Color("7f694d")][ (volume + row) % 3]
					var book_height := 0.24 + float((volume * 3 + row) % 4) * 0.04
					VisualFactory.add_box(root, Vector3(0.24, book_height, 0.13), shelf + Vector3(0.035, book_height * 0.5 + 0.032, -0.45 + volume * 0.19), cover)
		"storage":
			for index in 2:
				var pos := back + Vector3(0, 0.305, (index - 0.5) * 0.69)
				VisualFactory.add_box(root, Vector3(0.55, 0.61, 0.59), pos, brown)
				VisualFactory.add_box(root, Vector3(0.57, 0.08, 0.62), pos + Vector3.UP * 0.24, brown.lightened(0.19))
		"workshop", "hall":
			var height := 0.8 if kind == "workshop" else 0.48
			VisualFactory.add_box(root, Vector3(0.49, 0.12, 1.48), back + Vector3.UP * height, brown)
			for side in [-1, 1]:
				VisualFactory.add_box(root, Vector3(0.35, height, 0.10), back + Vector3(0, height * 0.5, float(side) * 0.59), brown.darkened(0.38))

