class_name LLMWorldService
extends Node

const MAX_ATTEMPTS := 3
const STORY_SCHEMA_PATH := "res://data/schemas/story_schema.json"
const StoryPlan := preload("res://scripts/generation/story_plan.gd")
const WORLD_SCHEMA_PATH := "res://data/schemas/generated_world_schema.json"

var api_url := ""
var api_key := ""
var model := ""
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
	if model.is_empty():
		model = "gpt-4o-mini"
	last_status = "Готово" if is_configured() else "API не настроен — доступен честный офлайн-режим"

func is_configured() -> bool:
	return api_url.begins_with("https://") or api_url.begins_with("http://127.0.0.1") or api_url.begins_with("http://localhost")

func uses_generated_geometry() -> bool:
	return api_url in ["http://127.0.0.1:11434/api/chat", "http://localhost:11434/api/chat"]

func generate_world(description: String, options: Dictionary) -> Dictionary:
	if not is_configured():
		return {"ok": false, "error": "LLM API не настроен. Укажите AI_WORLD_API_URL и при необходимости AI_WORLD_API_KEY.", "attempts": 0}
	var story: Dictionary = {}
	if uses_generated_geometry():
		var result := await _plan_story(description)
		if not result.ok:
			return result
		if not result.story.stages.is_empty():
			story = result.story
	var correction := ""
	var previous := ""
	for attempt in range(1, MAX_ATTEMPTS + 1):
		last_status = "Генерируем планировку • попытка %d/%d" % [attempt, MAX_ATTEMPTS]
		var prompt := _build_prompt(description, options, correction, previous)
		if not story.is_empty():
			var locations: Array = story.stages.map(func(stage): return stage.location)
			prompt += "\nСюжет уже спланирован. Размести по одной точке story_points {x,z} для этих мест в указанном порядке: %s. Расположи районы в разных частях карты и свяжи их улицами. Добавь возле каждой точки узнаваемый ориентир и оставь свободный маршрут к ней. Используй дополнительную геометрию для улиц, площадей и второстепенных зданий. collectibles пустой, exit null." % JSON.stringify(locations)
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
		if not story.is_empty():
			parsed.world.story = story
		var validation := GeneratedWorldPlan.prepare(parsed.world) if uses_generated_geometry() else WorldValidator.validate(parsed.world)
		if validation.valid and options.has("dimensions"):
			var dimensions: Vector2i = options.dimensions
			if int(parsed.world.map.width) != dimensions.x or int(parsed.world.map.depth) != dimensions.y:
				validation = {"valid": false, "errors": ["Установи размер карты %d × %d." % [dimensions.x, dimensions.y]]}
		if validation.valid:
			last_status = "JSON получен и проверен"
			return {"ok": true, "world": parsed.world, "attempts": attempt}
		correction = "Исправь ошибки валидатора:\n- " + "\n- ".join(validation.errors)
		AppLogger.warning("Ошибка в плане мира " + correction.left(400))
		previous = JSON.stringify(parsed.world)
	return {"ok": false, "error": "Модель не смогла вернуть корректный и проходимый уровень за %d попытки. %s" % [MAX_ATTEMPTS, correction.left(320)], "attempts": MAX_ATTEMPTS}

