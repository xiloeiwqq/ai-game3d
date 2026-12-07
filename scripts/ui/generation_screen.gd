class_name GenerationScreen
extends Control

signal retry_requested
signal back_requested

const Figma := preload("res://scripts/ui/figma_ui.gd")
const STAGES := ["Проектируем схему и модели", "Схема готова", "Параметры карты", "Проверяем маршруты", "Собираем 3D-мир"]

var title_label: Label
var status_label: Label
var subtitle_label: Label
var stage_label: Label
var spinner: TextureRect
var error_panel: PanelContainer
var error_label: Label
var content: BoxContainer
var outer_margin: MarginContainer
var help_offset: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UIFactory.game_theme()
	var art := Figma.backdrop(self)
	Figma.art(art, preload("res://assets/figma/start-dots.svg"), Rect2(2085, 820, 2647, 1657), PI)
	Figma.art(art, preload("res://assets/figma/loading-dots.svg"), Rect2(262, 244.14, 4501, 2232.44), 0.0, true)
	Figma.art(art, preload("res://assets/figma/loading-grid.svg"), Rect2(0, 6, 2661.028, 1533), PI, true)
	Figma.art(art, preload("res://assets/figma/loading-dial-outer.svg"), Rect2(3472, 1200, 1521.967, 1521.974), -PI / 2.0)
	Figma.art(art, preload("res://assets/figma/loading-dial-ticks.svg"), Rect2(3472, 1200, 1521.967, 1521.974), -PI / 2.0)
	Figma.art(art, preload("res://assets/figma/loading-dial-inner.svg"), Rect2(3631.8, 1359.8, 1362.16, 1362.188), -PI / 2.0)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	UIFactory.full_rect(scroll)
	add_child(scroll)
	outer_margin = UIFactory.make_margin(99, 94, 103, 44)
	outer_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(outer_margin)
	content = BoxContainer.new()
	content.add_theme_constant_override("separation", 28)
	outer_margin.add_child(content)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.31
	left.add_theme_constant_override("separation", 12)
	content.add_child(left)
	title_label = Figma.label("Создаём твой мир", 73, Figma.LIME, 600, true)
	title_label.add_theme_constant_override("line_spacing", -33)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.max_lines_visible = 3
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left.add_child(title_label)
	subtitle_label = Figma.label("", 30, Figma.MUTED, 300, true)
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(subtitle_label)

	var stage_offset := Control.new()
	stage_offset.custom_minimum_size.y = 18
	left.add_child(stage_offset)
	var stage := HBoxContainer.new()
	stage.add_theme_constant_override("separation", 16)
	left.add_child(stage)
	spinner = TextureRect.new()
	spinner.texture = preload("res://assets/figma/loading-spinner.svg")
	spinner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	spinner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	spinner.custom_minimum_size = Vector2(45, 45)
	spinner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	spinner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spinner.resized.connect(func(): spinner.pivot_offset = spinner.size * 0.5)
	stage.add_child(spinner)
	stage_label = Figma.label(STAGES[0], 32, Figma.MUTED, 500)
	stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.add_child(stage_label)
	status_label = Figma.label("", 17, Figma.MUTED, 300)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(status_label)
	_build_error(left)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(right)
	help_offset = Control.new()
	right.add_child(help_offset)
	_build_controls(right)
	resized.connect(_responsive)
	_responsive()

func _build_controls(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 266
	panel.add_theme_stylebox_override("panel", Figma.style(Figma.PANEL, 8, true, 28, 26))
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := Figma.label("Управление", 27, Figma.TEXT, 600)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(title)
	var groups := HBoxContainer.new()
	groups.alignment = BoxContainer.ALIGNMENT_CENTER
	groups.add_theme_constant_override("separation", 36)
	box.add_child(groups)
	var movement := VBoxContainer.new()
	movement.alignment = BoxContainer.ALIGNMENT_CENTER
	groups.add_child(movement)
	var keys := GridContainer.new()
	keys.columns = 3
	keys.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	movement.add_child(keys)
	for key in ["", "W", "", "A", "S", "D"]:
		keys.add_child(_key(key, 46, 46) if not key.is_empty() else Control.new())
	var movement_caption := Figma.label("Передвижение", 24)
	movement_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	movement.add_child(movement_caption)

	var menu := VBoxContainer.new()
	menu.size_flags_vertical = Control.SIZE_SHRINK_END
	groups.add_child(menu)
	var escape := _key("Esc", 63, 39)
	escape.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.add_child(escape)
	var menu_caption := Figma.label("Меню", 24)
	menu_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu.add_child(menu_caption)

func _key(text: String, width: int, height: int) -> Label:
	var result := Figma.label(text, 21, Figma.TEXT, 500)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result.custom_minimum_size = Vector2(width, height)
	result.add_theme_stylebox_override("normal", Figma.style(Figma.PANEL, 6, true, 3, 0))
	return result

func _build_error(parent: VBoxContainer) -> void:
	error_panel = PanelContainer.new()
	error_panel.add_theme_stylebox_override("panel", Figma.style(Figma.PANEL, 8, true, 16, 14))
	error_panel.hide()
	parent.add_child(error_panel)
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 10)
	error_panel.add_child(details)
	error_label = Figma.label("", 17, Color("ffa98e"))
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(error_label)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	details.add_child(actions)
	var back := Figma.button("Изменить описание", 40, 16)
	back.pressed.connect(func(): back_requested.emit())
	actions.add_child(back)
	var retry := Figma.button("Повторить", 40, 16, Figma.ORANGE, false)
	retry.pressed.connect(func(): retry_requested.emit())
	actions.add_child(retry)

func _responsive() -> void:
	var narrow := size.x < 920.0
	content.vertical = narrow
	var side := roundi(size.x * (0.055 if narrow else 0.078))
	outer_margin.add_theme_constant_override("margin_left", side)
	outer_margin.add_theme_constant_override("margin_right", side if narrow else side + 44)
	outer_margin.add_theme_constant_override("margin_top", roundi(clampf(size.y * 0.105, 30, 86)))
	help_offset.custom_minimum_size.y = 0 if narrow else clampf(size.y * 0.325, 122, 250)
	title_label.add_theme_font_size_override("font_size", clampi(roundi(size.x * 0.057), 33, 80))

func begin(world_name: String, mode: String) -> void:
	set_world_name(world_name)
	subtitle_label.text = "Офлайн-генерация" if mode == "offline" else "Загрузка может занять несколько минут"
	set_stage(0, "")

func set_world_name(world_name: String) -> void:
	title_label.text = "«%s»" % world_name.strip_edges().left(64)

func set_stage(index: int, status: String) -> void:
	stage_label.text = STAGES[clampi(index, 0, STAGES.size() - 1)]
	status_label.text = status

func complete() -> void:
	spinner.hide()
	stage_label.text = "Мир готов"
	stage_label.add_theme_color_override("font_color", Figma.LIME)
	status_label.text = ""

func show_error(message: String) -> void:
	spinner.hide()
	stage_label.text = "Мир пока не создан"
	status_label.text = ""
	error_label.text = message
	error_panel.show()

func _process(delta: float) -> void:
	if spinner and spinner.visible and not GameSettings.reduce_motion:
		spinner.rotation = fmod(spinner.rotation + delta * 4.2, TAU)
