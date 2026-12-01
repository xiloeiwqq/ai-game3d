extends VBoxContainer

const Figma := preload("res://scripts/ui/figma_ui.gd")
const Library := preload("res://scripts/generation/asset_library.gd")
const WorldAssets := preload("res://scripts/generation/world_assets.gd")

var model_select: MenuButton
var texture_select: OptionButton
var information: Label
var selected_models: Array[String] = []
var selected_texture := ""

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var toggle := Figma.button("Внешние ресурсы  ▾", 34, 16)
	toggle.name = "ExternalAssetsButton"
	toggle.toggle_mode = true
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(toggle)
	var library := VBoxContainer.new()
	library.name = "ExternalAssetLibrary"
	library.hide()
	library.add_theme_constant_override("separation", 7)
	add_child(library)
	toggle.toggled.connect(func(open):
		library.visible = open
		toggle.text = "Внешние ресурсы  ▴" if open else "Внешние ресурсы  ▾"
		if open:
			var scroll := _find_scroll()
			if scroll:
				scroll.ensure_control_visible.call_deferred(library)
	)

	model_select = MenuButton.new()
	model_select.name = "ImportedModels"
	model_select.add_theme_font_override("font", Figma.font())
	model_select.get_popup().hide_on_checkable_item_selection = false
	model_select.get_popup().id_pressed.connect(_toggle_model)
	_make_import_row(library, model_select, "Импорт GLB", "model")

	texture_select = OptionButton.new()
	texture_select.name = "ImportedGroundTexture"
	texture_select.add_theme_font_override("font", Figma.font())
	texture_select.item_selected.connect(func(index): selected_texture = str(texture_select.get_item_metadata(index)))
	_make_import_row(library, texture_select, "Импорт PNG/JPG", "texture")

	information = Figma.label("Выбранные модели появятся в мире. Текстура применяется к земле.", 15, Figma.MUTED)
	information.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	library.add_child(information)
	_refresh()

func options() -> Dictionary:
	var result := {}
	if not selected_models.is_empty():
		result.model_assets = selected_models.duplicate()
	if not selected_texture.is_empty():
		result.ground_texture = selected_texture
	return result

func restore(options_data: Dictionary) -> void:
	selected_models.clear()
	for id in options_data.get("model_assets", []):
		if not Library.entry(id, "model").is_empty():
			selected_models.append(id)
	var texture_id := str(options_data.get("ground_texture", ""))
	selected_texture = texture_id if not Library.entry(texture_id, "texture").is_empty() else ""
	_refresh()

func _make_import_row(parent: Control, select: Button, caption: String, kind: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	select.custom_minimum_size.y = 37
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select.add_theme_stylebox_override("normal", Figma.style(Figma.PANEL, 8, true))
	select.add_theme_stylebox_override("hover", Figma.style(Figma.PANEL.lightened(0.13), 8, true))
	select.add_theme_stylebox_override("pressed", Figma.style(Figma.PANEL, 8, true))
	row.add_child(select)
	var button := Figma.button(caption, 37, 16)
	button.pressed.connect(_pick_file.bind(kind))
	row.add_child(button)

func _pick_file(kind: String) -> void:
	var dialog := FileDialog.new()
	dialog.title = "Импортировать 3D-модель" if kind == "model" else "Импортировать текстуру земли"
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = PackedStringArray(["*.glb ; Модель GLB"] if kind == "model" else ["*.png, *.jpg, *.jpeg ; Текстура PNG/JPG"])
	add_child(dialog)
	dialog.file_selected.connect(func(path):
		_import_file(path)
		dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.75)

func _import_file(path: String) -> void:
	var result := Library.import_file(path)
	if not result.ok:
		information.text = result.error
		return
	var item: Dictionary = result.item
	if item.id.begins_with("t_"):
		selected_texture = item.id
	elif item.id not in selected_models and selected_models.size() < WorldAssets.MAX_MODELS:
		selected_models.append(item.id)
	_refresh()
	information.text = "Добавлено в библиотеку: %s." % item.label

func _refresh() -> void:
	var models := Library.list("model")
	var menu := model_select.get_popup()
	menu.clear()
	model_select.disabled = models.is_empty()
	for index in models.size():
		var item := models[index]
		menu.add_check_item(item.label, index)
		menu.set_item_metadata(index, item.id)
		menu.set_item_checked(index, item.id in selected_models)
	_update_label()
	texture_select.clear()
	texture_select.add_item("Текстура земли по умолчанию")
	texture_select.set_item_metadata(0, "")
	for item in Library.list("texture"):
		texture_select.add_item(item.label)
		var index := texture_select.item_count - 1
		texture_select.set_item_metadata(index, item.id)
		if item.id == selected_texture:
			texture_select.select(index)

func _toggle_model(index: int) -> void:
	var menu := model_select.get_popup()
	var id := str(menu.get_item_metadata(index))
	if id in selected_models:
		selected_models.erase(id)
		menu.set_item_checked(index, false)
	elif selected_models.size() < WorldAssets.MAX_MODELS:
		selected_models.append(id)
		menu.set_item_checked(index, true)
	else:
		information.text = "Можно выбрать до %d моделей на один мир." % WorldAssets.MAX_MODELS
	_update_label()

func _update_label() -> void:
	model_select.text = "3D-модели · выбрано %d" % selected_models.size()

func _find_scroll() -> ScrollContainer:
	var parent := get_parent()
	while parent:
		if parent is ScrollContainer:
			return parent
		parent = parent.get_parent()
	return null
