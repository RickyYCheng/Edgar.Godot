# MIT License
#
# Copyright (c) 2025 RickyYC
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

@tool
class_name EdgarGraphEdit
extends Control

@export var graph_edit: GraphEdit
@export var menu_button: MenuButton

@export var edgar_graph_node_scene : PackedScene
var _graph_resource : Resource
@export var graph_resource : Resource:
	get:
		return _graph_resource
	set(value):
		if _graph_resource == value: return

		_unload_graph_resource()
		_graph_resource = value
		_load_graph_resource()
		_update_visibility()

var graph_nodes : Dictionary[String, GraphNode] = {}
var _skip_save := false
var _saved := ""
var _pivots := ButtonGroup.new()

func get_minimum_room_distance() -> int:
	if graph_resource == null:
		return 0
	return graph_resource.get_meta("minimum_room_distance", 0)

func set_minimum_room_distance(value: int) -> void:
	if graph_resource == null:
		return
	graph_resource.set_meta("minimum_room_distance", value)

func get_repeat_mode_default() -> int:
	if graph_resource == null:
		return 2
	return graph_resource.get_meta("room_template_repeat_mode_default", 2)

func set_repeat_mode_default(value: int) -> void:
	if graph_resource == null:
		return
	graph_resource.set_meta("room_template_repeat_mode_default", value)

func get_repeat_mode_override() -> int:
	if graph_resource == null:
		return -1
	return graph_resource.get_meta("room_template_repeat_mode_override", -1)

func set_repeat_mode_override(value: int) -> void:
	if graph_resource == null:
		return
	graph_resource.set_meta("room_template_repeat_mode_override", value)

func _ready() -> void:
	_pivots.allow_unpress = true
	var add := Button.new()
	add.text = "Add room"
	add.tooltip_text = "Add a room near the center, or right-click anywhere on the graph."
	add.pressed.connect(_add_at_center)
	graph_edit.get_menu_hbox().add_child(add)
	var fit := Button.new()
	fit.text = "Fit"
	fit.tooltip_text = "Frame all rooms"
	fit.pressed.connect(_frame_graph)
	graph_edit.get_menu_hbox().add_child(fit)
	_update_visibility()

func set_skip_save(value: bool) -> void:
	_skip_save = value

func _document() -> Dictionary:
	var nodes := {}
	for key in graph_nodes:
		nodes[key] = graph_nodes[key].get_data()
	var edges := []
	for connection in graph_edit.get_connection_list():
		edges.append({"from_node": connection.from_node, "to_node": connection.to_node})
	return {
		"nodes": nodes,
		"edges": edges,
		"layers": get_layers(),
		"layer_names": get_layer_names(),
		"minimum_room_distance": get_minimum_room_distance(),
		"room_template_repeat_mode_default": get_repeat_mode_default(),
		"room_template_repeat_mode_override": get_repeat_mode_override(),
	}


func save_current_graph() -> void:
	if graph_resource == null:
		return
	var document := _document()
	var serialized := JSON.stringify(document)
	if serialized == _saved:
		return
	var path := graph_resource.resource_path
	if not path.is_empty():
		if not path.ends_with(".edgar-graph") or not FileAccess.file_exists(path):
			push_warning("Edgar: cannot save missing graph " + path)
			return
		var file := FileAccess.open(path, FileAccess.WRITE)
		if not file or not file.store_string(serialized):
			push_error("Edgar: could not save " + path)
			return
		file.close()
	_saved = serialized
	graph_resource.set_meta("nodes", document.nodes)
	graph_resource.set_meta("edges", document.edges)
	graph_resource.emit_changed()


func get_layers() -> Array:
	if graph_resource == null:
		return []
	return graph_resource.get_meta("layers", [])

func set_layers(layers: Array) -> void:
	if graph_resource == null:
		return
	graph_resource.set_meta("layers", layers)

