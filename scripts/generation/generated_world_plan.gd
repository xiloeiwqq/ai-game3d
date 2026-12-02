class_name GeneratedWorldPlan
extends RefCounted

const Navigation = preload("res://scripts/navigation/plan_navigation.gd")
const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const WorldAssets := preload("res://scripts/generation/world_assets.gd")
const VERSION := "2.0"
const SHAPES := ["box", "cylinder", "cone", "sphere", "ring", "boulder", "canopy", "building", "station", "market", "greenhouse", "observatory", "tower"]
const LANDMARKS := ["building", "station", "market", "greenhouse", "observatory", "tower"]
const MARKER_FIELDS := ["x", "z", "color"]
const HEADROOM := 2.2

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
	if not errors.is_empty():
		return _result(errors)
	var interiors := _interiors(world.forms)
	for item in world.get("asset_placements", []):
		var cell := Vector2i(int(item.x), int(item.z))
		if WorldAssets.intersects_form(cell, world.forms):
			errors.append("Импортированная модель пересекается с формой в клетке %s." % cell)
	var navigation := _navigation(bounds.x, bounds.y, world.forms, interiors, WorldAssets.obstacles(world))
	var start := _cell(world.player_start)
	var reachable := navigation.reachable(start)
	if reachable.is_empty():
		errors.append("Старт должен находиться на свободной клетке в пределах карты.")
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
				if form.get("shape") == "box" and form.get("solid") is bool and _number(form.get("h"), 0.02, 0.12) and form.get("y") == 0.0:
					form.solid = false
	var errors := _field_errors(world)
	if not errors.is_empty():
		return _result(errors)
	var width := int(world.map.width)
	var depth := int(world.map.depth)
	for form in world.forms:
		form.x = mini(int(form.x), width - 1)
		form.z = mini(int(form.z), depth - 1)
		form.w = mini(int(form.w), width - int(form.x))
		form.d = mini(int(form.d), depth - int(form.z))
		_normalize_form(form, width, depth)
	errors.append_array(_interior_errors(world.forms))
	if not errors.is_empty():
		return _result(errors)
	_ground_forms(world.forms)
	var interiors := _interiors(world.forms)
	var navigation := _navigation(width, depth, world.forms, interiors, WorldAssets.obstacles(world))
	var start := _cell(world.player_start)
	if opposite_ends and world.exit is Dictionary and not navigation.reachable(start).has(navigation.region_of(_cell(world.exit))):
		_open_corridor(world.forms, start, _cell(world.exit), Vector2i(width, depth))
		_ground_forms(world.forms)
		navigation = _navigation(width, depth, world.forms, interiors, WorldAssets.obstacles(world))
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
	if repair_optional_rooms and world.get("discoveries", []).is_empty():
		var changed := false
		for form in world.forms:
			if is_same(form, primary_interior) or not form.get("interior") is Dictionary or form.interior.has("gate_after") or form.interior.get("floors", 1) == 2:
				continue
			var optional_room := InteriorPlan.new(form)
			if not optional_room.footprint.has_point(start) and not _check_interior_access([optional_room], navigation, reachable).is_empty():
				form.interior = null
				changed = true
		if changed:
			interiors = _interiors(world.forms)
			navigation = _navigation(width, depth, world.forms, interiors, WorldAssets.obstacles(world))
			reachable = navigation.reachable(start)
	var occupied := {start: true}
	var markers := _markers(world)
	# Keep all valid positions before moving any duplicate or unreachable marker.
	var displaced: Array[Dictionary] = []
	for marker in markers:
		var cell := _cell(marker)
		var within := _marker_bounds(marker, interiors)
		if reachable.has(navigation.region_of(cell)) and not occupied.has(cell) and (not within.has_area() or within.has_point(cell)):
			occupied[cell] = true
		else:
			displaced.append(marker)
	for marker in displaced:
		var origin := _cell(marker)
		var cell := navigation.nearest(origin, reachable, occupied, _marker_bounds(marker, interiors))
		if cell.x < 0 and not marker.has("title"):
			cell = navigation.nearest(origin, reachable, occupied)
		if cell.x < 0:
			return _result(["Оставь общую проходимую область для старта, предметов и выхода."])
		marker.x = cell.x
		marker.z = cell.y
		occupied[cell] = true
	errors.append_array(_upper_marker_errors(world, navigation, reachable, true))
	errors.append_array(_gate_errors(world, interiors, true))
	return validate(world) if errors.is_empty() else _result(errors)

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

static func _navigation(width: int, depth: int, forms: Array, interiors: Array[InteriorPlan], reserved: Array[Rect2i] = []) -> Navigation:
	var obstacles: Array[Rect2i] = reserved.duplicate()
	for form in forms:
		if form.get("interior") is Dictionary and form.interior.get("floors", 1) == 2:
			obstacles.append(Stairs.opening(_footprint(form)))
		if form.solid and float(form.y) < HEADROOM and not form.get("interior") is Dictionary:
			obstacles.append(Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)))
	for interior in interiors:
		obstacles.append_array(interior.walls)
	return Navigation.new(width, depth, obstacles)

