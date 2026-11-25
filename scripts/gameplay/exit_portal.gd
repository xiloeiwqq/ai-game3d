class_name ExitPortal
extends Area3D

signal reached

var resource_id := "portal_exit"
var active := false
var surface: MeshInstance3D
var active_color := Color("38e6ff")

func configure(id: String, tint := Color.TRANSPARENT) -> void:
	resource_id = id
	name = "Exit_%s" % id
	if tint.a > 0.0:
		active_color = tint
		VisualFactory.add_cylinder(self, 0.9, 1.0, 0.15, Vector3(0, 0.075, 0), tint.darkened(0.55))
		surface = VisualFactory.add_torus(self, 0.76, 0.94, Vector3(0, 1.35, 0), tint, Vector3(0, 0, PI / 2.0))
	else:
		surface = VisualFactory.build_exit(self, id)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.8, 2.8, 2.6)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = Vector3(0, 1.4, 0)
	add_child(collision)
	body_entered.connect(_on_body_entered)
	set_active(false)

func _process(delta: float) -> void:
	if active and surface:
		surface.rotation.x += delta * 0.15
		surface.position.x = sin(Time.get_ticks_msec() * 0.003) * 0.035

func set_active(value: bool) -> void:
	active = value
	if not surface:
		return
	var color := Color(active_color, 0.68) if value else Color(active_color.darkened(0.65), 0.42)
	surface.material_override = VisualFactory.material(color, 0.1, 0.24, 3.2 if value else 0.25, true)
	var light := get_node_or_null("PortalLight") as OmniLight3D
	if value and light == null:
		light = OmniLight3D.new()
		light.name = "PortalLight"
		light.position = Vector3(0, 1.7, 0)
		light.light_color = active_color
		light.light_energy = 2.4
		light.omni_range = 7.0
		add_child(light)
	elif light:
		light.visible = value

func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		reached.emit()

func get_prompt() -> String:
	return "Выход активен" if active else "Сначала соберите оставшиеся предметы"
