class_name GameHUD
extends Control

signal resume_requested
signal menu_requested

const Figma := preload("res://scripts/ui/figma_ui.gd")

var count_label: Label
var timer_label: Label
var hint_label: Label
var toast_label: Label
var pause_overlay: Control
var world_name_label: Label
var mode_label: Label
var objective_label: Label
var interaction_panel: PanelContainer
var _interaction_title: Label
var _interaction_text: Label
var _interaction_key: Label
var _interaction_choices: VBoxContainer
var _interaction_step := -1
var _interaction_action := ""
var guide: Label
var player: FPSPlayer
var world_builder: WorldBuilder
var timer_frozen := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UIFactory.game_theme()
	_build_hud()
	_build_interaction_panel()
	_build_pause()
	AppState.collection_changed.connect(_on_collection_changed)
	AppState.toast_requested.connect(show_toast)
	AppState.story_opened.connect(_open_interaction)
	AppState.discovery_opened.connect(_open_interaction.bind(true))
	AppState.story_changed.connect(_update_objective)
	AppState.world_reset.connect(_close_interaction)
	_on_collection_changed(AppState.collected_ids.size(), AppState.required_collectibles())

func _build_hud() -> void:
	var top_margin := UIFactory.make_margin(24, 20, 24, 0)
	top_margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	add_child(top_margin)
	var top := HBoxContainer.new()
	top_margin.add_child(top)
	var objective_panel := PanelContainer.new()
	objective_panel.custom_minimum_size = Vector2(390, 0)
	top.add_child(objective_panel)
	var objective_box := VBoxContainer.new()
	objective_panel.add_child(objective_box)
	world_name_label = UIFactory.label(str(AppState.current_world.get("world_name", "Неизвестный мир")), 19, Color.WHITE)
	objective_box.add_child(world_name_label)
	objective_label = UIFactory.label(AppState.objective_text(), 14, UIFactory.MUTED)
	objective_label.custom_minimum_size.x = 410
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_box.add_child(objective_label)
	if AppState.has_story():
		guide = UIFactory.label("", 14, UIFactory.CYAN)
		objective_box.add_child(guide)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(fill)
	var stats_panel := PanelContainer.new()
	stats_panel.custom_minimum_size = Vector2(236, 0)
	top.add_child(stats_panel)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 18)
	stats_panel.add_child(stats)
	count_label = UIFactory.label("", 19, UIFactory.CYAN)
	stats.add_child(count_label)
	timer_label = UIFactory.label("◷  00:00", 17, UIFactory.MUTED)
	stats.add_child(timer_label)
	var mode_margin := UIFactory.make_margin(24, 0, 24, 18)
	mode_margin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	add_child(mode_margin)
	var bottom := HBoxContainer.new()
	mode_margin.add_child(bottom)
	mode_label = UIFactory.label("", 12, UIFactory.MUTED)
	mode_label.text = {"ai":"AI WORLD • ПРОВЕРЕННЫЙ JSON", "offline":"OFFLINE WORLD • АЛГОРИТМИЧЕСКИЙ", "demo":"DEMO WORLD • ПРЕСЕТ"}.get(AppState.generation_mode, AppState.generation_mode)
	bottom.add_child(mode_label)
	var bottom_fill := Control.new()
	bottom_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(bottom_fill)
	bottom.add_child(UIFactory.label("WASD ДВИЖЕНИЕ  •  SHIFT БЕГ  •  SPACE ПРЫЖОК  •  E ДЕЙСТВИЕ  •  ESC ПАУЗА", 12, UIFactory.MUTED))
	var center := CenterContainer.new()
	UIFactory.full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var crosshair := UIFactory.label("+", 25, Color(1, 1, 1, 0.8))
	center.add_child(crosshair)
	var hint_center := CenterContainer.new()
	hint_center.anchor_left = 0.25
	hint_center.anchor_right = 0.75
	hint_center.anchor_top = 0.62
	hint_center.anchor_bottom = 0.75
	add_child(hint_center)
	hint_label = UIFactory.label("", 15, Color.WHITE)
	hint_label.add_theme_stylebox_override("normal", UIFactory.style(Color(0.02, 0.04, 0.08, 0.74), 8))
	hint_label.hide()
	hint_center.add_child(hint_label)
	var toast_center := CenterContainer.new()
	toast_center.anchor_left = 0.2
	toast_center.anchor_right = 0.8
	toast_center.anchor_top = 0.15
	toast_center.anchor_bottom = 0.28
	add_child(toast_center)
	toast_label = UIFactory.label("", 18, Color.WHITE)
	toast_label.visible = false
	toast_label.add_theme_stylebox_override("normal", UIFactory.style(Color(0.04, 0.10, 0.16, 0.96), 10, UIFactory.CYAN, 1))
	toast_center.add_child(toast_label)

