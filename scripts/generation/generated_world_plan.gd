class_name GeneratedWorldPlan
extends RefCounted

const Navigation = preload("res://scripts/navigation/plan_navigation.gd")
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const VERSION := "2.0"
const SHAPES := ["box", "cylinder", "cone", "sphere", "building", "station", "market", "greenhouse", "observatory"]
const LANDMARKS := ["building", "station", "market", "greenhouse", "observatory"]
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
	var navigation := _navigation(bounds.x, bounds.y, world.forms)
	var start := _cell(world.player_start)
	var reachable := navigation.reachable(start)
	if reachable.is_empty():
		errors.append("Старт должен находиться на свободной клетке в пределах карты.")
	var occupied := {start: true}
	for marker in _markers(world):
		var cell := _cell(marker)
		if not reachable.has(navigation.region_of(cell)) or occupied.has(cell):
			errors.append("Точка (%d, %d) недоступна или уже занята." % [cell.x, cell.y])
		occupied[cell] = true
	return _result(errors)

static func prepare(world: Dictionary) -> Dictionary:
	var environment = world.get("environment")
	if environment is Dictionary:
		_clamp_number(environment, "fog", 0.0, 0.04)
		_clamp_number(environment, "sun", 0.15, 1.8)
	var forms = world.get("forms")
	if forms is Array:
		for form in forms:
			if form is Dictionary:
				_clamp_number(form, "y", 0.0, 24.0)
				_clamp_number(form, "h", 0.02, 24.0)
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
	_ground_forms(world.forms)
	var navigation := _navigation(width, depth, world.forms)
	var start := _cell(world.player_start)
	if not navigation.free.has(navigation.region_of(start)):
		start = navigation.nearest(start, navigation.free, {})
		if start.x < 0:
			return _result(["Карта целиком перекрыта формами. Оставь свободное пространство для игрока."])
		world.player_start = {"x": start.x, "z": start.y}
	var reachable := navigation.reachable(start)
	var occupied := {start: true}
	var markers := _markers(world)
	# Keep all valid positions before moving any duplicate or unreachable marker.
	var displaced: Array[Dictionary] = []
	for marker in markers:
		var cell := _cell(marker)
		if reachable.has(navigation.region_of(cell)) and not occupied.has(cell):
			occupied[cell] = true
		else:
			displaced.append(marker)
	for marker in displaced:
		var cell := navigation.nearest(_cell(marker), reachable, occupied)
		if cell.x < 0:
			return _result(["Оставь общую проходимую область для старта, предметов и выхода."])
		marker.x = cell.x
		marker.z = cell.y
		occupied[cell] = true
	return validate(world)

static func _navigation(width: int, depth: int, forms: Array) -> Navigation:
	var obstacles: Array[Rect2i] = []
	for form in forms:
		if form.solid and float(form.y) < HEADROOM:
			obstacles.append(Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)))
	return Navigation.new(width, depth, obstacles)

static func _field_errors(world: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	var fields := ["schema_version", "world_name", "map", "environment", "player_start", "forms", "collectibles", "exit"]
	if world.has("story") or world.has("story_points"):
		fields.append_array(["story", "story_points"])
	if not _fields(world, fields) or world.schema_version != VERSION:
		return ["Ожидается полный план мира версии 2.0."]
	if not world.world_name is String or world.world_name.strip_edges().is_empty() or world.world_name.length() > 64:
		errors.append("Имя мира должно содержать от 1 до 64 символов.")
	var map = world.map
	if not _fields(map, ["width", "depth", "cell_size"]) or not (_integer(map.width, 1) and _integer(map.depth, 1) and _number(map.cell_size, 2.0, 4.0)):
		errors.append("Допустимые размеры карты от одной клетки по каждой оси, размер клетки 2–4 метра.")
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
			if not _valid_cell(form, form_fields) or form.get("surface", "stone") not in ["stone", "wood", "metal", "water", "matte"]:
				errors.append("Некорректные поля формы %d." % (index + 1))
				continue
			if form.shape not in SHAPES or not _integer(form.w, 1) or not _integer(form.d, 1) or not _number(form.h, 0.02, 24.0) or not _number(form.y, 0.0, 24.0) or not _color(form.color) or not form.solid is bool:
				errors.append("Некорректные форма, габариты или материал в forms[%d]." % index)
	if not world.collectibles is Array or world.collectibles.size() > 8:
		errors.append("Допустимо до восьми предметов.")
	else:
		for index in world.collectibles.size():
			if not _valid_marker(world.collectibles[index]):
				errors.append("Некорректный предмет %d." % (index + 1))
	if world.exit != null and not _valid_marker(world.exit):
		errors.append("Укажи координаты и цвет выхода или null.")
	if world.has("story"):
		if not StoryPlan.is_valid(world.story) or world.story.stages.is_empty() or not world.story_points is Array or world.story_points.size() != world.story.stages.size():
			errors.append("Укажи отдельную точку для каждого этапа сюжета.")
		else:
			for marker in world.story_points:
				if not _valid_cell(marker, ["x", "z"]):
					errors.append("Точки сюжета должны содержать целые координаты x и z.")
			if world.collectibles != [] or world.exit != null:
				errors.append("Для сюжетного мира установи collectibles=[] и exit=null.")
	return errors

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

static func _valid_marker(value: Variant) -> bool:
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
	if world.exit is Dictionary:
		markers.push_front(world.exit)
	return markers

static func _result(errors: Array, blocked := {}) -> Dictionary:
	return {"valid": errors.is_empty(), "errors": errors, "warnings": [], "blocked": blocked}
