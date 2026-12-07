class_name CreateWorldScreen
extends Control

signal generate_requested(description: String, options: Dictionary)
signal settings_requested
signal about_requested

const Figma := preload("res://scripts/ui/figma_ui.gd")
const AssetControls := preload("res://scripts/ui/asset_controls.gd")
const EXAMPLES := {
	"Волшебный лес": "Создай волшебный лес 50 × 50 м на рассвете: 80 деревьев, три деревянных домика с интерьерами, светящиеся грибы, пеньки и зайцы. Собери три лесных кристалла. Затем поговори с лесником Мироном в домике.",
	"Остров с маяком посреди моря": "Создай скалистый остров 50 × 50 м посреди моря. Прочитай журнал радиста, включи маяк и поговори со смотрительницей, которая подтвердит, что судно получило сигнал.",
	"Пирамида в пустыне": "Создай каменную пирамиду 50 × 50 м вместе с окружающей пустыней и дюнами. Активируй рычаг снаружи, чтобы поднять закрытые ворота пирамиды. Западный вход ведёт в две комнаты. Затем прочитай надпись в дальней комнате."
}
const SIZES := ["small", "medium", "large", "custom"]
const THEMES := ["auto", "fantasy_forest", "abandoned_castle", "mars_station", "ancient_temple", "ice_cave"]
var description_edit: TextEdit
var theme_select: OptionButton
var theme_controls: VBoxContainer
var dimensions_edit: LineEdit
var size_select: OptionButton
var mode_select: OptionButton
var api_note: Label
var error_label: Label
var ai_available := false
var free_generation := false
var preferred_mode := 0
var api_connection_note := ""
var page_scroll: ScrollContainer
var page_margin: MarginContainer
var content: VBoxContainer
var main_layout: BoxContainer
var title_label: Label
var subtitle: Label
var hint: Label
var footer_gap: Control
var generate_button: Button
var rules_overlay: ColorRect
var rules_panel: PanelContainer
var rules_button: Button
var rules_scroll: ScrollContainer
var rules_details: VBoxContainer
var rules_content: VBoxContainer
var rules_error: Label
var rule_options: BoxContainer
var asset_controls: AssetControls

func _ready() -> void:
	theme = UIFactory.game_theme()
	var art := Figma.backdrop(self)
	Figma.art(art, preload("res://assets/figma/start-dots.svg"), Rect2(191, 899, 2647, 1657), 0.0, true)
	Figma.art(art, preload("res://assets/figma/start-orbit-back.svg"), Rect2(2627.81, -1014, 7208.201, 3916.448))
	Figma.art(art, preload("res://assets/figma/start-orbit-front.svg"), Rect2(2338, -694.8, 6890.371, 3688.031))

	page_scroll = ScrollContainer.new()
	page_scroll.name = "PageScroll"
	page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIFactory.full_rect(page_scroll)
	add_child(page_scroll)
	page_margin = UIFactory.make_margin(104, 76, 98, 36)
	page_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_scroll.add_child(page_margin)
	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 13)
	page_margin.add_child(content)

	title_label = Figma.label("Опиши свой мир\nи пройди его в 3D", 78, Figma.TEXT, 700, true)
	title_label.add_theme_constant_override("line_spacing", -33)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(title_label)
	subtitle = Figma.label("Придумай свою тематику игры и исследуй.", 33, Figma.MUTED, 300)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(subtitle)
	_spacer(content, 7)

	main_layout = BoxContainer.new()
	main_layout.add_theme_constant_override("separation", 16)
	content.add_child(main_layout)
	_build_prompt()
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 12)
	chips.add_theme_constant_override("v_separation", 8)
	content.add_child(chips)
	for example in EXAMPLES:
		var chip := Figma.button(example, 47, 22, Figma.PANEL, true, 20, 300)
		chip.name = "Example_" + str(EXAMPLES.keys().find(example))
		chip.tooltip_text = "Вставить пример, чтобы отредактировать его перед генерацией"
		chip.pressed.connect(_fill_example.bind(EXAMPLES[example]))
		chips.add_child(chip)
	rules_button = Figma.button("Правила генерации", 47, 20, Figma.PANEL.lightened(0.08), true, 20)
	rules_button.name = "GenerationRulesButton"
	rules_button.pressed.connect(_open_rules)
	chips.add_child(rules_button)

	error_label = Figma.label("", 17, Color("ffa98e"))
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	error_label.hide()
	content.add_child(error_label)

	footer_gap = _spacer(content, 30)
	var footer := HFlowContainer.new()
	footer.add_theme_constant_override("h_separation", 14)
	content.add_child(footer)
	hint = Figma.label("Подсказка: упомяни атмосферу, место, объекты и то, что хочется почувствовать", 23, Color("d8d5b5"), 300, true)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)
	var settings := Figma.button("Настройки", 32, 16, Figma.PANEL, true)
	settings.pressed.connect(func(): settings_requested.emit())
	footer.add_child(settings)
	var quit := Figma.button("Выйти", 32, 16, Figma.PANEL, true)
	quit.name = "QuitButton"
	quit.tooltip_text = "Закрыть приложение"
	quit.pressed.connect(func(): get_tree().quit())
	footer.add_child(quit)

	_build_rules()
	resized.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	_update_api_ui()

