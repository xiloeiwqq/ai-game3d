extends RefCounted

const RING := "ring"
const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Navigation := preload("res://scripts/navigation/plan_navigation.gd")

static func apply(world: Dictionary, bounds: Vector2i, rules: Dictionary) -> void:
	if rules.get("residential", false):
		for form in world.forms:
			if form is Dictionary and form.get("shape") in ["station", "market"] and form.get("surface") == "stone":
				form.shape = "building"
	if rules.get("only_sculptures", false):
		world.forms = world.forms.filter(func(form):
			return not form is Dictionary or form.get("shape") in ["sphere", "cylinder", RING] or (form.get("shape") == "box" and float(form.get("h", 1.0)) < 0.13))
	if rules.get("forbid_buildings", false):
		for form in world.forms:
			if form is Dictionary and form.has("interior") and form.get("shape") not in GeneratedWorldPlan.LANDMARKS:
				form.interior = null
	if rules.get("opposite_ends", false):
		_align_corridor(world, bounds)
	if rules.get("crater_rim", false):
		_shape_crater_rim(world.forms, bounds)
	for feature in rules.get("features", []):
		_supply_feature(world, bounds, feature)
	if rules.get("dry_start", false):
		_place_dry_start(world, bounds)
	if rules.get("spread_items", false):
		_spread_items(world, bounds)

static func errors(world: Dictionary, rules: Dictionary) -> Array[String]:
	var result: Array[String] = []
	for feature in rules.get("features", []):
		var matching := 0
		for form in world.forms:
			if _matches(form, feature, world.forms):
				matching += 1
		if matching < int(feature.count):
			result.append("Добавь запрошенные формы (%s, %s, минимум %d)." % [feature.shape, feature.surface, feature.count])
	if rules.get("opposite_ends", false):
		var axis := 0 if world.map.width >= world.map.depth else 1
		var extent := int(world.map.width) if axis == 0 else int(world.map.depth)
		var start_cell := _cell(world.player_start)
		var goal_cell := _cell(world.exit) if world.exit is Dictionary else start_cell
		var lane := (start_cell[1 - axis] + goal_cell[1 - axis]) / 2.0
		for side in [-1, 1]:
			var wall: bool = world.forms.any(func(form):
				var area := _area(form)
				return form.solid and float(form.h) >= 2.5 and area.size[axis] >= extent / 2 and (area.get_center()[1 - axis] - lane) * side > 0)
			if not wall:
				result.append("Нужны две протяжённые стены каньона по разные стороны маршрута.")
				break
		var start := start_cell[axis]
		var goal := goal_cell[axis]
		if mini(start, goal) > extent / 5 or maxi(start, goal) < extent - 1 - extent / 5:
			result.append("Старт и выход должны находиться у противоположных концов каньона.")
	if rules.get("narrow_exit", false) and not _has_narrow_exit(world):
		result.append("Размести выход в проходимой клетке между двумя стенами узкого прохода.")
	if rules.get("dry_start", false) and world.forms.any(func(form): return form.get("surface") == "lava" and _area(form).has_point(_cell(world.player_start))):
		result.append("Игрок должен начать на суше за пределами лавы.")
	if rules.get("spread_items", false):
		var minimum := maxf(3.0, minf(world.map.width, world.map.depth) / 4.0)
		for index in world.collectibles.size():
			var cell := _cell(world.collectibles[index])
			for other in range(index):
				var delta := (cell - _cell(world.collectibles[other])).abs()
				if delta.x + delta.y < minimum:
					result.append("Разнеси собираемые предметы по разным частям карты.")
					return result
	return result

