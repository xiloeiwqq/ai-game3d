extends RefCounted

static func build(root: Node3D, kind: String, size: Vector3, position: Vector3, color: Color) -> void:
	var center := position - Vector3(0, size.y * 0.5, 0)
	var roof_height := clampf(size.y * 0.16, 0.2, 2.4)
	var facade := color.lerp(Color("a8b8bb"), 0.23)
	var roof := color.lerp(Color("30444c"), 0.42)
	var glass := Color("6bacc2")
	var front := size.z * 0.5 + 0.04
	var cap := center + Vector3(0, size.y + roof_height * 0.5, 0)
	match kind:
		"observatory":
			VisualFactory.add_sphere(root, 0.5, cap, roof.lightened(0.19), Vector3(size.x * 0.82, roof_height * 3.0, size.z * 0.82))
			VisualFactory.add_box(root, Vector3(size.x * 0.12, roof_height * 1.6, size.z * 0.65), cap + Vector3.UP * roof_height * 0.5, facade, Vector3(-0.5, 0.0, 0.0), 0.4)
		"greenhouse":
			for index in 3:
				var roof_position := cap + Vector3((index - 1) * size.x / 3.0, 0, 0)
				VisualFactory.add_sphere(root, 0.5, roof_position, glass.darkened(0.42), Vector3(size.x / 3.0, roof_height * 2.5, size.z * 0.97))
		"station", "market":
			VisualFactory.add_box(root, Vector3(size.x + 0.35, roof_height * 0.55, size.z + 0.45), cap, roof)
			var canopy := minf(1.0, size.z * 0.2)
			VisualFactory.add_box(root, Vector3(size.x * 0.9, 0.18, canopy), center + Vector3(0, size.y * 0.58, front + canopy * 0.47), roof)
		_:
			VisualFactory.add_box(root, Vector3(size.x + 0.18, roof_height * 0.48, size.z + 0.18), cap, roof)
	var stories := clampi(int(size.y / 2.5), 1, 5)
	var bays := clampi(int(size.x / 2.4), 2, 8)
	var sill := size.y / float(stories)
	var span := size.x / float(bays)
	for row in stories:
		for column in bays:
			var x := (column + 0.5) * span - size.x * 0.5
			var y := (row + 0.53) * sill
			var pane := center + Vector3(x, y, front)
			VisualFactory.add_box(root, Vector3(span * 0.65, sill * 0.54, 0.085), pane, facade)
			var tint := Color("d49e52") if kind in ["building", "station", "market"] else glass
			VisualFactory.add_box(root, Vector3(span * 0.52, sill * 0.42, 0.09), pane + Vector3(0, 0, 0.05), tint, Vector3.ZERO, 0.25, 0.6)
	# Attached side pilasters keep the outline legible from oblique angles.
	for side in [-1, 1]:
		var corner := center + Vector3(side * size.x * 0.48, size.y * 0.5, front)
		VisualFactory.add_box(root, Vector3(minf(0.24, size.x * 0.08), size.y, 0.12), corner, facade)

