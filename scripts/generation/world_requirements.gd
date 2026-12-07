extends RefCounted

const InteriorPlan := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const Features := preload("res://scripts/generation/world_features.gd")
const Waterfront := preload("res://scripts/generation/world_waterfront.gd")
const ModelPlacement := preload("res://scripts/generation/generated_model_placement.gd")
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const Spatial := preload("res://scripts/generation/world_spatial_relations.gd")
const LANDMARKS := GeneratedWorldPlan.LANDMARKS
const COUNT_WORDS := {"один": 1, "одну": 1, "одна": 1, "два": 2, "две": 2, "три": 3, "четыре": 4, "пять": 5, "шесть": 6, "семь": 7, "восемь": 8}
const BUILDING_WORDS := "\\b(?:дом(?:ик)?(?:а|ов|ом|ами|е|у|ы)?|здани\\p{L}*|архив\\p{L}*|пирамид\\p{L}*|храм\\p{L}*|зам(?:ок|к\\p{L}*)|бункер\\p{L}*|обсерватор\\p{L}*|вокзал\\p{L}*|депо|мастерск\\p{L}*|склад\\p{L}*|оранжере\\p{L}*|станци\\p{L}*|маяк\\p{L}*|башн\\p{L}*|вышк\\p{L}*|двор[це]\\p{L}*|buildings?|houses?|cabins?|castles?|pyramids?|temples?|observator(?:y|ies)|stations?|lighthouses?|towers?)\\b"

