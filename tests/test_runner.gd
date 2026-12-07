extends Node

const DEMO_PATHS := [
	"res://data/examples/01_enchanted_forest.json",
	"res://data/examples/02_abandoned_castle.json",
	"res://data/examples/03_mars_station.json",
	"res://data/examples/04_ancient_temple.json",
	"res://data/examples/05_ice_cave.json"
]

const THEME_DESCRIPTIONS := {
	"fantasy_forest": "Создай сказочный лес с гигантскими деревьями, грибами и озером.",
	"abandoned_castle": "Создай заброшенный замок с башнями, руинами и древними воротами.",
	"mars_station": "Создай марсианскую станцию с роботами и энергетическими батареями.",
	"ancient_temple": "Создай подземелье древнего храма с колоннами и сокровищами.",
	"ice_cave": "Создай ледяную пещеру со снегом, кристаллами и ледяными шпилями."
}

const StoryTarget := preload("res://scripts/gameplay/story_target.gd")


class WorldServiceFixture extends LLMWorldService:
	var plan: Dictionary
	var brief := {"motifs": [{"part": 1, "kind": "terrain", "minimum": 1}], "story_part": 0}
	var brief_review: Dictionary
	var blueprints: Array[Dictionary] = []
	var relations: Array[Dictionary] = []
	var world_requests := 0
	var story_requests := 0
	var blueprint_requests := 0
	var request_order: Array[String] = []

	func _send_request(_prompt: String, _options: Dictionary, _story: Dictionary = {}, override_schema: Dictionary = {}) -> Dictionary:
		if override_schema.get("properties", {}).has("motifs"):
			if not brief_review.is_empty() and "\nПроверь этот уже найденный список" in _prompt:
				return {"ok": true, "content": JSON.stringify(brief_review)}
			return {"ok": true, "content": JSON.stringify(brief)}
		if override_schema.get("properties", {}).has("relations"):
			return {"ok": true, "content": JSON.stringify({"relations": relations})}
		if override_schema.get("properties", {}).has("parts"):
			blueprint_requests += 1
			request_order.append("geometry")
			if blueprints.is_empty():
				return {"ok": false, "error": "Контрольный ответ для геометрии закончился"}
			return {"ok": true, "content": JSON.stringify(blueprints.pop_front())}
		if not override_schema.is_empty():
			story_requests += 1
			return {"ok": true, "content": JSON.stringify(plan.story)}
		world_requests += 1
		request_order.append("layout")
		return {"ok": true, "content": JSON.stringify(plan)}

class OllamaProbeFixture extends LLMWorldService:
	var tags: Variant
	var capabilities := {}

	func _ollama_json(path: String, data: Dictionary = {}) -> Variant:
		if path == "/api/tags":
			return tags
		return {"capabilities": capabilities.get(data.model, [])}

class VisualCoverageFixture extends LLMWorldService:
	var primary: Array[Dictionary]
	var audit: Array[Dictionary]
	var story_part := 0
	var requests: Array[Vector3i] = []

	func _send_request(prompt: String, _options: Dictionary, _story: Dictionary = {}, override_schema: Dictionary = {}) -> Dictionary:
		var collection: Dictionary = override_schema.properties.motifs
		var part: Dictionary = collection.items.properties.part
		var first: int = part.minimum
		var last: int = part.maximum
		var limit: int = collection.maxItems
		requests.append(Vector3i(first, last, limit))
		var reviewing := "Проверь этот уже найденный список" in prompt
		var source := audit if reviewing else primary
		var visible := source.filter(func(item): return item.part >= first and item.part <= last).slice(0, limit)
		return {"ok": true, "content": JSON.stringify({"motifs": visible, "story_part": story_part if reviewing and story_part >= first and story_part <= last else 0})}

var _passed := 0
var _failed := 0
var _results: Array[Dictionary] = []
var _started_at := 0
var _build_times: Array[float] = []

func _ready() -> void:
	_started_at = Time.get_ticks_msec()
	call_deferred("_run_all")

func _run_all() -> void:
	await get_tree().process_frame
	print("\n=== AI WORLD GENERATOR: AUTOMATED TESTS ===")
	_test_catalog()
	var demos := _test_demo_json()
	_test_procedural_generation()
	_test_pathfinder()
	_test_validator_failures(demos[0])
	_test_validator_repair(demos[0])
	_test_llm_response_parser()
	await _test_ollama_discovery()
	await _test_llm_prompt_objectives()
	await _test_layout_before_geometry()
	await _test_conversation_target()
	await _test_kaykit_generation()
	await _test_walking_creature_geometry()
	await _test_generated_pickups()
	await _test_visual_coverage()
	_test_generated_plan()
	_test_ground_marker_matching()
	await _test_repaired_world_traversal()
	_test_visual_variants()
	_test_spatial_cardinal_edge()
	_test_spatial_building_identity()
	await _test_spatial_reference()
	await _test_repeated_model_locations()
	await _test_scripted_gate_geometry()
	await _test_enterable_beacon()
	_test_builtin_world_assets()
	_test_builtin_animals()
	_test_interiors()
	_test_prompt_requirements()
	_test_accessible_building_groups()
	_test_forest_visual_grounding()
	_test_game_rules(demos[0])
	_test_mixed_story()
	_test_save_and_load(demos[0])
	_test_logging()
	_test_player_contract()
	await _test_player_physics()
	await _test_animated_characters()
	await _test_generated_architecture_physics()
	await _test_generated_floors()
	await _test_multistory_interiors()
	await _test_ui_scenes()
	await _test_create_world_flow()
	await _test_inline_interactions()
	await _test_editable_examples()
	await _test_custom_beach()
	await _test_generated_models()
	await _test_world_builds(demos)
	_finish()

func _test_catalog() -> void:
	var catalog := ResourceCatalog.data()
	_check(not catalog.is_empty(), "Каталог ресурсов загружается")
	_check(ResourceCatalog.version() == "1.0", "Версия каталога — 1.0")
	_check(ResourceCatalog.THEMES.size() == 5, "Каталог содержит пять тем")
	var resources: Dictionary = catalog.get("resources", {})
	_check(resources.size() == 31, "Каталог содержит 31 разрешённый ресурс")
	for resource_id in resources:
		var definition: Dictionary = resources[resource_id]
		_check(definition.has("category") and definition.has("footprint") and definition.has("size"), "Ресурс %s имеет категорию, footprint и size" % resource_id)
		var footprint := ResourceCatalog.footprint(resource_id, 0)
		var size: Array = definition.get("size", [])
		_check(footprint.x > 0 and footprint.y > 0 and size.size() == 3, "Габариты ресурса %s корректны" % resource_id)

func _test_demo_json() -> Array[Dictionary]:
	var demos: Array[Dictionary] = []
	for path in DEMO_PATHS:
		var loaded := SaveService.load_world(path)
		_check(bool(loaded.get("ok", false)), "Демо JSON загружается: %s" % path.get_file())
		if not loaded.get("ok", false):
			continue
		var world: Dictionary = loaded.world
		var validation := WorldValidator.validate(world)
		_check(bool(validation.valid), "Демо проходит строгую валидацию и BFS: %s" % path.get_file(), "Ошибки: %s" % str(validation.errors))
		_check(world.collectibles.size() == 3, "В демо ровно три предмета: %s" % path.get_file())
		demos.append(world)
	_check(demos.size() == 5, "Все пять офлайн-миров готовы к запуску")
	return demos

func _test_procedural_generation() -> void:
	var generated_worlds: Array[Dictionary] = []
	var index := 0
	for theme in ResourceCatalog.THEMES:
		var size_id: String = ["small", "medium", "large"][index % 3]
		var density_id: String = ["low", "medium", "high"][index % 3]
		var options := {"theme": theme, "size": size_id, "density": density_id, "difficulty": "normal"}
		var description := str(THEME_DESCRIPTIONS[theme])
		var world := ProceduralGenerator.generate(description, options)
		var validation := WorldValidator.validate(world)
		_check(bool(validation.valid), "Процедурный мир проходим: %s" % theme, "Ошибки: %s" % str(validation.errors))
		_check(str(world.theme_id) == theme, "Запрошенная тема соблюдена: %s" % theme)
		generated_worlds.append(world)
		index += 1
	var repeat_a := ProceduralGenerator.generate("Одинаковый воспроизводимый лес", {"theme": "fantasy_forest", "size": "medium"})
	var repeat_b := ProceduralGenerator.generate("Одинаковый воспроизводимый лес", {"theme": "fantasy_forest", "size": "medium"})
	_check(JSON.stringify(repeat_a) == JSON.stringify(repeat_b), "Одинаковые описание и параметры воспроизводят один мир")
	var small := ProceduralGenerator.generate("Маленький лес", {"theme": "fantasy_forest", "size": "small"})
	var large := ProceduralGenerator.generate("Большой лес", {"theme": "fantasy_forest", "size": "large"})
	_check(int(small.map.width) == 16 and int(large.map.width) == 30, "Параметр размера меняет карту 16×16 / 30×30")
	_check(int(generated_worlds[0].seed) != int(generated_worlds[1].seed), "Разные описания создают разные seed")
	var disconnected: Array[int] = []
	for seed in 200:
		var theme: String = ResourceCatalog.THEMES[seed % ResourceCatalog.THEMES.size()]
		var world := ProceduralGenerator.generate(THEME_DESCRIPTIONS[theme], {"theme": theme, "size": "small", "density": "high", "seed_offset": seed - 100})
		var result := WorldValidator.validate(world)
		var start := Vector2i(world.player_start.cell_x, world.player_start.cell_z)
		var reached := GridPathfinder.reachable(world.map.width, world.map.depth, result.get("blocked", {}), start)
		if not result.valid or reached.size() + result.blocked.size() != world.map.width * world.map.depth:
			disconnected.append(seed)
	_check(disconnected.is_empty(), "Все свободные клетки связаны на 200 плотных офлайн-картах", str(disconnected))

func _test_pathfinder() -> void:
	var blocked := {Vector2i(2, 0): true, Vector2i(2, 1): true, Vector2i(2, 2): true, Vector2i(2, 3): true}
	_check(GridPathfinder.path_exists(5, 5, blocked, Vector2i(0, 0), Vector2i(4, 0)), "BFS находит путь вокруг неполной стены")
	blocked[Vector2i(2, 4)] = true
	_check(not GridPathfinder.path_exists(5, 5, blocked, Vector2i(0, 0), Vector2i(4, 0)), "BFS отклоняет путь через сплошную стену")
	var shortest := GridPathfinder.shortest_path(5, 5, {}, Vector2i(0, 0), Vector2i(4, 4))
	_check(shortest.size() == 9, "BFS возвращает кратчайший маршрут")

func _test_validator_failures(baseline: Dictionary) -> void:
	var missing := baseline.duplicate(true)
	missing.erase("map")
	_check(not WorldValidator.validate(missing).valid, "Валидатор отклоняет отсутствующее обязательное поле")

	var extra_root := baseline.duplicate(true)
	extra_root["execute_code"] = "never"
	var extra_root_result := WorldValidator.validate(extra_root)
	_check(not extra_root_result.valid and _contains_text(extra_root_result.errors, "неожиданное поле"), "Строгая схема отклоняет дополнительное корневое поле")

	var extra_placement := baseline.duplicate(true)
	extra_placement.objects[0]["file_path"] = "res://unsafe.glb"
	var extra_placement_result := WorldValidator.validate(extra_placement)
	_check(not extra_placement_result.valid and _contains_text(extra_placement_result.errors, "неожиданное поле"), "Строгая схема отклоняет дополнительное поле объекта")

	var offline_large := ProceduralGenerator.generate("Большой лес", {"dimensions": Vector2i(512, 256)})
	_check(offline_large.map.width == 512 and offline_large.map.depth == 256 and WorldValidator.validate(offline_large).valid, "Офлайн-карта поддерживает свой прямоугольный размер")
	var oversized_seed := baseline.duplicate(true)
	oversized_seed.seed = 2147483648
	_check(not WorldValidator.validate(oversized_seed).valid, "Валидатор ограничивает seed диапазоном int32 схемы")

	var unknown := baseline.duplicate(true)
	unknown.objects[0].resource_id = "unknown_model"
	_check(not WorldValidator.validate(unknown).valid, "Валидатор отклоняет неизвестный resource_id")

	var path_injection := baseline.duplicate(true)
	path_injection.objects[0].resource_id = "../../secret.glb"
	var path_result := WorldValidator.validate(path_injection)
	_check(not path_result.valid and _contains_text(path_result.errors, "запрещённый путь"), "Валидатор блокирует пути в resource_id")

	var overlap := baseline.duplicate(true)
	overlap.objects[1].cell_x = overlap.objects[0].cell_x
	overlap.objects[1].cell_z = overlap.objects[0].cell_z
	overlap.objects[1].rotation = overlap.objects[0].rotation
	var overlap_result := WorldValidator.validate(overlap)
	_check(not overlap_result.valid and _contains_text(overlap_result.errors, "пересекается"), "Валидатор обнаруживает пересечение объектов")

	var outside := baseline.duplicate(true)
	outside.collectibles[0].cell_x = int(outside.map.width) + 10
	_check(not WorldValidator.validate(outside).valid, "Валидатор отклоняет координаты вне карты")

	var bad_rotation := baseline.duplicate(true)
	bad_rotation.objects[0].rotation = 45
	_check(not WorldValidator.validate(bad_rotation).valid, "Валидатор отклоняет поворот 45°")

	var bad_type := baseline.duplicate(true)
	bad_type.player_start.cell_x = 1.5
	_check(not WorldValidator.validate(bad_type).valid, "Валидатор отклоняет дробный индекс клетки")

	var barrier := baseline.duplicate(true)
	barrier.objects = []
	for x in int(barrier.map.width):
		barrier.objects.append({"resource_id": "rock_01", "cell_x": x, "cell_z": 2, "rotation": 0})
	var barrier_result := WorldValidator.validate(barrier)
	_check(not barrier_result.valid and _contains_text(barrier_result.errors, "недоступ"), "Проверка проходимости отклоняет сплошной барьер")

func _test_validator_repair(baseline: Dictionary) -> void:
	var unsafe := baseline.duplicate(true)
	unsafe.objects[0].resource_id = "C:\\unsafe\\model.glb"
	var repaired := WorldValidator.validate_and_repair(unsafe)
	_check(bool(repaired.valid), "Автопочинка удаляет объект с опасным ID")
	_check(not repaired.repairs.is_empty(), "Автопочинка формирует понятный журнал изменений")

	var barrier := baseline.duplicate(true)
	barrier.objects = []
	for x in int(barrier.map.width):
		barrier.objects.append({"resource_id": "rock_01", "cell_x": x, "cell_z": 2, "rotation": 0})
	var route_repair := WorldValidator.validate_and_repair(barrier, int(barrier.map.width))
	_check(bool(route_repair.valid), "Автопочинка восстанавливает маршрут удалением блокирующего объекта")

func _test_llm_response_parser() -> void:
	var service := LLMWorldService.new()
	get_tree().root.add_child(service)
	var fenced := service._parse_model_json("```json\n{\"schema_version\":\"1.0\"}\n```")
	_check(bool(fenced.ok), "Парсер принимает JSON в markdown-ограждении")
	var embedded := service._parse_model_json("Ответ: {\"schema_version\":\"1.0\"} конец")
	_check(bool(embedded.ok), "Парсер безопасно извлекает единственный JSON-объект")
	var broken := service._parse_model_json("{сломанный JSON")
	_check(not broken.ok, "Парсер корректно отклоняет повреждённый ответ LLM")
	_check(service._response_content({"choices": [null]}, false).is_empty() and service._response_content({"choices": [{"message": []}]}, false).is_empty(), "Повреждённая оболочка API обрабатывается как пустой ответ")
	service.api_url = "http://example.com/v1/chat/completions"
	_check(not service.is_configured(), "Незашифрованный внешний HTTP API запрещён")
	service.api_url = "http://127.0.0.1:11434/v1/chat/completions"
	_check(service.is_configured(), "Локальный OpenAI-compatible API разрешён")
	var prompt := service._build_prompt("Лес с кристаллами", {}, "", "")
	_check("версии 2.0" in prompt and "ровно 3" not in prompt and "Лес с кристаллами" in prompt, "Совместимый API получает свободную геометрию по промпту")
	service.api_url = "http://127.0.0.1:11434/api/chat"
	var schema := service._local_world_schema()
	var properties: Dictionary = schema.get("properties", {})
	var forms: Dictionary = properties.get("forms", {})
	_check(forms.get("minItems") is int and forms.get("maxItems") is int, "Ollama получает целочисленные ограничения JSON-схемы")
	_check(not properties.has("theme_id") and forms.has("items"), "Локальная схема задаёт геометрию без списка тем")
	var local_prompt := service._build_prompt("Вокзал под куполом", {}, "", "")
	_check("Вокзал под куполом" in local_prompt and "tree_01" not in local_prompt, "Локальная модель получает описание без каталога готовых объектов")
	var assets := LLMWorldService.WorldAssets
	var selected := ["rock", "tent"]
	assets.adjust_schema(schema, {"model_assets": selected})
	var positions := [{"id": "rock", "anchor": "away_from_start", "x": 1, "z": 2, "rotation": 0}, {"id": "tent", "anchor": "near_start", "x": 4, "z": 5, "rotation": 90}]
	_check("asset_placements" in schema.required and schema.properties.asset_placements.minItems == 2 and assets.has_requested_positions(selected, positions, Vector2i(12, 12)), "План задаёт отдельные позиции для всех выбранных моделей")
	_check(not assets.has_requested_positions(selected, [positions[0], positions[0]], Vector2i(12, 12)), "Повтор одного ID не подменяет размещение второй модели")
	service.queue_free()

func _test_ollama_discovery() -> void:
	var service := OllamaProbeFixture.new()
	add_child(service)
	service.api_url = ""
	service._ollama_url = LLMWorldService.OLLAMA_URL
	service._requested_local_model = ""
	service.tags = {"models": [{"name": "qwen2.5vl:3b"}, {"name": "qwen3.5:9b-q4_K_M"}]}
	var screen := preload("res://scenes/ui/create_world.tscn").instantiate() as CreateWorldScreen
	add_child(screen)
	service.configuration_changed.connect(func():
		screen.set_api_available(service.is_configured(), service.uses_generated_geometry(), service.connection_note))
	await service.refresh_local_connection()
	_check(service.model == "qwen3.5:9b-q4_K_M" and screen.draft_options().mode == "ai" and service._uses_ollama_chat(),
		"Игра без настроенного API находит установленную Ollama и включает режим ИИ")
	screen.mode_select.select(1)
	screen.mode_select.item_selected.emit(1)
	service.tags = {"models": [{"name": "embed:latest"}, {"name": "custom:latest"}]}
	service.capabilities = {"embed:latest": ["embedding"], "custom:latest": ["completion"]}
	await service.refresh_local_connection()
	_check(service.model == "custom:latest" and screen.draft_options().mode == "offline",
		"Игра выбирает текстовую модель и сохраняет вручную выбранный офлайн-режим")
	service._requested_local_model = "missing"
	await service.refresh_local_connection()
	_check(not service.is_configured() and "missing" in screen.api_note.text, "Игра сообщает, если указанная модель отсутствует")
	service.tags = null
	await service.refresh_local_connection()
	_check(not service.is_configured() and "не отвечает" in screen.api_note.text, "Игра сообщает о недоступном сервере Ollama")
	service.queue_free()
	screen.queue_free()

	var previous_url := OS.get_environment("AI_WORLD_API_URL")
	var previous_model := OS.get_environment("AI_WORLD_MODEL")
	OS.set_environment("AI_WORLD_API_URL", "http://localhost:11434/api/chat/")
	OS.set_environment("AI_WORLD_MODEL", "custom")
	var pinned := OllamaProbeFixture.new()
	add_child(pinned)
	OS.set_environment("AI_WORLD_API_URL", previous_url)
	OS.set_environment("AI_WORLD_MODEL", previous_model)
	_check(not pinned.is_configured(), "Явно выбранная модель Ollama требует подтверждения подключения")
	pinned.tags = {"models": [{"name": "qwen3.5:9b-q4_K_M"}, {"name": "custom:latest"}]}
	pinned.capabilities = {"custom:latest": ["completion"]}
	await pinned.refresh_local_connection()
	_check(pinned.api_url == LLMWorldService.OLLAMA_URL + "/api/chat" and pinned.model == "custom:latest",
		"Явный адрес Ollama и имя модели работают без суффикса тега")
	pinned.queue_free()