static func reserve_access(world: Dictionary, bounds: Vector2i, building: Dictionary) -> void:
	if int(building.w) < 3 or int(building.d) < 3 or building.interior.entrance not in InteriorPlan.SIDES:
		return
	var plan := InteriorPlan.new(building)
	var approach := Rect2i(plan.approach, Vector2i.ONE)
	for form in world.forms:
		if not form is Dictionary or is_same(form, building) or not _coordinates(form):
			continue
		if form.has("model") and not form.get("solid", false):
			continue
		var area := _area(form)
		if not area.intersects(approach) and not area.intersects(plan.footprint):
			continue
		var height := float(form.get("h", 0.0))
		if height <= 0.3 and form.get("y", 0.0) == 0.0:
			if form.get("shape") == "box":
				form.h = minf(height, 0.12)
				form.solid = false
			continue
		if float(form.get("y", 0.0)) >= float(building.h) - 0.25:
			continue
		if not form.has("model") and area.size.x >= bounds.x * 0.8 and area.size.y >= bounds.y * 0.8:
			_place(form, "box", str(form.get("surface", "stone")), area, 0.07, str(form.get("color", "#697176")), false)
			continue
		var size := area.size.max(Vector2i.ONE)
		var position := Vector2i(-1, -1)
		if bounds.x >= size.x and bounds.y >= size.y:
			position = free_footprint(world, bounds, size, area.position, Rect2i(), [approach], false, form)
		if position.x < 0:
			size = size.min((bounds / 3).max(Vector2i.ONE))
			position = free_footprint(world, bounds, size, area.position, Rect2i(), [approach], false, form)
		if position.x >= 0:
			form.merge({"x": position.x, "z": position.y, "w": size.x, "d": size.y}, true)
		elif form.get("interior") == null and not form.has("model"):
			_place(form, "box", str(form.get("surface", "stone")), area, 0.07, str(form.get("color", "#697176")), false)

static func _shape_crater_rim(forms: Array, bounds: Vector2i) -> void:
	for form in forms:
		if not form is Dictionary or not _coordinates(form):
			continue
		var area := _area(form)
		var edge := mini(mini(area.position.x, bounds.x - area.end.x), mini(area.position.y, bounds.y - area.end.y))
		var shape: String = form.get("shape", "")
		if form.get("surface") in ["water", "lava", "wood"] or float(form.get("h", 0.0)) < 1.8:
			continue
		if shape == "cone" or ((shape == "box" or shape in GeneratedWorldPlan.LANDMARKS) and edge <= 1):
			var rim_size := (bounds / 4).max(Vector2i.ONE)
			var size := area.size.min(rim_size).max(Vector2i.ONE)
			var position := area.position.clamp(Vector2i.ZERO, bounds - size)
			area = Rect2i(position, size)
			_place(form, "cone", "stone", area, float(form.h), "#2f3034", true)
		elif shape in GeneratedWorldPlan.LANDMARKS:
			_place(form, "boulder", "stone", area, float(form.h), "#3d3c40", true)

static func _place_dry_start(world: Dictionary, bounds: Vector2i) -> void:
	if not world.get("player_start") is Dictionary:
		return
	var start := _cell(world.player_start)
	var obstacles: Array[Rect2i] = []
	var map := Rect2i(Vector2i.ZERO, bounds)
	for form in world.forms:
		if not form is Dictionary or not _coordinates(form):
			continue
		if form.get("surface") == "lava" or (form.get("solid") and float(form.get("h", 0.0)) > 0.25):
			var clipped := _area(form).intersection(map)
			if clipped.has_area():
				obstacles.append(clipped)
	var navigation := Navigation.new(bounds.x, bounds.y, obstacles)
	var dry := navigation.nearest(start, navigation.free, {})
	if dry.x >= 0:
		world.player_start = _marker(dry, world.player_start)

static func _supply_feature(world: Dictionary, bounds: Vector2i, feature: Dictionary) -> void:
	var existing: Array = world.forms.filter(func(form): return _matches(form, feature, world.forms))
	for index in range(existing.size(), int(feature.count)):
		if world.forms.size() >= 60:
			return
		var size: Vector2i = feature.size
		if bounds.x < size.x or bounds.y < size.y:
			return
		var anchor := Vector2i(bounds.x * (index + 1) / (int(feature.count) + 1), bounds.y * (1 + (index % 2)) / 3)
		var position := free_footprint(world, bounds, size, anchor)
		if position.x < 0:
			return
		var color: String = feature.color
		_append(world.forms, str(feature.shape), str(feature.surface), Rect2i(position, size), float(feature.height), color, bool(feature.solid))

static func _matches(form: Variant, feature: Dictionary, forms: Array) -> bool:
	if not form is Dictionary or form.get("shape") != feature.shape or form.get("surface", "stone") != feature.surface:
		return false
	if not _coordinates(form):
		return false
	var height = form.get("h")
	if not (height is int or height is float) or not is_finite(float(height)):
		return false
	if height < feature.minimum_height or height > feature.get("maximum_height", INF):
		return false
	if feature.has("minimum_span") and maxi(int(form.w), int(form.d)) < feature.minimum_span:
		return false
	if feature.get("outdoors", false):
		var footprint := _area(form)
		return not forms.any(func(building):
			return building is Dictionary and building.get("interior") is Dictionary and _coordinates(building) and footprint.intersects(_area(building)))
	return true

