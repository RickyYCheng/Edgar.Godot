# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGodotGenerator
extends RefCounted

## Emitted once when an accepted search ends, including cancellation or failure.
## The report uses the same fields as step_generation().
signal generation_finished(report: Dictionary)

# An await belongs to one run. A public listener may immediately start another.
class _FrameRun:
	signal completed(layout: Dictionary)
	var tick: Callable
	var requester_id := 0

const SceneMetadata := preload("internal/scene_metadata.gd")
const _INT_MIN := -2147483648
const _INT_MAX := 2147483647

var _frame_run: _FrameRun
var _cancelled: Dictionary
var _generator: RefCounted
var _backend: StringName
var _nodes: Dictionary[String, Dictionary]
var _edges: Array[Dictionary]
var _layers: Array[Dictionary]
var _neighbors: Dictionary[String, Dictionary]


static func resource_valid(level: Resource) -> bool:
	if level == null:
		return false
	if level.has_method(&"get_edgar_graph_data"):
		return true
	var marker: Variant = level.get_meta("is_edgar_graph", false)
	return _flag(marker) and bool(marker)


# The kernel is also usable without the editor or graph format scripts.
# Standalone hosts can continue to supply a Resource with graph metadata.
static func _graph_data(level: Resource) -> Dictionary:
	if not resource_valid(level):
		return {}
	if level.has_method(&"get_edgar_graph_data"):
		var data: Variant = level.call(&"get_edgar_graph_data")
		if not data is Dictionary:
			return {}
		if not level.resource_path.is_empty() and data.get("nodes") is Dictionary:
			# File graphs historically generated in sorted room order. Keep
			# source order in the editor and insertion order for procedural graphs.
			data = data.duplicate()
			data.nodes = data.nodes.duplicate()
			data.nodes.sort()
		return data
	var data := {}
	for field in ["nodes", "edges", "layers", "minimum_room_distance", \
			"room_template_repeat_mode_default", "room_template_repeat_mode_override"]:
		if level.has_meta(field):
			data[field] = level.get_meta(field)
	return data


static func from_resource(level: Resource, backend: StringName = &"") -> EdgarGodotGenerator:
	var data := _graph_data(level)
	if not data.get("nodes") is Dictionary or not data.get("edges") is Array or not data.get("layers") is Array:
		push_error("Edgar: invalid graph resource.")
		return null
	var proxy := EdgarGodot.get_proxy()
	var cache: Dictionary[String, Dictionary] = {}
	var layers: Array[Dictionary] = []
	for names in data.layers:
		if not (names is Array or names is PackedStringArray):
			push_error("Edgar: expected a list of template names per layer.")
			return null
		var layer: Dictionary[String, Dictionary] = {}
		for template in names:
			if not template is String or template.is_empty() or layer.has(template):
				push_error("Edgar: invalid or duplicate room template name.")
				return null
			if not cache.has(template):
				var link: Variant = proxy.call(&"get_lnk", template) if proxy else SceneMetadata.get_lnk(template)
				if not link is Dictionary or link.is_empty():
					continue
				cache[template] = link
			layer[template] = cache[template]
		layers.append(layer)
	return cons(data.nodes, data.edges, layers,
			data.get("minimum_room_distance", 0),
			data.get("room_template_repeat_mode_default", -1),
			data.get("room_template_repeat_mode_override", -1), backend)


