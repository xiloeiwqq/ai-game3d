extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const StoryGate := preload("res://scripts/gameplay/story_gate.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const Models := preload("res://scripts/generation/builtin_models.gd")
const Pyramid := preload("res://scripts/generation/world_pyramid.gd")
const THICKNESS := 0.24

static func build(root: StaticBody3D, form: Dictionary, corner: Vector3, cell_size: float, wall_material: Material, floor_material: Material, occupied := {}) -> void:
	var plan := InteriorPlan.new(form)
	var floors := int(form.interior.get("floors", 1))
	var open_shaft: bool = form.interior.get("open_shaft", false)
	var pyramid: bool = form.shape == "pyramid"
	var height := Pyramid.chamber_height(form) if pyramid else float(form.h)
	var inset := Pyramid.chamber_inset(cell_size) if pyramid else 0.0
	var extent := Vector2(plan.footprint.size) * cell_size
	var room_extent := extent - Vector2.ONE * inset * 2.0
	var center := corner + Vector3(extent.x * 0.5, 0, extent.y * 0.5)
	var color := Color.html(form.color)
	var trim := color.lerp(Color("ab9374"), 0.5)
	var floor := VisualFactory.add_box(root, Vector3(room_extent.x, 0.035, room_extent.y), center, color)
	floor.material_override = floor_material
	_panel(root, Vector3(room_extent.x + 0.22, 0.22, room_extent.y + 0.22), center + Vector3.UP * (height + 0.06), wall_material)
	if not pyramid:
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
		if pyramid:
			var shift := Vector2(outward.x, outward.z) * inset
			lo = (lo - shift).clamp(Vector2.ONE * inset, extent - Vector2.ONE * inset)
			hi = (hi - shift).clamp(Vector2.ONE * inset, extent - Vector2.ONE * inset)
			if hi.x <= lo.x or hi.y <= lo.y:
				continue
		var middle := (lo + hi) * 0.5
		var span := hi - lo
		var position := corner + Vector3(middle.x, height * 0.5, middle.y)
		_panel(root, Vector3(span.x, height, span.y), position, wall_material)
		for floor_index in range(1, floors + 1):
			var base_height := Stairs.level_height(floor_index)
			var story_height := height - base_height if floor_index == floors else Stairs.FLOOR_HEIGHT
			var base := position + Vector3.UP * (base_height - height * 0.5)
			VisualFactory.add_box(root, Vector3(span.x + 0.045, 0.09, span.y + 0.045), base + Vector3.UP * 0.06, trim.darkened(0.37))
			if not pyramid and form.shape != "castle" and outward != Vector3.ZERO:
				_facade(root, base + Vector3.UP * (minf(story_height, 3.2) * 0.56), span.x if horizontal else span.y, outward, story_height, trim)

	var doorway := Vector2(plan.entrance - plan.footprint.position) * cell_size + Vector2.ONE * (cell_size * 0.5)
	var outside := Vector2(plan.approach - plan.entrance)
	doorway += outside * (cell_size * 0.5 - THICKNESS * 0.5 - inset)
	var opening_height := minf(height - 0.22, 2.4)
	var wide_along_x := outside.y != 0.0
	var lintel := Vector3(cell_size, height - opening_height, THICKNESS)
	if not wide_along_x:
		lintel = Vector3(lintel.z, lintel.y, lintel.x)
	var door := corner + Vector3(doorway.x, 0, doorway.y)
	_panel(root, lintel, door + Vector3.UP * ((opening_height + height) * 0.5), wall_material)
	var jamb := Vector3(0.10, opening_height, 0.38) if wide_along_x else Vector3(0.38, opening_height, 0.10)
	var tangent := Vector3.RIGHT if wide_along_x else Vector3.BACK
	if pyramid:
		var tunnel := door + Vector3(outside.x, 0, outside.y) * inset * 0.5
		var wall := Vector3(THICKNESS, opening_height, inset + THICKNESS) if wide_along_x else Vector3(inset + THICKNESS, opening_height, THICKNESS)
		for side in [-1, 1]:
			var position := tunnel + tangent * float(side) * (cell_size * 0.5 + THICKNESS * 0.5) + Vector3.UP * opening_height * 0.5
			_panel(root, wall, position, wall_material)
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
	for floor_index in range(1, floors):
		var flight := corner + Vector3.UP * Stairs.level_height(floor_index)
		Stairs.build(root, flight, plan.footprint, cell_size, floor_material, trim, form.interior.entrance, Stairs.style(form), floor_index + 1 == floors, open_shaft)
	for index in plan.rooms.size():
		for floor_index in range(1, floors + 1):
			var room := plan.rooms[index]
			var base := corner + Vector3.UP * Stairs.level_height(floor_index)
			var local_center := Vector2(room.get_center() - plan.footprint.position) + Vector2.ONE * 0.5
			var ceiling := Stairs.level_height(floor_index + 1) if floor_index < floors else height
			var lamp_position := corner + Vector3(local_center.x * cell_size, ceiling - 0.28, local_center.y * cell_size)
			if open_shaft and floor_index < floors:
				lamp_position = corner + Vector3(THICKNESS + 0.25, ceiling - 0.64, local_center.y * cell_size)
			VisualFactory.add_box(root, Vector3(0.55, 0.14, 0.28), lamp_position, Color("ffdd9f"), Vector3.ZERO, 0.13, 0.83)
			var lamp := OmniLight3D.new()
			lamp.position = lamp_position - Vector3.UP * 0.22
			lamp.light_color = Color("ffe0ac") if floor_index % 2 == 0 else Color("ffca87")
			lamp.light_energy = 1.6
			lamp.omni_range = clampf(Vector2(room.size).length() * cell_size * 0.52, 4.5, 8.0)
			root.add_child(lamp)
			_furnish_room(root, form, plan, room, base, cell_size, floor_index, index, trim, inset, occupied.get(floor_index, []))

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

static func _furnish_room(root: StaticBody3D, form: Dictionary, plan: InteriorPlan, room: Rect2i, base: Vector3, cell_size: float, floor: int, index: int, accent: Color, inset: float, occupied: Array) -> void:
	var total := int(form.interior.get("floors", 1))
	var style := Stairs.style(form)
	if form.interior.get("open_shaft", false) and floor < total:
		return
	var reserved: Array[Vector2i] = [plan.entrance - (plan.approach - plan.entrance)]
	for door in plan.internal_doors:
		reserved.append(door.cell - door.direction)
		reserved.append(door.cell + door.direction)
	var gap := Rect2i()
	if total > 1:
		gap = Stairs.opening(plan.footprint, form.interior.entrance, style)
		reserved.append(Stairs.lower_approach(gap, style))
		reserved.append(Stairs.upper_landing(gap, style))
	var theme: String = form.interior.furnishing
	var by_floor: Array = form.interior.get("floor_furnishings", [])
	if floor <= by_floor.size() and by_floor[floor - 1] != null:
		theme = by_floor[floor - 1]
	elif theme == "hall" and form.shape == "building":
		theme = ["living", "bedroom", "kitchen"][posmod(floor + index - 1, 3)]
	var sets := {
		"archive": [["bookshelf", Vector3(1.25, 1.88, 0.44)], ["cabinet", Vector3(0.90, 0.91, 0.56)]],
		"storage": [["chest", Vector3(0.90, 0.64, 0.57)], ["barrel", Vector3(0.55, 0.74, 0.55)], ["crate", Vector3(0.65, 0.64, 0.65)]],
		"workshop": [["cabinet", Vector3(0.98, 0.84, 0.58)], ["stool", Vector3(0.48, 0.51, 0.48)], ["crate", Vector3(0.62, 0.62, 0.62)]],
		"living": [["armchair", Vector3(0.74, 0.92, 0.77)], ["table", Vector3(0.82, 0.76, 0.82)], ["chair", Vector3(0.62, 0.88, 0.65)]],
		"bedroom": [["bed", Vector3(1.0, 0.69, 1.85)], ["cabinet", Vector3(0.87, 0.71, 0.57)], ["chair", Vector3(0.50, 0.85, 0.58)]],
		"kitchen": [["sink", Vector3(1.25, 0.90, 0.61)], ["cabinet", Vector3(1.00, 0.85, 0.60)], ["stool", Vector3(0.42, 0.53, 0.42)]],
		"hall": [["table", Vector3(0.95, 0.78, 0.95)], ["chair", Vector3(0.52, 0.84, 0.59)], ["chest", Vector3(0.70, 0.52, 0.50)]]
	}
	var props: Array = sets.get(theme, sets.hall)
	if form.shape == "tower" and (form.interior.get("open_shaft", false) or theme == "hall"):
		props = [["chest", Vector3(0.70, 0.55, 0.48)], ["torch", Vector3(0.28, 0.54, 0.20)]]
	var lo := room.position
	var hi := room.end - Vector2i.ONE
	var corners: Array[Vector2i] = [lo, Vector2i(hi.x, lo.y), hi, Vector2i(lo.x, hi.y)]
	var offset := posmod(hash([plan.footprint.position, floor, index]), corners.size())
	var placed := 0
	for candidate in corners.size():
		var side := (candidate + offset) % corners.size()
		var cell := corners[side]
		if cell in reserved or gap.has_point(cell) or occupied.any(func(area): return area.has_point(cell)):
			continue
		var item: Array = props[placed]
		var size: Vector3 = item[1]
		var local := (Vector2(cell - plan.footprint.position) + Vector2.ONE * 0.5) * cell_size
		var wall := -1.0 if side < 2 else 1.0
		local.y += wall * minf(0.52, cell_size * 0.28)
		local.x += (-1.0 if side in [0, 3] else 1.0) * cell_size * 0.15
		var max_z := float(plan.footprint.size.y) * cell_size - inset - size.z * 0.5
		var max_x := float(plan.footprint.size.x) * cell_size - inset - size.x * 0.5
		local = local.clamp(Vector2(inset + size.x * 0.5, inset + size.z * 0.5), Vector2(max_x, max_z))
		var at := base + Vector3(local.x, size.y * 0.5 + (1.35 if item[0] == "torch" else 0.0), local.y)
		Models.place_prop(root, item[0], size, at, PI if wall > 0 else 0.0)
		if item[0] == "table":
			var lamp_size := Vector3(0.20, 0.36, 0.22)
			Models.place_prop(root, "desk_lamp", lamp_size, at + Vector3(size.x * 0.22, (size.y + lamp_size.y) * 0.5, 0))
		if room.size.x >= 2 and room.size.y >= 2 and item[0] != "torch":
			VisualFactory.add_collision_box(root, size * Vector3(0.9, 0.94, 0.9), at)
		reserved.append(cell)
		placed += 1
		if placed == props.size():
			break
	if theme in ["hall", "living", "bedroom"] and total == 1 and room.size.x >= 2 and room.size.y >= 2:
		var center := (Vector2(room.position - plan.footprint.position) + Vector2(room.size) * 0.5) * cell_size
		var rug := base + Vector3(center.x, 0.026, center.y)
		VisualFactory.add_box(root, Vector3(1.45, 0.012, 2.4), rug, Color("714242").lerp(accent, 0.25))
		VisualFactory.add_box(root, Vector3(1.28, 0.014, 2.18), rug, Color("a2704b").lerp(accent, 0.2))
		VisualFactory.add_box(root, Vector3(1.19, 0.016, 2.07), rug, Color("61413c").lerp(accent, 0.2))