func _test_llm_prompt_objectives() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	service.plan = {
		"schema_version": "2.0", "world_name": "Станция",
		"map": {"width": 12, "depth": 12, "cell_size": 2.5},
		"environment": {"ground": "#414149", "sky": "#997722", "light": "#eeeedd", "fog": 0.006, "sun": 1.0},
		"player_start": {"x": 1, "z": 1},
		"forms": [{"shape": "box", "surface": "stone", "x": 5, "z": 5, "w": 1, "d": 1, "h": 3.0, "y": 0.0, "color": "#677389", "solid": true}],
		"collectibles": [{"x": 3, "z": 4, "color": "#222222"}, {"x": 8, "z": 9, "color": "#222222"}],
		"exit": {"x": 10, "z": 10, "color": "#6afadd"},
		"discoveries": [{"x": 11, "z": 11, "title": "Лишняя находка", "text": "Нет помещения"}],
		"story": {"stages": [{"action": "talk", "objective": "Найди техника", "target": "Техник", "location": "Площадка", "text": "Привет."}], "endings": []},
		"story_points": [{"x": 6, "z": 6}]
	}
	var result := await service.generate_world("Собери ровно два синих датчика и доберись до выхода. Снежное поле под голубым небом. Действие днём.", {})
	var world: Dictionary = result.get("world", {})
	_check(result.get("ok", false) and service.story_requests == 0 and service.world_requests == 1, "Цели сбора и выхода обходятся без незапрошенного планирования сюжета")
	_check(world.get("collectibles", []).size() == 2 and world.get("exit") is Dictionary and world.get("discoveries", [null]).is_empty() and not world.has("story"), "Лишние находки и сюжет из ответа не блокируют сборку мира")
	var palette: Dictionary = world.get("environment", {})
	_check(palette.get("sky") == "#60a8d7" and palette.get("ground") == "#dbe6f0" and palette.get("time") == "day", "Явные цвета и время дня сохраняются при сборке плана")
	service.plan.forms[0].shape = "building"
	var rejected := await service.generate_world("Снежное поле без сюжета.", {})
	_check(not rejected.ok and "building" in rejected.error, "Даже внешняя модель, нарушившая схему, не подменит открытое поле зданием")
	var forest := {"motifs": [{"quote": "сосны", "kind": "pine", "minimum": 3}]}
	var shapes := LLMWorldService.VisualBrief.shapes(forest, {})
	_check("pine" in shapes and "building" not in shapes and not LLMWorldService.VisualBrief.errors(service.plan, forest, shapes).is_empty(), "План без запрошенных деревьев отклоняется")
	_check(not LLMWorldService.VisualBrief.valid(forest, "Дюны в пустыне"), "Визуальный план привязан к словам именно текущего запроса")
	var groups := LLMWorldService.VisualBrief.groups(forest, shapes, {})
	var schema := service._local_world_schema()
	LLMWorldService.VisualBrief.group_schema(schema, groups)
	_check("pine" in schema.properties.forms.required and schema.properties.forms.properties.pine.minItems == 3 and not schema.properties.forms.properties.pine.items.properties.has("shape"), "Схема Ollama требует отдельные размещения для запрошенных сосен")
	var grouped := {"forms": {"pine": [{"x": 1, "z": 2}], "details": [{"shape": "box"}]}}
	LLMWorldService.VisualBrief.unpack(grouped, groups)
	_check(grouped.forms.size() == 2 and grouped.forms[0] == {"shape": "pine", "x": 1, "z": 2} and grouped.forms[1].shape == "box", "Сборщик получает правильные силуэты из групп модели")
	service.plan.collectibles = []
	service.plan.exit = null
	service.plan.forms[0].shape = "boulder"
	service.brief.interior_part = 1 # An external model may still send the obsolete field.
	var landscape := await service.generate_world("Попасть в долину с севера. Свободная прогулка без сюжета.", {})
	_check(landscape.get("ok", false) and landscape.world.forms.size() == 1 and not landscape.world.forms[0].has("interior"), "Направление входа в долину и догадка модели не требуют здания или комнат")
	var actions := LLMWorldService.StoryPlan.requested_actions("Прочитай журнал ботаника, включи насос, поговори с ботаником Линой.")
	_check(LLMWorldService.StoryPlan.requested_actions("Собери небольшой мир с фонарём.").is_empty(), "Запрос собрать мир не превращается в квест сбора")
	var unordered := {"stages": [{"action": "talk"}, {"action": "read"}, {"action": "use"}]}
	LLMWorldService.StoryPlan.apply_requested_order(unordered, actions)
	_check(unordered.stages.map(func(stage): return stage.action) == ["read", "use", "talk"], "Сюжет сохраняет порядок явно заданных действий")
	service.queue_free()

func _test_conversation_target() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	var description := "Туманное озеро. Поговори с роботом Тиком на двух колёсах."
	var visual := LLMWorldService.VisualBrief
	var phrases := visual.passages(description)
	var absent := visual.bind({"motifs": [], "story_part": 0}, phrases)
	_check(absent.story_requested and absent.motifs.size() == 1 and absent.motifs[0].kind == "character", "Явно названный собеседник попадает в генерацию при пропуске в ответе модели")
	service.brief = {"story_part": 0, "motifs": [
		{"part": 1, "subject": "Туманное озеро", "kind": "water", "minimum": 1, "exact": true},
		{"part": 2, "subject": "роботом Тиком на двух колёсах", "kind": "structure", "minimum": 1, "exact": true}
	]}
	service.plan = {
		"schema_version": "2.0", "world_name": "Озеро",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#414149", "sky": "#997722", "light": "#eeeedd", "fog": 0.006, "sun": 1.0},
		"player_start": {"x": 1, "z": 1}, "collectibles": [], "exit": null,
		"forms": [{"shape": "box", "surface": "water", "x": 7, "z": 7, "w": 8, "d": 8, "h": 0.1, "y": 0.0, "color": "#677389", "solid": false}],
		"story": {"stages": [
			{"action": "use", "objective": "Найди робота", "target": "Робот Тик", "location": "Берег", "text": "Робот обнаружен."},
			{"action": "talk", "objective": "Поговори с роботом", "target": "Робот Тик", "location": "Берег", "text": "Привет, я Тик."}
		], "endings": []},
		"story_points": [{"x": 5, "z": 8}],
		"model_positions": {"m1": [{"x": 5, "z": 8, "heading": 0}]}
	}
	service.blueprints = [{"size": [0.8, 1.2, 0.8], "motion": "still", "interaction": 0, "parts": [
		_recipe_part("Корпус", "box", [0.0, 0.6, 0.0], [0.8, 0.6, 0.8]),
		_recipe_part("Левое колесо", "cylinder", [-0.4, 0.18, 0.0], [0.2, 0.36, 0.36]),
		_recipe_part("Правое колесо", "cylinder", [0.4, 0.18, 0.0], [0.2, 0.36, 0.36])
	]}]
	var result := await service.generate_world(description, {})
	var world: Dictionary = result.get("world", {})
	var stages: Array = world.get("story", {}).get("stages", [])
	_check(result.get("ok", false) and stages.size() == 1 and stages[0].action == "talk", "Явный разговор проходит без добавленного этапа поиска", result.get("error", ""))
	var actor: Dictionary = stages[0].get("model", {}) if stages.size() == 1 else {}
	_check(actor.get("kind") == "character" and actor.get("interaction") == 1 and "Тиком" in actor.get("name", "") and service.blueprint_requests == 1,
		"Собеседник с произвольной внешностью строится как интерактивный персонаж")
	_check(LLMWorldService.StoryPlan.allows_additional_actions("Поговори с Тиком. Добавь ещё два задания."), "Запрос дополнительных заданий оставляет место для генерации сюжета")
	service.queue_free()

func _test_layout_before_geometry() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	service.brief = {"story_part": 0, "motifs": [
		{"part": 1, "subject": "Снежное поле", "kind": "terrain", "minimum": 1, "exact": false},
		{"part": 2, "subject": "оригинальный фонарь", "kind": "prop", "minimum": 1, "exact": true}
	]}
	service.plan = {
		"schema_version": "2.0", "world_name": "Поле",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 1}, "exit": null, "collectibles": [], "discoveries": [],
		"forms": [{"shape": "boulder", "x": 1, "z": 1, "w": 1, "d": 1, "h": 3.0, "y": 0.0, "surface": "stone",
			"color": "#677389", "solid": true}],
		"model_positions": {}
	}
	var description := "Снежное поле. Поставь оригинальный фонарь. Свободное исследование."
	var rejected := await service.generate_world(description, {})
	_check(not rejected.get("ok", false) and service.blueprint_requests == 0 and service.request_order == ["layout", "layout", "layout"],
		"Отклонённая схема повторяется без запуска генерации геометрии")
	service.request_order.clear()
	service.plan.model_positions = {"m1": [{"x": 5, "z": 4, "heading": 0}]}
	service.blueprints = [{"size": [0.65, 1.8, 0.65], "motion": "still", "interaction": 0, "parts": [
		_recipe_part("Подставка", "cylinder", [0.0, 0.1, 0.0], [0.6, 0.2, 0.6]),
		_recipe_part("Стойка", "cylinder", [0.0, 0.50, 0.0], [0.1, 0.7, 0.1]),
		_recipe_part("Плафон", "ellipsoid", [0.0, 0.91, 0.0], [0.48, 0.18, 0.48])
	]}]
	var built := await service.generate_world(description, {})
	_check(built.get("ok", false) and service.request_order == ["layout", "geometry"],
		"После проверки карты запрашивается геометрия объектов", built.get("error", ""))
	if built.get("ok", false):
		var world: Dictionary = built.world
		var light: Dictionary = world.forms[1]
		_check(world.player_start != service.plan.player_start and light.x == 5 and light.z == 4 and light.model.parts[2].label == "Плафон" and WorldValidator.validate(world).valid,
			"Старт освобождается, а готовая модель занимает зарезервированную клетку")
	service.queue_free()

func _test_walking_creature_geometry() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	var incomplete := {"size": [1.0, 2.0, 0.9], "motion": "walk", "interaction": 0, "parts": [
		_recipe_part("body", "capsule", [0.0, 0.16, 0.0], [0.66, 0.36, 0.84]),
		_recipe_part("head", "ellipsoid", [0.0, 0.9, -0.2], [0.26, 0.18, 0.25]),
		_recipe_part("neck", "ellipsoid", [0.0, 0.62, -0.21], [0.13, 0.46, 0.17])
	]}
	var complete := incomplete.duplicate(true)
	complete.parts.append(_recipe_part("leg_left", "cylinder", [-0.24, 0.2, 0.0], [0.12, 0.32, 0.12]))
	complete.parts.append(_recipe_part("leg_right", "cylinder", [0.24, 0.2, 0.0], [0.12, 0.32, 0.12]))
	var missing_neck := complete.duplicate(true)
	missing_neck.name = "синий страус"
	missing_neck.parts.remove_at(2)
	_check("шею" in LLMWorldService.CreatureGeometry.identity_issue(missing_neck), "Длинношеее животное сохраняет характерную часть силуэта")
	var recipe_type := LLMWorldService.GeneratedModel
	var labels := LLMWorldService.CreatureGeometry.required_anatomy("синий страус")
	var schema := recipe_type.schema("creature", 0, true, labels)
	var wire := {"parts": complete.parts.slice(3), "anatomy": {"body": complete.parts[0], "head": complete.parts[1], "neck": complete.parts[2]}}
	recipe_type.unpack_anatomy(wire, labels)
	_check("anatomy" in schema.required and schema.properties.anatomy.required == labels and wire.parts.size() == 5 and wire.parts[2].label == "neck",
		"Схема отдельно требует определяющие силуэт части и собирает их в модель")
	_check(LLMWorldService.CreatureGeometry.required_anatomy("синий страус с оранжевым клювом", true) == ["body", "head", "neck", "beak", "left_leg", "right_leg"],
		"Схема ходящего страуса включает отдельные ноги и запрошенный клюв")
	service.blueprints.assign([incomplete, complete])
	var brief := {"motifs": [{"quote": "синий страус", "kind": "creature", "minimum": 1, "exact": true}]}
	var result := await service._design_models("По берегу гуляет синий страус.", brief, {}, {})
	_check(result.get("ok", false) and service.blueprint_requests == 2, "Ходьба без отдельных ног вызывает повторное проектирование")
	if result.get("ok", false):
		var model: Dictionary = result.models.m1.recipe
		var anatomy := LLMWorldService.CreatureGeometry
		var assembled := anatomy.assemble(model, LLMWorldService.GeneratedModel.vector(model.size))
		_check(assembled.motion == "walk" and assembled.parts[3].move == "left" and assembled.parts[4].move == "right", "Отдельные ноги присоединяются к телу и анимируются при ходьбе")
		var lake := {"map": {"width": 20, "depth": 20, "cell_size": 2.5}, "player_start": {"x": 1, "z": 1},
			"forms": [
				{"shape": "box", "surface": "water", "x": 4, "z": 4, "w": 5, "d": 5, "h": 0.045, "y": 0.0, "color": "#677389", "solid": false},
				{"shape": "custom_model", "surface": "matte", "x": 5, "z": 5, "w": 1, "d": 1, "h": 2.0, "y": 0.0, "color": "#677389", "solid": false, "model": model}
			]}
		var requirements := LLMWorldService.WorldRequirements.read("Туманное озеро. По берегу гуляет синий страус.")
		var waterfront := LLMWorldService.WorldRequirements.Waterfront
		var was_in_water := waterfront.has_wet_beach_models(lake)
		LLMWorldService.WorldRequirements.apply(lake, requirements)
		_check(was_in_water and requirements.get("dry_shore", false) and not waterfront.has_wet_beach_models(lake),
			"Животное со словами «по берегу» переносится из озера на сушу")
	service.queue_free()

