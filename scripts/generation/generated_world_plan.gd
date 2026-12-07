class_name GeneratedWorldPlan
extends RefCounted

const Navigation = preload("res://scripts/navigation/plan_navigation.gd")
const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const WorldAssets := preload("res://scripts/generation/world_assets.gd")
const WorldFeatures := preload("res://scripts/generation/world_features.gd")
const Materials := preload("res://scripts/generation/world_materials.gd")
const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const ModelPlacement := preload("res://scripts/generation/generated_model_placement.gd")
const Spatial := preload("res://scripts/generation/world_spatial_relations.gd")
const Animals := preload("res://scripts/generation/builtin_animals.gd")
const VERSION := "2.0"
const NATURE := ["tree", "pine", "mushroom", "crystal"]
const LANDMARKS := ["building", "station", "market", "greenhouse", "observatory", "tower", "pyramid", "castle"]
const SHAPES := ["box", "cylinder", "cone", "sphere", "ring", "boulder", "canopy", "island_sea", "stump", "rabbit", "dune", "crab"] + LANDMARKS + NATURE + Animals.KINDS
const MAX_FORMS := 140
const COLLECTIBLE_LIMIT := 8
const MARKER_FIELDS := ["x", "z", "color"]
const HEADROOM := 2.2
const TIMES_OF_DAY := ["day", "dawn", "dusk", "night"]

static func validate(world: Dictionary) -> Dictionary:
	var errors := _field_errors(world)
	if not errors.is_empty():
		return _result(errors)
	var bounds := Vector2i(int(world.map.width), int(world.map.depth))
	for index in world.forms.size():
		var form: Dictionary = world.forms[index]
		if int(form.x) + int(form.w) > bounds.x or int(form.z) + int(form.d) > bounds.y:
			errors.append("Форма %d выходит за границы карты." % (index + 1))
	if not errors.is_empty():
		return _result(errors)
	errors.append_array(_interior_errors(world.forms))
	errors.append_array(ModelPlacement.placement_errors(world, LANDMARKS))
	if not errors.is_empty():
		return _result(errors)
	var interiors := _interiors(world.forms)
	for item in world.get("asset_placements", []):
		var cell := Vector2i(int(item.x), int(item.z))
		if WorldAssets.intersects_form(cell, world.forms):
			errors.append("Импортированная модель пересекается с формой в клетке %s." % cell)
	var navigation := _navigation(bounds.x, bounds.y, world.forms, interiors, float(world.map.cell_size), WorldAssets.obstacles(world))
	var start := _cell(world.player_start)
	var reachable := navigation.reachable(start)
	if reachable.is_empty():
		errors.append("Старт должен находиться на свободной клетке в пределах карты.")
	if reachable.size() < navigation.free.size():
		errors.append("На карте есть свободные участки без прохода от старта.")
	errors.append_array(_check_interior_access(interiors, navigation, reachable))
	errors.append_array(WorldAssets.access_errors(world, navigation, reachable))
	for discovery in world.get("discoveries", []):
		if discovery.get("floor", 1) == 1 and not _marker_bounds(discovery, interiors).has_point(_cell(discovery)):
			errors.append("Находка «%s» должна лежать в комнате здания." % discovery.title)
	var occupied := {start: true}
	for marker in _markers(world):
		var cell := _cell(marker)
		if not reachable.has(navigation.region_of(cell)) or occupied.has(cell):
			errors.append("Точка (%d, %d) недоступна или уже занята." % [cell.x, cell.y])
		if _pickup_needs_room(marker) and not _marker_bounds(marker, interiors, world.forms).has_point(cell):
			errors.append("Предмет «%s» должен находиться в указанном помещении." % marker.get("label", ""))
		occupied[cell] = true
	errors.append_array(_upper_marker_errors(world, navigation, reachable, false))
	errors.append_array(_gate_errors(world, interiors))
	return _result(errors)

