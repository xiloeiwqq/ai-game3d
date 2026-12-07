class_name LLMWorldService
extends Node

const MAX_ATTEMPTS := 3
const VISUAL_PHRASES_PER_REQUEST := 8
const DENSE_PHRASE_MOTIFS := 36
const STORY_SCHEMA_PATH := "res://data/schemas/story_schema.json"
const WorldRequirements := preload("res://scripts/generation/world_requirements.gd")
const VisualBrief := preload("res://scripts/ai/world_visual_brief.gd")
const WorldAssets := preload("res://scripts/generation/world_assets.gd")
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const WORLD_SCHEMA_PATH := "res://data/schemas/generated_world_schema.json"
const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const CreatureGeometry := preload("res://scripts/generation/creature_geometry.gd")
const Characters := preload("res://scripts/generation/builtin_characters.gd")
const ModelPlacement := preload("res://scripts/generation/generated_model_placement.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const Spatial := preload("res://scripts/generation/world_spatial_relations.gd")
const OLLAMA_URL := "http://127.0.0.1:11434"
const PREFERRED_LOCAL_MODELS := ["qwen3.5:9b-q4_K_M", "qwen3.5:9b", "qwen2.5vl:3b"]

var api_url := ""
var api_key := ""
var model := ""
var connection_note := ""
var _ollama_url := ""
var _requested_local_model := ""
var _checking_ollama := false
signal configuration_changed
signal status_changed(status: String)

var last_status := "Не настроено":
	set(value):
		last_status = value
		status_changed.emit(value)

func _ready() -> void:
	api_url = OS.get_environment("AI_WORLD_API_URL").strip_edges()
	api_key = OS.get_environment("AI_WORLD_API_KEY").strip_edges()
	model = OS.get_environment("AI_WORLD_MODEL").strip_edges()
	if api_url.is_empty() and not api_key.is_empty():
		api_url = "https://api.openai.com/v1/chat/completions"
	var endpoint := api_url.trim_suffix("/")
	if api_url.is_empty() or endpoint in [OLLAMA_URL + "/api/chat", "http://localhost:11434/api/chat"]:
		_ollama_url = OLLAMA_URL
		_requested_local_model = model
		api_url = ""
		model = ""
		connection_note = "Ищем локальную модель Ollama…"
		return
	if model.is_empty():
		model = "gpt-4o-mini"
	if is_configured():
		connection_note = "Подключена модель %s." % model
	last_status = "Готово" if is_configured() else "API не настроен — доступен честный офлайн-режим"

func refresh_local_connection() -> void:
	if _ollama_url.is_empty() or _checking_ollama:
		return
	_checking_ollama = true
	var response = await _ollama_json("/api/tags")
	var detected := ""
	if not response is Dictionary or not response.get("models") is Array:
		connection_note = "Ollama не отвечает. Запустите Ollama и вернитесь в окно игры."
	else:
		detected = await _find_local_model(response.models)
		if not detected.is_empty():
			connection_note = "Ollama подключён • %s" % detected
		elif not _requested_local_model.is_empty():
			connection_note = "Модель %s не найдена в Ollama." % _requested_local_model
		else:
			connection_note = "В Ollama нет установленной локальной модели для генерации текста."
	if not detected.is_empty() and detected != model:
		AppLogger.info("Local Ollama model detected: %s." % detected)
	model = detected
	api_url = _ollama_url + "/api/chat" if not model.is_empty() else ""
	_checking_ollama = false
	configuration_changed.emit()

func _find_local_model(installed: Array) -> String:
	var names: Array[String] = []
	for item in installed:
		if item is Dictionary and item.get("name") is String and not item.name.is_empty():
			names.append(item.name)
	if not _requested_local_model.is_empty():
		var tag := _requested_local_model
		if tag not in names and ":" not in tag.get_file():
			tag += ":latest"
		return tag if tag in names else ""
	for preferred in PREFERRED_LOCAL_MODELS:
		if preferred in names:
			return preferred
	for tag in names:
		if tag.ends_with("-cloud") or tag.ends_with(":cloud"):
			continue
		var info = await _ollama_json("/api/show", {"model": tag})
		if info is Dictionary and info.get("capabilities") is Array and "completion" in info.capabilities:
			return tag
	return ""

func _ollama_json(path: String, data: Dictionary = {}) -> Variant:
	var request := HTTPRequest.new()
	request.timeout = 2.0
	request.max_redirects = 0
	request.body_size_limit = 2 * 1024 * 1024
	add_child(request)
	var error := request.request(_ollama_url + path, ["Content-Type: application/json"],
		HTTPClient.METHOD_GET if data.is_empty() else HTTPClient.METHOD_POST,
		"" if data.is_empty() else JSON.stringify(data))
	if error != OK:
		request.queue_free()
		return null
	var completed: Array = await request.request_completed
	request.queue_free()
	if completed[0] != HTTPRequest.RESULT_SUCCESS or completed[1] != 200:
		return null
	return JSON.parse_string(completed[3].get_string_from_utf8())

func is_configured() -> bool:
	return api_url.begins_with("https://") or api_url.begins_with("http://127.0.0.1") or api_url.begins_with("http://localhost")

func uses_generated_geometry() -> bool:
	return is_configured()

func _uses_ollama_chat() -> bool:
	return api_url.get_slice("?", 0).trim_suffix("/").ends_with("/api/chat")

func generate_world(description: String, options: Dictionary) -> Dictionary:
	if not is_configured():
		return {"ok": false, "error": "LLM API не настроен. Укажите AI_WORLD_API_URL и при необходимости AI_WORLD_API_KEY.", "attempts": 0}
	var story: Dictionary = {}
	options = options.duplicate()
	if not options.has("dimensions"):
		var meters := RegEx.create_from_string("(*UCP)(?i)\\b([0-9]{1,3})\\s*(?:[×xх*]|на|by)\\s*([0-9]{1,3})\\s*(?:м|m)\\b").search(description)
		if meters:
			var size := Vector2(meters.get_string(1).to_float(), meters.get_string(2).to_float())
			for cell_size in [2.5, 2.0, 3.0, 4.0]:
				var cells: Vector2 = size / cell_size
				if cells == cells.floor() and cells.x >= 1 and cells.y >= 1:
					options.dimensions = Vector2i(cells)
					options.cell_size = cell_size
					break
	options.requirements = WorldRequirements.read(description)
	if not options.requirements.has("exit"):
		options.requirements.exit = false
	options.require_interior = options.requirements.get("interior", false)
	options.require_discovery = options.requirements.get("interior_discovery", false)
	var visual := await _plan_visuals(description)
	if not visual.ok:
		return visual
	options.visual_brief = visual.brief
	var top := int(options.requirements.get("floors", 2))
	for motif in visual.brief.motifs:
		if motif.has("floor"):
			var plan := preload("res://scripts/generation/interior_plan.gd")
			var requested := plan.mentioned_floor(motif.get("site", ""), top)
			if requested == 0:
				requested = plan.mentioned_floor(motif.get("context", ""), top)
			if requested > 0:
				motif.floor = requested
	if options.requirements.get("collectible_count", -1) == 0:
		visual.brief.motifs = visual.brief.motifs.filter(func(motif): return motif.kind != "pickup")
	for motif in visual.brief.motifs:
		if motif.kind in VisualBrief.DESIGNED and motif.get("placement") in ["inside", "enterable"]:
			options.requirements.interior = true
			options.require_interior = true
	var accessible := VisualBrief.accessible_groups(visual.brief)
	if not accessible.is_empty() and not options.requirements.get("forbid_buildings", false):
		options.requirements.accessible_groups = accessible
		options.requirements.interior = true
		options.require_interior = true
	options.allowed_shapes = VisualBrief.shapes(visual.brief, options.requirements)
	options.requirements.automatic_interiors = not options.requirements.get("exterior_only", false) and options.allowed_shapes.any(func(shape): return shape in ["building", "station", "market", "greenhouse", "observatory", "tower", "castle"])
	options.visual_groups = VisualBrief.groups(visual.brief, options.allowed_shapes, options.requirements)
	if "island_sea" in options.allowed_shapes and options.requirements.get("coast", false):
		options.requirements.erase("basin_surface")
		options.requirements.erase("coast")
	var needs_story: bool = visual.brief.story_requested or not StoryPlan.requested_actions(description).is_empty()
	if options.requirements.get("story", needs_story):
		var result := await _plan_story(description, options.requirements)
		if not result.ok:
			return result
		if not result.story.stages.is_empty():
			story = result.story
			if "read" in StoryPlan.requested_actions(description) and (options.requirements.get("discovery_room") == "back" or not _has_separate_discovery(description)):
				options.require_discovery = false
				for key in ["interior_discovery", "discovery_count", "discovery_floor", "discovery_display"]:
					options.requirements.erase(key)
	var reserved := await _design_models(description, options.visual_brief, story, options.requirements, true)
	if not reserved.ok:
		return reserved
	options.models = reserved.models
	options.pickups = reserved.pickups
	if not options.pickups.is_empty():
		var count := 0
		for definition in options.pickups.values():
			count += int(definition.minimum)
		if count > GeneratedWorldPlan.COLLECTIBLE_LIMIT:
			return {"ok": false, "error": "В этом мире запрошено %d предметов для сбора. Карта поддерживает до %d." % [count, GeneratedWorldPlan.COLLECTIBLE_LIMIT], "attempts": 0}
		options.requirements.collectible_count = count
	options.relations = await _plan_relations(description, options.visual_brief, options.models, options.pickups)
	var placed_models: Dictionary = options.models.duplicate()
	placed_models.merge(options.pickups)
	_raise_requested_landmarks(options.requirements, options.relations, placed_models)
	options.require_interior = options.requirements.get("interior", false)
	for id in options.pickups:
		var floor := int(options.pickups[id].get("floor", 0))
		if floor > 1 and not options.relations.has(id):
			options.requirements.floors = maxi(options.requirements.get("floors", 1), floor)
			options.requirements.interior = true
	options.require_interior = options.requirements.get("interior", false)
	var layout := await _plan_layout(description, options, story)
	if not layout.ok:
		return layout
	last_status = "Схема и маршруты проверены"
	if not options.models.is_empty() or not options.pickups.is_empty():
		ModelPlacement.record_geometry_limits(layout.world, options.models)
		var designed := await _design_models(description, visual.brief, story, options.requirements, false, placed_models)
		if not designed.ok:
			return designed
		ModelPlacement.apply_geometry(layout.world, designed.models, designed.pickups)
	var final_check := WorldValidator.validate(layout.world)
	if not final_check.valid:
		return {"ok": false, "error": "Геометрия не поместилась в проверенную схему. " + str(final_check.errors[0]), "attempts": layout.attempts}
	last_status = "Мир готов к 3D-сборке"
	layout.visual_brief = visual.brief
	return layout

func _has_separate_discovery(description: String) -> bool:
	var discovery := RegEx.create_from_string("(*UCP)(?i)\\b(?:находк\\p{L}*|журнал\\p{L}*|дневник\\p{L}*|записк\\p{L}*|улику|сундук\\p{L}*|надпис\\p{L}*|note|inscription)\\b")
	for part in VisualBrief.passages(description):
		if discovery.search(part) and "read" not in StoryPlan.requested_actions(part):
			return true
	return false

func _plan_layout(description: String, options: Dictionary, story: Dictionary) -> Dictionary:
	var correction := ""
	var previous := ""
	for attempt in range(1, MAX_ATTEMPTS + 1):
		last_status = "Генерируем схему карты • попытка %d/%d" % [attempt, MAX_ATTEMPTS]
		var prompt := _build_prompt(description, options, correction, previous)
		prompt += WorldAssets.prompt(options)
		if not story.is_empty():
			var locations: Array = story.stages.map(func(stage): return stage.location)
			prompt += "\nРасположи story_points {x,z} по порядку этапов: %s. Исходное описание определяет окружение. Размести точки у запрошенных ориентиров и оставь между ними проходимый маршрут." % JSON.stringify(locations)
			var collection: Array = story.stages.filter(func(stage): return stage.action == "collect")
			if collection.is_empty():
				prompt += " collectibles=[]."
			else:
				prompt += " Заполни collectibles предметами для этапа «%s». Размести их по одному в доступных клетках." % collection[0].target
			if not options.requirements.get("exit", false):
				prompt += " exit=null."
		var response: Dictionary = await _send_request(prompt, options, story)
		if not response.ok:
			if attempt == MAX_ATTEMPTS:
				return {"ok": false, "error": response.error, "attempts": attempt}
			correction = "Предыдущий HTTP-запрос завершился ошибкой. Верни только корректный JSON."
			continue
		var parsed := _parse_model_json(str(response.content))
		if not parsed.ok:
			correction = parsed.error
			previous = ""
			continue
		var asset_proposals = parsed.world.get("asset_placements", [])
		VisualBrief.unpack(parsed.world, options.visual_groups)
		VisualBrief.apply_animal_actions(parsed.world, options.visual_brief)
		if not options.requirements.exit:
			parsed.world.exit = null
		parsed.world.erase("asset_placements")
		parsed.world.erase("ground_texture")
		if not story.is_empty():
			parsed.world.story = story.duplicate(true)
		else:
			parsed.world.erase("story")
			parsed.world.erase("story_points")
		if not options.require_discovery:
			parsed.world.discoveries = []
		if not options.require_interior and not options.requirements.automatic_interiors and parsed.world.get("forms") is Array:
			for form in parsed.world.forms:
				if form is Dictionary:
					form.erase("interior")
		var positions = parsed.world.get("model_positions")
		parsed.world.erase("model_positions")
		var placement_error := ModelPlacement.attach_pickups(parsed.world, options.pickups, options.relations)
		if placement_error.is_empty():
			placement_error = ModelPlacement.attach(parsed.world, options.models, positions, options.relations)
		if not placement_error.is_empty():
			correction = placement_error
			continue
		if not options.models.is_empty() or not options.pickups.is_empty():
			ModelPlacement.raise_target_floors(parsed.world)
		if not options.models.is_empty():
			ModelPlacement.fit_buildings(parsed.world)
		var primary_interior := WorldRequirements.apply(parsed.world, options.requirements)
		_bind_story_objects(parsed.world, primary_interior, options.requirements)
		last_status = "Проверяем старт, входы и цели на схеме"
		var validation := GeneratedWorldPlan.prepare(parsed.world, primary_interior, true, options.requirements.get("opposite_ends", false))
		if validation.valid:
			GeneratedWorldPlan.populate_trees(parsed.world, options.visual_groups)
			if options.requirements.get("narrow_exit", false):
				WorldRequirements.Features.finish_narrow_exit(parsed.world)
			var requirements_errors := WorldRequirements.errors(parsed.world, options.requirements)
			requirements_errors.append_array(VisualBrief.errors(parsed.world, options.visual_brief, options.allowed_shapes))
			if not requirements_errors.is_empty():
				validation = {"valid": false, "errors": requirements_errors}
		if validation.valid and options.get("require_discovery", false) and parsed.world.get("discoveries", []).is_empty():
			validation = {"valid": false, "errors": ["Помести запрошенную находку внутри комнаты и заполни discoveries."]}
		if validation.valid and options.has("dimensions"):
			var dimensions: Vector2i = options.dimensions
			if int(parsed.world.map.width) != dimensions.x or int(parsed.world.map.depth) != dimensions.y or (options.has("cell_size") and parsed.world.map.cell_size != options.cell_size):
				validation = {"valid": false, "errors": ["Установи размер карты %d × %d." % [dimensions.x, dimensions.y]]}
		if validation.valid and not WorldAssets.has_requested_positions(options.get("model_assets", []), asset_proposals, Vector2i(int(parsed.world.map.width), int(parsed.world.map.depth))):
			validation = {"valid": false, "errors": ["Укажи в asset_placements по одной позиции в границах карты для каждого выбранного ID модели."]}
		if validation.valid:
			var asset_error := WorldAssets.attach(parsed.world, options, asset_proposals, WorldValidator.validate)
			if asset_error.is_empty():
				var checked := WorldValidator.validate(parsed.world)
				if checked.valid:
					return {"ok": true, "world": parsed.world, "attempts": attempt}
				validation = checked
			else:
				validation = {"valid": false, "errors": [asset_error]}
		correction = "Исправь ошибки валидатора:\n- " + "\n- ".join(validation.errors)
		AppLogger.warning("Ошибка в плане мира " + correction.left(400))
		previous = JSON.stringify(parsed.world)
	var reason := correction.trim_prefix("Исправь ошибки валидатора:\n- ").get_slice("\n", 0)
	return {"ok": false, "error": "Не удалось собрать проходимый мир за %d попытки. %s" % [MAX_ATTEMPTS, reason.left(240)], "attempts": MAX_ATTEMPTS}

func _mentions(source: String, phrases: Array[String]) -> bool:
	return phrases.any(func(phrase): return phrase in source)

func _design_models(description: String, brief: Dictionary, story: Dictionary, requirements: Dictionary, layout_only := false, reserved := {}) -> Dictionary:
	var models := {}
	var pickups := {}
	var planned := {}
	var static_recipes := {}
	var occupied_stages := {}
	var stages: Array = story.get("stages", [])
	var entry_name := RegEx.create_from_string("(*UCP)(?i)^(?:(?:у|возле|около)\\s+)?(?:(?:западн|восточн|северн|южн|главн|боков)\\p{L}*\\s+)?(?:вход(?:а|е|ом|у)?|дверь|двери|дверью)(?:\\s+вед[её]т\\s+внутрь\\b.*)?$")
	var gate_name := RegEx.create_from_string("(*UCP)(?i)^(?:(?:закрыт\\p{L}*|заперт\\p{L}*|closed|locked)\\s+)?(?:ворота|gates?)(?:\\s+(?:пирамид\\p{L}*|замк\\p{L}*|здани\\p{L}*|of\\s+the\\s+(?:pyramid|castle|building)))?$")
	var discovery_name := RegEx.create_from_string("(*UCP)(?i)^(?:(?:необязательн\\p{L}*|optional)\\s+)?(?:записк\\p{L}*|надпис\\p{L}*|note|inscription)\\b")
	var exterior := RegEx.create_from_string("(*UCP)(?i)\\b(?:снаружи|под открытым небом|outside|outdoors)\\b")
	var device := RegEx.create_from_string("(*UCP)(?i)\\b(?:рычаг\\p{L}*|рубильник\\p{L}*|переключател\\p{L}*|кнопк\\p{L}*|lever|switch|button)\\b")
	var enterable: bool = requirements.get("interior", false) or brief.motifs.any(func(motif): return motif.get("placement") == "enterable")
	var structures: Array = brief.motifs.filter(func(motif):
		return motif.kind == "structure" and motif.get("placement") != "passage" and not entry_name.search(motif.quote))
	for motif in brief.motifs:
		if motif.kind not in VisualBrief.DESIGNED:
			continue
		var pickup: bool = motif.kind == "pickup"
		var kind: String = "prop" if pickup else motif.kind
		var subject := VisualBrief.individual_subject(motif.quote)
		var location := "%s %s %s" % [motif.quote, motif.get("site", ""), motif.get("context", "")]
		var on_exterior := exterior.search(location) != null
		var device_name := device.search(subject)
		var stage_index := _find_model_stage(subject, "prop", stages, {})
		if stage_index > 0 and not pickup:
			var action: String = stages[stage_index - 1].action
			if action == "read" and discovery_name.search(subject):
				continue
			if action == "use" and device_name and kind in ["prop", "structure"]:
				# The same control can be reported as both «рычаг» and «рычаг снаружи».
				if occupied_stages.has(stage_index):
					continue
				kind = "prop"
				if on_exterior and exterior.search(subject):
					subject = subject.left(exterior.search(subject).get_start()).strip_edges()
		if not pickup and enterable and kind in ["prop", "structure"] and entry_name.search(subject):
			continue
		if not pickup and requirements.get("gate", false) and gate_name.search(subject):
			continue
		if kind in ["prop", "structure", "furniture"] and not pickup and story.is_empty() and requirements.get("interior_discovery", false) and discovery_name.search(subject):
			continue
		var placement: String = "any" if pickup else motif.get("placement", "any")
		if not pickup and kind != "structure" and on_exterior:
			placement = "outside"
		if kind == "structure" and enterable and structures.size() == 1 and is_same(structures[0], motif):
			placement = "enterable"
		var variant: String = motif.get("variant", "")
		var added_variant := variant if not variant.is_empty() and not subject.to_lower().contains(variant.to_lower()) else ""
		var subject_key := JSON.stringify([subject.to_lower(), added_variant.to_lower(), pickup])
		var occurrences: Array = planned.get(subject_key, [])
		if occurrences.any(func(earlier): return not VisualBrief.distinct_placements(earlier, motif)):
			continue
		occurrences.append(motif)
		planned[subject_key] = occurrences
		var group := pickups if pickup else models
		var id := "p%d" % (pickups.size() + 1) if pickup else "m%d" % (models.size() + 1)
		if reserved.has(id):
			placement = reserved[id].recipe.placement
		var geometry_key := JSON.stringify([subject_key, kind, placement if kind == "structure" or placement == "passage" else ""])
		var requested_motion := _creature_motion(description, motif.quote) if kind == "creature" else ""
		var anatomy := CreatureGeometry.required_anatomy(subject, requested_motion == "walk") if kind == "creature" else []
		var avatar: String = motif.get("avatar", "")
		var blueprint := """Сконструируй один экземпляр узнаваемого игрового 3D-объекта «%s» категории %s. Контекст мира: %s
Всегда проектируй ровно один объект, даже если исходный запрос просит несколько. Размножение, стая или группа формируются позже на карте. У одного обычного животного одна голова и одно туловище, только специально описанное существо может иметь другую анатомию.
Опиши его геометрию по частям. Укажи реальные габариты size=[ширина, высота, глубина] в метрах. Строй детали в общей локальной системе: p=[x,y,z] — центр в долях габарита (x и z от -0.5 до 0.5, y от 0 у земли до 1 наверху), s — размеры детали в долях габарита, r — углы по осям в градусах. Направление взгляда модели — вдоль -Z. Каждая часть получает осмысленный короткий label, mesh, цвет, отделку finish и move=fixed/left/right. Соблюдай указанные цвета и пропорции. Для сложного силуэта используй 7–14 частей, добавь именно отличительные детали объекта. Размещай соседние части так, чтобы они соединялись. Для живых существ выбери подходящее motion. Для предметов, построек и мест используй still.
Для особого контура можешь использовать mesh=profile: задай outline из 3–14 пар [x,y] от -0.5 до 0.5 по краю многоугольника, без пересечений. Для остальных форм outline не нужен. Верни короткий JSON без пробелов и с двумя знаками после запятой у дробных координат.
Передние линзы, глаза, кнопки и прочие выступающие детали ставь на внешнюю поверхность корпуса, а не в его середину. Названный основной цвет используй на заметной поверхности. Другим деталям дай оттенки их материалов, оставь хорошо видимый контраст.
Этапы истории начиная с 1: %s. Укажи interaction=0 для обычного объекта или номер единственного этапа, если игрок взаимодействует именно с этим персонажем или предметом. Не присваивай случайный этап. Занятые этапы: %s.""" % [subject, kind, description, JSON.stringify(stages), JSON.stringify(occupied_stages.keys())]
		if kind == "structure" and placement == "enterable":
			blueprint += "\nПространство под крышей будет построено с проходимыми комнатами, дверями и окнами. В parts опиши крышу и самые характерные верхние детали здания, начиная с уровня карниза (y=0). Первой части дай цвет и материал, которые также подойдут стенам."
		elif placement == "passage":
			blueprint += "\nОставь свободный проход вдоль оси Z по центру снизу, шириной не менее 1.8 м и высотой не менее 2.4 м. Колонны и боковые опоры находятся по краям, перемычка высоко над проходом."
		if pickup:
			blueprint += "\nЭто отдельный предмет для сбора. Создай его узнаваемую форму и отличительные детали без подставки, ореола, текста и окружающих предметов. interaction=0."
		if kind == "creature":
			blueprint += "\nСохрани характерный силуэт вида. Голову, туловище, шею (если она определяет силуэт), хвост и конечности опиши отдельными узнаваемыми частями. Сначала опиши анатомию, после неё украшения и мелкие детали. Глаза и клюв крепятся к голове."
		if not anatomy.is_empty():
			blueprint += "\nВ anatomy заполни отдельно %s. Для этих частей label уже задан ключом. В parts укажи остальные части, не повторяй части из anatomy." % ", ".join(anatomy)
		if requested_motion == "walk":
			blueprint += "\nУкажи motion=walk. Обязательно создай отдельные конечности по анатомии существа, с явными названиями (например, левая нога и правая нога) и разными координатами. Их верх соединён с туловищем, низ почти у земли (y=0). Поставь конечности выше декоративных деталей по приоритету."
		if not variant.is_empty():
			blueprint += "\nСобери только вариант «%s». Признаки других вариантов из той же фразы не переноси на этот объект." % variant
		if reserved.get(id, {}).has("limit"):
			var limit: Vector3 = reserved[id].limit
			blueprint += "\nСхема карты уже прошла проверку. Впиши модель и все её детали в отведённые габариты %.2f × %.2f × %.2f м (ширина, высота, глубина)." % [limit.x, limit.y, limit.z]
		for attempt in range(1, MAX_ATTEMPTS + 1):
			var recipe: Dictionary
			if static_recipes.has(geometry_key):
				recipe = static_recipes[geometry_key].duplicate(true)
			elif not avatar.is_empty():
				recipe = {"avatar": avatar, "size": Characters.SIZE.duplicate(), "motion": motif.get("motion", "breathe"), "interaction": 0}
			elif layout_only:
				recipe = ModelPlacement.reserve_model(kind, placement)
			else:
				last_status = "Проектируем «%s» • %d" % [subject, attempt]
				var compact := attempt > 1
				var instructions := blueprint
				if compact:
					instructions += "\nУложи форму в 5–10 деталей. Сохрани силуэт, цвет и ключевые признаки. Закрой все массивы и верни полный JSON."
				var response := await _send_request(instructions, {}, {}, GeneratedModel.schema(kind, 0 if pickup else stages.size(), compact, anatomy))
				if not response.ok:
					AppLogger.warning("Геометрия «%s»: %s" % [subject, response.error])
					continue
				var parsed := _parse_model_json(response.content)
				if not parsed.ok:
					AppLogger.warning("Геометрия «%s»: %s" % [subject, parsed.error])
					continue
				recipe = parsed.world
				GeneratedModel.unpack_anatomy(recipe, anatomy)
			var name := subject if added_variant.is_empty() else "%s · %s" % [added_variant, subject]
			recipe.merge({"id": id, "name": name.left(120), "kind": kind, "placement": placement}, true)
			GeneratedModel.normalize(recipe)
			if kind == "creature" and (requested_motion != "breathe" or recipe.get("motion") == "still"):
				recipe.motion = requested_motion
			var issue := GeneratedModel.issue(recipe, 0 if pickup else stages.size())
			if not layout_only and issue.is_empty() and kind == "creature":
				issue = CreatureGeometry.identity_issue(recipe)
			if not layout_only and issue.is_empty() and requested_motion == "walk":
				issue = CreatureGeometry.walking_issue(recipe)
			if not issue.is_empty():
				blueprint += "\nИсправь предыдущую ошибку: %s." % issue
				AppLogger.warning("Не прошла проверка деталей «%s»: %s." % [subject, issue])
				continue
			if recipe.placement == "passage" and not GeneratedModel.passage_has_clearance(recipe, GeneratedModel.vector(recipe.size)):
				blueprint += "\nНижние детали мешают пройти. Подними перемычку и раздвинь опоры от центра."
				continue
			var interaction := int(recipe.interaction)
			if reserved.has(id):
				interaction = int(reserved[id].recipe.interaction)
			elif interaction > 0 and (occupied_stages.has(interaction) or not _model_matches_stage(kind, stages[interaction - 1].action)):
				interaction = 0
			if interaction == 0 and not pickup and not reserved.has(id):
				interaction = _find_model_stage(subject, kind, stages, occupied_stages)
			recipe.interaction = interaction
			if interaction > 0:
				occupied_stages[interaction] = true
			var minimum := int(motif.minimum)
			var maximum := minimum if kind != "creature" or motif.exact or not variant.is_empty() else minimum + 2
			group[id] = {"recipe": recipe, "minimum": minimum, "maximum": int(motif.get("maximum", maximum)),
				"variant": variant, "floor": motif.get("floor", 0), "room": motif.get("room", ""),
				"site": motif.get("site", ""), "context": motif.get("context", ""), "native_anchor": motif.get("native_anchor", "")}
			if stages.is_empty() and kind not in ["creature", "character"]:
				static_recipes[geometry_key] = recipe
			break
		if not group.has(id):
			return {"ok": false, "error": "Не удалось спроектировать детали для «%s»." % subject, "attempts": MAX_ATTEMPTS}
	return {"ok": true, "models": models, "pickups": pickups}

func _raise_requested_landmarks(requirements: Dictionary, relations: Dictionary, models: Dictionary) -> void:
	# Explicit native anchors are fitted by WorldRequirements before navigation.
	for source in relations:
		var relation: Dictionary = relations[source]
		if relation.kind not in Spatial.INDOOR + ["entrance"]:
			continue
		var floor := maxi(1, int(relation.get("floor", models[source].get("floor", 1))))
		if models.has(relation.anchor) and models[relation.anchor].recipe.kind == "structure":
			models[relation.anchor].recipe.placement = "enterable"
		elif relation.anchor.begins_with("shape/"):
			var kind: String = relation.anchor.trim_prefix("shape/")
			if kind not in GeneratedWorldPlan.LANDMARKS:
				continue
			if requirements.get("landmark", kind) == kind:
				if floor > 1:
					requirements.floors = maxi(requirements.get("floors", 1), floor)
				requirements.interior = true
				requirements.landmark = kind

func _plan_relations(description: String, brief: Dictionary, models: Dictionary, pickups: Dictionary = {}) -> Dictionary:
	var subjects := models.duplicate()
	subjects.merge(pickups)
	if subjects.is_empty():
		return {}
	var anchors := {}
	for id in models:
		anchors[id] = models[id].recipe.name
	for motif in brief.motifs:
		if motif.kind in GeneratedWorldPlan.SHAPES:
			anchors["shape/" + motif.kind] = motif.quote
	if anchors.is_empty() or (anchors.size() < 2 and pickups.is_empty()):
		return {}
	var references := RegEx.create_from_string("(*UCP)(?i)\\b(?:внутри|возле|около|у\\s+входа|рядом|севернее|южнее|западнее|восточнее|к\\s+(?:северу|югу|западу|востоку)\\s+от|в[о]?\\s+(?:(?:перв|втор|трет|четв[её]рт|пят|шест|дальн|ближн|задн|передн)\\p{L}*\\s+)?комнат\\p{L}*|inside|near|beside|next\\s+to|at\\s+the\\s+entrance|(?:north|south|east|west)\\s+of|(?:front|back|first|second|third)\\s+room)\\b")
	var located := subjects.values().filter(func(group): return not group.get("context", "").is_empty())
	if not references.search(description) and located.is_empty():
		return {}
	var fields := {
		"subject": {"enum": subjects.keys()}, "anchor": {"enum": anchors.keys()},
		"kind": {"enum": Spatial.INDOOR + Spatial.OUTDOOR}, "floor": {"type": "integer", "minimum": 1, "maximum": Stairs.MAX_FLOORS}
	}
	var schema := {"type": "object", "additionalProperties": false, "required": ["relations"], "properties": {
		"relations": {"type": "array", "maxItems": subjects.size(),
			"items": {"type": "object", "additionalProperties": false, "required": ["subject", "anchor", "kind"], "properties": fields}}
	}}
	var places := {}
	for id in subjects:
		if not subjects[id].get("context", "").is_empty():
			places[id] = {"site": subjects[id].get("site", ""), "context": subjects[id].context}
	var names := anchors.duplicate()
	for id in pickups:
		names[id] = pickups[id].recipe.name
	var prompt := """Найди явно запрошенные пространственные связи между уже распознанными объектами. Их идентификаторы и названия: %s.
Отдельные размещения с одинаковым названием различай по месту site и исходной фразе context: %s.
Для каждого связанного объекта верни subject, ориентир anchor и kind. Сам объект стоит относительно ориентира: inside — внутри этого здания, front_room — в ближней ко входу комнате, back_room — в дальней, room_1…room_6 — в явно указанной по номеру комнате, entrance — снаружи у входа именно в это здание, near — рядом с ориентиром, north/south/east/west — с явно указанной стороны света. Одному subject соответствует не больше одной связи. Если в тексте есть только «поставь мебель внутри» без указания помещения, не выбирай здание сам. Не добавляй связи из простой последовательности упоминаний. Если связей нет, верни пустой массив.
Для размещения внутри здания добавь floor только если указан конкретный этаж. Укажи указанный номер этажа от 1 до 8. Для «наверху» используй верхний из запрошенных этажей. Номер комнаты этажом не является.
Собираемый предмет может быть subject для связи с помещением, но не anchor.
Запрос: %s""" % [JSON.stringify(names), JSON.stringify(places), description]
	last_status = "Уточняем расположение объектов относительно друг друга"
	var explicit := _explicit_cardinal_relations(description, anchors, models)
	var buildings := anchors.keys().filter(func(id):
		var recipe: Dictionary = models.get(id, {}).get("recipe", {})
		return (recipe.get("kind") == "structure" and recipe.get("placement") != "passage") or (str(id).begins_with("shape/") and str(id).trim_prefix("shape/") in GeneratedWorldPlan.LANDMARKS)
	)
	var building_names := {}
	for id in buildings:
		building_names[id] = anchors[id]
	for id in subjects:
		var group: Dictionary = subjects[id]
		if group.recipe.get("placement") == "outside":
			continue
		var room: String = group.get("room", "")
		var floor: int = group.get("floor", 0)
		var anchor: String = group.get("native_anchor", "")
		if not anchors.has(anchor):
			if explicit.has(id) or (room.is_empty() and floor == 0):
				continue
			anchor = buildings[0] if buildings.size() == 1 else _named_reference(group.get("context", ""), building_names, models)
		if anchor.is_empty() or id == anchor:
			continue
		explicit[id] = {"anchor": anchor, "kind": room if not room.is_empty() else "inside"}
		if floor > 0:
			explicit[id].floor = floor
	var response := await _send_request(prompt, {}, {}, schema)
	if not response.ok:
		return explicit
	var parsed := _parse_model_json(response.content)
	if not parsed.ok or not parsed.world.get("relations") is Array:
		return explicit
	var raw: Array = []
	for source in explicit:
		raw.append({"subject": source, "anchor": explicit[source].anchor, "kind": explicit[source].kind})
	raw.append_array(parsed.world.relations)
	var result := {}
	for item in raw:
		if not item is Dictionary or not subjects.has(item.get("subject")) or not anchors.has(item.get("anchor")) or item.subject == item.anchor:
			continue
		var relation := {"anchor": item.anchor, "kind": item.get("kind")}
		if relation.kind in Spatial.INDOOR + ["entrance"] and item.anchor not in buildings:
			continue
		if pickups.has(item.subject) and relation.kind not in Spatial.INDOOR:
			continue
		if subjects[item.subject].recipe.get("placement") == "outside" and relation.kind in Spatial.INDOOR:
			continue
		var floor: int = subjects[item.subject].get("floor", 0)
		var room: String = subjects[item.subject].get("room", "")
		if floor == 0 and item.get("floor", 0) in range(1, Stairs.MAX_FLOORS + 1):
			floor = int(item.floor)
		if relation.kind in Spatial.INDOOR:
			if not room.is_empty():
				relation.kind = room
			if floor > 0:
				relation.floor = floor
		if not result.has(item.subject) and Spatial.valid(relation):
			var source: String = item.subject
			var parent: String = item.anchor
			while result.has(parent) and parent != source:
				parent = result[parent].anchor
			if parent != source:
				result[source] = relation
	return result

func _explicit_cardinal_relations(description: String, anchors: Dictionary, models: Dictionary) -> Dictionary:
	var pattern := RegEx.create_from_string("(*UCP)(?i)\\b(севернее|южнее|западнее|восточнее|к северу от|к югу от|к западу от|к востоку от|north of|south of|west of|east of)\\b")
	var kinds := {"севернее": "north", "южнее": "south", "западнее": "west", "восточнее": "east",
		"к северу от": "north", "к югу от": "south", "к западу от": "west", "к востоку от": "east",
		"north of": "north", "south of": "south", "west of": "west", "east of": "east"}
	var result := {}
	for part in VisualBrief.passages(description):
		var found := pattern.search(part)
		if not found:
			continue
		var subject := _named_reference(part.left(found.get_start()), anchors, models)
		var target := _named_reference(part.substr(found.get_end()), anchors, models)
		if models.has(subject) and not target.is_empty() and subject != target:
			result[subject] = {"anchor": target, "kind": kinds[found.get_string().to_lower()]}
	return result

func _named_reference(source: String, anchors: Dictionary, models: Dictionary) -> String:
	var words := RegEx.create_from_string("(*UCP)\\p{L}{3,}")
	var reference := ""
	var best := 0
	for anchor in anchors:
		var variant := str(models.get(anchor, {}).get("variant", "")).to_lower()
		var name := variant if not variant.is_empty() else str(anchors[anchor]).to_lower()
		var score := 0
		for word in words.search_all(name):
			var key := word.get_string()
			var prefix := key.left(3 if not variant.is_empty() else 4)
			if words.search_all(source.to_lower()).any(func(token): return token.get_string().begins_with(prefix)):
				score += 3 if not variant.is_empty() else 1
		if score > best:
			best = score
			reference = anchor
		elif score == best:
			reference = ""
	return reference

func _model_matches_stage(kind: String, action: String) -> bool:
	if action == "talk":
		return kind in ["creature", "character"]
	return action in ["use", "read"] and kind in ["prop", "furniture"]

func _creature_motion(description: String, subject: String) -> String:
	var clause := description.to_lower()
	for part in VisualBrief.passages(description):
		if part.to_lower().contains(subject.to_lower()):
			clause = part.to_lower()
			break
	if _mentions(clause, ["стату", "неподвиж", "замер", "statue", "motionless"]):
		return "still"
	if _mentions(clause, ["летает", "летают", "летающ", "парит", "парят", "flying", "flies"]):
		return "fly"
	if _mentions(clause, ["плавает", "плавают", "плавающ", "swims", "swimming"]):
		return "swim"
	if _mentions(clause, ["гуляет", "гуляют", "ходит", "ходят", "бегает", "бегают", "walks", "walking", "wanders"]):
		return "walk"
	return "breathe"

func _find_model_stage(subject: String, kind: String, stages: Array, occupied: Dictionary) -> int:
	var words := RegEx.create_from_string("(*UCP)\\p{L}{4,}")
	var name_parts := words.search_all(subject.to_lower())
	var match_index := 0
	for index in stages.size():
		if occupied.has(index + 1) or not _model_matches_stage(kind, stages[index].action):
			continue
		var target := str(stages[index].target).to_lower()
		if not name_parts.any(func(word): return target.contains(word.get_string().left(4))):
			continue
		if match_index > 0:
			return 0
		match_index = index + 1
	return match_index

func _bind_story_objects(world: Dictionary, interior: Dictionary, rules: Dictionary) -> void:
	if not world.has("story") or not world.get("forms") is Array:
		return
	for index in world.story.stages.size():
		var stage: Dictionary = world.story.stages[index]
		if stage.action == "use" and _mentions((stage.target + " " + stage.objective).to_lower(), ["маяк", "lighthouse"]):
			for form in world.forms:
				if form is Dictionary and form.get("shape") == "tower":
					form.beacon_after = index + 1
					break
		if not world.get("story_points") is Array or index >= world.story_points.size() or not world.story_points[index] is Dictionary:
			continue
		var point: Dictionary = world.story_points[index]
		if interior.get("interior") is Dictionary:
			var linked := {}
			for form in world.forms:
				if form is Dictionary and form.get("model", {}).get("interaction") == index + 1:
					linked = form
					break
			var top := int(interior.interior.get("floors", 1))
			var floor := preload("res://scripts/generation/interior_plan.gd").mentioned_floor(stage.location + " " + stage.objective, top)
			if floor == 0 and stage.action == "use" and interior.shape == "tower" and _mentions((stage.target + " " + stage.location + " " + stage.objective).to_lower(), ["маяк", "lighthouse"]):
				floor = top
			var outside: bool = linked.get("model", {}).get("placement") == "outside" or linked.get("relation", {}).get("kind") in Spatial.OUTDOOR
			if floor > 1 and floor <= top and not point.has("floor") and not outside:
				point.floor = floor
				if not linked.is_empty():
					linked.floor = floor
		if stage.action == "read" and rules.get("discovery_room") == "back" and interior.get("interior") is Dictionary and world.get("story_points") is Array and index < world.story_points.size():
			var plan := preload("res://scripts/generation/interior_plan.gd").new(interior)
			var rooms: Array = plan.rooms
			var cell: Vector2i = rooms[0].get_center() if interior.interior.entrance in ["east", "south"] else rooms[-1].get_center()
			point.merge({"x": cell.x, "z": cell.y}, true)

func _plan_visuals(description: String) -> Dictionary:
	var parts := VisualBrief.passages(description)
	var pending: Array[Vector2i] = []
	for begin in range(0, parts.size(), VISUAL_PHRASES_PER_REQUEST):
		pending.append(Vector2i(begin, mini(parts.size(), begin + VISUAL_PHRASES_PER_REQUEST)))
	var brief := {"motifs": [], "story_requested": false}
	while not pending.is_empty():
		var scope: Vector2i = pending.pop_front()
		var partial := scope != Vector2i(0, parts.size())
		last_status = "Выделяем объекты и ландшафт • фразы %d–%d из %d" % [scope.x + 1, scope.y, parts.size()] if partial else "Выделяем объекты и ландшафт из описания"
		var prompt := VisualBrief.prompt(parts, scope)
		var limit := VisualBrief.MAX_REPLY_MOTIFS
		var initial := await _read_visual_reply(prompt, description, parts, scope, limit, MAX_ATTEMPTS)
		if not initial.ok:
			return initial
		var single := scope.y - scope.x == 1
		var saturated: bool = initial.count == limit
		if saturated and not single:
			_split_visual_scope(pending, scope)
			continue
		if saturated:
			limit = DENSE_PHRASE_MOTIFS
			var expanded := await _read_visual_reply(prompt, description, parts, scope, limit, MAX_ATTEMPTS)
			if not expanded.ok:
				return expanded
			VisualBrief.merge_missing(expanded.brief, initial.brief, true)
			initial = expanded
		var review_prompt := prompt + "\nПроверь этот уже найденный список: %s. Верни только пропущенные видимые объекты или явно запрошенные размещения из пронумерованных фраз. Одинаковый объект из другого места считается пропущенным, если в списке есть только одно его размещение. Если готовый силуэт теряет прямо запрошенные части, строение или механические детали, верни объект в категории генерации с этими признаками. Если список полный, верни motifs=[]." % JSON.stringify(initial.brief.motifs)
		var needs_review := saturated or partial
		var review := await _read_visual_reply(review_prompt, description, parts, scope, limit, MAX_ATTEMPTS if needs_review else 1)
		if not review.ok and needs_review:
			return review
		if review.ok and review.count == limit and not single:
			_split_visual_scope(pending, scope)
			continue
		if review.ok and review.count == limit and limit < DENSE_PHRASE_MOTIFS:
			limit = DENSE_PHRASE_MOTIFS
			review = await _read_visual_reply(review_prompt, description, parts, scope, limit, MAX_ATTEMPTS)
			if not review.ok:
				return review
		if review.ok and review.count == limit:
			return {"ok": false, "error": "Модель заполнила весь ответ для фразы %d. Разбейте этот список объектов на несколько предложений." % (scope.x + 1), "attempts": 1}
		if review.ok:
			VisualBrief.merge_missing(initial.brief, review.brief, limit > VisualBrief.MAX_REPLY_MOTIFS or partial)
		brief.motifs.append_array(initial.brief.motifs)
		brief.story_requested = brief.story_requested or initial.brief.story_requested
	VisualBrief.finish(brief, parts)
	if VisualBrief.valid(brief, description):
		return {"ok": true, "brief": brief}
	return {"ok": false, "error": "Модель не смогла связать визуальный план с исходным описанием.", "attempts": MAX_ATTEMPTS}

func _split_visual_scope(pending: Array[Vector2i], scope: Vector2i) -> void:
	var middle := scope.x + (scope.y - scope.x) / 2
	pending.push_front(Vector2i(middle, scope.y))
	pending.push_front(Vector2i(scope.x, middle))

func _read_visual_reply(prompt: String, description: String, parts: PackedStringArray, scope: Vector2i, limit: int, attempts: int) -> Dictionary:
	for attempt in range(1, attempts + 1):
		var response := await _send_request(prompt, {}, {}, VisualBrief.schema(scope, limit))
		if response.ok:
			var parsed := _parse_model_json(response.content)
			if parsed.ok:
				var brief := VisualBrief.bind(parsed.world, parts, scope, limit)
				if VisualBrief.valid(brief, description):
					return {"ok": true, "brief": brief, "count": parsed.world.motifs.size()}
			prompt += "\nДля ссылок используй только номера пронумерованных фраз в текущей части."
		elif attempt == attempts:
			return {"ok": false, "error": response.error, "attempts": attempt}
	return {"ok": false, "error": "Модель не смогла разобрать фразы %d–%d." % [scope.x + 1, scope.y], "attempts": attempts}

func _plan_story(description: String, requirements: Dictionary) -> Dictionary:
	var prompt := """Составь играбельный сюжет на языке запроса. Обычно это 1–3 этапа. Если явно запрошена более длинная цепочка, соблюдай её порядок (до 10 этапов). У каждого этапа есть короткая цель objective, имя или роль target, конкретное место location, действие talk (разговор с персонажем, роботом или говорящим существом), read (запись), use (устройство), collect (сбор предметов) и текст text, который игрок увидит после действия. Все перечисленные предметы для сбора составляют один этап collect, остальные действия идут в порядке запроса. При talk пиши реплику персонажа. Если запрошен выбор финала, добавь разные варианты choice и последствия result в endings. Для окружения, свободного исследования или простого сбора без сюжета оставь stages и endings пустыми. Запрос:
%s""" % description
	var schema = JSON.parse_string(FileAccess.get_file_as_string(STORY_SCHEMA_PATH))
	if not schema is Dictionary:
		return {"ok": false, "error": "Не удалось загрузить схему сюжета.", "attempts": 0}
	var requires_story := RegEx.new()
	requires_story.compile("(*UCP)(?i)(сюжет|\\bистори(?:я|ю|и|ей)\\b|диалог|сестр|поговор|персонаж|головолом|npc|story|dialogue|sister|puzzle)")
	var source := description.to_lower()
	var repeat_conversations := _mentions(source, ["поговори снова", "поговорить снова", "разговор повторно", "поговори дважды", "talk again", "talk twice"])
	var story_requested := requires_story.search(description) != null and "без сюжета" not in source and "no story" not in source
	var seeks_sister := ("сестр" in source or "sister" in source) and ("ищ" in source or "най" in source or "поиск" in source or "find" in source or "search" in source)
	var single_ending := _mentions(source, ["финал однозначный", "однозначный финал", "одна концовка", "без выбора финала", "single ending"])
	var wants_endings := not single_ending and ("финал" in source or "концовк" in source or "ending" in source) and ("решит" in source or "выбор" in source or "выб" in source or "choice" in source or "choose" in source)
	var requested_actions := StoryPlan.requested_actions(description)
	var exact_actions := not requested_actions.is_empty() and requested_actions.size() <= 10 and not repeat_conversations and not seeks_sister and not StoryPlan.allows_additional_actions(description)
	prompt += "\nСоблюдай заданный порядок действий. Для read target — записка, письмо или журнал. Для use target — устройство, которое игрок трогает. Для talk target — собеседник, а text — ответ собеседника игроку. Если пользователь указал конкретный факт для развязки, произнеси его в финальной реплике."
	if exact_actions:
		prompt += "\nВерни ровно %d этапов: %s. Поиск собеседника и подход к нему — часть разговора, а не отдельный этап." % [requested_actions.size(), ", ".join(requested_actions)]
	elif not requested_actions.is_empty():
		prompt += "\nДействия из запроса должны идти в следующем порядке: %s." % ", ".join(requested_actions)
	var no_switches := ("никаких переключателей" in source or "без переключателей" in source) and not _mentions(source, ["включи", "нажми", "активируй", "используй"])
	var pickup := RegEx.create_from_string("(*UCP)(?i)\\b(?:собер\\p{L}*|собир\\p{L}*|собрать|подбер\\p{L}*|подбира\\p{L}*|(?:найди|найти)\\s+(?:\\p{L}+\\s+){0,2}(?:ключ\\p{L}*|артефакт\\p{L}*|предмет\\p{L}*)|collect\\p{L}*|pick\\s+up)\\b")
	var collects: bool = requirements.get("collectible_count", 0) > 0 or pickup.search(source) != null
	if no_switches:
		schema.properties.stages.items.properties.action.enum = ["talk", "read", "collect"]
		prompt += "\nНе добавляй этапы use: в этом запросе только разговоры и чтение."
	if not collects:
		schema.properties.stages.items.properties.action.enum.erase("collect")
		prompt += "\nДобавление и размещение предметов в декорациях — часть карты. Этап сбора не запрошен."
	if requirements.get("gate", false):
		prompt += "\nРычаг сам физически открывает запрошенные ворота. Пусть этот эффект происходит в этапе use с рычагом. После него ворота остаются открытыми. Не добавляй новые блокировки, блокираторы или отдельный этап разблокировки того же прохода."
	if wants_endings:
		schema.properties.endings.minItems = 2
		schema.required = ["endings", "stages"]
		prompt += "\nСначала заполни endings. Для каждого из перечисленных пользователем вариантов финала запиши отдельную кнопку choice и её последствие result."
	elif single_ending:
		schema.properties.endings.maxItems = 0
		prompt += "\nОставь endings пустым. Расскажи, чем всё закончилось, в тексте последнего этапа."
	if seeks_sister:
		prompt += "\nОбязательный этап — личная встреча с сестрой. Добавь talk, явно напиши «сестра» в target рядом с именем и дай реплику от её лица. Поставь встречу перед развязкой."
	if story_requested or requested_actions.any(func(action): return action != "collect"):
		schema.properties.stages.minItems = 1
	if exact_actions:
		var stages: Dictionary = schema.properties.stages
		stages.minItems = requested_actions.size()
		stages.maxItems = requested_actions.size()
		var action_field: Dictionary = stages.items.properties.action
		action_field.enum = action_field.enum.filter(func(action): return action in requested_actions)
	for attempt in range(1, MAX_ATTEMPTS + 1):
		last_status = "Планируем сюжет • попытка %d" % attempt
		var response := await _send_request(prompt, {}, {}, _restore_schema_integers(schema))
		if response.ok:
			var parsed := _parse_model_json(response.content)
			if parsed.ok and StoryPlan.is_valid(parsed.world) and (not story_requested or not parsed.world.stages.is_empty()):
				if not collects:
					parsed.world.stages = parsed.world.stages.filter(func(stage): return stage.action != "collect")
				if single_ending:
					parsed.world.endings = []
				if not repeat_conversations and requested_actions.count("talk") < 2:
					StoryPlan.combine_consecutive_conversations(parsed.world)
				if no_switches:
					parsed.world.stages = parsed.world.stages.filter(func(stage): return stage.action != "use")
				if requirements.get("gate", false):
					WorldRequirements.collapse_gate_actions(parsed.world)
				if exact_actions and not StoryPlan.apply_requested_order(parsed.world, requested_actions):
					prompt += "\nВерни именно эти шаги в этом порядке: %s." % ", ".join(requested_actions)
					continue
				var has_encounter: bool = parsed.world.stages.any(func(stage): return stage.action == "talk" and ("сестр" in stage.target.to_lower() or "sister" in stage.target.to_lower()))
				if (not story_requested or not parsed.world.stages.is_empty()) and (not seeks_sister or has_encounter) and (not wants_endings or parsed.world.endings.size() >= 2):
					return {"ok": true, "story": parsed.world}
				if seeks_sister and not has_encounter:
					prompt += "\nДобавь самостоятельный разговор с сестрой как отдельный сюжетный этап."
				if wants_endings and parsed.world.endings.size() < 2:
					prompt += "\nЗаполни массив endings вариантами с разными последствиями."
			prompt += "\nПроверь заполнение всех полей и длину реплик. Верни полный исправленный JSON."
		elif attempt == MAX_ATTEMPTS:
			return {"ok": false, "error": response.error, "attempts": attempt}
	return {"ok": false, "error": "Модель не смогла составить план сюжета.", "attempts": MAX_ATTEMPTS}

func _send_request(prompt: String, options: Dictionary, story: Dictionary = {}, override_schema: Dictionary = {}) -> Dictionary:
	var local_ollama := _uses_ollama_chat()
	var messages := [
		{"role": "system", "content": "You are a secure game-level planner. Output one JSON object only. Never output code, URLs, or file paths."},
		{"role": "user", "content": prompt}
	]
	var body := {"model": model, "messages": messages}
	var schema := _local_world_schema() if override_schema.is_empty() else override_schema
	if schema.is_empty():
		return {"ok": false, "error": "Не удалось загрузить JSON-схему мира."}
	if options.has("dimensions"):
		var dimensions: Vector2i = options.dimensions
		schema.properties.map.properties.width = {"const": dimensions.x}
		schema.properties.map.properties.depth = {"const": dimensions.y}
		if options.has("cell_size"):
			schema.properties.map.properties.cell_size = {"const": options.cell_size}
	elif options.get("requirements", {}).get("opposite_ends", false):
		for axis in ["width", "depth"]:
			schema.properties.map.properties[axis].minimum = 8
	if not story.is_empty():
		var count: int = story.stages.size()
		schema.required.append("story_points")
		var minimum_forms := maxi(4, count)
		schema.properties.forms.minItems = minimum_forms
		var extra_forms: int = {"low": 2, "medium": 5, "high": 12}.get(str(options.get("density", "medium")), 5)
		schema.properties.forms.maxItems = minimum_forms + extra_forms
		schema.properties.story_points = {
			"type": "array", "minItems": count, "maxItems": count,
			"items": schema.properties.player_start.duplicate(true)
		}
		if story.stages.any(func(stage): return stage.action == "collect"):
			schema.properties.collectibles.minItems = 1
		else:
			schema.properties.collectibles.maxItems = 0
		if not options.get("requirements", {}).get("exit", false):
			schema.properties.exit = {"type": "null"}
	if override_schema.is_empty():
		schema.properties.environment.required.append("ground_material")
		WorldRequirements.adjust_schema(schema, options.get("requirements", {}), not story.is_empty())
		var form_fields: Dictionary = schema.properties.forms.items.properties
		form_fields.erase("animal_action")
		if options.has("dimensions"):
			var bounds: Vector2i = options.dimensions
			form_fields.x.maximum = bounds.x - 1
			form_fields.z.maximum = bounds.y - 1
			form_fields.w.maximum = bounds.x
			form_fields.d.maximum = bounds.y
		if options.has("allowed_shapes"):
			form_fields.shape.enum = form_fields.shape.enum.filter(func(shape): return shape in options.allowed_shapes)
		if not options.get("require_interior", false) and not options.get("requirements", {}).get("automatic_interiors", false):
			form_fields.interior = {"type": "null"}
		VisualBrief.group_schema(schema, options.get("visual_groups", {}), options.get("visual_brief", {}).get("motifs", []), options.get("requirements", {}).get("accessible_groups", {}))
		ModelPlacement.adjust_schema(schema, options.get("models", {}), not options.get("visual_groups", {}).is_empty())
		ModelPlacement.adjust_pickup_schema(schema, options.get("pickups", {}))
		WorldAssets.adjust_schema(schema, options)
		if options.get("require_discovery", false):
			schema.properties.discoveries.minItems = 1
		else:
			schema.properties.discoveries.maxItems = 0
	if local_ollama:
		body.stream = false
		body.think = false
		body.format = schema
		var geometry: bool = override_schema.get("properties", {}).has("parts")
		body.options = {"temperature": 0.45 if geometry or options.get("require_interior", false) else 0.72, "num_ctx": 8192, "num_predict": 3200 if geometry else 4600}
	elif api_url.trim_suffix("/") in ["http://localhost:11434/v1/chat/completions", "http://127.0.0.1:11434/v1/chat/completions"]:
		body.response_format = {"type": "json_schema", "json_schema": {"name": "game_plan", "schema": schema}}
		body.reasoning_effort = "none"
	else:
		messages[0].content += "\nReturn JSON conforming to this schema: " + JSON.stringify(schema)
		body.temperature = 0.65
		body.response_format = {"type": "json_object"}

	var request := HTTPRequest.new()
	request.timeout = 180.0
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if not api_key.is_empty():
		headers.append("Authorization: Bearer %s" % api_key)
	var start_error := request.request(api_url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if start_error != OK:
		request.queue_free()
		return {"ok": false, "error": "Не удалось начать API-запрос: %s" % error_string(start_error)}
	var completed: Array = await request.request_completed
	request.queue_free()
	var result_code := int(completed[0])
	var http_code := int(completed[1])
	var raw_body: PackedByteArray = completed[3]
	if result_code != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "Сетевая ошибка LLM API (код %d)." % result_code}
	var text := raw_body.get_string_from_utf8()
	if http_code < 200 or http_code >= 300:
		return {"ok": false, "error": "LLM API ответил HTTP %d: %s" % [http_code, text.left(300)]}
	var envelope = JSON.parse_string(text)
	if typeof(envelope) != TYPE_DICTIONARY:
		return {"ok": false, "error": "LLM API вернул не JSON-ответ."}
	var content := _response_content(envelope, local_ollama)
	if content.strip_edges().is_empty():
		return {"ok": false, "error": "В ответе LLM API нет текстового JSON-содержимого."}
	return {"ok": true, "content": content}

func _response_content(envelope: Dictionary, local_ollama: bool) -> String:
	var message = envelope.get("message") if local_ollama else null
	var choices = envelope.get("choices")
	if not message is Dictionary and choices is Array and not choices.is_empty() and choices[0] is Dictionary:
		message = choices[0].get("message")
	if message is Dictionary and message.get("content") is String:
		return message.content
	if envelope.get("output_text") is String:
		return envelope.output_text
	return JSON.stringify(envelope) if envelope.has("schema_version") else ""

func _local_world_schema() -> Dictionary:
	var schema = JSON.parse_string(FileAccess.get_file_as_string(WORLD_SCHEMA_PATH))
	return _restore_schema_integers(schema) if schema is Dictionary else {}

# Godot parses JSON numbers as floats, including schema limits that Ollama requires as integers.
func _restore_schema_integers(value: Variant) -> Variant:
	if value is Dictionary:
		for key in value:
			value[key] = _restore_schema_integers(value[key])
	elif value is Array:
		for index in value.size():
			value[index] = _restore_schema_integers(value[index])
	elif value is float and value == floorf(value):
		return int(value)
	return value

func _parse_model_json(content: String) -> Dictionary:
	var clean := content.strip_edges()
	if clean.begins_with("```"):
		clean = clean.trim_prefix("```json").trim_prefix("```").trim_suffix("```").strip_edges()
	var first := clean.find("{")
	var last := clean.rfind("}")
	if first < 0 or last <= first:
		return {"ok": false, "error": "Ответ модели не содержит JSON-объект."}
	clean = clean.substr(first, last - first + 1)
	var parser := JSON.new()
	if parser.parse(clean) != OK or not parser.data is Dictionary:
		return {"ok": false, "error": "Ответ модели содержит повреждённый JSON."}
	return {"ok": true, "world": parser.data}

func _build_prompt(description: String, options: Dictionary, correction: String, previous: String) -> String:
	var size: String = {"small": "12–18", "medium": "18–28", "large": "64 или больше"}.get(str(options.get("size", "medium")), "18–28")
	if options.has("dimensions"):
		var dimensions: Vector2i = options.dimensions
		size = "%d × %d" % [dimensions.x, dimensions.y]
	var density: String = {"low": "8–16", "medium": "12–24", "high": "20–40"}.get(str(options.get("density", "medium")), "12–24")
	var prompt := """Спроектируй уникальное 3D-пространство от первого лица по описанию: %s
Верни компактный JSON версии 2.0 в одну строку. Назови мир на языке запроса.
map: выбери width и depth исходя из планировки, ориентир %s клеток. Явные размеры из описания имеют приоритет над ориентиром, cell_size 2–4 метра. Координаты x,z целые, с нуля, внутри карты.
environment: ground, sky, light — цвета #RRGGBB; fog 0–0.04, sun 0.15–1.8. ground_material — forest для лесной подстилки, sand для песка, snow для снега, terrain для обычной каменистой почвы. Выбери по описанию, сохрани запрошенный цвет ground. Для заданного времени дня добавь time (day/dawn/dusk/night). Пусть цвета и свет выражают атмосферу описанного места. Удерживай важные ориентиры видимыми с маршрута; плотный туман используй, когда его просит описание.
forms: примерно %s форм. Каждая форма задаёт shape, левый верхний угол x,z и размеры w,d в клетках, высоту h в метрах (0.02–24), основание y (0–24), цвет #RRGGBB, препятствие solid и материал surface (stone/wood/metal/water/matte/lava). x+w <= width, z+d <= depth. Выбирай силуэты и материалы по исходному описанию. Свободно сочетай примитивы на общей опоре для сложных объектов. Используй разные позиции для отдельных объектов, оставляй место для обзора и прохода. Дорожки и жидкости тонкие, solid=false. Обозначай указанные цвета самих объектов полем color.
Сохрани заданное в описании взаимное расположение мест и число явно перечисленных объектов. Подбери пропорции карты под маршрут: для вытянутого маршрута сделай одну ось длиннее другой. Если указаны стороны света, север — меньшие z, запад — меньшие x.
player_start: {x,z} в свободном месте. exit: точка {x,z,color}, если есть цель добраться до выхода, или null для свободного исследования без выхода. Если описание просит выбраться, добавь выход. Предметы и выход находятся в свободных клетках, отдельно друг от друга; каждый достижим от старта. Для сложных маршрутов учитывай пожелания из описания и параметр сложности %s."""
	prompt = prompt % [description, size, density, str(options.get("difficulty", "normal"))]
	var requirements: Dictionary = options.get("requirements", {})
	var pickup_groups: Dictionary = options.get("pickups", {})
	if pickup_groups.is_empty():
		prompt += "\ncollectibles: от 0 до 8 точек {x,z,color}, используй только если пользователь просит собирать предметы. Для свободной прогулки оставь collectibles=[]."
	else:
		var targets := {}
		for id in pickup_groups:
			targets[id] = {"subject": pickup_groups[id].recipe.name, "count": pickup_groups[id].minimum}
			var relation: Dictionary = options.get("relations", {}).get(id, {})
			if not relation.is_empty():
				targets[id].relation = relation
			if pickup_groups[id].get("floor", 0) > 0:
				targets[id].floor = pickup_groups[id].floor
		prompt += "\nВ collectibles укажи объект с отдельными массивами координат {x,z} для этих собираемых предметов: %s. Каждый массив должен содержать указанное число точек. Не повторяй предметы сбора в forms и model_positions. Учитывай указанные здание, комнату и этаж; в самих точках оставь только x и z." % JSON.stringify(targets)
	if options.has("visual_brief"):
		prompt += "\nВизуальные элементы из исходного запроса: " + JSON.stringify(options.visual_brief.motifs)
		prompt += "\nРазрешённые силуэты: " + ", ".join(options.allowed_shapes) + ". У каждого указанного элемента должен быть видимый силуэт. Ориентируй старт на основной вид."
		if not options.get("visual_groups", {}).is_empty():
			prompt += "\nВ JSON поле forms — объект с отдельным массивом размещений для каждого указанного типа: %s. Ключ массива задаёт силуэт. Распредели экземпляры по разным свободным клеткам, не повторяй координаты. В details можно добавить остальные детали композиции." % JSON.stringify(options.visual_groups)
		if options.visual_groups.get("tree", 0) > 24 or options.visual_groups.get("pine", 0) > 24:
			prompt += "\nДля группы из более чем 24 деревьев задай 4–8 образцов размером 1×1 клетку. Остальные деревья расставит генератор вокруг твоей планировки, сохраняя маршруты."
		if "island_sea" in options.allowed_shapes:
			prompt += "\nОдна форма island_sea с surface=water задаёт море вокруг всей карты. Размести скалы, ориентиры и игрока на острове. Для этого моря не нужны дополнительные плоскости."
		if requirements.get("beach", false):
			prompt += "\nПляж: широкая вода у одного края карты и сухой песчаный берег. Старт игрока и наземные животные на сухом песке рядом с водой. Для каждого краба укажи отдельный crab; панцирь, клешни и лапы уже есть в его модели."
		if "pyramid" in options.allowed_shapes:
			prompt += "\nПирамиду задай одной формой pyramid. Сборщик построит четыре наклонные каменные грани и, если указан interior, прорежет вход в нужной грани. Основание обычно квадратное; не добавляй коробку или конус поверх пирамиды."
		if "castle" in options.allowed_shapes:
			prompt += "\nДля замка или крепости используй castle: зубчатые стены и угловые башни создаются в пределах её основания."
		var instructions := []
		for id in options.get("models", {}):
			var model: Dictionary = options.models[id].recipe
			var group: Dictionary = options.models[id]
			var instruction := {"id": id, "subject": model.name, "kind": model.kind, "placement": model.placement,
				"size_m": model.size, "interaction": model.interaction, "floor": group.get("floor", 0)}
			if not group.get("site", "").is_empty():
				instruction.site = group.site
			instructions.append(instruction)
		if not instructions.is_empty():
			prompt += "\nЗарезервируй места для объектов в model_positions. Их геометрия будет создана после проверки схемы: " + JSON.stringify(instructions)
			prompt += "\nКаждый ключ mN содержит позиции {x,z,heading}. Для structure добавь w,d клеток, для enterable — entrance и layout. inside означает свободную клетку внутри комнаты, outside — снаружи, на подходящем грунте. Если interaction больше 0, первая позиция должна совпадать с точкой этого этапа. Объекты mN не дублируй в forms: они будут добавлены по model_positions."
			prompt += "\nГабариты size_m предварительные. Для крупного предмета, животного или формы ландшафта добавь w,d в клетках по масштабу из описания. Оставь место под всё основание."
			prompt += "\nДля объектов внутри подбери клетку на указанном этаже (floor). Оставь лестничный проём и площадки свободными."
			prompt += "\nДля здания с несколькими комнатами используй layout=custom и splits: [{room,axis,at,gap}]. Начни с room=0 и раздели его перегородкой поперёк оси x или z на доле at. gap задаёт долю проёма по другой оси. Новая часть получает следующий номер. Два разделения дают три комнаты. Оставь место под всё здание и подход снаружи."
			if not options.get("relations", {}).is_empty():
				prompt += "\nОбязательные связи между размещениями (север — меньший z, запад — меньший x): " + JSON.stringify(options.relations)
				prompt += " Для front_room и back_room у ориентира должно быть минимум две комнаты. Для room_N нужно не меньше N комнат. Оставь незанятый подход к входу. Ориентир shape/тип размещается в forms."
	if not requirements.is_empty():
		prompt += "\nТочные ограничения из описания: " + JSON.stringify(requirements)
	if not requirements.get("story", true):
		prompt += "\nВ мире нет сюжета. Соблюдай указания описания о сборе предметов и выходе."
	if options.get("require_interior", false):
		prompt += "\nДля доступного здания (building, station, market, greenhouse, observatory) добавь interior {entrance,layout,furnishing} в объект формы. entrance: south (+z), west (-x), north (-z), east (+x). Вход в центре выбранной стены; оставь перед ним свободную клетку снаружи. Форма solid=true, ширина и глубина минимум 3 клетки, h минимум 2.65 м. layout=hall — один зал, layout=rooms — две комнаты с проходом посередине, для двух комнат нужно минимум 5 клеток в направлении от входа. furnishing: hall, archive, workshop, storage, living, bedroom, kitchen. Используй интерьеры там, где по описанию игрок входит или ищет цель. Отдельные внешние формы и мебель не должны перекрывать проходы. У остальных форм interior=null. Если указан уличный старт, помести его за пределами здания напротив входа. Отведи зданию только часть карты, оставь площадь и улицы свободными. При необходимости изобрази площадь тонкой формой solid=false."
		prompt += "\nЗаполни interior у запрошенного доступного сооружения, сохранив его тип. У здания без специальной формы используй building для доступной камеры. Стены и мебель комнаты расставит сборщик."
		if requirements.has("accessible_groups"):
			prompt += "\nДля каждого из указанных зданий подготовь отдельный доступный интерьер и свободный подход. Обязательное количество и материал по типам: %s." % JSON.stringify(requirements.accessible_groups)
	for feature in options.get("requirements", {}).get("features", []):
		prompt += "\nНужны формы %s (%s) в количестве не меньше %d; h не меньше %.2f м." % [feature.shape, feature.surface, feature.count, feature.minimum_height]
	if options.get("requirements", {}).get("opposite_ends", false):
		prompt += "\nРасположи вдоль длинной оси две протяжённые каменные стены с проходимым каньоном посередине. Старт и выход — у разных концов этой оси."
		if not options.has("dimensions"):
			prompt += " По короткой оси нужно хотя бы 8 клеток, чтобы хватило места для стен и пути."
	if options.get("requirements", {}).get("gate", false):
		prompt += "\nПервое доступное каменное здание должно иметь закрываемый вход со двора. Перед воротами размести отдельный рычаг и все предшествующие сюжетные точки. Следующую сюжетную точку размести внутри здания, за входом. Укажи interior.gate_after как номер этапа с рычагом, начиная с 1."
	var rules: Dictionary = options.get("requirements", {})
	if rules.get("automatic_interiors", false):
		prompt += "\nУ домов, станций, рынков и башен, которые присутствуют в мире, укажи доступный interior, соответствующий назначению. Для многоэтажного здания укажи interior.floors (1–8) и interior.stairs (straight или spiral). Для разных назначений этажей используй interior.floor_furnishings по порядку снизу вверх. Для цели на верхнем этаже заполни floor и помести её внутри нужного здания."
	if rules.get("open_shaft", false):
		prompt += "\nУ башни с открытой винтовой лестницей оставь цели на первом и последнем этажах. Между ними будет только подъём."
	if int(rules.get("floors", 1)) > 1:
		var floors := int(rules.floors)
		var style: String = rules.get("stairs", "spiral" if rules.get("landmark") == "tower" else "straight")
		prompt += "\nУ нужного здания задай interior.floors=%d, interior.stairs=%s и h не меньше %.2f м. Ширина и глубина от %d клеток. Сборщик создаст перекрытия и лестницу." % [floors, style, Stairs.level_height(floors + 1), Stairs.minimum_extent({"interior": {"layout": rules.get("layout", "hall"), "stairs": style}})]
	if options.get("require_discovery", false):
		prompt += "\ndiscoveries: до 6 необязательных находок {x,z,title,text,room}. room=front для ближней ко входу комнаты, back для дальней, any для свободного выбора. Клади их внутрь комнат, минимум через клетку от границы здания, не в перегородку. Пиши название до 42 символов и текст до 230 символов по описанию. Сюжетные точки и collectibles тоже могут лежать в комнатах; для находки и сюжетной точки используй разные клетки."
		prompt += "\nДобавь запрошенную находку в discoveries с координатами внутри комнаты."
	else:
		prompt += "\nМассив discoveries оставь пустым. Записи, нужные для сюжетных действий, размещаются через story_points."
	if not correction.is_empty():
		prompt += "\nИсправь предыдущий план: %s\n%s" % [correction, previous.left(9000)]
	return prompt
