extends RefCounted

const BARK := preload("res://assets/builtin/models/Bark_NormalTree.png")
const BARK_NORMAL := preload("res://assets/builtin/models/Bark_NormalTree_Normal.png")

static func stump(root: Node3D, position: Vector3, height: float, color: Color) -> void:
	var bark := VisualFactory.material(Color("dfc8ad").lerp(color, 0.22))
	bark.albedo_texture = BARK
	bark.normal_enabled = true
	bark.normal_texture = BARK_NORMAL
	var trunk := VisualFactory.add_cylinder(root, 0.34, 0.43, height, position, color)
	trunk.name = "Stump"
	trunk.material_override = bark
	var cut := position + Vector3.UP * height * 0.5
	var end_grain := Color("bd905b").lerp(color, 0.22)
	VisualFactory.add_cylinder(root, 0.318, 0.318, 0.018, cut, end_grain)
	for ring in range(1, 5):
		var radius := 0.053 * ring + 0.027
		var center := cut + Vector3(0.018, 0.014, 0.027)
		var growth_ring := VisualFactory.add_torus(root, radius - 0.005, radius, center, end_grain.darkened(0.18))
		growth_ring.material_override = VisualFactory.material(end_grain.darkened(0.18), 0.0, 0.94)
	for side in 3:
		var angle := TAU * side / 3.0
		var offset := Vector3(cos(angle) * 0.36, 0.065 - height * 0.5, sin(angle) * 0.36)
		var flare := VisualFactory.add_sphere(root, 0.5, position + offset, color, Vector3(0.42, 0.15, 0.24))
		flare.rotation.y = -angle
		flare.material_override = bark

static func rabbit(root: Node3D, ground: Vector3, color: Color) -> void:
	var animal := Node3D.new()
	animal.name = "Rabbit"
	animal.position = ground
	root.add_child(animal, true)
	color.v = minf(color.v, 0.77)
	var pale_fur := color.lerp(Color("c3ad92"), 0.32)
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.19, 0.07), color, Vector3(0.31, 0.30, 0.45))
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.29, -0.15), pale_fur, Vector3(0.23, 0.22, 0.25))
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.20, 0.286), pale_fur, Vector3(0.14, 0.14, 0.14))
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.255, -0.263), Color("75524d"), Vector3(0.049, 0.035, 0.04))
	for side in [-1, 1]:
		var x: float = 0.061 * side
		VisualFactory.add_sphere(animal, 0.5, Vector3(x, 0.46, -0.13), color, Vector3(0.085, 0.27, 0.065)).rotation.z = -side * 0.16
		VisualFactory.add_sphere(animal, 0.5, Vector3(x, 0.474, -0.155), pale_fur.lerp(Color("bd8274"), 0.38), Vector3(0.047, 0.208, 0.022)).rotation.z = -side * 0.16
		VisualFactory.add_sphere(animal, 0.5, Vector3(x * 1.49, 0.32, -0.235), Color("362725"), Vector3(0.035, 0.043, 0.038))
		VisualFactory.add_sphere(animal, 0.5, Vector3(x * 1.6, 0.075, 0.12), color, Vector3(0.11, 0.10, 0.22))
		VisualFactory.add_sphere(animal, 0.5, Vector3(x * 0.9, 0.062, -0.075), pale_fur, Vector3(0.069, 0.10, 0.14))
	var move := animal.create_tween().set_loops()
	move.tween_interval(0.4 + float(posmod(hash(ground), 10)) * 0.13)
	for direction in [1.0, -1.0]:
		move.tween_property(animal, "rotation:y", 0.0 if direction > 0 else PI, 0.16)
		for hop in 3:
			var z: float = -(hop + 1) * 0.26 if direction > 0 else -(2 - hop) * 0.26
			move.tween_property(animal, "position:z", ground.z + z, 0.28)
			move.parallel().tween_property(animal, "position:y", ground.y + 0.16, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			move.tween_property(animal, "position:y", ground.y, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)

static func crab(root: Node3D, ground: Vector3, color: Color) -> void:
	var animal := Node3D.new()
	animal.name = "Crab"
	animal.position = ground
	root.add_child(animal, true)
	var shell := color.lerp(Color("b25036"), 0.38)
	var limb := shell.darkened(0.23)
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.21, 0), shell, Vector3(0.70, 0.32, 0.49))
	VisualFactory.add_sphere(animal, 0.5, Vector3(0, 0.15, -0.024), shell.lightened(0.23), Vector3(0.61, 0.18, 0.43))
	var legs: Array[Node3D] = []
	for side in [-1, 1]:
		for index in 4:
			var z := -0.115 + index * 0.085
			var hip := Node3D.new()
			hip.position = Vector3(side * 0.24, 0.19, z)
			animal.add_child(hip)
			var knee := Vector3(side * 0.19, 0.045, (index - 1.5) * 0.056)
			_joint(hip, Vector3.ZERO, knee, limb, 0.042)
			_joint(hip, knee, knee + Vector3(side * 0.11, -0.22, 0.065), limb, 0.031)
			legs.append(hip)
		var eye := Vector3(side * 0.12, 0.365, -0.16)
		_joint(animal, eye + Vector3(0, -0.09, 0.035), eye, limb, 0.028)
		VisualFactory.add_sphere(animal, 0.035, eye, Color("211a16"))
		var claw := Vector3(side * 0.37, 0.255, -0.34)
		_joint(animal, Vector3(side * 0.205, 0.18, -0.14), claw, limb, 0.06)
		VisualFactory.add_sphere(animal, 0.5, claw, shell, Vector3(0.20, 0.15, 0.24))
		for jaw in [-1, 1]:
			var pinch := claw + Vector3(jaw * 0.048, 0.024, -0.086)
			VisualFactory.add_sphere(animal, 0.5, pinch + Vector3(0, 0, -0.045), shell.lightened(0.11), Vector3(0.071, 0.084, 0.17)).rotation.y = -jaw * 0.31
	var walk := animal.create_tween().set_loops()
	walk.tween_interval(float(posmod(hash(ground), 10)) * 0.16)
	walk.tween_method(func(phase: float):
		animal.position.x = ground.x + sin(phase) * 0.45
		for index in legs.size():
			legs[index].rotation.y = sin(phase * 10.0 + index * PI) * 0.25
			legs[index].rotation.z = sin(phase * 10.0 + index * PI) * 0.074
	, 0.0, TAU, 4.0)

static func _joint(root: Node3D, start: Vector3, end: Vector3, color: Color, radius: float) -> void:
	var segment := VisualFactory.add_cylinder(root, radius * 0.62, radius, start.distance_to(end), (start + end) * 0.5, color)
	segment.basis = Basis(Quaternion(Vector3.UP, (end - start).normalized()))