static func _align_corridor(world: Dictionary, bounds: Vector2i) -> void:
	var axis := 0 if bounds.x >= bounds.y else 1
	var span := bounds[axis]
	var across := bounds[1 - axis]
	if span < 8 or across < 7 or not world.get("exit") is Dictionary or not world.get("player_start") is Dictionary:
		return
	var start := _cell(world.player_start)
	var goal := _cell(world.exit)
	var center := clampi((start[1 - axis] + goal[1 - axis]) / 2, 3, across - 4)
	var reverse := start[axis] > goal[axis]
	world.player_start = _marker(_point(axis, span - 2 if reverse else 1, center), world.player_start)
	world.exit = _marker(_point(axis, 1 if reverse else span - 2, center), world.exit)
	var sides: Array[Rect2i] = [
		_axis_rect(axis, 1, center - 3, span - 2, 2),
		_axis_rect(axis, 1, center + 2, span - 2, 2)
	]
	var updated: Array[Dictionary] = []
	for side in sides:
		var reused := false
		for form in world.forms:
			if not form is Dictionary or updated.any(func(other): return is_same(form, other)) or not _coordinates(form) or float(form.get("h", 0.0)) < 1.5:
				continue
			var area := _area(form)
			if area.size[axis] < span / 2 or area.size[1 - axis] >= span / 2:
				continue
			if abs(area.get_center()[1 - axis] - side.get_center()[1 - axis]) > across / 4:
				continue
			_place(form, "box", "stone", side, maxf(float(form.h), 3.6), str(form.get("color", "#b58b66")), true)
			updated.append(form)
			reused = true
			break
		if not reused and world.forms.size() < 60:
			_append(world.forms, "box", "stone", side, 4.8, "#b58b66", true)

static func _blocks_cell(forms: Array, cell: Vector2i) -> bool:
	return forms.any(func(form): return form.solid and not form.get("interior") is Dictionary and float(form.y) < GeneratedWorldPlan.HEADROOM and _area(form).has_point(cell))

static func _has_narrow_exit(world: Dictionary) -> bool:
	if not world.get("exit") is Dictionary:
		return false
	var cell := _cell(world.exit)
	for side in [Vector2i.RIGHT, Vector2i.DOWN]:
		if _blocks_cell(world.forms, cell + side) and _blocks_cell(world.forms, cell - side):
			return true
	return false

# Place walls after navigation repair, around the actual reachable exit.
static func finish_narrow_exit(world: Dictionary) -> void:
	if not world.exit is Dictionary or _has_narrow_exit(world):
		return
	var bounds := Rect2i(0, 0, int(world.map.width), int(world.map.depth))
	var original := _cell(world.exit)
	for radius in range(4):
		for x in range(-radius, radius + 1):
			for z in range(-radius, radius + 1):
				var cell := original + Vector2i(x, z)
				if maxi(absi(x), absi(z)) != radius or not bounds.has_point(cell) or _blocks_cell(world.forms, cell):
					continue
				for direction in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
					var side: Vector2i = Vector2i(direction.y, direction.x)
					if not bounds.has_point(cell + side) or not bounds.has_point(cell - side):
						continue
					var draft := world.duplicate(false)
					draft.exit = _marker(cell, world.exit)
					draft.exit.facing = "x" if direction.x != 0 else "z"
					draft.forms = world.forms.duplicate()
					for offset in [side, -side]:
						var post: Vector2i = cell + offset
						if _blocks_cell(world.forms, post):
							continue
						var next: Vector2i = post + direction
						var extend := bounds.has_point(next) and not _blocks_cell(world.forms, next)
						var wall := Rect2i(post.min(next), (next - post).abs() + Vector2i.ONE) if extend else Rect2i(post, Vector2i.ONE)
						_append(draft.forms, "box", "stone", wall, 3.0, "#505c4b", true)
					if GeneratedWorldPlan.validate(draft).valid:
						world.exit = draft.exit
						world.forms = draft.forms
						return

