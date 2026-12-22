# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarGodotGenerator
extends RefCounted

const _INT_MIN := -2147483648
const _INT_MAX := 2147483647

var _generator: RefCounted
var _backend: StringName
var _nodes: Dictionary[String, Dictionary]
var _edges: Array[Dictionary]
var _layers: Array[Dictionary]
var _neighbors: Dictionary[String, Dictionary]


static func resource_valid(level: Resource) -> bool:
	return level != null and level.has_meta("is_edgar_graph") and _flag(level.get_meta("is_edgar_graph"))


static func from_resource(level: Resource, backend: StringName = &"") -> EdgarGodotGenerator:
	if not resource_valid(level) or not level.has_meta("nodes") or not level.has_meta("edges") \
			or not level.has_meta("layers") or not level.get_meta("layers") is Array:
		push_error("Edgar: invalid graph resource.")
		return null
	var proxy := EdgarGodot.get_proxy()
	var cache: Dictionary[String, Dictionary] = {}
	var layers: Array[Dictionary] = []
	for names in level.get_meta("layers"):
		if not (names is Array or names is PackedStringArray):
			push_error("Edgar: expected a list of template names per layer.")
			return null
		var layer: Dictionary[String, Dictionary] = {}
		for template in names:
			if not template is String or template.is_empty() or layer.has(template):
				push_error("Edgar: invalid or duplicate room template name.")
				return null
			if not cache.has(template):
				var link: Variant = proxy.call(&"get_lnk", template) if proxy else _scene_link(template)
				if not link is Dictionary or link.is_empty():
					continue
				cache[template] = link
			layer[template] = cache[template]
		layers.append(layer)
	return cons(level.get_meta("nodes"), level.get_meta("edges"), layers,
			level.get_meta("minimum_room_distance", 0),
			level.get_meta("room_template_repeat_mode_default", -1),
			level.get_meta("room_template_repeat_mode_override", -1), backend)


static func _scene_link(template: String) -> Dictionary:
	if template.begins_with("uid://"):
		var id := ResourceUID.text_to_id(template)
		if not ResourceUID.has_id(id):
			return {}
		template = ResourceUID.get_id_path(id)
	if not template.begins_with("res://") or template.contains("..") or template.get_extension() not in ["tscn", "scn"] \
			or not ResourceLoader.exists(template, "PackedScene"):
		return {}
	var scene := ResourceLoader.load(template, "PackedScene") as PackedScene
	if scene != null:
		var state := scene.get_state()
		for index in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"metadata/lnk":
				var link: Variant = state.get_node_property_value(0, index)
				return link if link is Dictionary else {}
	return {}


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
	if _generator == null:
		push_error("Edgar: uninitialized generator; use cons() or from_resource().")
		return
	var normalized: Variant = _seed(seed)
	if normalized != null:
		_generator.call(&"inject_seed", normalized)


func generate_layout() -> Dictionary:
	if _generator == null:
		push_error("Edgar: uninitialized generator; use cons() or from_resource().")
		return {}
	return _layout(_generator.call(&"generate_layout"))


func generate_layout_with_seed_injection(seed: Variant) -> Dictionary:
	if _generator == null:
		push_error("Edgar: uninitialized generator; use cons() or from_resource().")
		return {}
	var normalized: Variant = _seed(seed)
	if normalized == null:
		return {}
	return _layout(_generator.call(&"generate_layout_with_seed_injection", normalized))


static func _seed(value: Variant) -> Variant:
	# randi() supplies the same 32 bits as an unsigned integer.
	if not _integer_in(value, _INT_MIN, 0xffffffff):
		push_error("Edgar: expected a 32-bit integer seed.")
		return null
	return int(value) if value <= _INT_MAX else int(value) - 0x100000000


# Imported JSON uses floats for integers and the graph editor writes 0/1 for corridors.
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
		var layer: Variant = node.get("edgar_layer")
		var corridor: Variant = node.get("is_corridor_room")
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
