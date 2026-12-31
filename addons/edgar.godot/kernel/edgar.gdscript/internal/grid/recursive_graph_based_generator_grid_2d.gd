extends "graph_based_generator_grid_2d.gd"

const _ConfigurationGrid2D := preload("../solver/configuration_grid_2d.gd")
const _FixedConfigurationConstraint := preload("fixed_configuration_constraint.gd")
const _GraphBasedGeneratorGrid2D := preload("graph_based_generator_grid_2d.gd")
const _PolygonGrid2D := preload("../geometry/polygon_grid_2d.gd")
const _RoomDescriptionGrid2D := preload("room_description_grid_2d.gd")
const _RoomTemplateGrid2D := preload("room_template_grid_2d.gd")
const _RoomTemplateInstanceGrid2D := preload("../spaces/room_template_instance_grid_2d.gd")
const _SimpleDoorModeGrid2D := preload("../doors/simple_door_mode_grid_2d.gd")

## Cluster boundaries reserve space for the next cluster with the same
## 140 x 140 placeholder as Edgar.Aot. Placeholders never reach the result.
var _reserve := _RoomTemplateGrid2D.new(_PolygonGrid2D.get_square(140), _SimpleDoorModeGrid2D.new(1, 20), "Cluster boundary")
var _membership: Dictionary[Variant, int] = {}
var _inner_start: int

var _inner: _GraphBasedGeneratorGrid2D
var _initial: Dictionary
var _visible: Dictionary
var _parents: Array[Dictionary] = []
var _backtracking := false

func _make_chains() -> Array[_EdgarChain]:
	var result: Array[_EdgarChain] = []
	_membership.clear()
	for i in _level.clusters.size():
		var nodes := _level.clusters[i]
		if nodes.is_empty():
			_data.error = "Clusters cannot be empty."
			return []
		for node: Variant in nodes:
			if not _data.graph.has_vertex(node) or _membership.has(node):
				_data.error = "Cluster contains an unknown or duplicate room."
				return []
			_membership[node] = i
		result.append(_EdgarChain.new(nodes, i))
	if _membership.size() != _data.graph.vertices_count:
		_data.error = "Clusters must partition all rooms."
		return []
	var attached: Dictionary = {}
	for edge in _data.graph.edges:
		var first := _membership[edge.from]
		var second := _membership[edge.to]
		if first == second:
			continue
		if not _data.collapsed.has_vertex(edge.from) or not _data.collapsed.has_vertex(edge.to):
			_data.error = "Corridors and their endpoints must belong to the same cluster."
			return []
		attached[maxi(first,second)] = true
	for i in range(1, result.size()):
		if not attached.has(i):
			_data.error = "Each cluster after the first must attach to an earlier one."
			return []
	return result

func _inner_cancelled() -> bool:
	return _stopped() or _elapsed_usec() - _inner_start > 3500000

func _advance() -> void:
	if _backtracking:
		_perturbed(_parents.pop_back())
		_backtracking = not _parents.is_empty()
		return
	if not _inner:
		_start_cluster(_data.fixed if _parents.is_empty() else _initial, _parents.size())
		return

	# Charge inner work to the slice, but only publish outer perturbations.
	var before := _inner.iterations_count
	var report := _inner.step(1, 1 if _deadline else 0)
	_remaining -= _inner.iterations_count - before
	if not report.done or _stopped():
		return
	if not report.layout:
		if _parents.is_empty() and report.status != "cancelled":
			_stop(report.status, _inner.error)
		_inner = null
		_backtracking = not _parents.is_empty()
		return
	_inner = null
	_complete_cluster(report.layout)

func _start_cluster(initial: Dictionary, depth: int) -> void:
	var inner_level := _LevelDescriptionGrid2D.new()
	inner_level.minimum_room_distance = _level.minimum_room_distance
	inner_level.room_template_repeat_mode_default = _level.room_template_repeat_mode_default
	inner_level.room_template_repeat_mode_override = _level.room_template_repeat_mode_override
	var included: Dictionary = {}
	var boundary := _RoomDescriptionGrid2D.new(false, [_reserve])
	for id: Variant in _data.graph.vertices:
		var cluster := _membership[id]
		if cluster > depth and not _data.graph.get_neighbors(id).any(func(n: Variant) -> bool: return _membership[n] <= depth):
			continue
		included[id] = true
		inner_level.add_room(id, boundary if cluster > depth else _level.get_room_description(id))
		if cluster == depth:
			for constraint in _level.constraints:
				if is_same(constraint.room, id):
					inner_level.constraints.append(constraint)
		elif initial.has(id) and (cluster < depth or initial[id].room_shape.room_template == _reserve):
			var placed: _ConfigurationGrid2D = initial[id]
			var template := placed.room_shape.room_template
			var operation: int = _data.operations.get(id, placed.room_shape.transformations[0])
			var offset := placed.position - template.outline.transform(operation).bounding_rectangle.a
			inner_level.constraints.append(_FixedConfigurationConstraint.new(id, template, offset, operation))
	for edge in _data.graph.edges:
		if included.has(edge.from) and included.has(edge.to):
			inner_level.add_connection(edge.from, edge.to)
	_visible = {}
	for id: Variant in initial:
		if _membership[id] < depth:
			_visible[id] = initial[id]
	_inner = _GraphBasedGeneratorGrid2D.new(inner_level)
	_inner.inject_random_generator(_rng)
	_inner.set_cancellation_token(_inner_cancelled)
	_inner_start = _elapsed_usec()
	_inner.begin_generation()
	_perturbed(_visible)

func _complete_cluster(solved: _LayoutGrid2D) -> void:
	var next: Dictionary = {}
	for room in solved.rooms:
		var shape: _RoomTemplateInstanceGrid2D
		if room.room_template == _reserve:
			shape = _RoomTemplateInstanceGrid2D.new(_reserve, room.outline, _reserve.doors.get_doors(room.outline), [0])
		else:
			for actual: _RoomTemplateInstanceGrid2D in _data.shapes[room.room]:
				if actual.room_template == room.room_template and actual.transformations.has(room.transformation):
					shape = actual
					break
		if not shape:
			_stop("error", "Inner generator returned an unknown shape.")
			return
		next[room.room] = _ConfigurationGrid2D.new(room.room, shape, room.position + room.outline.bounding_rectangle.a)
	if _parents.size() + 1 == _chains.size():
		_finish(next)
	else:
		_parents.append(_visible)
		_initial = next

func _release() -> void:
	if _inner:
		_inner.cancel_generation()
		_inner = null
	_parents.clear()
	_membership.clear()
	_visible = {}
	_initial = {}
	_backtracking = false
	super()