## The optional backend is an assertion about the installation, never a selector.
static func cons(nodes: Variant, edges: Variant, layers: Variant,
		minimum_room_distance: Variant = 0, room_template_repeat_mode_default: Variant = -1,
		room_template_repeat_mode_override: Variant = -1, backend: StringName = &"") -> EdgarGodotGenerator:
	if not _integer_in(minimum_room_distance, 0, _INT_MAX) \
			or not _integer_in(room_template_repeat_mode_default, -1, 2) \
			or not _integer_in(room_template_repeat_mode_override, -1, 2):
		push_error("Edgar: invalid minimum room distance or repeat mode.")
		return null
	var result := EdgarGodotGenerator.new()
	if not result._read_graph(nodes, edges, layers):
		push_error("Edgar: invalid nodes, connections or room templates.")
		return null
	if backend != &"" and backend != EdgarGodot.Binding.ID:
		push_error("Edgar: installed kernel '%s' cannot serve '%s'." % [EdgarGodot.Binding.ID, backend])
		return null
	var factory := EdgarGodot.Binding.factory()
	if not factory.is_valid():
		push_error("Edgar: installed kernel '%s' is missing, incompatible or not ready." % EdgarGodot.Binding.ID)
		return null
	var instance: Variant = factory.call(result._nodes, result._edges, result._layers,
			int(minimum_room_distance), int(room_template_repeat_mode_default), int(room_template_repeat_mode_override))
	if not instance is RefCounted or not instance.has_method(&"inject_seed") \
			or not instance.has_method(&"generate_layout") or not instance.has_method(&"generate_layout_with_seed_injection"):
		push_error("Edgar: backend cons() did not return a generator.")
		return null
	result._generator = instance
	result._backend = EdgarGodot.Binding.ID
	return result


## Fixed at construction. An uninitialized instance has no backend.
func get_backend() -> StringName:
	return _backend


func inject_seed(seed: Variant) -> void:
	if is_generating():
		return
	if _generator == null:
		push_error("Edgar: uninitialized generator; use cons() or from_resource().")
		return
	var normalized: Variant = _seed(seed)
	if normalized != null:
		_generator.call(&"inject_seed", normalized)


func generate_layout() -> Dictionary:
	return _generate(null)


func generate_layout_with_seed_injection(seed: Variant) -> Dictionary:
	var normalized: Variant = _seed(seed)
	return _generate(normalized) if normalized != null else {}


func _generate(seed: Variant) -> Dictionary:
	if _generator == null:
		push_error("Edgar: uninitialized generator. Use cons() or from_resource().")
		return {}
	if supports_stepping():
		if not begin_generation(seed):
			return {}
		var report := step_generation(_INT_MAX, 0)
		while not report.done:
			report = step_generation(_INT_MAX, 0)
		return report.layout

	var start := Time.get_ticks_msec()
	var layout := _layout(_generator.call(&"generate_layout") if seed == null else
		_generator.call(&"generate_layout_with_seed_injection", seed))
	var result := _failure("The synchronous kernel returned no layout.")
	result.elapsed_ms = Time.get_ticks_msec() - start
	if not layout.is_empty():
		result.merge({"layout": layout, "status": "success", "error": ""}, true)
	_finish_generation(result)
	return layout


## Drivers that predate incremental generation still support the synchronous API.
func supports_stepping() -> bool:
	return _generator != null and _generator.has_method(&"begin_generation") \
		and _generator.has_method(&"step_generation") and _generator.has_method(&"is_generating") \
		and _generator.has_method(&"cancel_generation")


func is_generating() -> bool:
	return supports_stepping() and _generator.call(&"is_generating")


## Start a new search. Omitting the seed continues the current random stream.
func begin_generation(seed: Variant = null) -> bool:
	if not supports_stepping() or is_generating():
		return false
	if seed != null:
		seed = _seed(seed)
		if seed == null:
			return false
	if not _generator.call(&"begin_generation", seed):
		return false
	_cancelled = {}
	return true


## Consume one cooperative slice. Only a successful terminal report has a layout.
## Zero milliseconds disables the time budget. A rejected budget consumes no work.
func step_generation(max_iterations: int = 64, max_milliseconds: int = 2) -> Dictionary:
	if not supports_stepping():
		return _failure("This kernel does not support incremental generation.")
	if not _cancelled.is_empty():
		var terminal := _cancelled
		_cancelled = {}
		return terminal
	var value: Variant = _generator.call(&"step_generation", max_iterations, max_milliseconds)
	if not value is Dictionary or not value.get("done") is bool or not value.get("status") is String \
			or not value.get("iterations") is int or not value.get("elapsed_ms") is int:
		_generator.call(&"cancel_generation")
		var failure := _failure("Invalid kernel progress report.")
		_finish_generation(failure)
		return failure
	var report: Dictionary = value
	if report.status == "success" and report.done:
		report.layout = _layout(report.get("layout"))
		if report.layout.is_empty():
			report.status = "error"
			report.error = "Invalid layout returned by the kernel."
	else:
		report.layout = {}
	if report.done and report.status != "idle":
		_finish_generation(report)
	return report


