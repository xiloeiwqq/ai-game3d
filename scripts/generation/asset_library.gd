extends RefCounted

const DIRECTORY := "user://world_assets"
const MODEL_LIMIT := 32 * 1024 * 1024
const IMAGE_LIMIT := 16 * 1024 * 1024
const IMAGE_SIDE := 4096

static func import_file(source: String) -> Dictionary:
	var extension := source.get_extension().to_lower()
	var kind := "model" if extension == "glb" else "texture"
	if extension not in ["glb", "png", "jpg", "jpeg"]:
		return {"ok": false, "error": "Выбери модель GLB или текстуру PNG/JPG."}
	var file := FileAccess.open(source, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Файл не удалось открыть."}
	var limit := MODEL_LIMIT if kind == "model" else IMAGE_LIMIT
	if file.get_length() > limit:
		return {"ok": false, "error": "Файл слишком большой. Лимит для моделей — 32 МиБ, для текстур — 16 МиБ."}
	var bytes := file.get_buffer(file.get_length())
	file.close()
	if kind == "model":
		var verified := _decode_model(bytes)
		if verified.is_empty():
			return {"ok": false, "error": "Нужен GLB 2.0 с геометрией и встроенными ресурсами."}
		verified.scene.free()
	else:
		var picture := _decode_image(bytes, extension)
		if picture == null:
			return {"ok": false, "error": "Не удалось открыть текстуру PNG/JPG до 4096 × 4096 пикселей."}

	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(bytes)
	var id := ("m_" if kind == "model" else "t_") + hash_context.finish().hex_encode().left(32)
	var previous := entry(id, kind)
	if not previous.is_empty():
		return {"ok": true, "item": previous}

	var directory := ProjectSettings.globalize_path(DIRECTORY)
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return {"ok": false, "error": "Не удалось создать библиотеку ресурсов."}
	var target := DIRECTORY.path_join(id + "." + extension)
	var output := FileAccess.open(target, FileAccess.WRITE)
	if output == null:
		return {"ok": false, "error": "Не удалось сохранить ресурс."}
	var stored := output.store_buffer(bytes)
	output.close()
	var metadata := ConfigFile.new()
	metadata.set_value("asset", "extension", extension)
	metadata.set_value("asset", "label", source.get_file().get_basename().left(80))
	if not stored or metadata.save(DIRECTORY.path_join(id + ".cfg")) != OK:
		return {"ok": false, "error": "Не удалось сохранить ресурс в библиотеку."}
	return {"ok": true, "item": entry(id, kind)}

static func list(kind: String) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var directory := DirAccess.open(DIRECTORY)
	if directory == null:
		return items
	for filename in directory.get_files():
		if filename.ends_with(".cfg"):
			var item := entry(filename.get_basename(), kind)
			if not item.is_empty():
				items.append(item)
	items.sort_custom(func(a, b): return a.label.naturalnocasecmp_to(b.label) < 0)
	return items

static func entry(id: Variant, kind: String) -> Dictionary:
	if not id is String or id.length() != 34 or not id.begins_with("m_" if kind == "model" else "t_"):
		return {}
	for character in id.substr(2):
		if not character in "0123456789abcdef":
			return {}
	var metadata := ConfigFile.new()
	if metadata.load(DIRECTORY.path_join(id + ".cfg")) != OK:
		return {}
	var extension := str(metadata.get_value("asset", "extension", ""))
	if extension not in (["glb"] if kind == "model" else ["png", "jpg", "jpeg"]):
		return {}
	var path := DIRECTORY.path_join(id + "." + extension)
	if not FileAccess.file_exists(path):
		return {}
	return {"id": id, "label": str(metadata.get_value("asset", "label", id)), "path": path}

static func instantiate_model(id: String) -> Dictionary:
	var item := entry(id, "model")
	return _decode_model(FileAccess.get_file_as_bytes(item.path)) if not item.is_empty() else {}

static func texture(id: String) -> ImageTexture:
	var item := entry(id, "texture")
	if item.is_empty():
		return null
	var picture := _decode_image(FileAccess.get_file_as_bytes(item.path), item.path.get_extension())
	return ImageTexture.create_from_image(picture) if picture else null

static func _decode_model(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 20 or bytes.size() > MODEL_LIMIT or bytes.decode_u32(0) != 0x46546c67 or bytes.decode_u32(4) != 2 or bytes.decode_u32(8) != bytes.size() or bytes.decode_u32(16) != 0x4e4f534a:
		return {}
	var length := bytes.decode_u32(12)
	if length > bytes.size() - 20:
		return {}
	var content = JSON.parse_string(bytes.slice(20, 20 + length).get_string_from_utf8())
	if not content is Dictionary or _has_external_uri(content):
		return {}
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_buffer(bytes, "", state) != OK:
		return {}
	var scene := document.generate_scene(state) as Node3D
	if scene == null:
		return {}
	var bounds := mesh_bounds(scene)
	if not bounds.position.is_finite() or not bounds.size.is_finite() or not bounds.has_surface():
		scene.free()
		return {}
	return {"scene": scene, "bounds": bounds}

static func _has_external_uri(value: Variant) -> bool:
	# GLB files in the library should render independently of the original directory.
	if value is Dictionary:
		for key in value:
			if key == "uri" and (not value[key] is String or not value[key].begins_with("data:")):
				return true
			if _has_external_uri(value[key]):
				return true
	elif value is Array:
		for item in value:
			if _has_external_uri(item):
				return true
	return false

static func mesh_bounds(node: Node, parent_transform := Transform3D.IDENTITY, visible_only := false) -> AABB:
	var transform := parent_transform
	if node is Node3D:
		if visible_only and not node.visible:
			return AABB()
		transform *= node.transform
	var bounds: AABB = transform * node.get_aabb() if node is MeshInstance3D and node.mesh else AABB()
	for child in node.get_children():
		var extent := mesh_bounds(child, transform, visible_only)
		if extent.has_surface():
			bounds = bounds.merge(extent) if bounds.has_surface() else extent
	return bounds

static func _decode_image(bytes: PackedByteArray, extension: String) -> Image:
	if bytes.size() > IMAGE_LIMIT:
		return null
	var picture := Image.new()
	var result := picture.load_png_from_buffer(bytes) if extension == "png" else picture.load_jpg_from_buffer(bytes)
	if result != OK or picture.is_empty() or maxi(picture.get_width(), picture.get_height()) > IMAGE_SIDE:
		return null
	picture.generate_mipmaps()
	return picture
