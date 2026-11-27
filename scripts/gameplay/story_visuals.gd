extends RefCounted

static func person(root: Node3D, name: String) -> void:
	var seed_value := hash(name.to_lower())
	var coats := [Color("355d68"), Color("68453f"), Color("555d3b"), Color("444d6b"), Color("5c4f69"), Color("726043")]
	var scarves := [Color("c1a367"), Color("b4724e"), Color("9c535a"), Color("7eb2b1"), Color("a19bba")]
	var skins := [Color("deb69a"), Color("b88264"), Color("9e6f55"), Color("c39378")]
	var coat: Color = coats[seed_value % coats.size()]
	var scarf: Color = scarves[(seed_value >> 3) % scarves.size()]
	var skin: Color = skins[(seed_value >> 6) % skins.size()]
	var hair := Color("392b29").lerp(coat, 0.19)
	var trousers := coat.darkened(0.45)
	var boots := Color("2a2422")
	VisualFactory.add_capsule(root, 0.255, 0.75, Vector3(0, 1.13, 0), coat)
	VisualFactory.add_cylinder(root, 0.236, 0.265, 0.27, Vector3(0, 0.87, 0), coat.darkened(0.13))
	VisualFactory.add_cylinder(root, 0.15, 0.17, 0.12, Vector3(0, 1.49, 0), scarf)
	VisualFactory.add_box(root, Vector3(0.09, 0.29, 0.032), Vector3(0.10, 1.36, 0.21), scarf, Vector3(0, 0, -0.16))
	VisualFactory.add_box(root, Vector3(0.018, 0.46, 0.027), Vector3(0, 1.08, 0.244), coat.darkened(0.32))
	for direction in [-1, 1]:
		var side := float(direction)
		var leg_x := side * 0.125
		VisualFactory.add_capsule(root, 0.104, 0.65, Vector3(leg_x, 0.44, 0), trousers)
		VisualFactory.add_box(root, Vector3(0.18, 0.145, 0.31), Vector3(leg_x, 0.083, 0.055), boots)
		var shoulder := VisualFactory.add_sphere(root, 0.13, Vector3(side * 0.271, 1.31, 0), coat.lightened(0.07))
		shoulder.scale.y = 1.12
		VisualFactory.add_capsule(root, 0.091, 0.51, Vector3(side * 0.322, 1.10, 0.015), coat.darkened(0.07))
		VisualFactory.add_cylinder(root, 0.086, 0.086, 0.07, Vector3(side * 0.322, 0.89, 0.015), coat.darkened(0.24))
		VisualFactory.add_sphere(root, 0.069, Vector3(side * 0.322, 0.832, 0.023), skin)
		VisualFactory.add_sphere(root, 0.039, Vector3(side * 0.151, 1.695, 0.014), skin.darkened(0.06))
		VisualFactory.add_box(root, Vector3(0.057, 0.026, 0.018), Vector3(side * 0.062, 1.736, 0.151), Color("d9cbbc"))
		VisualFactory.add_box(root, Vector3(0.021, 0.025, 0.011), Vector3(side * 0.061, 1.735, 0.163), Color("24252a"))
		VisualFactory.add_box(root, Vector3(0.071, 0.018, 0.016), Vector3(side * 0.06, 1.777, 0.149), hair)
	for index in 3:
		VisualFactory.add_sphere(root, 0.019, Vector3(0.028, 0.99 + index * 0.091, 0.257), Color("b8a07b"))
	VisualFactory.add_sphere(root, 0.164, Vector3(0, 1.703, 0), skin, Vector3(0.92, 1.14, 0.94))
	VisualFactory.add_sphere(root, 0.035, Vector3(0, 1.696, 0.149), skin)
	VisualFactory.add_sphere(root, 0.174, Vector3(0, 1.797, -0.027), hair, Vector3(0.96, 0.60, 0.96))
	VisualFactory.add_sphere(root, 0.176, Vector3(0, 1.698, -0.078), hair, Vector3(0.91, 1.07, 0.51))
	VisualFactory.add_box(root, Vector3(0.075, 0.016, 0.009), Vector3(0, 1.641, 0.151), skin.darkened(0.28))