func _build_prompt() -> void:
	description_edit = TextEdit.new()
	description_edit.name = "DescriptionEdit"
	description_edit.tooltip_text = "Описание мира"
	description_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	description_edit.placeholder_text = "Например: Создай заброшенный замок в тёмном лесу..."
	description_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	description_edit.add_theme_font_override("font", Figma.font(300))
	description_edit.add_theme_font_size_override("font_size", 28)
	description_edit.add_theme_color_override("font_color", Figma.TEXT)
	description_edit.add_theme_color_override("font_placeholder_color", Color(Figma.MUTED, 0.67))
	description_edit.add_theme_stylebox_override("normal", Figma.style(Figma.PANEL, 10, true, 26, 13))
	var focus := Figma.style(Color.TRANSPARENT, 10, true, 26, 13)
	focus.border_color = Figma.LIME
	description_edit.add_theme_stylebox_override("focus", focus)
	description_edit.text_changed.connect(func(): error_label.hide())
	description_edit.gui_input.connect(_prompt_input)
	main_layout.add_child(description_edit)

	generate_button = Figma.button("Создать мир", 68, 34, Figma.ORANGE, false, 10, 600)
	generate_button.name = "GenerateButton"
	generate_button.custom_minimum_size.x = 270
	generate_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	generate_button.pressed.connect(_submit)
	main_layout.add_child(generate_button)

func _build_rules() -> void:
	rules_overlay = ColorRect.new()
	rules_overlay.name = "GenerationRulesModal"
	rules_overlay.color = Color(0, 0, 0, 0.67)
	rules_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	UIFactory.full_rect(rules_overlay)
	rules_overlay.hide()
	add_child(rules_overlay)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIFactory.full_rect(center)
	rules_overlay.add_child(center)

	rules_panel = PanelContainer.new()
	rules_panel.name = "GenerationRules"
	rules_panel.add_theme_stylebox_override("panel", Figma.style(Figma.PANEL, 14, true, 22, 18))
	center.add_child(rules_panel)
	rules_content = VBoxContainer.new()
	rules_content.add_theme_constant_override("separation", 14)
	rules_panel.add_child(rules_content)
	var header := HBoxContainer.new()
	rules_content.add_child(header)
	var title := Figma.label("Правила генерации", 28, Figma.TEXT, 600)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Figma.button("×", 38, 22)
	close.tooltip_text = "Закрыть правила"
	close.pressed.connect(_close_rules)
	header.add_child(close)

	rules_scroll = ScrollContainer.new()
	rules_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rules_scroll.follow_focus = true
	rules_content.add_child(rules_scroll)
	rules_details = VBoxContainer.new()
	rules_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_details.add_theme_constant_override("separation", 10)
	rules_scroll.add_child(rules_details)
	rules_details.minimum_size_changed.connect(_fit_rules_modal)
	rule_options = BoxContainer.new()
	rule_options.add_theme_constant_override("separation", 12)
	rules_details.add_child(rule_options)

	mode_select = _option(rule_options, "Режим", ["ИИ", "Офлайн"])
	mode_select.item_selected.connect(func(index):
		preferred_mode = index
		_update_rules())
	size_select = _option(rule_options, "Размер карты", ["Маленький", "Средний", "Большой", "Свой размер"])
	size_select.select(1)
	size_select.item_selected.connect(func(_index): _update_rules())

	theme_controls = VBoxContainer.new()
	theme_controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule_options.add_child(theme_controls)
	theme_select = _option(theme_controls, "Тематика", ["Авто по описанию", "Волшебный лес", "Заброшенный замок", "Марсианская станция", "Древний храм", "Ледяная пещера"])

	dimensions_edit = LineEdit.new()
	dimensions_edit.custom_minimum_size.y = 38
	dimensions_edit.placeholder_text = "Ширина × глубина, например 512 × 256"
	dimensions_edit.add_theme_font_override("font", Figma.font())
	dimensions_edit.add_theme_stylebox_override("normal", Figma.style(Figma.PANEL, 8, true))
	dimensions_edit.text_changed.connect(func(_text): rules_error.hide())
	dimensions_edit.text_submitted.connect(func(_text): _submit())
	rules_details.add_child(dimensions_edit)
	rules_error = Figma.label("", 16, Color("ffa98e"))
	rules_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_error.hide()
	rules_details.add_child(rules_error)

	asset_controls = AssetControls.new()
	rules_details.add_child(asset_controls)
	api_note = Figma.label("", 16, Figma.MUTED)
	api_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_details.add_child(api_note)

	var footer := HFlowContainer.new()
	footer.add_theme_constant_override("h_separation", 8)
	footer.add_theme_constant_override("v_separation", 6)
	rules_content.add_child(footer)
	var history := SaveService.load_descriptions()
	if not history.is_empty():
		var previous := Figma.button("Последнее описание", 33, 15)
		previous.pressed.connect(func():
			_close_rules()
			_fill_example(str(history[0])))
		footer.add_child(previous)
	var about := Figma.button("Об игре", 33, 15)
	about.pressed.connect(func():
		_close_rules()
		about_requested.emit())
	footer.add_child(about)
	var done := Figma.button("Готово", 33, 16, Figma.ORANGE, false)
	done.name = "GenerationRulesDoneButton"
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.pressed.connect(_close_rules)
	footer.add_child(done)

