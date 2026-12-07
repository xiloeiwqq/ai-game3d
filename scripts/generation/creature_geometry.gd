extends RefCounted

const Recipe := preload("res://scripts/generation/generated_model.gd")
const ANATOMY := {
	"detail": "spot|mark|pattern|пятн|полоск|узор",
	"body": "torso|body|туловищ|торс|(?:^|\\W)тел[оа](?:$|\\W)",
	"head": "head|голов|морда",
	"neck": "neck|ше[яию]|шей",
	"leg": "\\bleg\\b|нога|ног[иу]|\\bлап",
	"foot": "foot|feet|hoof|копыт|ступн|лапк",
	"wing": "wing|крыл",
	"beak": "beak|клюв",
	"eye": "\\beyes?\\b|глаз",
	"ear": "\\bears?\\b|уш[еи]|ух[оа]",
	"tail": "tail|хвост"
}

static func required_anatomy(subject: String, walking := false) -> Array:
	subject = subject.to_lower()
	var long_neck := RegEx.create_from_string("(*UCP)\\b(?:страус\\p{L}*|жираф\\p{L}*|фламинго|цапл\\p{L}*|журавл\\p{L}*|длинноше\\p{L}*|[\\p{L}]+\\s+длинн\\p{L}*\\s+ше\\p{L}*|ostrich\\p{L}*|giraffe\\p{L}*|flamingo\\p{L}*|heron\\p{L}*|long[- ]neck\\p{L}*)\\b")
	var headless := RegEx.create_from_string("(*UCP)\\b(?:без\\s+голов\\p{L}*|безголов\\p{L}*|headless|without a head)\\b")
	var no_neck := RegEx.create_from_string("(*UCP)\\b(?:без\\s+шеи|neckless|without a neck)\\b")
	var many_heads := RegEx.create_from_string("(*UCP)\\b(?:двуглав\\p{L}*|двухголов\\p{L}*|двумя\\s+головами|two[- ]headed|multi[- ]headed)\\b")
	if not long_neck.search(subject) or headless.search(subject) or no_neck.search(subject) or many_heads.search(subject):
		return []
	var labels := ["body", "head", "neck"]
	var bill := RegEx.create_from_string("(*UCP)\\b(?:клюв\\p{L}*|beaks?)\\b")
	if bill.search(subject) and not ("без клюва" in subject or "without a beak" in subject):
		labels.append("beak")
	var altered_legs := RegEx.create_from_string("(*UCP)\\b(?:без\\s+(?:ног|лап)|безног\\p{L}*|одноног\\p{L}*|одн\\p{L}*\\s+(?:ног|лап)\\p{L}*|кол[её]с\\p{L}*|legless|one[- ]legged|wheels?)\\b")
	if walking and not altered_legs.search(subject):
		var long_legged_bird := RegEx.create_from_string("(*UCP)\\b(?:страус\\p{L}*|фламинго|цапл\\p{L}*|журавл\\p{L}*|ostrich\\p{L}*|flamingo\\p{L}*|heron\\p{L}*)\\b")
		var giraffe := RegEx.create_from_string("(*UCP)\\b(?:жираф\\p{L}*|giraffe\\p{L}*)\\b")
		if long_legged_bird.search(subject):
			labels.append_array(["left_leg", "right_leg"])
		elif giraffe.search(subject):
			labels.append_array(["front_left_leg", "front_right_leg", "back_left_leg", "back_right_leg"])
	return labels

static func identity_issue(model: Dictionary) -> String:
	var subject: String = model.name.to_lower()
	var headless := RegEx.create_from_string("(*UCP)\\b(?:без\\s+голов\\p{L}*|безголов\\p{L}*|headless|without a head)\\b")
	if headless.search(subject):
		return ""
	var needs_neck := "neck" in required_anatomy(subject)
	var groups := _anatomical_parts(model.parts)
	var has_face := groups.has("beak")
	if (has_face or needs_neck) and not groups.has("head"):
		return "добавь отдельную голову и присоедини к ней глаза и клюв, если они есть"
	if needs_neck and not groups.has("neck"):
		return "добавь длинную шею отдельной частью между туловищем и головой"
	if needs_neck and not groups.has("body"):
		return "добавь отдельное туловище, к которому крепятся шея и конечности"
	return ""