func _test_kaykit_generation() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	var description := "На лугу ходят ровно два стража. На поляне стоит лесник Мирон. Поговори с магом Северином."
	service.brief = {"story_part": 3, "motifs": [
		{"part": 1, "subject": "стража", "kind": "human", "minimum": 1, "exact": false},
		{"part": 2, "subject": "лесник Мирон", "kind": "creature", "minimum": 1, "exact": true},
		{"part": 3, "subject": "Северином", "kind": "human", "minimum": 1, "exact": true},
		{"part": 3, "subject": "магом Северином", "kind": "character", "minimum": 1, "exact": true}
	]}
	service.plan = {
		"schema_version": "2.0", "world_name": "Луг",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 1}, "exit": null, "collectibles": [], "forms": [],
		"story": {"stages": [
			{"action": "talk", "objective": "Поговори с магом", "target": "Маг Северин", "location": "Луг", "text": "Посмотри возле сосен."}
		], "endings": []},
		"story_points": [{"x": 8, "z": 4}],
		"model_positions": {"m1": [{"x": 3, "z": 4, "heading": 0}, {"x": 5, "z": 4, "heading": 90}],
			"m2": [{"x": 7, "z": 3, "heading": 0}], "m3": [{"x": 8, "z": 4, "heading": 0}]}
	}
	var result := await service.generate_world(description, {})
	_check(result.get("ok", false) and service.blueprint_requests == 0, "Люди из промпта получают KayKit без запроса процедурной геометрии", result.get("error", ""))
	service.queue_free()
	if not result.get("ok", false):
		return
	var world: Dictionary = JSON.parse_string(JSON.stringify(result.world))
	var stage: Dictionary = world.story.stages[0]
	_check(GeneratedWorldPlan.validate(world).valid and stage.model.avatar == "Mage" and stage.model.interaction == 1 and world.forms.size() == 4,
		"Имя и роль одного собеседника дают одного персонажа KayKit с диалогом")
	var wrong: Dictionary = stage.model.duplicate()
	wrong.avatar = "res://custom.glb"
	_check(not LLMWorldService.GeneratedModel.valid(wrong), "Готовый аватар выбирается из установленных моделей KayKit")
	AppState.begin_world(world, description, "ai")
	var scene := WorldBuilder.new()
	add_child(scene)
	scene.build(world)
	var knights := scene.find_children("AnimatedKnight", "Node3D", true, false)
	var walked := knights.size() == 2 and knights.all(func(node):
		return node.find_child("AnimationPlayer", true, false).current_animation == &"Walking_A")
	_check(walked and scene.find_children("AnimatedRogue", "Node3D", true, false).size() == 1, "Обычные NPC получают соответствующие модели и анимацию KayKit")
	var speaker := scene.get_children().filter(func(node): return node is StoryTarget)[0] as StoryTarget
	var line: Array = []
	var record := func(stage_data): line.append(stage_data.text)
	AppState.story_opened.connect(record)
	speaker.interact(scene.player)
	speaker.motion.advance(0.25)
	_check(speaker.model.has_node("AnimatedMage") and speaker.motion.current_animation == &"Interact" and line == ["Посмотри возле сосен."],
		"Сюжетный персонаж KayKit воспроизводит жест и исходную реплику")
	AppState.story_opened.disconnect(record)
	scene.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_generated_pickups() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	service.brief = {"story_part": 0, "motifs": [
		{"part": 1, "subject": "Снежное поле", "kind": "terrain", "minimum": 1, "exact": false},
		{"part": 2, "subject": "стеклянных кораблика", "kind": "prop", "minimum": 1, "exact": false},
		{"part": 2, "subject": "бронзовый медальон", "kind": "pickup", "minimum": 1, "exact": true},
		{"part": 3, "subject": "выхода", "kind": "structure", "minimum": 1, "exact": true}
	]}
	var hull := _recipe_part("Стеклянный корпус", "wedge", [0.0, 0.2, 0.0], [1.0, 0.3, 0.8])
	hull.finish = "glass"
	service.blueprints.append({"size": [0.6, 0.4, 0.36], "motion": "still", "interaction": 0, "parts": [
		hull, _recipe_part("Мачта", "cylinder", [0.0, 0.58, 0.0], [0.06, 0.65, 0.06]),
		_recipe_part("Парус", "wedge", [0.15, 0.68, 0.08], [0.49, 0.45, 0.08])]})
	service.blueprints.append({"size": [0.24, 0.28, 0.08], "motion": "still", "interaction": 0, "parts": [
		_recipe_part("Бронзовый диск", "cylinder", [0.0, 0.42, 0.0], [0.8, 0.63, 0.2]),
		_recipe_part("Звезда", "cone", [0.0, 0.49, -0.16], [0.35, 0.35, 0.06]),
		_recipe_part("Ушко", "torus", [0.0, 0.89, 0.0], [0.2, 0.2, 0.07])]})
	service.plan = {"schema_version": "2.0", "world_name": "Снежное поле", "map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"forms": [{"shape": "boulder", "x": 11, "z": 8, "w": 1, "d": 1, "h": 1.8, "y": 0, "surface": "stone", "color": "#776b60", "solid": true}],
		"player_start": {"x": 2, "z": 2}, "exit": {"x": 16, "z": 16, "color": "#e6ffee"},
		"collectibles": {"p1": [{"x": 3, "z": 4}, {"x": 6, "z": 8}], "p2": [{"x": 9, "z": 12}]}}
	var description := "Снежное поле. Собери два стеклянных кораблика и один бронзовый медальон. Доберись до выхода."
	var result := await service.generate_world(description, {})
	_check(result.ok and service.blueprint_requests == 2, "Разные собираемые предметы получают свои чертежи без отдельных декораций", str(result.get("error", "")))
	if not result.ok:
		service.queue_free()
		return
	var world: Dictionary = JSON.parse_string(JSON.stringify(result.world))
	_check(WorldValidator.validate(world).valid and world.collectibles.size() == 3 and world.forms.size() == 1 and world.collectibles[0].model.parts[0].finish == "glass" and world.collectibles[2].model.id != world.collectibles[0].model.id, "Сохраняются две модели кораблика и один медальон")
	var schema := service._local_world_schema()
	LLMWorldService.ModelPlacement.adjust_pickup_schema(schema, {"p1": {"minimum": 2}, "p2": {"minimum": 1}})
	_check(schema.properties.collectibles.properties.p1.minItems == 2 and schema.properties.collectibles.properties.p2.maxItems == 1, "Схема размещения сохраняет количество по каждому виду")
	AppState.begin_world(world, description, "ai")
	var builder := WorldBuilder.new()
	add_child(builder)
	builder.build(world)
	await get_tree().physics_frame
	var pickups := builder.find_children("Collectible_*", "Area3D", true, false)
	var meshes := builder.find_children("GeneratedModel*", "Node3D", true, false)
	_check(pickups.size() == 3 and meshes.size() == 3 and not AppState.can_exit(), "Геометрия предметов встроена в действующие объекты сбора")
	for pickup in pickups:
		await pickup.attempt_collect()
	_check(AppState.collected_ids.size() == 3 and AppState.can_exit(), "Сбор трёх сгенерированных предметов активирует выход")
	builder.queue_free()
	await get_tree().process_frame
	AppState.clear_world()
	service.blueprints.append(world.collectibles[0].model)
	service.blueprints.append(world.collectibles[2].model)
	service.brief.motifs[1].part = 3
	service.brief.motifs[2].part = 3
	service.brief.motifs[3].part = 5
	service.plan.story = {"stages": [
		{"action": "talk", "objective": "Спроси хранителя", "target": "Хранитель", "location": "Поле", "text": "Я жду находки."},
		{"action": "collect", "objective": "Собери находки", "target": "Кораблики и медальон", "location": "Поле", "text": "Все находки на месте."},
		{"action": "use", "objective": "Включи передатчик", "target": "Передатчик", "location": "Поле", "text": "Передатчик работает."}
	], "endings": []}
	service.plan.story_points = [{"x": 4, "z": 4}, {"x": 6, "z": 7}, {"x": 12, "z": 12}]
	service.plan.model_positions = {"m1": [{"x": 4, "z": 4, "heading": 0}]}
	var chain := "Снежное поле. Поговори с хранителем. Собери два стеклянных кораблика и один бронзовый медальон. Включи передатчик. Доберись до выхода."
	var connected := await service.generate_world(chain, {})
	_check(connected.ok and connected.get("world", {}).get("story", {}).get("stages", []).map(func(stage): return stage.action) == ["talk", "collect", "use"] and connected.world.collectibles.size() == 3, "Сгенерированные предметы используются в цепочке разговора, сбора и действия", str(connected.get("error", "")))
	service.blueprints.append(world.collectibles[0].model)
	service.blueprints.append(world.collectibles[2].model)
	service.brief.motifs[0] = {"part": 1, "subject": "обсерватория", "kind": "observatory", "minimum": 1, "exact": true}
	service.brief.motifs[1].part = 2
	service.brief.motifs[2].part = 3
	service.brief.motifs[3].part = 4
	service.brief.motifs.append({"part": 1, "subject": "карте", "kind": "prop", "minimum": 1, "exact": true})
	service.plan.forms = [{"shape": "observatory", "x": 4, "z": 4, "w": 8, "d": 8, "h": 6.0, "y": 0.0, "surface": "stone",
		"color": "#776b60", "solid": true, "interior": {"entrance": "east", "layout": "hall", "furnishing": "hall"}}]
	service.plan.collectibles = {"p1": [{"x": 2, "z": 5}, {"x": 7, "z": 8}], "p2": [{"x": 5, "z": 5}]}
	var floors := "Каменная обсерватория с двумя этажами и внутренней лестницей на карте 50 на 50 м. Собери два стеклянных кораблика на первом этаже обсерватории. Собери один бронзовый медальон на втором этаже обсерватории. Доберись до выхода."
	var layered := await service.generate_world(floors, {})
	_check(layered.ok, "Разные этажи комнаты принимают сгенерированные предметы сбора", str(layered.get("error", "")))
	if layered.ok:
		var levels: Dictionary = JSON.parse_string(JSON.stringify(layered.world))
		var upstairs: Dictionary = levels.collectibles[2]
		_check(upstairs.floor == 2 and levels.collectibles[0].floor == 1 and WorldValidator.validate(levels).valid and Vector2i(upstairs.x, upstairs.z) != Vector2i(5, 5), "План переносит находку с лестницы на свободную клетку нужного этажа")
		var tampered := levels.duplicate(true)
		tampered.collectibles[2].merge({"x": 0, "z": 0}, true)
		_check(not WorldValidator.validate(tampered).valid, "Сохранённый предмет второго этажа за пределами помещения отклоняется")
		AppState.begin_world(levels, floors, "ai")
		var floor_builder := WorldBuilder.new()
		add_child(floor_builder)
		floor_builder.build(levels)
		await get_tree().physics_frame
		var floor_pickups := floor_builder.find_children("Collectible_*", "Area3D", true, false)
		_check(floor_pickups.size() == 3 and is_zero_approx(floor_pickups[0].position.y) and is_equal_approx(floor_pickups[2].position.y, 2.65), "Godot поднимает модель и область подбора на второй этаж")
		if floor_pickups.size() == 3:
			var upper_pickup := floor_pickups[2] as Collectible
			floor_builder.player.position = Vector3(upper_pickup.position.x, 0.06, upper_pickup.position.z)
			for frame in 5:
				await get_tree().physics_frame
			var separated := not AppState.collected_ids.has(upper_pickup.unique_id)
			floor_builder.player.position = upper_pickup.position + Vector3.UP * 0.06
			floor_builder.player.velocity = Vector3.ZERO
			for frame in 5:
				await get_tree().physics_frame
			_check(separated and AppState.collected_ids.has(upper_pickup.unique_id), "Предмет срабатывает на своём этаже, даже если игрок стоял прямо под ним")
		floor_builder.queue_free()
		await get_tree().process_frame
		AppState.clear_world()
	service.queue_free()

func _test_visual_coverage() -> void:
	var service := VisualCoverageFixture.new()
	add_child(service)
	var phrases := PackedStringArray()
	for index in range(1, 19):
		var subject := "Орнамент %d" % index
		phrases.append(subject)
		service.primary.append({"part": index, "kind": "prop", "subject": subject, "minimum": 1, "exact": true})
	var last: Dictionary = service.primary.pop_back()
	phrases[-1] = "Лиловый кристалл"
	last.merge({"kind": "crystal", "subject": phrases[-1]}, true)
	service.audit.append(last)
	service.story_part = 17
	var long := await service._plan_visuals(". ".join(phrases))
	var brief: Dictionary = long.get("brief", {})
	_check(long.ok and brief.motifs.size() == phrases.size() and brief.motifs[-1].kind == "crystal" and brief.story_requested, "Длинное описание сохраняет объекты и пометку о сюжете из последней части", str(long))
	_check(service.requests == [Vector3i(1, 8, 12), Vector3i(1, 8, 12), Vector3i(9, 16, 12), Vector3i(9, 16, 12), Vector3i(17, 18, 12), Vector3i(17, 18, 12)], "Модель получает каждый отрезок с исходными номерами фраз")
	service.requests.clear()
	service.primary.clear()
	service.audit.clear()
	service.story_part = 0
	phrases.clear()
	for index in range(1, 15):
		var subject := "Фигура %d" % index
		phrases.append(subject)
		service.primary.append({"part": 1, "kind": "prop", "subject": subject, "minimum": 1, "exact": true})
	service.primary.append({"part": 2, "kind": "prop", "subject": "Светильник", "minimum": 1, "exact": true})
	var dense := await service._plan_visuals(" и ".join(phrases) + ". Светильник")
	_check(dense.ok and dense.brief.motifs.size() == 15 and dense.brief.motifs.back().quote == "Светильник", "Заполненный ответ делится, а длинная фраза получает расширенную схему", str(dense))
	_check(Vector3i(1, 1, 36) in service.requests and Vector3i(2, 2, 12) in service.requests, "Повторный разбор ограничен фразой с заполненным ответом")
	service.queue_free()

func _test_visual_variants() -> void:
	var visual := LLMWorldService.VisualBrief
	var description := "На площади стоят красный и синий роботы."
	var basic := {"motifs": [{"part": 1, "subject": "роботы", "kind": "character", "minimum": 2, "exact": true}], "story_part": 0}
	var review := {"motifs": [
		{"part": 1, "subject": "роботы", "kind": "character", "variant": "красный", "minimum": 1, "exact": true},
		{"part": 1, "subject": "роботы", "kind": "character", "variant": "синий", "minimum": 1, "exact": true}
	], "story_part": 0}
	var brief: Dictionary = visual.bind(basic, visual.passages(description))
	visual.merge_missing(brief, visual.bind(review, visual.passages(description)))
	_check(brief.motifs.size() == 2 and brief.motifs[0].variant != brief.motifs[1].variant and brief.motifs.all(func(item): return item.minimum == 1), "Варианты с общим существительным сохраняют разные признаки и количества")

func _test_spatial_cardinal_edge() -> void:
	var placements := preload("res://scripts/generation/generated_model_placement.gd")
	var spatial := preload("res://scripts/generation/world_spatial_relations.gd")
	var red := {"x": 4, "z": 0, "w": 1, "d": 1, "model": {"id": "red", "interaction": 0}}
	var blue := {"x": 8, "z": 8, "w": 1, "d": 2, "model": {"id": "blue", "interaction": 0}, "relation": {"anchor": "red", "kind": "north"}, "solid": false}
	var plan := {"map": {"width": 12, "depth": 12}, "forms": [red, blue], "player_start": {"x": 1, "z": 1}}
	placements.place_outdoor_relations(plan)
	_check(red.z == 2 and spatial.matches(spatial.area(blue), red, "north"), "Опорная модель у края сдвигается на минимальное расстояние для запрошенной стороны света")

func _test_spatial_building_identity() -> void:
	var placements := preload("res://scripts/generation/generated_model_placement.gd")
	var spatial := preload("res://scripts/generation/world_spatial_relations.gd")
	var interior := {"entrance": "west", "layout": "hall", "furnishing": "hall"}
	var annex := {"x": 2, "z": 2, "w": 5, "d": 5, "interior": interior, "model": {"id": "m1"}}
	var pavilion := {"x": 12, "z": 5, "w": 5, "d": 5, "interior": interior, "model": {"id": "m2"}}
	var chair := {"x": 4, "z": 4, "w": 1, "d": 1, "solid": true, "model": {"id": "m3", "placement": "inside", "interaction": 0},
		"relation": {"anchor": "m2", "kind": "inside"}}
	placements.place_indoor({"forms": [annex, pavilion, chair], "player_start": {"x": 1, "z": 2}})
	_check(spatial.matches(spatial.area(chair), pavilion, "inside") and not spatial.matches(spatial.area(chair), annex, "inside"), "Мебель попадает в указанное здание даже при исходной позиции в соседнем")

func _test_spatial_reference() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.relations = [{"subject": "m2", "anchor": "m3", "kind": "north"}]
	var models := {
		"m1": {"recipe": {"name": "красный робот"}, "variant": "красный"},
		"m2": {"recipe": {"name": "синий робот"}, "variant": "синий"},
		"m3": {"recipe": {"name": "площадь"}}
	}
	var result := await service._plan_relations("На площади стоят красный и синий роботы. Синий робот стоит к северу от красного.", {"motifs": []}, models)
	_check(result.get("m2", {}).get("anchor") == "m1" and result["m2"].kind == "north", "Указанный цвет и падеж связывают сторону света с нужным вариантом объекта")
	var request := "Поставь деревянный домик и пень. Затем поговори с лесником Мироном в домике."
	service.relations = [{"subject": "m1", "anchor": "shape/stump", "kind": "near"}]
	var grounded := await service._plan_relations(request, {"motifs": [
		{"quote": "деревянный домик", "kind": "building"}, {"quote": "пень", "kind": "stump"}
	]}, {"m1": {"recipe": {"name": "лесник Мирон"}, "native_anchor": "shape/building", "context": "Затем поговори с лесником Мироном в домике."}})
	_check(grounded.get("m1", {}) == {"anchor": "shape/building", "kind": "inside"}, "Явное место разговора удерживает лесника внутри домика")
	service.queue_free()

func _test_repeated_model_locations() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	var landmark := {"part": 1, "subject": "обсерватория", "kind": "observatory", "minimum": 1, "exact": true}
	var lower := {"part": 2, "subject": "медный торшер", "kind": "furniture", "minimum": 1, "exact": true}
	var upper := {"part": 3, "subject": "медный торшер", "kind": "furniture", "minimum": 1, "exact": true}
	service.brief = {"story_part": 0, "motifs": [landmark, lower]}
	service.brief_review = {"story_part": 0, "motifs": [lower, upper]}
	service.blueprints.append({"size": [0.6, 1.65, 0.6], "motion": "still", "interaction": 0, "parts": [
		_recipe_part("Основание", "cylinder", [0, 0.04, 0], [0.9, 0.08, 0.9]),
		_recipe_part("Стойка", "cylinder", [0, 0.5, 0], [0.08, 0.86, 0.08]),
		_recipe_part("Абажур", "cone", [0, 0.87, 0], [0.8, 0.26, 0.8])]})
	service.plan = {
		"schema_version": "2.0", "world_name": "Обсерватория", "map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"forms": {"observatory": [{"x": 4, "z": 4, "w": 8, "d": 8, "h": 6.5, "y": 0, "surface": "stone",
			"color": "#776b60", "solid": true, "interior": {"entrance": "east", "layout": "hall", "furnishing": "hall"}}]},
		"player_start": {"x": 13, "z": 8}, "collectibles": [], "exit": null,
		"model_positions": {"m1": [{"x": 7, "z": 8, "heading": 0}], "m2": [{"x": 7, "z": 8, "heading": 0}]}
	}
	var description := "Каменная обсерватория с двумя этажами и внутренней лестницей. На первом этаже поставь медный торшер. На втором этаже поставь медный торшер."
	var result := await service.generate_world(description, {})
	var lamps: Array = result.get("world", {}).get("forms", []).filter(func(form): return form.has("model"))
	_check(result.ok and lamps.size() == 2 and service.blueprint_requests == 1, "Два размещения одного торшера используют одну сгенерированную геометрию", str(result.get("error", "")))
	_check(lamps.size() == 2 and lamps[0].floor == 1 and lamps[1].floor == 2 and lamps[0].model.parts == lamps[1].model.parts, "Найденное при перепроверке размещение сохраняет второй этаж и форму")
	var visual := LLMWorldService.VisualBrief
	var room_brief := visual.bind({"story_part": 0, "motifs": [
		{"part": 1, "kind": "furniture", "subject": "торшеру", "site": "в первой комнате", "minimum": 1, "exact": true},
		{"part": 1, "kind": "furniture", "subject": "торшеру", "site": "во второй комнате", "minimum": 1, "exact": true}
	]}, visual.passages("Поставь по одному торшеру в первой комнате и во второй комнате"))
	_check(room_brief.motifs.map(func(motif): return motif.get("room")) == ["room_1", "room_2"] and visual.distinct_placements(room_brief.motifs[0], room_brief.motifs[1]), "Две комнаты в одной фразе дают разные размещения предмета")
	service.queue_free()

func _test_scripted_gate_geometry() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.blueprints.append({"size": [0.4, 0.6, 0.4], "motion": "still", "interaction": 1, "parts": [
		_recipe_part("Основание", "box", [0.0, 0.1, 0.0], [1.0, 0.18, 1.0]),
		_recipe_part("Ось", "cylinder", [0.0, 0.22, 0.0], [0.2, 0.15, 0.2]),
		_recipe_part("Рычаг", "capsule", [0.1, 0.55, 0.0], [0.12, 0.6, 0.12])]})
	var story := {"stages": [{"action": "use", "target": "рычаг"}]}
	var result := await service._design_models("Рычаг снаружи открывает закрытые ворота пирамиды.", {"motifs": [
		{"quote": "рычаг", "kind": "prop", "minimum": 1, "exact": true},
		{"quote": "закрытые ворота пирамиды", "kind": "structure", "minimum": 1, "exact": true}
	]}, story, {"interior": true, "gate": true})
	_check(result.ok and result.get("models", {}).size() == 1 and result.models.m1.recipe.interaction == 1 and service.blueprint_requests == 1, "Сюжетные ворота не дублируются твёрдой моделью на подходе", str(result.get("error", "")))
	var description := "Рычаг снаружи открывает ворота пирамиды. Прочитай запись в дальней комнате."
	var layout_brief := LLMWorldService.VisualBrief.bind({"story_part": 2, "motifs": [
		{"part": 1, "subject": "Рычаг снаружи", "kind": "prop", "minimum": 1, "exact": true},
		{"part": 1, "subject": "Рычаг", "kind": "prop", "minimum": 1, "exact": true},
		{"part": 1, "subject": "пирамиды", "kind": "pyramid", "minimum": 1, "exact": true}
	]}, LLMWorldService.VisualBrief.passages(description))
	var draft := await service._design_models(description, layout_brief, story, {}, true)
	service.relations = [{"subject": "m1", "anchor": "shape/pyramid", "kind": "front_room"}]
	var relations := await service._plan_relations(description, layout_brief, draft.models)
	_check(draft.models.size() == 1 and draft.models.m1.recipe.placement == "outside" and relations.is_empty(),
		"Схема сохраняет один наружный рычаг при повторном упоминании и ошибочном указании комнаты")
	var mislabeled := await service._design_models(description, {"motifs": [
		{"quote": "рычаг снаружи", "kind": "structure", "minimum": 1, "exact": true},
		{"quote": "рычаг", "kind": "structure", "minimum": 1, "exact": true},
		{"quote": "надпись в дальней комнате", "kind": "structure", "minimum": 1, "exact": true}
	]}, {"stages": [{"action": "use", "target": "рычаг"}, {"action": "read", "target": "надпись на стене"}]}, {"gate": true, "interior": true}, true)
	_check(mislabeled.ok and mislabeled.models.size() == 1 and mislabeled.models.m1.recipe.kind == "prop" and mislabeled.models.m1.recipe.interaction == 1,
		"Ошибочные категории модели не превращают надпись и рычаг в препятствия")
	service.relations = [{"subject": "m1", "anchor": "shape/tree", "kind": "inside"}]
	var unbound: Dictionary = draft.models.duplicate(true)
	unbound.m1.recipe.placement = "any"
	var tree_relation := await service._plan_relations("Предмет внутри дерева", {"motifs": [{"kind": "tree", "quote": "дерево"}]}, unbound)
	_check(tree_relation.is_empty(), "Обычное дерево не становится помещением для квестовой цели")
	var castle_parts := LLMWorldService.VisualBrief.passages("Замок с открытым двором. Игрок входит с запада")
	var castle := LLMWorldService.VisualBrief.bind({"story_part": 0, "motifs": [
		{"part": 1, "subject": "Замок", "kind": "castle", "minimum": 1},
		{"part": 1, "subject": "открытым двором", "kind": "prop", "minimum": 1},
		{"part": 2, "subject": "входит с запада", "kind": "structure", "minimum": 1}
	]}, castle_parts)
	_check(castle.motifs.all(func(motif): return motif.kind not in LLMWorldService.VisualBrief.DESIGNED), "Двор и сторона входа учитываются при планировке без отдельной геометрии")
	var stairs_prompt := "Каменная обсерватория с двумя этажами, соединёнными реальной проходимой лестницей. На верхнем этаже — необязательная записка астронома. Снаружи тёмное небо."
	var stairs_brief := LLMWorldService.VisualBrief.bind({"story_part": 0, "motifs": [
		{"part": 1, "subject": "Каменная обсерватория", "kind": "observatory", "minimum": 1},
		{"part": 2, "subject": "проходимой лестницей", "kind": "structure", "minimum": 1},
		{"part": 3, "subject": "необязательная записка астронома", "kind": "structure", "minimum": 1},
		{"part": 4, "subject": "тёмное небо", "kind": "structure", "minimum": 1}
	]}, LLMWorldService.VisualBrief.passages(stairs_prompt))
	var stairs_models := await service._design_models(stairs_prompt, stairs_brief, {}, LLMWorldService.WorldRequirements.read(stairs_prompt), true)
	_check(stairs_models.ok and stairs_models.models.is_empty(), "Лестница между этажами и интерактивная записка не дублируются постройками")
	service.queue_free()