func _build_pause() -> void:
	pause_overlay = Control.new()
	UIFactory.full_rect(pause_overlay)
	pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_overlay.visible = false
	add_child(pause_overlay)
	Figma.gameplay_scrim(pause_overlay, not AppState.current_world.is_empty())
	var box := Figma.dialog(pause_overlay, 445, 295)
	var title := Figma.label("Пауза", 46, Figma.TEXT, 600)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 14
	box.add_child(spacer)
	var resume := Figma.button("Продолжить", 51, 26, Figma.VIOLET, false)
	resume.name = "ResumeButton"
	resume.custom_minimum_size.x = 281
	resume.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	resume.pressed.connect(func(): resume_requested.emit())
	box.add_child(resume)
	var menu := Figma.button("Вернуться в начало", 51, 26)
	menu.name = "PauseMenuButton"
	menu.custom_minimum_size.x = 281
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.pressed.connect(func(): menu_requested.emit())
	box.add_child(menu)

func _update_objective() -> void:
	objective_label.text = AppState.objective_text()

func _build_interaction_panel() -> void:
	var dock := VBoxContainer.new()
	UIFactory.full_rect(dock)
	dock.offset_left = 24
	dock.offset_right = -24
	dock.offset_bottom = -52
	dock.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	add_child(dock)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dock.add_child(spacer)
	interaction_panel = PanelContainer.new()
	interaction_panel.name = "InteractionPanel"
	interaction_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	interaction_panel.add_theme_stylebox_override("panel", UIFactory.style(Color(0.02, 0.04, 0.08, 0.96), 16, Color("40536b"), 1))
	dock.add_child(interaction_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	interaction_panel.add_child(box)
	_interaction_title = UIFactory.label("", 18, UIFactory.CYAN)
	_interaction_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_interaction_title)
	_interaction_text = UIFactory.label("", 21)
	_interaction_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interaction_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_interaction_text)
	_interaction_choices = VBoxContainer.new()
	box.add_child(_interaction_choices)
	_interaction_key = UIFactory.label("", 15, UIFactory.MUTED.lightened(0.20))
	_interaction_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_interaction_key)
	interaction_panel.hide()
	resized.connect(_resize_interaction_panel)
	_resize_interaction_panel()

func _resize_interaction_panel() -> void:
	interaction_panel.custom_minimum_size.x = minf(700.0, maxf(0.0, size.x - 48.0))