func _plan_story(description: String) -> Dictionary:
	var prompt := """Экстрагируй из запроса пользователя играбельный сюжет на языке запроса. Для истории создай от 2 до 10 этапов в нужном порядке. У каждого этапа есть короткая цель objective, имя или роль target, конкретное место location, действие talk (человек), read (запись), use (устройство) и текст text, который игрок увидит при действии. Для text пиши одну или две короткие фразы. При talk пиши прямую реплику персонажа. Реплики, механизмы, улики и финал должны вытекать из запроса. Если требуется найти человека или поговорить с ним, обязательно создай этап talk с этим человеком и его репликой. Указывай роль персонажа рядом с именем, если роль задана пользователем. Если запрошен выбор финала, добавь разные варианты choice и последствия result в endings. Для запроса, который описывает только окружение, свободное исследование или сбор предметов, верни пустые stages и endings. Запрос:
%s""" % description
	var schema = JSON.parse_string(FileAccess.get_file_as_string(STORY_SCHEMA_PATH))
	if not schema is Dictionary:
		return {"ok": false, "error": "Не удалось загрузить схему сюжета.", "attempts": 0}
	var requires_story := RegEx.new()
	requires_story.compile("(?i)(сюжет|диалог|сестр|поговор|персонаж|головолом|npc|story|dialogue|sister|puzzle)")
	var source := description.to_lower()
	var story_requested := requires_story.search(description) != null and "без сюжета" not in source and "no story" not in source
	var seeks_sister := ("сестр" in source or "sister" in source) and ("ищ" in source or "най" in source or "поиск" in source or "find" in source or "search" in source)
	var wants_endings := ("финал" in source or "концовк" in source or "ending" in source) and ("решит" in source or "выбор" in source or "выб" in source or "choice" in source or "choose" in source)
	if wants_endings:
		schema.properties.endings.minItems = 2
		schema.required = ["endings", "stages"]
		prompt += "\nСначала заполни endings. Для каждого из перечисленных пользователем вариантов финала запиши отдельную кнопку choice и её последствие result."
	if seeks_sister:
		prompt += "\nОбязательный этап — личная встреча с сестрой. Добавь talk, явно напиши «сестра» в target рядом с именем и дай реплику от её лица. Поставь встречу перед развязкой."
	if story_requested:
		schema.properties.stages.minItems = 1
	for attempt in range(1, MAX_ATTEMPTS + 1):
		last_status = "Планируем сюжет • попытка %d" % attempt
		var response := await _send_request(prompt, {}, {}, _restore_schema_integers(schema))
		if response.ok:
			var parsed := _parse_model_json(response.content)
			if parsed.ok and StoryPlan.is_valid(parsed.world) and (not story_requested or not parsed.world.stages.is_empty()):
				var has_encounter: bool = parsed.world.stages.any(func(stage): return stage.action == "talk" and ("сестр" in stage.target.to_lower() or "sister" in stage.target.to_lower()))
				if (not seeks_sister or has_encounter) and (not wants_endings or parsed.world.endings.size() >= 2):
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
	var local_ollama := uses_generated_geometry()
	var messages := [
		{"role": "system", "content": "You are a secure game-level planner. Output one JSON object only. Never output code, URLs, or file paths."},
		{"role": "user", "content": prompt}
	]
	var body := {"model": model, "messages": messages}
	if local_ollama:
		var schema := _local_world_schema() if override_schema.is_empty() else override_schema
		if schema.is_empty():
			return {"ok": false, "error": "Не удалось загрузить JSON-схему мира."}
		body.stream = false
		body.think = false
		if options.has("dimensions"):
			var dimensions: Vector2i = options.dimensions
			schema.properties.map.properties.width = {"const": dimensions.x}
			schema.properties.map.properties.depth = {"const": dimensions.y}
		if not story.is_empty():
			var count: int = story.stages.size()
			schema.required.append("story_points")
			var minimum_forms := maxi(8, count * 2)
			schema.properties.forms.minItems = minimum_forms
			var extra_forms: int = {"low": 2, "medium": 5, "high": 12}.get(str(options.get("density", "medium")), 5)
			schema.properties.forms.maxItems = minimum_forms + extra_forms
			schema.properties.story_points = {
				"type": "array", "minItems": count, "maxItems": count,
				"items": schema.properties.player_start
			}
			schema.properties.collectibles = {"type": "array", "maxItems": 0}
			schema.properties.exit = {"type": "null"}
		body.format = schema
		body.options = {"temperature": 0.72, "num_ctx": 8192, "num_predict": 4600}
	else:
		body.temperature = 0.65
		body.response_format = {"type": "json_object"}

	var request := HTTPRequest.new()
	request.timeout = 180.0 if local_ollama else 35.0
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if not local_ollama and not api_key.is_empty():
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
	var content := ""
	if local_ollama and envelope.get("message") is Dictionary:
		content = str(envelope.message.get("content", ""))
	elif envelope.has("choices") and envelope.choices is Array and not envelope.choices.is_empty():
		content = str(envelope.choices[0].get("message", {}).get("content", ""))
	elif envelope.has("output_text"):
		content = str(envelope.output_text)
	elif envelope.has("schema_version"):
		content = JSON.stringify(envelope)
	if content.is_empty():
		return {"ok": false, "error": "В ответе LLM API нет текстового JSON-содержимого."}
	return {"ok": true, "content": content}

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
	if uses_generated_geometry():
		return _build_generated_prompt(description, options, correction, previous)
	var theme_ids := ResourceCatalog.THEMES
	var object_ids := ResourceCatalog.ids_for("object")
	var collectible_ids := ResourceCatalog.ids_for("collectible")
	var exit_ids := ResourceCatalog.ids_for("exit")
	var prompt := """Создай проходимый уровень для 3D-игры по описанию пользователя.
Описание: %s
Параметры интерфейса: %s

Верни ТОЛЬКО JSON schema_version 1.0 со строгими полями:
schema_version, world_name, theme_id, seed, map{width,depth,cell_size}, environment{floor_id,sky_id,lighting_id}, player_start{cell_x,cell_z}, objects[], collectibles[ровно 3], exit.
Каждый элемент objects/collectibles и exit: resource_id, cell_x, cell_z, rotation.
Допустимые theme_id: %s
Допустимые object resource_id: %s
Допустимые collectible resource_id: %s
Допустимые exit resource_id: %s
floor_id: %s; sky_id: %s; lighting_id: %s
width/depth: от 12 клеток; cell_size: 2.0..4.0; rotation: 0/90/180/270; objects: максимум 140.
Координаты целые и в границах. Не пересекай объекты. Оставь непрерывные проходы шириной минимум одну клетку от старта ко всем предметам и выходу.
Никаких путей к файлам, кода, markdown или дополнительных полей.""" % [description, JSON.stringify(options), JSON.stringify(theme_ids), JSON.stringify(object_ids), JSON.stringify(collectible_ids), JSON.stringify(exit_ids), JSON.stringify(ResourceCatalog.data().get("floors", [])), JSON.stringify(ResourceCatalog.data().get("skies", [])), JSON.stringify(ResourceCatalog.data().get("lighting", []))]
	if options.has("dimensions"):
		var dimensions: Vector2i = options.dimensions
		prompt += "\nТочные размеры: width=%d, depth=%d." % [dimensions.x, dimensions.y]
	if not correction.is_empty():
		prompt += "\n\nПРЕДЫДУЩИЙ ОТВЕТ НЕКОРРЕКТЕН. %s" % correction
	if not previous.is_empty():
		prompt += "\nПредыдущий ответ для исправления:\n%s" % previous
	return prompt