func get_layer_names() -> Array:
	if graph_resource == null:
		return []
	return graph_resource.get_meta("layer_names", [])

func set_layer_names(names: Array) -> void:
	if graph_resource == null:
		return
	graph_resource.set_meta("layer_names", names)

func handle_layer_deleted(deleted_index: int) -> void:
	"""Reassign node layer indices after a layer is deleted.
	Nodes on the deleted layer move to layer 0.
	Nodes above the deleted layer shift down by 1."""
	for node_name in graph_nodes:
		var node: EdgarGraphNode = graph_nodes[node_name]
		var current_layer: int = node.edgar_layer_button.selected
		if current_layer == deleted_index:
			node.edgar_layer_button.select(0)
		elif current_layer > deleted_index:
			node.edgar_layer_button.select(current_layer - 1)

func refresh_node_layer_options() -> void:
	"""Update all node layer dropdowns from current resource data."""
	var layer_names := get_layer_names()
	for node_name in graph_nodes:
		var node: EdgarGraphNode = graph_nodes[node_name]
		node.refresh_layer_options(layer_names)

func _unload_graph_resource() -> void:
	if not _skip_save:
		save_current_graph()
	graph_edit.clear_connections()
	_remove_all_nodes(graph_nodes.keys())
	_saved = ""


func _load_graph_resource() -> void:
	if not graph_resource:
		return
	var nodes: Dictionary = graph_resource.get_meta("nodes", {})
	for node_name in nodes:
		var node := _add_new_node(node_name)
		node.set_data(nodes[node_name])
	for edge in graph_resource.get_meta("edges", []):
		if graph_nodes.has(edge.from_node) and graph_nodes.has(edge.to_node):
			graph_edit.connect_node(edge.from_node, 0, edge.to_node, 0)
	_saved = JSON.stringify(_document())
	if not get_tree().process_frame.is_connected(_frame_graph):
		get_tree().process_frame.connect(_frame_graph, CONNECT_ONE_SHOT)


func _frame_graph() -> void:
	if not graph_resource or graph_nodes.is_empty() or not graph_edit.is_visible_in_tree():
		return
	var first: GraphNode = graph_nodes.values()[0]
	var rect := Rect2(first.position_offset, first.size)
	for node in graph_nodes.values():
		rect = rect.merge(Rect2(node.position_offset, node.size))
	var available := graph_edit.size - Vector2(80, 120)
	if available.x <= 0 or available.y <= 0:
		return
	var ratio := available / rect.size.max(Vector2.ONE)
	graph_edit.zoom = clampf(minf(ratio.x, ratio.y), graph_edit.zoom_min, 1.0)
	graph_edit.scroll_offset = rect.get_center() * graph_edit.zoom - graph_edit.size * 0.5 - Vector2(0, 20)


func _add_at_center() -> void:
	var node := _add_new_node()
	var area := Rect2(graph_edit.scroll_offset / graph_edit.zoom, graph_edit.size / graph_edit.zoom)
	var step := node.get_combined_minimum_size() + Vector2(40, 32)
	var start := area.get_center() - step * 0.5
	var columns := maxi(1, int(area.size.x / step.x))
	for i in graph_nodes.size() + 1:
		var pos := start + Vector2(i % columns, i / columns) * step
		if graph_edit.snapping_enabled:
			pos = pos.snapped(Vector2.ONE * graph_edit.snapping_distance)
		var candidate := Rect2(pos, node.get_combined_minimum_size())
		var occupied := false
		for other in graph_nodes.values():
			if other != node and Rect2(other.position_offset, other.size).intersects(candidate):
				occupied = true
				break
		if not occupied:
			node.position_offset = pos
			break
	node.selected = true
	_frame_graph()


func _on_menu_button_id_pressed(id: int) -> void:
	match id:
		0:  # Add Room Node
			_add_new_node()
		1:  # Delete Node
			# Delete selected nodes
			var nodes_to_delete : Array[StringName] = []
			for node_name in graph_nodes:
				if graph_nodes[node_name].is_selected():
					nodes_to_delete.append(node_name)
			if nodes_to_delete.size() > 0:
				_remove_all_nodes(nodes_to_delete)

