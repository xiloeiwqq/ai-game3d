class_name VictoryScreen
extends Control

signal replay_requested
signal menu_requested

const Figma := preload("res://scripts/ui/figma_ui.gd")

var time_label: Label
var world_label: Label

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UIFactory.game_theme()
	Figma.gameplay_scrim(self, not AppState.current_world.is_empty())
	var box := Figma.dialog(self, 493, 374)
	var title := Figma.label("Победа!", 46, Figma.TEXT, 600)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var time_row := HBoxContainer.new()
	time_row.alignment = BoxContainer.ALIGNMENT_CENTER
	time_row.add_theme_constant_override("separation", 5)
	time_row.add_child(Figma.label("Игра пройдена за", 25, Figma.TEXT, 300))
	time_label = Figma.label("00:00", 25, Figma.LIME, 300)
	time_row.add_child(time_label)
	box.add_child(time_row)
	world_label = Figma.label("", 21, Figma.MUTED, 200)
	world_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	world_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(world_label)
	if not AppState.story_ending.is_empty():
		var ending := Figma.label(AppState.story_ending, 17)
		ending.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ending.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(ending)
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 10
	box.add_child(spacer)

	var menu := Figma.button("Вернуться в начало", 51, 26, Figma.VIOLET, false, 8)
	menu.name = "VictoryMenuButton"
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.custom_minimum_size.x = 308
	menu.pressed.connect(func(): menu_requested.emit())
	box.add_child(menu)
	var replay := Figma.button("Пройти игру ещё раз", 51, 26)
	replay.name = "ReplayButton"
	replay.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	replay.custom_minimum_size.x = 308
	replay.pressed.connect(func(): replay_requested.emit())
	box.add_child(replay)
	var bottom := Control.new()
	bottom.custom_minimum_size.y = 18
	box.add_child(bottom)

func set_result(world_name: String, seconds: float) -> void:
	world_label.text = "Мир: «%s»" % world_name
	time_label.text = UIFactory.format_time(seconds)
