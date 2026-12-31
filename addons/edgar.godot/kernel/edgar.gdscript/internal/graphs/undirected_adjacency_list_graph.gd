extends RefCounted

const _EdgarEdge := preload("edge.gd")

var is_directed := false
var vertices: Array:
	get: return _adjacency.keys()
var vertices_count: int:
	get: return _adjacency.size()
var edges: Array[_EdgarEdge] = []
var _adjacency: Dictionary[Variant, Array] = {}
var _outgoing: Dictionary[Variant, Dictionary] = {}

func add_vertex(vertex: Variant) -> bool:
	if vertex == null or _adjacency.has(vertex):
		return false
	_adjacency[vertex] = []
	_outgoing[vertex] = {}
	return true

func add_vertices_range(start: int, count: int) -> bool:
	if count < 0:
		return false
	for i in range(start, start + count):
		if has_vertex(i):
			return false
	for i in range(start, start + count):
		add_vertex(i)
	return true

func add_edge(from: Variant, to: Variant) -> bool:
	if not has_vertex(from) or not has_vertex(to) or is_same(from, to) or has_edge(from, to):
		return false
	edges.append(_EdgarEdge.new(from, to))
	_outgoing[from][to] = true
	if not _adjacency[from].has(to):
		_adjacency[from].append(to)
		_adjacency[to].append(from)
	if not is_directed:
		_outgoing[to][from] = true
	return true

func get_neighbors(vertex: Variant) -> Array:
	return _adjacency[vertex].duplicate() if _adjacency.has(vertex) else []

func has_vertex(vertex: Variant) -> bool:
	return _adjacency.has(vertex)

func has_edge(from: Variant, to: Variant) -> bool:
	return _outgoing.has(from) and _outgoing[from].has(to)
