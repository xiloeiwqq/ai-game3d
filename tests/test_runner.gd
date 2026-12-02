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
	_test_generated_plan()
	_test_interiors()
	_test_prompt_requirements()
	_test_game_rules(demos[0])
	_test_save_and_load(demos[0])
	_test_logging()
	_test_player_contract()
	await _test_player_physics()
	await _test_generated_architecture_physics()
	await _test_ui_scenes()
	await _test_create_world_flow()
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
	LLMWorldService.WorldRequirements.apply(canyon, requirements, false)
	var repaired := GeneratedWorldPlan.prepare(canyon, {}, true, true)
	_check(repaired.valid and LLMWorldService.WorldRequirements.errors(canyon, requirements).is_empty() and canyon.exit.x == 16, "Поперечная стена не переносит выход с дальнего конца каньона")
	var longitudinal := world.duplicate(true)
	longitudinal.map = {"width": 12, "depth": 18, "cell_size": 2.5}
	longitudinal.forms[0].merge({"x": 0, "z": 7, "w": 12, "d": 2}, true)
	longitudinal.player_start = {"x": 6, "z": 16}
	longitudinal.exit = {"x": 6, "z": 1, "color": "#63DBCD"}
	LLMWorldService.WorldRequirements.apply(longitudinal, requirements, false)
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
	_check(GeneratedWorldPlan.prepare(world).valid and int(world.exit.x) == 6 and int(world.exit.z) == 6, "Выход переносится к ближайшей проходимой точке")
	var large := world.duplicate(true)
	large.map.width = 100000
	large.map.depth = 80000
	large.forms[0].x = 50000
	large.forms[0].d = 80000
	large.exit.x = 99999
	large.exit.z = 70000
	_check(not GeneratedWorldPlan.validate(large).valid, "Стена разделяет две части большой карты")
	_check(GeneratedWorldPlan.prepare(large).valid and large.exit.x == 49999 and large.exit.z == 70000, "Перенос цели на карте 100000 × 80000 учитывает границы стены")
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
	campaign.story = {"stages": [{"action": "talk", "target": "Сестра", "location": "Обсерватория", "objective": "Найди сестру", "text": "Я ждала тебя."}], "endings": [{"choice": "Вернуть рассвет", "result": "Часы снова идут."}]}
	campaign.story_points = [{"x": 14, "z": 6}]
	_check(GeneratedWorldPlan.prepare(campaign).valid and campaign.forms[0].y == 0.0 and campaign.forms[1].y == 5.5, "Отдельные формы заземляются, детали на опоре сохраняют высоту")
	_check(is_equal_approx(campaign.environment.fog, 0.04), "Туман модели приводится к диапазону рендера")
	_check(campaign.story_points[0].x == 6, "Сюжетный персонаж размещается на проходимой стороне стены")
	AppState.begin_world(campaign, "", "ai")
	_check("Найди сестру" in AppState.objective_text(), "HUD получает сюжетную цель из плана")
	AppState.advance_story()
	_check(not AppState.story_completed(), "Сюжет ждёт выбора концовки")
	AppState.advance_story(0)
	_check(AppState.story_completed() and AppState.story_ending == "Часы снова идут.", "Выбор завершает сюжет заданной концовкой")
	AppState.clear_world()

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
	_check(not GeneratedWorldPlan.prepare(blocked).valid and blocked.discoveries[0].z == 4, "Блокированный проход отклоняется без переноса находки на улицу")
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
	var primary := Requirements.apply(obstructed, Requirements.read("Архив, в который можно зайти с юга. Игрок начинает на улице."), true)
	_check(GeneratedWorldPlan.prepare(obstructed, primary).valid and not obstructed.forms[-1].solid and obstructed.discoveries[0].z == 4, "Форма на всю карту не перекрывает вход, комнаты и запрошенную находку")

