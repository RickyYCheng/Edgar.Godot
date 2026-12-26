# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

## One edit history per open graph. History owns the state, never the view.
## Changed records are replaced so untouched rooms and templates can be shared
## across steps without exposing the history to mutable Resource metadata.
class State:
	var data: Dictionary


const CorridorProjection := preload("corridor_projection.gd")
const DEFAULTS := {
	"nodes": {}, "edges": [], "layers": [], "layer_names": [],
	"minimum_room_distance": 0,
	"room_template_repeat_mode_default": 2,
	"room_template_repeat_mode_override": -1,
}

var history := UndoRedo.new()
# Reimport can strip the old resource's path before the editor switches instances.
var path: String
var data: Dictionary:
	get:
		return _state.data

var _state := State.new()
var _saved: Dictionary
var _source_text := ""


func _init(resource: Resource) -> void:
	history.max_steps = 100
	_saved = _read(resource)
	_state.data = _saved
	path = resource.resource_path
	if path.ends_with(".edgar-graph") and FileAccess.file_exists(path):
		# Edit in file order, even when Godot loaded a sorted .tres dictionary.
		_source_text = FileAccess.get_file_as_string(path)
		var source: Variant = JSON.parse_string(_source_text)
		if source is Dictionary and source.get("nodes") is Dictionary:
			_saved.nodes = _ordered_nodes(source.nodes)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		history.set_block_signals(true)
		history.free()


static func _read(resource: Resource) -> Dictionary:
	var result := {}
	for key in DEFAULTS:
		result[key] = resource.get_meta(key, DEFAULTS[key])
	result = result.duplicate(true)
	for edge in result.edges:
		edge.from_node = String(edge.from_node)
		edge.to_node = String(edge.to_node)
	while result.layer_names.size() < maxi(1, result.layers.size()):
		result.layer_names.append("Layer %d" % (result.layer_names.size() + 1))
	return result


func matches(resource: Resource) -> bool:
	return _saved == _read(resource)


func save(resource: Resource) -> String:
	if not resource.resource_path.is_empty():
		path = resource.resource_path
	if is_same(data, _saved) or data == _saved:
		return ""
	if not path.is_empty():
		var issue := _write_file()
		if not issue.is_empty():
			return issue
	_saved = data
	var snapshot := data.duplicate(true)
	if not path.is_empty():
		snapshot.nodes.sort() # Match the .tres used after reimport.
	for field in snapshot:
		resource.set_meta(field, snapshot[field])
	resource.emit_changed()
	return ""


func _write_file() -> String:
	if not path.ends_with(".edgar-graph") or not FileAccess.file_exists(path):
		return "Cannot save missing graph " + path
	var text := FileAccess.get_file_as_string(path)
	var source: Variant = JSON.parse_string(text)
	if not source is Dictionary or not source.get("nodes") is Dictionary:
		return "Could not read " + path
	# A local rename combined with an external edge edit can leave dangling
	# references. Preserve unrelated extension fields and ignore formatting.
	if text != _source_text and not _same_graph(source):
		return "%s changed on disk. Undo the local edits or restore the original file before saving." % path
	for field in data:
		if data[field] != _saved[field]:
			source[field] = data[field]
	var encoded := JSON.stringify(source, "\t", false) + "\n"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file or not file.store_string(encoded):
		return "Could not save " + path
	file.close()
	_source_text = encoded
	return ""


func _same_graph(current: Dictionary) -> bool:
	var previous: Variant = JSON.parse_string(_source_text)
	if not previous is Dictionary:
		return false
	for key in DEFAULTS:
		if previous.has(key) != current.has(key) or typeof(previous.get(key)) != typeof(current.get(key)) \
				or previous.get(key) != current.get(key):
			return false
	return true


func _ordered_nodes(original: Dictionary) -> Dictionary:
	var result := {}
	for key in original:
		if data.nodes.has(key):
			result[key] = data.nodes[key]
	result.merge(data.nodes)
	return result


func _commit(label: String, changes: Dictionary) -> void:
	var next := data.merged(changes, true)
	if next == data:
		return
	history.create_action(label)
	history.add_do_property(_state, &"data", next)
	history.add_undo_property(_state, &"data", data)
	history.commit_action()


func set_option(key: String, value: int) -> void:
	_commit("Change graph settings", {key: value})


func set_layers(layers: Array, names: Array, deleted := -1) -> void:
	var changes := {"layers": layers.duplicate(true), "layer_names": names.duplicate()}
	if deleted >= 0:
		var nodes: Dictionary = data.nodes.duplicate()
		for key in nodes:
			var index := int(nodes[key].get("edgar_layer", 0))
			if index >= deleted:
				nodes[key] = nodes[key].merged({"edgar_layer": 0 if index == deleted else index - 1}, true)
		changes.nodes = nodes
	_commit("Edit template layers", changes)


func rename(key: String, new_name: String) -> bool:
	var candidate := new_name.strip_edges()
	if not data.nodes.has(key) or candidate.is_empty() or data.nodes.has(candidate):
		return false
	var nodes := {}
	for id in data.nodes:
		nodes[candidate if id == key else id] = data.nodes[id]
	var edges: Array = []
	for edge in data.edges:
		var renamed: Dictionary = edge
		if edge.from_node == key:
			renamed = renamed.merged({"from_node": candidate}, true)
		if edge.to_node == key:
			renamed = renamed.merged({"to_node": candidate}, true)
		edges.append(renamed)
	_commit("Rename room", {"nodes": nodes, "edges": edges})
	return true


