extends RefCounted

# Within each rectangle cut out by obstacle edges, every cell has the same walkability.
var xs: Array
var zs: Array
var blocked := {}
var free := {}

func _init(width: int, depth: int, obstacles: Array[Rect2i]) -> void:
	var bounds := Rect2i(0, 0, width, depth)
	var x_edges := {0: true, width: true}
	var z_edges := {0: true, depth: true}
	var clipped: Array[Rect2i] = []
	for rect in obstacles:
		rect = rect.intersection(bounds)
		if not rect.has_area():
			continue
		clipped.append(rect)
		x_edges[rect.position.x] = true
		x_edges[rect.end.x] = true
		z_edges[rect.position.y] = true
		z_edges[rect.end.y] = true
	xs = x_edges.keys()
	zs = z_edges.keys()
	xs.sort()
	zs.sort()
	for rect in clipped:
		for x in range(xs.bsearch(rect.position.x), xs.bsearch(rect.end.x)):
			for z in range(zs.bsearch(rect.position.y), zs.bsearch(rect.end.y)):
				blocked[Vector2i(x, z)] = true
	for x in xs.size() - 1:
		for z in zs.size() - 1:
			var region := Vector2i(x, z)
			if not blocked.has(region):
				free[region] = true

func region_of(cell: Vector2i) -> Vector2i:
	return Vector2i(xs.bsearch(cell.x, false) - 1, zs.bsearch(cell.y, false) - 1)

func reachable(start: Vector2i) -> Dictionary:
	return GridPathfinder.reachable(xs.size() - 1, zs.size() - 1, blocked, region_of(start))

func region_bounds(region: Vector2i) -> Rect2i:
	var origin := Vector2i(xs[region.x], zs[region.y])
	return Rect2i(origin, Vector2i(xs[region.x + 1], zs[region.y + 1]) - origin)

func nearest(origin: Vector2i, regions: Dictionary, occupied: Dictionary, within := Rect2i()) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 9223372036854775807
	for region: Vector2i in regions:
		var rect := region_bounds(region)
		var lo := rect.position
		var hi := rect.end - Vector2i.ONE
		if within.has_area():
			lo = lo.max(within.position)
			hi = hi.min(within.end - Vector2i.ONE)
			if lo.x > hi.x or lo.y > hi.y:
				continue
		var center := origin.clamp(lo, hi)
		var distance := absi(center.x - origin.x) + absi(center.y - origin.y)
		if distance >= best_distance:
			continue
		# At most occupied.size() closer cells can be unavailable.
		var radius := occupied.size() if occupied.has(center) else 0
		for x in range(maxi(lo.x, center.x - radius), mini(hi.x, center.x + radius) + 1):
			for z in range(maxi(lo.y, center.y - radius), mini(hi.y, center.y + radius) + 1):
				var candidate := Vector2i(x, z)
				var d := absi(x - origin.x) + absi(z - origin.y)
				if d < best_distance and not occupied.has(candidate):
					best = candidate
					best_distance = d
	return best
