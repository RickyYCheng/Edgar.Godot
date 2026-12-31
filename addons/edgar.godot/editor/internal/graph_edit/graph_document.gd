# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

## One edit history per open graph. History owns the state, never the view.
## Changed records are replaced so untouched rooms and templates can be shared
## across steps without exposing the history to mutable Resource fields.
class State:
	var data: Dictionary


const CorridorProjection := preload("corridor_projection.gd")
const GraphFile := preload("../../../graph/internal/graph_file.gd")
const OPTIONS := ["minimum_room_distance", "room_template_repeat_mode_default", "room_template_repeat_mode_override"]

var history := UndoRedo.new()
# A file move can clear the old resource's path before the editor switches instances.
var path: String
var data: Dictionary:
	get:
		return _state.data

var _state := State.new()
var _saved: Dictionary
var _source_text := ""
var _seen_options: Dictionary


func _init(resource: EdgarGraphResource) -> void:
	history.max_steps = 100
	_reset(resource)


func _reset(resource: EdgarGraphResource) -> void:
	_saved = _fields(resource).duplicate(true)
	_seen_options = _options(resource)
	_state.data = _saved
	path = resource.resource_path
	if GraphFile.project_path(path) and FileAccess.file_exists(path):
		_source_text = FileAccess.get_file_as_string(path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		history.set_block_signals(true)
		history.free()


static func _fields(resource: EdgarGraphResource) -> Dictionary:
	var fields := {}
	for field in GraphFile.FIELDS:
		fields[field] = resource.get(field)
	return fields


static func _options(resource: EdgarGraphResource) -> Dictionary:
	var result := {}
	for key in OPTIONS:
		result[key] = resource.get(key)
	return result


func matches(resource: EdgarGraphResource) -> bool:
	return _saved == _fields(resource)


func is_dirty() -> bool:
	return not is_same(data, _saved) and data != _saved


# An Inspector change can arrive while the canvas has unsaved room edits.
# Include it in the draft so saving the canvas cannot revert the Inspector.
func resource_changed(resource: EdgarGraphResource) -> void:
	var incoming := _fields(resource)
	for key in ["nodes", "edges", "layers", "layer_names"]:
		if incoming[key] != _saved[key]:
			if not is_dirty():
				_reset(resource)
				history.clear_history()
			return
	var options := {}
	for key in OPTIONS:
		if incoming[key] != _seen_options[key]:
			options[key] = incoming[key]
	_seen_options = _options(resource)
	if not options.is_empty():
		_commit("Change graph settings", options)


func snapshot(resource: EdgarGraphResource) -> Dictionary:
	var result := resource.get_edgar_graph_data()
	if is_dirty():
		result.merge(data, true)
	return result


func write(resource: EdgarGraphResource, inspector_path := "") -> Error:
	var from_saver := not inspector_path.is_empty()
	# A separate copy must not mark the original as saved. Only the
	# editor's resource_saved signal confirms that Save As adopted the copy.
	if from_saver and inspector_path != path:
		return GraphFile.write(inspector_path, snapshot(resource))
	if not resource.resource_path.is_empty():
		path = resource.resource_path
	if not from_saver and not is_dirty():
		return OK
	var contents := resource.get_edgar_graph_data()
	if not path.is_empty():
		if not GraphFile.project_path(path) or not FileAccess.file_exists(path):
			return ERR_FILE_NOT_FOUND
		var text := FileAccess.get_file_as_string(path)
		if text != _source_text:
			var source := GraphFile.read(path)
			if source.is_empty() or not _same_graph(source, resource):
				return ERR_BUSY
			# Keep extension fields added, removed or changed by another tool.
			contents = source
	contents.merge(data if is_dirty() else _fields(resource), true)
	# The Inspector has already entered ResourceSaver. The canvas uses a
	# detached snapshot to leave the live graph intact on validation or I/O failure.
	if from_saver:
		var error := GraphFile.write(path, contents)
		if error != OK:
			return error
	else:
		var staged := EdgarGraphResource.from_dictionary(contents)
		if not staged:
			return ERR_INVALID_DATA
		if not path.is_empty():
			var error := ResourceSaver.save(staged, path)
			if error != OK:
				return error
	accept_save(resource, contents)
	return OK


func accept_save(resource: EdgarGraphResource, contents: Dictionary) -> void:
	if not resource.resource_path.is_empty():
		path = resource.resource_path
	if not path.is_empty():
		_source_text = FileAccess.get_file_as_string(path)
	_saved = data
	for key in OPTIONS:
		_seen_options[key] = contents[key]
	if contents != resource.get_edgar_graph_data():
		resource.replace_data(contents)


func _same_graph(current: Dictionary, resource: EdgarGraphResource) -> bool:
	var original: Variant = JSON.parse_string(_source_text)
	if not original is Dictionary:
		return false
	var previous := EdgarGraphResource.from_dictionary(original)
	var incoming := EdgarGraphResource.from_dictionary(current)
	if not previous or not incoming:
		return false
	for key in GraphFile.FIELDS:
		var value: Variant = incoming.get(key)
		if key in OPTIONS and value == data[key] and value == resource.get(key):
			continue
		if previous.get(key) != value:
			return false
	return true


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