static func walking_issue(model: Dictionary) -> String:
	var subject: String = model.name.to_lower()
	var legless := RegEx.create_from_string("(*UCP)\\b(?:без\\s+(?:ног|лап)|безног\\p{L}*|legless|without legs)\\b")
	if legless.search(subject):
		return ""
	var axle := RegEx.create_from_string("(*UCP)(?i)\\b(?:wheel\\p{L}*|track\\p{L}*|кол[её]с\\p{L}*|гусениц\\p{L}*)\\b")
	var supports := RegEx.create_from_string("(*UCP)(?i)" + ANATOMY.leg + "|tentacle|щупальц")
	var one_leg := RegEx.create_from_string("(*UCP)\\b(?:одноног\\p{L}*|одна\\s+(?:нога|лапа)|one[- ]legged)\\b")
	var minimum := 1 if one_leg.search(subject) else 2
	var contacts := {}
	for part in model.parts:
		var title := str(part.label).replace("_", " ")
		if supports.search(title) or axle.search(title):
			contacts[JSON.stringify(part.p)] = true
	if contacts.size() < minimum:
		return "для ходьбы нужны отдельные отчётливо видимые конечности или опоры, соединённые с телом"
	return ""

# Keep the model's colours, count of limbs and proportions, then join anatomical
# parts whose coordinates would otherwise make them float or enter the ground.
static func assemble(model: Dictionary, size: Vector3) -> Dictionary:
	var name: String = model.name.to_lower()
	if name.contains("из куб") or name.contains("кубическ") or name.contains("made of cubes"):
		return model
	var result := model.duplicate(true)
	var groups := _anatomical_parts(result.parts)
	for part in result.parts:
		if part.mesh == "box":
			part.mesh = "ellipsoid"
	var bodies: Array = groups.get("body", [])
	if bodies.is_empty():
		return result
	var torso: Dictionary = bodies[0]
	var base := Recipe.vector(torso.p)
	var bulk := Recipe.vector(torso.s)
	var legs: Array = groups.get("leg", [])
	var wings: Array = groups.get("wing", [])
	if not legs.is_empty() or not wings.is_empty():
		bulk.x = maxf(bulk.x, 0.30)
		bulk.z = maxf(bulk.z, 0.48)
		bulk.y = minf(bulk.y, maxf(0.10, bulk.z * size.z / size.y * 0.80))
		torso.s = _values(bulk)
		if not legs.is_empty():
			base.y = maxf(base.y, 0.20 + bulk.y * 0.32)
			torso.p = _values(base)
	var heads: Array = groups.get("head", [])
	var necks: Array = groups.get("neck", [])
	if not heads.is_empty() and not necks.is_empty():
		_join_neck(heads[0], necks, base, bulk, size)
	var separated := RegEx.create_from_string("(*UCP)(?i)\\b(?:парящ\\p{L}*\\s+голов\\p{L}*|голов\\p{L}*\\s+парит|floating head|disembodied head)\\b")
	if separated.search(name) == null:
		if not heads.is_empty() and necks.is_empty():
			var shift := _attach_part(heads[0], torso, size)
			for detail in groups.get("ear", []) + groups.get("eye", []) + groups.get("beak", []):
				detail.p = _values(Recipe.vector(detail.p) + shift)
		for tail in groups.get("tail", []):
			_attach_part(tail, torso, size)
	if not heads.is_empty():
		var head: Dictionary = heads[0]
		if not necks.is_empty() or groups.has("beak"):
			_place_eyes(head, groups.get("eye", []))
		for bill in groups.get("beak", []):
			var front := Recipe.vector(head.p)
			var head_size := Recipe.vector(head.s)
			front.z -= head_size.z * (0.32 if head.mesh == "capsule" else 0.48)
			front.y -= head_size.y * 0.10
			bill.p = _values(front)
			if bill.mesh == "ellipsoid":
				bill.mesh = "wedge"
			elif bill.mesh == "cone":
				bill.r = [-90.0, 0.0, 0.0]
	for index in legs.size():
		var leg: Dictionary = legs[index]
		var source := Recipe.vector(leg.p)
		var side := _side(str(leg.label), source.x - base.x, index)
		var length_axis := _body_axis(str(leg.label), source.z - base.z)
		var joint := base + Vector3(side * bulk.x * 0.31, -bulk.y * 0.18, length_axis * bulk.z * 0.28)
		var sole := joint
		sole.y = 0.045
		sole.x += side * bulk.x * 0.09
		var span := Recipe.vector(leg.s)
		_stretch(leg, sole, joint, size, minf(span.x, bulk.x * 0.33), minf(span.z, bulk.z * 0.32))
		leg.move = "left" if side < 0 else "right"
	for index in wings.size():
		var wing: Dictionary = wings[index]
		var source := Recipe.vector(wing.p)
		var side := _side(str(wing.label), source.x - base.x, index)
		wing.p = _values(base + Vector3(side * bulk.x * 0.47, bulk.y * 0.13, 0))
		wing.move = "left" if side < 0 else "right"
	for foot in groups.get("foot", []):
		var original := Recipe.vector(foot.p)
		original.y = maxf(0.035, original.y)
		foot.p = _values(original)
	return result

