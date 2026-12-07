extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const INDOOR := ["inside", "front_room", "back_room", "room_1", "room_2", "room_3", "room_4", "room_5", "room_6"]
const OUTDOOR := ["entrance", "near", "north", "south", "east", "west"]

static func valid(relation: Variant) -> bool:
	if not relation is Dictionary or relation.size() != (3 if relation.has("floor") else 2) or relation.get("kind") not in INDOOR + OUTDOOR or not relation.get("anchor") is String or relation.anchor.is_empty() or relation.anchor.length() > 32:
		return false
	return not relation.has("floor") or (relation.kind in INDOOR and _valid_floor(relation.floor))

static func _valid_floor(value: Variant) -> bool:
	return (value is int or value is float) and value >= 1 and value <= Stairs.MAX_FLOORS and value == floorf(value)

static func anchors(forms: Array, id: String) -> Array:
	if id.begins_with("shape/"):
		return forms.filter(func(form): return form is Dictionary and form.get("shape") == id.trim_prefix("shape/") and not form.has("model"))
	return forms.filter(func(form): return form is Dictionary and form.get("model", {}).get("id") == id)

static func area(form: Dictionary) -> Rect2i:
	return Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))

static func rooms(anchor: Dictionary, kind: String, floor := 1) -> Array[Rect2i]:
	if not _has_interior(anchor) or int(anchor.interior.get("floors", 1)) < floor:
		return []
	if anchor.interior.get("open_shaft", false) and floor != 1 and floor != int(anchor.interior.floors):
		return []
	var plan := InteriorPlan.new(anchor)
	if kind == "inside" or plan.rooms.is_empty():
		return plan.rooms
	if kind.begins_with("room_"):
		var number := kind.trim_prefix("room_").to_int() - 1
		return [plan.rooms[number]] if number >= 0 and number < plan.rooms.size() else []
	var sorted := plan.rooms.duplicate()
	var entrance := plan.entrance
	sorted.sort_custom(func(a, b): return a.get_center().distance_squared_to(entrance) < b.get_center().distance_squared_to(entrance))
	return [sorted[0] if kind == "front_room" else sorted[-1]]

static func matches(footprint: Rect2i, anchor: Dictionary, kind: String, floor := 1) -> bool:
	if kind in INDOOR:
		return rooms(anchor, kind, floor).any(func(room): return room.encloses(footprint))
	var other := area(anchor)
	if footprint.intersects(other):
		return false
	match kind:
		"entrance":
			if not _has_interior(anchor):
				return false
			var plan := InteriorPlan.new(anchor)
			var offset := footprint.get_center() - plan.approach
			var outward := plan.approach - plan.entrance
			return offset.x * outward.x + offset.y * outward.y >= 0 and absi(offset.x) + absi(offset.y) <= 3
		"near":
			return other.grow(3).intersects(footprint)
		"north":
			return footprint.end.y <= other.position.y
		"south":
			return footprint.position.y >= other.end.y
		"east":
			return footprint.position.x >= other.end.x
		"west":
			return footprint.end.x <= other.position.x
	return false

static func marker_areas(anchor: Dictionary, kind: String, bounds: Rect2i) -> Array[Rect2i]:
	if kind in INDOOR:
		return rooms(anchor, kind)
	var footprint := area(anchor)
	var areas: Array[Rect2i] = []
	if kind == "entrance":
		if _has_interior(anchor):
			var entry := InteriorPlan.new(anchor).approach
			for x in range(-3, 4):
				for z in range(-3, 4):
					var cell := Rect2i(entry + Vector2i(x, z), Vector2i.ONE)
					if bounds.encloses(cell) and matches(cell, anchor, kind):
						areas.append(cell)
		return areas
	var limit := bounds.intersection(footprint.grow(3)) if kind == "near" else bounds
	if kind in ["north", "near"]:
		areas.append(Rect2i(limit.position, Vector2i(limit.size.x, footprint.position.y - limit.position.y)))
	if kind in ["south", "near"]:
		areas.append(Rect2i(limit.position.x, footprint.end.y, limit.size.x, limit.end.y - footprint.end.y))
	var band := footprint.intersection(limit) if kind == "near" else limit
	if kind in ["west", "near"]:
		areas.append(Rect2i(limit.position.x, band.position.y, footprint.position.x - limit.position.x, band.size.y))
	if kind in ["east", "near"]:
		areas.append(Rect2i(footprint.end.x, band.position.y, limit.end.x - footprint.end.x, band.size.y))
	return areas.filter(func(rect): return rect.has_area())

static func preferred(anchor: Dictionary, kind: String) -> Vector2i:
	if kind == "entrance" and _has_interior(anchor):
		return InteriorPlan.new(anchor).approach
	return area(anchor).get_center()

static func _has_interior(form: Dictionary) -> bool:
	return form.get("interior") is Dictionary and form.get("w", 0) >= 3 and form.get("d", 0) >= 3 and form.interior.get("entrance") in InteriorPlan.SIDES