func set_api_available(value: bool, generated_geometry := false, note := "") -> void:
	ai_available = value
	free_generation = generated_geometry
	api_connection_note = note
	if mode_select:
		_update_api_ui()

func restore(description: String, options: Dictionary) -> void:
	description_edit.text = description
	if not options.is_empty():
		preferred_mode = 0 if options.get("mode") == "ai" else 1
		mode_select.select(preferred_mode)
		size_select.select(maxi(0, SIZES.find(options.get("size", "medium"))))
		theme_select.select(maxi(0, THEMES.find(options.get("theme", "auto"))))
		var dimensions = options.get("dimensions")
		if options.has("dimensions_input"):
			dimensions_edit.text = options.dimensions_input
		elif dimensions is Vector2i:
			dimensions_edit.text = "%d × %d" % [dimensions.x, dimensions.y]
	_update_rules()
	asset_controls.restore(options)

func draft_options() -> Dictionary:
	var use_ai := preferred_mode == 0
	var options := {
		"mode": "ai" if use_ai else "offline",
		"theme": "auto" if use_ai and free_generation else THEMES[theme_select.selected],
		"size": SIZES[size_select.selected], "difficulty": "normal", "density": "medium"
	}
	if size_select.selected == 3:
		options.dimensions = _read_dimensions()
	options.merge(asset_controls.options())
	return options

func _option(parent: BoxContainer, caption: String, items: Array) -> OptionButton:
	var field := VBoxContainer.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(field)
	field.add_child(Figma.label(caption, 16, Figma.MUTED))
	var option := OptionButton.new()
	option.custom_minimum_size.y = 40
	option.add_theme_font_override("font", Figma.font())
	option.add_theme_font_size_override("font_size", 17)
	option.add_theme_stylebox_override("normal", Figma.style(Figma.PANEL, 8, true))
	option.add_theme_stylebox_override("hover", Figma.style(Figma.PANEL.lightened(0.13), 8, true))
	option.add_theme_stylebox_override("pressed", Figma.style(Figma.PANEL, 8, true))
	var focus := Figma.style(Color.TRANSPARENT, 8, true)
	focus.border_color = Figma.LIME
	option.add_theme_stylebox_override("focus", focus)
	var popup := option.get_popup()
	popup.add_theme_font_override("font", Figma.font())
	popup.add_theme_stylebox_override("panel", Figma.style(Figma.PANEL, 8, true))
	for item in items:
		option.add_item(item)
	field.add_child(option)
	return option

func _spacer(parent: Control, height: int) -> Control:
	var space := Control.new()
	space.custom_minimum_size.y = height
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(space)
	return space

func _fill_example(text: String) -> void:
	description_edit.text = text
	description_edit.grab_focus()
	error_label.hide()

func _prompt_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		description_edit.accept_event()
		_submit()

func _open_rules() -> void:
	if rules_overlay.visible:
		return
	page_scroll.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	rules_overlay.show()
	_fit_rules_modal()
	mode_select.grab_focus()

func _close_rules() -> void:
	rules_overlay.hide()
	rules_error.hide()
	page_scroll.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	rules_button.grab_focus()

func _input(event: InputEvent) -> void:
	if rules_overlay.visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close_rules()

