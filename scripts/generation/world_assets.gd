extends RefCounted

const Library := preload("res://scripts/generation/asset_library.gd")
const Interior := preload("res://scripts/generation/interior_plan.gd")
const Stairs := preload("res://scripts/generation/interior_stairs.gd")
const MAX_MODELS := 8
const FIELDS := ["asset_placements", "ground_texture"]
const ROTATIONS := [0, 90, 180, 270]
const ANCHORS := ["planned", "near_start", "away_from_start"]

static func plan_errors(world: Dictionary, bounds: Vector2i) -> Array[String]:
	var errors: Array[String] = []
	if world.has("ground_texture") and Library.entry(world.ground_texture, "texture").is_empty():
		errors.append("Текстура земли отсутствует в локальной библиотеке.")
	var models = world.get("asset_placements", [])
	if not models is Array or models.size() > MAX_MODELS:
		errors.append("В одном мире можно разместить до %d импортированных моделей." % MAX_MODELS)
		return errors
	var occupied := {}
	for item in models:
		if not item is Dictionary or item.size() != 4 or not item.has_all(["id", "x", "z", "rotation"]):
			errors.append("Для импортированной модели нужны id, x, z и rotation.")
			continue
		if Library.entry(item.id, "model").is_empty():
			errors.append("Импортированная модель отсутствует в локальной библиотеке.")
			continue
		if not _coordinate(item.x, bounds.x) or not _coordinate(item.z, bounds.y) or not _valid_rotation(item.rotation):
			errors.append("Импортированная модель выходит за карту или имеет неверный поворот.")
			continue
		var cell := Vector2i(int(item.x), int(item.z))
		if occupied.has(cell):
			errors.append("Импортированные модели пересекаются в клетке %s." % cell)
		occupied[cell] = true
	return errors

static func obstacles(world: Dictionary) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for item in world.get("asset_placements", []):
		result.append(Rect2i(Vector2i(int(item.x), int(item.z)), Vector2i.ONE))
	return result

