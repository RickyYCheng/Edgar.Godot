extends RefCounted

const _BipartiteCheck := preload("bipartite_check.gd")
const _EdgarEdge := preload("edge.gd")
const _UndirectedAdjacencyListGraph := preload("undirected_adjacency_list_graph.gd")

var _graph: _UndirectedAdjacencyListGraph
var _left: Array
var _mate: Dictionary = {}
var _depth: Dictionary[Variant, int] = {}
var _distance: int

func get_maximum_matching(graph: _UndirectedAdjacencyListGraph) -> Array[_EdgarEdge]:
	var check := _BipartiteCheck.new()
	if not check.is_bipartite(graph):
		return []
	return match_from(graph, check.parts[0])

func match_from(graph: _UndirectedAdjacencyListGraph, left: Array) -> Array[_EdgarEdge]:
	_graph = graph
	_left = left
	_mate.clear()
	while _layers():
		for u: Variant in left:
			if not _mate.has(u):
				_augment(u)
	var result: Array[_EdgarEdge] = []
	for u: Variant in left:
		if _mate.has(u):
			result.append(_EdgarEdge.new(u, _mate[u]))
	return result

func _layers() -> bool:
	_depth.clear()
	var queue: Array = []
	for u: Variant in _left:
		if not _mate.has(u):
			queue.append(u)
			_depth[u] = 0
	_distance = _graph.vertices_count + 1
	var i := 0
	while i < queue.size():
		var u: Variant = queue[i]
		i += 1
		if _depth[u] >= _distance:
			continue
		for v: Variant in _graph.get_neighbors(u):
			if not _mate.has(v):
				_distance = _depth[u] + 1
			elif not _depth.has(_mate[v]):
				_depth[_mate[v]] = _depth[u] + 1
				queue.append(_mate[v])
	return _distance <= _graph.vertices_count

func _augment(u: Variant) -> bool:
	for v: Variant in _graph.get_neighbors(u):
		if _mate.has(v):
			var other: Variant = _mate[v]
			if _depth.get(other, -1) != _depth[u] + 1 or not _augment(other):
				continue
		elif _depth[u] + 1 != _distance:
			continue
		_mate[u] = v
		_mate[v] = u
		return true
	_depth.erase(u)
	return false