static func _attach_part(part: Dictionary, support: Dictionary, size: Vector3) -> Vector3:
	var center := Recipe.vector(support.p)
	var direction := (Recipe.vector(part.p) - center) * size
	var distance := direction.length()
	if distance < 0.001:
		return Vector3.ZERO
	direction /= distance
	var touch := _shape_radius(support, size, direction) + _shape_radius(part, size, direction)
	if distance <= touch * 1.02:
		return Vector3.ZERO
	var shift := direction * (touch * 0.90 - distance) / size
	part.p = _values(Recipe.vector(part.p) + shift)
	return shift

static func _shape_radius(part: Dictionary, size: Vector3, direction: Vector3) -> float:
	var rotation := Basis.from_euler(Recipe.vector(part.r) * (PI / 180.0))
	var radii := Recipe.vector(part.s) * size * 0.5
	return 1.0 / ((rotation.transposed() * direction) / radii).length()

static func _anatomical_parts(parts: Array) -> Dictionary:
	var groups := {}
	var patterns := {}
	for kind in ANATOMY:
		patterns[kind] = RegEx.create_from_string("(*UCP)(?i)" + ANATOMY[kind])
	for part in parts:
		var title := str(part.label).replace("_", " ")
		for kind in ANATOMY:
			if patterns[kind].search(title):
				if not groups.has(kind):
					groups[kind] = []
				groups[kind].append(part)
				break
	return groups

static func _place_eyes(head: Dictionary, eyes: Array) -> void:
	var center := Recipe.vector(head.p)
	var span := Recipe.vector(head.s)
	var eye_rotation := Basis.from_euler(Recipe.vector(head.r) * (PI / 180.0))
	var radius := 0.28 if head.mesh == "capsule" else 0.50
	for index in eyes.size():
		var eye: Dictionary = eyes[index]
		var side := 0.0 if eyes.size() == 1 else _side(str(eye.label), float(eye.p[0]) - center.x, index)
		var surface := Vector3(side * radius * 0.82, 0.12, -radius * (0.57 if side != 0.0 else 0.97))
		eye.p = _values(center + eye_rotation * (surface * span))

static func _join_neck(head: Dictionary, segments: Array, torso: Vector3, bulk: Vector3, size: Vector3) -> void:
	segments.sort_custom(func(a, b): return a.p[1] < b.p[1])
	var target := Recipe.vector(head.p)
	var high := Recipe.vector(segments[-1].p)
	target.y = minf(0.98, maxf(target.y, high.y + 0.07))
	target.z = minf(target.z, torso.z - bulk.z * 0.22)
	head.p = _values(target)
	var base := torso + Vector3(0, bulk.y * 0.18, -bulk.z * 0.32)
	var cursor := base
	for index in segments.size():
		var segment: Dictionary = segments[index]
		var end := base.lerp(target, float(index + 1) / float(segments.size()))
		var authored := Recipe.vector(segment.p)
		if index < segments.size() - 1:
			end.x = lerpf(end.x, authored.x, 0.25)
			end.z = lerpf(end.z, authored.z, 0.25)
		var thickness := Recipe.vector(segment.s)
		_stretch(segment, cursor, end, size, thickness.x, thickness.z)
		cursor = end

static func _stretch(part: Dictionary, first: Vector3, last: Vector3, size: Vector3, width: float, depth: float) -> void:
	var axis := (last - first) * size
	if axis.length_squared() < 0.0001:
		return
	var rotation := Basis(Quaternion(Vector3.UP, axis.normalized())).get_euler() * (180.0 / PI)
	part.mesh = "ellipsoid"
	part.erase("outline")
	part.p = _values((first + last) * 0.5)
	part.s = [width, axis.length() / size.y * 1.08, depth]
	part.r = _values(rotation)

static func _side(name: String, hint: float, index: int) -> float:
	var lower := name.to_lower()
	if lower.contains("left") or lower.contains("лев"):
		return -1.0
	if lower.contains("right") or lower.contains("прав"):
		return 1.0
	return signf(hint) if absf(hint) >= 0.02 else (-1.0 if index % 2 == 0 else 1.0)

static func _body_axis(name: String, hint: float) -> float:
	var lower := name.to_lower()
	if lower.contains("front") or lower.contains("перед"):
		return -1.0
	if lower.contains("back") or lower.contains("rear") or lower.contains("зад"):
		return 1.0
	return clampf(hint * 5.0, -1.0, 1.0)

static func _values(vector: Vector3) -> Array:
	return [vector.x, vector.y, vector.z]