func _open_interaction(stage: Dictionary, discovery := false) -> void:
	if not _interaction_action.is_empty() or is_paused() or timer_frozen:
		return
	_interaction_step = -1 if discovery else AppState.story_step
	_interaction_action = "read" if discovery else stage.action
	_interaction_title.text = str(stage.target)
	_interaction_text.text = " ".join(str(stage.text).split("\n", false))
	var story: Dictionary = AppState.current_world.get("story", {})
	var endings: Array = story.endings if not discovery and _interaction_step == story.stages.size() - 1 else []
	for index in endings.size():
		var choice := UIFactory.label("%d   %s" % [index + 1, endings[index].choice], 17)
		choice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var style := UIFactory.style(Color("17283a"), 8)
		style.set_content_margin_all(8.0)
		choice.add_theme_stylebox_override("normal", style)
		_interaction_choices.add_child(choice)
	_interaction_choices.visible = not endings.is_empty()
	var action: String = "Закрыть" if discovery else ("Активировать" if stage.action == "use" else "Продолжить")
	_interaction_key.text = "E   %s" % action if endings.is_empty() else ""
	_interaction_key.visible = endings.is_empty()
	interaction_panel.show()
	_update_hint_visibility()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not interaction_panel or not interaction_panel.visible:
		return
	var choice_count := _interaction_choices.get_child_count()
	if event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		if choice_count == 0:
			_resolve_interaction(-1)
	elif choice_count > 0 and event is InputEventKey and event.pressed and not event.echo:
		var choice := int(event.physical_keycode if event.physical_keycode != 0 else event.keycode) - KEY_1
		if choice >= 0 and choice < choice_count:
			get_viewport().set_input_as_handled()
			_resolve_interaction(choice)

func _resolve_interaction(choice: int) -> void:
	var advance := _interaction_step >= 0 and _interaction_step == AppState.story_step and not AppState.story_completed()
	if advance and _interaction_action == "use" and is_instance_valid(player) and is_instance_valid(world_builder):
		var target := world_builder.story_position(_interaction_step)
		if player.global_position.distance_to(target) > player.ray.target_position.length() + 0.85:
			_close_interaction()
			show_toast("Подойди ближе, чтобы активировать")
			return
	_close_interaction()
	if advance:
		AppState.advance_story(choice)

func _close_interaction() -> void:
	_interaction_action = ""
	_interaction_step = -1
	interaction_panel.hide()
	for choice in _interaction_choices.get_children():
		_interaction_choices.remove_child(choice)
		choice.queue_free()
	_update_hint_visibility()

func set_pause(value: bool) -> void:
	pause_overlay.visible = value
	interaction_panel.visible = not value and not _interaction_action.is_empty()
	_update_hint_visibility()

func is_paused() -> bool:
	return pause_overlay.visible

func freeze_for_victory(seconds: float) -> void:
	timer_frozen = true
	timer_label.text = "◷  %s" % UIFactory.format_time(seconds)
	_close_interaction()
	set_interaction_hint("")

func set_interaction_hint(text: String) -> void:
	hint_label.text = text
	_update_hint_visibility()

func _update_hint_visibility() -> void:
	hint_label.visible = not hint_label.text.is_empty() and not interaction_panel.visible and not is_paused()

func show_toast(text: String) -> void:
	if toast_label == null:
		return
	toast_label.text = "  %s  " % text
	toast_label.modulate = Color.WHITE
	toast_label.visible = true
	var tween := create_tween()
	tween.tween_interval(2.2)
	tween.tween_property(toast_label, "modulate:a", 0.0, 0.35)
	tween.tween_callback(func(): toast_label.visible = false)

func _on_collection_changed(current: int, total: int) -> void:
	if count_label:
		count_label.visible = total > 0
		count_label.text = "◆  %d / %d" % [current, total]
		count_label.add_theme_color_override("font_color", UIFactory.SUCCESS if current >= total else UIFactory.CYAN)

func _process(_delta: float) -> void:
	if guide and is_instance_valid(player) and is_instance_valid(world_builder) and not AppState.story_completed():
		var target := world_builder.story_position(AppState.story_step)
		var offset := target - player.global_position
		var local := player.global_basis.inverse() * offset
		var direction := "впереди"
		if local.z > absf(local.x):
			direction = "сзади"
		elif absf(local.x) > absf(local.z):
			direction = "справа" if local.x > 0 else "слева"
		guide.text = "%s · %.0f м" % [direction, Vector2(offset.x, offset.z).length()]
	if timer_label and not timer_frozen and not pause_overlay.visible:
		timer_label.text = "◷  %s" % UIFactory.format_time(AppState.elapsed_seconds())
