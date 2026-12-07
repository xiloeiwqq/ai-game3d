extends RefCounted

const AssetLibrary := preload("res://scripts/generation/asset_library.gd")
const SCENES := {
	"alpaca": preload("res://assets/builtin/animals/Alpaca.glb"),
	"bull": preload("res://assets/builtin/animals/Bull.glb"),
	"cow": preload("res://assets/builtin/animals/Cow.glb"),
	"deer": preload("res://assets/builtin/animals/Deer.glb"),
	"donkey": preload("res://assets/builtin/animals/Donkey.glb"),
	"fox": preload("res://assets/builtin/animals/Fox.glb"),
	"horse": preload("res://assets/builtin/animals/Horse.glb"),
	"white_horse": preload("res://assets/builtin/animals/Horse_White.glb"),
	"husky": preload("res://assets/builtin/animals/Husky.glb"),
	"shiba_inu": preload("res://assets/builtin/animals/ShibaInu.glb"),
	"stag": preload("res://assets/builtin/animals/Stag.glb"),
	"wolf": preload("res://assets/builtin/animals/Wolf.glb"),
}
const KINDS := ["alpaca", "bull", "cow", "deer", "donkey", "fox", "horse", "white_horse", "husky", "shiba_inu", "stag", "wolf"]
const HEIGHTS := {
	"alpaca": 1.45, "bull": 1.65, "cow": 1.5, "deer": 1.2, "donkey": 1.23, "fox": 0.53,
	"horse": 1.75, "white_horse": 1.75, "husky": 0.70, "shiba_inu": 0.53, "stag": 1.9, "wolf": 0.88,
}
const CLIPS := {"idle": "idle", "walk": "walk", "run": "gallop", "eat": "eating"}
const NAMES := {
	"white_horse": "бел\\p{L}*\\s+(?:лошад\\p{L}*|кон[ьяюиеё]\\p{L}*)|white horses?",
	"stag": "рогат\\p{L}*\\s+олен\\p{L}*|олен\\p{L}* с рогами|stags?|bucks?",
	"alpaca": "альпак\\p{L}*|alpacas?",
	"bull": "бык\\p{L}*|bulls?",
	"cow": "коров\\p{L}*|cows?",
	"deer": "олен\\p{L}*|deer",
	"donkey": "ос[её]л|осл\\p{L}*|donkeys?",
	"fox": "(?:рыж\\p{L}*\\s+)?(?:лис(?:а|ы|у|е|ой|ою|ам|ами|ах|иц\\p{L}*)?|fox(?:es)?)",
	"horse": "лошад\\p{L}*|кон[ьяюиеё]\\p{L}*|horses?",
	"husky": "хаски|husk(?:y|ies)",
	"shiba_inu": "с[ии]ба[ -]ину|shiba(?: inu)?|собак\\p{L}*|п[её]с|пс\\p{L}*|dogs?",
	"wolf": "(?:сер\\p{L}*\\s+)?волк\\p{L}*|wolf|wolves",
}

static func matching_kind(subject: String) -> String:
	var phrase := subject.strip_edges()
	for kind in NAMES:
		if RegEx.create_from_string("(*UCP)(?i)^(?:" + NAMES[kind] + ")$").search(phrase):
			return kind
	return ""

static func requested_action(phrase: String) -> String:
	if RegEx.create_from_string("(*UCP)(?i)\\b(?:беж\\p{L}*|бега\\p{L}*|скач\\p{L}*|галоп\\p{L}*|runs?|running|gallops?)\\b").search(phrase):
		return "run"
	if RegEx.create_from_string("(*UCP)(?i)\\b(?:пас[её]тся|пасутся|ест|едят|ж[ую][её]т|graz\\p{L}*|eats?|eating)\\b").search(phrase):
		return "eat"
	if RegEx.create_from_string("(*UCP)(?i)\\b(?:гуля\\p{L}*|ход\\p{L}*|брод\\p{L}*|ид[её]т|идут|walk\\p{L}*|wander\\p{L}*)\\b").search(phrase):
		return "walk"
	return "idle"

static func place(parent: Node3D, kind: String, ground: Vector3, cell_size: float, action: String) -> Node3D:
	var animal := Node3D.new()
	animal.name = "Animal_" + kind
	animal.position = ground
	var scene := (SCENES[kind] as PackedScene).instantiate() as Node3D
	var bounds := AssetLibrary.mesh_bounds(scene)
	var factor := minf(HEIGHTS[kind] / bounds.size.y, cell_size * 0.94 / maxf(bounds.size.x, bounds.size.z))
	var center := bounds.get_center()
	var fit := Node3D.new()
	fit.scale = Vector3.ONE * factor
	fit.position = -Vector3(center.x, bounds.position.y, center.z) * factor
	fit.add_child(scene)
	animal.add_child(fit)
	parent.add_child(animal, true)

	var player := scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var clip: String = CLIPS.get(action, "idle")
	for animation in player.get_animation_list():
		if animation.to_lower().ends_with(clip):
			var source := player.get_animation(animation)
			source.loop_mode = Animation.LOOP_LINEAR
			player.play(animation)
			player.advance(0.0)
			player.seek(source.length * float(posmod(hash(ground), 10)) * 0.1, true)
			break
	return animal
