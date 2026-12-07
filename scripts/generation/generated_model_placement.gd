extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Navigation := preload("res://scripts/navigation/plan_navigation.gd")
const Recipe := preload("res://scripts/generation/generated_model.gd")
const Spatial := preload("res://scripts/generation/world_spatial_relations.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const DIRECTIONS := [0, 90, 180, 270]

static func reserve_model(kind: String, placement: String) -> Dictionary:
	var size: Array = {
		"structure": [5.0, 4.2, 5.0], "terrain_form": [4.0, 6.0, 4.0],
		"creature": [1.4, 2.4, 1.8], "character": [1.0, 2.2, 1.0],
		"furniture": [1.6, 2.1, 1.6], "prop": [1.4, 2.0, 1.4]
	}[kind]
	if placement == "passage":
		size = [6.0, 3.8, 3.0]
	# These parts exist only in the layout. They give a passage two supports
	# and a lintel while the validator checks the route between them.
	var parts: Array[Dictionary] = []
	for index in 3:
		var part := {"label": ["Левая опора", "Правая опора", "Верх"][index], "mesh": "box",
			"p": [[-0.42, 0.43, 0.0], [0.42, 0.43, 0.0], [0.0, 0.9, 0.0]][index],
			"s": [[0.08, 0.86, 0.45], [0.08, 0.86, 0.45], [0.92, 0.12, 0.45]][index],
			"r": [0.0, 0.0, 0.0], "color": "#808080", "finish": "stone", "move": "fixed"}
		parts.append(part)
	return {"size": size, "motion": "still", "interaction": 0, "parts": parts}

static func apply_geometry(world: Dictionary, models: Dictionary, pickups: Dictionary) -> void:
	for form in world.forms:
		var id: String = form.get("model", {}).get("id", "")
		if not models.has(id):
			continue
		var planned_step: int = int(form.model.interaction)
		var planned_placement: String = form.model.placement
		form.model = models[id].recipe.duplicate()
		form.model.interaction = planned_step
		form.model.placement = planned_placement
		if not form.model.has("avatar"):
			if form.color == "#808080":
				form.color = form.model.parts[0].color
			if form.shape == "building" and form.surface == "stone" and form.model.parts[0].finish in ["wood", "stone", "metal"]:
				form.surface = form.model.parts[0].finish
		if planned_step > 0:
			world.story.stages[planned_step - 1].model = form.model
	for marker in world.collectibles:
		var id: String = marker.get("model", {}).get("id", "")
		if pickups.has(id):
			marker.model = pickups[id].recipe
			marker.color = marker.model.parts[0].color

static func record_geometry_limits(world: Dictionary, models: Dictionary) -> void:
	var cell_size: float = float(world.map.cell_size)
	for form in world.forms:
		var id: String = form.get("model", {}).get("id", "")
		if not models.has(id):
			continue
		var limit := passage_size(form, cell_size)
		var definition: Dictionary = models[id]
		limit = limit.min(definition.get("limit", limit))
		definition.limit = limit

static func adjust_schema(schema: Dictionary, models: Dictionary, grouped: bool) -> void:
	if models.is_empty():
		return
	var groups := {}
	var enterable := false
	for id in models:
		var definition: Dictionary = models[id]
		var model: Dictionary = definition.recipe
		var fields := {
			"x": {"type": "integer", "minimum": 0}, "z": {"type": "integer", "minimum": 0},
			"heading": {"enum": DIRECTIONS}
		}
		var map_fields: Dictionary = schema.properties.map.properties
		if map_fields.width.has("const"):
			fields.x.maximum = int(map_fields.width.const) - 1
		if map_fields.depth.has("const"):
			fields.z.maximum = int(map_fields.depth.const) - 1
		if model.kind == "structure":
			fields.w = {"type": "integer", "minimum": 3 if model.placement in ["enterable", "passage"] else 1, "maximum": 24}
			fields.d = fields.w.duplicate()
			if model.placement == "enterable":
				enterable = true
				fields.entrance = {"enum": InteriorPlan.SIDES}
				fields.layout = {"enum": InteriorPlan.LAYOUTS}
				fields.splits = {"type": "array", "minItems": 1, "maxItems": 5, "items": _partition_schema()}
		var minimum: int = definition.minimum
		var maximum: int = definition.maximum
		var required := fields.keys()
		required.erase("splits")
		if model.kind not in ["structure", "character"]:
			fields.w = {"type": "integer", "minimum": 1, "maximum": 24}
			fields.d = fields.w.duplicate()
		if model.placement == "inside":
			fields.floor = {"type": "integer", "minimum": 1, "maximum": Stairs.MAX_FLOORS}
		groups[id] = {"type": "array", "minItems": minimum, "maxItems": maximum,
			"items": {"type": "object", "additionalProperties": false, "required": required, "properties": fields}}
	schema.required.append("model_positions")
	schema.properties.model_positions = {"type": "object", "additionalProperties": false, "required": groups.keys(), "properties": groups}
	if enterable:
		for axis in ["width", "depth"]:
			var dimension: Dictionary = schema.properties.map.properties[axis]
			if not dimension.has("const"):
				dimension.minimum = 12
	if not grouped:
		schema.properties.forms.minItems = 0

static func adjust_pickup_schema(schema: Dictionary, pickups: Dictionary) -> void:
	if pickups.is_empty():
		return
	var cell: Dictionary = schema.properties.player_start.duplicate(true)
	var map_fields: Dictionary = schema.properties.map.properties
	if map_fields.width.has("const"):
		cell.properties.x.maximum = int(map_fields.width.const) - 1
	if map_fields.depth.has("const"):
		cell.properties.z.maximum = int(map_fields.depth.const) - 1
	var groups := {}
	for id in pickups:
		var count: int = pickups[id].minimum
		groups[id] = {"type": "array", "minItems": count, "maxItems": count, "items": cell}
	schema.properties.collectibles = {"type": "object", "additionalProperties": false, "required": groups.keys(), "properties": groups}

static func attach_pickups(world: Dictionary, pickups: Dictionary, relations: Dictionary = {}) -> String:
	if pickups.is_empty():
		return ""
	var groups = world.get("collectibles")
	if not groups is Dictionary or groups.size() != pickups.size() or not groups.has_all(pickups.keys()):
		return "Укажи в collectibles отдельную группу координат для каждого собираемого предмета."
	var markers: Array[Dictionary] = []
	for id in pickups:
		var definition: Dictionary = pickups[id]
		var recipe: Dictionary = definition.recipe
		var relation: Dictionary = relations.get(id, {})
		var floor: int = relation.get("floor", definition.get("floor", 0))
		var cells = groups[id]
		if not cells is Array or cells.size() != definition.minimum:
			return "Укажи %d мест для предмета «%s»." % [definition.minimum, recipe.name]
		for cell in cells:
			if not cell is Dictionary or cell.size() != 2 or not _cell_number(cell.get("x")) or not _cell_number(cell.get("z")):
				return "Укажи целые координаты x и z для предмета «%s»." % recipe.name
			var marker := {"x": int(cell.x), "z": int(cell.z), "color": recipe.parts[0].color, "label": recipe.name.left(42), "model": recipe}
			if floor > 0:
				marker.floor = floor
			if not relation.is_empty():
				marker.relation = relation
			markers.append(marker)
	world.collectibles = markers
	return ""

static func _partition_schema() -> Dictionary:
	var fields := {"room": {"type": "integer", "minimum": 0, "maximum": 4}, "axis": {"enum": ["x", "z"]},
		"at": {"type": "number", "minimum": 0.24, "maximum": 0.76}, "gap": {"type": "number", "minimum": 0.15, "maximum": 0.85}}
	return {"type": "object", "additionalProperties": false, "required": fields.keys(), "properties": fields}

static func valid_partitions(value: Variant) -> bool:
	if not value is Array or value.is_empty() or value.size() > 5:
		return false
	for index in value.size():
		var split = value[index]
		if not split is Dictionary or split.size() != 4 or not split.has_all(["room", "axis", "at", "gap"]):
			return false
		if not _cell_number(split.room, 0, index) or split.axis not in ["x", "z"] or not _fraction(split.at, 0.24, 0.76) or not _fraction(split.gap, 0.15, 0.85):
			return false
	return true

static func _fraction(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and value >= low and value <= high

static func attach(world: Dictionary, models: Dictionary, positions: Variant, relations := {}) -> String:
	if models.is_empty():
		return ""
	if not positions is Dictionary or positions.size() != models.size() or not positions.has_all(models.keys()):
		return "Заполни отдельные координаты для каждой запрошенной модели."
	if not world.get("forms") is Array or not world.get("map") is Dictionary:
		return "Заполни массив форм и размеры карты."
	var cell_size = world.map.get("cell_size")
	if not (cell_size is float or cell_size is int) or cell_size < 2.0 or cell_size > 4.0:
		return "Укажи размер клетки от 2 до 4 метров."
	for id in models:
		var definition: Dictionary = models[id]
		var recipe: Dictionary = definition.recipe.duplicate(true)
		var instances = positions[id]
		if not instances is Array or instances.size() < definition.minimum or instances.size() > definition.maximum:
			return "Неверное количество объектов «%s»: требуется %d–%d." % [recipe.name, definition.minimum, definition.maximum]
		var seen := {}
		for index in instances.size():
			var spot = instances[index]
			if not spot is Dictionary or not _cell_number(spot.get("x")) or not _cell_number(spot.get("z")) or not valid_heading(spot.get("heading")):
				return "Укажи x, z и heading для «%s»." % recipe.name
			var cell := Vector2i(int(spot.x), int(spot.z))
			if seen.has(cell):
				return "Размести разные экземпляры «%s» в разных клетках." % recipe.name
			seen[cell] = true
			var form := _form(recipe, spot, float(cell_size))
			if form.is_empty():
				return "Нужны размеры и вход для «%s»." % recipe.name
			if relations.has(id):
				form.relation = relations[id]
			var floor: int = relations.get(id, {}).get("floor", definition.get("floor", 0))
			if floor == 0 and recipe.placement == "inside" and _cell_number(spot.get("floor"), 1, Stairs.MAX_FLOORS):
				floor = int(spot.floor)
			if floor > 0 and (recipe.placement == "inside" or form.get("relation", {}).get("kind") in Spatial.INDOOR):
				form.floor = floor
			if index == 0 and recipe.interaction > 0 and world.get("story") is Dictionary and world.get("story_points") is Array and world.story_points.size() >= recipe.interaction:
				var stage: Dictionary = world.story.stages[int(recipe.interaction) - 1]
				stage.model = recipe
				var step := int(recipe.interaction) - 1
				var point: Dictionary = world.story_points[step] if world.story_points[step] is Dictionary else {}
				point.merge({"x": cell.x, "z": cell.y}, true)
				if form.has("floor"):
					point.floor = form.floor
				elif point.get("floor", 1) > 1 and recipe.placement == "inside":
					form.floor = int(point.floor)
				world.story_points[step] = point
				form.solid = false
				# StoryTarget renders and interacts within one cell, independently of
				# the model footprint proposed for freestanding scenery.
				form.w = 1
				form.d = 1
			else:
				form.model = recipe.duplicate()
				form.model.interaction = 0
			world.forms.append(form)
	return ""

static func _form(model: Dictionary, spot: Dictionary, cell_size: float) -> Dictionary:
	var size := Recipe.vector(model.size)
	var turned := int(spot.heading) % 180 != 0
	var span := Vector2(size.z, size.x) if turned else Vector2(size.x, size.z)
	var footprint := Vector2i((span / cell_size).ceil()).max(Vector2i.ONE)
	var structure: bool = model.kind == "structure"
	if model.kind not in ["structure", "character"] and _cell_number(spot.get("w"), 1, 24) and _cell_number(spot.get("d"), 1, 24):
		footprint = Vector2i(int(spot.w), int(spot.d))
	var color: String = "#808080" if model.has("avatar") else model.parts[0].color
	var form := {"shape": "building" if structure and model.placement != "passage" else "custom_model", "x": int(spot.x), "z": int(spot.z),
		"w": footprint.x, "d": footprint.y, "h": size.y, "y": 0.0, "heading": int(spot.heading),
		"color": color, "surface": "matte", "solid": model.kind not in ["creature", "character"] and model.placement != "passage",
		"model": model}
	if structure:
		if not _cell_number(spot.get("w"), 1, 24) or not _cell_number(spot.get("d"), 1, 24):
			return {}
		form.w = int(spot.w)
		form.d = int(spot.d)
		form.surface = model.parts[0].finish if model.parts[0].finish in ["wood", "stone", "metal"] else "stone"
		if model.placement == "passage":
			form.w = maxi(3, form.w)
			form.d = maxi(3, form.d)
			form.h = maxf(2.8, form.h)
		if model.placement == "enterable":
			if spot.get("entrance") not in InteriorPlan.SIDES or spot.get("layout") not in InteriorPlan.LAYOUTS:
				return {}
			form.interior = {"entrance": spot.entrance, "layout": spot.layout, "furnishing": "hall"}
			var minimum := Vector2i(3, 3)
			if spot.layout == "rooms":
				minimum = Vector2i(5, 3) if spot.entrance in ["east", "west"] else Vector2i(3, 5)
			elif spot.layout == "custom":
				if not valid_partitions(spot.get("splits")):
					return {}
				form.interior.splits = spot.splits
				minimum = Vector2i(7, 7)
			form.w = maxi(form.w, minimum.x)
			form.d = maxi(form.d, minimum.y)
			form.h = clampf(size.y, 3.0, 12.0)
	return form

static func _cell_number(value: Variant, low := 0, high := 2147483647) -> bool:
	return (value is int or value is float) and value >= low and value <= high and value == floorf(float(value))

static func valid_heading(value: Variant) -> bool:
	return _cell_number(value, 0, 270) and int(value) in DIRECTIONS

static func raise_target_floors(world: Dictionary) -> void:
	if not world.get("forms") is Array:
		return
	var interiors: Array = world.forms.filter(func(form): return form is Dictionary and form.get("interior") is Dictionary)
	var occupants: Array = world.forms.duplicate()
	if world.get("collectibles") is Array:
		occupants.append_array(world.collectibles)
	for subject in occupants:
		if not subject is Dictionary or not _cell_number(subject.get("floor"), 2, Stairs.MAX_FLOORS):
			continue
		var floor := int(subject.floor)
		var relation: Dictionary = subject.get("relation", {})
		var targets: Array = interiors if relation.is_empty() else Spatial.anchors(world.forms, relation.anchor)
		if targets.size() != 1 or not targets[0].get("interior") is Dictionary:
			continue
		var building: Dictionary = targets[0]
		if building.interior.get("floors", 1) >= floor:
			continue
		building.interior.floors = floor
		building.interior.layout = "hall"
		building.interior.erase("splits")
		Stairs.fit_dimensions(building)

static func fit_buildings(world: Dictionary, required_native: Array[Dictionary] = []) -> void:
	if not world.get("map") is Dictionary or not _cell_number(world.map.get("width"), 5) or not _cell_number(world.map.get("depth"), 5):
		return
	var available := Rect2i(1, 1, int(world.map.width) - 2, int(world.map.depth) - 2)
	var reserved: Array[Rect2i] = []
	var buildings: Array[Dictionary] = []
	var furnishings := 0
	for form in world.forms:
		if not form is Dictionary or not form.has_all(["x", "z", "w", "d"]):
			continue
		if required_native.any(func(required): return is_same(form, required)) or (required_native.is_empty() and form.get("model", {}).get("placement") == "enterable" and form.get("interior") is Dictionary):
			buildings.append(form)
		elif form.get("model", {}).get("placement") == "inside":
			furnishings += 1
		elif form.get("solid", false) and form.get("model", {}).get("placement") != "inside" and _cell_number(form.x) and _cell_number(form.z) and _cell_number(form.w) and _cell_number(form.d):
			reserved.append(Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)))
	for building in buildings:
		var span := Vector2i(int(building.w), int(building.d)).min(available.size)
		if required_native.is_empty() and furnishings > 0:
			var side := 5 if furnishings <= 4 else 6
			span = span.max(Vector2i.ONE * side).min(available.size)
		var origin := Vector2i(int(building.x), int(building.z)).clamp(available.position, available.end - span)
		var chosen := origin
		var distance := INF
		for ring in range(13):
			for dz in range(-ring, ring + 1):
				for dx in range(-ring, ring + 1):
					if maxi(absi(dx), absi(dz)) != ring:
						continue
					var cell := origin + Vector2i(dx, dz)
					var area := Rect2i(cell, span)
					if not available.encloses(area) or reserved.any(func(rect): return rect.intersects(area.grow(1))):
						continue
					var cost := origin.distance_squared_to(cell)
					if cost < distance:
						distance = cost
						chosen = cell
			if distance < INF:
				break
		building.merge({"x": chosen.x, "z": chosen.y, "w": span.x, "d": span.y}, true)
		reserved.append(Rect2i(chosen, span))