static func _spread_items(world: Dictionary, bounds: Vector2i) -> void:
	if not world.get("collectibles") is Array:
		return
	var radius := maxi(3, ceili(float(mini(bounds.x, bounds.y)) / 4.0)) - 1
	var selected: Array[Rect2i] = []
	for item in world.collectibles:
		if not item is Dictionary:
			continue
		var location := _cell(item)
		if selected.any(func(zone): return zone.has_point(location)):
			var candidate := free_footprint(world, bounds, Vector2i.ONE, location, Rect2i(), selected)
			if candidate.x >= 0:
				location = candidate
				item.x = candidate.x
				item.z = candidate.y
		selected.append(Rect2i(location - Vector2i.ONE * radius, Vector2i.ONE * (radius * 2 + 1)))

static func free_footprint(world: Dictionary, bounds: Vector2i, size: Vector2i, origin: Vector2i, within := Rect2i(), extra: Array[Rect2i] = [], ignore_exit := false, skip := {}) -> Vector2i:
	var last := bounds - size
	var obstacles: Array[Rect2i] = []
	var allowed := Rect2i(Vector2i.ZERO, last + Vector2i.ONE)
	for form in world.forms:
		if not form is Dictionary or is_same(form, skip) or form.get("shape") == "island_sea" or not _coordinates(form):
			continue
		if float(form.get("h", 0.0)) < 0.15 and form.get("surface") not in ["water", "lava"]:
			continue
		var area := _area(form)
		var envelope := Rect2i(area.position - size + Vector2i.ONE, area.size + size - Vector2i.ONE).intersection(allowed)
		if envelope.has_area():
			obstacles.append(envelope)
		var interior = form.get("interior")
		if interior is Dictionary and interior.get("entrance") in InteriorPlan.SIDES and area.size.x >= 3 and area.size.y >= 3:
			var approach := InteriorPlan.new(form).approach
			var doorway := Rect2i(approach - size + Vector2i.ONE, size).intersection(allowed)
			if doorway.has_area():
				obstacles.append(doorway)
	var markers: Array = []
	for key in ["collectibles", "discoveries", "story_points"]:
		var entries = world.get(key)
		if entries is Array:
			markers.append_array(entries)
	markers.append(world.get("player_start"))
	if not ignore_exit:
		markers.append(world.get("exit"))
	for marker in markers:
		if marker is Dictionary:
			var cell := _cell(marker)
			var envelope := Rect2i(cell - size + Vector2i.ONE, size).intersection(allowed)
			if envelope.has_area():
				obstacles.append(envelope)
	for extra_area in extra:
		var clipped := Rect2i(extra_area.position - size + Vector2i.ONE, extra_area.size + size - Vector2i.ONE).intersection(allowed)
		if clipped.has_area():
			obstacles.append(clipped)
	var navigation := Navigation.new(last.x + 1, last.y + 1, obstacles)
	return navigation.nearest(origin, navigation.free, {}, within)

static func _axis_rect(axis: int, a: int, b: int, da: int, db: int) -> Rect2i:
	return Rect2i(_point(axis, a, b), _point(axis, da, db))

static func _point(axis: int, a: int, b: int) -> Vector2i:
	return Vector2i(a, b) if axis == 0 else Vector2i(b, a)

static func _area(form: Dictionary) -> Rect2i:
	return Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))

static func _coordinates(form: Dictionary) -> bool:
	for key in ["x", "z", "w", "d"]:
		var value = form.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) or value < 0 or value > 2147483647.0:
			return false
	return true

static func _cell(marker: Dictionary) -> Vector2i:
	return Vector2i(int(marker.get("x", 0)), int(marker.get("z", 0)))

static func _marker(cell: Vector2i, source: Dictionary) -> Dictionary:
	var marker := source.duplicate()
	marker.x = cell.x
	marker.z = cell.y
	return marker

static func _append(forms: Array, shape: String, surface: String, area: Rect2i, height: float, color: String, solid: bool) -> void:
	var form := {}
	_place(form, shape, surface, area, height, color, solid)
	forms.append(form)

static func _place(form: Dictionary, shape: String, surface: String, area: Rect2i, height: float, color: String, solid: bool) -> void:
	form.merge({"shape": shape, "surface": surface, "x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y,
		"h": height, "y": 0.0, "color": color, "solid": solid, "interior": null}, true)
