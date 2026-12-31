extends RefCounted

const ChainDecompositionConfiguration := preload("chain_decomposition_configuration.gd")
const EdgarChain := preload("chain.gd")
const GraphAlgorithms := preload("../graphs/graph_algorithms.gd")
const GraphUtils := preload("../graphs/graph_utils.gd")
const UndirectedAdjacencyListGraph := preload("../graphs/undirected_adjacency_list_graph.gd")

var error := ""
var _settings: ChainDecompositionConfiguration
var _graph: UndirectedAdjacencyListGraph
var _covered: Dictionary[Variant, int] = {}
var _faces: Array[Array] = []

func _init(settings: ChainDecompositionConfiguration = null) -> void:
	_settings = settings if settings else ChainDecompositionConfiguration.new()

func get_chains(graph: UndirectedAdjacencyListGraph, anchors: Array = []) -> Array[EdgarChain]:
	error = ""
	_graph = graph
	_covered.clear()
	if not GraphUtils.is_graph_connected(graph) or not graph.vertices_count or _settings.max_tree_size <= 0:
		error = "Expected a nonempty connected graph and positive tree size."
		return []
	_faces.clear()
	if graph.edges.size() != graph.vertices_count - 1:
		var utils := GraphUtils.new()
		_faces = utils.get_planar_faces(graph)
		if not utils.error.is_empty():
			error = utils.error
			return []
		if not _faces.is_empty():
			_faces.pop_back()
	var chains: Array[EdgarChain] = []
	var first: Array = []
	var face := true
	if not anchors.is_empty():
		first = GraphAlgorithms.get_shortest_multi_path(graph, anchors)
		if first.is_empty():
			first = anchors.duplicate()
		first = GraphAlgorithms.order_nodes_by_dfs_distance(graph, first)
	elif not _faces.is_empty():
		first = _choose_cycle()
	else:
		face = false
		for node: Variant in graph.vertices:
			if graph.get_neighbors(node).size() <= 1:
				first = _tree([node])
				break
	while not first.is_empty():
		for node: Variant in first:
			_covered[node] = chains.size()
		chains.append(EdgarChain.new(first, chains.size(), face))
		if _covered.size() == graph.vertices_count:
			return chains
		first = _choose_cycle()
		face = not first.is_empty()
		if not face:
			first = _choose_tree()
	error = "Cannot extend chain decomposition."
	return []

func _choose_cycle() -> Array:
	var best: Array = []
	for face in _faces:
		var available: Array = []
		var adjacent := _covered.is_empty()
		for id: Variant in face:
			if not _covered.has(id):
				available.append(id)
				if _graph.get_neighbors(id).any(func(key: Variant) -> bool: return _covered.has(key)):
					adjacent = true
		if not adjacent or available.is_empty():
			continue
		if best.is_empty() or (available.size() < best.size() if _settings.prefer_small_cycles else available.size() > best.size()):
			best = available
	if _covered.is_empty() or best.is_empty():
		return best
	var result: Array = []
	while not best.is_empty():
		var selected := 0
		var rank := 2147483647
		for i in best.size():
			for neighbor: Variant in _graph.get_neighbors(best[i]):
				var value := -1 if _covered.has(neighbor) else result.find(neighbor)
				if (value >= 0 or _covered.has(neighbor)) and value < rank:
					rank = value
					selected = i
		result.append(best.pop_at(selected))
	return result

func _tree(starts: Array) -> Array:
	var nodes := starts.slice(0, _settings.max_tree_size)
	var queue := nodes.duplicate()
	while not queue.is_empty() and nodes.size() < _settings.max_tree_size:
		var node: Variant = queue.pop_front() if _settings.tree_component_strategy == ChainDecompositionConfiguration.TreeComponentStrategy.BREADTH_FIRST else queue.pop_back()
		if _faces.any(func(face: Array) -> bool: return face.has(node)):
			continue
		for neighbor: Variant in _graph.get_neighbors(node):
			if not _covered.has(neighbor) and not nodes.has(neighbor):
				nodes.append(neighbor)
				queue.append(neighbor)
				if nodes.size() >= _settings.max_tree_size:
					break
	return nodes

func _choose_tree() -> Array:
	var candidates: Array[EdgarChain] = []
	var seen: Dictionary = {}
	for id: Variant in _covered:
		var starts: Array = []
		for neighbor: Variant in _graph.get_neighbors(id):
			if not _covered.has(neighbor) and not seen.has(neighbor):
				starts.append(neighbor)
		while not starts.is_empty():
			var tree := _tree(starts if _settings.start_tree_with_multiple_vertices else [starts[0]])
			for node: Variant in tree:
				seen[node] = true
				starts.erase(node)
			candidates.append(EdgarChain.new(tree, _covered[id]))
	candidates.sort_custom(func(a: EdgarChain, b: EdgarChain) -> bool:
		return a.number < b.number if a.number != b.number else a.nodes.size() > b.nodes.size())
	var result: Array = []
	for candidate in candidates:
		if result.size() + candidate.nodes.size() <= _settings.max_tree_size:
			result.append_array(candidate.nodes)
		if not _settings.merge_small_chains:
			break
	return result