static func read(description: String) -> Dictionary:
	var source := description.to_lower()
	var requirements := {}
	if _has(source, "зданий нет|(?:без|никаких|нет)\\s+(?:\\p{L}+(?:ых|их)\\s+){0,2}(?:зданий|домов|построек)|(?:no|without)\\s+(?:buildings|houses|structures)"):
		requirements.forbid_buildings = true
	_read_interior(source, requirements)

	if _has(source, "(?:без|никаких)[^.!?]{0,32}\\b(?:предметов|артефактов)|сбор предметов не нужен"):
		requirements.collectible_count = 0
	else:
		var count := _matched(source, "соб(?:ери|рать)\\s+(?:ровно\\s+)?(\\d+|один|одну|одна|два|две|три|четыре|пять|шесть|семь|восемь)(?=\\s)")
		if not count.is_empty():
			requirements.collectible_count = int(count) if count.is_valid_int() else COUNT_WORDS[count]
	if _has(source, "(?:без|никаких)[^.!?]{0,36}\\bвыхода\\b"):
		requirements.exit = false
	elif _has(source, "(?:добраться|доберись|дойти|дойди) до выхода|выход должен открываться|путь к выходу|(?:найди|отыщи|ищи) выход|выбраться|\\bexit\\b"):
		requirements.exit = true
	var free_exploration := _has(source, "свободн\\p{L}*\\s+(?:прогулк|исследован)|free exploration|free roam")
	var explicit_story := _has(source, "сюжет|\\bистори(?:я|ю|и|ей)\\b|поговор|диалог|\\b(?:включи|активируй|открой)\\b|\\bstory\\b|dialogue|talk to")
	var standalone_goal: bool = requirements.get("collectible_count", 0) > 0 or requirements.get("exit", false)
	if _has(source, "без сюжет(?:а|ных заданий)|без квестов|\\bno (?:story|quests)\\b|\\bwithout quests\\b") or ((free_exploration or standalone_goal) and not explicit_story):
		requirements.story = false
	elif explicit_story:
		requirements.story = true
	if free_exploration and requirements.get("story", true) == false:
		if not requirements.has("collectible_count"):
			requirements.collectible_count = 0
		if not requirements.has("exit"):
			requirements.exit = false
	var environment := _read_environment(source)
	if not environment.is_empty():
		requirements.environment = environment
	if _positive_structure(source, "светящ\\p{L}*\\s+гриб\\p{L}*|glowing mushrooms?"):
		requirements.glowing_mushrooms = true
	if _has(source, "(?:игрок начинает|начни|старт(?:уй)?)\\s*(?:—\\s*)?(?:на улице|на открытом воздухе|снаружи здания)"):
		requirements.outdoor_start = true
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
		var detail := _feature("box", "metal", 1, Vector2i(1, 2), 1.8, 0.8, "#7d929c")
		detail.outdoors = _has(source, "(?:снаружи|на улице)[^.!?]{0,40}металлическ[^.!?]{0,12}детал|металлическ[^.!?]{0,12}детал[^.!?]{0,24}снаружи")
		requested_geometry.append(detail)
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
	elif requirements.get("tower_interior", false) or _positive_structure(source, "маяк\\p{L}*|башн\\p{L}*|вышк\\p{L}*|lighthouses?|towers?"):
		requirements.landmark = "tower"
	elif _has(source, "оранжере"):
		requirements.landmark = "greenhouse"
		requirements.features = requirements.get("features", []) + [_feature("greenhouse", "stone", 1, Vector2i(3, 3), 3.6, 2.5, "#698579")]
	elif _has(source, "\\bдепо\\b") and requirements.has("entrance"):
		requirements.landmark = "station"
	elif _positive_structure(source, "пирамид\\p{L}*|pyramids?"):
		requirements.landmark = "pyramid"
	elif _positive_structure(source, "замок|замк\\p{L}*|крепост\\p{L}*|castles?|fortress(?:es)?"):
		requirements.landmark = "castle"
	if _has(source, "каменн\\p{L}* (?:архив|обсерватор|пирамид)"):
		requirements.landmark_surface = "stone"
	elif _has(source, "деревянн\\p{L}* (?:мастерск|дом)"):
		requirements.landmark_surface = "wood"
	var deck := _has(source, "деревянн\\p{L}* настил")
	if _has(source, "поверхность лавы|озеро лавы|лавов\\p{L}* озеро"):
		requirements.basin_surface = "lava"
		requirements.dry_start = _has(source, "сухом[^.!?]{0,20}(?:плато|берег|остров)")
	elif deck and _has(source, "берег|лагун|у воды"):
		requirements.basin_surface = "water"
		requirements.shore_deck = true
	elif _has(source, "бассейн воды|\\b(?:море|моря|морем|морю)\\b"):
		requirements.basin_surface = "water"
		requirements.coast = _has(source, "\\b(?:море|моря|морем|морю)\\b")
	if _positive_structure(source, "пляж\\p{L}*|beach(?:es)?"):
		requirements.beach = true
		requirements.environment = requirements.get("environment", {})
		if not requirements.environment.has("ground_material"):
			requirements.environment.ground_material = "sand"
		if not requirements.has("basin_surface"):
			requirements.basin_surface = "water"
			requirements.coast = true
	if _has(source, "\\b(?:на\\s+(?:сухом\\s+)?берегу|по\\s+берегу|on\\s+(?:the\\s+)?shore|along\\s+(?:the\\s+)?shore)\\b"):
		requirements.dry_shore = true
	if _has(source, "остров\\p{L}*\\s+(?:(?:посреди|среди|среди вод|в центре|в)\\s+)(?:мор|океан)|island\\s+(?:in|surrounded by)\\s+(?:the |an? )?(?:sea|ocean)"):
		requirements.island = true
		requirements.coast = true
	if deck and not requirements.get("shore_deck", false):
		var features: Array = requirements.get("features", [])
		var boardwalk := _feature("box", "wood", 1, Vector2i(5, 1), 0.075, 0.02, "#805e3e", false)
		boardwalk.maximum_height = 0.15
		boardwalk.minimum_span = 4
		boardwalk.outdoors = _has(source, "на улице|снаружи")
		features.append(boardwalk)
		requirements.features = features
	if _has(source, "бирюзов[^.!?]{0,14}вод"):
		requirements.basin_color = "#389eab"
	if requirements.get("forbid_buildings", false):
		requirements.erase("landmark")
		requirements.erase("landmark_surface")
		if requirements.has("features"):
			requirements.features = requirements.features.filter(func(feature): return feature.shape not in LANDMARKS)
	elif requirements.get("landmark") == "pyramid" and requirements.has("entrance"):
		requirements.outdoor_start = true
	return requirements

static func _positive_structure(source: String, kind: String) -> bool:
	var noun := RegEx.create_from_string("(*UCP)\\b(?:" + kind + ")\\b")
	var negative := RegEx.create_from_string("(*UCP)\\b(?:без|нет|никаких|no|without)\\s+(?:[\\p{L}-]+\\s+){0,2}$")
	for found in noun.search_all(source):
		var before := source.left(found.get_start())
		var after := source.substr(found.get_end()).strip_edges()
		if negative.search(before) == null and not after.begins_with("нет"):
			return true
	return false