func _test_enterable_beacon() -> void:
	var data := {
		"schema_version": "2.0", "world_name": "Маяк",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 1}, "exit": null, "collectibles": [], "discoveries": [],
		"forms": [{"shape": "tower", "beacon_after": 2, "surface": "stone", "x": 8, "z": 8, "w": 3, "d": 3, "h": 7.0, "y": 0.0, "color": "#776b60", "solid": true,
			"interior": {"entrance": "south", "layout": "hall", "furnishing": "hall"}}],
		"story": {"stages": [
			{"action": "read", "objective": "Прочитай журнал", "target": "Журнал", "location": "Берег", "text": "Нужно включить маяк."},
			{"action": "use", "objective": "Включи маяк", "target": "Рубильник", "location": "Маяк", "text": "Маяк включён."}
		], "endings": []},
		"story_points": [{"x": 1, "z": 6}, {"x": 9, "z": 9}]
	}
	AppState.begin_world(data, "Маяк с доступным залом", "ai")
	var world := WorldBuilder.new()
	add_child(world)
	world.build(data)
	await get_tree().process_frame
	var beacon := world.find_child("LighthouseBeacon", true, false) as Node3D
	var starts_dark := is_instance_valid(beacon) and not beacon.visible
	AppState.advance_story()
	var after_reading := is_instance_valid(beacon) and not beacon.visible
	AppState.advance_story()
	_check(starts_dark and after_reading and beacon.visible, "Маяк с интерьером включает огонь после нужного сюжетного действия")
	world.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_generated_plan() -> void:
	var world := {
		"schema_version": "2.0", "world_name": "Канал",
		"map": {"width": 18, "depth": 12, "cell_size": 2.5},
		"environment": {"ground": "#285047", "sky": "#56B1EE", "light": "#EDE4AB", "fog": 0.008, "sun": 0.9},
		"player_start": {"x": 1, "z": 6},
		"forms": [{"shape": "box", "x": 7, "z": 0, "w": 2, "d": 12, "h": 5.5, "y": 0.0, "color": "#423A55", "solid": true}],
		"collectibles": [{"x": 5, "z": 10, "color": "#EDC028"}],
		"exit": {"x": 14, "z": 6, "color": "#63DBCD"}
	}
	_check(not WorldValidator.validate(world).valid, "Непроходимая цель в сгенерированном плане отклоняется")
	var canyon := world.duplicate(true)
	var requirements := LLMWorldService.WorldRequirements.read("Старт и выход на противоположных концах каньона.")
	LLMWorldService.WorldRequirements.apply(canyon, requirements)
	var repaired := GeneratedWorldPlan.prepare(canyon, {}, true, true)
	_check(repaired.valid and LLMWorldService.WorldRequirements.errors(canyon, requirements).is_empty() and canyon.exit.x == 16, "Поперечная стена не переносит выход с дальнего конца каньона")
	var longitudinal := world.duplicate(true)
	longitudinal.map = {"width": 12, "depth": 18, "cell_size": 2.5}
	longitudinal.forms[0].merge({"x": 0, "z": 7, "w": 12, "d": 2}, true)
	longitudinal.player_start = {"x": 6, "z": 16}
	longitudinal.exit = {"x": 6, "z": 1, "color": "#63DBCD"}
	LLMWorldService.WorldRequirements.apply(longitudinal, requirements)
	_check(GeneratedWorldPlan.prepare(longitudinal, {}, true, true).valid and longitudinal.exit.z == 1 and longitudinal.player_start.z == 16, "Выход и старт сохраняются для каньона вдоль Z с обратным маршрутом")
	var shrine := world.duplicate(true)
	shrine.map = {"width": 20, "depth": 20, "cell_size": 3.0}
	shrine.forms[0].merge({"x": 0, "z": 0, "w": 18, "d": 18}, true)
	shrine.player_start = {"x": 1, "z": 18}
	shrine.exit = {"x": 14, "z": 18, "color": "#63DBCD"}
	var narrow_rules := LLMWorldService.WorldRequirements.read("Выход за узким проходом.")
	_check(not LLMWorldService.WorldRequirements.errors(shrine, narrow_rules).is_empty(), "Обычный выход не удовлетворяет запросу на узкий проход")
	GeneratedWorldPlan.prepare(shrine)
	LLMWorldService.WorldRequirements.Features.finish_narrow_exit(shrine)
	_check(GeneratedWorldPlan.validate(shrine).valid and LLMWorldService.WorldRequirements.errors(shrine, narrow_rules).is_empty(), "Узкий проход помещается в две свободные полосы у края карты")
	var repaired_world := GeneratedWorldPlan.prepare(world)
	_check(repaired_world.valid and int(world.exit.x) == 14 and int(world.exit.z) == 6, "Генерация открывает обход стены и сохраняет положение выхода", str(repaired_world.errors))
	var large := world.duplicate(true)
	large.map.width = 100000
	large.map.depth = 80000
	large.forms[0].x = 50000
	large.forms[0].d = 80000
	large.exit.x = 99999
	large.exit.z = 70000
	_check(not GeneratedWorldPlan.validate(large).valid, "Стена разделяет две части большой карты")
	_check(GeneratedWorldPlan.prepare(large).valid and large.exit.x == 99999 and large.exit.z == 70000, "Восстановление маршрута на карте 100000 × 80000 сохраняет дальнюю цель")
	var crowded := world.duplicate(true)
	crowded.forms.clear()
	for shape in ["tree", "crystal", "sphere", "boulder"]:
		crowded.forms.append({"shape": shape, "x": 70, "z": 55, "w": 1, "d": 1, "h": 1.2, "y": 0.0, "color": "#776b60", "solid": true})
	var spaced := GeneratedWorldPlan.prepare(crowded, {}, true)
	var positions := {}
	for form in crowded.forms:
		positions[Vector2i(form.x, form.z)] = true
	_check(spaced.valid and crowded.forms.size() == 4 and positions.size() == 4, "Объекты с координатами за картой получают отдельные соседние клетки")
	crowded.forms[1].merge({"x": crowded.forms[0].x, "z": crowded.forms[0].z}, true)
	var separated := GeneratedWorldPlan.prepare(crowded, {}, true)
	_check(separated.valid and Vector2i(crowded.forms[1].x, crowded.forms[1].z) != Vector2i(crowded.forms[0].x, crowded.forms[0].z), "Разные наземные объекты расходятся при совпадении клеток внутри карты")
	world.forms[0].shape = "res://bad"
	_check(not WorldValidator.validate(world).valid, "Локальная схема отклоняет неизвестную форму")
	world.forms[0].shape = "box"
	world.collectibles = []
	AppState.begin_world(world, "", "ai")
	_check(AppState.can_exit(), "Выход без предметов открыт со старта")
	world.exit = null
	AppState.begin_world(world, "", "ai")
	_check(WorldValidator.validate(world).valid and not AppState.can_exit(), "Свободное исследование допускает мир без выхода")
	var campaign := world.duplicate(true)
	var unavailable := world.duplicate(true)
	unavailable.asset_placements = [{"id": "../Lantern.glb", "x": 1, "z": 2, "rotation": 0}]
	_check(not WorldValidator.validate(unavailable).valid, "Внешняя 3D-модель должна ссылаться на ID локальной библиотеки")
	unavailable.erase("asset_placements")
	unavailable.ground_texture = "t_00000000000000000000000000000000"
	_check(not WorldValidator.validate(unavailable).valid, "Мир отклоняет ссылку на отсутствующую текстуру")
	campaign.environment.fog = 0.08
	campaign.forms[0].y = 3.0
	campaign.forms.append({"shape": "box", "x": 7, "z": 0, "w": 2, "d": 12, "h": 0.5, "y": 5.5, "color": "#423A55", "solid": true})
	campaign.forms.append(campaign.forms[-1].duplicate())
	campaign.story = {"stages": [{"action": "talk", "target": "Сестра", "location": "Обсерватория", "objective": "Найди сестру", "text": "Я ждала тебя."}], "endings": [{"choice": "Вернуть рассвет", "result": "Часы снова идут."}]}
	campaign.story_points = [{"x": 14, "z": 6}]
	_check(GeneratedWorldPlan.prepare(campaign).valid and campaign.forms[0].y == 0.0 and campaign.forms[1].y == 5.5, "Отдельные формы заземляются, детали на опоре сохраняют высоту")
	_check(campaign.forms.size() == 2, "Повтор одной формы в ответе модели не создаёт накладывающиеся меши")
	_check(is_equal_approx(campaign.environment.fog, 0.04), "Туман модели приводится к диапазону рендера")
	_check(campaign.story_points[0].x == 14, "Доступ к сюжетному персонажу сохраняется на исходной стороне стены")
	AppState.begin_world(campaign, "", "ai")
	_check("Найди сестру" in AppState.objective_text(), "HUD получает сюжетную цель из плана")
	AppState.advance_story()
	_check(not AppState.story_completed(), "Сюжет ждёт выбора концовки")
	AppState.advance_story(0)
	_check(AppState.story_completed() and AppState.story_ending == "Часы снова идут.", "Выбор завершает сюжет заданной концовкой")
	AppState.clear_world()

func _test_ground_marker_matching() -> void:
	var placement := preload("res://scripts/generation/generated_model_placement.gd")
	var recipe := placement.reserve_model("prop", "any")
	recipe.merge({"id": "p1", "name": "Кристалл", "kind": "prop", "placement": "any"})
	var failures: Array[int] = []
	var fingerprints := PackedStringArray()
	var rng := RandomNumberGenerator.new()
	for seed in 200:
		rng.seed = seed
		var left := Vector2i(rng.randi_range(1, 7), rng.randi_range(1, 10))
		var right := Vector2i(rng.randi_range(12, 16), rng.randi_range(1, 10))
		var first := left + Vector2i.ONE
		var second := right + Vector2i.ONE
		var forms: Array[Dictionary] = []
		for cell: Vector2i in [left, right]:
			forms.append({"shape": "building", "surface": "wood", "x": cell.x, "z": cell.y, "w": 3, "d": 3, "h": 3.2, "y": 0.0, "color": "#776b60", "solid": true,
				"interior": {"entrance": "south", "layout": "hall", "furnishing": "hall"}})
		var spawn := first if seed % 2 == 0 else Vector2i(0, 0)
		var world := {"schema_version": "2.0", "world_name": "Два дома",
			"map": {"width": 20, "depth": 15, "cell_size": 2.5},
			"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
			"forms": forms, "player_start": {"x": spawn.x, "z": spawn.y}, "exit": {"x": second.x, "z": second.y, "color": "#ffffff"},
			"collectibles": [{"x": first.x, "z": first.y, "color": "#bbbbff", "model": recipe, "relation": {"anchor": "shape/building", "kind": "inside"}}],
			"discoveries": [{"x": first.x, "z": first.y, "title": "Журнал", "text": "Запись в первом доме."}]}
		var result := GeneratedWorldPlan.prepare(world)
		var item: Dictionary = world.collectibles[0]
		if not result.valid or Vector2i(int(item.x), int(item.z)) != second or world.discoveries[0].x != first.x or world.discoveries[0].z != first.y:
			failures.append(seed)
		fingerprints.append(JSON.stringify([world.player_start, world.exit, world.collectibles, world.discoveries]))
	_check(failures.is_empty(), "На 200 картах тесные комнаты получают свои цели, а старт и выход освобождают проход", str(failures.slice(0, 10)))
	print("GROUND ROUTE SWEEP: 200 seeds, %d failures, %s" % [failures.size(), "\n".join(fingerprints).sha256_text()])

func _test_repaired_world_traversal() -> void:
	var world := {
		"schema_version": "2.0", "world_name": "Проход вокруг стены",
		"map": {"width": 12, "depth": 12, "cell_size": 2.0},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.0, "sun": 0.9},
		"forms": [{"shape": "box", "x": 5, "z": 0, "w": 2, "d": 12, "h": 3.5, "y": 0, "color": "#586670", "solid": true}],
		"player_start": {"x": 2, "z": 11}, "collectibles": [], "exit": null
	}
	_check(not GeneratedWorldPlan.validate(world).valid, "Изолированный участок обнаруживается даже у карты без целей")
	world.exit = {"x": 9, "z": 11, "color": "#63DBCD"}
	var checked := GeneratedWorldPlan.prepare(world)
	_check(checked.valid and world.forms[0].solid and world.exit.x == 9, "В карте остаются стена и выход, а у края появляется проход", str(checked.errors))
	if not checked.valid:
		return
	AppState.begin_world(world, "", "ai")
	var builder := WorldBuilder.new()
	add_child(builder)
	builder.build(world)
	builder.player.set_control_enabled(false)
	var entered: Array[bool] = []
	builder.exit_reached.connect(func(): entered.append(true))
	for frame in 3:
		await get_tree().physics_frame
	var hit := builder.player.move_and_collide(Vector3.RIGHT * 14.0)
	for frame in 3:
		await get_tree().physics_frame
	_check(hit == null and not entered.is_empty() and AppState.can_exit(), "Капсула игрока проходит вокруг стены и активирует выход")
	builder.player.position.y = -10.0
	for frame in 3:
		await get_tree().physics_frame
	_check(builder.player.position.is_equal_approx(Vector3(-7.0, 0.08, 11.0)), "Падение за карту возвращает игрока в точку старта")
	builder.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_builtin_world_assets() -> void:
	var world := {
		"schema_version": "2.0", "world_name": "Снежные скалы",
		"map": {"width": 10, "depth": 10, "cell_size": 2.5},
		"environment": {"ground": "#dbe6f0", "sky": "#77aabb", "light": "#eeeedd", "fog": 0.006, "sun": 1.0, "ground_material": "snow"},
		"player_start": {"x": 1, "z": 1}, "collectibles": [], "exit": null,
		"forms": [
			{"shape": "pine", "x": 4, "z": 4, "w": 2, "d": 1, "h": 7.0, "y": 0.0, "color": "#2d7452", "solid": true},
			{"shape": "boulder", "x": 6, "z": 6, "w": 1, "d": 1, "h": 2.5, "y": 0.0, "color": "#677389", "solid": true},
		]
	}
	var builder := WorldBuilder.new()
	add_child(builder)
	var valid: bool = GeneratedWorldPlan.validate(world).valid
	builder.build(world)
	var terrain := builder.get_node("Floor").get_child(0) as MeshInstance3D
	var material := terrain.material_override as ShaderMaterial
	var snow := material.get_shader_parameter("pack_color") as Texture2D
	_check(valid and snow != null and "snow_02" in snow.resource_path and material.get_shader_parameter("pack_normal") is Texture2D and material.get_shader_parameter("pack_arm") is Texture2D, "Готовый мир автоматически использует набор карт материала снега")
	var pine := builder.find_child("BuiltinPine", true, false) as Node3D
	var rock := builder.find_child("BuiltinBoulder", true, false) as Node3D
	_check(pine != null and rock != null and VisualFactory.BuiltinModels.AssetLibrary.mesh_bounds(pine).size.is_equal_approx(Vector3(5, 7, 2.5)), "Встроенные сосна и скала загружены, модель сохраняет заданные размеры")
	builder.queue_free()
	world.environment.ground_material = "res://custom.png"
	_check(not GeneratedWorldPlan.validate(world).valid, "План может выбрать только встроенные типы земли")

func _test_builtin_animals() -> void:
	var visual := LLMWorldService.VisualBrief
	var description := "На поляне гуляют ровно две рыжие лисы. Рядом пасётся одна белая лошадь. Лиса с механическими лапами."
	var raw := {"motifs": [
		{"part": 1, "subject": "рыжие лисы", "kind": "creature", "minimum": 1, "exact": false},
		{"part": 2, "subject": "белая лошадь", "kind": "horse", "minimum": 1, "exact": false},
		{"part": 3, "subject": "Лиса", "kind": "fox", "minimum": 1, "exact": true}
	], "story_part": 0}
	var brief := visual.bind(raw, visual.passages(description))
	_check(brief.motifs.map(func(motif): return motif.kind) == ["fox", "white_horse", "creature"] and brief.motifs[0].minimum == 2 and brief.motifs[0].exact,
		"Обычные лисы и белая лошадь выбираются из пака, а механическая лиса остаётся генерацией")
	var animals := WorldBuilder.Animals
	var forms := []
	for index in animals.KINDS.size():
		forms.append({"shape": animals.KINDS[index], "x": index + 2, "z": 4, "w": 1, "d": 1, "h": 1.0, "y": 0.0, "color": "#677389", "solid": true})
	var data := {
		"schema_version": "2.0", "world_name": "Животные",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 1}, "exit": null, "collectibles": [], "forms": forms
	}
	visual.apply_animal_actions(data, brief)
	var valid: bool = GeneratedWorldPlan.prepare(data).valid
	var scene := WorldBuilder.new()
	add_child(scene)
	scene.build(data)
	var loaded := scene.find_children("Animal_*", "Node3D", true, false)
	var moving := 0
	for node in loaded:
		var player := node.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player and player.get_animation_list().size() >= 12 and player.is_playing():
			moving += 1
	_check(valid and moving == 12 and data.forms.all(func(form): return not form.solid), "Все 12 животных собираются с анимациями и оставляют маршрут свободным")
	var fox := scene.find_child("Animal_fox", true, false)
	var horse := scene.find_child("Animal_white_horse", true, false)
	var walk := fox.find_child("AnimationPlayer", true, false) as AnimationPlayer if fox else null
	var eat := horse.find_child("AnimationPlayer", true, false) as AnimationPlayer if horse else null
	_check(walk and eat and walk.current_animation.to_lower().ends_with("walk") and eat.current_animation.to_lower().ends_with("eating"),
		"Встроенные животные воспроизводят ходьбу и кормление по формулировке запроса")
	var restored: Dictionary = JSON.parse_string(JSON.stringify(data))
	_check(GeneratedWorldPlan.validate(restored).valid and restored.forms.any(func(form): return form.get("animal_action") == "walk"),
		"Сохранение хранит вид и выбранное движение животного")
	scene.queue_free()

