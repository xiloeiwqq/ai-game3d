extends RefCounted

const Characters := preload("res://scripts/generation/builtin_characters.gd")

const KINDS := ["creature", "character", "structure", "furniture", "terrain_form", "prop"]
const MESHES := ["box", "ellipsoid", "cylinder", "cone", "capsule", "torus", "wedge", "profile"]
const FINISHES := ["matte", "wood", "stone", "metal", "glass", "glow", "water"]
const MOTIONS := ["still", "breathe", "walk", "fly", "swim"]
const PART_MOTIONS := ["fixed", "left", "right"]
const MAX_PARTS := 30
const PASSAGE_HALF_WIDTH := 0.88
const PASSAGE_HEIGHT := 2.45

static func schema(kind: String, stage_count: int, compact := false, anatomy: Array = []) -> Dictionary:
	var part := {
		"label": {"type": "string", "maxLength": 48},
		"mesh": {"enum": MESHES}, "p": _triple(-1.0, 1.0), "s": _triple(0.01, 2.0),
		"r": _triple(-180.0, 180.0), "color": {"type": "string", "pattern": "^#[0-9A-Fa-f]{6}$"},
		"finish": {"enum": FINISHES}, "move": {"enum": PART_MOTIONS},
		"outline": {"type": "array", "minItems": 3, "maxItems": 14,
			"items": {"type": "array", "minItems": 2, "maxItems": 2, "items": {"type": "number", "minimum": -0.5, "maximum": 0.5}}}
	}
	var part_schema := _object(part)
	part_schema.required.erase("outline")
	var max_parts := 10 if compact else 16
	var fields := {
		"size": _triple(0.1, 24.0), "motion": {"enum": MOTIONS if kind in ["creature", "character"] else ["still"]},
		"parts": {"type": "array", "minItems": maxi(0, 3 - anatomy.size()), "maxItems": max_parts - anatomy.size(), "items": part_schema},
		"interaction": {"type": "integer", "minimum": 0, "maximum": stage_count}
	}
	if not anatomy.is_empty():
		var fixed_parts := {}
		var fixed_part := part_schema.duplicate(true)
		fixed_part.properties.erase("label")
		fixed_part.required.erase("label")
		for label in anatomy:
			fixed_parts[label] = fixed_part
		fields.anatomy = _object(fixed_parts)
	return _object(fields)

static func _triple(low: float, high: float) -> Dictionary:
	return {"type": "array", "minItems": 3, "maxItems": 3, "items": {"type": "number", "minimum": low, "maximum": high}}

static func _object(properties: Dictionary) -> Dictionary:
	return {"type": "object", "additionalProperties": false, "required": properties.keys(), "properties": properties}

static func valid(model: Variant, stage_count := 10) -> bool:
	return issue(model, stage_count).is_empty()

static func issue(model: Variant, stage_count: int) -> String:
	var uses_avatar: bool = model is Dictionary and model.has("avatar")
	var fields := ["name", "kind", "placement", "size", "motion", "interaction", "id"]
	fields.append("avatar" if uses_avatar else "parts")
	if not _keys(model, fields):
		return "ожидаются size, motion, interaction и модель персонажа или детали"
	if not _text(model.name, 120) or not _text(model.id, 24) or model.kind not in KINDS or model.placement not in ["any", "outside", "inside", "enterable", "passage"]:
		return "некорректное имя, категория или размещение"
	if not _vector(model.size, 0.1, 24.0) or model.motion not in MOTIONS or (model.kind not in ["creature", "character"] and model.motion != "still"):
		return "некорректные габариты size или движение motion"
	if not _number(model.interaction, 0, stage_count) or model.interaction != floorf(float(model.interaction)):
		return "некорректный номер этапа взаимодействия"
	if uses_avatar:
		if model.kind == "character" and model.avatar in Characters.SCENES and model.placement in ["any", "outside", "inside"] and model.motion in ["still", "breathe", "walk"]:
			return ""
		return "некорректная модель персонажа KayKit"
	if not model.parts is Array or model.parts.size() < 3 or model.parts.size() > MAX_PARTS:
		return "нужно от 3 до %d деталей" % MAX_PARTS
	var poses := {}
	var labels := {}
	for index in model.parts.size():
		var part = model.parts[index]
		var part_fields := ["label", "mesh", "p", "s", "r", "color", "finish", "move"]
		if part is Dictionary and part.get("mesh") == "profile":
			part_fields.append("outline")
		if not _keys(part, part_fields):
			return "у детали %d отсутствуют поля или не указан outline для profile" % (index + 1)
		if not _text(part.label, 48) or part.mesh not in MESHES or part.finish not in FINISHES or part.move not in PART_MOTIONS:
			return "у детали %d некорректное имя, форма, материал или способ движения" % (index + 1)
		if not _vector(part.p, -1.0, 1.0) or not _vector(part.s, 0.01, 2.0) or not _vector(part.r, -180.0, 180.0):
			return "у детали %d нужны три числа в p, s и r в заданных диапазонах" % (index + 1)
		if not part.color is String or part.color.length() != 7 or not part.color.begins_with("#") or not Color.html_is_valid(part.color):
			return "у детали %d цвет должен быть #RRGGBB" % (index + 1)
		if part.mesh == "profile" and not _outline_valid(part.outline):
			return "у детали %d контур должен состоять из непересекающихся отрезков" % (index + 1)
		poses[JSON.stringify(part.p)] = true
		labels[part.label.to_lower()] = true
	if poses.size() < 3 or labels.size() < 2:
		return "нужны отличимые детали с тремя разными положениями"
	return ""