func _test_prompt_requirements() -> void:
	var Requirements := preload("res://scripts/generation/world_requirements.gd")
	var rules := Requirements.read("Без сюжета, предметов и выхода. В архив можно зайти с севера. Внутри две комнаты. Игрок начинает на улице, записка в дальней комнате.")
	_check(rules.get("entrance") == "north" and rules.get("layout") == "rooms" and rules.get("discovery_room") == "back" and rules.get("collectible_count") == 0 and rules.get("exit") == false, "Явные ограничения извлекаются из русского описания")
	var tiny := {"shape": "building", "surface": "stone", "x": 0, "z": 0, "w": 1, "d": 2, "h": 2.0, "y": 0.0, "solid": true, "color": "#677389"}
	var world := {"map": {"width": 15, "depth": 12}, "forms": [tiny], "player_start": {"x": 1, "z": 2}, "discoveries": [{"room": "front"}]}
	Requirements.apply(world, rules, true)
	_check(tiny.interior.entrance == "north" and tiny.d >= 5 and tiny.w >= 3 and tiny.z >= 1 and tiny.h >= 2.65 and world.player_start.z == 0 and world.discoveries[0].room == "back", "Архив сохраняет северный вход, размер двух комнат и уличный старт")
	var water := {"shape": "building", "surface": "water", "x": 0, "z": 0, "w": 16, "d": 16, "h": 0.3, "color": "#4c97aa"}
	var deck := {"shape": "building", "surface": "wood", "x": 0, "z": 0, "w": 16, "d": 16, "h": 2.5, "color": "#7a4b32"}
	var lagoon := {"map": {"width": 16, "depth": 16}, "forms": [water, deck]}
	Requirements.apply(lagoon, Requirements.read("Бирюзовая вода лагуны, деревянный настил вдоль берега."), false)
	_check(water.shape == "box" and deck.shape == "box" and min(deck.w, deck.d) == 1 and deck.h <= 0.12 and not Rect2i(water.x, water.z, water.w, water.d).intersects(Rect2i(deck.x, deck.z, deck.w, deck.d)), "Настил лежит вдоль берега и не накрывает лагуну")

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
	var rules := Requirements.read(prompt)
	Requirements.apply(world, rules, true)
	var valid: bool = GeneratedWorldPlan.prepare(world).valid
	_check(valid and Requirements.errors(world, rules).is_empty() and world.discoveries[0].get("floor") == 2, "Промпт строит второй этаж и переносит записку за пределы лестничного проёма")
	var builder := WorldBuilder.new()
	AppState.begin_world(world, prompt, "ai")
	add_child(builder)
	builder.build(world)
	var base := Vector3(-3.75, 0.06, -5.75)
	builder.player.position = base
	builder.player.rotation = Vector3.ZERO
	for index in 4:
		await get_tree().physics_frame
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

	world.discoveries = []
	world.forms[0].erase("interior")
	world.forms[0].shape = "building"
	world.story = {"stages": [
		{"action": "talk", "target": "Страж", "location": "Двор", "objective": "Поговори со стражем", "text": "Ключ к проходу рядом."},
		{"action": "use", "target": "Рычаг", "location": "Двор", "objective": "Активируй рычаг", "text": "Ворота открываются."},
		{"action": "talk", "target": "Картограф", "location": "Замок", "objective": "Поговори с картографом", "text": "Вот карта."}
	], "endings": []}
	world.story_points = [{"x": 3, "z": 10}, {"x": 7, "z": 9}, {"x": 5, "z": 6}]
	prompt = "Активируй рычаг. До активации физически закрытые ворота, за ними картограф."
	rules = Requirements.read(prompt)
	Requirements.apply(world, rules, true)
	valid = GeneratedWorldPlan.prepare(world).valid
	_check(valid and Requirements.errors(world, rules).is_empty() and world.forms[0].interior.get("gate_after") == 2, "План привязывает запертые ворота к рычагу и помещает цель за ними")
	var impossible := world.duplicate(true)
	impossible.story_points[1] = {"x": 4, "z": 6}
	_check(not GeneratedWorldPlan.validate(impossible).valid, "План с рычагом за своими закрытыми воротами отклоняется")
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
			_check(not constructor.rules_panel.visible, "На стартовом экране правила генерации свёрнуты")
			_check(not constructor.theme_controls.visible, "В локальном режиме отсутствует выбор готовой темы")
			constructor.rules_button.button_pressed = true
			_check(constructor.rules_panel.visible and constructor.mode_select.is_visible_in_tree() and constructor.size_select.is_visible_in_tree(), "Режим и размер доступны в раскрытых правилах")
			constructor.size_select.select(3)
			constructor.size_select.item_selected.emit(3)
			constructor.dimensions_edit.text = "512 × 256"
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
	var start := game.current_screen as CreateWorldScreen
	_check(is_instance_valid(start), "Игра открывает старт с полем описания")
	start.set_api_available(false)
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
	game.queue_free()
	await get_tree().process_frame
	AppState.clear_world()

func _control_inside_viewport(control: Control, viewport_size: Vector2) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.position.x + rect.size.x <= viewport_size.x + 0.5 and rect.position.y + rect.size.y <= viewport_size.y + 0.5

func _control_inside_viewport_horizontally(control: Control, viewport_size: Vector2) -> bool:
	var rect := control.get_global_rect()
	return control.is_visible_in_tree() and rect.position.x >= -0.5 and rect.position.x + rect.size.x <= viewport_size.x + 0.5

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
