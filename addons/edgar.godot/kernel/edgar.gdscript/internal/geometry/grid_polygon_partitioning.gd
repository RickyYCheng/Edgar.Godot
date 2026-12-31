extends RefCounted

const _HopcroftKarp := preload("../graphs/hopcroft_karp.gd")
const _OrthogonalLineGrid2D := preload("orthogonal_line_grid_2d.gd")
const _RectangleGrid2D := preload("rectangle_grid_2d.gd")
const _UndirectedAdjacencyListGraph := preload("../graphs/undirected_adjacency_list_graph.gd")

## Resolve as many pairs of reflex vertices as possible with noncrossing
## diagonals, then extend each remaining horizontal ray to the first wall.
static func get_partitions(points: Array[Vector2i], outline: Array[_OrthogonalLineGrid2D]) -> Array[_RectangleGrid2D]:
	var reflex: Dictionary[Vector2i, Vector2i] = {}
	var xs: Array[int] = []
	for i in points.size():
		var p := points[i]
		if not xs.has(p.x):
			xs.append(p.x)
		var incoming := (p - points[i - 1]).sign()
		var outgoing := (points[(i + 1) % points.size()] - p).sign()
		if incoming.x * outgoing.y > incoming.y * outgoing.x:
			reflex[p] = incoming - outgoing
	xs.sort()
	var horizontal: Array[_OrthogonalLineGrid2D] = []
	var vertical: Array[_OrthogonalLineGrid2D] = []
	for p: Vector2i in reflex:
		for axis: Vector2i in [Vector2i.RIGHT, Vector2i(0, 1)]:
			if reflex[p] * axis != axis:
				continue
			var end := _ray(p, axis, outline)
			if reflex.has(end) and reflex[end] * axis == -axis:
				var diagonal := _OrthogonalLineGrid2D.new(p, end)
				if axis.x:
					horizontal.append(diagonal)
				else:
					vertical.append(diagonal)
	var conflicts: Array[Vector2i] = []
	for i in horizontal.size():
		for j in vertical.size():
			if horizontal[i].intersection(vertical[j]):
				conflicts.append(Vector2i(i, j + horizontal.size()))
	var cuts: Array[_OrthogonalLineGrid2D] = []
	var walls: Array[_OrthogonalLineGrid2D] = []
	for index in bipartite_independent_set(horizontal.size(), vertical.size(), conflicts):
		var diagonal: _OrthogonalLineGrid2D
		if index < horizontal.size():
			diagonal = horizontal[index]
			cuts.append(diagonal)
		else:
			diagonal = vertical[index - horizontal.size()]
			walls.append(diagonal)
		reflex.erase(diagonal.from)
		reflex.erase(diagonal.to)
	for p: Vector2i in reflex:
		var end := _ray(p, Vector2i(reflex[p].x, 0), outline + walls)
		cuts.append(_OrthogonalLineGrid2D.new(p, end))
	return _slabs(xs, outline, walls, cuts)

static func _ray(p: Vector2i, step: Vector2i, barriers: Array[_OrthogonalLineGrid2D]) -> Vector2i:
	var best := 9223372036854775807
	for edge in barriers:
		var point := Vector2i(edge.from.x, p.y) if step.x else Vector2i(p.x, edge.from.y)
		var length := (point.x - p.x) * step.x + (point.y - p.y) * step.y
		if length > 0 and length < best and edge.contains(point) >= 0:
			best = length
	return p + best * step

static func _slabs(xs: Array[int], outline: Array[_OrthogonalLineGrid2D],
		walls: Array[_OrthogonalLineGrid2D], cuts: Array[_OrthogonalLineGrid2D]) -> Array[_RectangleGrid2D]:
	var active: Dictionary[Vector2i, _RectangleGrid2D] = {}
	var result: Array[_RectangleGrid2D] = []
	for i in range(1, xs.size()):
		var ys: Array[int] = []
		for edge in outline:
			if mini(edge.from.x, edge.to.x) <= xs[i - 1] and maxi(edge.from.x, edge.to.x) >= xs[i]:
				ys.append(edge.from.y)
		for cut in cuts:
			if mini(cut.from.x, cut.to.x) <= xs[i - 1] and maxi(cut.from.x, cut.to.x) >= xs[i]:
				ys.append(cut.from.y)
				ys.append(cut.from.y)
		ys.sort()
		for j in range(0, ys.size(), 2):
			var span := Vector2i(ys[j], ys[j + 1])
			var blocked := false
			for wall in walls:
				if wall.from.x == xs[i - 1] and wall.from.y < span.y and wall.to.y > span.x:
					blocked = true
					break
			if not blocked and active.has(span) and active[span].b.x == xs[i - 1]:
				active[span].b.x = xs[i]
			else:
				active[span] = _RectangleGrid2D.new(Vector2i(xs[i - 1], span.x), Vector2i(xs[i], span.y))
				result.append(active[span])
	return result

static func bipartite_independent_set(left: int, right: int, edges: Array[Vector2i]) -> Array[int]:
	var cover := bipartite_vertex_cover(left, right, edges)
	var result: Array[int] = []
	for i in left + right:
		if not cover[0].has(i) and not cover[1].has(i):
			result.append(i)
	return result

static func bipartite_vertex_cover(left: int, right: int, edges: Array[Vector2i]) -> Array[Array]:
	var graph := _UndirectedAdjacencyListGraph.new()
	for i in left + right:
		graph.add_vertex(i)
	for edge in edges:
		graph.add_edge(edge.x, edge.y)
	var matches := _HopcroftKarp.new().match_from(graph, range(left))
	var mate: Dictionary[int, int] = {}
	for edge in matches:
		mate[edge.from] = edge.to
		mate[edge.to] = edge.from
	var visited: Dictionary[int, bool] = {}
	var stack: Array[int] = []
	for i in left:
		if not mate.has(i):
			stack.append(i)
	while not stack.is_empty():
		var u: int = stack.pop_back()
		visited[u] = true
		for v: int in graph.get_neighbors(u):
			if not visited.has(v) and mate.get(u, -1) != v:
				visited[v] = true
				if mate.has(v):
					stack.append(mate[v])
	var cover: Array[Array] = [[], []]
	for i in left + right:
		if i < left and not visited.has(i):
			cover[0].append(i)
		elif i >= left and visited.has(i):
			cover[1].append(i)
	return cover