func _test_interiors() -> void:
	var house := {"shape": "building", "x": 4, "z": 3, "w": 5, "d": 6, "h": 3.3, "y": 0.0, "color": "#586670", "solid": true,
		"interior": {"entrance": "south", "layout": "rooms", "furnishing": "archive"}}
	var world := {
		"schema_version": "2.0", "world_name": "Архив",
		"map": {"width": 17, "depth": 13, "cell_size": 2.5},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.008, "sun": 0.9},
		"player_start": {"x": 6, "z": 10}, "forms": [house], "collectibles": [], "exit": null,
		"discoveries": [{"x": 6, "z": 4, "title": "Письмо", "text": "Смотритель оставил ключ у себя."}]
	}
	_check(GeneratedWorldPlan.validate(world).valid, "Находка в дальней комнате доступна через вход и перегородку")
	var blocked := world.duplicate(true)
	blocked.forms.append({"shape": "box", "x": 6, "z": 6, "w": 1, "d": 1, "h": 3.3, "y": 0.0, "color": "#586670", "solid": true})
	_check(not GeneratedWorldPlan.validate(blocked).valid, "Проверка обнаруживает перекрытую дверь между комнатами")
	var access := GeneratedWorldPlan.prepare(blocked)
	_check(access.valid and blocked.discoveries[0].z == 4 and blocked.forms[1].solid and Vector2i(blocked.forms[1].x, blocked.forms[1].z) != Vector2i(6, 6), "Ремонт освобождает дверь и сохраняет находку в дальней комнате", str(access.errors))
	var misplaced := world.duplicate(true)
	misplaced.discoveries[0].x = 14
	misplaced.discoveries[0].z = 10
	misplaced.discoveries[0].room = "back"
	_check(not GeneratedWorldPlan.validate(misplaced).valid, "Находка на улице вне комнаты отклоняется")
	_check(GeneratedWorldPlan.prepare(misplaced).valid and misplaced.discoveries[0].z <= 5, "Координаты находки исправляются внутри дальней комнаты")
	var other_side := world.duplicate(true)
	other_side.forms[0].interior.entrance = "west"
	other_side.discoveries[0].x = 7
	_check(GeneratedWorldPlan.validate(other_side).valid, "Вход на западной стене меняет направление перегородки")
	var edge := world.duplicate(true)
	edge.forms[0].d = 10
	edge.player_start.x = 2
	_check(GeneratedWorldPlan.prepare(edge).valid and edge.forms[0].d == 9, "У входа на границе карты остаётся свободная клетка снаружи")
	var Requirements := preload("res://scripts/generation/world_requirements.gd")
	var obstructed := world.duplicate(true)
	obstructed.forms.append({"shape": "box", "surface": "stone", "x": 0, "z": 0, "w": 17, "d": 13, "h": 3.3, "y": 0.0, "color": "#586670", "solid": true})
	var primary := Requirements.apply(obstructed, Requirements.read("Архив, в который можно зайти с юга. Игрок начинает на улице."))
	_check(GeneratedWorldPlan.prepare(obstructed, primary).valid and not obstructed.forms[-1].solid and obstructed.discoveries[0].z == 4, "Форма на всю карту не перекрывает вход, комнаты и запрошенную находку")

func _test_prompt_requirements() -> void:
	var Requirements := preload("res://scripts/generation/world_requirements.gd")
	for exterior in [
		"Попасть в долину с севера. Два яруса скал с лестницей.",
		"Двухэтажный дом на фоне. Игрок гуляет у моря.",
		"Дом в два этажа на фоне. Лестница на пляже ведёт к воде.",
		"Лесная поляна без зданий. Вход на тропу с севера, дальше деревянная лестница.",
		"Зайти в долину возле дома. На холме стоят закрытые ворота и рычаг.",
		"Двухэтажная обсерватория с лестницей, только снаружи. Вид с запада.",
		"Walk to the entrance of the canyon from the east. No interiors."
	]:
		var rules := Requirements.read(exterior)
		_check(not rules.has("interior") and not rules.has("entrance") and not rules.has("floors"), "Наружный мир не получает ограничений интерьера", exterior)
	var pyramid := Requirements.read("Создай каменную пирамиду среди песчаных дюн. Игрок входит с запада, читает надпись в дальней комнате и ищет проходимый путь к выходу.")
	_check(pyramid.get("entrance") == "west" and pyramid.get("layout") == "rooms" and pyramid.get("interior_discovery", false) and pyramid.get("exit", false) and "pyramid" in LLMWorldService.VisualBrief.shapes({"motifs": []}, pyramid), "План пирамиды сохраняет свою форму, западный вход, две камеры и выход")
	var mislabeled := LLMWorldService.VisualBrief.bind({"motifs": [{"part": 1, "kind": "building", "minimum": 1}], "story_part": 0}, PackedStringArray(["Каменная пирамида в пустыне"]))
	_check(mislabeled.motifs[0].kind == "pyramid" and not Requirements.read("Дюны без пирамид").has("landmark"), "Названная пирамида сохраняет форму при ошибке модели, а запрет пирамид остаётся в силе")
	var excluded := Requirements.read("Свободная прогулка по скалам без каменных зданий, теплиц и обсерваторий.")
	_check(excluded.get("forbid_buildings", false) and not excluded.has("landmark") and excluded.get("features", []).is_empty(), "Запрет зданий убирает противоречащее требование к ориентиру")
	var mistaken := LLMWorldService.VisualBrief.bind({"motifs": [{"part": 1, "kind": "tower", "minimum": 1}], "story_part": 0}, PackedStringArray(["У входа в долину есть деревянная лестница"]))
	_check("tower" not in LLMWorldService.VisualBrief.shapes(mistaken, {}), "Лестница снаружи не превращается в башню даже при ошибке визуального плана")
	var garden := LLMWorldService.VisualBrief.bind({"motifs": [{"part": 1, "kind": "composition", "minimum": 3}], "story_part": 0}, PackedStringArray(["Вокруг дома несколько деревьев"]))
	_check(garden.motifs[0].kind == "tree" and garden.motifs[0].minimum == 3, "Деревья рядом с открываемым домом сохраняют свою форму")
	var rules := Requirements.read("Без сюжета, предметов и выхода. В архив можно зайти с севера. Внутри две комнаты. Игрок начинает на улице, записка в дальней комнате.")
	_check(rules.get("entrance") == "north" and rules.get("layout") == "rooms" and rules.get("discovery_room") == "back" and rules.get("collectible_count") == 0 and rules.get("exit") == false, "Явные ограничения извлекаются из русского описания")
	var tiny := {"shape": "building", "surface": "stone", "x": 0, "z": 0, "w": 1, "d": 2, "h": 2.0, "y": 0.0, "solid": true, "color": "#677389"}
	var world := {"map": {"width": 15, "depth": 12}, "forms": [tiny], "player_start": {"x": 1, "z": 2}, "discoveries": [{"room": "front"}]}
	Requirements.apply(world, rules)
	_check(tiny.interior.entrance == "north" and tiny.d >= 5 and tiny.w >= 3 and tiny.z >= 1 and tiny.h >= 2.65 and world.player_start.z == 0 and world.discoveries[0].room == "back", "Архив сохраняет северный вход, размер двух комнат и уличный старт")
	var water := {"shape": "building", "surface": "water", "x": 0, "z": 0, "w": 16, "d": 16, "h": 0.3, "color": "#4c97aa"}
	var deck := {"shape": "building", "surface": "wood", "x": 0, "z": 0, "w": 16, "d": 16, "h": 2.5, "color": "#7a4b32"}
	var lagoon := {"map": {"width": 16, "depth": 16}, "forms": [water, deck]}
	Requirements.apply(lagoon, Requirements.read("Бирюзовая вода лагуны, деревянный настил вдоль берега."))
	_check(water.shape == "box" and deck.shape == "box" and min(deck.w, deck.d) == 1 and deck.h <= 0.12 and not Rect2i(water.x, water.z, water.w, water.d).intersects(Rect2i(deck.x, deck.z, deck.w, deck.d)), "Настил лежит вдоль берега и не накрывает лагуну")
	var station := {"schema_version": "2.0", "world_name": "Депо", "map": {"width": 13, "depth": 13, "cell_size": 2.5},
		"environment": {"ground": "#808080", "sky": "#808080", "light": "#eeeedd", "sun": 1.0, "fog": 0.006},
		"player_start": {"x": 1, "z": 1}, "forms": [], "exit": null, "collectibles": [],
		"discoveries": [{"x": 0, "z": 1, "title": "Порядок погрузки", "text": "Перенеси ящики после смены."}]}
	var depot_rules := Requirements.read("В депо можно зайти с севера. Внутри две комнаты. В дальней комнате записка о погрузке. На улице длинный деревянный настил. Свет раннего утра.")
	var interior := Requirements.apply(station, depot_rules)
	var prepared := GeneratedWorldPlan.prepare(station, interior)
	_check(prepared.valid and Requirements.errors(station, depot_rules).is_empty() and interior.get("shape") == "station", "Генерация создаёт пропущенный интерьер и восстанавливает место запрошенной записки")
	var crater := station.duplicate(true)
	crater.discoveries = []
	crater.forms = [{"shape": "cone", "surface": "stone", "x": 0, "z": 0, "w": 13, "d": 13, "h": 9.0,
		"y": 0.0, "color": "#2f3034", "solid": true}]
	var crater_rules := Requirements.read("Свободное исследование. Вулканический кратер, чёрные каменные конусы по краям, поверхность лавы в центре.")
	Requirements.apply(crater, crater_rules)
	_check(GeneratedWorldPlan.prepare(crater, {}, true).valid and Requirements.errors(crater, crater_rules).is_empty(), "Слишком широкий конус на краю кратера не блокирует всю карту")

func _test_game_rules(baseline: Dictionary) -> void:
	var rules := GameRules.new()
	_check(rules.collect_once("one"), "Первый сбор предмета засчитывается")
	_check(not rules.collect_once("one") and rules.count() == 1, "Повторный сбор предмета не засчитывается")
	_check(not rules.exit_allowed(), "Выход закрыт при 1/3")
	rules.collect_once("two")
	rules.collect_once("three")
	_check(rules.exit_allowed(), "Выход открыт только при 3/3")
	rules.reset()
	_check(rules.count() == 0 and not rules.exit_allowed(), "Повторная игра полностью сбрасывает правила")

	AppState.begin_world(baseline, "Автотест", "demo")
	_check(AppState.collect("item_1"), "Глобальное состояние принимает уникальный предмет")
	_check(not AppState.collect("item_1"), "Глобальное состояние отклоняет дубликат")
	AppState.collect("item_2")
	_check(not AppState.can_exit(), "Глобальный выход закрыт при 2/3")
	AppState.collect("item_3")
	_check(AppState.can_exit(), "Глобальный выход активируется при 3/3")
	AppState.reset_for_replay()
	_check(AppState.collected_ids.is_empty() and not AppState.can_exit(), "Replay сбрасывает счётчик и выход")

func _test_save_and_load(baseline: Dictionary) -> void:
	var saved := SaveService.save_world(baseline, "Описание из автоматического теста", "test")
	_check(bool(saved.ok), "Сгенерированный JSON сохраняется в user://")
	if saved.ok:
		var loaded := SaveService.load_world(str(saved.path))
		_check(bool(loaded.ok) and WorldValidator.validate(loaded.world).valid, "Сохранённый мир повторно загружается и валидируется")
	_check(not SaveService.load_world("C:/Windows/system.ini").ok, "Загрузка произвольного системного пути запрещена")
	var history := SaveService.load_descriptions()
	_check("Описание из автоматического теста" in history, "История пользовательских описаний сохраняется")

func _test_logging() -> void:
	var marker := "AUTOMATED_TEST_LOG_%d" % Time.get_ticks_msec()
	AppLogger.info(marker)
	var file := FileAccess.open(AppLogger.LOG_PATH, FileAccess.READ)
	_check(file != null, "Журнал приложения создаётся при первой записи")
	var content := file.get_as_text() if file else ""
	_check(marker in content, "Журнал приложения сохраняет сообщение")

func _test_player_contract() -> void:
	var player_scene := load("res://scenes/player/player.tscn") as PackedScene
	var player := player_scene.instantiate() as CharacterBody3D
	_check(player != null, "Игрок использует CharacterBody3D")
	var collision := player.get_node_or_null("Collision") as CollisionShape3D
	_check(collision != null and collision.shape is CapsuleShape3D, "У игрока есть физическая капсула")
	_check(player.get_node_or_null("Head/Camera3D") is Camera3D, "У игрока есть FPS-камера")
	_check(player.is_in_group("player"), "Игрок находится в collision-группе player")
	for action in ["move_forward", "move_back", "move_left", "move_right", "jump", "sprint", "interact", "pause"]:
		_check(InputMap.has_action(action), "Input Map содержит действие %s" % action)
	player.free()

func _test_forest_visual_grounding() -> void:
	var visual := LLMWorldService.VisualBrief
	var rng := RandomNumberGenerator.new()
	var failures: Array[int] = []
	var fingerprints := PackedStringArray()
	for seed in 200:
		rng.seed = seed
		var trees := rng.randi_range(25, 100)
		var forest: String = ["волшебный лес", "сказочный лес", "туманный лес"][seed % 3]
		var parts := PackedStringArray(["Создай %s 50 × 50 м на рассвете: %d деревьев" % [forest, trees], "пеньки и зайцы"])
		var brief := visual.bind({"motifs": [
			{"part": 1, "subject": forest, "kind": ["terrain_form", "structure", "prop"][seed % 3], "minimum": 1},
			{"part": 2, "subject": "пеньки", "kind": "prop", "minimum": 1},
			{"part": 2, "subject": "зайцы", "kind": "creature", "minimum": 1}
		], "story_part": 0}, parts)
		var kinds: Array = brief.motifs.map(func(motif): return motif.kind)
		var tree: Array = brief.motifs.filter(func(motif): return motif.kind == "tree")
		if kinds.any(func(kind): return kind in visual.DESIGNED) or not kinds.has("rabbit") or not kinds.has("stump") or tree.size() != 1 or tree[0].minimum != trees:
			failures.append(seed)
		fingerprints.append(JSON.stringify(brief))
	_check(failures.is_empty(), "На 200 вариантах лес остаётся биомом, обычные зайцы и пни используют готовые формы", str(failures.slice(0, 10)))
	print("FOREST VISUAL SWEEP: 200 seeds, %d failures, %s" % [failures.size(), "\n".join(fingerprints).sha256_text()])
	var custom := visual.bind({"motifs": [
		{"part": 1, "subject": "механический заяц с медными ушами", "kind": "creature", "minimum": 1}
	], "story_part": 0}, PackedStringArray(["Механический заяц с медными ушами."]))
	_check(custom.motifs.size() == 1 and custom.motifs[0].kind == "creature", "Необычная внешность животного сохраняется как индивидуальная модель")
	var recipe := preload("res://scripts/generation/generated_model_placement.gd").reserve_model("terrain_form", "any")
	recipe.merge({"name": "Каменный рельеф", "id": "m1", "kind": "terrain_form", "placement": "any"})
	recipe.parts[0].p = [-0.9, 0.3, 0.6]
	recipe.parts[1].p = [0.8, 0.9, -0.5]
	recipe.parts[2].s = [1.9, 1.8, 1.2]
	var size := Vector3(2.5, 1.4, 2.5)
	var root := Node3D.new()
	add_child(root)
	var rendered := preload("res://scripts/generation/generated_model_visuals.gd").build(root, recipe, Vector3.ZERO, size, 0.0)
	var visible_bounds := preload("res://scripts/generation/asset_library.gd").mesh_bounds(rendered)
	var envelope := AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size).grow(0.001)
	_check(envelope.encloses(visible_bounds), "Видимая геометрия помещается в границы, зарезервированные схемой карты", str(visible_bounds))
	root.free()
	var crystal := preload("res://scenes/objects/collectible.tscn").instantiate() as Collectible
	recipe.merge({"name": "лесной кристалл", "kind": "prop"}, true)
	crystal.configure("generated", "visual_test", Color.WHITE, "", recipe)
	var facets := crystal.find_children("*", "MeshInstance3D", true, false)
	_check(facets.any(func(node): return node.mesh is CylinderMesh and node.mesh.radial_segments == 6), "Кубическая заготовка лесного кристалла получает огранённую форму")
	crystal.free()

