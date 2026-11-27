extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const Features := preload("res://scripts/generation/world_features.gd")
const Waterfront := preload("res://scripts/generation/world_waterfront.gd")
const LANDMARKS := ["building", "station", "market", "greenhouse", "observatory", "tower"]
const COUNT_WORDS := {"один": 1, "одну": 1, "одна": 1, "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6, "семь": 7, "восемь": 8}

static func read(description: String) -> Dictionary:
	var source := description.to_lower()
	var requirements := {}
	var entrance := _matched(source, "(?:вход|войти|зайти|заходить|попасть)[^.!,;]{0,30}?с\\s+(севера|юга|запада|востока)")
	if not entrance.is_empty():
		requirements.entrance = {"севера": "north", "юга": "south", "запада": "west", "востока": "east"}[entrance]
	if _has(source, "\\b(?:две|2)\\s+(?:смежные\\s+)?комнаты"):
		requirements.layout = "rooms"
	elif _has(source, "\\b(?:один|1)\\s+(?:общий\\s+)?зал"):
		requirements.layout = "hall"
	if source.contains("архив") or source.contains("книжн"):
		requirements.furnishing = "archive"
	elif source.contains("мастерск") or source.contains("верстак"):
		requirements.furnishing = "workshop"
	elif source.contains("склад") or source.contains("погрузк"):
		requirements.furnishing = "storage"

	if _has(source, "(?:без|никаких)[^.!?]{0,32}\\b(?:предметов|артефактов)|сбор предметов не нужен"):
		requirements.collectible_count = 0
	else:
		var count := _matched(source, "соб(?:ери|рать)\\s+(?:ровно\\s+)?(\\d+|один|одну|одна|два|две|три|четыре|пять|шесть|семь|восемь)(?=\\s)")
		if not count.is_empty():
			requirements.collectible_count = int(count) if count.is_valid_int() else COUNT_WORDS[count]
	if _has(source, "(?:без|никаких)[^.!?]{0,36}\\bвыхода\\b"):
		requirements.exit = false
	elif _has(source, "(?:добраться|доберись|дойти|дойди) до выхода|выход должен открываться"):
		requirements.exit = true
	if _has(source, "на улице|на открытом воздухе|снаружи здания") and _has(source, "игрок начинает|начни|старт"):
		requirements.outdoor_start = true
	if _has(source, "дальн\\p{L}* комнат\\p{L}*"):
		requirements.discovery_room = "back"
	if _has(source, "одну находку|одна находка|ровно одну записку"):
		requirements.discovery_count = 1
	if _has(source, "зданий нет|без зданий"):
		requirements.forbid_buildings = true
	if _has(source, "\\b(?:двумя|два|2)\\s+этаж\\p{L}*|втор\\p{L}* этаж\\p{L}*|two floors|second floor") and _has(source, "лестниц|stairs"):
		requirements.floors = 2
		if _has(source, "на (?:верхн|втор)\\p{L}* этаж\\p{L}*[^.!?]{0,55}(?:записк|письм)|note upstairs"):
			requirements.discovery_floor = 2
	if _has(source, "закрыт[^.!?]{0,26}ворот|locked gate|closed gate") and _has(source, "до активац|рычаг|блокиров|unlock|lever"):
		requirements.gate = true
		if _has(source, "каменн[^.!?]{0,15}замок"):
			requirements.landmark = "building"
			requirements.landmark_surface = "stone"
	if _has(source, "синих датчик"):
		requirements.item = {"kind": "sensor", "label": "Синий датчик", "color": "#288bea"}
	elif _has(source, "янтарн[^.!?]{0,12}ключ"):
		requirements.item = {"kind": "key", "label": "Янтарный ключ", "color": "#eda342"}
	if _has(source, "разных зонах|по разные стороны"):
		requirements.spread_items = true
	if _has(source, "противоположн[^.!?]{0,20}конц[^.!?]{0,20}каньон"):
		requirements.opposite_ends = true
	if _has(source, "выход за узким проходом"):
		requirements.narrow_exit = true
	var requested_geometry: Array[Dictionary] = []
	if _has(source, "деревянн[^.!?]{0,15}навес"):
		requested_geometry.append(_feature("canopy", "wood", 1, Vector2i(2, 2), 2.9, 2.4, "#9b6e46", false))
	if _has(source, "деревянн[^.!?]{0,15}грядк"):
		requested_geometry.append(_feature("box", "wood", 2, Vector2i(2, 1), 0.26, 0.18, "#805f47", false))
	if _has(source, "металлическ[^.!?]{0,36}резервуар"):
		requested_geometry.append(_feature("cylinder", "metal", 2, Vector2i(2, 2), 5.5, 3.0, "#8396a0"))
	if _has(source, "металлическ[^.!?]{0,12}детал"):
		requested_geometry.append(_feature("box", "metal", 1, Vector2i(1, 2), 1.8, 0.8, "#7d929c"))
	if _has(source, "каменн[^.!?]{0,24}станционн[^.!?]{0,8}корпус"):
		requested_geometry.append(_feature("station", "stone", 1, Vector2i(3, 2), 3.3, 2.4, "#878e91"))
	if _has(source, "дома из камня|каменные дома"):
		requested_geometry.append(_feature("building", "stone", 2, Vector2i(3, 3), 3.1, 2.5, "#af9478"))
		requirements.residential = not _has(source, "вокзал|станци|рынок")
	if _has(source, "каменн[^.!?]{0,24}сфер"):
		requested_geometry.append(_feature("sphere", "stone", 2, Vector2i.ONE, 2.8, 1.6, "#8e898c"))
	if _has(source, "кольца из металлических цилиндров|металлическ[^.!?]{0,20}кольца"):
		requested_geometry.append(_feature("ring", "metal", 2, Vector2i(2, 2), 0.12, 0.02, "#a39da9", false))
		requirements.only_sculptures = _has(source, "только[^.!?]{0,24}каменн[^.!?]{0,16}сфер")
	if _has(source, "каменн[^.!?]{0,12}(?:столб|колонн)"):
		requested_geometry.append(_feature("cylinder", "stone", 3, Vector2i.ONE, 4.2, 2.5, "#75746d"))
	if _has(source, "(?:каменн|сер)[^.!?]{0,14}(?:глыб|скал)"):
		requested_geometry.append(_feature("boulder", "stone", 2, Vector2i(2, 2), 3.1, 1.2, "#74797f"))
	if _has(source, "ч[её]рн[^.!?]{0,20}конус"):
		requirements.crater_rim = true
		requested_geometry.append(_feature("cone", "stone", 4, Vector2i(2, 2), 4.2, 1.8, "#2f3034"))
	if not requested_geometry.is_empty():
		requirements.features = requested_geometry
	if _has(source, "обсерватор"):
		requirements.landmark = "observatory"
		if _has(source, "поговор[^.!?]{0,60}\\bв обсерватор"):
			requirements.story_landmark = "обсерватор"
	elif _has(source, "маяк") and _has(source, "башн"):
		requirements.landmark = "tower"
		requirements.features = requirements.get("features", []) + [_feature("tower", "stone", 1, Vector2i(2, 2), 8.0, 4.5, "#777e85")]
	elif _has(source, "оранжере"):
		requirements.landmark = "greenhouse"
		requirements.features = requirements.get("features", []) + [_feature("greenhouse", "stone", 1, Vector2i(3, 3), 3.6, 2.5, "#698579")]
	var deck := _has(source, "деревянн\\p{L}* настил")
	if _has(source, "поверхность лавы|озеро лавы|лавов\\p{L}* озеро"):
		requirements.basin_surface = "lava"
		requirements.dry_start = _has(source, "сухом[^.!?]{0,20}(?:плато|берег|остров)")
	elif deck and _has(source, "берег|лагун|у воды"):
		requirements.basin_surface = "water"
		requirements.shore_deck = true
	elif _has(source, "бассейн воды|\\bморе\\b"):
		requirements.basin_surface = "water"
		requirements.coast = _has(source, "\\bморе\\b")
	if deck and not requirements.get("shore_deck", false):
		var features: Array = requirements.get("features", [])
		features.append(_feature("box", "wood", 1, Vector2i(5, 1), 0.075, 0.02, "#805e3e", false))
		requirements.features = features
	if _has(source, "бирюзов[^.!?]{0,14}вод"):
		requirements.basin_color = "#389eab"
	return requirements

static func adjust_schema(schema: Dictionary, requirements: Dictionary, has_story: bool) -> void:
	var interior: Dictionary = schema.properties.forms.items.properties.interior.anyOf[0].properties
	if requirements.get("floors", 1) == 2:
		interior.floors = {"enum": [1, 2]}
		schema.properties.discoveries.items.properties.floor = {"enum": [1, 2]}
		if has_story:
			schema.properties.story_points.items.properties.floor = {"enum": [1, 2]}
	if requirements.get("gate", false):
		interior.gate_after = {"type": "integer", "minimum": 1, "maximum": 10}
	if requirements.has("discovery_count"):
		schema.properties.discoveries.minItems = requirements.discovery_count
		schema.properties.discoveries.maxItems = requirements.discovery_count
	if not has_story and requirements.has("collectible_count"):
		var count := int(requirements.collectible_count)
		if count <= int(schema.properties.collectibles.maxItems):
			schema.properties.collectibles.minItems = count
			schema.properties.collectibles.maxItems = count
	if not has_story and requirements.has("exit"):
		if requirements.exit:
			schema.properties.exit = schema.properties.exit.anyOf[0]
		else:
			schema.properties.exit = {"type": "null"}
	var shapes: Array = schema.properties.forms.items.properties.shape.enum
	if requirements.get("forbid_buildings", false):
		shapes = shapes.filter(func(shape): return shape not in LANDMARKS)
	for feature in requirements.get("features", []):
		if feature.shape not in shapes:
			shapes.append(feature.shape)
	if requirements.get("only_sculptures", false):
		shapes = shapes.filter(func(shape): return shape in ["sphere", "cylinder", "box", "ring"])
		schema.properties.forms.items.properties.interior = {"type": "null"}
	if requirements.get("crater_rim", false):
		shapes = shapes.filter(func(shape): return shape in ["cone", "box", "boulder"])
		schema.properties.forms.items.properties.interior = {"type": "null"}
	schema.properties.forms.items.properties.shape.enum = shapes

static func apply(world: Dictionary, requirements: Dictionary, interior_required: bool) -> Dictionary:
	if not world.get("forms") is Array or not world.get("map") is Dictionary:
		return {}
	var map: Dictionary = world.map
	var width = map.get("width")
	var depth = map.get("depth")
	if not _integer(width) or not _integer(depth) or int(width) < 1 or int(depth) < 1:
		return {}
	var bounds := Vector2i(int(width), int(depth))
	if requirements.has("basin_surface"):
		Waterfront.apply(world.forms, bounds, requirements)
	var candidate: Dictionary = {}
	var best_score := -1
	for form in world.forms:
		if form is Dictionary and form.get("shape") in LANDMARKS and _form_measurements(form):
			var score := 2 if form.get("interior") is Dictionary else 0
			if form.shape == requirements.get("landmark"):
				score += 8
			if requirements.has("landmark_surface") and form.get("surface") == requirements.landmark_surface:
				score += 4
			if score > best_score:
				candidate = form
				best_score = score
	if requirements.has("landmark") and not candidate.is_empty() and (interior_required or not world.forms.any(func(form): return form is Dictionary and form.get("shape") == requirements.landmark)):
		candidate.shape = requirements.landmark
	if interior_required and not candidate.is_empty():
		if requirements.has("landmark_surface") and candidate.get("surface", "stone") != requirements.landmark_surface:
			candidate.surface = requirements.landmark_surface
			candidate.color = "#777982"
		var prior = candidate.get("interior")
		var interior := {"entrance": "south", "layout": "hall", "furnishing": "hall"}
		if prior is Dictionary:
			interior.merge(prior, true)
		for key in ["entrance", "layout", "furnishing", "floors"]:
			if requirements.has(key):
				interior[key] = requirements[key]
		if requirements.get("floors", 1) == 2 and not requirements.has("layout"):
			interior.layout = "hall"
		candidate.interior = interior
		candidate.solid = true
		_fit_interior(candidate, bounds)
		Features.reserve_access(world, bounds, candidate)
		if requirements.get("gate", false):
			_bind_gate(world, candidate)
		if requirements.has("story_landmark"):
			_bind_story_landmark(world, candidate, requirements.story_landmark)
	if world.get("discoveries") is Array:
		for note in world.discoveries:
			if not note is Dictionary:
				continue
			if requirements.has("discovery_room"):
				note.room = requirements.discovery_room
			if requirements.has("discovery_floor"):
				note.floor = requirements.discovery_floor
	if requirements.get("outdoor_start", false):
		var start = world.get("player_start")
		if start is Dictionary and not candidate.is_empty() and candidate.get("interior") is Dictionary:
			var Plan := preload("res://scripts/generation/interior_plan.gd")
			if candidate.w >= 3 and candidate.d >= 3 and candidate.interior.entrance in Plan.SIDES:
				var plan := Plan.new(candidate)
				var requested_start := Vector2i(int(start.get("x", 0)), int(start.get("z", 0)))
				if plan.footprint.has_point(requested_start):
					world.player_start = {"x": plan.approach.x, "z": plan.approach.y}

	if requirements.has("item") and world.get("collectibles") is Array:
		for item in world.collectibles:
			if item is Dictionary:
				item.merge(requirements.item, true)
	Features.apply(world, bounds, requirements)
	return candidate if interior_required else {}

static func errors(world: Dictionary, requirements: Dictionary) -> Array[String]:
	var result := Features.errors(world, requirements)
	if requirements.has("landmark") and not world.forms.any(func(form): return form.shape == requirements.landmark):
		result.append("Добавь запрошенный ориентир (%s)." % requirements.landmark)
	if not world.has("story"):
		if requirements.has("collectible_count") and world.collectibles.size() != requirements.collectible_count:
			result.append("Требуется ровно %d собираемых предметов." % requirements.collectible_count)
		if requirements.has("exit") and (world.exit != null) != requirements.exit:
			result.append("Добавь запрошенный выход." if requirements.exit else "Установи exit=null согласно описанию.")
	if requirements.get("forbid_buildings", false) and world.forms.any(func(form): return form.shape in LANDMARKS):
		result.append("Описание исключает здания.")

	if requirements.has("entrance") or requirements.has("floors"):
		var matching := false
		for form in world.forms:
			var interior = form.get("interior")
			if interior is Dictionary and interior.entrance == requirements.get("entrance", interior.entrance) and interior.get("floors", 1) == requirements.get("floors", interior.get("floors", 1)) and interior.layout == requirements.get("layout", interior.layout) and interior.furnishing == requirements.get("furnishing", interior.furnishing):
				matching = true
				break
		if not matching:
			result.append("Нужен интерьер с запрошенными входом, планировкой и количеством этажей.")
	if requirements.has("story_landmark"):
		var target := _story_landmark_point(world, requirements.story_landmark)
		var colocated := false
		for form in world.forms:
			if form.shape == requirements.landmark and form.get("interior") is Dictionary and not target.is_empty():
				colocated = colocated or InteriorPlan.new(form).footprint.grow(-1).has_point(_cell(target))
		if not colocated:
			result.append("Помести персонажа внутрь места, указанного в сюжетной цели.")
	if requirements.get("gate", false):
		var step := _gate_step(world)
		var markers: Array = world.get("story_points", [])
		var matching := false
		var target := _gate_target_index(world, step)
		if step > 0 and target < markers.size():
			for form in world.forms:
				if form.get("interior") is Dictionary and form.interior.get("gate_after", 0) == step:
					var plan := InteriorPlan.new(form)
					if plan.footprint.grow(-1).has_point(_cell(markers[target])):
						matching = true
		if not matching:
			result.append("Нужен отдельный рычаг, закрытые ворота и следующая сюжетная точка за воротами.")
	if requirements.has("discovery_floor") and not world.get("discoveries", []).any(func(note): return note.get("floor", 1) == requirements.discovery_floor):
		result.append("Размести запрошенную находку на верхнем этаже.")
	if requirements.has("discovery_count") and world.get("discoveries", []).size() != requirements.discovery_count:
		result.append("Оставь запрошенное количество находок (%d)." % requirements.discovery_count)
	if requirements.get("outdoor_start", false):
		var start := Vector2i(int(world.player_start.x), int(world.player_start.z))
		for form in world.forms:
			if form.shape in LANDMARKS and Rect2i(int(form.x), int(form.z), int(form.w), int(form.d)).has_point(start):
				result.append("Размести старт на улице, вне зданий.")
				break
	return result

static func _feature(shape: String, surface: String, count: int, size: Vector2i, height: float, minimum_height: float, color: String, solid := true) -> Dictionary:
	return {"shape": shape, "surface": surface, "count": count, "size": size, "height": height, "minimum_height": minimum_height, "color": color, "solid": solid}

static func _story_landmark_point(world: Dictionary, keyword: String) -> Dictionary:
	var stages: Array = world.get("story", {}).get("stages", [])
	var points = world.get("story_points", [])
	if not points is Array or points.size() != stages.size():
		return {}
	for index in range(stages.size() - 1, -1, -1):
		var stage: Dictionary = stages[index]
		if stage.action == "talk" and keyword in str(stage.location).to_lower() and points[index] is Dictionary:
			return points[index]
	return {}

static func _bind_story_landmark(world: Dictionary, form: Dictionary, keyword: String) -> void:
	var point := _story_landmark_point(world, keyword)
	if point.is_empty() or form.interior.entrance not in InteriorPlan.SIDES or mini(form.w, form.d) < 3:
		return
	var plan := InteriorPlan.new(form)
	if not plan.footprint.grow(-1).has_point(_cell(point)):
		var cell := plan.rooms[-1].get_center()
		point.x = cell.x
		point.z = cell.y

static func _gate_step(world: Dictionary) -> int:
	var stages: Array = world.get("story", {}).get("stages", [])
	var fallback := 0
	for index in stages.size():
		var stage: Dictionary = stages[index]
		if stage.action != "use":
			continue
		var target := str(stage.target).to_lower()
		if _has(target, "рычаг|lever"):
			return index + 1
		if fallback == 0 and _has(target, "ворот|gate"):
			fallback = index + 1
	return fallback

static func collapse_gate_actions(story: Dictionary) -> void:
	var step := _gate_step({"story": story})
	if step < 1 or not _has(str(story.stages[step - 1].target).to_lower(), "рычаг|lever"):
		return
	var stages: Array = story.stages.slice(0, step)
	for index in range(step, story.stages.size()):
		var stage: Dictionary = story.stages[index]
		var description := "%s %s" % [stage.target, stage.objective]
		var source := description.to_lower()
		if stage.action == "use" and _has(source, "ворот|блокир|gate|blockade") and not _has(source, "втор|другие ворота|second gate|another gate"):
			continue
		stages.append(stage)
	story.stages = stages

static func _bind_gate(world: Dictionary, building: Dictionary) -> void:
	var step := _gate_step(world)
	var markers = world.get("story_points")
	var target := _gate_target_index(world, step)
	if step < 1 or not markers is Array or markers.size() <= target or not markers.all(func(marker): return marker is Dictionary and _integer(marker.get("x")) and _integer(marker.get("z"))):
		return
	if building.interior.entrance not in InteriorPlan.SIDES or mini(building.w, building.d) < 3:
		return
	var plan := InteriorPlan.new(building)
	var inside := plan.footprint.grow(-1)
	building.interior.gate_after = step
	var start = world.get("player_start")
	if start is Dictionary and plan.footprint.has_point(_cell(start)):
		world.player_start = {"x": plan.approach.x, "z": plan.approach.y}
	for index in step:
		if plan.footprint.has_point(_cell(markers[index])):
			markers[index].x = plan.approach.x
			markers[index].z = plan.approach.y
	if not inside.has_point(_cell(markers[target])):
		var position := plan.rooms[-1].get_center()
		markers[target].x = position.x
		markers[target].z = position.y

static func _gate_target_index(world: Dictionary, step: int) -> int:
	var stages: Array = world.get("story", {}).get("stages", [])
	for index in range(maxi(0, step), stages.size()):
		if stages[index].action == "talk":
			return index
	return step

static func _cell(point: Dictionary) -> Vector2i:
	return Vector2i(int(point.get("x", 0)), int(point.get("z", 0)))

static func _fit_interior(form: Dictionary, bounds: Vector2i) -> void:
	var side: String = form.interior.entrance
	var two_rooms: bool = form.interior.layout == "rooms"
	var along_x: bool = side in ["west", "east"]
	var minimum := Vector2i(5, 3) if two_rooms and along_x else (Vector2i(3, 5) if two_rooms else Vector2i(3, 3))
	var two_floors: bool = form.interior.get("floors", 1) == 2
	if two_floors:
		minimum = Vector2i.ONE * Stairs.MINIMUM_EXTENT
	var margin := Vector2i(1, 0) if along_x else Vector2i(0, 1)
	var limit := bounds - margin
	if limit.x < minimum.x or limit.y < minimum.y:
		return
	var available := (bounds - Vector2i.ONE * 2).max(minimum).min(limit)
	var size := Vector2i(int(form.w), int(form.d)).clamp(minimum, available)
	var low := Vector2i(1 if side == "west" else 0, 1 if side == "north" else 0)
	var high := bounds - size - Vector2i(1 if side == "east" else 0, 1 if side == "south" else 0)
	var position := Vector2i(int(form.x), int(form.z)).clamp(low, high)
	form.x = position.x
	form.z = position.y
	form.w = size.x
	form.d = size.y
	form.h = maxf(float(form.h), Stairs.MINIMUM_HEIGHT if two_floors else 2.65)

static func _form_measurements(form: Dictionary) -> bool:
	for key in ["x", "z", "w", "d"]:
		if not _integer(form.get(key)):
			return false
	var height = form.get("h")
	return (height is int or height is float) and is_finite(float(height))

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floorf(float(value)) and value >= 0 and value <= 2147483647

static func _has(source: String, expression: String) -> bool:
	return not _matched(source, expression, 0).is_empty()

static func _matched(source: String, expression: String, index := 1) -> String:
	var regex := RegEx.new()
	if regex.compile("(*UCP)" + expression) != OK:
		return ""
	var result := regex.search(source)
	return result.get_string(index) if result else ""