static func prepare(world: Dictionary, primary_interior := {}, repair_optional_rooms := false, opposite_ends := false) -> Dictionary:
	var environment = world.get("environment")
	if environment is Dictionary:
		_clamp_number(environment, "fog", 0.0, 0.04)
		_clamp_number(environment, "sun", 0.15, 1.8)
	var forms = world.get("forms")
	if forms is Array:
		for form in forms:
			if form is Dictionary:
				if form.get("interior") is Dictionary and form.get("shape") not in LANDMARKS:
					form.interior = null
				if repair_optional_rooms and not is_same(form, primary_interior) and form.get("interior") != null and not _valid_interior(form):
					form.interior = null
				_clamp_number(form, "y", 0.0, 24.0)
				_clamp_number(form, "h", 0.02, 24.0)
				if form.get("shape") in Animals.KINDS:
					form.merge({"solid": false, "y": 0.0, "w": 1, "d": 1, "h": Animals.HEIGHTS[form.shape], "surface": "matte"}, true)
				elif form.get("shape") in ["crab", "rabbit", "stump"]:
					form.merge({"solid": false, "y": 0.0, "w": 1, "d": 1}, true)
					if form.shape == "rabbit":
						form.h = 0.62
					elif form.shape == "stump":
						_clamp_number(form, "h", 0.24, 0.68)
				if form.get("shape") == "box" and form.get("solid") is bool and _number(form.get("h"), 0.02, 0.12) and form.get("y") == 0.0:
					form.solid = false
	var errors := _field_errors(world)
	if not errors.is_empty():
		return _result(errors)
	var width := int(world.map.width)
	var depth := int(world.map.depth)
	var moved_to_edge: Array[Dictionary] = []
	for form in world.forms:
		if repair_optional_rooms and (int(form.x) >= width or int(form.z) >= depth) and _is_ground_scenery(form) and not form.has("model"):
			moved_to_edge.append(form)
		form.x = mini(int(form.x), width - 1)
		form.z = mini(int(form.z), depth - 1)
		form.w = mini(int(form.w), width - int(form.x))
		form.d = mini(int(form.d), depth - int(form.z))
		_normalize_form(form, width, depth)
	if repair_optional_rooms:
		_separate_ground_scenery(world, Vector2i(width, depth), moved_to_edge)
	_ground_forms(world.forms)
	var seen := {}
	world.forms = world.forms.filter(func(form):
		var key := JSON.stringify(form)
		if seen.has(key):
			return false
		seen[key] = true
		return true)
	errors.append_array(_interior_errors(world.forms))
	if not errors.is_empty():
		return _result(errors)
	var interiors := _interiors(world.forms)
	var cell_size := float(world.map.cell_size)
	var navigation := _navigation(width, depth, world.forms, interiors, cell_size, WorldAssets.obstacles(world))
	var start := _cell(world.player_start)
	if repair_optional_rooms and navigation.free.is_empty():
		# A solid box covering every cell is often the model's ground plane.
		for form in world.forms:
			if form.shape == "box" and form.solid and form.y == 0.0 and _footprint(form) == Rect2i(0, 0, width, depth):
				form.solid = false
				form.h = 0.075
		navigation = _navigation(width, depth, world.forms, interiors, cell_size, WorldAssets.obstacles(world))
	if world.forms.any(func(form): return form.has("model")):
		ModelPlacement.place_indoor(world)
		ModelPlacement.place_outdoor_relations(world)
		navigation = _navigation(width, depth, world.forms, interiors, cell_size, WorldAssets.obstacles(world))
	if opposite_ends and world.exit is Dictionary and not navigation.reachable(start).has(navigation.region_of(_cell(world.exit))):
		_open_corridor(world.forms, start, _cell(world.exit), Vector2i(width, depth))
		_ground_forms(world.forms)
		navigation = _navigation(width, depth, world.forms, interiors, cell_size, WorldAssets.obstacles(world))
	if not _ground_connected(navigation, start, interiors):
		navigation = _restore_ground_access(world, interiors, start)
	if not navigation.free.has(navigation.region_of(start)):
		start = navigation.nearest(start, navigation.free, {})
		if start.x < 0:
			return _result(["Карта целиком перекрыта формами. Оставь свободное пространство для игрока."])
		world.player_start = {"x": start.x, "z": start.y}
	var reachable := navigation.reachable(start)
	if primary_interior.get("interior") is Dictionary:
		var approach := InteriorPlan.new(primary_interior).approach
		var region := navigation.region_of(approach)
		if not reachable.has(region) and navigation.free.has(region):
			start = approach
			world.player_start = {"x": start.x, "z": start.y}
			reachable = navigation.reachable(start)
	var linked := _story_models(world)
	var marker_error := _place_ground_markers(world, interiors, navigation, reachable, start, linked)
	if not marker_error.is_empty():
		return _result([marker_error])
	start = _cell(world.player_start)
	reachable = navigation.reachable(start)
	errors.append_array(_upper_marker_errors(world, navigation, reachable, true))
	for index in linked:
		var point: Dictionary = world.story_points[index]
		linked[index].merge({"x": point.x, "z": point.z}, true)
	return validate(world) if errors.is_empty() else _result(errors)

static func _story_models(world: Dictionary) -> Dictionary:
	var linked := {}
	var points: Array = world.get("story_points", [])
	for form in world.forms:
		var step := int(form.get("model", {}).get("interaction", 0))
		if step > 0 and step <= points.size():
			# Coordinates are mutated during repair, so key by step rather than point value.
			linked[step - 1] = form
	return linked

static func _story_model(marker: Dictionary, world: Dictionary, linked: Dictionary) -> Dictionary:
	return linked.get(_story_index(marker, world), {})

static func _story_index(marker: Dictionary, world: Dictionary) -> int:
	var points: Array = world.get("story_points", [])
	return points.find_custom(func(point): return is_same(point, marker))

static func _place_ground_markers(world: Dictionary, interiors: Array[InteriorPlan], navigation: Navigation, reachable: Dictionary, start: Vector2i, linked: Dictionary) -> String:
	var targets: Array[Dictionary] = []
	var routes := _routes_with_gates(world, interiors, start, _gate_specs(world))
	var collection_step: int = world.get("story", {}).get("stages", []).find_custom(func(stage): return stage.action == "collect")
	for marker in _markers(world):
		var index := _story_index(marker, world)
		var model: Dictionary = linked.get(index, {})
		var fixed_room := not _gate_destination_rooms(world, index, model).is_empty()
		var restricted: bool = fixed_room or marker.has("title") or _pickup_needs_room(marker) or model.has("relation") or model.get("model", {}).get("placement") in ["inside", "outside"]
		var phase := collection_step if index < 0 and world.collectibles.any(func(item): return is_same(item, marker)) else index
		var route: Dictionary = routes.get(phase, {"navigation": navigation, "reachable": reachable})
		targets.append({"marker": marker, "origin": _cell(marker), "areas": _ground_marker_areas(marker, world, interiors, linked),
			"restricted": restricted, "navigation": route.navigation, "reachable": route.reachable})
	var attempt := _match_ground_markers(targets, {start: -1})
	if attempt.failed >= 0:
		# A small room may have only one matching cell. Give that cell to its
		# objective and move the spawn within its original unlocked component.
		var alternative := _match_ground_markers(targets, {})
		if alternative.failed < 0:
			var starting: Dictionary = routes.get(0, {"navigation": navigation, "reachable": reachable})
			var replacement: Vector2i = starting.navigation.nearest(start, starting.reachable, alternative.cells)
			if replacement.x >= 0:
				world.player_start = {"x": replacement.x, "z": replacement.y}
				attempt = alternative
	if attempt.failed >= 0:
		var marker: Dictionary = targets[attempt.failed].marker
		var step := _story_index(marker, world)
		var label: String = world.story.stages[step].target if step >= 0 else str(marker.get("title", marker.get("label", "Выход" if is_same(marker, world.exit) else "Предмет")))
		return "Для «%s» не нашлось свободной клетки на доступном участке карты." % label
	for cell: Vector2i in attempt.cells:
		var index: int = attempt.cells[cell]
		if index >= 0:
			targets[index].marker.merge({"x": cell.x, "z": cell.y}, true)
	return ""

static func _match_ground_markers(targets: Array[Dictionary], cells: Dictionary) -> Dictionary:
	var displaced: Array[int] = []
	for index in targets.size():
		var target := targets[index]
		var origin: Vector2i = target.origin
		if not cells.has(origin) and target.reachable.has(target.navigation.region_of(origin)) and target.areas.any(func(area): return area.has_point(origin)):
			cells[origin] = index
		else:
			displaced.append(index)
	for index in displaced:
		if not _claim_ground_cell(targets, index, cells, {}):
			return {"failed": index, "cells": cells}
	return {"failed": -1, "cells": cells}