static func place_indoor(world: Dictionary) -> void:
	var indoors: Array = world.forms.filter(func(form): return form is Dictionary and _requires_room(form))
	if indoors.is_empty():
		return
	var rooms := {}
	var reserved := {}
	for floor in range(1, Stairs.MAX_FLOORS + 1):
		rooms[floor] = []
		reserved[floor] = []
	for form in world.forms:
		if not form is Dictionary or not form.has_all(["x", "z", "w", "d"]):
			continue
		if form.get("interior") is Dictionary and form.w >= 3 and form.d >= 3 and form.interior.get("entrance") in InteriorPlan.SIDES:
			var interior := InteriorPlan.new(form)
			var floors := clampi(int(form.interior.get("floors", 1)), 1, Stairs.MAX_FLOORS)
			var style := Stairs.style(form)
			var gap := Stairs.opening(interior.footprint, form.interior.entrance, style)
			reserved[1].append(Rect2i(interior.entrance, Vector2i.ONE).grow(1))
			for floor in range(1, floors + 1):
				if not form.interior.get("open_shaft", false) or floor == 1 or floor == floors:
					rooms[floor].append_array(interior.rooms)
				for doorway in interior.internal_doors:
					var direction: Vector2i = doorway.direction
					reserved[floor].append(Rect2i(doorway.cell - direction, direction * 2 + Vector2i.ONE))
				if floors > 1:
					reserved[floor].append(gap)
				if floor < floors:
					reserved[floor].append(Rect2i(Stairs.lower_approach(gap, style), Vector2i.ONE))
				if floor > 1:
					reserved[floor].append(Rect2i(Stairs.upper_landing(gap, style), Vector2i.ONE))
		elif form.get("solid", false) and not form in indoors:
			reserved[int(form.get("floor", 1))].append(Spatial.area(form))
	var points := [world.get("player_start"), world.get("exit")]
	for field in ["story_points", "collectibles", "discoveries"]:
		var entries = world.get(field)
		if entries is Array:
			points.append_array(entries)
	for point in points:
		if point is Dictionary and point.has_all(["x", "z"]):
			var own_marker := indoors.any(func(form):
				var step := int(form.get("model", {}).get("interaction", 0))
				return step > 0 and is_same(point, world.story_points[step - 1])
			)
			if not own_marker:
				reserved[int(point.get("floor", 1))].append(Rect2i(int(point.x), int(point.z), 1, 1))
	# Reserve the constrained rooms first, so unconstrained furniture can use other rooms.
	indoors.sort_custom(func(a, b): return a.get("relation", {}).get("kind", "") in Spatial.INDOOR and b.get("relation", {}).get("kind", "") not in Spatial.INDOOR)
	for form in indoors:
		var origin := Vector2i(int(form.x), int(form.z))
		var size := Vector2i(int(form.w), int(form.d))
		var nearest := origin
		var distance := INF
		var floor := int(form.get("floor", 1))
		var candidates: Array = rooms[floor]
		var relation: Dictionary = form.get("relation", {})
		if relation.get("kind") in Spatial.INDOOR:
			candidates = []
			for anchor in Spatial.anchors(world.forms, relation.anchor):
				if not is_same(anchor, form):
					candidates.append_array(Spatial.rooms(anchor, relation.kind, floor))
		for room in candidates:
			var extent: Vector2i = room.size - size + Vector2i.ONE
			if extent.x <= 0 or extent.y <= 0:
				continue
			# Search only candidate origins. Expanding each obstacle by the model's
			# footprint avoids walking every cell of a potentially very large room.
			var blocked: Array[Rect2i] = []
			for obstacle: Rect2i in reserved[floor]:
				blocked.append(Rect2i(obstacle.position - room.position - size + Vector2i.ONE, obstacle.size + size - Vector2i.ONE))
			var navigation := Navigation.new(extent.x, extent.y, blocked)
			var local := navigation.nearest(origin - Vector2i(room.position), navigation.free, {})
			if local.x < 0:
				continue
			var pos := local + Vector2i(room.position)
			var offset := pos - origin
			var cost := float(absi(offset.x) + absi(offset.y))
			if cost < distance:
				nearest = pos
				distance = cost
		if distance < INF:
			move_form(world, form, nearest)
			reserved[floor].append(Rect2i(nearest, size))

