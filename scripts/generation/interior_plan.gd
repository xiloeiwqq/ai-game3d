extends RefCounted

const Stairs := preload("res://scripts/generation/interior_stairs.gd")

const SIDES := ["south", "west", "north", "east"]
const LAYOUTS := ["hall", "rooms", "custom"]
const DISCOVERY_ROOMS := ["any", "front", "back"]
const FLOOR_ORDINALS := ["перв|first|ground", "втор|second", "трет|third", "четв|fourth", "пят|fifth", "шест|sixth", "седьм|seventh", "восьм|eighth"]
const FURNISHINGS := ["hall", "archive", "workshop", "storage", "living", "bedroom", "kitchen"]

static func mentioned_floor(source: String, top := 2) -> int:
	var numbered := RegEx.create_from_string("(*UCP)(?i)\\b(?:([1-8])(?:-[\\p{L}]+)?\\s+этаж\\p{L}*|floor\\s+([1-8]))\\b").search(source)
	if numbered:
		return int(numbered.get_string(1) + numbered.get_string(2))
	for index in FLOOR_ORDINALS.size():
		var pattern: String = "(*UCP)(?i)\\b(?:" + FLOOR_ORDINALS[index] + ")\\p{L}*\\s+(?:этаж\\p{L}*|floor)\\b"
		if RegEx.create_from_string(pattern).search(source):
			return index + 1
	if RegEx.create_from_string("(*UCP)(?i)\\b(?:верхн\\p{L}*\\s+этаж\\p{L}*|верхушк\\p{L}*|наверху|upstairs|(?:top|upper) floor)\\b").search(source):
		return top
	if RegEx.create_from_string("(*UCP)(?i)\\b(?:нижн\\p{L}*\\s+этаж\\p{L}*|downstairs)\\b").search(source):
		return 1
	return 0

var footprint: Rect2i
var entrance: Vector2i
var approach: Vector2i
var rooms: Array[Rect2i] = []
var walls: Array[Rect2i] = []
var segments: Array[Dictionary] = []
var internal_doors: Array[Dictionary] = []
var split_count := 0
var stair_approach := Vector2i(-1, -1)

func _init(form: Dictionary) -> void:
	footprint = Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
	var lo := footprint.position
	var hi := footprint.end - Vector2i.ONE
	var side: int = SIDES.find(form.interior.entrance)
	var center := lo + footprint.size / 2
	entrance = [Vector2i(center.x, hi.y), Vector2i(lo.x, center.y), Vector2i(center.x, lo.y), Vector2i(hi.x, center.y)][side]
	var direction: Vector2i = [Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT][side]
	approach = entrance + direction
	if int(form.interior.get("floors", 1)) > 1:
		var style := Stairs.style(form)
		stair_approach = Stairs.lower_approach(Stairs.opening(footprint, form.interior.entrance, style), style)
	_add_wall(lo, Vector2i(hi.x, lo.y), entrance, true)
	_add_wall(Vector2i(lo.x, hi.y), hi, entrance, true)
	_add_wall(Vector2i(lo.x, lo.y + 1), Vector2i(lo.x, hi.y - 1), entrance, false)
	_add_wall(Vector2i(hi.x, lo.y + 1), Vector2i(hi.x, hi.y - 1), entrance, false)

	var inside := footprint.grow(-1)
	if form.interior.layout == "custom":
		rooms.append(inside)
		for split in form.interior.get("splits", []):
			_add_partition(split)
	elif form.interior.layout == "rooms":
		var split_x := direction.x != 0
		internal_doors.append({"cell": center, "direction": Vector2i.RIGHT if split_x else Vector2i.DOWN})
		if split_x:
			_add_wall(Vector2i(center.x, inside.position.y), Vector2i(center.x, inside.end.y - 1), center, false)
			rooms.append(Rect2i(inside.position, Vector2i(center.x - inside.position.x, inside.size.y)))
			rooms.append(Rect2i(center.x + 1, inside.position.y, inside.end.x - center.x - 1, inside.size.y))
		else:
			_add_wall(Vector2i(inside.position.x, center.y), Vector2i(inside.end.x - 1, center.y), center, true)
			rooms.append(Rect2i(inside.position, Vector2i(inside.size.x, center.y - inside.position.y)))
			rooms.append(Rect2i(inside.position.x, center.y + 1, inside.size.x, inside.end.y - center.y - 1))
	else:
		rooms.append(inside)

func _add_partition(split: Dictionary) -> void:
	var index := int(split.room)
	if index >= rooms.size():
		return
	var available := rooms[index]
	var axis := 0 if split.axis == "x" else 1
	if available.size[axis] < 3 or available.size[1 - axis] < 2:
		return
	var border := clampi(roundi(available.size[axis] * float(split.at)), 1, available.size[axis] - 2)
	var first := available.position
	first[axis] += border
	var last := available.end - Vector2i.ONE
	last[axis] = first[axis]
	var doorway := first
	doorway[1 - axis] += clampi(roundi((available.size[1 - axis] - 1) * float(split.gap)), 0, available.size[1 - axis] - 1)
	_add_wall(first, last, doorway, axis == 1)
	internal_doors.append({"cell": doorway, "direction": Vector2i.RIGHT if axis == 0 else Vector2i.DOWN})
	var left := available
	left.size[axis] = border
	var right := available
	right.position[axis] += border + 1
	right.size[axis] -= border + 1
	rooms[index] = left
	rooms.append(right)
	split_count += 1

func _add_wall(first: Vector2i, last: Vector2i, opening: Vector2i, horizontal: bool) -> void:
	var line := Rect2i(first, last - first + Vector2i.ONE)
	if not line.has_point(opening):
		_segment(line, horizontal)
		return
	var axis := Vector2i.RIGHT if horizontal else Vector2i.DOWN
	if first != opening:
		_segment(Rect2i(first, opening - axis - first + Vector2i.ONE), horizontal)
	if last != opening:
		_segment(Rect2i(opening + axis, last - opening - axis + Vector2i.ONE), horizontal)

func _segment(rect: Rect2i, horizontal: bool) -> void:
	walls.append(rect)
	segments.append({"rect": rect, "horizontal": horizontal})