func _on_graph_edit_popup_request(at_position: Vector2) -> void:
	# Check if any node is selected
	var has_selection := false
	for node in graph_nodes.values():
		if node.is_selected():
			has_selection = true
			break

	# Update menu item visibility based on selection
	var popup := menu_button.get_popup()
	popup.set_item_disabled(0, false)  # "Add Room Node" is always available
	popup.set_item_disabled(1, not has_selection)  # "Delete Node" only when has selection

	# Show menu at clicked position
	menu_button.position = at_position + Vector2(0, -menu_button.size.y)
	menu_button.show_popup()

func _on_graph_edit_delete_nodes_request(nodes: Array[StringName]) -> void:
	_remove_all_nodes(nodes)

func _add_new_node(node_name := "") -> EdgarGraphNode:
	var node: EdgarGraphNode = edgar_graph_node_scene.instantiate()
	if node_name.is_empty():
		var number := graph_nodes.size() + 1
		while graph_nodes.has("Room %d" % number):
			number += 1
		node_name = "Room %d" % number
	node.name = node_name
	graph_edit.add_child(node, true)
	node.is_pivot_button.button_group = _pivots
	node.room_name = node.name
	node.change_name.connect(_rename_node.bind(node))
	node.position_offset = (menu_button.position + graph_edit.scroll_offset) / graph_edit.zoom
	if graph_edit.snapping_enabled:
		node.position_offset = node.position_offset.snapped(Vector2.ONE * graph_edit.snapping_distance)
	graph_nodes[node.name] = node
	node.refresh_layer_options(get_layer_names())
	return node


func _rename_node(old: String, new: String, node: GraphNode) -> void:
	# Safely update connections when node name changes
	# Get all connections and filter for those involving the old node name
	var all_conns := graph_edit.get_connection_list()
	var relevant_conns := []
	for conn in all_conns:
		if conn.from_node == old or conn.to_node == old:
			relevant_conns.append(conn)

	# Disconnect all relevant connections
	for conn in relevant_conns:
		graph_edit.disconnect_node(conn.from_node, conn.from_port, conn.to_node, conn.to_port)

	# Update graph_nodes mapping
	graph_nodes.erase(old)
	graph_nodes[new] = node

	# Reconnect with new node name
	for conn in relevant_conns:
		var new_from : StringName = conn.from_node if conn.from_node != old else new
		var new_to : StringName = conn.to_node if conn.to_node != old else new
		graph_edit.connect_node(new_from, conn.from_port, new_to, conn.to_port)

func _remove_node(node_name:String) -> void:
	if not graph_nodes.has(node_name): return
	var node : Node = graph_nodes[node_name]
	for edge in graph_edit.get_connection_list():
		if edge.from_node == node_name or edge.to_node == node_name:
			graph_edit.disconnect_node(edge.from_node, edge.from_port, edge.to_node, edge.to_port)
	graph_nodes.erase(node_name)
	graph_edit.remove_child(node)
	node.queue_free()

func _remove_all_nodes(nodes:Array) -> void:
	for node_name in nodes: _remove_node(node_name)

func _on_graph_edit_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	if from_node == to_node or graph_edit.is_node_connected(to_node, to_port, from_node, from_port):
		return
	if not graph_edit.is_node_connected(from_node, from_port, to_node, to_port):
		graph_edit.connect_node(from_node, from_port, to_node, to_port)

func _on_graph_edit_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	graph_edit.disconnect_node(from_node, from_port, to_node, to_port)

func _update_visibility() -> void:
	var has_resource := graph_resource != null and graph_resource is Resource and graph_resource.has_meta("is_edgar_graph")

	graph_edit.visible = has_resource
	menu_button.visible = has_resource