static func _requires_room(form: Dictionary) -> bool:
	return form.get("floor", 1) > 1 or form.get("model", {}).get("placement") == "inside" or form.get("relation", {}).get("kind") in Spatial.INDOOR

static func move_form(world: Dictionary, form: Dictionary, cell: Vector2i) -> void:
	form.x = cell.x
	form.z = cell.y
	var step := int(form.get("model", {}).get("interaction", 0)) - 1
	if step >= 0 and world.get("story_points") is Array and step < world.story_points.size() and world.story_points[step] is Dictionary:
		world.story_points[step].merge({"x": cell.x, "z": cell.y}, true)
		if form.has("floor"):
			world.story_points[step].floor = form.floor

static func place_outdoor_relations(world: Dictionary) -> void:
	if not world.get("map") is Dictionary or not _cell_number(world.map.get("width"), 1) or not _cell_number(world.map.get("depth"), 1):
		return
	var limits := Rect2i(0, 0, int(world.map.width), int(world.map.depth))
	var pending: Array = world.forms.filter(func(form): return form is Dictionary and form.get("relation", {}).get("kind") in Spatial.OUTDOOR)
	var anchor_space := _anchor_spaces(pending, limits)
	for id in anchor_space:
		for anchor in Spatial.anchors(world.forms, id):
			if not anchor.has("model") or _requires_room(anchor) or anchor.get("interior") is Dictionary:
				continue
			var footprint := Spatial.area(anchor)
			var usable: Rect2i = anchor_space[id]
			if usable.size.x >= footprint.size.x and usable.size.y >= footprint.size.y:
				move_form(world, anchor, footprint.position.clamp(usable.position, usable.end - footprint.size))
	while not pending.is_empty():
		var index := pending.find_custom(func(form):
			var anchor_id: String = form.relation.anchor
			return not pending.any(func(other): return other.get("model", {}).get("id") == anchor_id)
		)
		if index < 0:
			return
		var form: Dictionary = pending.pop_at(index)
		var relation: Dictionary = form.relation
		var footprint := Spatial.area(form)
		var usable: Rect2i = anchor_space.get(form.model.id, limits)
		var obstacles: Array[Rect2i] = []
		var enclosed: Array[Rect2i] = []
		var needs_room := _requires_room(form)
		var floor := int(form.get("floor", 1))
		for other in world.forms:
			if other is Dictionary and not is_same(other, form) and other.has_all(["x", "z", "w", "d"]):
				if other.get("interior") is Dictionary and other.w >= 3 and other.d >= 3 and other.interior.get("entrance") in InteriorPlan.SIDES:
					if needs_room and int(other.interior.get("floors", 1)) >= floor:
						var interior := InteriorPlan.new(other)
						enclosed.append_array(interior.rooms)
						obstacles.append_array(interior.walls)
					else:
						obstacles.append(Spatial.area(other))
				elif int(other.get("floor", 1)) == floor and ((other.get("solid", false) and float(other.get("h", 0.0)) > 0.18) or other.has("model")):
					obstacles.append(Spatial.area(other))
		var points := [world.get("player_start"), world.get("exit")]
		for field in ["story_points", "collectibles", "discoveries"]:
			var entries = world.get(field)
			if entries is Array:
				points.append_array(entries)
		for point in points:
			if point is Dictionary and point.has_all(["x", "z"]) and int(point.get("floor", 1)) == floor:
				var step := int(form.get("model", {}).get("interaction", 0)) - 1
				if step < 0 or not is_same(point, world.story_points[step]):
					obstacles.append(Rect2i(int(point.x), int(point.z), 1, 1))
		var destination := footprint.position
		var distance := INF
		for anchor in Spatial.anchors(world.forms, relation.anchor):
			if not anchor.has_all(["x", "z", "w", "d"]):
				continue
			var preferred := Spatial.preferred(anchor, relation.kind)
			var local := Rect2i(preferred - Vector2i.ONE * 12 - footprint.size, Vector2i.ONE * 25 + footprint.size).intersection(limits)
			for z in range(local.position.y, local.end.y):
				for x in range(local.position.x, local.end.x):
					var candidate := Rect2i(Vector2i(x, z), footprint.size)
					if not usable.encloses(candidate) or not Spatial.matches(candidate, anchor, relation.kind) or obstacles.any(func(other): return other.intersects(candidate)):
						continue
					if needs_room and not enclosed.any(func(room): return room.encloses(candidate)):
						continue
					if relation.kind == "entrance" and form.solid and candidate.has_point(preferred):
						continue
					var cost := candidate.get_center().distance_squared_to(preferred) * 2 + candidate.position.distance_squared_to(footprint.position)
					if cost < distance:
						distance = cost
						destination = candidate.position
		if distance < INF:
			move_form(world, form, destination)