func _test_accessible_building_groups() -> void:
	var visual := LLMWorldService.VisualBrief
	var requirements := LLMWorldService.WorldRequirements
	var description := "Создай волшебный лес 50 × 50 м на рассвете: 80 деревьев, три деревянных домика с интерьерами, светящиеся грибы, пеньки и зайцы. Собери три лесных кристалла. Затем поговори с лесником Мироном в домике."
	var phrases := visual.passages(description)
	var raw := {"motifs": [{"part": phrases.size(), "subject": "лесником Мироном", "variant": "Затем поговори", "kind": "character", "minimum": 1, "exact": true}], "story_part": phrases.size()}
	var brief := visual.bind(raw, phrases)
	var person: Array = brief.motifs.filter(func(motif): return motif.kind == "character")
	_check(person.size() == 1 and person[0].quote == "лесником Мироном" and person[0].placement == "inside" and person[0].native_anchor == "shape/building" and not person[0].has("variant"), "Место разговора сохраняется отдельно от имени лесника")
	var architectural := visual.bind({"motifs": [
		{"part": 1, "kind": "terrain_form", "minimum": 1, "exact": false},
		{"part": 1, "subject": "пустыней", "kind": "prop", "minimum": 1, "exact": false},
		{"part": 2, "subject": "две комнаты", "kind": "structure", "minimum": 1, "exact": false}
	], "story_part": 0}, PackedStringArray(["Создай каменную пирамиду 50 × 50 м вместе с окружающей пустыней и дюнами", "Западный вход ведёт в две комнаты"]))
	_check(not architectural.motifs.any(func(motif): return motif.kind in visual.DESIGNED) and architectural.motifs.any(func(motif): return motif.kind == "pyramid"), "Пустыня и внутренние комнаты не создают лишние модели вокруг пирамиды")
	var pickup_brief := visual.bind({"motifs": [
		{"part": 1, "subject": "Собери три лесных кристалла", "kind": "pickup", "minimum": 1, "exact": false},
		{"part": 2, "subject": "лесником", "kind": "character", "minimum": 1, "exact": true}
	], "story_part": 0}, PackedStringArray(["Собери три лесных кристалла", "Затем поговори с лесником Мироном в домике"]))
	_check(pickup_brief.motifs[0].quote == "три лесных кристалла" and pickup_brief.motifs[0].minimum == 3 and pickup_brief.motifs[1].quote == "лесником Мироном", "Команда сбора не входит в имя предмета, а имя персонажа сохраняется целиком")
	var groups := visual.accessible_groups(brief)
	_check(groups.get("building") == {"count": 3, "surface": "wood"}, "Явное требование интерьера применяется ко всем трём деревянным домикам")
	var service := LLMWorldService.new()
	var schema := service._local_world_schema()
	service.free()
	visual.group_schema(schema, {"building": 3}, brief.motifs, groups)
	var fields: Dictionary = schema.properties.forms.properties.building.items.properties
	_check(fields.interior.get("type") == "object" and fields.surface.get("const") == "wood", "Схема требует интерьер и дерево для каждого из трёх домиков")
	var world := {"schema_version": "2.0", "world_name": "Лес", "map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 1}, "forms": [], "collectibles": [], "exit": null}
	for area in [Rect2i(11, 8, 9, 9), Rect2i(19, 19, 1, 1), Rect2i(19, 15, 1, 5)]:
		world.forms.append({"shape": "building", "surface": "stone", "x": area.position.x, "z": area.position.y, "w": area.size.x, "d": area.size.y, "h": 3.2, "y": 0.0, "color": "#776b60", "solid": true})
	var mushroom := {"shape": "mushroom", "surface": "wood", "x": 5, "z": 4, "w": 1, "d": 1, "h": 0.6, "y": 0.0, "color": "#f2815b", "solid": false}
	world.forms.append(mushroom)
	var rules := requirements.read("Волшебный лес на рассвете с тремя деревянными домиками с интерьерами и светящиеся грибы.")
	rules.accessible_groups = groups
	_check(not requirements.errors(world, rules).is_empty(), "План с глухими домиками отклоняется")
	var primary := requirements.apply(world, rules)
	var checked := GeneratedWorldPlan.prepare(world, primary, true)
	var issues := requirements.errors(world, rules)
	var cabins: Array = world.forms.filter(func(form): return form.shape == "building")
	_check(checked.valid and issues.is_empty() and cabins.size() == 3 and cabins.all(func(form): return form.get("interior") is Dictionary and form.surface == "wood"), "Сборка делает все три интерьера проходимыми даже после неудачной планировки", str(checked.errors) + " " + str(issues))
	var root := Node3D.new()
	add_child(root)
	VisualFactory.build_nature(root, "mushroom", Vector3.ONE, Vector3.ZERO, Color.html(mushroom.color), mushroom.get("glow", false))
	var meshes := root.find_children("*", "MeshInstance3D", true, false)
	var emissions := meshes.any(func(instance):
		var material: Material = instance.get_active_material(0)
		return material is ShaderMaterial and float(material.get_shader_parameter("cap_emission")) > 0.0
	)
	_check(mushroom.get("glow", false) and emissions and not requirements.read("Лес без светящихся грибов.").has("glowing_mushrooms"), "Запрошенное свечение грибов сохраняется в плане и передаётся материалу шляпки")
	root.queue_free()

func _test_player_physics() -> void:
	var arena := Node3D.new()
	arena.name = "PhysicsTestArena"
	get_tree().root.add_child(arena)
	var floor := StaticBody3D.new()
	floor.collision_layer = 1
	arena.add_child(floor)
	VisualFactory.add_collision_box(floor, Vector3(20, 0.4, 20), Vector3(0, -0.2, 0))
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	arena.add_child(wall)
	VisualFactory.add_collision_box(wall, Vector3(4, 3, 0.5), Vector3(0, 1.5, -2.0))
	var player := (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as FPSPlayer
	arena.add_child(player)
	for frame in 5:
		await get_tree().physics_frame
	_check(player.is_on_floor(), "Игрок корректно определяется на полу")
	var start_z := player.position.z
	Input.action_press("move_forward")
	for frame in 12:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	_check(player.position.z < start_z - 0.05, "WASD фактически перемещает CharacterBody3D")
	Input.action_press("move_forward")
	for frame in 90:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	_check(player.position.z > -1.75 and player.position.z < -0.7, "Физическая капсула останавливается у стены и не проходит сквозь неё")
	player.position = Vector3.ZERO
	player.velocity = Vector3.ZERO
	for frame in 5:
		await get_tree().physics_frame
	Input.action_press("jump")
	await get_tree().physics_frame
	Input.action_release("jump")
	var highest_y := player.position.y
	for frame in 18:
		await get_tree().physics_frame
		highest_y = maxf(highest_y, player.position.y)
	_check(highest_y > 0.2, "Space фактически запускает прыжок с гравитацией")
	var old_yaw := player.rotation.y
	var old_pitch := player.head.rotation.x
	player._apply_mouse_look(Vector2(24, 12))
	_check(not is_equal_approx(player.rotation.y, old_yaw) and not is_equal_approx(player.head.rotation.x, old_pitch), "Движение мыши изменяет yaw и ограниченный pitch камеры")
	player._apply_mouse_look(Vector2(0, 100000))
	_check(player.head.rotation.x >= deg_to_rad(-86.01), "Вертикальный обзор мышью ограничен углом 86°")
	var pause_seen := [false]
	player.pause_requested.connect(func(): pause_seen[0] = true)
	var pause_event := InputEventAction.new()
	pause_event.action = "pause"
	pause_event.pressed = true
	player._unhandled_input(pause_event)
	_check(bool(pause_seen[0]), "Esc вызывает сигнал паузы")
	arena.queue_free()
	await get_tree().process_frame

func _test_animated_characters() -> void:
	var labels := {"Страж": "AnimatedKnight", "Маг": "AnimatedMage", "Смотрительница Мира": "AnimatedRogue"}
	var stage := {"action": "talk", "objective": "Поговорить", "location": "Двор", "target": "Страж", "text": "Добро пожаловать."}
	AppState.begin_world({"story": {"stages": [stage], "endings": []}}, "", "ai")
	var player := Node3D.new()
	add_child(player)
	player.position = Vector3(3, 0, 0)
	var opened: Array = []
	var record_dialogue := func(data): opened.append(data)
	AppState.story_opened.connect(record_dialogue)
	for name in labels:
		var target := StoryTarget.new()
		var data := stage.duplicate()
		data.target = name
		target.configure(0, data)
		add_child(target)
		var motion := target.motion
		var model := target.model.get_node_or_null(NodePath(labels[name]))
		var idle := motion.get_animation(&"Idle")
		var skeleton := model.find_children("*", "Skeleton3D", true, false).front() as Skeleton3D if model else null
		var bounds := VisualFactory.BuiltinModels.AssetLibrary.mesh_bounds(target.model, Transform3D.IDENTITY, true)
		_check(skeleton != null and is_equal_approx(bounds.size.y, 1.82) and idle.loop_mode == Animation.LOOP_LINEAR and motion.has_animation(&"Walking_A"), "Модель с позой ожидания и ходьбой загружена: %s" % name)
		if name == "Страж":
			target.interact(player)
			motion.advance(0.25)
			_check(motion.current_animation == &"Interact" and opened.size() == 1 and is_equal_approx(target.model.rotation.y, PI / 2.0), "Во время разговора NPC поворачивается и воспроизводит жест")
			motion.advance(motion.current_animation_length)
			_check(motion.current_animation == &"Idle", "После жеста NPC возвращается к ожиданию")
		target.queue_free()
		await get_tree().process_frame
	AppState.story_opened.disconnect(record_dialogue)
	player.queue_free()
	AppState.clear_world()

func _test_generated_architecture_physics() -> void:
	var Requirements := preload("res://scripts/generation/world_requirements.gd")
	var Stairs := preload("res://scripts/generation/interior_stairs.gd")
	var world := {
		"schema_version": "2.0", "world_name": "Обсерватория",
		"map": {"width": 12, "depth": 12, "cell_size": 2.5},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.008, "sun": 0.9},
		"player_start": {"x": 5, "z": 9},
		"forms": [{"shape": "observatory", "x": 3, "z": 3, "w": 5, "d": 5, "h": 3.5, "y": 0.0, "color": "#586670", "solid": true}],
		"collectibles": [], "exit": null,
		"discoveries": [{"x": 4, "z": 4, "title": "Записка астронома", "text": "Звёзды видны над хребтом."}]
	}
	var prompt := "Обсерватория с двумя этажами и проходимой лестницей. На верхнем этаже — записка астронома."
	world.map.cell_size = 2.0
	var rules := Requirements.read(prompt)
	Requirements.apply(world, rules)
	var valid: bool = GeneratedWorldPlan.prepare(world).valid
	_check(valid and Requirements.errors(world, rules).is_empty() and world.discoveries[0].get("floor") == 2, "Промпт строит второй этаж и переносит записку за пределы лестничного проёма")
	var builder := WorldBuilder.new()
	AppState.begin_world(world, prompt, "ai")
	add_child(builder)
	builder.build(world)
	var plan := GeneratedWorldPlan.InteriorPlan.new(world.forms[0])
	builder.player.position = builder._cell_position(plan.stair_approach.x, plan.stair_approach.y) + Vector3.UP * 0.06
	builder.player.rotation = Vector3.ZERO
	for index in 4:
		await get_tree().physics_frame
	var entry_hit := builder.player.move_and_collide(Vector3.LEFT * world.map.cell_size)
	_check(entry_hit == null, "Капсула входит на нижнюю площадку лестницы сбоку при размере клетки 2 м")
	Input.action_press("move_back")
	for index in 100:
		await get_tree().physics_frame
	Input.action_release("move_back")
	_check(absf(builder.player.position.y - Stairs.FLOOR_HEIGHT) < 0.15 and builder.player.is_on_floor(), "Игрок поднимается по лестнице пешком", str(builder.player.position))
	var raised := builder.get_children().any(func(node): return node is StoryTarget and is_equal_approx(node.position.y, Stairs.FLOOR_HEIGHT))
	_check(raised, "У записки есть физическая позиция на втором этаже")
	Input.action_press("move_forward")
	for index in 100:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	_check(builder.player.position.y < 0.14 and builder.player.is_on_floor(), "Игрок спускается на первый этаж пешком", str(builder.player.position))
	builder.queue_free()
	await get_tree().process_frame

	world.map.cell_size = 2.5
	world.discoveries = []
	world.forms[0].erase("interior")
	world.forms[0].shape = "building"
	world.story = {"stages": [
		{"action": "talk", "target": "Страж", "location": "Двор", "objective": "Поговори со стражем", "text": "Ключ к проходу рядом."},
		{"action": "use", "target": "Рычаг", "location": "Двор", "objective": "Активируй рычаг", "text": "Ворота открываются."},
		{"action": "talk", "target": "Картограф", "location": "Замок", "objective": "Поговори с картографом", "text": "Вот карта."}
	], "endings": []}
	world.story_points = [{"x": 3, "z": 10}, {"x": 7, "z": 9}, {"x": 5, "z": 6}]
	prompt = "Во дворе замка активируй рычаг. До активации физически закрытые ворота, за ними в замке картограф."
	rules = Requirements.read(prompt)
	Requirements.apply(world, rules)
	valid = GeneratedWorldPlan.prepare(world).valid
	_check(valid and Requirements.errors(world, rules).is_empty() and world.forms[0].interior.get("gate_after") == 2, "План привязывает запертые ворота к рычагу и помещает цель за ними")
	var impossible := world.duplicate(true)
	impossible.story_points[1] = {"x": 4, "z": 6}
	_check(not GeneratedWorldPlan.validate(impossible).valid, "План с рычагом за своими закрытыми воротами отклоняется")
	var placement := LLMWorldService.ModelPlacement
	var lever := placement.reserve_model("prop", "outside")
	lever.merge({"id": "m1", "name": "Рычаг", "kind": "prop", "placement": "outside", "interaction": 2}, true)
	var anchor: String = "shape/" + impossible.forms[0].shape
	var attached := placement.attach(impossible, {"m1": {"recipe": lever, "minimum": 1, "maximum": 1}},
		{"m1": [{"x": 5, "z": 9, "heading": 0, "w": 3, "d": 3}]}, {"m1": {"anchor": anchor, "kind": "entrance"}})
	var repaired := GeneratedWorldPlan.prepare(impossible)
	var lever_target: Dictionary = impossible.story_points[1]
	var lever_pos := Rect2i(int(lever_target.x), int(lever_target.z), 1, 1)
	_check(attached.is_empty() and repaired.valid and LLMWorldService.Spatial.matches(lever_pos, impossible.forms[0], "entrance"),
		"Рычаг, поставленный в занятую клетку, остаётся доступен у входа до открытия ворот", str(repaired.errors))
	builder = WorldBuilder.new()
	AppState.begin_world(world, prompt, "ai")
	add_child(builder)
	builder.build(world)
	for index in 3:
		await get_tree().physics_frame
	var space := builder.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(-1.25, 1.0, 6.0), Vector3(-1.25, 1.0, 3.5), 1)
	var contact := space.intersect_ray(ray)
	_check(not contact.is_empty() and contact.collider.name == "StoryGate", "Закрытые ворота физически блокируют дверной проём")
	AppState.advance_story()
	await get_tree().physics_frame
	_check(not space.intersect_ray(ray).is_empty(), "Разговор со стражем оставляет ворота запертыми")
	AppState.advance_story()
	for index in 3:
		await get_tree().physics_frame
	_check(space.intersect_ray(ray).is_empty(), "Рычаг убирает коллизию ворот и открывает проход")
	builder.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_multistory_interiors() -> void:
	var requirements := preload("res://scripts/generation/world_requirements.gd")
	var stairs := preload("res://scripts/generation/interior_stairs.gd")
	var interior_plan := preload("res://scripts/generation/interior_plan.gd")
	var prompt := "Четырёхэтажный маяк, вход с юга. Внутри винтовая лестница. Журнал на четвёртом этаже."
	var rules := requirements.read(prompt)
	_check(rules.get("floors") == 4 and rules.get("stairs") == "spiral" and rules.get("discovery_floor") == 4, "Запрос задаёт винтовую лестницу и журнал на четвёртом этаже")
	var visual := LLMWorldService.VisualBrief
	var house_prompt := "Трёхэтажный деревянный дом, две комнаты на каждом этаже, прямая лестница внутри, вход с юга. На первом этаже гостиная. На втором этаже кухня. На третьем этаже спальня."
	var house_rules := requirements.read(house_prompt)
	var fragments := visual.passages(house_prompt)
	var house := visual.bind({"motifs": [
		{"part": 1, "subject": "деревянный дом", "kind": "building", "minimum": 1},
		{"part": 2, "subject": "комнаты на каждом этаже", "kind": "structure", "minimum": 2},
		{"part": 2, "subject": "комнаты", "kind": "structure", "minimum": 2},
		{"part": 3, "subject": "прямая лестница внутри", "kind": "furniture", "minimum": 1},
		{"part": 4, "subject": "вход с юга", "kind": "prop", "minimum": 1},
		{"part": 5, "subject": "гостиная", "kind": "structure", "minimum": 1},
		{"part": 6, "subject": "кухня", "kind": "furniture", "minimum": 1},
		{"part": 7, "subject": "спальня", "kind": "structure", "minimum": 1}
	], "story_part": 0}, fragments)
	_check(not house.motifs.any(func(motif): return motif.kind in visual.DESIGNED), "Комнаты, вход и лестница из промпта становятся частью схемы дома")
	_check(house_rules.floors == 3 and house_rules.layout == "rooms" and house_rules.floor_furnishings == {1: "living", 2: "kitchen", 3: "bedroom"}, "Дом сохраняет назначение каждого этажа из промпта")
	var world := {
		"schema_version": "2.0", "world_name": "Маяк",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"forms": [{"shape": "tower", "x": 4, "z": 4, "w": 6, "d": 6, "h": 4.0, "y": 0.0, "surface": "stone",
			"color": "#776b60", "solid": true}],
		"player_start": {"x": 7, "z": 12}, "collectibles": [], "exit": null,
		"discoveries": [{"x": 5, "z": 5, "title": "Журнал", "text": "Корабль прибудет утром."}]
	}
	var tower := requirements.apply(world, rules)
	var validation := GeneratedWorldPlan.prepare(world, tower, true)
	_check(validation.valid and requirements.errors(world, rules).is_empty() and WorldValidator.validate(world).valid, "Маяк проходит проверку четырёх этажей и достигаемой цели", str(validation.errors))
	var failed_layouts: Array[String] = []
	for example in 200:
		var variant := world.duplicate(true)
		var building: Dictionary = variant.forms[0]
		var floor := 2 + example % 7
		var style: String = stairs.STYLES[(example / 7) % stairs.STYLES.size()]
		building.shape = "tower" if style == "spiral" else "building"
		building.interior.merge({"entrance": interior_plan.SIDES[example % 4], "floors": floor, "stairs": style, "layout": "rooms" if example % 3 == 0 else "hall"}, true)
		building.w = stairs.minimum_extent(building) + example % 3
		building.d = stairs.minimum_extent(building) + example % 2
		stairs.fit_dimensions(building)
		variant.discoveries[0].merge({"x": 5, "z": 5, "floor": floor}, true)
		var checked := GeneratedWorldPlan.prepare(variant)
		if not checked.valid or not WorldValidator.validate(variant).valid:
			failed_layouts.append("%d: %s" % [example, checked.errors])
	_check(failed_layouts.is_empty(), "200 схем со входами с разных сторон и 2–8 этажами имеют маршрут до цели", str(failed_layouts.slice(0, 3)))
	if not validation.valid:
		return
	await _test_spiral_flights(world, 4)
	var shaft_prompt := "Каменный маяк с винтовой лестницей наверх. На верхнем этаже журнал."
	var shaft_rules := requirements.read(shaft_prompt)
	var shaft_world := world.duplicate(true)
	var shaft := requirements.apply(shaft_world, shaft_rules)
	var shaft_check := GeneratedWorldPlan.prepare(shaft_world, shaft, true)
	_check(shaft_check.valid and shaft.interior.get("open_shaft", false) and shaft_world.discoveries[0].floor == 3, "Маяк с открытым лестничным колодцем ставит цель на верхней площадке", str(shaft_check.errors))
	if shaft_check.valid and shaft.interior.get("open_shaft", false):
		await _test_spiral_flights(shaft_world, 3)

func _test_spiral_flights(world: Dictionary, top: int) -> void:
	var stairs := preload("res://scripts/generation/interior_stairs.gd")
	var interior_plan := preload("res://scripts/generation/interior_plan.gd")
	var tower: Dictionary = world.forms[0]
	AppState.begin_world(world, "Маяк с винтовой лестницей", "ai")
	var builder := WorldBuilder.new()
	add_child(builder)
	builder.build(world)
	var gap := stairs.opening(interior_plan.new(tower).footprint, tower.interior.entrance, "spiral")
	var center := (Vector2(gap.position) + Vector2(gap.size) * 0.5 - Vector2(world.map.width, world.map.depth) * 0.5) * 2.5
	builder.player.position = Vector3(center.x, 0.04, center.y + 2.85)
	builder.player.walk_speed = 2.8
	for frame in 4:
		await get_tree().physics_frame
	var climbed := true
	var where := ""
	var route: Array[Vector2] = []
	for flight in range(top - 1):
		for step in range(25):
			var angle := TAU * step / 24.0
			var landing_radius := 2.55 if flight == top - 2 else 1.98
			var radius := 1.8 if step == 0 else (landing_radius if step == 24 else 1.72 + 0.32 * maxf(0.0, cos(angle)))
			var target := center + Vector2(sin(angle), cos(angle)) * radius
			route.append(target)
			if not await _walk_on_stair(builder.player, target):
				where = "Виток %d, ступень %d" % [flight + 1, step]
				climbed = false
				break
		if not climbed or absf(builder.player.position.y - stairs.level_height(flight + 2)) > 0.20:
			climbed = false
			break
	_check(climbed and builder.player.is_on_floor(), "Игрок пешком поднимается по винтовой лестнице на этаж %d" % top, "%s %s" % [where, builder.player.position])
	var props := builder.find_children("BuiltinChest*", "Node3D", true, false)
	_check(not props.is_empty(), "Встроенные модели мебели появляются внутри маяка")
	var target_on_top := builder.get_children().any(func(node): return node is StoryTarget and is_equal_approx(node.position.y, stairs.level_height(top)))
	_check(target_on_top, "Область взаимодействия с журналом поднята на этаж %d" % top)
	if climbed and tower.interior.get("open_shaft", false):
		route.reverse()
		var descended := true
		for point in route:
			if not await _walk_on_stair(builder.player, point):
				descended = false
				break
		_check(descended and builder.player.position.y < 0.2 and builder.player.is_on_floor(), "Игрок спускается по винтовой лестнице до выхода на первом этаже", str(builder.player.position))
	builder.queue_free()
	await get_tree().process_frame