static func _requested_floors(source: String) -> int:
	var counts := ["один|одним|одно|one", "два|двумя|двух|two", "три|тремя|тр[её]х|three", "четыре|четырьмя|четыр[её]х|four", "пять|пятью|пяти|five", "шесть|шестью|шести|six", "семь|семью|семи|seven", "восемь|восемью|восьми|eight"]
	var requested := 0
	for index in counts.size():
		var count := index + 1
		var amount: String = "(?:" + str(count) + "|" + counts[index] + ")"
		if _has(source, "\\b" + amount + "[\\s-]*(?:этаж\\p{L}*|floors?|storeys?|stories)\\b"):
			requested = count
	for passage in RegEx.create_from_string("[^,.!?;\\n]+").search_all(source):
		requested = maxi(requested, InteriorPlan.mentioned_floor(passage.get_string(), requested))
	return requested

static func _read_interior(source: String, rules: Dictionary) -> void:
	if rules.get("forbid_buildings", false) or _has(source, "(?:без|никаких)\\s+(?:интерьер\\p{L}*|входа)|(?:входить|заходить|войти)[^.!,;]{0,22}(?:нельзя|не нужно|не надо)|(?:нельзя|не нужно|не надо)\\s+(?:входить|заходить|войти)|только снаружи|(?:no|without)\\s+(?:interiors?|indoor areas)|exterior only|\\bна фоне\\b|in the background"):
		rules.exterior_only = true
		return
	var mentions_building := _has(source, BUILDING_WORDS)
	var room := _has(source, "\\b(?:интерьер\\p{L}*|комнат(?:а|у|е|ой|ы|ами|ах)?|подземн\\p{L}* зал\\p{L}*|interiors?|indoors|enterable|rooms?)\\b")
	var building_description := "(?:(?:[\\p{L}-]+(?:ный|ная|ное|ном|ную|ной|ого|ую)|old|wooden|stone|abandoned|the)\\s+){0,2}" + BUILDING_WORDS
	var enters_building := _has(source, "\\b(?:войти|войди|входит|входят|зайти|зайди|заходит|заходить|попасть|enter)\\s+(?:внутрь|(?:в|into)\\s+" + building_description + "|" + building_description + ")")
	var enters_named_building := _has(source, BUILDING_WORDS + "[^.!?;]{0,32}?(?:можно|нужно)\\s+(?:зайти|войти)|" + BUILDING_WORDS + "\\s+с входом")
	var stays_inside := mentions_building and _has(source, "\\bвнутри\\s+(?:оставь|поставь|размести|спрячь|лежит|находится|будет)|\\b(?:внутри|inside)\\s+" + building_description + "|\\b(?:сюжет|действие)\\s+в\\s+" + building_description)
	var only_exterior := _has(source, "\\b(?:без|никаких)\\s+(?:[^.!,;]{0,24}?\\b)?(?:комнат\\b|внутренних помещений)|(?:интерьер|комнаты)\\s+не\\s+(?:нуж\\p{L}*|делай)|(?:no|without)\\s+rooms|not enterable")
	var tower := _positive_structure(source, "маяк\\p{L}*|башн\\p{L}*|вышк\\p{L}*|lighthouses?|towers?")
	var spiral := mentions_building and _has(source, "(?:винтов|кругов|спиральн)\\p{L}*\\s+лестниц|(?:spiral|helical) stair")
	var straight := mentions_building and _has(source, "\\bпрям\\p{L}*\\s+лестниц|straight stair")
	var floors := _requested_floors(source) if mentions_building else 0
	if tower and floors == 0:
		floors = 3
		if not straight:
			rules.open_shaft = true
	elif spiral and floors == 0:
		floors = 2
	var gate_building := _has(source, "\\b(?:замок|замк\\p{L}*|крепост\\p{L}*|castle\\p{L}*|fortress\\p{L}*)\\b|ворот\\p{L}*\\s+" + BUILDING_WORDS)
	var gate := (gate_building or _has(source, "(?:ворот|двер)\\p{L}*\\s+" + BUILDING_WORDS)) and _has(source, "закрыт[^.!?]{0,26}(?:ворот|двер)|locked gate|closed gate") and _has(source, "до активац|рычаг|блокиров|unlock|lever")
	var encounter_inside := _has(source, "поговор[^.!?]{0,60}\\bв обсерватор")
	if only_exterior:
		rules.exterior_only = true
		return
	if not (room or enters_building or enters_named_building or stays_inside or floors > 0 or gate or encounter_inside):
		return
	rules.interior = true
	var entrance := _matched(source, "\\b(?:вход|войти|войди|входит|зайти|зайди|заходить|заходит)\\b[^.!,;]{0,28}?\\bс\\s+(севера|юга|запада|востока)")
	if not entrance.is_empty():
		rules.entrance = {"севера": "north", "юга": "south", "запада": "west", "востока": "east"}[entrance]
	else:
		var side := _matched(source, "\\b(северн|южн|западн|восточн)\\p{L}*\\s+(?:двер|вход)")
		if not side.is_empty():
			rules.entrance = {"северн": "north", "южн": "south", "западн": "west", "восточн": "east"}[side]
	if _has(source, "\\b(?:две|2)\\s+(?:смежные\\s+)?комнаты"):
		rules.layout = "rooms"
	elif _has(source, "\\b(?:один|1)\\s+(?:общий\\s+)?зал"):
		rules.layout = "hall"
	elif _has(source, "\\bдальн\\p{L}* комнат\\p{L}*"):
		rules.layout = "rooms"
		rules.layout_minimum = true
	var floor_furnishings := {}
	for passage in RegEx.create_from_string("[^,.!?;\\n]+").search_all(source):
		var part := passage.get_string()
		var floor := InteriorPlan.mentioned_floor(part, maxi(floors, 2))
		var furnishing := _requested_furnishing(part)
		if floor > 0 and not furnishing.is_empty():
			floor_furnishings[floor] = furnishing
	if not floor_furnishings.is_empty():
		rules.floor_furnishings = floor_furnishings
	else:
		var furnishing := _requested_furnishing(source)
		if not furnishing.is_empty():
			rules.furnishing = furnishing
	if floors > 0:
		rules.floors = floors
	if floors > 1 and (spiral or tower or straight):
		rules.stairs = "straight" if straight and not spiral else "spiral"
	if tower:
		rules.tower_interior = true
	if gate:
		rules.gate = true
		if _has(source, "каменн[^.!?]{0,15}замок"):
			rules.landmark = "castle"
			rules.landmark_surface = "stone"
	if encounter_inside:
		rules.story_landmark = "обсерватор"
	var discovery := _has(source, "находк|дневник|журнал|записк|улику|сундук|надпис|hidden note|find a note")
	var outdoor_discovery := _has(source, "(?:записк|находк|дневник)[^.!,;]{0,36}(?:на улице|снаружи)|(?:на улице|снаружи)[^.!,;]{0,36}(?:записк|находк|дневник)")
	if discovery and not outdoor_discovery and not _has(source, "без находок|без записок|no notes"):
		rules.interior_discovery = true
		if _has(source, "\\bнадпис\\p{L}*|inscription"):
			rules.discovery_display = "inscription"
		if _has(source, "дальн\\p{L}* комнат\\p{L}*"):
			rules.discovery_room = "back"
		if _has(source, "одну находку|одна находка|ровно одну записку") or (_has(source, "\\bзаписк[ау]\\b") and not _has(source, "\\bзапис(?:ки|ок|ками)\\b")):
			rules.discovery_count = 1
		for passage in RegEx.create_from_string("[^.!?;]+").search_all(source):
			var part := passage.get_string()
			if not _has(part, "дневник|журнал|записк|письм|находк|надпис|\\bnote\\b"):
				continue
			var floor := InteriorPlan.mentioned_floor(part, maxi(floors, 2))
			if floor > 0:
				rules.discovery_floor = floor
				break