## With a requester, cancel only that object's scheduled frame run.
func cancel_generation(requester: Object = null) -> void:
	if requester and (not _frame_run or _frame_run.requester_id != requester.get_instance_id()):
		return
	if not is_generating():
		return
	_generator.call(&"cancel_generation")
	# Keep the terminal report readable for manual polling after this signal.
	_cancelled = _generator.call(&"step_generation", 1, 0)
	_finish_generation(_cancelled)


## Await one slice per SceneTree process frame. Cancelling disconnects immediately,
## so a new run cannot be advanced by the previous run's frame callback.
## Only the requester's instance ID is kept, so it can be freed during a search.
func generate_layout_async(seed: Variant = null, max_iterations: int = 64,
		max_milliseconds: int = 2, requester: Object = null) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if not tree or max_iterations < 1 or max_iterations > _INT_MAX \
			or max_milliseconds < 0 or max_milliseconds > _INT_MAX or not begin_generation(seed):
		return {}
	_frame_run = _FrameRun.new()
	if requester:
		_frame_run.requester_id = requester.get_instance_id()
		# An awaited GDScript function keeps its arguments in the suspended frame.
		requester = null
	_frame_run.tick = _advance_run.bind(_frame_run.get_instance_id(), max_iterations, max_milliseconds)
	tree.process_frame.connect(_frame_run.tick)
	# Keep a generator created in a temporary expression alive until completion.
	var owner := self
	return await owner._frame_run.completed


func _advance_run(id: int, max_iterations: int, max_milliseconds: int) -> void:
	# An earlier process_frame listener may cancel and start a new search
	# while Godot is still dispatching the old frame.
	if _frame_run and _frame_run.get_instance_id() == id:
		step_generation(max_iterations, max_milliseconds)


func _finish_generation(report: Dictionary) -> void:
	var run := _frame_run
	_frame_run = null
	if run:
		var tree := Engine.get_main_loop() as SceneTree
		if tree and tree.process_frame.is_connected(run.tick):
			tree.process_frame.disconnect(run.tick)
	if generation_finished.has_connections():
		generation_finished.emit(report.duplicate(true))
	if run:
		run.completed.emit(report.layout)


static func _failure(message: String) -> Dictionary:
	return {"done": true, "status": "error", "iterations": 0, "elapsed_ms": 0, "layout": {}, "error": message}


static func _seed(value: Variant) -> Variant:
	# randi() supplies the same 32 bits as an unsigned integer.
	if not _integer_in(value, _INT_MIN, 0xffffffff):
		push_error("Edgar: expected a 32-bit integer seed.")
		return null
	return int(value) if value <= _INT_MAX else int(value) - 0x100000000


# JSON uses floats for integers and the graph editor writes 0/1 for corridors.
static func _integer_in(value: Variant, low: int, high: int) -> bool:
	return (value is int or (value is float and is_finite(value) and value == floorf(value))) \
			and value >= low and value <= high


static func _flag(value: Variant) -> bool:
	return value is bool or _integer_in(value, 0, 1)


