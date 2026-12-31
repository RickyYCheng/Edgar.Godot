extends RefCounted

const _BagOfEdgesGraph := preload("bag_of_edges_graph.gd")
const _EdgarEdge := preload("edge.gd")
const _UndirectedAdjacencyListGraph := preload("undirected_adjacency_list_graph.gd")

static func order_nodes_by_dfs_distance(graph: _UndirectedAdjacencyListGraph, starts: Array, nodes: Variant = null) -> Array:
	var remaining := {}
	for id: Variant in (graph.vertices if nodes == null else nodes):
		remaining[id] = true
	var result := starts.duplicate()
	for id: Variant in starts:
		remaining.erase(id)
	var i := 0
	while i < result.size():
		for neighbor: Variant in graph.get_neighbors(result[i]):
			if remaining.erase(neighbor):
				result.append(neighbor)
		i += 1
	return result

static func get_induced_subgraph(graph: _UndirectedAdjacencyListGraph, nodes: Array) -> _UndirectedAdjacencyListGraph:
	var result := _BagOfEdgesGraph.new() if graph.is_directed else _UndirectedAdjacencyListGraph.new()
	for node: Variant in nodes:
		if graph.has_vertex(node):
			result.add_vertex(node)
	for edge in graph.edges:
		if result.has_vertex(edge.from) and result.has_vertex(edge.to):
			result.add_edge(edge.from, edge.to)
	return result

static func get_shortest_path(graph: _UndirectedAdjacencyListGraph, start: Variant, goal: Variant) -> Array:
	var queue: Array = start.duplicate() if start is Array else [start]
	var previous: Dictionary = {}
	for id: Variant in queue:
		previous[id] = null
	var i := 0
	while i < queue.size() and not previous.has(goal):
		var node: Variant = queue[i]
		for neighbor: Variant in graph.get_neighbors(node):
			if not previous.has(neighbor):
				previous[neighbor] = node
				queue.append(neighbor)
		i += 1
	if not previous.has(goal):
		return []
	var result: Array = []
	while goal != null:
		result.append(goal)
		goal = previous[goal]
	result.reverse()
	return result

static func get_shortest_multi_path(graph: _UndirectedAdjacencyListGraph, starts: Array) -> Array:
	if starts.is_empty() or starts.size() > 3:
		return []
	if starts.size() == 1:
		return starts.duplicate()
	if starts.size() == 2:
		return get_shortest_path(graph, starts[0], starts[1])
	var best: Array = []
	for middle: Variant in graph.vertices:
		var joint: Array = []
		for id: Variant in starts:
			var path := get_shortest_path(graph, id, middle)
			if path.is_empty():
				return []
			for vertex: Variant in path:
				if not joint.has(vertex):
					joint.append(vertex)
		if best.is_empty() or joint.size() < best.size():
			best = joint
	return best

static func find_bridges(graph: _UndirectedAdjacencyListGraph) -> Array[_EdgarEdge]:
	var result: Array[_EdgarEdge] = []
	for block in get_blocks(graph):
		if block.size() == 1:
			result.append(block[0])
	return result

class _Visit:
	var node: Variant
	var neighbors: Array
	var entering: _EdgarEdge
	var next := 0

	func _init(graph: _UndirectedAdjacencyListGraph, id: Variant, edge: _EdgarEdge = null) -> void:
		node = id
		neighbors = graph.get_neighbors(id)
		entering = edge


## DFS postorder. The last edge of each block is its entering tree edge.
## Keep the active path on the heap for levels deeper than the script call stack.
static func get_blocks(graph: _UndirectedAdjacencyListGraph) -> Array[Array]:
	var blocks: Array[Array] = []
	var order: Dictionary[Variant, int] = {}
	var low: Dictionary[Variant, int] = {}
	var edges: Array[_EdgarEdge] = []
	var path: Array[_Visit] = []
	for root: Variant in graph.vertices:
		if order.has(root):
			continue
		order[root] = order.size()
		low[root] = order[root]
		path.append(_Visit.new(graph, root))
		while not path.is_empty():
			var frame := path[-1]
			var node: Variant = frame.node
			if frame.next < frame.neighbors.size():
				var next: Variant = frame.neighbors[frame.next]
				frame.next += 1
				if frame.entering and is_same(next, frame.entering.from):
					continue
				if not order.has(next):
					order[next] = order.size()
					low[next] = order[next]
					var edge := _EdgarEdge.new(node, next)
					edges.append(edge)
					path.append(_Visit.new(graph, next, edge))
				elif order[next] < order[node]:
					edges.append(_EdgarEdge.new(node, next))
					low[node] = mini(low[node], order[next])
				continue
			path.pop_back()
			if not frame.entering:
				continue
			var parent: Variant = frame.entering.from
			low[parent] = mini(low[parent], low[node])
			if low[node] >= order[parent]:
				var block: Array[_EdgarEdge] = []
				while edges.back() != frame.entering:
					block.append(edges.pop_back())
				block.append(edges.pop_back())
				blocks.append(block)
	return blocks
