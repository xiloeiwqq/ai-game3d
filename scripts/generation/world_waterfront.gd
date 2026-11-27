extends RefCounted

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