func _walk_on_stair(player: FPSPlayer, target: Vector2) -> bool:
	for frame in 36:
		var offset := target - Vector2(player.position.x, player.position.z)
		if offset.length() <= 0.09:
			Input.action_release("move_forward")
			return true
		player.rotation.y = atan2(-offset.x, -offset.y)
		Input.action_press("move_forward")
		await get_tree().physics_frame
	Input.action_release("move_forward")
	return false

func _test_generated_floors() -> void:
	var placements := preload("res://scripts/generation/generated_model_placement.gd")
	var stairs := preload("res://scripts/generation/interior_stairs.gd")
	var house := {"shape": "observatory", "x": 2, "z": 2, "w": 7, "d": 7, "h": 6.0, "y": 0.0,
		"color": "#776b60", "solid": true, "interior": {"entrance": "east", "layout": "hall", "furnishing": "hall", "floors": 2}}
	var world := {"schema_version": "2.0", "world_name": "Два этажа", "map": {"width": 14, "depth": 14, "cell_size": 2.5},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.008, "sun": 0.9},
		"player_start": {"x": 10, "z": 5}, "forms": [house], "collectibles": [], "exit": null,
		"story": {"stages": [{"action": "talk", "objective": "Поговори с роботом", "target": "Робот", "location": "Верхний этаж", "text": "Я у окна."}], "endings": []},
		"story_points": [{"x": 3, "z": 4}]}
	var narrow := world.duplicate(true)
	narrow.erase("story")
	narrow.erase("story_points")
	narrow.forms[0].merge({"w": 5, "d": 5}, true)
	narrow.forms[0].interior.entrance = "west"
	_check(GeneratedWorldPlan.prepare(narrow, narrow.forms[0], true).valid, "Лестница не перекрывает западный вход в компактную обсерваторию")
	var designs := {}
	var positions := {}
	var relations := {}
	for index in 3:
		var id := "m%d" % index
		var floor := 1 if index == 0 else 2
		var model := {"id": id, "name": ["Нижняя мебель", "Верхняя мебель", "Робот"][index],
			"kind": "character" if index == 2 else "furniture", "placement": "inside", "size": [0.8, 1.2, 0.8],
			"motion": "still", "interaction": 1 if index == 2 else 0,
			"parts": [_recipe_part("Корпус", "ellipsoid", [0.0, 0.57, 0.0], [0.8, 0.36, 0.66]),
				_recipe_part("Верх", "wedge", [0.0, 0.88, 0.0], [0.4, 0.23, 0.5]),
				_recipe_part("Опора", "cylinder", [0.0, 0.21, 0.0], [0.22, 0.40, 0.22])]}
		designs[id] = {"recipe": model, "minimum": 1, "maximum": 1, "floor": floor}
		positions[id] = [{"x": 3 if index == 2 else 6, "z": 4 if index == 2 else 6, "heading": 0}]
		relations[id] = {"anchor": "shape/observatory", "kind": "inside", "floor": floor}
	_check(placements.attach(world, designs, positions, relations).is_empty(), "План привязывает мебель и NPC к заданным этажам")
	var verified := GeneratedWorldPlan.prepare(world, house, true)
	_check(verified.valid, "В мире с моделями проходимы оба этажа", str(verified.errors))
	if not verified.valid:
		return
	var loaded: Dictionary = JSON.parse_string(JSON.stringify(world))
	_check(WorldValidator.validate(loaded).valid and loaded.forms[2].floor == 2, "Этаж модели сохраняется при записи и чтении мира")
	var top: Dictionary = world.story_points[0]
	_check(world.forms[1].x == world.forms[2].x and world.forms[1].z == world.forms[2].z, "Две модели на разных этажах могут занимать одну проекцию")
	_check(top.floor == 2 and not stairs.opening(Rect2i(2, 2, 7, 7), house.interior.entrance).has_point(Vector2i(top.x, top.z)), "Точка диалога сохраняет этаж и освобождает лестничный проём")
	var broken := world.duplicate(true)
	broken.forms[2].x = 3
	broken.forms[2].z = 5
	_check(not WorldValidator.validate(broken).valid, "Мебель на верхней площадке лестницы отклоняется")
	AppState.begin_world(world, "", "ai")
	var builder := WorldBuilder.new()
	add_child(builder)
	builder.build(world)
	await get_tree().physics_frame
	var positions_y := {}
	for node in builder.find_children("GeneratedModel*", "Node3D", true, false):
		if node.has_meta("subject"):
			positions_y[node.get_meta("subject")] = node.global_position.y
	_check(is_equal_approx(positions_y.get("Нижняя мебель", -1.0), 0.0) and is_equal_approx(positions_y.get("Верхняя мебель", -1.0), stairs.FLOOR_HEIGHT) and is_equal_approx(positions_y.get("Робот", -1.0), stairs.FLOOR_HEIGHT), "Godot поднимает мебель и NPC на перекрытие второго этажа")
	builder.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_ui_scenes() -> void:
	var scenes := [
		"res://scenes/ui/main_menu.tscn",
		"res://scenes/ui/create_world.tscn",
		"res://scenes/ui/generation.tscn",
		"res://scenes/ui/game_hud.tscn",
		"res://scenes/ui/settings.tscn",
		"res://scenes/ui/about.tscn",
		"res://scenes/ui/victory.tscn"
	]
	for path in scenes:
		var packed := load(path) as PackedScene
		var screen := packed.instantiate()
		get_tree().root.add_child(screen)
		await get_tree().process_frame
		_check(screen is Control and screen.get_child_count() > 0, "UI-сцена создаётся: %s" % path.get_file())
		if path.ends_with("create_world.tscn"):
			await get_tree().process_frame
			var viewport_size: Vector2 = screen.get_viewport_rect().size
			var generate := screen.find_child("GenerateButton", true, false) as Button
			_check(generate != null, "Кнопка генерации существует в адаптивном конструкторе")
			var constructor := screen as CreateWorldScreen
			constructor.set_api_available(true, true)
			_check(not constructor.rules_overlay.visible, "Модальное окно правил скрыто при запуске конструктора")
			var examples := constructor.rules_button.get_parent() as HFlowContainer
			_check(examples != null and examples.get_child_count() == CreateWorldScreen.EXAMPLES.size() + 1 and constructor.rules_button.position.y == examples.get_child(0).position.y, "Кнопка правил находится в одном ряду с примерами при 1280×720")
			var description := constructor.description_edit
			description.text = "Первая\nВторая\nТретья\nЧетвёртая\nПятая"
			await get_tree().process_frame
			_check(description.get_visible_line_count() == 3, "В поле описания помещаются три строки")
			_check(not constructor.theme_controls.visible, "В локальном режиме отсутствует выбор готовой темы")
			constructor.rules_button.pressed.emit()
			await get_tree().process_frame
			_check(constructor.rules_overlay.visible and constructor.mode_select.is_visible_in_tree() and constructor.size_select.is_visible_in_tree(), "Режим и размер доступны в модальном окне правил")
			_check(constructor.page_scroll.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED and _control_inside_viewport(constructor.rules_panel, viewport_size), "Окно правил блокирует переход к фону и помещается на экране")
			constructor.size_select.select(3)
			constructor.size_select.item_selected.emit(3)
			constructor._submit()
			_check(constructor.rules_error.visible and constructor.dimensions_edit.has_focus() and not constructor.error_label.visible, "Ошибка размеров показана рядом с полем внутри модального окна")
			constructor.dimensions_edit.text = "512 × 256"
			var escape := InputEventKey.new()
			escape.keycode = KEY_ESCAPE
			escape.pressed = true
			constructor.get_viewport().push_input(escape)
			_check(not constructor.rules_overlay.visible and constructor.rules_button.has_focus(), "Escape закрывает правила и возвращает фокус на кнопку")
			constructor.description_edit.text = "Каменный город на склоне"
			var submitted: Array = []
			constructor.generate_requested.connect(func(_description, options): submitted.append(options))
			constructor._submit()
			_check(submitted.size() == 1 and submitted[0].dimensions == Vector2i(512, 256), "Конструктор передаёт точные размеры локальной модели")
			constructor.size_select.select(1)
			constructor.mode_select.select(1)
			constructor.mode_select.item_selected.emit(1)
			_check(constructor.theme_controls.visible, "Офлайн-алгоритм сохраняет выбор темы")
			await get_tree().process_frame
			if generate:
				_check(_control_inside_viewport(generate, viewport_size), "Кнопка «Создать мир» видна при 1280×720", "rect=%s viewport=%s" % [str(generate.get_global_rect()), str(viewport_size)])
			var narrow_viewport := SubViewport.new()
			narrow_viewport.size = Vector2i(900, 600)
			narrow_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			get_tree().root.add_child(narrow_viewport)
			var narrow_screen := packed.instantiate() as CreateWorldScreen
			narrow_viewport.add_child(narrow_screen)
			await get_tree().process_frame
			await get_tree().process_frame
			var narrow_generate := narrow_screen.find_child("GenerateButton", true, false) as Button
			_check(narrow_screen.main_layout.vertical, "При узком окне панели перестраиваются вертикально")
			_check(_control_inside_viewport_horizontally(narrow_generate, Vector2(900, 600)), "Кнопка генерации не обрезается по горизонтали при 900×600")
			narrow_screen.page_scroll.ensure_control_visible(narrow_generate)
			await get_tree().process_frame
			await get_tree().process_frame
			_check(_control_inside_viewport(narrow_generate, Vector2(900, 600)), "Кнопка генерации доступна через прокрутку при 900×600")
			narrow_viewport.queue_free()
			await get_tree().process_frame
		screen.queue_free()
		await get_tree().process_frame

func _test_create_world_flow() -> void:
	var game := preload("res://scenes/main/main.tscn").instantiate()
	add_child(game)
	await get_tree().process_frame
	game.show_settings()
	var menu_environment := get_viewport().world_3d.environment
	_check(is_instance_valid(menu_environment) and menu_environment.background_mode == Environment.BG_COLOR, "Настройки используют окружение превью меню")
	game.show_create_world()
	var start := game.current_screen as CreateWorldScreen
	_check(is_instance_valid(start), "Игра открывает старт с полем описания")
	start.set_api_available(false)
	start.mode_select.item_selected.emit(1)
	start.description_edit.text = "Каменный храм с колоннами и подземным залом"
	start.generate_button.pressed.emit()
	_check(game.current_screen is GenerationScreen and game.last_options.mode == "offline", "Кнопка «Создать мир» запускает генерацию")
	await get_tree().create_timer(1.3).timeout
	var hud := game.current_screen as GameHUD
	_check(is_instance_valid(hud) and is_instance_valid(game.world_instance), "Экран генерации передаёт управление готовому миру")
	if not is_instance_valid(hud):
		game.queue_free()
		return
	game.world_instance.player.pause_requested.emit()
	_check(hud.is_paused() and not game.world_instance.player.control_enabled, "Пауза показывает окно поверх игры и останавливает управление")
	hud.find_child("ResumeButton", true, false).pressed.emit()
	_check(not hud.is_paused() and game.world_instance.player.control_enabled, "Кнопка «Продолжить» возвращает управление")
	var world_name: String = AppState.current_world.world_name
	game._finish_level()
	var victory := game.current_screen as VictoryScreen
	_check(is_instance_valid(victory) and world_name in victory.world_label.text, "Окно победы показывает имя пройденного мира")
	victory.find_child("ReplayButton", true, false).pressed.emit()
	await get_tree().create_timer(0.65).timeout
	_check(game.current_screen is GameHUD and AppState.current_world.world_name == world_name, "Повторное прохождение пересобирает тот же мир")
	var collection_only := {
		"schema_version": "2.0", "world_name": "Поиск предмета", "map": {"width": 12, "depth": 12, "cell_size": 2.5},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.0, "sun": 0.9, "time": "dawn"},
		"forms": [{"shape": "box", "x": 9, "z": 9, "w": 1, "d": 1, "h": 1, "y": 0, "color": "#586670", "solid": true}],
		"player_start": {"x": 1, "z": 1}, "collectibles": [{"x": 2, "z": 1, "color": "#63DBCD"}], "exit": null
	}
	await game._build_and_launch(collection_only, "Собери один предмет без выхода", "ai")
	var game_environment := get_viewport().world_3d.environment
	var sky_material := game_environment.sky.sky_material as ShaderMaterial if game_environment and game_environment.sky else null
	_check(sky_material != null and game_environment != menu_environment and game_environment.background_mode == Environment.BG_SKY and sky_material.get_shader_parameter("twilight"), "Рассвет загружает небо мира после выхода из меню")
	AppState.collect("generated_0")
	_check(game.current_screen is VictoryScreen, "Сбор последнего предмета завершает мир без портала и сюжетных этапов")
	game.show_create_world()
	game.show_settings()
	_check(get_viewport().world_3d.environment == menu_environment, "Возврат в настройки восстанавливает окружение превью")
	game.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _test_inline_interactions() -> void:
	var game := preload("res://scenes/main/main.tscn").instantiate()
	add_child(game)
	var world := {
		"schema_version": "2.0", "world_name": "Станция на берегу",
		"map": {"width": 12, "depth": 12, "cell_size": 2.5},
		"environment": {"ground": "#375048", "sky": "#66AEDD", "light": "#EDDDB0", "fog": 0.0, "sun": 0.9},
		"forms": [], "collectibles": [], "exit": {"x": 9, "z": 9, "color": "#eeeeee"},
		"player_start": {"x": 4, "z": 5},
		"discoveries": [{"x": 5, "z": 5, "title": "Старая записка", "text": "Паром приходит утром."}],
		"story_points": [{"x": 4, "z": 4}, {"x": 3, "z": 5}, {"x": 4, "z": 6}, {"x": 4, "z": 2}],
		"story": {"stages": [
			{"action": "talk", "objective": "Поговори", "target": "Мирон", "location": "Берег", "text": "Проверь журнал у станции."},
			{"action": "read", "objective": "Прочитай", "target": "Журнал", "location": "Берег", "text": "Проверь питание маяка."},
			{"action": "use", "objective": "Включи", "target": "Рубильник", "location": "Берег", "text": "Подай питание на маяк."},
			{"action": "talk", "objective": "Ответь", "target": "Мирон", "location": "Берег", "text": "Куда пойдём теперь?"}
		], "endings": [{"choice": "К воде", "result": "Идём к воде."}, {"choice": "К маяку", "result": "Идём к маяку."}]}
	}
	await game._build_and_launch(world, "Проверка взаимодействий", "ai")
	var player: FPSPlayer = game.world_instance.player
	var hud: GameHUD = game.hud
	var start := player.position
	var viewport := player.get_viewport()
	var press := func(key: Key):
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.pressed = true
		viewport.push_input(event)
		var release := event.duplicate() as InputEventKey
		release.pressed = false
		viewport.push_input(release)
	var aim := func(direction: Vector3):
		player.position = start
		player.velocity = Vector3.ZERO
		player.look_at(player.global_position + direction)
		player.ray.force_update_transform()
		player.ray.force_raycast_update()
	aim.call(Vector3.RIGHT)
	press.call(KEY_E)
	_check(hud.interaction_panel.visible and hud._interaction_title.text == "Старая записка" and player.control_enabled, "Находка открывается в нижней панели и оставляет управление")
	press.call(KEY_E)
	_check(not hud.interaction_panel.visible and AppState.story_step == 0, "Закрытие находки сохраняет текущий этап")
	aim.call(Vector3.FORWARD)
	press.call(KEY_E)
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := hud.interaction_panel.get_global_rect()
	var screen_size := hud.get_viewport_rect().size
	_check(hud.interaction_panel.visible and hud._interaction_title.text == "Мирон" and absf(panel.get_center().x - screen_size.x * 0.5) <= 1.0 and panel.end.y > screen_size.y * 0.85, "Реплика отображается снизу по центру", "%s, %s, %s" % [hud._interaction_title.text, panel, player.ray.get_collider()])
	press.call(KEY_ESCAPE)
	_check(hud.is_paused() and not hud.interaction_panel.visible and not player.control_enabled, "Escape ставит игру на паузу с открытой репликой")
	press.call(KEY_ESCAPE)
	_check(hud.interaction_panel.visible and player.control_enabled, "После паузы реплика остаётся доступной")
	Input.action_press("move_back")
	for frame in 12:
		await get_tree().physics_frame
	Input.action_release("move_back")
	_check(player.position.distance_to(start) > 0.3 and hud.interaction_panel.visible, "Игрок двигается во время разговора")
	press.call(KEY_E)
	aim.call(Vector3.LEFT)
	press.call(KEY_E)
	_check(AppState.story_step == 1 and hud._interaction_title.text == "Журнал", "Сюжетное чтение использует нижнюю панель")
	press.call(KEY_E)
	aim.call(Vector3.BACK)
	press.call(KEY_E)
	_check(AppState.story_step == 2 and hud._interaction_key.text.contains("Активировать") and player.control_enabled, "Подтверждение активации доступно в нижней панели")
	player.position += Vector3.RIGHT * 10
	press.call(KEY_E)
	_check(AppState.story_step == 2 and not hud.interaction_panel.visible, "Устройство активируется только рядом с игроком")
	aim.call(Vector3.BACK)
	press.call(KEY_E)
	press.call(KEY_E)
	_check(AppState.story_step == 3, "Клавиша E активирует устройство и продвигает сюжет")
	aim.call(Vector3.FORWARD)
	player.position += Vector3.FORWARD * 5.0
	player.ray.force_update_transform()
	player.ray.force_raycast_update()
	press.call(KEY_E)
	press.call(KEY_E)
	_check(AppState.story_step == 3 and hud._interaction_choices.get_child_count() == 2, "Варианты ответа требуют явного выбора")
	press.call(KEY_2)
	_check(AppState.story_completed() and AppState.story_ending == "Идём к маяку." and AppState.can_exit(), "Цифра выбирает показанный финал разговора")
	game.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _control_inside_viewport(control: Control, viewport_size: Vector2) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.position.x + rect.size.x <= viewport_size.x + 0.5 and rect.position.y + rect.size.y <= viewport_size.y + 0.5

func _control_inside_viewport_horizontally(control: Control, viewport_size: Vector2) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.position.x >= -0.5 and rect.position.x + rect.size.x <= viewport_size.x + 0.5