static func prop(root: Node3D, action: String, name: String, display := "") -> MeshInstance3D:
	var title := name.to_lower()
	if "радио" in title or "приёмник" in title or "приемник" in title or "антен" in title:
		return _radio(root)
	if action == "read":
		if display == "workbench":
			VisualFactory.add_box(root, Vector3(1.18, 0.10, 0.72), Vector3(0, 0.94, 0), Color("996745"))
			for direction in [-1, 1]:
				VisualFactory.add_box(root, Vector3(0.12, 0.89, 0.58), Vector3(float(direction) * 0.47, 0.445, 0), Color("573a29"))
			VisualFactory.add_box(root, Vector3(0.26, 0.032, 0.39), Vector3(-0.32, 1.008, -0.01), Color("adc9de"), Vector3(0, -0.13, 0))
			VisualFactory.add_box(root, Vector3(0.13, 0.085, 0.26), Vector3(0.42, 1.035, -0.12), Color("65747a"), Vector3(0, 0.2, 0), 0.55)
		else:
			VisualFactory.add_box(root, Vector3(0.58, 0.92, 0.50), Vector3(0, 0.46, 0), Color("594134"))
			VisualFactory.add_box(root, Vector3(0.68, 0.07, 0.61), Vector3(0, 0.945, 0), Color("996d48"))
		var angle := Vector3(0.0, 0.13, -0.08)
		VisualFactory.add_box(root, Vector3(0.49, 0.055, 0.35), Vector3(0, 1.017, 0), Color("692e2b"), angle)
		VisualFactory.add_box(root, Vector3(0.45, 0.062, 0.31), Vector3(0, 1.04, 0), Color("e0c69b"), angle)
		VisualFactory.add_box(root, Vector3(0.017, 0.006, 0.30), Vector3(0, 1.075, 0), Color("94734a"), angle)
		return null
	var enamel := Color("34464d")
	VisualFactory.add_box(root, Vector3(0.58, 0.90, 0.50), Vector3(0, 0.45, 0), enamel)
	VisualFactory.add_box(root, Vector3(0.74, 0.07, 0.66), Vector3(0, 0.048, 0), enamel.darkened(0.27))
	VisualFactory.add_box(root, Vector3(0.72, 0.43, 0.56), Vector3(0, 1.03, 0), enamel.lightened(0.12))
	VisualFactory.add_box(root, Vector3(0.59, 0.33, 0.051), Vector3(0, 1.03, 0.285), Color("1c2626"))
	for index in 4:
		var x := 0.055 + index * 0.05
		VisualFactory.add_box(root, Vector3(0.014, 0.13, 0.03), Vector3(x, 1.003, 0.326), Color("8d7753"))
	VisualFactory.add_box(root, Vector3(0.08, 0.10, 0.06), Vector3(0.14, 1.266, 0.045), Color("222629"))
	VisualFactory.add_box(root, Vector3(0.045, 0.22, 0.043), Vector3(0.14, 1.36, 0.072), Color("a8a39a"), Vector3(-0.35, 0, 0), 0.35)
	VisualFactory.add_sphere(root, 0.041, Vector3(0.14, 1.466, 0.108), Color("a45439"))
	return VisualFactory.add_box(root, Vector3(0.206, 0.11, 0.02), Vector3(-0.13, 1.065, 0.323), Color("eab45c"), Vector3.ZERO, 0.2, 1.3)

static func _radio(root: Node3D) -> MeshInstance3D:
	VisualFactory.add_box(root, Vector3(0.60, 0.86, 0.57), Vector3(0, 0.43, 0), Color("4a392d"))
	VisualFactory.add_box(root, Vector3(0.77, 0.08, 0.67), Vector3(0, 0.89, 0), Color("855f43"))
	VisualFactory.add_box(root, Vector3(0.69, 0.32, 0.37), Vector3(0, 1.09, 0), Color("58483a"))
	VisualFactory.add_box(root, Vector3(0.54, 0.25, 0.03), Vector3(0, 1.09, 0.194), Color("ad8964"))
	for index in 5:
		VisualFactory.add_box(root, Vector3(0.26, 0.014, 0.018), Vector3(-0.11, 1.026 + index * 0.027, 0.222), Color("392e23"))
	for index in 2:
		var knob := VisualFactory.add_cylinder(root, 0.029, 0.033, 0.034, Vector3(0.083 + index * 0.1, 1.025, 0.226), Color("2d2723"))
		knob.rotation.x = PI / 2.0
	VisualFactory.add_box(root, Vector3(0.019, 0.48, 0.019), Vector3(0.24, 1.46, -0.10), Color("c7bda5"), Vector3(0, 0, -0.29), 0.49)
	return VisualFactory.add_box(root, Vector3(0.18, 0.048, 0.014), Vector3(0.13, 1.165, 0.224), Color("db9e58"), Vector3.ZERO, 0.0, 1.3)

