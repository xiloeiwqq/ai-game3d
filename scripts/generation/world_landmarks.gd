extends RefCounted

static func build(root: Node3D, kind: String, size: Vector3, position: Vector3, color: Color) -> void:
	var landmark := Node3D.new()
	landmark.name = kind.capitalize()
	landmark.position = position - Vector3.UP * size.y * 0.5
	root.add_child(landmark)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([kind, position, color])
	var accent := color.lerp(Color("cbb598"), 0.48)
	var roof := color.lerp(Color("273b42"), 0.49)
	var frame := accent.darkened(0.32)
	var glass := Color("79aebb") if kind in ["greenhouse", "observatory"] else Color("e6b97b")
	var proportions: Vector2 = {"station": Vector2(0.54, 0.61), "market": Vector2(0.70, 0.47), "greenhouse": Vector2(0.8, 0.66), "observatory": Vector2(0.38, 0.42)}.get(kind, Vector2(0.48, 0.55))
	var roof_height := clampf(size.y * 0.13, 0.12, 1.3)
	_build_roof(landmark, kind, size, roof_height, roof, accent, glass)
	if size.y < 0.65:
		return
	var frames: Array[Transform3D] = []
	var dark_panes: Array[Transform3D] = []
	var lit_panes: Array[Transform3D] = []
	var bands: Array[Transform3D] = []
	for face in 4:
		var angle := face * PI / 2.0
		var rotation := Basis(Vector3.UP, angle)
		var width := size.x if face % 2 == 0 else size.z
		var edge := (size.z if face % 2 == 0 else size.x) * 0.5
		var rows := clampi(roundi(size.y / 2.7), 1, 6)
		var columns := clampi(roundi(width / 2.0), 1, 10)
		var row_height := size.y / rows
		var bay := width / columns
		for row in rows:
			for column in columns:
				var x := (column + 0.5) * bay - width * 0.5
				var y := (row + 0.55) * row_height
				var pane := Vector3(bay * proportions.x, row_height * proportions.y, 0.033)
				if face == 0 and row == 0 and column == columns / 2 and size.y >= 2.2:
					_add_entry(landmark, Vector3(x, 0, edge), minf(bay * 0.72, 2.2), minf(row_height * 0.84, 2.5), accent, roof, kind != "building")
					continue
				frames.append(_panel(rotation, Vector3(x, y, edge + 0.023), pane + Vector3(0.15, 0.14, 0.03)))
				var panes := lit_panes if rng.randf() < (0.63 if kind in ["station", "market"] else 0.37) else dark_panes
				# An inset dark mullion divides the pane and makes the frame read from street level.
				for half in [-1, 1]:
					panes.append(_panel(rotation, Vector3(x + half * pane.x * 0.25, y, edge + 0.063), Vector3(pane.x * 0.46, pane.y, pane.z)))
			bands.append(_panel(rotation, Vector3(0, row * row_height + 0.10, edge + 0.025), Vector3(width + 0.06, 0.15, 0.12)))
		bands.append(_panel(rotation, Vector3(0, size.y - 0.09, edge + 0.035), Vector3(width + 0.1, 0.15, 0.14)))
	_batch(landmark, "Frames", frames, VisualFactory.material(frame))
	_batch(landmark, "DarkWindows", dark_panes, VisualFactory.material(glass.darkened(0.68), 0.24, 0.23))
	_batch(landmark, "LitWindows", lit_panes, VisualFactory.material(glass, 0.07, 0.31, 0.42))
	_batch(landmark, "Sills", bands, VisualFactory.material(accent, 0.02, 0.66))

static func build_roof(root: Node3D, kind: String, size: Vector3, ground_center: Vector3, color: Color) -> void:
	var mount := Node3D.new()
	mount.position = ground_center
	root.add_child(mount)
	_build_roof(mount, kind, size, clampf(size.y * 0.13, 0.12, 1.3), color.lerp(Color("273b42"), 0.49), color.lerp(Color("cbb598"), 0.48), Color("79aebb"))

