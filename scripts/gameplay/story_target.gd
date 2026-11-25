extends StaticBody3D

var step: int
var target: Dictionary
var indicator: MeshInstance3D
var nameplate: Label3D

func configure(index: int, data: Dictionary) -> void:
	step = index
	target = data
	collision_layer = 4
	collision_mask = 0
	var color := Color("5aafbd")
	match str(data.action):
		"talk":
			VisualFactory.add_capsule(self, 0.27, 0.88, Vector3(0, 1.08, 0), color)
			VisualFactory.add_sphere(self, 0.19, Vector3(0, 1.73, 0), Color("deb294"))
			for x in [-0.14, 0.14]:
				VisualFactory.add_capsule(self, 0.115, 0.73, Vector3(x, 0.38, 0), color.darkened(0.5))
			for x in [-0.35, 0.35]:
				VisualFactory.add_capsule(self, 0.10, 0.58, Vector3(x, 1.05, 0), color.darkened(0.15))
		"read", "use":
			VisualFactory.add_box(self, Vector3(0.64, 0.96, 0.44), Vector3(0, 0.48, 0), Color("344450"))
			VisualFactory.add_box(self, Vector3(0.72, 0.32, 0.51), Vector3(0, 1.06, 0), color.darkened(0.4))
			indicator = VisualFactory.add_box(self, Vector3(0.37, 0.07, 0.05), Vector3(0, 1.11, 0.27), color, Vector3.ZERO, 0.2, 1.6)
	VisualFactory.add_collision_box(self, Vector3(0.85, 1.95, 0.75), Vector3(0, 0.975, 0))
	nameplate = Label3D.new()
	nameplate.text = str(data.target).capitalize()
	nameplate.position.y = 2.45
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	nameplate.font_size = 42
	nameplate.pixel_size = 0.003
	nameplate.modulate = Color("d6edf2")
	nameplate.visibility_range_end = 55.0
	add_child(nameplate)

func _ready() -> void:
	AppState.story_changed.connect(_update_indicator)
	_update_indicator()

func _update_indicator() -> void:
	nameplate.visible = step == AppState.story_step
	if indicator and target.action == "use":
		var color := Color("72e89f") if step < AppState.story_step else Color("eab45c")
		indicator.material_override = VisualFactory.material(color, 0.2, 0.55, 1.4)

func get_prompt() -> String:
	if step != AppState.story_step or AppState.story_completed():
		return ""
	var verb: String = {"talk": "Поговорить", "read": "Прочитать", "use": "Взаимодействовать"}[target.action]
	return "E • %s · %s" % [verb, target.target]

func interact(_player: Node3D) -> void:
	if step == AppState.story_step and not AppState.story_completed():
		nameplate.hide()
		AppState.story_opened.emit(target)

