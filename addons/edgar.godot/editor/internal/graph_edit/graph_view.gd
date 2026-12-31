# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends VBoxContainer

signal canvas_changed
signal settings_changed

const _SignalBinding := preload("../../../internal/signal_binding.gd")
const GraphDocument := preload("graph_document.gd")
const CorridorProjection := preload("corridor_projection.gd")
const CorridorHandles := preload("corridor_handles.gd")
const GraphNodeView := preload("graph_node_view.gd")
const RoomInspector := preload("room_inspector.gd")
const ROOM_SCENE := preload("graph_node_view.tscn")

@onready var graph_edit: GraphEdit = $GraphEdit
@onready var handles: CorridorHandles = $GraphEdit/Corridors
@onready var inspector: RoomInspector = $Inspector
@onready var _selection_hint: HBoxContainer = $SelectionHint
@onready var _hint: Label = $SelectionHint/Hint
@onready var _actions: PopupMenu = $Actions

var graph_nodes: Dictionary[String, GraphNodeView] = {}
var document: GraphDocument
var projection: CorridorProjection
var graph_resource: EdgarGraphResource:
	get: return _resource
	set(value):
		if not document and graph_resource == value:
			return
		if document and value:
			var same_file := not document.path.is_empty() and document.path == value.resource_path
			if (same_file or graph_resource == value) and document.matches(value):
				_resource = value
				return
		if is_node_ready() and not close_graph():
			return
		_resource = value
		if is_node_ready():
			_open_graph()

var _mounted := false
var _resource_binding := _SignalBinding.new()
var _history_binding := _SignalBinding.new()
var _resource: EdgarGraphResource:
	set(value):
		if _resource == value:
			return
		_resource_binding.clear()
		_resource = value
		if _resource and _mounted:
			_resource_binding.watch(_resource.changed, _on_resource_changed)

var _displayed := {}
var _sessions := {}
var _expanded := {}
var _needs_frame := false
var _selection_pending := false


func _enter_tree() -> void:
	_mounted = true
	if _resource:
		_resource_binding.watch(_resource.changed, _on_resource_changed)


func _exit_tree() -> void:
	_mounted = false
	_resource_binding.clear()
	_history_binding.clear()
	_cancel_frame()


func _notification(what: int) -> void:
	if what == NOTIFICATION_POST_ENTER_TREE and is_node_ready() and document:
		document.resource_changed(_resource)
		_history_binding.watch(document.history.version_changed, _on_document_changed)
		_refresh_document()
		_frame_when_visible()


func _ready() -> void:
	_actions.index_pressed.connect(_on_action)
	# Keep the visible wire clickable even when a short connection has a
	# button in the middle. The native port drag area inside each node stays intact.
	_update_port_margin()
	graph_edit.theme_changed.connect(_update_port_margin)
	graph_edit.gui_input.connect(_on_canvas_input)
	graph_edit.end_node_move.connect(_commit_move)
	graph_edit.node_selected.connect(_on_selection_changed)
	graph_edit.node_deselected.connect(_on_selection_changed)
	graph_edit.visibility_changed.connect(_frame_when_visible)
	handles.expand_requested.connect(expand_corridor)
	handles.popup_requested.connect(_on_handle_popup)
	inspector.rename_requested.connect(_rename_node)
	inspector.property_changed.connect(_on_property_changed)
	resized.connect(_size_selection_hint)
	inspector.minimum_size_changed.connect(_size_selection_hint)
	theme_changed.connect(_update_selection_theme, CONNECT_DEFERRED)
	_update_selection_theme()
	_open_graph()


func _size_selection_hint() -> void:
	# Hidden controls do not signal minimum size changes on resize.
	inspector.fit_width(size.x)
	_selection_hint.custom_minimum_size.y = inspector.get_combined_minimum_size().y


func _update_selection_theme() -> void:
	_size_selection_hint()
	if has_theme_icon("Mouse", "EditorIcons"):
		$SelectionHint/Cursor.texture = get_theme_icon("Mouse", "EditorIcons")


func _update_port_margin() -> void:
	var port := graph_edit.get_theme_icon("port", "GraphNode")
	var reach := ceili(port.get_width() * 0.5) + 1
	if graph_edit.get_theme_constant("port_hotzone_outer_extent") != reach:
		graph_edit.add_theme_constant_override("port_hotzone_outer_extent", reach)