func _fit_rules_modal() -> void:
	var width := minf(690.0, size.x - 32.0)
	rules_panel.custom_minimum_size.x = width
	rule_options.vertical = width < 540.0
	var frame_height := rules_panel.get_combined_minimum_size().y - rules_scroll.custom_minimum_size.y
	rules_scroll.custom_minimum_size.y = minf(rules_details.get_combined_minimum_size().y, maxf(60.0, size.y - frame_height - 32.0))

func _apply_responsive_layout() -> void:
	if not page_margin:
		return
	var narrow := size.x < 980.0
	var side := roundi(size.x * (0.055 if narrow else 0.082))
	page_margin.add_theme_constant_override("margin_left", side)
	page_margin.add_theme_constant_override("margin_right", side)
	page_margin.add_theme_constant_override("margin_top", roundi(clampf(size.y * 0.088, 30, 70)))
	page_margin.add_theme_constant_override("margin_bottom", 20 if narrow else 36)
	content.add_theme_constant_override("separation", 10 if narrow else 13)
	main_layout.vertical = narrow
	main_layout.add_theme_constant_override("separation", 10 if narrow else 16)
	title_label.add_theme_font_size_override("font_size", clampi(roundi(size.x * 0.061), 34, 86))
	title_label.add_theme_constant_override("line_spacing", -23 if narrow else -33)
	subtitle.add_theme_font_size_override("font_size", 27 if narrow else 33)
	hint.add_theme_font_size_override("font_size", 18 if narrow else 23)
	footer_gap.custom_minimum_size.y = 14 if narrow else 30
	generate_button.custom_minimum_size = Vector2(0 if narrow else roundi(size.x * 0.211), 56 if narrow else 68)
	description_edit.add_theme_font_size_override("font_size", 23 if narrow else 28)
	var padding := description_edit.get_theme_stylebox("normal").get_minimum_size().y
	description_edit.custom_minimum_size.y = description_edit.get_line_height() * 3 + padding
	_fit_rules_modal()

func _update_api_ui() -> void:
	mode_select.set_item_disabled(0, not ai_available)
	mode_select.select(preferred_mode)
	_update_rules()

func _update_rules() -> void:
	var use_ai := mode_select.selected == 0
	theme_controls.visible = not (use_ai and free_generation)
	dimensions_edit.visible = size_select.selected == 3
	rules_error.hide()
	if not ai_available:
		api_note.text = api_connection_note if not api_connection_note.is_empty() else "ИИ недоступен. Проверь подключение или выбери офлайн-режим."
	elif not use_ai:
		api_note.text = "Мир создаст офлайн-алгоритм."
	else:
		api_note.text = api_connection_note if not api_connection_note.is_empty() else "Описание будет отправлено подключённой модели."

func _submit() -> void:
	var text := description_edit.text.strip_edges()
	if text.is_empty():
		if rules_overlay.visible:
			_close_rules()
		_show_error("Опиши мир, который хочешь создать.")
		description_edit.grab_focus()
		return
	var options := draft_options()
	if options.mode == "ai" and not ai_available:
		if rules_overlay.visible:
			_close_rules()
		_show_error(api_connection_note if not api_connection_note.is_empty() else "Модель ИИ недоступна. Запусти Ollama и вернись в окно игры.")
		return
	if size_select.selected == 3:
		var dimensions: Vector2i = options.dimensions
		if dimensions == Vector2i.ZERO:
			_show_dimensions_error("Укажи ширину и глубину в клетках, например 512 × 256.")
			return
		if (not free_generation or options.mode != "ai") and mini(dimensions.x, dimensions.y) < WorldValidator.MIN_MAP:
			_show_dimensions_error("В этом режиме каждая сторона должна быть от 12 клеток.")
			return
	error_label.hide()
	if rules_overlay.visible:
		_close_rules()
	generate_requested.emit(text, options)

func _read_dimensions() -> Vector2i:
	var parts := dimensions_edit.text.to_lower().replace("×", "x").replace("х", "x").split("x")
	if parts.size() != 2:
		return Vector2i.ZERO
	var dimensions := Vector2i.ZERO
	for index in 2:
		var value := parts[index].strip_edges()
		if not value.is_valid_int() or value.to_int() < 1 or value.to_int() > 2147483647:
			return Vector2i.ZERO
		dimensions[index] = value.to_int()
	return dimensions

func _show_error(text: String) -> void:
	error_label.text = text
	error_label.show()

func _show_dimensions_error(text: String) -> void:
	error_label.hide()
	rules_error.text = text
	rules_error.show()
	_open_rules()
	dimensions_edit.grab_focus()