static func _requested_furnishing(source: String) -> String:
	var patterns := {
		"archive": "архив|книжн|library|archive",
		"workshop": "мастерск|верстак|workshop",
		"storage": "склад|погрузк|storage room",
		"kitchen": "кухн|kitchen",
		"bedroom": "спальн|bedroom",
		"living": "гостин(?:ая|ой|ую)|living room"
	}
	for furnishing in patterns:
		if _has(source, patterns[furnishing]):
			return furnishing
	return ""

static func adjust_schema(schema: Dictionary, requirements: Dictionary, has_story: bool) -> void:
	var interior: Dictionary = schema.properties.forms.items.properties.interior.anyOf[0].properties
	# Display is assigned from the prompt independently of the model's wording.
	schema.properties.discoveries.items.properties.erase("display")
	var floor_field := {"type": "integer", "minimum": 1, "maximum": Stairs.MAX_FLOORS}
	interior.floors = floor_field
	interior.stairs = {"enum": Stairs.STYLES}
	interior.floor_furnishings = {"type": "array", "maxItems": Stairs.MAX_FLOORS, "items": {"enum": InteriorPlan.FURNISHINGS + [null]}}
	schema.properties.discoveries.items.properties.floor = floor_field
	if has_story:
		schema.properties.story_points.items.properties.floor = floor_field
	if requirements.get("gate", false):
		interior.gate_after = {"type": "integer", "minimum": 1, "maximum": 10}
	if requirements.has("discovery_count"):
		schema.properties.discoveries.minItems = requirements.discovery_count
		schema.properties.discoveries.maxItems = requirements.discovery_count
	if requirements.has("collectible_count"):
		var count := int(requirements.collectible_count)
		if count <= int(schema.properties.collectibles.maxItems):
			schema.properties.collectibles.minItems = count
			schema.properties.collectibles.maxItems = count
	if requirements.has("exit") and (not has_story or requirements.exit):
		if requirements.exit:
			schema.properties.exit = schema.properties.exit.anyOf[0]
		else:
			schema.properties.exit = {"type": "null"}

