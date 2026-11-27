extends RefCounted

const SIDES := ["south", "west", "north", "east"]
const LAYOUTS := ["hall", "rooms"]
const DISCOVERY_ROOMS := ["any", "front", "back"]
const FURNISHINGS := ["hall", "archive", "workshop", "storage"]

var footprint: Rect2i
var entrance: Vector2i
var approach: Vector2i
var rooms: Array[Rect2i] = []
var walls: Array[Rect2i] = []
var segments: Array[Dictionary] = []

func _init(form: Dictionary) -> void:
	footprint = Rect2i(int(form.x), int(form.z), int(form.w), int(form.d))
	var lo := footprint.position
	var hi := footprint.end - Vector2i.ONE
	var side: int = SIDES.find(form.interior.entrance)
	var center := lo + footprint.size / 2
	entrance = [Vector2i(center.x, hi.y), Vector2i(lo.x, center.y), Vector2i(center.x, lo.y), Vector2i(hi.x, center.y)][side]
	var direction: Vector2i = [Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT][side]
	approach = entrance + direction
	_add_wall(lo, Vector2i(hi.x, lo.y), entrance, true)
	_add_wall(Vector2i(lo.x, hi.y), hi, entrance, true)
	_add_wall(Vector2i(lo.x, lo.y + 1), Vector2i(lo.x, hi.y - 1), entrance, false)
	_add_wall(Vector2i(hi.x, lo.y + 1), Vector2i(hi.x, hi.y - 1), entrance, false)

	var inside := footprint.grow(-1)
	if form.interior.layout == "rooms":
		var split_x := direction.x != 0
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
