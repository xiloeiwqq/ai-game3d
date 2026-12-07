extends RefCounted

const ModelPlacement := preload("res://scripts/generation/generated_model_placement.gd")
const Spatial := preload("res://scripts/generation/world_spatial_relations.gd")
const Animals := preload("res://scripts/generation/builtin_animals.gd")

# Keep the model's basin and boardwalk anchors, then fit them to a usable shoreline.
static func apply(forms: Array, bounds: Vector2i, requirements: Dictionary) -> void:
	if bounds.x < 4 or bounds.y < 4:
		return
	var basin_surface: String = requirements.basin_surface
	var basin := _first_surface(forms, [basin_surface, "water"])
	var water_size := Vector2i(maxi(2, bounds.x / 2), maxi(2, bounds.y / 2))
	var origin := (bounds - water_size) / 2
	if not basin.is_empty():
		water_size = Vector2i(int(basin.w), int(basin.d)).clamp(Vector2i(2, 2), bounds - Vector2i(2, 2))
		origin = Vector2i(int(basin.x), int(basin.z))
	if basin_surface == "lava":
		water_size = water_size.clamp((bounds / 3).max(Vector2i(2, 2)), (bounds / 2).max(Vector2i(2, 2)))
		origin = (bounds - water_size) / 2
	origin = origin.clamp(Vector2i.ONE, bounds - water_size - Vector2i.ONE)
	if requirements.get("coast", false):
		var distances := [origin.x, origin.y, bounds.x - origin.x - water_size.x, bounds.y - origin.y - water_size.y]
		var side := distances.find(distances.min())
		var axis := side % 2
		water_size[axis] = clampi(water_size[axis], maxi(2, bounds[axis] / 3), bounds[axis] / 2)
		water_size[1 - axis] = bounds[1 - axis]
		origin[axis] = 0 if side < 2 else bounds[axis] - water_size[axis]
		origin[1 - axis] = 0
	if basin.is_empty():
		if forms.size() >= 60:
			return
		basin = _flat_form(basin_surface, "#eb5c16" if basin_surface == "lava" else "#369ba4")
		forms.append(basin)
	_place_flat(basin, Rect2i(origin, water_size), basin_surface, 0.045)
	if basin_surface == "lava":
		basin.color = "#f26316"
	elif requirements.has("basin_color"):
		var color := Color.from_string(str(basin.get("color", "")), Color.BLACK)
		if color.g <= color.r * 1.16 or color.b <= color.r * 1.16:
			basin.color = requirements.basin_color
	if not requirements.get("shore_deck", false):
		return
	var deck := _first_surface(forms, ["wood"])
	if deck.is_empty():
		if forms.size() >= 60:
			return
		deck = _flat_form("wood", "#815b39")
		forms.append(deck)
	var requested := Vector2i(int(deck.x), int(deck.z))
	var banks: Array[Rect2i] = [
		Rect2i(origin.x, origin.y - 1, water_size.x, 1),
		Rect2i(origin.x, origin.y + water_size.y, water_size.x, 1),
		Rect2i(origin.x - 1, origin.y, 1, water_size.y),
		Rect2i(origin.x + water_size.x, origin.y, 1, water_size.y)
	]
	var bank := banks[0]
	for option in banks:
		if (option.get_center() - requested).length_squared() < (bank.get_center() - requested).length_squared():
			bank = option
	_place_flat(deck, bank, "wood", 0.075)