static func _claim_ground_cell(targets: Array[Dictionary], index: int, cells: Dictionary, visited: Dictionary) -> bool:
	var target := targets[index]
	var navigation: Navigation = target.navigation
	var reachable: Dictionary = target.reachable
	var cell := _nearest_in_areas(navigation, target.origin, reachable, cells, target.areas)
	if cell.x < 0 and not target.restricted:
		cell = navigation.nearest(target.origin, reachable, cells)
	if cell.x >= 0:
		cells[cell] = index
		return true
	# Reassign an earlier objective when it can yield a contested cell.
	for occupied: Vector2i in cells.keys():
		var occupant: int = cells[occupied]
		if occupant < 0 or visited.has(occupied) or not reachable.has(navigation.region_of(occupied)) or (target.restricted and not target.areas.any(func(area): return area.has_point(occupied))):
			continue
		visited[occupied] = true
		if _claim_ground_cell(targets, occupant, cells, visited):
			cells[occupied] = index
			return true
	return false

static func _gate_destination_rooms(world: Dictionary, index: int, model: Dictionary) -> Array[Rect2i]:
	if index >= 0 and model.is_empty():
		for building in world.forms:
			var interior = building.get("interior")
			if interior is Dictionary and interior.has("gate_after") and index == StoryPlan.after_gate(world.story.stages, int(interior.gate_after)):
				return InteriorPlan.new(building).rooms
	return []

static func _ground_marker_areas(marker: Dictionary, world: Dictionary, interiors: Array[InteriorPlan], linked: Dictionary) -> Array[Rect2i]:
	var bounds := Rect2i(0, 0, int(world.map.width), int(world.map.depth))
	var index := _story_index(marker, world)
	var form: Dictionary = linked.get(index, {})
	var gate_rooms := _gate_destination_rooms(world, index, form)
	if not gate_rooms.is_empty():
		return gate_rooms
	if marker.has("relation"):
		var rooms: Array[Rect2i] = []
		for anchor in Spatial.anchors(world.forms, marker.relation.anchor):
			rooms.append_array(Spatial.rooms(anchor, marker.relation.kind))
		return rooms
	if form.has("relation"):
		var areas: Array[Rect2i] = []
		for anchor in Spatial.anchors(world.forms, form.relation.anchor):
			if not is_same(anchor, form):
				areas.append_array(Spatial.marker_areas(anchor, form.relation.kind, bounds))
		return areas
	if form.get("model", {}).get("placement") == "inside":
		var rooms: Array[Rect2i] = []
		for interior in interiors:
			rooms.append_array(interior.rooms)
		return rooms
	if form.get("model", {}).get("placement") == "outside":
		var buildings: Array[Rect2i] = []
		for building in world.forms:
			if building.shape in LANDMARKS:
				buildings.append(_footprint(building))
		var outdoor := Navigation.new(bounds.size.x, bounds.size.y, buildings)
		var outside: Array[Rect2i] = []
		for region: Vector2i in outdoor.free:
			outside.append(outdoor.region_bounds(region))
		return outside
	var room := _marker_bounds(marker, interiors, world.forms)
	var result: Array[Rect2i] = []
	if room.has_area():
		result.append(room)
	elif not (marker.has("title") or _pickup_needs_room(marker)):
		result.append(bounds)
	return result

static func _nearest_in_areas(navigation: Navigation, origin: Vector2i, reachable: Dictionary, occupied: Dictionary, areas: Array[Rect2i]) -> Vector2i:
	var best := Vector2i(-1, -1)
	var distance := INF
	for area in areas:
		var cell := navigation.nearest(origin, reachable, occupied, area)
		if cell.x < 0:
			continue
		var cost := float(absi(cell.x - origin.x) + absi(cell.y - origin.y))
		if cost < distance:
			best = cell
			distance = cost
	return best

static func _is_ground_scenery(form: Dictionary) -> bool:
	return form.y == 0.0 and float(form.h) >= 0.15 and form.get("interior") == null and form.get("floor", 1) == 1 and form.get("surface") not in ["water", "lava"] and form.shape != "island_sea"

static func _separate_ground_scenery(world: Dictionary, bounds: Vector2i, moved_to_edge: Array[Dictionary]) -> void:
	var occupied := {}
	for form in world.forms:
		if not _is_ground_scenery(form) or form.shape in ["canopy", "ring"]:
			continue
		var area := _footprint(form)
		var model: Dictionary = form.get("model", {})
		var movable: bool = not form.has("relation") and model.get("interaction", 0) == 0 and model.get("placement") not in ["inside", "passage"]
		var collided := occupied.has(area.position)
		if movable and not collided and moved_to_edge.any(func(item): return is_same(item, form)):
			collided = world.forms.any(func(other):
				return not is_same(form, other) and _is_ground_scenery(other) and area.intersects(_footprint(other))
			)
		if movable and collided:
			var destination := WorldFeatures.free_footprint(world, bounds, area.size, area.position, Rect2i(), [], false, form)
			if destination.x >= 0:
				form.x = destination.x
				form.z = destination.y
				area.position = destination
		occupied[area.position] = true

static func populate_trees(world: Dictionary, counts: Dictionary) -> void:
	if counts.get("tree", 0) <= 24 and counts.get("pine", 0) <= 24:
		return
	var bounds := Rect2i(0, 0, int(world.map.width), int(world.map.depth))
	var occupied: Array[Rect2i] = WorldAssets.obstacles(world)
	for form in world.forms:
		if form.h > 0.15 or form.get("surface") in ["water", "lava"]:
			if form.shape != "island_sea":
				occupied.append(_footprint(form))
		if form.get("interior") is Dictionary:
			occupied.append(Rect2i(InteriorPlan.new(form).approach, Vector2i.ONE))
	for marker in _markers(world) + [world.player_start]:
		occupied.append(Rect2i(_cell(marker), Vector2i.ONE).grow(1))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(JSON.stringify(world))
	for kind in ["tree", "pine"]:
		var target := int(counts.get(kind, 0))
		if target <= 24:
			continue
		var trees: Array = world.forms.filter(func(form): return form.shape == kind)
		if trees.is_empty():
			continue
		var seen := {}
		for tree in trees:
			seen[_cell(tree)] = true
		for attempt in mini(2048, bounds.get_area() * 4):
			if seen.size() >= target or world.forms.size() >= MAX_FORMS:
				break
			var cell := Vector2i(rng.randi_range(0, bounds.size.x - 1), rng.randi_range(0, bounds.size.y - 1))
			if occupied.any(func(area): return area.has_point(cell)):
				continue
			var tree: Dictionary = trees[seen.size() % trees.size()].duplicate()
			tree.merge({"x": cell.x, "z": cell.y, "w": 1, "d": 1, "y": 0.0, "h": clampf(tree.h * rng.randf_range(0.82, 1.18), 0.02, 24.0)}, true)
			world.forms.append(tree)
			if validate(world).valid:
				seen[cell] = true
				occupied.append(Rect2i(cell, Vector2i.ONE))
			else:
				world.forms.pop_back()