static func _interiors(forms: Array) -> Array[InteriorPlan]:
	var result: Array[InteriorPlan] = []
	for form in forms:
		if form.get("interior") is Dictionary:
			result.append(InteriorPlan.new(form))
	return result

static func _marker_bounds(marker: Dictionary, interiors: Array[InteriorPlan]) -> Rect2i:
	var origin := _cell(marker)
	var closest: InteriorPlan
	var distance := 9223372036854775807
	for interior in interiors:
		var nearest := origin.clamp(interior.footprint.position, interior.footprint.end - Vector2i.ONE)
		var gap := absi(nearest.x - origin.x) + absi(nearest.y - origin.y)
		if gap < distance and (gap == 0 or marker.has("title")):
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
		if not _interior_fits(form):
			form.merge(original, true)
			form.interior = null
	if form.get("interior") is Dictionary:
		return
	var surface: String = form.get("surface", "stone")
	if surface in ["water", "lava"] or (form.shape in LANDMARKS and float(form.h) <= 0.5):
		form.shape = "box"
		form.h = minf(float(form.h), 0.12)
		form.solid = false
	elif form.shape == "canopy":
		form.h = maxf(float(form.h), 2.55)
		form.solid = false
	elif not form.solid and float(form.h) > 0.5 and float(form.y) < HEADROOM:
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
			errors.append("Интерьеру в (%d, %d) нужно минимум 3 × 3 клетки и высота 2.65 м. Для двух комнат нужна длина 5 клеток от входа." % [form.x, form.z])
	return errors

static func _interior_fits(form: Dictionary) -> bool:
	var interior: Dictionary = form.interior
	var depth := int(form.w) if interior.entrance in ["east", "west"] else int(form.d)
	if interior.get("floors", 1) == 2:
		return mini(int(form.w), int(form.d)) >= Stairs.MINIMUM_EXTENT and float(form.h) >= Stairs.MINIMUM_HEIGHT and interior.layout == "hall"
	return int(form.w) >= 3 and int(form.d) >= 3 and float(form.h) >= 2.65 and (interior.layout == "hall" or depth >= 5)