static func normalize(model: Dictionary) -> void:
	if not _vector(model.get("size"), 0.001, 1000.0) or not model.get("parts") is Array:
		return
	var meters := vector(model.size)
	var bounded := meters.clamp(Vector3.ONE * 0.1, Vector3.ONE * 24.0)
	model.size = [bounded.x, bounded.y, bounded.z]
	for part in model.parts:
		if not part is Dictionary:
			continue
		if part.get("mesh") != "profile":
			part.erase("outline")
		else:
			_repair_profile(part)
		if part.get("label") is String:
			part.label = part.label.left(48)
		if _vector(part.get("p"), -1000.0, 1000.0) and not _vector(part.p, -1.0, 1.0):
			var position := (vector(part.p) / meters).clamp(-Vector3.ONE, Vector3.ONE)
			part.p = [position.x, position.y, position.z]
		if _vector(part.get("s"), 0.0, 1000.0):
			var size := vector(part.s)
			if not _vector(part.s, 0.0, 2.0):
				size /= meters
			size = size.clamp(Vector3.ONE * 0.01, Vector3.ONE * 2.0)
			part.s = [size.x, size.y, size.z]
		if _vector(part.get("r"), -3600.0, 3600.0):
			part.r = part.r.map(func(angle): return wrapf(float(angle), -180.0, 180.0))

static func unpack_anatomy(model: Dictionary, labels: Array) -> void:
	var anatomy = model.get("anatomy")
	model.erase("anatomy")
	if not anatomy is Dictionary or not model.get("parts") is Array:
		return
	var parts := []
	for label in labels:
		var part = anatomy.get(label)
		if part is Dictionary:
			part.label = label
			parts.append(part)
	model.parts = parts + model.parts

static func _repair_profile(part: Dictionary) -> void:
	var raw = part.get("outline")
	if _outline_valid(raw):
		return
	var unique := {}
	var points := PackedVector2Array()
	var radius := 0.5
	if raw is Array and raw.size() <= 24:
		for pair in raw:
			if not pair is Array or pair.size() != 2 or not pair.all(func(number): return _number(number, -24.0, 24.0)):
				continue
			var point := Vector2(float(pair[0]), float(pair[1]))
			if not unique.has(point):
				unique[point] = true
				points.append(point)
				radius = maxf(radius, maxf(absf(point.x), absf(point.y)))
	var repaired: Array = []
	for point in points:
		var normalized := point * (0.5 / radius)
		repaired.append([normalized.x, normalized.y])
	if not _outline_valid(repaired) and points.size() >= 3:
		var hull := Geometry2D.convex_hull(points)
		if not hull.is_empty() and hull[0].is_equal_approx(hull[-1]):
			hull.remove_at(hull.size() - 1)
		repaired.clear()
		for point in hull:
			var normalized := point * (0.5 / radius)
			repaired.append([normalized.x, normalized.y])
	if _outline_valid(repaired):
		part.outline = repaired
	else:
		part.mesh = "wedge"
		part.erase("outline")

static func _keys(value: Variant, names: Array) -> bool:
	return value is Dictionary and value.size() == names.size() and value.has_all(names)

static func _text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= low and value <= high

static func _vector(value: Variant, low: float, high: float) -> bool:
	return value is Array and value.size() == 3 and value.all(func(number): return _number(number, low, high))

static func vector(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))

static func _outline_valid(values: Variant) -> bool:
	if not values is Array or values.size() < 3 or values.size() > 20:
		return false
	for pair in values:
		if not pair is Array or pair.size() != 2 or not pair.all(func(number): return _number(number, -0.5, 0.5)):
			return false
	return Geometry2D.triangulate_polygon(outline(values)).size() == (values.size() - 2) * 3

static func outline(values: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for pair in values:
		points.append(Vector2(float(pair[0]), float(pair[1])))
	if Geometry2D.is_polygon_clockwise(points):
		points.reverse()
	return points

static func part_bounds(model: Dictionary, size: Vector3, heading := 0.0) -> Array[AABB]:
	var result: Array[AABB] = []
	var turn := Basis(Vector3.UP, deg_to_rad(heading))
	for part in model.parts:
		var rotation := Basis.from_euler(vector(part.r) * (PI / 180.0))
		var transform := Transform3D(turn * rotation.scaled_local(vector(part.s) * size), turn * (vector(part.p) * size))
		result.append(transform * AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE))
	return result

static func passage_has_clearance(model: Dictionary, size: Vector3) -> bool:
	if size.x < 2.8 or size.y < 2.6:
		return false
	return not passage_bounds(model, size, 0.0).is_empty()

static func passage_bounds(model: Dictionary, size: Vector3, heading: float) -> Array[AABB]:
	var result: Array[AABB] = []
	var turn := Transform3D(Basis(Vector3.UP, deg_to_rad(heading)), Vector3.ZERO)
	var volumes := [
		AABB(Vector3(-128, -128, -128), Vector3(128 - PASSAGE_HALF_WIDTH, 256, 256)),
		AABB(Vector3(PASSAGE_HALF_WIDTH, -128, -128), Vector3(128, 256, 256)),
		AABB(Vector3(-PASSAGE_HALF_WIDTH, PASSAGE_HEIGHT, -128), Vector3(PASSAGE_HALF_WIDTH * 2, 128, 256))
	]
	for part in part_bounds(model, size):
		for volume in volumes:
			var wall := part.intersection(volume)
			if wall.has_volume():
				result.append(turn * wall)
	return result