static func apply(world: Dictionary, requirements: Dictionary) -> Dictionary:
	if not world.get("forms") is Array or not world.get("map") is Dictionary:
		return {}
	var map: Dictionary = world.map
	var width = map.get("width")
	var depth = map.get("depth")
	if not _integer(width) or not _integer(depth) or int(width) < 1 or int(depth) < 1:
		return {}
	if world.get("environment") is Dictionary:
		world.environment.merge(requirements.get("environment", {}), true)
	var bounds := Vector2i(int(width), int(depth))
	var interior_required: bool = requirements.get("interior", false)
	if requirements.has("basin_surface"):
		Waterfront.apply(world.forms, bounds, requirements)
	if requirements.get("beach", false) or requirements.get("dry_shore", false):
		Waterfront.keep_beach_accessible(world, bounds)
	_prepare_accessible_groups(world, bounds, requirements.get("accessible_groups", {}))
	var candidate: Dictionary = {}
	var best_score := -1
	for form in world.forms:
		if form is Dictionary and form.get("shape") in LANDMARKS and _form_measurements(form):
			var score := 2 if form.get("interior") is Dictionary else 0
			if form.get("model", {}).get("placement") == "enterable":
				score += 12
			if form.shape == requirements.get("landmark"):
				score += 24
			if requirements.has("landmark_surface") and form.get("surface") == requirements.landmark_surface:
				score += 4
			if score > best_score:
				candidate = form
				best_score = score
	if interior_required and candidate.is_empty() and world.forms.size() < 60 and mini(bounds.x, bounds.y) >= 3:
		for form in world.forms:
			if form is Dictionary and form.get("shape") == "box" and form.get("surface") not in ["water", "lava"] and _form_measurements(form) and float(form.h) >= 2.0:
				candidate = form
				candidate.shape = "building"
				break
		if candidate.is_empty():
			var origin := bounds / 3
			candidate = {"shape": "building", "surface": "stone", "x": origin.x, "z": origin.y, "w": 3, "d": 3,
				"h": 3.2, "y": 0.0, "color": "#777982", "solid": true}
			world.forms.append(candidate)
	if requirements.has("landmark") and not candidate.is_empty() and (interior_required or not world.forms.any(func(form): return form is Dictionary and form.get("shape") == requirements.landmark)):
		candidate.shape = requirements.landmark
	if interior_required and not candidate.is_empty():
		if requirements.has("landmark_surface") and candidate.get("surface", "stone") != requirements.landmark_surface:
			candidate.surface = requirements.landmark_surface
			candidate.color = "#936744" if requirements.landmark_surface == "wood" else "#777982"
		var prior = candidate.get("interior")
		var interior := {"entrance": "south", "layout": "hall", "furnishing": "hall"}
		if prior is Dictionary:
			if prior.get("entrance") in InteriorPlan.SIDES:
				interior.entrance = prior.entrance
			if prior.get("layout") in InteriorPlan.LAYOUTS:
				interior.layout = prior.layout
				if prior.layout == "custom" and prior.has("splits"):
					interior.splits = prior.splits
			if prior.get("furnishing") in InteriorPlan.FURNISHINGS:
				interior.furnishing = prior.furnishing
			if prior.get("floors") in range(1, Stairs.MAX_FLOORS + 1):
				interior.floors = int(prior.floors)
			if prior.get("stairs") in Stairs.STYLES:
				interior.stairs = prior.stairs
			if prior.get("open_shaft", false) == true and not requirements.has("floors"):
				interior.open_shaft = true
			if prior.get("floor_furnishings") is Array:
				interior.floor_furnishings = prior.floor_furnishings.duplicate()
		for key in ["entrance", "layout", "furnishing", "floors", "stairs"]:
			if requirements.has(key):
				if key == "layout" and requirements.get("layout_minimum", false) and interior.layout == "custom":
					continue
				interior[key] = requirements[key]
		if requirements.has("floor_furnishings"):
			var furnishing: Array = interior.get("floor_furnishings", [])
			furnishing.resize(int(interior.get("floors", 1)))
			for floor in requirements.floor_furnishings:
				if floor <= furnishing.size():
					furnishing[floor - 1] = requirements.floor_furnishings[floor]
			interior.floor_furnishings = furnishing
		if candidate.shape == "tower" and not requirements.has("layout"):
			interior.layout = "hall"
			if requirements.get("open_shaft", false):
				interior.open_shaft = true
		if interior.layout != "custom":
			interior.erase("splits")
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
			if requirements.has("discovery_display"):
				note.display = requirements.discovery_display
			if interior_required and candidate.get("interior") is Dictionary:
				var footprint := Rect2i(int(candidate.x), int(candidate.z), int(candidate.w), int(candidate.d))
				if not footprint.has_point(_cell(note)):
					var center := footprint.get_center()
					note.x = center.x
					note.z = center.y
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
			if item is Dictionary and not item.has("model"):
				item.merge(requirements.item, true)
	Features.apply(world, bounds, requirements)
	if requirements.get("automatic_interiors", false):
		_furnish_buildings(world, bounds, candidate)
	if requirements.get("glowing_mushrooms", false):
		for form in world.forms:
			if form is Dictionary and form.get("shape") == "mushroom":
				form.glow = true
	return candidate if interior_required else {}