func _read_graph(nodes: Variant, edges: Variant, layers: Variant) -> bool:
	if not nodes is Dictionary or nodes.is_empty() or not edges is Array or not layers is Array:
		return false
	for source in layers:
		if not source is Dictionary:
			return false
		var layer: Dictionary[String, Dictionary] = {}
		for name in source:
			if not name is String or name.is_empty() or not source[name] is Dictionary:
				return false
			var link := _normalize_link(source[name])
			if link.is_empty():
				return false
			layer[name] = link
		_layers.append(layer)
	for name in nodes:
		if not name is String or name.is_empty() or not nodes[name] is Dictionary:
			return false
		var node: Dictionary = nodes[name]
		# Match the editor's defaults. Explicitly invalid values still fail.
		var layer: Variant = node.get("edgar_layer", 0)
		var corridor: Variant = node.get("is_corridor_room", false)
		var mode: Variant = node.get("repeat_mode", -1)
		if not _integer_in(layer, 0, _layers.size() - 1) or _layers[int(layer)].is_empty() \
				or not _flag(corridor) or not _flag(node.get("is_pivot", false)) or not _integer_in(mode, -1, 2):
			return false
		_nodes[name] = {"edgar_layer": int(layer), "is_corridor_room": bool(corridor), "repeat_mode": int(mode)}
		if node.has("is_pivot"):
			_nodes[name]["is_pivot"] = bool(node.is_pivot)
		_neighbors[name] = {}
	for edge in edges:
		if not edge is Dictionary or not edge.get("from_node") is String or not edge.get("to_node") is String:
			return false
		var a: String = edge.from_node
		var b: String = edge.to_node
		if not _nodes.has(a) or not _nodes.has(b) or a == b or _neighbors[a].has(b):
			return false
		_edges.append({"from_node": a, "to_node": b})
		_neighbors[a][b] = true
		_neighbors[b][a] = true
	return true


static func _grid_point(point: Variant) -> bool:
	return (point is Vector2 or point is Vector2i) and _integer_in(point.x, _INT_MIN, _INT_MAX) \
			and _integer_in(point.y, _INT_MIN, _INT_MAX) and Vector2(point).x == point.x and Vector2(point).y == point.y


static func _points(value: Variant) -> PackedVector2Array:
	var points := PackedVector2Array()
	if value is Array or value is PackedVector2Array:
		for point in value:
			if not _grid_point(point):
				return PackedVector2Array()
			points.append(Vector2(point))
	return points


static func _normalize_link(link: Dictionary) -> Dictionary:
	var boundary := _points(link.get("boundary"))
	if boundary.size() < 4 or not link.get("doors") is Array:
		return {}
	var doors: Array[PackedVector2Array] = []
	for line in link.doors:
		var door := _points(line)
		if door.size() < 2:
			return {}
		doors.append(door)
	var transforms: Variant = link.get("transformations", [0])
	if not (transforms is Array or transforms is PackedInt32Array or transforms is PackedInt64Array) or transforms.is_empty():
		return {}
	for transform in transforms:
		if not _integer_in(transform, 0, 7):
			return {}
	return {"boundary": boundary, "doors": doors, "transformations": PackedInt32Array(transforms)}


func _layout(value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("rooms") is Array or value.rooms.size() != _nodes.size():
		push_error("Edgar: backend returned no complete layout.")
		return {}
	var rooms: Array[Dictionary] = []
	var seen := {}
	for room in value.rooms:
		if not room is Dictionary or not _valid_room(room) or seen.has(room.room):
			push_error("Edgar: backend returned an incomplete or duplicate room.")
			return {}
		var outline := _points(room.get("outline"))
		if outline.size() < 4:
			push_error("Edgar: invalid room outline.")
			return {}
		seen[room.room] = true
		var normalized: Dictionary = room.duplicate()
		normalized.outline = Array(outline)
		rooms.append(normalized)
	var layout: Dictionary = value.duplicate()
	layout.rooms = rooms
	return layout


func _valid_room(room: Dictionary) -> bool:
	if not room.get("room") is String or not _nodes.has(room.room) \
			or not room.get("position") is Vector2 or not _grid_point(room.position) or not room.get("is_corridor") is bool \
			or not room.get("transformation") is int or not _integer_in(room.transformation, 0, 7) \
			or not room.get("template") is String or not room.get("doors") is Array:
		return false
	var node := _nodes[room.room]
	if not _layers[node.edgar_layer].has(room.template) or room.is_corridor != node.is_corridor_room:
		return false
	var missing := _neighbors[room.room].duplicate()
	for door in room.doors:
		if not door is Dictionary or not door.get("from_room") is String or door.from_room != room.room or not door.get("to_room") is String \
				or not missing.erase(door.to_room) or not door.get("door_line") is Dictionary \
				or not door.door_line.get("from") is Vector2 or not door.door_line.get("to") is Vector2 \
				or not _grid_point(door.door_line.from) or not _grid_point(door.door_line.to):
			return false
	return missing.is_empty()