func set_property(key: String, field: String, value: Variant) -> void:
	if not data.nodes.has(key):
		return
	var nodes: Dictionary = data.nodes.duplicate()
	if field == "is_pivot" and value:
		for id in nodes:
			if id != key and nodes[id].get("is_pivot", false):
				nodes[id] = nodes[id].merged({"is_pivot": false}, true)
	nodes[key] = nodes[key].merged({field: value}, true)
	_commit("Edit room", {"nodes": nodes})


func position_of(key: String) -> Vector2:
	var pos: Dictionary = data.nodes[key].get("position_offset", {})
	return Vector2(pos.get("x", 0), pos.get("y", 0))


func move_rooms(positions: Dictionary) -> void:
	var nodes: Dictionary = data.nodes.duplicate()
	for key in positions:
		var pos: Vector2 = positions[key]
		if nodes.has(key) and pos.is_finite() and pos != position_of(key):
			var offset: Dictionary = nodes[key].get("position_offset", {})
			offset = offset.merged({"x": pos.x, "y": pos.y}, true)
			nodes[key] = nodes[key].merged({"position_offset": offset}, true)
	_commit("Move rooms", {"nodes": nodes})


func _unique_name(corridor: bool) -> String:
	var base := "Corridor %d" if corridor else "Room %d"
	var i := 1
	while data.nodes.has(base % i):
		i += 1
	return base % i


func _new_room(pos: Vector2, corridor: bool) -> Dictionary:
	var layer := 0
	for room in data.nodes.values():
		if bool(room.get("is_corridor_room", false)) == corridor:
			layer = int(room.get("edgar_layer", 0))
			break
	return {
		"position_offset": {"x": pos.x, "y": pos.y},
		"is_corridor_room": corridor, "edgar_layer": layer,
		"is_pivot": false, "repeat_mode": -1,
	}


func add_room(pos: Vector2, corridor := false) -> String:
	var key := _unique_name(corridor)
	var nodes: Dictionary = data.nodes.duplicate()
	nodes[key] = _new_room(pos, corridor)
	_commit("Add corridor" if corridor else "Add room", {"nodes": nodes})
	return key


func remove_rooms(keys: Array) -> void:
	var nodes: Dictionary = data.nodes.duplicate()
	for key in keys:
		nodes.erase(key)
	var edges := []
	for edge in data.edges:
		if nodes.has(edge.from_node) and nodes.has(edge.to_node):
			edges.append(edge)
	_commit("Delete rooms", {"nodes": nodes, "edges": edges})


func _edge_index(a: String, b: String) -> int:
	for i in data.edges.size():
		var edge: Dictionary = data.edges[i]
		if (edge.from_node == a and edge.to_node == b) or (edge.from_node == b and edge.to_node == a):
			return i
	return -1


static func _toggle_sides(record: Dictionary) -> Dictionary:
	var copy := record.duplicate()
	if copy.get("editor_flipped", false):
		copy.erase("editor_flipped")
	else:
		copy.editor_flipped = true
	return copy


func flip_corridor(key: String) -> void:
	if not data.nodes.has(key):
		return
	var nodes: Dictionary = data.nodes.duplicate()
	nodes[key] = _toggle_sides(nodes[key])
	_commit("Flip corridor sides", {"nodes": nodes})


func flip_edge(a: String, b: String) -> void:
	var i := _edge_index(a, b)
	if i < 0:
		return
	var edges: Array = data.edges.duplicate()
	edges[i] = _toggle_sides(edges[i])
	_commit("Flip connection sides", {"edges": edges})


func connect_rooms(a: String, b: String) -> void:
	if a == b or not data.nodes.has(a) or not data.nodes.has(b) or _edge_index(a, b) >= 0:
		return
	var edges: Array = data.edges.duplicate()
	edges.append({"from_node": a, "to_node": b})
	_commit("Connect rooms", {"edges": edges})


func disconnect_rooms(a: String, b: String) -> void:
	var i := _edge_index(a, b)
	if i < 0:
		return
	var edges: Array = data.edges.duplicate()
	edges.remove_at(i)
	_commit("Disconnect rooms", {"edges": edges})


func insert_corridor(a: String, b: String, pos: Vector2) -> String:
	var i := _edge_index(a, b)
	if i < 0 or data.nodes[a].get("is_corridor_room", false) or data.nodes[b].get("is_corridor_room", false):
		return ""
	var key := _unique_name(true)
	var nodes: Dictionary = data.nodes.duplicate()
	nodes[key] = _new_room(pos, true)
	var edges: Array = data.edges.duplicate()
	var edge: Dictionary = edges[i]
	edges[i] = edge.merged({"to_node": key}, true)
	var other := {"from_node": key, "to_node": edge.to_node}
	if edge.get("editor_flipped", false):
		other.editor_flipped = true
		nodes[key].editor_flipped = true
	edges.insert(i + 1, other)
	_commit("Insert corridor", {"nodes": nodes, "edges": edges})
	return key


func replace_corridor(path: Dictionary) -> void:
	var current := CorridorProjection.collapsible_paths(data.nodes, data.edges)
	if current.get(path.get("via", "")) != path:
		return
	var nodes: Dictionary = data.nodes.duplicate()
	var edges := []
	var replaced := false
	for edge in data.edges:
		if edge.from_node != path.via and edge.to_node != path.via:
			edges.append(edge)
		elif not replaced:
			var direct: Dictionary = edge.merged({"from_node": path.from_node, "to_node": path.to_node}, true)
			if nodes[path.via].get("editor_flipped", false):
				direct.editor_flipped = true
			else:
				direct.erase("editor_flipped")
			edges.append(direct)
			replaced = true
	nodes.erase(path.via)
	_commit("Replace corridor with direct connection", {"nodes": nodes, "edges": edges})
