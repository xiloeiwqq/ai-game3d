extends RefCounted

const AssetLibrary := preload("res://scripts/generation/asset_library.gd")
const SCENES := {
	"Knight": preload("res://assets/builtin/characters/Knight.glb"),
	"Mage": preload("res://assets/builtin/characters/Mage.glb"),
	"Rogue": preload("res://assets/builtin/characters/Rogue.glb"),
}
const SIZE := [0.85, 1.82, 0.75]
const IDLE := &"Idle"
const WALK := &"Walking_A"
const GREETING := &"Interact"

static func is_human(subject: String) -> bool:
	var people := RegEx.create_from_string("(*UCP)(?i)\\b(?:человек|люди|людей|мужчин\\p{L}*|женщин\\p{L}*|девуш\\p{L}*|парень|мальчик\\p{L}*|девочк\\p{L}*|старик\\p{L}*|старух\\p{L}*|лесник\\p{L}*|егер\\p{L}*|страж\\p{L}*|рыцар\\p{L}*|охранник\\p{L}*|солдат\\p{L}*|маг(?:а|ом|и|ов|у)?|магин\\p{L}*|волшебни\\p{L}*|смотрител\\p{L}*|хранител\\p{L}*|торгов\\p{L}*|купец|купц\\p{L}*|жител\\p{L}*|крестьян\\p{L}*|вор(?:а|ом|ов|ы|у)?|разбойни\\p{L}*|сестр\\p{L}*|брат\\p{L}*|human\\p{L}*|person|people|man|woman|girl|boy|guards?|knights?|rangers?|merchants?|villagers?|keepers?|wizard\\p{L}*|mage\\p{L}*|rogues?)\\b")
	return people.search(subject) != null

static func is_nonhuman(subject: String) -> bool:
	var other := RegEx.create_from_string("(*UCP)(?i)\\b(?:робот\\p{L}*|андроид\\p{L}*|дроид\\p{L}*|инопланет\\p{L}*|дракон\\p{L}*|голем\\p{L}*|гоблин\\p{L}*|орк\\p{L}*|эльф\\p{L}*|гном\\p{L}*|демон\\p{L}*|зомби|скелет\\p{L}*|призрак\\p{L}*|дух\\p{L}*|существ\\p{L}*|чудовищ\\p{L}*|животн\\p{L}*|лис(?:а|ой|ою|иц\\p{L}*)|волк\\p{L}*|кот(?:а|ом|ы)?|кошк\\p{L}*|птиц\\p{L}*|сов(?:а|ой)|robot\\p{L}*|android\\p{L}*|aliens?|dragons?|golems?|goblins?|orcs?|elves|elf|ghosts?|spirits?|zombies?|skeletons?|creatures?|animals?|fox(?:es)?|wolf|wolves|cats?|owls?)\\b")
	return other.search(subject) != null

static func role(subject: String) -> String:
	var guard := RegEx.create_from_string("(*UCP)(?i)\\b(?:страж\\p{L}*|рыцар\\p{L}*|охранник\\p{L}*|солдат\\p{L}*|guards?|knights?|soldiers?)\\b")
	if guard.search(subject):
		return "Knight"
	var mage := RegEx.create_from_string("(*UCP)(?i)\\b(?:маг(?:а|ом|и|ов|у)?|магин\\p{L}*|волшебни\\p{L}*|чароде\\p{L}*|wizard\\p{L}*|mage\\p{L}*)\\b")
	return "Mage" if mage.search(subject) else "Rogue"

static func place(root: Node3D, avatar: String, height := 1.82) -> AnimationPlayer:
	var character := (SCENES[avatar] as PackedScene).instantiate() as Node3D
	for mesh: MeshInstance3D in character.find_children("*", "MeshInstance3D", true, false):
		# The supplied scenes also contain separate weapons and hand accessories.
		mesh.visible = str(mesh.name).begins_with(avatar + "_")
	var bounds := AssetLibrary.mesh_bounds(character, Transform3D.IDENTITY, true)
	var factor := height / bounds.size.y
	var mount := Node3D.new()
	mount.name = "Animated" + avatar
	mount.scale = Vector3.ONE * factor
	mount.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z) * factor
	mount.add_child(character)
	root.add_child(mount)
	var player := character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	player.get_animation(IDLE).loop_mode = Animation.LOOP_LINEAR
	player.get_animation(WALK).loop_mode = Animation.LOOP_LINEAR
	return player