static func _build_roof(root: Node3D, kind: String, size: Vector3, rise: float, roof: Color, trim: Color, glass: Color) -> void:
	var base := Vector3(0, size.y, 0)
	var lip := minf(0.23, minf(size.x, size.z) * 0.12)
	VisualFactory.add_box(root, Vector3(size.x + lip * 2, 0.16, size.z + lip * 2), base + Vector3.UP * 0.07, roof)
	match kind:
		"tower":
			var diameter := minf(size.x, size.z) * 0.62
			VisualFactory.add_cylinder(root, diameter * 0.46, diameter * 0.5, rise * 1.9, base + Vector3.UP * rise, glass, 0.2, 1.3)
			VisualFactory.add_cylinder(root, 0.06, diameter * 0.56, rise, base + Vector3.UP * rise * 2.5, roof, 0.3)
		"observatory":
			var diameter := minf(size.x, size.z) * 0.78
			VisualFactory.add_cylinder(root, diameter * 0.5, diameter * 0.5, rise * 0.46, base + Vector3.UP * rise * 0.23, trim, 0.35)
			VisualFactory.add_sphere(root, 0.5, base + Vector3.UP * rise * 0.43, roof.lightened(0.20), Vector3(diameter, rise * 2.7, diameter))
			var telescope := VisualFactory.add_cylinder(root, rise * 0.22, rise * 0.32, diameter * 0.55, base + Vector3(0, rise * 1.42, -diameter * 0.10), trim, 0.65)
			telescope.rotation.x = -1.18
		"greenhouse":
			for index in 3:
				var x := (index - 1) * size.x / 3.0
				VisualFactory.add_sphere(root, 0.5, base + Vector3(x, 0.07, 0), glass.darkened(0.25), Vector3(size.x * 0.32, rise * 2.5, size.z * 0.99), 0.12)
		"station", "market":
			if size.y < 2.2:
				return
			var awning := clampf(size.z * 0.21, 0.45, 1.65)
			var line := size.z * 0.5
			var level := minf(size.y * 0.68, 3.4)
			VisualFactory.add_box(root, Vector3(size.x * 0.94, 0.18, awning + 0.11), Vector3(0, level, line + awning * 0.46), roof)
			for sign_x in [-1, 1]:
				var x := float(sign_x) * size.x * 0.42
				var beam_end := Vector3(x, level - 0.08, line + awning * 0.86)
				var foot := Vector3(x, level - minf(awning * 0.7, 0.72), line)
				var brace := VisualFactory.add_box(root, Vector3(0.11, 0.11, foot.distance_to(beam_end)), (foot + beam_end) * 0.5, trim)
				brace.look_at(root.to_global(beam_end))
			VisualFactory.add_box(root, Vector3(size.x * 0.94, 0.095, 0.085), Vector3(0, level - 0.015, line + awning), trim, Vector3.ZERO, 0.18, 0.32)

static func _add_entry(root: Node3D, position: Vector3, width: float, height: float, trim: Color, door: Color, lantern: bool) -> void:
	VisualFactory.add_box(root, Vector3(width + 0.16, height + 0.14, 0.14), position + Vector3(0, height * 0.5 + 0.03, 0.05), trim)
	VisualFactory.add_box(root, Vector3(width, height, 0.09), position + Vector3(0, height * 0.5, 0.13), door.darkened(0.33))
	VisualFactory.add_box(root, Vector3(width * 0.42, 0.055, 0.07), position + Vector3(width * 0.21, height * 0.53, 0.2), trim, Vector3.ZERO, 0.53)

	if lantern:
		var lamp := position + Vector3(0, height + 0.16, 0.37)
		VisualFactory.add_box(root, Vector3(0.31, 0.19, 0.44), lamp - Vector3(0, 0, 0.11), door)
		VisualFactory.add_box(root, Vector3(0.23, 0.055, 0.27), lamp - Vector3.UP * 0.114, Color("efb268"), Vector3.ZERO, 0.0, 1.5)
		var light := OmniLight3D.new()
		light.position = lamp + Vector3(0, -0.26, 0.21)
		light.light_color = Color("ffc784")
		light.light_energy = 0.95
		light.omni_range = 5.7
		root.add_child(light)

static func _panel(rotation: Basis, position: Vector3, dimensions: Vector3) -> Transform3D:
	var scale_basis := Basis(Vector3.RIGHT * dimensions.x, Vector3.UP * dimensions.y, Vector3.BACK * dimensions.z)
	return Transform3D(rotation * scale_basis, rotation * position)

static func _batch(root: Node3D, label: String, transforms: Array[Transform3D], material: Material) -> void:
	if transforms.is_empty():
		return
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = transforms.size()
	for index in transforms.size():
		mesh.set_instance_transform(index, transforms[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = label
	instance.multimesh = mesh
	instance.material_override = material
	root.add_child(instance)