func _open_graph() -> void:
	visible = graph_resource != null
	if not visible:
		return
	var path := graph_resource.resource_path
	var existing: GraphDocument = _sessions.get(path, {}).get("document")
	if existing and existing.matches(graph_resource):
		document = existing
		_expanded = _sessions[path].expanded
	else:
		document = GraphDocument.new(graph_resource)
		_expanded = {}
	_sessions.erase(path)
	if not _mounted:
		# Children have already left when a tree_exiting listener switches graphs.
		_needs_frame = not document.data.nodes.is_empty()
		return
	_history_binding.watch(document.history.version_changed, _on_document_changed)
	_sync_canvas()
	_needs_frame = not graph_nodes.is_empty()
	if _needs_frame:
		_frame_when_visible()
	else:
		graph_edit.zoom = 1.0
		graph_edit.scroll_offset = Vector2.ZERO


func close_graph(save_changes := true) -> bool:
	if not document:
		_resource = null
		return true
	if save_changes and not save_current_graph():
		return false
	# Only inactive tabs need a cached session. A moved resource now has its new path.
	if save_changes and not document.path.is_empty():
		_sessions[document.path] = {"document": document, "expanded": _expanded}
	_resource = null
	visible = false
	_history_binding.clear()
	_cancel_frame()
	document = null
	projection = null
	_displayed = {}
	_reset_actions()
	inspector.inspect("", {})
	graph_edit.clear_connections()
	handles.display({}, {}, {})
	for key in graph_nodes.keys():
		_drop_view(key)
	return true


func forget_graph(path: String) -> void:
	_sessions.erase(path)


func has_pending_edits() -> bool:
	if not document:
		return false
	return document.is_dirty() or inspector.room_name.text != inspector.key or not _moves().is_empty()


func finish_edits() -> void:
	if document:
		inspector.finish_rename()
		_commit_move()


func save_from_inspector(path: String) -> Error:
	finish_edits()
	return document.write(graph_resource, path)


func save_current_graph() -> bool:
	if not document:
		return true
	finish_edits()
	var target := graph_resource
	if target.resource_path.is_empty() and not document.path.is_empty():
		var current := ResourceLoader.get_cached_ref(document.path)
		if current is EdgarGraphResource:
			target = current
	var error := document.write(target)
	if error != OK:
		if error == ERR_BUSY:
			push_warning("Edgar: %s changed on disk. Use Save Resource As in the Inspector to keep the draft or restore the original before saving." % document.path)
		else:
			push_warning("Edgar: unable to save %s (%s)." % [document.path, error_string(error)])
		return false
	_resource = target
	return true


func _on_resource_changed(binding: int) -> void:
	if binding == _resource_binding.revision and document:
		document.resource_changed(_resource)


func _on_document_changed(binding: int) -> void:
	if binding == _history_binding.revision:
		_refresh_document()


func _refresh_document() -> void:
	_reset_actions()
	_sync_canvas()
	settings_changed.emit()


func _sync_canvas() -> void:
	var data := document.data
	var previous := projection
	projection = CorridorProjection.new(data.nodes, data.edges, _expanded)
	var rewired := not previous or previous.edges != projection.edges
	var layers_changed: bool = not previous or _displayed.layer_names != data.layer_names
	var refresh_handles: bool = layers_changed or previous.folded != projection.folded
	if rewired:
		graph_edit.clear_connections()
	for key in graph_nodes.keys():
		if not data.nodes.has(key) or projection.folded.has(key):
			_drop_view(key)
	for key: String in data.nodes:
		var changed: bool = layers_changed or not is_same(_displayed.nodes.get(key), data.nodes[key])
		if projection.folded.has(key):
			refresh_handles = refresh_handles or changed
			continue
		var node: GraphNodeView = graph_nodes.get(key)
		if not node:
			changed = true
			node = ROOM_SCENE.instantiate()
			# Room IDs are data. They need not be valid Godot node paths.
			node.name = key.validate_node_name()
			graph_edit.add_child(node, true)
			node.position_offset_changed.connect(handles.request_layout)
			node.resized.connect(handles.request_layout)
			node.slot_sizes_changed.connect(handles.request_layout)
			node.collapse_requested.connect(collapse_corridor)
			graph_nodes[key] = node
		var collapsible := projection.corridors.has(key)
		if changed or collapsible != node.collapse.visible:
			node.display(key, data.nodes[key], data.layer_names, collapsible)
			node.position_offset = document.position_of(key)
	if rewired:
		for edge in projection.edges:
			graph_edit.connect_node(graph_nodes[edge.from_node].name, 0, graph_nodes[edge.to_node].name, 0)
	if refresh_handles:
		handles.display(projection.folded, graph_nodes, data)
	elif rewired:
		handles.request_layout()
	_displayed = data
	_update_selection()
	canvas_changed.emit()


