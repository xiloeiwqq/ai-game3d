extends RefCounted

const MODELS := preload("res://scripts/generation/builtin_models.gd")


static func prop(root: Node3D, action: String, name: String, display := "") -> MeshInstance3D:
	var title := name.to_lower()
	if "радио" in title or "приёмник" in title or "приемник" in title or "антен" in title:
		return _radio(root)
	if action == "read":
		if display == "inscription":
			VisualFactory.add_box(root, Vector3(1.05, 0.26, 0.62), Vector3(0, 0.13, 0), Color("705840"))
			VisualFactory.add_box(root, Vector3(0.94, 1.25, 0.23), Vector3(0, 0.88, 0), Color("aa8660"))
			var engraving := Label3D.new()
			engraving.text = "◆  ◇  ◆\n—  ◇  —\n" + name
			engraving.font_size = 34
			engraving.pixel_size = 0.003
			engraving.modulate = Color("513b2b")
			engraving.position = Vector3(0, 0.99, 0.118)
			root.add_child(engraving)
			return null
		if display == "workbench":
			VisualFactory.add_box(root, Vector3(1.18, 0.10, 0.72), Vector3(0, 0.94, 0), Color("996745"))
			for direction in [-1, 1]:
				VisualFactory.add_box(root, Vector3(0.12, 0.89, 0.58), Vector3(float(direction) * 0.47, 0.445, 0), Color("573a29"))
			VisualFactory.add_box(root, Vector3(0.26, 0.032, 0.39), Vector3(-0.32, 1.008, -0.01), Color("adc9de"), Vector3(0, -0.13, 0))
			MODELS.place_prop(root, "desk_lamp", Vector3(0.15, 0.30, 0.24), Vector3(0.42, 1.14, -0.12))
		else:
			MODELS.place_prop(root, "table", Vector3(0.78, 0.99, 0.72), Vector3.UP * 0.495)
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