func _build_generated_prompt(description: String, options: Dictionary, correction: String, previous: String) -> String:
	var size: String = {"small": "12–18", "medium": "18–28", "large": "64 или больше"}.get(str(options.get("size", "medium")), "18–28")
	if options.has("dimensions"):
		var dimensions: Vector2i = options.dimensions
		size = "%d × %d" % [dimensions.x, dimensions.y]
	var density: String = {"low": "8–16", "medium": "12–24", "high": "20–40"}.get(str(options.get("density", "medium")), "12–24")
	var prompt := """Спроектируй уникальное 3D-пространство от первого лица по описанию: %s
Верни компактный JSON версии 2.0 в одну строку. Назови мир на языке запроса.
map: выбери width и depth исходя из планировки, ориентир %s клеток. Явные размеры из описания имеют приоритет над ориентиром, cell_size 2–4 метра. Координаты x,z целые, с нуля, внутри карты.
environment: ground, sky, light — цвета #RRGGBB; fog 0–0.04, sun 0.15–1.8. Пусть цвета и свет выражают атмосферу описанного места.
forms: примерно %s форм. Каждая форма: shape (box/cylinder/cone/sphere/building/station/market/greenhouse/observatory), x,z — минимальный угол, w,d — ширина и глубина в клетках, h — высота 0.02–24 метра, y — основание над землёй 0–24 метра, color #RRGGBB, solid — есть ли физическое препятствие, surface — материал stone/wood/metal/water/matte. x+w <= width, z+d <= depth. Визуальную композицию можно собирать из нескольких форм с общей опорой на разной высоте. Для дорожек и воды используй тонкие формы с solid=false. Для вокзала, рынка, оранжереи и обсерватории используй специальные формы station, market, greenhouse и observatory. Они уже включают архитектурные детали. Ставь здания, стены и воду на землю (y=0), а детали выше земли только на опору. Помещай старт и сюжетные точки возле входов, оставляй улицы и проходы.
Сначала придумай планировку и основные ориентиры, затем расположи формы так, чтобы их силуэты и размеры передавали места из описания. Стены, площади, дорожки и здания задавай крупными связанными формами. Цвета, размеры, ритм и положение объектов зависят от описания.
Сохрани заданное в описании взаимное расположение мест и число явно перечисленных объектов. Подбери пропорции карты под маршрут: для вытянутого маршрута сделай одну ось длиннее другой. Если указаны стороны света, север — меньшие z, запад — меньшие x.
player_start: {x,z} в свободном месте. collectibles: от 0 до 8 точек {x,z,color}, количество выбирай по описанию. exit: точка {x,z,color}, если есть цель добраться до выхода, или null для свободного исследования без выхода. Если описание просит выбраться, добавь выход. Предметы и выход находятся в свободных клетках, отдельно друг от друга; каждый достижим от старта. Для сложных маршрутов учитывай пожелания из описания и параметр сложности %s."""
	prompt = prompt % [description, size, density, str(options.get("difficulty", "normal"))]
	if not correction.is_empty():
		prompt += "\nИсправь предыдущий план: %s\n%s" % [correction, previous.left(9000)]
	return prompt