func _drop_view(key: String) -> void:
	var node := graph_nodes[key]
	graph_nodes.erase(key)
	graph_edit.remove_child(node)
	node.queue_free()


func _key(node_name: StringName) -> String:
	var node := graph_edit.get_node_or_null(NodePath(node_name))
	if node is GraphNodeView or node is CorridorHandles.Handle:
		return node.key
	return ""


func _selected() -> Array[String]:
	var keys: Array[String] = []
	for key in graph_nodes:
		if graph_nodes[key].selected:
			keys.append(key)
	for key in handles.elements:
		if handles.elements[key].selected:
			keys.append(key)
	return keys


func _select(key: String) -> void:
	graph_edit.set_selected(graph_nodes.get(key, handles.elements.get(key)))
	_update_selection()


func _on_selection_changed(_node: Node) -> void:
	if not _selection_pending:
		_selection_pending = true
		_update_selection.call_deferred()


func _update_selection() -> void:
	_selection_pending = false
	if not document:
		return
	var selected := _selected()
	inspector.inspect(selected[0] if selected.size() == 1 else "", document.data)
	_selection_hint.visible = not inspector.visible
	if document.data.nodes.is_empty():
		_hint.text = "Add a room to begin"
	elif selected.is_empty():
		_hint.text = "Select a room to edit" if projection.corridors.is_empty() else "Select a room or corridor to edit"
	elif selected.size() > 1:
		_hint.text = "%d selected" % selected.size()


func _rename_node(key: String, candidate: String) -> void:
	if document and document.rename(key, candidate):
		if _expanded.has(key):
			expand_corridor(candidate)
		else:
			_select(candidate)


func _on_property_changed(key: String, field: String, value: Variant) -> void:
	if field == "is_corridor_room" and value:
		_expanded[key] = true
	document.set_property(key, field, value)
	if field == "is_corridor_room":
		_select(key)


func _moves() -> Dictionary:
	var changed := {}
	for key in graph_nodes:
		var pos := graph_nodes[key].position_offset
		if pos != document.position_of(key):
			changed[key] = pos
	return changed


func _commit_move() -> void:
	if not document:
		return
	var changed := _moves()
	if not changed.is_empty():
		document.move_rooms(changed)


func expand_corridor(key: String) -> void:
	if not document or not document.data.nodes.has(key):
		return
	_expanded[key] = true
	_sync_canvas()
	_select(key)
	_reveal.call_deferred(key, _history_binding.revision)


func collapse_corridor(key: String) -> void:
	if projection and projection.corridors.has(key):
		var selected := _selected() == [key]
		_expanded.erase(key)
		_sync_canvas()
		if selected:
			_select(key)


func show_all_corridors(expand: bool) -> void:
	_expanded.clear()
	if expand:
		for key in projection.corridors:
			_expanded[key] = true
	_sync_canvas()


func undo() -> void:
	if document and document.history.has_undo():
		document.history.undo()
		_sync_inspector_options()


func redo() -> void:
	if document and document.history.has_redo():
		document.history.redo()
		_sync_inspector_options()


func _sync_inspector_options() -> void:
	# The Inspector already applied its value to the live resource. A canvas
	# undo can restore the saved draft without a subsequent write to disk.
	for key in GraphDocument.OPTIONS:
		if graph_resource.get(key) != document.data[key]:
			graph_resource.set(key, document.data[key])


func _on_graph_edit_connection_request(from_node: StringName, _out: int, to_node: StringName, _in: int) -> void:
	var a := _key(from_node)
	var b := _key(to_node)
	if document and projection.between(a, b).is_empty():
		document.connect_rooms(a, b)


