extends StaticBody3D

var _unlock_step: int
var _barrier: CollisionShape3D
var _gate: MeshInstance3D

func configure(unlock_step: int, opening: Vector3, wide_along_x: bool, trim: Color) -> void:
	_unlock_step = unlock_step
	var panel := Vector3(opening.x, opening.y, opening.z)
	if wide_along_x:
		panel.z = 0.18
	else:
		panel.x = 0.18
	var center := Vector3.UP * (panel.y * 0.5)
	_gate = VisualFactory.add_box(self, panel, center, trim.darkened(0.44), Vector3.ZERO, 0.64)
	_barrier = VisualFactory.add_collision_box(self, panel, center)
	var tangent := Vector3.RIGHT if wide_along_x else Vector3.BACK
	var width := panel.dot(tangent)
	for side in range(-2, 3):
		var brace := Vector3(0.07, panel.y, 0.2) if wide_along_x else Vector3(0.2, panel.y, 0.07)
		VisualFactory.add_box(_gate, brace, tangent * (float(side) * width / 5.0), trim, Vector3.ZERO, 0.55)
	for row in [-1, 1]:
		var crossbar := Vector3(panel.x, 0.07, 0.22) if wide_along_x else Vector3(0.22, 0.07, panel.z)
		VisualFactory.add_box(_gate, crossbar, Vector3.UP * float(row) * panel.y * 0.23, trim.darkened(0.14), Vector3.ZERO, 0.62)

func _ready() -> void:
	AppState.story_changed.connect(_refresh)
	AppState.world_reset.connect(_refresh)
	_refresh()

func _refresh() -> void:
	var opened := AppState.story_step >= _unlock_step
	_barrier.set_deferred("disabled", opened)
	_gate.visible = not opened