static func access_errors(world: Dictionary, navigation, reachable: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	for item in world.get("asset_placements", []):
		var cell := Vector2i(int(item.x), int(item.z))
		var accessible := false
		for direction in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if reachable.has(navigation.region_of(cell + direction)):
				accessible = true
				break
		if not accessible:
			errors.append("Импортированная модель в клетке %s недоступна от точки старта." % cell)
	return errors

static func intersects_form(cell: Vector2i, forms: Array) -> bool:
	for form in forms:
		if form.shape == "island_sea":
			continue
		var footprint := Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
		if form.get("interior") is Dictionary:
			var plan := Interior.new(form)
			if plan.entrance == cell or plan.approach == cell or (form.interior.get("floors", 1) > 1 and Stairs.opening(footprint, form.interior.entrance, Stairs.style(form)).grow(1).has_point(cell)):
				return true
			if not footprint.has_point(cell):
				continue
			if not plan.rooms.any(func(room): return room.has_point(cell)):
				return true
		elif footprint.has_point(cell) and float(form.y) < 2.2:
			if form.solid or form.get("surface") in ["water", "lava"] or float(form.h) > 0.3:
				return true
	return false

static func attach(world: Dictionary, options: Dictionary, requested: Variant, validate: Callable) -> String:
	var selected: Array = options.get("model_assets", [])
	var texture_id: String = options.get("ground_texture", "")
	if selected.is_empty() and texture_id.is_empty():
		return ""
	var draft := world.duplicate(false)
	draft.asset_placements = []
	if not texture_id.is_empty():
		if Library.entry(texture_id, "texture").is_empty():
			return "Выбранная текстура отсутствует в библиотеке."
		draft.ground_texture = texture_id
	var bounds := Vector2i(int(world.map.width), int(world.map.depth))
	for id in selected:
		var asset := Library.entry(id, "model")
		if asset.is_empty():
			return "Выбранная 3D-модель отсутствует в библиотеке."
		var position := _position_model(draft, asset.id, bounds, requested, validate)
		if position.is_empty():
			return "Для модели «%s» не нашлось свободного места с доступом ко всем целям. Попробуй более просторную карту." % asset.label
		draft.asset_placements.append(position)
	if not draft.asset_placements.is_empty():
		world.asset_placements = draft.asset_placements
	if draft.has("ground_texture"):
		world.ground_texture = draft.ground_texture
	return ""

static func prompt(options: Dictionary) -> String:
	var selected: Array = options.get("model_assets", [])
	if selected.is_empty():
		return ""
	var inventory: Array[Dictionary] = []
	for id in selected:
		var item := Library.entry(id, "model")
		if not item.is_empty():
			inventory.append({"id": item.id, "name": item.label})
	return "\nПользователь выбрал локальные 3D-модели. Размести каждую в asset_placements как {id,anchor,x,z,rotation}, где x,z — клетка, rotation — 0, 90, 180 или 270. Для каждой модели выбери anchor: near_start, если она нужна у старта, away_from_start, если она нужна дальше по маршруту, иначе planned. Выбери координаты по описанию относительно старта и ориентиров. Оставь эти клетки свободными в forms: сборщик поставит туда готовые модели. Список: %s." % JSON.stringify(inventory)

static func adjust_schema(schema: Dictionary, options: Dictionary) -> void:
	var selected: Array = options.get("model_assets", [])
	schema.properties.erase("ground_texture")
	if selected.is_empty():
		schema.properties.erase("asset_placements")
	else:
		schema.required.append("asset_placements")
		schema.properties.asset_placements.minItems = mini(selected.size(), MAX_MODELS)
		schema.properties.asset_placements.items.required.append("anchor")
		schema.properties.asset_placements.items.properties.anchor = {"enum": ANCHORS}
		schema.properties.asset_placements.items.properties.id = {"enum": selected}
		schema.properties.asset_placements.maxItems = mini(selected.size(), MAX_MODELS)

static func has_requested_positions(selected: Array, proposals: Variant, bounds: Vector2i) -> bool:
	if selected.is_empty():
		return true
	if not proposals is Array or proposals.size() != selected.size():
		return false
	var seen := {}
	for item in proposals:
		if not item is Dictionary or item.get("id") not in selected or item.get("anchor") not in ANCHORS:
			return false
		if not _coordinate(item.get("x"), bounds.x) or not _coordinate(item.get("z"), bounds.y) or not _valid_rotation(item.get("rotation")):
			return false
		seen[item.id] = true
	return seen.size() == selected.size()

static func _position_model(world: Dictionary, id: String, bounds: Vector2i, requested: Variant, validate: Callable) -> Dictionary:
	var anchors: Array[Vector2i] = []
	var rotation := 0
	var relation := "planned"
	if requested is Array:
		for item in requested:
			if item is Dictionary and item.get("id") == id and _coordinate(item.get("x"), bounds.x) and _coordinate(item.get("z"), bounds.y):
				anchors.append(Vector2i(int(item.x), int(item.z)))
				relation = str(item.get("anchor", "planned"))
				if _valid_rotation(item.get("rotation")):
					rotation = int(item.rotation)
				break
	var location: Dictionary = world.player_start
	var start := Vector2i(int(location.get("x", location.get("cell_x", 0))), int(location.get("z", location.get("cell_z", 0))))
	var radius := maxi(2, mini(bounds.x, bounds.y) / 5)
	anchors.append_array([start, bounds / 2])
	if relation == "away_from_start":
		anchors.append_array([Vector2i.ZERO, bounds - Vector2i.ONE, Vector2i(0, bounds.y - 1), Vector2i(bounds.x - 1, 0)])
	var checked := {}
	for anchor in anchors:
		for offset in [0, 1, 2, 4, 7, 11]:
			for direction in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var candidate: Vector2i = (anchor + direction * offset).clamp(Vector2i.ZERO, bounds - Vector2i.ONE)
				if candidate == start or checked.has(candidate):
					continue
				var distance := (candidate - start).abs()
				var separation := maxi(distance.x, distance.y)
				if (relation == "near_start" and separation > mini(radius, 3)) or (relation == "away_from_start" and separation <= radius):
					continue
				checked[candidate] = true
				var item := {"id": id, "x": candidate.x, "z": candidate.y, "rotation": rotation}
				world.asset_placements.append(item)
				var verdict: Dictionary = validate.call(world)
				world.asset_placements.pop_back()
				if verdict.valid:
					return item
	return {}

static func _coordinate(value: Variant, limit: int) -> bool:
	return (value is float or value is int) and value >= 0 and value < limit and value == floorf(value)

static func _valid_rotation(value: Variant) -> bool:
	return _coordinate(value, 360) and int(value) in ROTATIONS