func _on_graph_edit_disconnection_request(from_node: StringName, _out: int, to_node: StringName, _in: int) -> void:
	if not document:
		return
	var a := _key(from_node)
	var b := _key(to_node)
	var via := projection.between(a, b)
	if projection.folded.has(via):
		expand_corridor(via)
	else:
		document.disconnect_rooms(a, b)


func _on_graph_edit_delete_nodes_request(nodes: Array[StringName]) -> void:
	var keys := []
	for id in nodes:
		keys.append(_key(id))
	document.remove_rooms(keys)


func _on_canvas_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	if not projection or _room_at(event.position):
		return
	var wire := graph_edit.get_closest_connection_at_point(event.position, 8.0)
	if wire.is_empty():
		return
	var key := projection.between(_key(wire.from_node), _key(wire.to_node))
	if projection.folded.has(key):
		graph_edit.accept_event()
		_select(key)


func _on_handle_popup(key: String, point: Vector2) -> void:
	if projection and projection.folded.has(key):
		_actions.clear()
		_corridor_actions(key)
		_show_actions(point)


func _on_graph_edit_popup_request(point: Vector2) -> void:
	_actions.clear()
	var hit := _room_at(point)
	var wire := graph_edit.get_closest_connection_at_point(point, 9.0)
	if hit:
		if not hit.selected:
			_select(hit.key)
		if projection.corridors.has(hit.key):
			_corridor_actions(hit.key)
		else:
			_delete_selected()
	elif not wire.is_empty():
		var a := _key(wire.from_node)
		var b := _key(wire.to_node)
		var via := projection.between(a, b)
		if projection.folded.has(via):
			_corridor_actions(via)
		else:
			var nodes: Dictionary = document.data.nodes
			if not nodes[a].get("is_corridor_room", false) and not nodes[b].get("is_corridor_room", false):
				_action("NavigationLink2D", "Insert corridor", _insert_corridor.bind(a, b, point))
			_action("MirrorX", "Flip sides", document.flip_edge.bind(a, b))
			_action("Unlinked", "Disconnect %s — %s" % [a, b], document.disconnect_rooms.bind(a, b))
	else:
		_action("GraphNode", "Add room", _add_at.bind(point, false))
		_action("NavigationLink2D", "Add corridor", _add_at.bind(point, true))
		_delete_selected()
	_show_actions(point)


func _corridor_actions(key: String) -> void:
	var selected := _selected()
	if selected.size() > 1 and key in selected:
		_delete_selected()
		return
	if projection.folded.has(key):
		_action("Edit", "Edit " + key, _select.bind(key))
		_action("ExpandTree", "Expand " + key, expand_corridor.bind(key))
		_action("MirrorX", "Flip sides", document.flip_corridor.bind(key))
	else:
		_action("CollapseTree", "Collapse corridor", collapse_corridor.bind(key))
	_action("Instance", "Replace with direct connection", document.replace_corridor.bind(projection.corridors[key]))
	_action("Remove", "Delete corridor and disconnect", document.remove_rooms.bind([key]))


func _delete_selected() -> void:
	var selected := _selected()
	if not selected.is_empty():
		_action("Remove", "Delete selection", document.remove_rooms.bind(selected))


func _show_actions(point: Vector2) -> void:
	_actions.reset_size()
	var transform := graph_edit.get_global_transform_with_canvas() if _actions.is_embedded() else graph_edit.get_screen_transform()
	_actions.popup(Rect2i(Vector2i(transform * point), Vector2i.ZERO))


func _room_at(point: Vector2) -> GraphNodeView:
	for i in range(graph_edit.get_child_count() - 1, -1, -1):
		var child := graph_edit.get_child(i) as GraphNodeView
		if child and Rect2(child.position, child.size * graph_edit.zoom).has_point(point):
			return child
	return null


func _action(icon: StringName, label: String, action: Callable) -> void:
	if has_theme_icon(icon, "EditorIcons"):
		_actions.add_icon_item(get_theme_icon(icon, "EditorIcons"), label)
	else:
		_actions.add_item(label)
	_actions.set_item_metadata(-1, action)


func _reset_actions() -> void:
	_actions.hide()
	_actions.clear()


func _on_action(index: int) -> void:
	if index < 0 or index >= _actions.item_count:
		return
	var action: Callable = _actions.get_item_metadata(index)
	if action.is_valid():
		action.call()