static func keep_beach_accessible(world: Dictionary, bounds: Vector2i) -> void:
	var water := _beach_water(world.forms)
	if water.is_empty():
		return
	var map := Rect2i(Vector2i.ZERO, bounds)
	var obstacles: Array[Rect2i] = []
	var animals: Array[Dictionary] = []
	for form in world.forms:
		if not form is Dictionary or not _has_coordinates(form):
			continue
		var footprint := Spatial.area(form)
		if form.shape == "crab" or (_needs_dry_shore(form) and _touches_water(footprint, water)):
			animals.append(form)
		elif form.get("solid", false) or form.has("model"):
			obstacles.append(footprint)
	var start = world.get("player_start")
	if start is Dictionary and start.has_all(["x", "z"]):
		var origin := Vector2i(int(start.x), int(start.z))
		var footprint := Rect2i(origin, Vector2i.ONE)
		if _touches_water(footprint, water):
			animals.push_front(start)
		elif map.has_point(origin):
			obstacles.append(footprint)
	for marker in animals:
		var origin := Vector2i(int(marker.x), int(marker.z))
		var size := Spatial.area(marker).size if marker.has("model") else Vector2i.ONE
		var shore := water[0].grow(3 + maxi(size.x, size.y) - 1).intersection(map)
		var chosen := Vector2i(-1, -1)
		var distance := INF
		for z in range(shore.position.y, shore.end.y):
			for x in range(shore.position.x, shore.end.x):
				var cell := Vector2i(x, z)
				var candidate := Rect2i(cell, size)
				if not map.encloses(candidate) or _touches_water(candidate, water) or obstacles.any(func(area): return area.intersects(candidate)):
					continue
				var candidate_distance := cell.distance_squared_to(origin)
				if candidate_distance < distance:
					distance = candidate_distance
					chosen = cell
		if chosen.x >= 0:
			if marker.has("model"):
				ModelPlacement.move_form(world, marker, chosen)
			else:
				marker.x = chosen.x
				marker.z = chosen.y
			obstacles.append(Rect2i(chosen, size))

static func has_wet_beach_models(world: Dictionary) -> bool:
	var water := _beach_water(world.forms)
	for form in world.forms:
		if not _needs_dry_shore(form):
			continue
		var footprint := Spatial.area(form)
		var step := int(form.get("model", {}).get("interaction", 0)) - 1
		if step >= 0 and step < world.get("story_points", []).size():
			var point: Dictionary = world.story_points[step]
			footprint.position = Vector2i(int(point.x), int(point.z))
		if _touches_water(footprint, water):
			return true
	return false

static func _needs_dry_shore(form: Dictionary) -> bool:
	var model: Dictionary = form.get("model", {})
	return form.get("shape") in Animals.KINDS or (model.get("kind") == "creature" and model.get("motion") not in ["swim", "fly"] and model.get("placement") != "inside" and form.get("relation", {}).get("kind") not in Spatial.INDOOR)

static func _beach_water(forms: Array) -> Array[Rect2i]:
	var seas: Array[Rect2i] = []
	for form in forms:
		if form is Dictionary and form.get("surface") == "water" and form.get("shape") != "island_sea" and _has_coordinates(form):
			seas.append(Spatial.area(form))
	return seas

static func _touches_water(area: Rect2i, water: Array[Rect2i]) -> bool:
	return water.any(func(sea): return sea.intersects(area))

static func _first_surface(forms: Array, allowed: Array) -> Dictionary:
	for form in forms:
		if form is Dictionary and form.get("interior") == null and form.get("surface") in allowed and _has_coordinates(form):
			return form
	return {}

static func _has_coordinates(form: Dictionary) -> bool:
	for key in ["x", "z", "w", "d"]:
		var number = form.get(key)
		if not (number is int or number is float) or not is_finite(float(number)) or number < 0 or number > 2147483647:
			return false
	return true

static func _flat_form(surface: String, color: String) -> Dictionary:
	return {"shape": "box", "surface": surface, "color": color, "x": 0, "z": 0, "w": 1, "d": 1, "h": 0.05, "y": 0.0, "solid": false}

static func _place_flat(form: Dictionary, rect: Rect2i, surface: String, thickness: float) -> void:
	form.merge({"shape": "box", "surface": surface, "x": rect.position.x, "z": rect.position.y, "w": rect.size.x, "d": rect.size.y, "h": thickness, "y": 0.0, "solid": false}, true)

