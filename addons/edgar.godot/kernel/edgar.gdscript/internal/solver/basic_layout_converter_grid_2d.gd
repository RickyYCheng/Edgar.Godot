extends RefCounted

const _ConfigurationGrid2D := preload("configuration_grid_2d.gd")
const _EdgarEdge := preload("../graphs/edge.gd")
const _LayoutDoorGrid2D := preload("../grid/layout_door_grid_2d.gd")
const _LayoutGrid2D := preload("../grid/layout_grid_2d.gd")
const _LayoutRoomGrid2D := preload("../grid/layout_room_grid_2d.gd")
const _LevelGeometryData := preload("level_geometry_data.gd")
const _OrthogonalLineGrid2D := preload("../geometry/orthogonal_line_grid_2d.gd")

const _Doors := preload("door_choices.gd")

var _data: _LevelGeometryData
var _rng: RandomNumberGenerator
var error := ""

func _init(data: _LevelGeometryData, rng: RandomNumberGenerator) -> void:
	_data = data
	_rng = rng

class _Build:
	var layout: Dictionary
	var vertices: Array
	var rooms: Dictionary[Variant, _LayoutRoomGrid2D] = {}
	var used: Dictionary[Variant, _Doors._Choice] = {}
	var vertex := 0
	var edge := 0
	var result := _LayoutGrid2D.new()

func _begin(layout: Dictionary, add_doors := true) -> _Build:
	error = ""
	var job := _Build.new()
	job.layout = layout
	job.vertices = _data.graph.vertices
	if not add_doors:
		job.edge = _data.graph.edges.size()
	return job

func _advance(job: _Build) -> bool:
	if job.vertex < job.vertices.size():
		var id: Variant = job.vertices[job.vertex]
		job.vertex += 1
		if job.layout.has(id):
			_add_room(job, id)
	elif job.edge < _data.graph.edges.size():
		var edge := _data.graph.edges[job.edge]
		job.edge += 1
		if job.layout.has(edge.from) and job.layout.has(edge.to):
			_connect_rooms(job, edge)
			if not error.is_empty():
				job.result = null
				return true
	return job.vertex == job.vertices.size() and job.edge == _data.graph.edges.size()

func convert(layout: Dictionary, add_doors: bool = true) -> _LayoutGrid2D:
	var job := _begin(layout, add_doors)
	while not _advance(job):
		pass
	return job.result

func _add_room(job: _Build, id: Variant) -> void:
	var placement: _ConfigurationGrid2D = job.layout[id]
	var shape := placement.room_shape
	var operation: int
	if _data.operations.has(id):
		operation = _data.operations[id]
	else:
		operation = shape.transformations[_rng.randi_range(0, shape.transformations.size() - 1)]
	var outline := shape.room_template.outline.transform(operation)
	var position := placement.position - outline.bounding_rectangle.a
	var description := _data.level.get_room_description(id)
	var room := _LayoutRoomGrid2D.new(id, outline, position, description.is_corridor, shape.room_template, description, operation)
	job.rooms[id] = room
	job.result.rooms.append(room)

func _connect_rooms(job: _Build, edge: _EdgarEdge) -> void:
	var reverse := job.rooms[edge.to].is_corridor
	var a: Variant = edge.to if reverse else edge.from
	var b: Variant = edge.from if reverse else edge.to
	var choices := _Doors.available(_data.spaces, job.layout[a], job.layout[b], reverse)
	if job.rooms[a].is_corridor:
		var ends := _data.graph.get_neighbors(a)
		var other: Variant = ends[1] if is_same(ends[0], b) else ends[0]
		if job.used.has(a):
			choices = _Doors.with_exit(choices, [job.used[a]])
		elif job.layout.has(other):
			choices = _Doors.with_exit(choices, _Doors.available(_data.spaces, job.layout[a], job.layout[other]))
	var selected := _Doors.choose(choices, _rng, reverse)
	if not selected:
		error = "Cannot reconstruct a legal door pair."
		return
	if job.rooms[a].is_corridor:
		job.used[a] = selected
	_add_pair(job.layout[a], selected, job.rooms[a], job.rooms[b])

static func _add_pair(a: _ConfigurationGrid2D, choice: _Doors._Choice,
		first: _LayoutRoomGrid2D, second: _LayoutRoomGrid2D) -> void:
	var left := choice.entry
	var right := choice.exit
	var point := left.line.get_nth_point(choice.low) + a.position
	var span := _OrthogonalLineGrid2D.new(point, point + left.line.get_direction_vector() * left.length, left.line.get_direction())
	first.doors.append(_LayoutDoorGrid2D.new(first.room, second.room, span.translated(-first.position), left.door_socket, left.type))
	second.doors.append(_LayoutDoorGrid2D.new(second.room, first.room, span.switch_orientation().translated(-second.position), right.door_socket, right.type))
