extends RefCounted

const _BagOfEdgesGraph := preload("bag_of_edges_graph.gd")
const _EdgarEdge := preload("edge.gd")
const _UndirectedAdjacencyListGraph := preload("undirected_adjacency_list_graph.gd")

## Input vertices use original IDs. Queries on the graph use dense aliases.
var vertices: Array:
	get: return _graph.vertices
var edges: Array[_EdgarEdge]:
	get: return _graph.edges
var vertices_count: int:
	get: return _graph.vertices_count
var is_directed: bool:
	get: return _graph.is_directed

var _graph: _UndirectedAdjacencyListGraph
var _aliases: Dictionary[Variant, int] = {}
var _original: Array = []

func _init(source: _UndirectedAdjacencyListGraph = null) -> void:
	_graph = _BagOfEdgesGraph.new() if source and source.is_directed else _UndirectedAdjacencyListGraph.new()
	if source:
		for vertex: Variant in source.vertices:
			add_vertex(vertex)
		for edge in source.edges:
			add_edge(edge.from, edge.to)

func add_vertex(vertex: Variant) -> bool:
	if vertex == null or _aliases.has(vertex):
		return false
	var index := _original.size()
	_original.append(vertex)
	_aliases[vertex] = index
	return _graph.add_vertex(index)

func add_edge(from: Variant, to: Variant) -> bool:
	return _graph.add_edge(get_vertex_alias(from), get_vertex_alias(to))

func get_vertex_alias(vertex: Variant) -> int:
	return _aliases.get(vertex, -1)

func get_original_vertex(alias: int) -> Variant:
	return _original[alias] if alias >= 0 and alias < _original.size() else null

func get_neighbors(alias: int) -> Array:
	return _graph.get_neighbors(alias)

func has_edge(from: int, to: int) -> bool:
	return _graph.has_edge(from, to)