static func _anchor_spaces(forms: Array, limits: Rect2i) -> Dictionary:
	var reserved := {}
	for form in forms:
		var relation: Dictionary = form.relation
		var directions: Dictionary = reserved.get(relation.anchor, {})
		match relation.kind:
			"north", "south":
				directions[relation.kind] = maxi(directions.get(relation.kind, 0), int(form.d))
			"west", "east":
				directions[relation.kind] = maxi(directions.get(relation.kind, 0), int(form.w))
		reserved[relation.anchor] = directions
	var spaces := {}
	for id in reserved:
		var sides: Dictionary = reserved[id]
		var start := limits.position + Vector2i(sides.get("west", 0), sides.get("north", 0))
		var end := limits.end - Vector2i(sides.get("east", 0), sides.get("south", 0))
		spaces[id] = Rect2i(start, (end - start).max(Vector2i.ZERO))
	return spaces

static func placement_errors(world: Dictionary, landmarks: Array) -> Array[String]:
	var errors: Array[String] = []
	var rooms: Array[Rect2i] = []
	var buildings: Array[Rect2i] = []
	var upper_decks: Array[Dictionary] = []
	for form in world.forms:
		if form.shape in landmarks:
			buildings.append(Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)))
		if form.get("interior") is Dictionary:
			rooms.append_array(InteriorPlan.new(form).rooms)
			if form.interior.get("floors", 1) > 1:
				upper_decks.append(form)
	for form in world.forms:
		if not form.has("model"):
			continue
		var model: Dictionary = form.model
		var floor := int(form.get("floor", 1))
		var area := Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
		if model.placement == "enterable" and not form.get("interior") is Dictionary:
			errors.append("У «%s» нужен проходимый интерьер." % model.name)
		if model.interaction > 0 and world.get("story_points") is Array and world.story_points.size() >= model.interaction:
			var target: Dictionary = world.story_points[int(model.interaction) - 1]
			area = Rect2i(int(target.x), int(target.z), 1, 1)
			if form.has("floor") and floor != int(target.get("floor", 1)):
				errors.append("У «%s» и её сюжетной точки разные этажи." % model.name)
		if model.placement == "inside" and not rooms.any(func(room): return room.encloses(area)):
			errors.append("Помести «%s» внутрь комнаты, оставив проход." % model.name)
		if floor > 1 and not upper_decks.any(func(building):
			var floors := int(building.interior.floors)
			var footprint := Spatial.area(building)
			var style := Stairs.style(building)
			var opening := Stairs.opening(footprint, building.interior.entrance, style)
			return floors >= floor and (not building.interior.get("open_shaft", false) or floor == floors) and footprint.grow(-1).encloses(area) and not opening.intersects(area) and not area.has_point(Stairs.upper_landing(opening, style)) and (floor == floors or not area.has_point(Stairs.lower_approach(opening, style)))
		):
			errors.append("Для «%s» нужна свободная клетка на этаже %d за пределами лестницы." % [model.name, floor])
		if model.placement == "outside" and model.kind != "structure" and buildings.any(func(building): return building.intersects(area)):
			errors.append("Для «%s» нужна точка снаружи здания." % model.name)
		if model.placement == "passage" and not Recipe.passage_has_clearance(model, passage_size(form, float(world.map.cell_size))):
			errors.append("Под «%s» не хватает места для прохода." % model.name)
		if form.has("relation"):
			var relation: Dictionary = form.relation
			if floor != int(relation.get("floor", floor)) or not Spatial.anchors(world.forms, relation.anchor).any(func(anchor): return not is_same(anchor, form) and Spatial.matches(area, anchor, relation.kind, floor)):
				errors.append("Для «%s» не выполнено размещение %s относительно %s." % [model.name, relation.kind, relation.anchor])
	return errors

static func passage_size(form: Dictionary, cell_size: float) -> Vector3:
	var turned := int(form.heading) % 180 != 0
	var area := Vector3(form.w * cell_size, form.h, form.d * cell_size)
	return Vector3(area.z, area.y, area.x) if turned else area

static func passage_obstacles(form: Dictionary, cell_size: float, headroom: float) -> Array[Rect2i]:
	var cell_center := Vector2(form.x + form.w * 0.5, form.z + form.d * 0.5)
	var obstacles: Array[Rect2i] = []
	for box in Recipe.passage_bounds(form.model, passage_size(form, cell_size), float(form.heading)):
		if box.position.y >= headroom or box.end.y <= 0.07:
			continue
		var low := (Vector2(box.position.x, box.position.z) - Vector2.ONE * 0.31) / cell_size
		var high := (Vector2(box.end.x, box.end.z) + Vector2.ONE * 0.31) / cell_size
		var first := Vector2i((cell_center + low - Vector2.ONE * 0.5).ceil())
		var end := Vector2i((cell_center + high + Vector2.ONE * 0.5).floor())
		if end.x > first.x and end.y > first.y:
			obstacles.append(Rect2i(first, end - first))
	return obstacles