func _test_editable_examples() -> void:
	var screen := preload("res://scenes/ui/create_world.tscn").instantiate() as CreateWorldScreen
	add_child(screen)
	await get_tree().process_frame
	screen.set_api_available(true, true)
	var requests: Array = []
	screen.generate_requested.connect(func(description, options): requests.append([description, options]))
	var index := 0
	for example in CreateWorldScreen.EXAMPLES:
		screen.find_child("Example_%d" % index, true, false).pressed.emit()
		_check(screen.description_edit.text == CreateWorldScreen.EXAMPLES[example] and requests.is_empty(), "Пример можно редактировать перед генерацией: %s" % example)
		index += 1
	screen.description_edit.text = "Снежное поле с синей башней, поговори со смотрителем."
	screen.generate_button.pressed.emit()
	_check(requests.size() == 1 and requests[0][0] == screen.description_edit.text and requests[0][1].mode == "ai" and not requests[0][1].has("scenario"), "Кнопка генерации отправляет отредактированное описание в ИИ")
	screen.description_edit.text = "Лес с лисой"
	screen.generate_button.pressed.emit()
	_check(requests.size() == 2 and requests[1][0] == "Лес с лисой" and requests[1][1].mode == "ai", "Короткое осмысленное описание передаётся модели")
	screen.description_edit.text = "  "
	screen.generate_button.pressed.emit()
	_check(requests.size() == 2 and screen.error_label.visible, "Пустое описание не отправляется модели")
	screen.set_api_available(false)
	screen.description_edit.text = "Лес с лисой"
	screen.generate_button.pressed.emit()
	_check(requests.size() == 2 and screen.error_label.visible, "Без Ollama произвольный промпт не запускает готовый мир")
	screen.queue_free()
	await get_tree().process_frame


func _test_mixed_story() -> void:
	var story := {"stages": [{"action": "talk"}, {"action": "collect", "text": "Датчики собраны"}, {"action": "use", "text": "Передатчик включён"}], "endings": []}
	AppState.begin_world({"story": story, "collectibles": [{}, {}], "exit": {}}, "Смотритель, датчики и передатчик", "ai")
	_check(not AppState.collect("red") and not AppState.can_exit(), "Предметы и выход ждут своего сюжетного этапа")
	AppState.advance_story()
	var first := AppState.collect("red")
	var duplicate := AppState.collect("red")
	var last := AppState.collect("blue")
	_check(first and not duplicate and last and AppState.story_step == 2 and not AppState.can_exit(), "Завершение сбора переводит сюжет от разговора к устройству")
	AppState.advance_story()
	_check(AppState.story_completed() and AppState.can_exit(), "Запрошенный выход открывается после финального действия")
	AppState.clear_world()

func _test_custom_beach() -> void:
	var description := "сделай мне пляж с крабами"
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	service.brief = {"motifs": [{"part": 1, "subject": "крабами", "kind": "sphere", "minimum": 3}], "story_part": 0}
	var plan := LLMWorldService.VisualBrief.bind(service.brief, LLMWorldService.VisualBrief.passages(description))
	_check(plan.motifs.size() == 1 and plan.motifs[0].kind == "crab", "Пользовательские крабы сохраняют силуэт даже при ошибке визуальной модели")
	var variant := LLMWorldService.VisualBrief.bind({"motifs": [], "story_part": 0}, LLMWorldService.VisualBrief.passages("Сделай пляж с двумя фиолетовыми крабами"))
	_check(variant.motifs.size() == 1 and variant.motifs[0].minimum == 2 and variant.motifs[0].exact, "Свободный промпт меняет количество крабов даже при указании цвета")
	var sized := LLMWorldService.VisualBrief.bind({"motifs": [], "story_part": 0}, LLMWorldService.VisualBrief.passages("Сделай пляж 50 × 50 м с крабами"))
	_check(sized.motifs.size() == 1 and sized.motifs[0].minimum == 3 and not sized.motifs[0].exact, "Размер карты в метрах не становится количеством животных")
	service.plan = {
		"schema_version": "2.0", "world_name": "Пляж с крабами",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#deb589", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 1, "z": 4}, "collectibles": [], "exit": {"x": 8, "z": 4, "color": "#eeeeee"},
		"forms": {"water": [{"x": 0, "z": 1, "w": 6, "d": 12, "h": 0.02, "y": 0.0, "color": "#3689ad", "solid": false}], "crab": []}
	}
	for x in [2, 3, 5]:
		service.plan.forms.crab.append({"x": x, "z": 6, "w": 1, "d": 1, "h": 0.4, "y": 0.0, "color": "#bb5937", "solid": false})
	var result := await service.generate_world(description, {})
	_check(result.get("ok", false), "Произвольный запрос пляжа проходит общую генерацию", str(result.get("error", "")))
	if result.get("ok", false):
		var data: Dictionary = result.world
		var water := Rect2i(0, 0, 6, 20)
		var crabs: Array = data.forms.filter(func(form): return form.shape == "crab")
		_check(crabs.size() == 3 and crabs.all(func(form): return not water.has_point(Vector2i(form.x, form.z))) and not water.has_point(Vector2i(data.player_start.x, data.player_start.z)), "Крабы и старт находятся на сухом песке")
		_check(data.exit == null and data.collectibles.is_empty() and not data.has("story"), "Пляжу не добавляется выход или незапрошенное задание")
		AppState.begin_world(data, description, "ai")
		var world := WorldBuilder.new()
		add_child(world)
		world.build(data)
		var models := world.find_children("Crab*", "Node3D", true, false)
		_check(models.size() == 3 and models[0].get_child_count() > 15, "Геометрия мира содержит трёх крабов с ногами и клешнями")
		world.queue_free()
		await get_tree().process_frame
		AppState.clear_world()
	var custom := "Создай пляж. Размести двух механических крабов со стеклянными клешнями. Без квестов."
	service.brief = {"story_part": 3, "motifs": [
		{"part": 1, "subject": "пляж", "kind": "terrain_form", "minimum": 1, "exact": false},
		{"part": 2, "subject": "крабов", "kind": "crab", "minimum": 2, "exact": true}]}
	service.brief_review = {"story_part": 0, "motifs": [
		{"part": 2, "subject": "механических крабов со стеклянными клешнями", "kind": "creature", "minimum": 1, "exact": false}]}
	var custom_brief := LLMWorldService.VisualBrief.bind(service.brief_review, LLMWorldService.VisualBrief.passages(custom))
	_check(custom_brief.motifs.size() == 1 and custom_brief.motifs[0].kind == "creature" and custom_brief.motifs[0].minimum == 2, "Знакомое животное с особым строением остаётся заданием на генерацию геометрии")
	var claw := _recipe_part("Стеклянная клешня", "torus", [0.33, 0.39, -0.29], [0.37, 0.16, 0.25])
	claw.finish = "glass"
	service.blueprints.append({"size": [0.9, 0.6, 0.55], "motion": "walk", "interaction": 0, "parts": [
		_recipe_part("Панцирь", "ellipsoid", [0, 0.6, 0], [0.7, 0.5, 0.66]),
		_recipe_part("Лапа", "capsule", [-0.28, 0.24, 0.18], [0.4, 0.22, 0.18]), claw]})
	service.plan.forms.erase("crab")
	service.plan.model_positions = {"m1": [{"x": 2, "z": 4, "heading": 0}, {"x": 3, "z": 6, "heading": 0}]}
	var tailored := await service.generate_world(custom, {})
	var custom_forms: Array = tailored.get("world", {}).get("forms", [])
	var creatures: Array = custom_forms.filter(func(form): return form.get("model", {}).get("kind") == "creature")
	_check(tailored.ok and creatures.size() == 2 and not custom_forms.any(func(form): return form.shape == "crab"), "Визуальная проверка заменяет стандартный силуэт двумя экземплярами запрошенной модели", str(tailored.get("error", "")))
	_check(creatures.size() == 2 and creatures.all(func(form): return form.x >= 6), "Сгенерированные наземные животные переносятся из воды на сухой песок")
	_check(service.story_requests == 0 and not tailored.get("world", {}).has("story"), "Фраза «без квестов» отключает сюжет даже при догадке модели")
	service.queue_free()

func _test_generated_models() -> void:
	var service := WorldServiceFixture.new()
	add_child(service)
	service.api_url = "http://127.0.0.1:11434/api/chat"
	service.brief = {"story_part": 5, "motifs": [
		{"part": 1, "subject": "два фламинго", "kind": "creature", "minimum": 1, "exact": false},
		{"part": 2, "subject": "часовня", "kind": "structure", "placement": "enterable", "minimum": 1, "exact": true},
		{"part": 3, "subject": "кресло", "kind": "furniture", "placement": "inside", "minimum": 1, "exact": true},
		{"part": 4, "subject": "уступ", "kind": "terrain_form", "minimum": 1, "exact": true},
		{"part": 5, "subject": "роботом Линзой", "kind": "character", "minimum": 1, "exact": true},
		{"part": 6, "subject": "арку", "kind": "structure", "placement": "passage", "minimum": 1, "exact": true}
	]}
	var stage := {"action": "talk", "objective": "Спроси робота", "location": "Площадка", "target": "Робот Линза", "text": "Я у часовни."}
	service.plan = {
		"schema_version": "2.0", "world_name": "Проверка новых моделей",
		"map": {"width": 20, "depth": 20, "cell_size": 2.5},
		"environment": {"ground": "#798364", "sky": "#87c9e6", "light": "#ece6cf", "fog": 0.008, "sun": 0.68},
		"player_start": {"x": 4, "z": 9}, "collectibles": [], "exit": null, "forms": [],
		"story": {"stages": [stage, {"action": "collect", "objective": "Собери монеты", "location": "Площадка", "target": "Монеты", "text": "Монеты найдены."}], "endings": []}, "story_points": [{"x": 6, "z": 9}],
		"model_positions": {
			"m1": [{"x": 3, "z": 2, "heading": 0}, {"x": 5, "z": 4, "heading": 90}],
			"m2": [{"x": 8, "z": 6, "heading": 0, "w": 7, "d": 7, "entrance": "west", "layout": "custom",
				"splits": [{"room": 0, "axis": "x", "at": 0.4, "gap": 0.5}, {"room": 1, "axis": "z", "at": 0.6, "gap": 0.5}]}],
			"m3": [{"x": 14, "z": 18, "heading": 0}],
			"m4": [{"x": 15, "z": 2, "heading": 0}],
			"m5": [{"x": 16, "z": 15, "heading": 0}],
			"m6": [{"x": 3, "z": 13, "heading": 0, "w": 3, "d": 3}]
		}
	}
	for index in 5:
		service.blueprints.append({"size": [0.8, 3.2 if index == 1 else 1.8, 1.1],
			"motion": "walk" if index == 0 else "still", "interaction": 1 if index == 4 else 0,
			"parts": [_recipe_part("Корпус", "ellipsoid", [0.0, 0.57, 0.0], [0.8, 0.36, 0.66]),
				_recipe_part("Верх", "wedge", [0.0, 0.88, 0.0], [0.4, 0.23, 0.5]),
				_recipe_part("Опора", "cylinder", [0.0, 0.21, 0.0], [0.22, 0.40, 0.22])]})
	service.blueprints[0].parts.append(_recipe_part("Голова", "ellipsoid", [0.0, 0.94, -0.16], [0.22, 0.11, 0.22]))
	service.blueprints[0].parts.append(_recipe_part("Шея", "cylinder", [0.0, 0.72, -0.09], [0.12, 0.34, 0.12]))
	service.blueprints[0].parts[0].label = "Туловище"
	service.blueprints[1].parts[1].mesh = "profile"
	service.blueprints[1].parts[1].outline = [[-1.0, -0.5], [1.0, -0.5], [0.38, 0.08], [0, 0.5], [-0.38, 0.08], [-1.0, -0.5]]
	service.blueprints.append({"size": [7.0, 4.0, 2.0], "motion": "still", "interaction": 0,
		"parts": [_recipe_part("Левая колонна", "box", [-0.40, 0.37, 0], [0.15, 0.74, 0.6]),
			_recipe_part("Правая колонна", "box", [0.40, 0.37, 0], [0.15, 0.74, 0.6]),
			_recipe_part("Каменный свод", "ellipsoid", [0, 0.55, 0], [0.95, 0.87, 0.6])]})
	service.relations = [
		{"subject": "m3", "anchor": "m2", "kind": "back_room"},
		{"subject": "m5", "anchor": "m2", "kind": "entrance"},
		{"subject": "m2", "anchor": "m3", "kind": "near"}
	]
	var description := "Два фламинго. Часовня с западным входом для посещения. Кресло в дальней комнате часовни. Скальный уступ. Поговори с роботом Линзой у входа в часовню. Поставь арку с проходом."
	_check(service._creature_motion("По поляне гуляют два фламинго.", "два фламинго") == "walk", "Запрошенное движение животного сохраняется при статичном ответе модели")
	var result := await service.generate_world(description, {})
	_check(result.get("ok", false), "Новые виды объектов проходят общий путь генерации", str(result.get("error", "")))
	if not result.get("ok", false):
		service.queue_free()
		return
	var data: Dictionary = result.world
	_check(data.forms.size() == 7 and data.story.stages[0].model.name == "роботом Линзой", "Размещения сохраняют количество и привязку внешности к NPC")
	_check(data.story.stages.size() == 1 and data.collectibles.is_empty(), "Размещение мебели и диалог не превращаются в квест сбора")
	var furniture: Dictionary = data.forms[3]
	_check(Rect2i(9, 7, 5, 5).has_point(Vector2i(furniture.x, furniture.z)), "Новая мебель попадает внутрь комнаты, даже если исходная позиция снаружи")
	var interior := preload("res://scripts/generation/interior_plan.gd").new(data.forms[2])
	_check(interior.rooms.size() == 3 and interior.split_count == 2, "Обе сгенерированные перегородки формируют три доступные комнаты")
	var spatial := preload("res://scripts/generation/world_spatial_relations.gd")
	_check(furniture.relation.kind == "back_room" and spatial.matches(spatial.area(furniture), data.forms[2], "back_room"), "Кресло перенесено в дальнюю комнату указанного здания")
	var point: Dictionary = data.story_points[0]
	_check(spatial.matches(Rect2i(int(point.x), int(point.z), 1, 1), data.forms[2], "entrance") and not data.forms[2].has("relation"), "Точка диалога перемещена к нужному входу, цикл связей отброшен")
	var broken: Dictionary = data.duplicate(true)
	var wrong_room: Vector2i = spatial.rooms(data.forms[2], "front_room")[0].get_center()
	broken.forms[3].x = wrong_room.x
	broken.forms[3].z = wrong_room.y
	_check(not WorldValidator.validate(broken).valid, "Проверка мира отклоняет мебель в неверной комнате")
	broken.forms.append({"shape": "box", "surface": "stone", "x": 0, "z": 0, "w": 20, "d": 20, "y": 0, "h": 0.3, "color": "#738264", "solid": true})
	var repaired := GeneratedWorldPlan.prepare(broken, broken.forms[2], true)
	_check(repaired.valid and spatial.matches(spatial.area(broken.forms[3]), broken.forms[2], "back_room"), "Связи восстанавливаются после исправления ошибочного сплошного перекрытия")
	var round_trip: Dictionary = JSON.parse_string(JSON.stringify(data))
	_check(WorldValidator.validate(round_trip).valid, "Новые модели валидны после сохранения и загрузки JSON")
	AppState.begin_world(round_trip, description, "ai")
	var world := WorldBuilder.new()
	add_child(world)
	world.build(round_trip)
	for frame in 3:
		await get_tree().physics_frame
	var models := world.find_children("GeneratedModel*", "Node3D", true, false).filter(func(node): return node.has_meta("subject"))
	_check(models.size() == 7, "Godot строит все новые объекты, включая модель сюжетного персонажа")
	var dialogues: Array[Dictionary] = []
	var receive_dialogue := func(opened: Dictionary): dialogues.append(opened)
	AppState.story_opened.connect(receive_dialogue)
	for child in world.get_children():
		if child is StoryTarget and child.target.has("model"):
			child.interact(world.player)
	AppState.story_opened.disconnect(receive_dialogue)
	_check(dialogues.size() == 1 and dialogues[0].target == "Робот Линза", "Сгенерированный персонаж открывает диалог квеста")
	var shaped_roof := world.find_children("*", "MeshInstance3D", true, false).any(func(mesh): return mesh.get_meta("part", "") == "Верх" and mesh.mesh is ArrayMesh)
	_check(shaped_roof, "Контур крыши превращается в собственную объёмную сетку")
	var space := world.get_world_3d().direct_space_state
	var mid := Vector3(-13.75, 1.2, 11.25)
	var gap := PhysicsRayQueryParameters3D.create(mid - Vector3.BACK * 5.0, mid + Vector3.BACK * 5.0, 1)
	var pier := PhysicsRayQueryParameters3D.create(gap.from + Vector3.RIGHT * 3.0, gap.to + Vector3.RIGHT * 3.0, 1)
	_check(space.intersect_ray(gap).is_empty() and not space.intersect_ray(pier).is_empty(), "Под новой аркой свободен проход, опоры имеют коллизии")
	world.queue_free()
	service.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _recipe_part(label: String, mesh: String, position: Array, dimensions: Array) -> Dictionary:
	return {"label": label, "mesh": mesh, "p": position, "s": dimensions, "r": [0, 0, 0], "color": "#ad6c9a", "finish": "matte", "move": "fixed"}

func _test_world_builds(demos: Array[Dictionary]) -> void:
	var packed := load("res://scenes/world/generated_world.tscn") as PackedScene
	for index in demos.size():
		var world: Dictionary = demos[index]
		AppState.begin_world(world, "Автотест 3D-сборки", "demo")
		var instance := packed.instantiate() as WorldBuilder
		get_tree().root.add_child(instance)
		var stats := instance.build(world)
		await get_tree().process_frame
		_build_times.append(float(stats.build_ms))
		_check(instance.player is CharacterBody3D, "3D-сборка создаёт FPS-игрока: %s" % str(world.theme_id))
		_check(instance.exit_portal is Area3D, "3D-сборка создаёт выход: %s" % str(world.theme_id))
		_check(int(stats.objects) == world.objects.size(), "3D-сборка создаёт все объекты: %s" % str(world.theme_id))
		_check(float(stats.build_ms) < 5000.0, "3D-сборка укладывается в 5 секунд: %s (%.2f ms)" % [str(world.theme_id), float(stats.build_ms)])
		instance.queue_free()
		await get_tree().process_frame

func _contains_text(values: Array, needle: String) -> bool:
	for value in values:
		if needle in str(value):
			return true
	return false

func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		_results.append({"status": "passed", "name": label})
		print("[PASS] %s" % label)
	else:
		_failed += 1
		_results.append({"status": "failed", "name": label, "detail": detail})
		printerr("[FAIL] %s%s" % [label, " — " + detail if not detail.is_empty() else ""])

func _finish() -> void:
	var duration := (Time.get_ticks_msec() - _started_at) / 1000.0
	var peak_memory := Performance.get_monitor(Performance.MEMORY_STATIC_MAX)
	var max_build_time := 0.0
	for value in _build_times:
		max_build_time = maxf(max_build_time, value)
	var report := {
		"engine": Engine.get_version_info().get("string", "unknown"),
		"platform": OS.get_name(),
		"passed": _passed,
		"failed": _failed,
		"total": _passed + _failed,
		"duration_seconds": duration,
		"maximum_world_build_ms": max_build_time,
		"peak_static_memory_bytes": peak_memory,
		"live_ai_test": "skipped: AI_WORLD_API_URL is not configured in the test environment",
		"results": _results
	}
	var report_path := "user://automated_test_report.json"
	var file := FileAccess.open(report_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print("=== RESULT: %d passed, %d failed, %.2f s ===" % [_passed, _failed, duration])
	print("TEST_REPORT_PATH=%s" % ProjectSettings.globalize_path(report_path))
	get_tree().quit(0 if _failed == 0 else 1)