# _align_corridor puts both endpoints on one axis. Keep the existing layout
# whenever it is traversable. Otherwise pull crosswise obstacles to its banks.
static func _open_corridor(forms: Array, start: Vector2i, goal: Vector2i, bounds: Vector2i) -> void:
	var cross_axis := 1 if start.y == goal.y else 0
	if start[cross_axis] != goal[cross_axis]:
		return
	var lane := Rect2i(start.min(goal), (goal - start).abs() + Vector2i.ONE)
	var center := start[cross_axis]
	if center < 1 or center >= bounds[cross_axis] - 1:
		return
	for form in forms:
		var area := _footprint(form)
		if not form.solid or form.get("interior") is Dictionary or float(form.y) >= HEADROOM or not area.intersects(lane):
			continue
		var left := area.get_center()[cross_axis] < center
		var space := center if left else bounds[cross_axis] - center - 1
		var width := mini(area.size[cross_axis], space)
		form["x" if cross_axis == 0 else "z"] = center - width if left else center + 1
		form["w" if cross_axis == 0 else "d"] = width

static func _navigation(width: int, depth: int, forms: Array, interiors: Array[InteriorPlan], cell_size: float, reserved: Array[Rect2i] = []) -> Navigation:
	var obstacles: Array[Rect2i] = reserved.duplicate()
	for form in forms:
		if form.has("model") and form.model.placement == "passage" and form.get("floor", 1) == 1:
			obstacles.append_array(ModelPlacement.passage_obstacles(form, cell_size, HEADROOM))
		if form.get("interior") is Dictionary and form.interior.get("floors", 1) > 1:
			obstacles.append(Stairs.opening(_footprint(form), form.interior.entrance, Stairs.style(form)))
		if _blocks_ground(form):
			obstacles.append(_footprint(form))
	for interior in interiors:
		obstacles.append_array(interior.walls)
	return Navigation.new(width, depth, obstacles)

static func _blocks_ground(form: Dictionary) -> bool:
	return form.solid and form.get("floor", 1) == 1 and float(form.y) < HEADROOM and not form.get("interior") is Dictionary

static func _ground_connected(navigation: Navigation, start: Vector2i, interiors: Array[InteriorPlan]) -> bool:
	if navigation.free.is_empty():
		return false
	var entry := start if navigation.free.has(navigation.region_of(start)) else navigation.nearest(start, navigation.free, {})
	var reachable := navigation.reachable(entry)
	return reachable.size() == navigation.free.size() and _check_interior_access(interiors, navigation, reachable).is_empty()

