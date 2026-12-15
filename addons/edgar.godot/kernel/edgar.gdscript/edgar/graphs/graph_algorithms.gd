class_name GraphAlgorithms
extends RefCounted

static func order_nodes_by_dfs_distance(graph: UndirectedAdjacencyListGraph, starts: Array, nodes: Variant = null) -> Array:
	var allowed: Array = graph.vertices if nodes == null else nodes
	var result := starts.duplicate()
	var i := 0
	while i < result.size():
		for neighbor: Variant in graph.get_neighbors(result[i]):
			if allowed.has(neighbor) and not result.has(neighbor):
				result.append(neighbor)
		i += 1
	return result

static func get_induced_subgraph(graph: UndirectedAdjacencyListGraph, nodes: Array) -> UndirectedAdjacencyListGraph:
	var result := BagOfEdgesGraph.new() if graph.is_directed else UndirectedAdjacencyListGraph.new()
	for node: Variant in nodes:
		if graph.has_vertex(node):
			result.add_vertex(node)
	for edge in graph.edges:
		if result.has_vertex(edge.from) and result.has_vertex(edge.to):
			result.add_edge(edge.from, edge.to)
	return result

static func get_shortest_path(graph: UndirectedAdjacencyListGraph, start: Variant, goal: Variant) -> Array:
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

static func get_shortest_multi_path(graph: UndirectedAdjacencyListGraph, starts: Array) -> Array:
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

static func find_bridges(graph: UndirectedAdjacencyListGraph) -> Array[EdgarEdge]:
	var result: Array[EdgarEdge] = []
	for block in get_blocks(graph):
		if block.size() == 1:
			result.append(block[0])
	return result

## DFS postorder. The last edge of each block is its entering tree edge.
static func get_blocks(graph: UndirectedAdjacencyListGraph) -> Array[Array]:
	var blocks: Array[Array] = []
	var order: Dictionary = {}
	for node: Variant in graph.vertices:
		if not order.has(node):
			_visit(graph, node, null, order, {}, [], blocks)
	return blocks

static func _visit(graph: UndirectedAdjacencyListGraph, node: Variant, parent: Variant,
		order: Dictionary, low: Dictionary, stack: Array[EdgarEdge], blocks: Array[Array]) -> void:
	order[node] = order.size()
	low[node] = order[node]
	for next: Variant in graph.get_neighbors(node):
		if is_same(next, parent):
			continue
		if order.has(next):
			if order[next] < order[node]:
				stack.append(EdgarEdge.new(node, next))
				low[node] = mini(low[node], order[next])
			continue
		var edge := EdgarEdge.new(node, next)
		stack.append(edge)
		_visit(graph, next, node, order, low, stack, blocks)
		low[node] = mini(low[node], low[next])
		if low[next] >= order[node]:
			var block: Array[EdgarEdge] = []
			while stack.back() != edge:
				block.append(stack.pop_back())
			block.append(stack.pop_back())
			blocks.append(block)