static func errors(world: Dictionary, requirements: Dictionary) -> Array[String]:
	var result := Features.errors(world, requirements)
	if requirements.has("landmark") and not world.forms.any(func(form): return form.shape == requirements.landmark):
		result.append("Добавь запрошенный ориентир (%s)." % requirements.landmark)
	if requirements.get("island", false) and not world.forms.any(func(form): return form.shape == "island_sea" and form.surface == "water"):
		result.append("Окружи остров морем с помощью island_sea.")
	if (requirements.get("beach", false) or requirements.get("dry_shore", false)) and Waterfront.has_wet_beach_models(world):
		result.append("Размести наземных животных на берегу за пределами всех участков воды.")
	if not requirements.get("story", true) and world.has("story"):
		result.append("Описание исключает сюжетные этапы.")
	if requirements.has("collectible_count") and world.collectibles.size() != requirements.collectible_count:
		result.append("Требуется ровно %d собираемых предметов." % requirements.collectible_count)
	if requirements.has("exit") and (world.exit != null) != requirements.exit:
		result.append("Добавь запрошенный выход." if requirements.exit else "Установи exit=null согласно описанию.")
	for key in requirements.get("environment", {}):
		if world.environment.get(key) != requirements.environment[key]:
			result.append("Соблюди указанные в описании параметры освещения и цвета (environment.%s)." % key)
	if requirements.get("forbid_buildings", false) and world.forms.any(func(form): return form.shape in LANDMARKS):
		result.append("Описание исключает здания.")

	if requirements.get("interior", false):
		var rooms: Array = world.forms.filter(func(form): return form.get("interior") is Dictionary and form.shape == requirements.get("landmark", form.shape))
		if rooms.is_empty():
			result.append("Не удалось сделать доступное помещение из описания. Оставь место для комнаты и подхода к ней.")
		else:
			var corrections := {
				"entrance": "Размести вход с указанной в описании стороны.",
				"layout": "Соблюди указанную в описании планировку комнат.",
				"floors": "Соблюди указанное в описании число доступных этажей.",
				"stairs": "Соблюди указанный в описании тип лестницы.",
				"furnishing": "Сохрани указанное в описании назначение помещения.",
			}
			for key in ["entrance", "layout", "floors", "stairs", "furnishing"]:
				if not requirements.has(key):
					continue
				var matches := rooms.filter(func(form):
					return form.interior.get(key, 1 if key == "floors" else null) == requirements[key] or (key == "layout" and requirements.get("layout_minimum", false) and form.interior.layout == "custom")
				)
				if matches.is_empty():
					result.append(corrections[key])
				else:
					rooms = matches
	for shape in requirements.get("accessible_groups", {}):
		var group: Dictionary = requirements.accessible_groups[shape]
		var matching: Array = world.forms.filter(func(form):
			return form.shape == shape and not form.has("model") and form.get("interior") is Dictionary and form.get("surface", "stone") == group.get("surface", form.get("surface", "stone"))
		)
		if matching.size() < int(group.count):
			result.append("Нужны отдельные проходимые интерьеры для запрошенных зданий этого типа (%s, минимум %d)." % [shape, group.count])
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
		var target := StoryPlan.after_gate(world.get("story", {}).get("stages", []), step)
		if step > 0:
			for form in world.forms:
				if form.get("interior") is Dictionary and form.interior.get("gate_after", 0) == step:
					var plan := InteriorPlan.new(form)
					if target >= markers.size() or plan.footprint.grow(-1).has_point(_cell(markers[target])):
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