func add_at_center() -> void:
	_add_at(graph_edit.size * 0.5, false)


func _add_at(point: Vector2, corridor: bool) -> void:
	var key := document.add_room(_free_position(point), corridor)
	if corridor:
		_expanded[key] = true
	_select(key)
	_reveal.call_deferred(key, _history_binding.revision)


func _insert_corridor(a: String, b: String, point: Vector2) -> void:
	var key := document.insert_corridor(a, b, _free_position(point))
	if not key.is_empty():
		expand_corridor(key)


func _free_position(point: Vector2) -> Vector2:
	var size_hint := Vector2(10, 6) * _hint.get_theme_font_size("font_size")
	var pos := (point + graph_edit.scroll_offset) / graph_edit.zoom - size_hint * 0.5
	if graph_edit.snapping_enabled:
		pos = pos.snapped(Vector2.ONE * graph_edit.snapping_distance)
	var step := size_hint + Vector2(40, 20)
	for i in graph_nodes.size() + 1:
		var candidate := pos + Vector2(i % 3, i / 3) * step
		var free := true
		for node in graph_nodes.values():
			if Rect2(node.position_offset, node.size).intersects(Rect2(candidate, size_hint)):
				free = false
				break
		if free:
			return candidate
	return pos


func _cancel_frame() -> void:
	if is_inside_tree() and get_tree().process_frame.is_connected(frame_graph):
		get_tree().process_frame.disconnect(frame_graph)


func _frame_when_visible() -> void:
	if _mounted and _needs_frame and graph_edit.is_visible_in_tree() and not get_tree().process_frame.is_connected(frame_graph):
		get_tree().process_frame.connect(frame_graph, CONNECT_ONE_SHOT)


func frame_graph() -> void:
	if not document or graph_nodes.is_empty() or not graph_edit.is_visible_in_tree():
		return
	_needs_frame = false
	var first: GraphNode = graph_nodes.values()[0]
	var rect := Rect2(first.position_offset, first.size)
	for node in graph_nodes.values():
		rect = rect.merge(Rect2(node.position_offset, node.size))
	var top := graph_edit.get_menu_hbox().size.y + 32.0
	var area := Rect2(Vector2(40, top), graph_edit.size - Vector2(80, top + 32))
	if not area.has_area():
		return
	var zoom := _fit_zoom(area, rect)
	var minimap := _minimap_rect()
	if minimap.has_area():
		for node in graph_nodes.values():
			var pos: Vector2 = (node.position_offset - rect.get_center()) * zoom + area.get_center()
			if not Rect2(pos, node.size * zoom).intersects(minimap):
				continue
			# Use the larger of the two unobstructed areas only if a room
			# would actually be obscured by the native minimap.
			var above := area
			above.end.y = minimap.position.y
			var left := area
			left.end.x = minimap.position.x
			var best := above if _fit_zoom(above, rect) >= _fit_zoom(left, rect) else left
			if best.has_area():
				area = best
				zoom = _fit_zoom(area, rect)
			break
	graph_edit.zoom = clampf(zoom, graph_edit.zoom_min, 1.0)
	graph_edit.scroll_offset = rect.get_center() * graph_edit.zoom - area.get_center()


func _minimap_rect() -> Rect2:
	if not graph_edit.minimap_enabled:
		return Rect2()
	var extent := graph_edit.minimap_size + Vector2(28, 28)
	return Rect2(graph_edit.size - extent, extent)


static func _fit_zoom(area: Rect2, bounds: Rect2) -> float:
	var ratio := area.size / bounds.size.max(Vector2.ONE)
	return minf(1.0, minf(ratio.x, ratio.y))


func _reveal(key: String, binding: int) -> void:
	if binding != _history_binding.revision or not graph_nodes.has(key) or not graph_edit.is_visible_in_tree():
		return
	var node := graph_nodes[key]
	var rect := Rect2(node.position_offset * graph_edit.zoom - graph_edit.scroll_offset, node.size * graph_edit.zoom)
	var available := Rect2(Vector2(16, 60), graph_edit.size - Vector2(32, 80))
	if available.has_area() and (not available.encloses(rect) or _minimap_rect().intersects(rect)):
		graph_edit.scroll_offset += rect.get_center() - available.get_center()