static func _restore_ground_access(world: Dictionary, interiors: Array[InteriorPlan], start: Vector2i) -> Navigation:
	var width := int(world.map.width)
	var depth := int(world.map.depth)
	var cell_size := float(world.map.cell_size)
	var reserved := WorldAssets.obstacles(world)
	# Add unbound scenery back only while all free ground and stair approaches
	# remain connected. Interiors and the landmarks used by objectives stay fixed.
	var anchored := {}
	for form in world.forms:
		if form.has("relation"):
			anchored[form.relation.anchor] = true
	for item in world.collectibles:
		if item.has("relation"):
			anchored[item.relation.anchor] = true
	var movable: Array = world.forms.filter(func(form):
		var model: Dictionary = form.get("model", {})
		return _blocks_ground(form) and float(form.y) == 0.0 and not form.has("relation") \
			and not anchored.has(model.get("id", "shape/" + form.shape)) and model.get("placement", "any") in ["any", "outside"] \
			and not world.forms.any(func(other): return float(other.y) > 0.0 and _footprint(form).intersects(_footprint(other))))
	var placed: Array = world.forms.filter(func(form): return not movable.has(form))
	var draft := world.duplicate(false)
	draft.forms = placed
	var navigation := _navigation(width, depth, placed, interiors, cell_size, reserved)
	if not _ground_connected(navigation, start, interiors):
		return _navigation(width, depth, world.forms, interiors, cell_size, reserved)
	for form: Dictionary in movable:
		var area := _footprint(form)
		var candidates: Array[Rect2i] = [area]
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var inset := side.abs()
			if (area.size - inset).x > 0 and (area.size - inset).y > 0:
				candidates.append(Rect2i(area.position + side.max(Vector2i.ZERO), area.size - inset))
		var kept := false
		for candidate in candidates:
			form.merge({"x": candidate.position.x, "z": candidate.position.y, "w": candidate.size.x, "d": candidate.size.y}, true)
			var next := _navigation(width, depth, placed + [form], interiors, cell_size, reserved)
			if not _ground_connected(next, start, interiors):
				continue
			placed.append(form)
			navigation = next
			kept = true
			break
		if not kept:
			var position := WorldFeatures.free_footprint(draft, Vector2i(width, depth), area.size, area.position, Rect2i(), reserved)
			if position.x >= 0:
				form.merge({"x": position.x, "z": position.y, "w": area.size.x, "d": area.size.y}, true)
				var next := _navigation(width, depth, placed + [form], interiors, cell_size, reserved)
				if _ground_connected(next, start, interiors):
					placed.append(form)
					navigation = next
					kept = true
		if not kept:
			if form.has("model"):
				form.merge({"x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y}, true)
				placed.append(form)
				navigation = _navigation(width, depth, placed, interiors, cell_size, reserved)
				continue
			form.merge({"x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y,
				"shape": "box", "h": 0.075, "solid": false}, true)
			form.erase("glow")
			form.erase("beacon_after")
	return navigation

static func _interiors(forms: Array) -> Array[InteriorPlan]:
	var result: Array[InteriorPlan] = []
	for form in forms:
		if form.get("interior") is Dictionary:
			result.append(InteriorPlan.new(form))
	return result

static func _pickup_needs_room(marker: Dictionary) -> bool:
	return marker.has("relation") or (marker.has("model") and marker.has("floor"))

static func _marker_bounds(marker: Dictionary, interiors: Array[InteriorPlan], forms: Array = []) -> Rect2i:
	var origin := _cell(marker)
	if marker.has("relation"):
		var chosen := Rect2i()
		var best_distance := INF
		for anchor in Spatial.anchors(forms, marker.relation.anchor):
			for room in Spatial.rooms(anchor, marker.relation.kind):
				var cell: Vector2i = origin.clamp(room.position, room.end - Vector2i.ONE)
				var cost := origin.distance_squared_to(cell)
				if cost < best_distance:
					chosen = room
					best_distance = cost
		return chosen
	var closest: InteriorPlan
	var distance := 9223372036854775807
	for interior in interiors:
		var nearest := origin.clamp(interior.footprint.position, interior.footprint.end - Vector2i.ONE)
		var gap := absi(nearest.x - origin.x) + absi(nearest.y - origin.y)
		if gap < distance and (gap == 0 or marker.has("title") or _pickup_needs_room(marker)):
			closest = interior
			distance = gap
	if closest == null:
		return Rect2i()
	var requested: String = marker.get("room", "any")
	if requested != "any":
		var front := closest.rooms[0]
		var back := closest.rooms[-1]
		var anchor := closest.entrance
		if (back.get_center() - anchor).length_squared() < (front.get_center() - anchor).length_squared():
			return back if requested == "front" else front
		return front if requested == "front" else back
	for room in closest.rooms:
		if room.has_point(origin):
			return room
	return closest.footprint.grow(-1)

# Compact incidental props cannot contain rooms. Keep their exterior geometry.
static func _normalize_form(form: Dictionary, width: int, depth: int) -> void:
	if form.get("interior") is Dictionary:
		var original := {"x": form.x, "z": form.z, "w": form.w, "d": form.d}
		_leave_approach(form, width, depth)
		if not _interior_fits(form) and form.get("model", {}).get("placement") != "enterable":
			form.merge(original, true)
			form.interior = null
	if form.get("interior") is Dictionary:
		return
	var surface: String = form.get("surface", "stone")
	if form.shape == "island_sea":
		form.merge({"x": 0, "z": 0, "w": width, "d": depth, "h": 0.045, "y": 0.0, "solid": false, "surface": "water"}, true)
	elif surface in ["water", "lava"] or (form.shape in LANDMARKS and float(form.h) <= 0.5):
		form.shape = "box"
		form.h = minf(float(form.h), 0.12)
		form.solid = false
	elif form.shape == "canopy":
		form.h = maxf(float(form.h), 2.55)
		form.solid = false
	elif form.shape not in Animals.KINDS and not form.has("model") and not form.solid and float(form.h) > 0.5 and float(form.y) < HEADROOM:
		# Body collisions and navigation must agree for eye-level geometry.
		form.solid = true

# Reserve a sidewalk cell if the entrance side touches the map edge.
static func _leave_approach(form: Dictionary, width: int, depth: int) -> void:
	match form.interior.entrance:
		"north":
			if form.z == 0:
				form.z = 1
				form.d -= 1
		"west":
			if form.x == 0:
				form.x = 1
				form.w -= 1
		"south":
			form.d = mini(int(form.d), depth - int(form.z) - 1)
		"east":
			form.w = mini(int(form.w), width - int(form.x) - 1)

static func _interior_errors(forms: Array) -> Array[String]:
	var errors: Array[String] = []
	for form in forms:
		var interior = form.get("interior")
		if not interior is Dictionary:
			continue
		if not _interior_fits(form):
			errors.append("Проверь размер здания в (%d, %d), высоту каждого этажа и свободное место под лестницу и двери." % [form.x, form.z])
	return errors

static func _interior_fits(form: Dictionary) -> bool:
	var interior: Dictionary = form.interior
	var depth := int(form.w) if interior.entrance in ["east", "west"] else int(form.d)
	var floors := int(interior.get("floors", 1))
	if interior.get("open_shaft", false) and (floors < 2 or form.shape != "tower" or Stairs.style(form) != "spiral" or interior.layout != "hall"):
		return false
	if floors > 1:
		if mini(int(form.w), int(form.d)) < Stairs.minimum_extent(form) or float(form.h) < Stairs.level_height(floors + 1):
			return false
		var plan := InteriorPlan.new(form)
		var style := Stairs.style(form)
		var opening := Stairs.opening(plan.footprint, interior.entrance, style)
		for wall in plan.walls:
			if wall.intersects(opening) or wall.has_point(Stairs.lower_approach(opening, style)) or wall.has_point(Stairs.upper_landing(opening, style)):
				return false
	if interior.layout == "custom":
		return mini(int(form.w), int(form.d)) >= 5 and float(form.h) >= 2.65 and InteriorPlan.new(form).split_count == interior.splits.size()
	return int(form.w) >= 3 and int(form.d) >= 3 and float(form.h) >= 2.65 and (interior.layout == "hall" or depth >= 5)

static func _check_interior_access(interiors: Array[InteriorPlan], navigation: Navigation, reachable: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	for interior in interiors:
		if not reachable.has(navigation.region_of(interior.approach)) or not reachable.has(navigation.region_of(interior.entrance)):
			errors.append("Снаружи нет подхода ко входу (%d, %d)." % [interior.entrance.x, interior.entrance.y])
		if interior.stair_approach.x >= 0 and not reachable.has(navigation.region_of(interior.stair_approach)):
			errors.append("Нет подхода к лестнице в здании у (%d, %d)." % [interior.entrance.x, interior.entrance.y])
		for room in interior.rooms:
			if navigation.nearest(room.get_center(), reachable, {}, room).x < 0:
				errors.append("В здание у (%d, %d) нужен проходимый маршрут до каждой комнаты." % [interior.entrance.x, interior.entrance.y])
				break
	return errors

static func _field_errors(world: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var fields := ["schema_version", "world_name", "map", "environment", "player_start", "forms", "collectibles", "exit"]
	for field in WorldAssets.FIELDS:
		if world.has(field):
			fields.append(field)
	if world.has("discoveries"):
		fields.append("discoveries")
	if world.has("story") or world.has("story_points"):
		fields.append_array(["story", "story_points"])
	if not _fields(world, fields) or world.schema_version != VERSION:
		return ["Ожидается полный план мира версии 2.0."]
	if not world.world_name is String or world.world_name.strip_edges().is_empty() or world.world_name.length() > 64:
		errors.append("Имя мира должно содержать от 1 до 64 символов.")
	var map = world.map
	if not _fields(map, ["width", "depth", "cell_size"]) or not (_integer(map.width, 1) and _integer(map.depth, 1) and _number(map.cell_size, 2.0, 4.0)):
		errors.append("Допустимые размеры карты от одной клетки по каждой оси, размер клетки 2–4 метра.")
	else:
		errors.append_array(WorldAssets.plan_errors(world, Vector2i(int(map.width), int(map.depth))))
	var environment = world.environment
	var environment_fields := ["ground", "sky", "light", "fog", "sun"]
	if environment is Dictionary and environment.has("time"):
		environment_fields.append("time")
	if environment is Dictionary and environment.has("ground_material"):
		environment_fields.append("ground_material")
	if not _fields(environment, environment_fields) or not (_color(environment.ground) and _color(environment.sky) and _color(environment.light) and _number(environment.fog, 0.0, 0.04) and _number(environment.sun, 0.15, 1.8) and environment.get("time", "day") in TIMES_OF_DAY):
		errors.append("Некорректные цвета, туман или освещение в environment.")
	elif environment.get("ground_material", "terrain") not in Materials.GROUND_TYPES:
		errors.append("Текстура земли должна быть forest, sand, snow или terrain.")
	if not _valid_cell(world.player_start, ["x", "z"]):
		errors.append("Укажи координаты старта целыми числами от нуля.")
	if not world.forms is Array or world.forms.is_empty() or world.forms.size() > MAX_FORMS:
		errors.append("Ожидается от 1 до %d форм." % MAX_FORMS)
	else:
		for index in world.forms.size():
			var form = world.forms[index]
			var form_fields := ["shape", "x", "z", "w", "d", "h", "y", "color", "solid"]
			if form is Dictionary and form.has("surface"):
				form_fields.append("surface")
			if form is Dictionary and form.has("interior"):
				form_fields.append("interior")
			if form is Dictionary and form.has("beacon_after"):
				form_fields.append("beacon_after")
			if form is Dictionary and form.has("model"):
				form_fields.append_array(["model", "heading"])
			if form is Dictionary and form.has("relation"):
				form_fields.append("relation")
			if form is Dictionary and form.has("floor"):
				form_fields.append("floor")
			if form is Dictionary and form.has("glow"):
				form_fields.append("glow")
			if form is Dictionary and form.has("animal_action"):
				form_fields.append("animal_action")
			if not _valid_cell(form, form_fields) or form.get("surface", "stone") not in ["stone", "wood", "metal", "water", "matte", "lava"]:
				errors.append("Некорректные поля формы %d." % (index + 1))
				continue
			if form.shape not in SHAPES + ["custom_model"] or not _integer(form.w, 1) or not _integer(form.d, 1) or not _number(form.h, 0.02, 24.0) or not _number(form.y, 0.0, 24.0) or not _color(form.color) or not form.solid is bool:
				errors.append("Некорректные форма, габариты или материал в forms[%d]." % index)
			if form.has("model") and (not GeneratedModel.valid(form.model) or not ModelPlacement.valid_heading(form.heading) or (form.shape not in ["custom_model"] + LANDMARKS)):
				errors.append("Некорректные данные сгенерированной модели %d." % (index + 1))
			elif form.shape == "custom_model" and not form.has("model"):
				errors.append("Для формы %d нужна геометрия модели." % (index + 1))
			if form.has("relation") and (not form.has("model") or not Spatial.valid(form.relation)):
				errors.append("Некорректная связь с ориентиром у формы %d." % (index + 1))
			if form.has("floor") and (not form.has("model") or form.get("interior") is Dictionary or not _integer(form.floor, 1, Stairs.MAX_FLOORS)):
				errors.append("Некорректный этаж у модели %d." % (index + 1))
			if form.has("glow") and (form.shape != "mushroom" or not form.glow is bool):
				errors.append("Некорректное свечение у формы %d." % (index + 1))
			if form.has("animal_action") and (form.shape not in Animals.KINDS or form.animal_action not in Animals.CLIPS):
				errors.append("Некорректное движение животного у формы %d." % (index + 1))
			if form.shape in Animals.KINDS and (form.solid or form.get("surface") in ["water", "lava"]):
				errors.append("Животное %d должно находиться на суше и не перекрывать маршрут." % (index + 1))
			if form.shape == "island_sea" and (form.get("surface") != "water" or form.solid or form.get("interior") != null):
				errors.append("Море вокруг острова должно иметь материал water без объёмного препятствия или интерьера.")
			if form.has("beacon_after") and (form.shape != "tower" or not _integer(form.beacon_after, 1, 10)):
				errors.append("Для маяка укажи номер этапа включения.")
			if form.get("interior") != null and not _valid_interior(form):
				errors.append("Интерьер допустим только в здании с входом, планировкой и назначением комнат.")
	var discoveries = world.get("discoveries", [])
	if not discoveries is Array or discoveries.size() > 6:
		errors.append("Допустимо до шести находок в комнатах.")
	else:
		for discovery in discoveries:
			var discovery_fields := ["x", "z", "title", "text"]
			if discovery is Dictionary:
				for field in ["room", "floor", "display"]:
					if discovery.has(field):
						discovery_fields.append(field)
			if not _valid_cell(discovery, discovery_fields) or not _integer(discovery.get("floor", 1), 1, Stairs.MAX_FLOORS) or discovery.get("room", "any") not in InteriorPlan.DISCOVERY_ROOMS or not _short_text(discovery.title, 42) or not _short_text(discovery.text, 230):
				errors.append("Для находки нужны координаты, название и короткий текст.")
			elif discovery.get("display", "") not in ["", "inscription"]:
				errors.append("Неизвестный вид находки.")
	if not world.collectibles is Array or world.collectibles.size() > COLLECTIBLE_LIMIT:
		errors.append("Допустимо до восьми предметов.")
	else:
		for index in world.collectibles.size():
			if not _valid_collectible(world.collectibles[index]):
				errors.append("Некорректный предмет %d." % (index + 1))
	if world.exit != null and not _valid_marker(world.exit):
		errors.append("Укажи координаты и цвет выхода или null.")
	if world.has("story"):
		if not StoryPlan.is_valid(world.story) or world.story.stages.is_empty() or not world.story_points is Array or world.story_points.size() != world.story.stages.size():
			errors.append("Укажи отдельную точку для каждого этапа сюжета.")
		else:
			for marker in world.story_points:
				if not _valid_cell(marker, ["x", "z", "floor"] if marker is Dictionary and marker.has("floor") else ["x", "z"]) or not _integer(marker.get("floor", 1), 1, Stairs.MAX_FLOORS):
					errors.append("Точки сюжета должны содержать целые координаты x и z.")
			var collect_steps: Array = world.story.stages.filter(func(stage): return stage.action == "collect")
			if collect_steps.is_empty() and world.collectibles != []:
				errors.append("Добавь этап сбора для указанных предметов.")
			if not collect_steps.is_empty() and (collect_steps.size() != 1 or world.collectibles == [] or (world.story.stages[-1].action == "collect" and not world.story.endings.is_empty())):
				errors.append("Укажи один этап сбора с предметами. Выбор финала привяжи к разговору, записи или устройству.")
	for form in world.forms if world.forms is Array else []:
		if form is Dictionary and form.has("beacon_after") and _integer(form.beacon_after, 1, 10):
			var story = world.get("story")
			if not StoryPlan.is_valid(story) or form.beacon_after > story.stages.size() or story.stages[int(form.beacon_after) - 1].action != "use":
				errors.append("Маяк включается на этапе взаимодействия.")
	return errors

static func _short_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

static func _valid_interior(form: Dictionary) -> bool:
	var interior = form.get("interior")
	if not interior is Dictionary or form.get("shape") not in LANDMARKS or not form.get("solid") is bool or not form.solid:
		return false
	var fields := ["entrance", "layout", "furnishing"]
	if interior.get("layout") == "custom":
		fields.append("splits")
		if not ModelPlacement.valid_partitions(interior.get("splits")):
			return false
	for field in ["floors", "stairs", "open_shaft", "floor_furnishings", "gate_after"]:
		if interior.has(field):
			fields.append(field)
	if not interior.get("open_shaft", false) is bool:
		return false
	var furnishings = interior.get("floor_furnishings", [])
	if not furnishings is Array or furnishings.size() > Stairs.MAX_FLOORS or furnishings.any(func(item): return item != null and item not in InteriorPlan.FURNISHINGS):
		return false
	return _fields(interior, fields) and _integer(interior.get("floors", 1), 1, Stairs.MAX_FLOORS) and Stairs.style({"interior": interior}) in Stairs.STYLES and (not interior.has("gate_after") or _integer(interior.gate_after, 1, 10)) and interior.entrance in InteriorPlan.SIDES and interior.layout in InteriorPlan.LAYOUTS and interior.furnishing in InteriorPlan.FURNISHINGS

static func _clamp_number(data: Dictionary, key: String, minimum: float, maximum: float) -> void:
	var value = data.get(key)
	if (value is int or value is float) and is_finite(float(value)):
		data[key] = clampf(float(value), minimum, maximum)

static func _ground_forms(forms: Array) -> void:
	var ordered := forms.duplicate()
	ordered.sort_custom(func(a, b): return float(a.y) < float(b.y))
	var supports: Array[Dictionary] = []
	for form in ordered:
		var original_y := float(form.y)
		form.y = 0.0
		var footprint := Rect2(Vector2(float(form.x), float(form.z)), Vector2(float(form.w), float(form.d)))
		if original_y > 0.0 and not str(form.shape) in LANDMARKS and form.get("surface", "stone") != "water":
			for support in supports:
				var overlap: Rect2 = footprint.intersection(support.footprint)
				if absf(support.top - original_y) <= 0.3 and overlap.get_area() >= footprint.get_area() * 0.4:
					form.y = support.top
					break
		if form.solid and form.shape in ["box", "cylinder"] + LANDMARKS:
			supports.append({"footprint": footprint, "top": float(form.y) + float(form.h)})

static func _valid_collectible(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var fields := MARKER_FIELDS.duplicate()
	if value.has("label"):
		if not _short_text(value.label, 42):
			return false
		fields.append("label")
	if value.has("kind"):
		if value.kind not in ["key", "sensor"]:
			return false
		fields.append("kind")
	if value.has("model"):
		if not GeneratedModel.valid(value.model, 0) or value.model.kind != "prop" or value.model.placement != "any":
			return false
		fields.append("model")
	if value.has("floor"):
		if not _integer(value.floor, 1, Stairs.MAX_FLOORS):
			return false
		fields.append("floor")
	if value.has("relation"):
		var relation = value.relation
		if not Spatial.valid(relation) or relation.kind not in Spatial.INDOOR or relation.get("floor", 1) != value.get("floor", 1):
			return false
		fields.append("relation")
	return _valid_cell(value, fields) and _color(value.color)

static func _valid_marker(value: Variant) -> bool:
	if value is Dictionary and value.has("facing"):
		return _valid_cell(value, MARKER_FIELDS + ["facing"]) and _color(value.color) and value.facing in ["x", "z"]
	return _valid_cell(value, MARKER_FIELDS) and _color(value.color)

static func _valid_cell(value: Variant, fields: Array) -> bool:
	return _fields(value, fields) and _integer(value.x, 0) and _integer(value.z, 0)

static func _fields(value: Variant, fields: Array) -> bool:
	return value is Dictionary and value.size() == fields.size() and value.has_all(fields)

static func _color(value: Variant) -> bool:
	return value is String and value.length() == 7 and value.begins_with("#") and Color.html_is_valid(value)

static func _number(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is int or value is float) and value >= minimum and value <= maximum

static func _integer(value: Variant, minimum: int, maximum: int = 2147483647) -> bool:
	return _number(value, minimum, maximum) and value == floorf(float(value))

static func _cell(value: Dictionary) -> Vector2i:
	return Vector2i(int(value.x), int(value.z))

static func _markers(world: Dictionary) -> Array:
	var markers: Array = world.collectibles.duplicate()
	markers.append_array(world.get("story_points", []))
	markers.append_array(world.get("discoveries", []))
	if world.exit is Dictionary:
		markers.push_front(world.exit)
	return markers.filter(func(marker): return marker.get("floor", 1) == 1)

static func _footprint(form: Dictionary) -> Rect2i:
	return Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))

static func _gate_specs(world: Dictionary) -> Array[Dictionary]:
	var gates: Array[Dictionary] = []
	for form in world.forms:
		if form.get("interior") is Dictionary and form.interior.has("gate_after"):
			var plan := InteriorPlan.new(form)
			gates.append({"step": int(form.interior.gate_after), "door": Rect2i(plan.entrance, Vector2i.ONE)})
	return gates

static func _routes_with_gates(world: Dictionary, interiors: Array[InteriorPlan], start: Vector2i, gates: Array[Dictionary]) -> Dictionary:
	var routes := {}
	if gates.is_empty():
		return routes
	var previous_count := -1
	var route := {}
	for index in world.get("story_points", []).size():
		var closed := WorldAssets.obstacles(world)
		for gate in gates:
			if index < gate.step:
				closed.append(gate.door)
		if closed.size() != previous_count:
			var navigation := _navigation(int(world.map.width), int(world.map.depth), world.forms, interiors, float(world.map.cell_size), closed)
			route = {"navigation": navigation, "reachable": navigation.reachable(start)}
			previous_count = closed.size()
		routes[index] = route
	return routes

static func _gate_errors(world: Dictionary, interiors: Array[InteriorPlan]) -> Array[String]:
	var errors: Array[String] = []
	var gates := _gate_specs(world)
	var markers: Array = world.get("story_points", [])
	for gate in gates:
		if gate.step > markers.size() or world.story.stages[gate.step - 1].action != "use":
			errors.append("Ворота должны открываться после указанного этапа взаимодействия.")
	if not errors.is_empty():
		return errors
	var routes := _routes_with_gates(world, interiors, _cell(world.player_start), gates)
	for index in routes:
		var route: Dictionary = routes[index]
		var collecting: bool = world.story.stages[index].action == "collect"
		var targets: Array = world.collectibles if collecting else [markers[index]]
		for target in targets:
			var cell := _ground_access_cell(target, world.forms)
			if not route.reachable.has(route.navigation.region_of(cell)):
				errors.append("Цель этапа %d недостижима, пока предыдущие ворота закрыты." % (index + 1))
	return errors

static func _ground_access_cell(marker: Dictionary, forms: Array) -> Vector2i:
	var cell := _cell(marker)
	var floor := int(marker.get("floor", 1))
	if floor > 1:
		for form in forms:
			if form.get("interior") is Dictionary and int(form.interior.get("floors", 1)) >= floor and _footprint(form).has_point(cell):
				var style := Stairs.style(form)
				var opening := Stairs.opening(_footprint(form), form.interior.entrance, style)
				return Stairs.lower_approach(opening, style)
	return cell

static func _upper_marker_errors(world: Dictionary, ground_navigation: Navigation, reachable: Dictionary, repair: bool) -> Array[String]:
	var errors: Array[String] = []
	var upper: Array[Dictionary] = []
	for form in world.forms:
		if not form.get("interior") is Dictionary or form.interior.get("floors", 1) <= 1:
			continue
		var plan := InteriorPlan.new(form)
		var footprint := plan.footprint
		var style := Stairs.style(form)
		var opening := Stairs.opening(footprint, form.interior.entrance, style)
		var approach := Stairs.lower_approach(opening, style)
		var landing := Stairs.upper_landing(opening, style)
		var previous := ground_navigation
		var accessible := reachable
		for floor in range(2, int(form.interior.floors) + 1):
			if not accessible.has(previous.region_of(approach)):
				errors.append("До лестницы в (%d, %d) нужен проход на этаже %d." % [form.x, form.z, floor - 1])
				break
			var obstacles := plan.walls.duplicate()
			obstacles.append(opening)
			obstacles.append(Rect2i(plan.entrance, Vector2i.ONE))
			for object in world.forms:
				if object.get("floor", 1) == floor and object.solid and footprint.encloses(_footprint(object)):
					obstacles.append(_footprint(object))
			var navigation := Navigation.new(int(world.map.width), int(world.map.depth), obstacles)
			accessible = navigation.reachable(landing)
			if not accessible.has(navigation.region_of(landing)):
				errors.append("Площадка лестницы в (%d, %d) перекрыта на этаже %d." % [form.x, form.z, floor])
				break
			for room in plan.rooms:
				if navigation.nearest(room.get_center(), accessible, {}, room).x < 0:
					errors.append("Нужен проход в каждую комнату на этаже %d в (%d, %d)." % [floor, form.x, form.z])
					break
			if not form.interior.get("open_shaft", false) or floor == int(form.interior.floors):
				upper.append({"navigation": navigation, "room": footprint.grow(-1), "reachable": accessible, "form": form, "floor": floor})
			previous = navigation
	var markers: Array = world.get("discoveries", []) + world.get("story_points", []) + world.collectibles
	var linked := _story_models(world)
	var occupied := {}
	for marker in markers:
		var floor := int(marker.get("floor", 1))
		if floor <= 1:
			continue
		if not occupied.has(floor):
			occupied[floor] = {}
		var origin := _cell(marker)
		var best := Vector2i(-1, -1)
		var distance := INF
		var relation: Dictionary = marker.get("relation", _story_model(marker, world, linked).get("relation", {}))
		var anchors: Array = Spatial.anchors(world.forms, relation.anchor) if not relation.is_empty() else []
		for building in upper:
			if building.floor != floor:
				continue
			var navigation: Navigation = building.navigation
			var rooms: Array = [building.room]
			if not relation.is_empty():
				if not anchors.any(func(anchor): return is_same(anchor, building.form)):
					continue
				rooms = Spatial.rooms(building.form, relation.kind, floor)
			for room in rooms:
				var cell := navigation.nearest(origin, building.reachable, occupied[floor], room)
				if cell.x >= 0 and origin.distance_squared_to(cell) < distance:
					best = cell
					distance = origin.distance_squared_to(cell)
		if best.x < 0 or (not repair and origin != best):
			errors.append("У точки (%d, %d) нет свободной площадки на этаже %d." % [origin.x, origin.y, floor])
			continue
		if repair:
			marker.x = best.x
			marker.z = best.y
		occupied[floor][best] = true
	return errors

static func _result(errors: Array, blocked := {}) -> Dictionary:
	return {"valid": errors.is_empty(), "errors": errors, "warnings": [], "blocked": blocked}
