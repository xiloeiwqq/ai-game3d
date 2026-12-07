class_name Collectible
extends Area3D

signal collected(unique_id: String)

const GeneratedModel := preload("res://scripts/generation/generated_model.gd")
const GeneratedModelVisuals := preload("res://scripts/generation/generated_model_visuals.gd")

var resource_id := "crystal_blue"
var unique_id := "item"
var was_collected := false
var base_y := 0.0
var phase := 0.0

func configure(id: String, id_suffix: String, tint := Color.TRANSPARENT, label := "", recipe := {}, surface_material := Callable()) -> void:
	resource_id = id
	unique_id = "%s_%s" % [id, id_suffix]
	name = "Collectible_%s" % unique_id
	if recipe.is_empty():
		VisualFactory.build_collectible(self, id, tint)
	else:
		_build_generated_visual(recipe, surface_material)
	if not label.is_empty():
		var caption := Label3D.new()
		caption.text = label
		caption.position.y = 1.74
		caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		caption.font_size = 40
		caption.pixel_size = 0.003
		caption.visibility_range_end = 8.0
		add_child(caption)
	var shape := SphereShape3D.new()
	shape.radius = 0.75
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position.y = 0.95
	add_child(collision)
	var audio := AudioStreamPlayer3D.new()
	audio.name = "CollectSound"
	audio.stream = SoundFactory.tone(720.0 if id != "artifact_gold" else 880.0)
	audio.max_distance = 14.0
	add_child(audio)
	body_entered.connect(_on_body_entered)

func _build_generated_visual(recipe: Dictionary, surface_material: Callable) -> void:
	var pivot := Node3D.new()
	pivot.name = "FloatingVisual"
	pivot.position.y = 1.05
	add_child(pivot)
	var crystal := RegEx.create_from_string("(*UCP)(?i)^(?:(?:лесн|магическ|светящ|прозрачн|син|красн|фиолетов|зел[её]н|голуб|forest|magic|glowing|blue|red|purple|green)\\p{L}*\\s+){0,3}(?:кристалл\\p{L}*|crystals?)$")
	if crystal.search(recipe.name) and recipe.parts.all(func(part): return part.mesh == "box"):
		VisualFactory.build_nature(pivot, "crystal", Vector3(0.58, 0.66, 0.48), Vector3.ZERO, Color.html(recipe.parts[0].color))
		return
	var size := GeneratedModel.vector(recipe.size)
	var parts := GeneratedModel.part_bounds(recipe, size)
	var bounds: AABB = parts[0]
	for part in parts:
		bounds = bounds.merge(part)
	var longest := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	var fit := 0.66 / maxf(longest, 0.001)
	GeneratedModelVisuals.build(pivot, recipe, -bounds.get_center() * fit, size * fit, 0.0, surface_material)

func _ready() -> void:
	base_y = position.y
	phase = float(unique_id.hash() % 100) * 0.03
	if AppState.has_story():
		AppState.story_changed.connect(_refresh_story_collection)
		_refresh_story_collection()

func _refresh_story_collection() -> void:
	set_deferred("monitoring", not was_collected and AppState.can_collect())

func _process(delta: float) -> void:
	if was_collected:
		return
	var visual := get_node_or_null("FloatingVisual")
	if visual:
		visual.rotation.y += delta * 1.25
		visual.position.y = 1.05 + sin(Time.get_ticks_msec() * 0.0025 + phase) * 0.13

func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		attempt_collect()

func attempt_collect() -> bool:
	if was_collected:
		return false
	if not AppState.collect(unique_id):
		return false
	was_collected = true
	set_deferred("monitoring", false)
	collected.emit(unique_id)
	var audio := get_node_or_null("CollectSound") as AudioStreamPlayer3D
	if audio:
		audio.play()
	var visual := get_node_or_null("FloatingVisual")
	if visual:
		var tween := create_tween().set_parallel(true)
		tween.tween_property(visual, "scale", Vector3.ZERO, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_property(visual, "position:y", 2.2, 0.28)
		await tween.finished
	visible = false
	await get_tree().create_timer(0.25).timeout
	queue_free()
	return true
