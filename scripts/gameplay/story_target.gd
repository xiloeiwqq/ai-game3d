extends StaticBody3D

const StoryVisuals := preload("res://scripts/gameplay/story_visuals.gd")
const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const GeneratedModelVisuals := preload("res://scripts/generation/generated_model_visuals.gd")
const Characters := preload("res://scripts/generation/builtin_characters.gd")

var step: int
var target: Dictionary
var indicator: MeshInstance3D
var nameplate: Label3D
var model: Node3D
var motion: AnimationPlayer

func configure(index: int, data: Dictionary) -> void:
	step = index
	target = data
	collision_layer = 4
	collision_mask = 0
	model = Node3D.new()
	model.name = "Visual"
	add_child(model)
	var bounds := Vector3(0.85, 1.95, 0.75)
	if data.has("model"):
		bounds = GeneratedModel.vector(data.model.size).clamp(Vector3(0.30, 0.4, 0.30), Vector3(1.7, 4.0, 1.7))
		if data.model.has("avatar"):
			motion = Characters.place(model, data.model.avatar, bounds.y)
		else:
			GeneratedModelVisuals.build(model, data.model, Vector3.ZERO, bounds, 0.0)
	elif data.action == "talk":
		motion = Characters.place(model, Characters.role(str(data.target)))
	else:
		indicator = StoryVisuals.prop(model, data.action, str(data.target), str(data.get("display", "")))
	VisualFactory.add_collision_box(self, bounds, Vector3.UP * bounds.y * 0.5)
	nameplate = Label3D.new()
	nameplate.text = str(data.target).capitalize()
	nameplate.position.y = bounds.y + 0.35 if data.has("model") else (1.65 if step < 0 else 2.45)
	nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	nameplate.font_size = 42
	nameplate.pixel_size = 0.003
	nameplate.modulate = Color("d6edf2")
	nameplate.visibility_range_end = 6.0 if step < 0 else 55.0
	add_child(nameplate)

func _ready() -> void:
	if motion:
		motion.play(Characters.IDLE)
		var cycle := motion.current_animation_length
		motion.seek(fposmod(float(hash(target.target)) * 0.0031, cycle), true)
	if step < 0:
		return
	AppState.story_changed.connect(_update_indicator)
	_update_indicator()

func _update_indicator() -> void:
	nameplate.visible = step == AppState.story_step
	if indicator and target.action == "use":
		var color := Color("72e89f") if step < AppState.story_step else Color("eab45c")
		indicator.material_override = VisualFactory.material(color, 0.2, 0.55, 1.4)

func get_prompt() -> String:
	if step < 0:
		return "E • Осмотреть · %s" % target.target
	if step != AppState.story_step or AppState.story_completed():
		return ""
	var verb: String = {"talk": "Поговорить", "read": "Прочитать", "use": "Взаимодействовать"}[target.action]
	return "E • %s · %s" % [verb, target.target]

func interact(player: Node3D) -> void:
	if step < 0:
		AppState.discovery_opened.emit(target)
		return
	if step == AppState.story_step and not AppState.story_completed():
		if target.action == "talk":
			var to_player := to_local(player.global_position)
			if Vector2(to_player.x, to_player.z).length_squared() > 0.001:
				model.rotation.y = atan2(to_player.x, to_player.z)
			if motion:
				motion.play(Characters.GREETING, 0.16)
				motion.queue(Characters.IDLE)
		AppState.story_opened.emit(target)