static func _check_interior_access(interiors: Array[InteriorPlan], navigation: Navigation, reachable: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	for interior in interiors:
		if not reachable.has(navigation.region_of(interior.approach)):
			errors.append("Снаружи нет подхода ко входу (%d, %d)." % [interior.entrance.x, interior.entrance.y])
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
	if not _fields(environment, ["ground", "sky", "light", "fog", "sun"]) or not (_color(environment.ground) and _color(environment.sky) and _color(environment.light) and _number(environment.fog, 0.0, 0.04) and _number(environment.sun, 0.15, 1.8)):
		errors.append("Некорректные цвета, туман или освещение в environment.")
	if not _valid_cell(world.player_start, ["x", "z"]):
		errors.append("Укажи координаты старта целыми числами от нуля.")
	if not world.forms is Array or world.forms.is_empty() or world.forms.size() > 60:
		errors.append("Ожидается от 1 до 60 форм.")
	else:
		for index in world.forms.size():
			var form = world.forms[index]
			var form_fields := ["shape", "x", "z", "w", "d", "h", "y", "color", "solid"]
			if form is Dictionary and form.has("surface"):
				form_fields.append("surface")
			if form is Dictionary and form.has("interior"):
				form_fields.append("interior")
			if not _valid_cell(form, form_fields) or form.get("surface", "stone") not in ["stone", "wood", "metal", "water", "matte", "lava"]:
				errors.append("Некорректные поля формы %d." % (index + 1))
				continue
			if form.shape not in SHAPES or not _integer(form.w, 1) or not _integer(form.d, 1) or not _number(form.h, 0.02, 24.0) or not _number(form.y, 0.0, 24.0) or not _color(form.color) or not form.solid is bool:
				errors.append("Некорректные форма, габариты или материал в forms[%d]." % index)
			if form.get("interior") != null and not _valid_interior(form):
				errors.append("Интерьер допустим только в здании с входом, планировкой и назначением комнат.")
	var discoveries = world.get("discoveries", [])
	if not discoveries is Array or discoveries.size() > 6:
		errors.append("Допустимо до шести находок в комнатах.")
	else:
		for discovery in discoveries:
			var discovery_fields := ["x", "z", "title", "text"]
			if discovery is Dictionary:
				for field in ["room", "floor"]:
					if discovery.has(field):
						discovery_fields.append(field)
			if not _valid_cell(discovery, discovery_fields) or not _integer(discovery.get("floor", 1), 1, 2) or discovery.get("room", "any") not in InteriorPlan.DISCOVERY_ROOMS or not _short_text(discovery.title, 42) or not _short_text(discovery.text, 230):
				errors.append("Для находки нужны координаты, название и короткий текст.")
	if not world.collectibles is Array or world.collectibles.size() > 8:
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
				if not _valid_cell(marker, ["x", "z", "floor"] if marker is Dictionary and marker.has("floor") else ["x", "z"]) or not _integer(marker.get("floor", 1), 1, 2):
					errors.append("Точки сюжета должны содержать целые координаты x и z.")
			if world.collectibles != [] or world.exit != null:
				errors.append("Для сюжетного мира установи collectibles=[] и exit=null.")
	return errors

static func _short_text(value: Variant, limit: int) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= limit

static func _valid_interior(form: Dictionary) -> bool:
	var interior = form.get("interior")
	if not interior is Dictionary or form.get("shape") not in LANDMARKS or not form.get("solid") is bool or not form.solid:
		return false
	var fields := ["entrance", "layout", "furnishing"]
	for field in ["floors", "gate_after"]:
		if interior.has(field):
			fields.append(field)
	return _fields(interior, fields) and _integer(interior.get("floors", 1), 1, 2) and (not interior.has("gate_after") or _integer(interior.gate_after, 1, 10)) and interior.entrance in InteriorPlan.SIDES and interior.layout in InteriorPlan.LAYOUTS and interior.furnishing in InteriorPlan.FURNISHINGS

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

static func _gate_errors(world: Dictionary, interiors: Array[InteriorPlan], repair := false) -> Array[String]:
	var errors: Array[String] = []
	var gates: Array[Dictionary] = []
	var markers: Array = world.get("story_points", [])
	for form in world.forms:
		if not form.get("interior") is Dictionary or not form.interior.has("gate_after"):
			continue
		var step := int(form.interior.gate_after)
		if step > markers.size() or world.story.stages[step - 1].action != "use":
			errors.append("Ворота должны открываться после указанного этапа взаимодействия.")
			continue
		var plan := InteriorPlan.new(form)
		gates.append({"step": step, "door": Rect2i(plan.entrance, Vector2i.ONE)})
	if gates.is_empty():
		return errors
	var start := _cell(world.player_start)
	for index in markers.size():
		var closed := WorldAssets.obstacles(world)
		for gate in gates:
			if index < gate.step:
				closed.append(gate.door)
		var navigation := _navigation(int(world.map.width), int(world.map.depth), world.forms, interiors, closed)
		var cell := _cell(markers[index])
		if markers[index].get("floor", 1) == 2:
			for form in world.forms:
				if form.get("interior") is Dictionary and form.interior.get("floors", 1) == 2 and _footprint(form).has_point(cell):
					cell = Stairs.opening(_footprint(form)).position + Vector2i.RIGHT
					break
		var reachable := navigation.reachable(start)
		if reachable.has(navigation.region_of(cell)):
			continue
		if repair and markers[index].get("floor", 1) == 1:
			var occupied := {start: true}
			for marker in _markers(world):
				if not is_same(marker, markers[index]):
					occupied[_cell(marker)] = true
			var replacement := navigation.nearest(cell, reachable, occupied)
			if replacement.x >= 0:
				markers[index].x = replacement.x
				markers[index].z = replacement.y
				continue
		errors.append("Сюжетная точка %d недостижима, пока предыдущие ворота закрыты." % (index + 1))
	return errors

static func _upper_marker_errors(world: Dictionary, ground_navigation: Navigation, reachable: Dictionary, repair: bool) -> Array[String]:
	var errors: Array[String] = []
	var upper: Array[Dictionary] = []
	for form in world.forms:
		if not form.get("interior") is Dictionary or form.interior.get("floors", 1) != 2:
			continue
		var footprint := _footprint(form)
		var opening := Stairs.opening(footprint)
		var approach := opening.position + Vector2i.RIGHT
		if not reachable.has(ground_navigation.region_of(approach)):
			errors.append("До лестницы в (%d, %d) нужен проход на первом этаже." % [footprint.position.x, footprint.position.y])
			continue
		var navigation := Navigation.new(int(world.map.width), int(world.map.depth), [opening])
		upper.append({"navigation": navigation, "room": footprint.grow(-1)})
	var markers: Array = world.get("discoveries", []) + world.get("story_points", [])
	var occupied := {}
	for marker in markers:
		if marker.get("floor", 1) != 2:
			continue
		var origin := _cell(marker)
		var best := Vector2i(-1, -1)
		var distance := INF
		for building in upper:
			var navigation: Navigation = building.navigation
			var cell := navigation.nearest(origin, navigation.free, occupied, building.room)
			if cell.x >= 0 and origin.distance_squared_to(cell) < distance:
				best = cell
				distance = origin.distance_squared_to(cell)
		if best.x < 0 or (not repair and origin != best):
			errors.append("У точки (%d, %d) нет свободной площадки на втором этаже." % [origin.x, origin.y])
			continue
		if repair:
			marker.x = best.x
			marker.z = best.y
		occupied[best] = true
	return errors

static func _result(errors: Array, blocked := {}) -> Dictionary:
	return {"valid": errors.is_empty(), "errors": errors, "warnings": [], "blocked": blocked}
