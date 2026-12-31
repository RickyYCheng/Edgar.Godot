extends RefCounted

const _BagOfEdgesGraph := preload("../graphs/bag_of_edges_graph.gd")
const _FixedConfigurationConstraint := preload("fixed_configuration_constraint.gd")
const _RoomDescriptionGrid2D := preload("room_description_grid_2d.gd")
const _RoomTemplateRepeatMode := preload("room_template_repeat_mode.gd")
const _UndirectedAdjacencyListGraph := preload("../graphs/undirected_adjacency_list_graph.gd")

var name := ""
var minimum_room_distance := 0
var clusters: Array[Array] = []
var constraints: Array[_FixedConfigurationConstraint] = []
var room_template_repeat_mode_default := _RoomTemplateRepeatMode.NO_REPEAT
var room_template_repeat_mode_override := _RoomTemplateRepeatMode.INHERIT
var error := ""

var _rooms: Dictionary[Variant, _RoomDescriptionGrid2D] = {}
var _graph := _UndirectedAdjacencyListGraph.new()

func add_room(room: Variant, description: _RoomDescriptionGrid2D) -> bool:
	if description == null or description.room_templates.is_empty() or not _graph.add_vertex(room):
		error = "Missing templates, null or duplicate room: %s" % [room]
		return false
	_rooms[room] = description
	error = ""
	return true

func add_connection(room1: Variant, room2: Variant) -> bool:
	if not _graph.add_edge(room1, room2):
		error = "Unknown rooms, self-loop or duplicate passage: %s -> %s" % [room1, room2]
		return false
	error = ""
	return true

func get_room_description(room: Variant) -> _RoomDescriptionGrid2D:
	return _rooms.get(room)

func get_graph_without_corridors() -> _UndirectedAdjacencyListGraph:
	return get_graph(true)

func get_graph(without_corridors: bool = false, directed: bool = false) -> _UndirectedAdjacencyListGraph:
	error = ""
	var graph := _BagOfEdgesGraph.new() if directed else _UndirectedAdjacencyListGraph.new()
	for id: Variant in _rooms:
		if not without_corridors or not _rooms[id].is_corridor:
			graph.add_vertex(id)
	for id: Variant in _rooms:
		if not _rooms[id].is_corridor:
			continue
		var ends := _graph.get_neighbors(id)
		if ends.size() != 2 or _rooms[ends[0]].is_corridor or _rooms[ends[1]].is_corridor:
			error = "Corridor %s needs exactly two non-corridor neighbors." % [id]
			return null
		if not without_corridors:
			continue
		if directed:
			var incoming := 0
			for edge in _graph.edges:
				if is_same(edge.to, id):
					incoming += 1
					if is_same(edge.from, ends[1]):
						ends.reverse()
			if incoming != 1:
				error = "Directed corridors must have one entrance and one exit."
				return null
		if not graph.add_edge(ends[0], ends[1]):
			error = "Multiple passages between the same rooms."
			return null
	for edge in _graph.edges:
		if graph.has_vertex(edge.from) and graph.has_vertex(edge.to) and not graph.add_edge(edge.from, edge.to):
			error = "A direct passage duplicates a corridor."
			return null
	return graph