static func _read_environment(source: String) -> Dictionary:
	var palette := {}
	var sky_color := _matched(source, "(красн|оранжев|фиолетов|голуб|син|т[её]мн)\\p{L}*\\s+неб\\p{L}*")
	var sky_colors := {"красн": "#ad352d", "оранжев": "#f1924e", "фиолетов": "#7952a4",
		"голуб": "#60a8d7", "син": "#4d7fbd", "темн": "#202c48", "тёмн": "#202c48"}
	if sky_colors.has(sky_color):
		palette.sky = sky_colors[sky_color]
	elif _has(source, "холодн\\p{L}* голуб\\p{L}* тон"):
		palette.sky = "#5486b8"
	if _has(source, "\\bрассвет\\p{L}*|ранн\\p{L}* утр\\p{L}*|\\bat dawn\\b"):
		palette.time = "dawn"
		if not palette.has("sky"):
			palette.sky = "#768dae"
	elif _has(source, "\\bзакат\\p{L}*|\\bat dusk\\b|\\bat sunset\\b"):
		palette.time = "dusk"
		if not palette.has("sky"):
			palette.sky = "#775d8d"
	elif _has(source, "\\bночью\\b|ночн\\p{L}* неб\\p{L}*|\\b(?:at night|moonlit)\\b"):
		palette.time = "night"
		if not palette.has("sky"):
			palette.sky = "#182749"
	elif _has(source, "\\bдн[её]м\\b|\\bin daylight\\b"):
		palette.time = "day"
	if _has(source, "снежн\\p{L}* пол\\p{L}*|земл\\p{L}* покрыта снегом"):
		palette.ground = "#dbe6f0"
		palette.ground_material = "snow"
	elif _has(source, "т[её]мн\\p{L}* площад\\p{L}*"):
		palette.ground = "#353440"
	elif _has(source, "песчан\\p{L}* (?:земл|дюн)\\p{L}*|пустынн\\p{L}* каньон"):
		palette.ground = "#ad8158"
		palette.ground_material = "sand"
	elif _has(source, "т[её]мно-зел[её]н\\p{L}* окружен"):
		palette.ground = "#314c38"
	elif _has(source, "зел[её]н\\p{L}* долин"):
		palette.ground = "#587451"
	elif _has(source, "вулканическ\\p{L}* кратер") and not _has(source, "земл\\p{L}*|почв\\p{L}*|\\bгрунт\\p{L}*"):
		palette.ground = "#40332f"
	return palette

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
		if fallback == 0 and _has(target + " " + str(stage.get("objective", "")).to_lower(), "ворот|gate|рычаг|lever"):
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
	if step < 1 or not markers is Array or markers.size() < step or not markers.all(func(marker): return marker is Dictionary and _integer(marker.get("x")) and _integer(marker.get("z"))):
		return
	var target := StoryPlan.after_gate(world.story.stages, step)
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
	if target < markers.size() and not inside.has_point(_cell(markers[target])):
		var position := plan.rooms[-1].get_center()
		markers[target].x = position.x
		markers[target].z = position.y
	# The quest determines which side of the door these targets must appear on.
	var anchor: String = building.get("model", {}).get("id", "shape/" + building.shape)
	for form in world.forms:
		if not form is Dictionary:
			continue
		var model: Dictionary = form.get("model", {})
		var interaction := int(model.get("interaction", 0))
		if interaction == step:
			model.placement = "outside"
			form.relation = {"anchor": anchor, "kind": "entrance"}
			form.erase("floor")
			markers[step - 1].erase("floor")
		elif target < markers.size() and interaction == target + 1:
			model.placement = "inside"
			var relation: Dictionary = form.get("relation", {})
			if relation.get("anchor") != anchor or relation.get("kind") not in Spatial.INDOOR:
				form.relation = {"anchor": anchor, "kind": "inside"}

