extends Node3D

var _step := 0
var _spin: Tween

func configure(radius: float, step: int) -> void:
	_step = step
	var glow := Color("ffe6a0")
	VisualFactory.add_sphere(self, 0.5, Vector3.ZERO, glow, Vector3.ONE * radius * 1.12, 3.5)
	var beam := VisualFactory.add_cylinder(self, 0.10, 2.4, 24.0, Vector3(12.4, -0.9, 0), glow)
	beam.rotation.z = PI * 0.5 - 0.075
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mist := VisualFactory.material(Color(1.0, 0.81, 0.41, 0.12), 0.0, 1.0, 0.0, true)
	mist.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam.material_override = mist
	var lamp := SpotLight3D.new()
	lamp.rotation = Vector3(-0.2, -PI * 0.5, 0.0)
	lamp.light_color = glow
	lamp.light_energy = 12.0
	lamp.spot_range = 30.0
	lamp.spot_angle = 20.0
	add_child(lamp)

func _ready() -> void:
	_spin = create_tween().set_loops()
	_spin.tween_property(self, "rotation:y", TAU, 9.0).from(0.0)
	AppState.story_changed.connect(_refresh_state)
	AppState.world_reset.connect(_refresh_state)
	_refresh_state()

func _refresh_state() -> void:
	visible = AppState.story_step >= _step
	if visible:
		_spin.play()
	else:
		_spin.pause()