static func _cell(point: Dictionary) -> Vector2i:
	return Vector2i(int(point.get("x", 0)), int(point.get("z", 0)))

static func _prepare_accessible_groups(world: Dictionary, bounds: Vector2i, groups: Dictionary) -> void:
	if groups.is_empty():
		return
	var required: Array[Dictionary] = []
	for shape in groups:
		var group: Dictionary = groups[shape]
		var forms: Array = world.forms.filter(func(form):
			return form is Dictionary and form.get("shape") == shape and not form.has("model") and _form_measurements(form)
		)
		forms.sort_custom(func(a, b): return (a.get("interior") is Dictionary) and not (b.get("interior") is Dictionary))
		for i in mini(int(group.count), forms.size()):
			var form: Dictionary = forms[i]
			var interior = form.get("interior")
			if not interior is Dictionary or interior.get("entrance") not in InteriorPlan.SIDES or interior.get("layout") not in InteriorPlan.LAYOUTS:
				form.interior = {"entrance": "south", "layout": "hall", "furnishing": "hall"}
			elif interior.get("furnishing") not in InteriorPlan.FURNISHINGS:
				interior.furnishing = "hall"
			if group.has("surface") and form.get("surface") != group.surface:
				form.surface = group.surface
				form.color = "#936744" if group.surface == "wood" else "#777982"
			form.solid = true
			_fit_interior(form, bounds)
			required.append(form)
	if not required.is_empty():
		ModelPlacement.fit_buildings(world, required)
	for building in required:
		Features.reserve_access(world, bounds, building)

static func _furnish_buildings(world: Dictionary, bounds: Vector2i, primary: Dictionary) -> void:
	var buildings: Array[Dictionary] = []
	for form in world.forms:
		if not form is Dictionary or is_same(form, primary) or not _form_measurements(form) or form.has("model"):
			continue
		if form.get("shape") not in ["building", "station", "market", "greenhouse", "observatory", "tower", "castle"] or form.get("y", 0.0) != 0.0:
			continue
		if not form.get("interior") is Dictionary:
			var furnishing: String = {"building": "hall", "station": "workshop", "market": "storage", "observatory": "archive", "castle": "storage"}.get(form.shape, "hall")
			form.interior = {"entrance": "south", "layout": "hall", "furnishing": furnishing}
		if form.interior.get("entrance") not in InteriorPlan.SIDES or form.interior.get("layout") not in InteriorPlan.LAYOUTS:
			continue
		form.solid = true
		_fit_interior(form, bounds)
		buildings.append(form)
	if buildings.is_empty():
		return
	ModelPlacement.fit_buildings(world, buildings)
	for form in buildings:
		Features.reserve_access(world, bounds, form)

static func _fit_interior(form: Dictionary, bounds: Vector2i) -> void:
	var side: String = form.interior.entrance
	var two_rooms: bool = form.interior.layout == "rooms"
	var along_x: bool = side in ["west", "east"]
	var minimum := Vector2i(5, 3) if two_rooms and along_x else (Vector2i(3, 5) if two_rooms else Vector2i(3, 3))
	if form.interior.layout == "custom":
		minimum = Vector2i(7, 7)
	var floors := int(form.interior.get("floors", 1))
	if floors > 1:
		minimum = minimum.max(Vector2i.ONE * Stairs.minimum_extent(form))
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
	form.h = maxf(float(form.h), Stairs.level_height(floors + 1))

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

