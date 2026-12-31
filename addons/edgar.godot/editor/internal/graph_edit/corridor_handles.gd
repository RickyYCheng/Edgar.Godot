# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends Control

signal expand_requested(key: String)
signal popup_requested(key: String, point: Vector2)

## GraphEdit can box-select a GraphElement without treating it as a room in
## the native arranger or minimap. Only the button handles direct clicks.
class Handle extends GraphElement:
	var key: String
	var button := Button.new()
	var pivot_marker: TextureRect

	func _init(id: String) -> void:
		key = id
		draggable = false
		# A plain Control keeps Container sorting from resetting button.scale.
		var anchor := Control.new()
		anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(anchor)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.toggle_mode = true
		anchor.add_child(button)
		theme_changed.connect(_refresh_icons)
		hide()

	func show_pivot(enabled: bool) -> void:
		if enabled and not pivot_marker:
			pivot_marker = TextureRect.new()
			pivot_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
			button.add_child(pivot_marker)
			_refresh_icons()
		if pivot_marker:
			pivot_marker.visible = enabled

	func _refresh_icons() -> void:
		button.icon = get_theme_icon("NavigationLink2D", "EditorIcons") if has_theme_icon("NavigationLink2D", "EditorIcons") else null
		button.text = "" if button.icon else "›"
		if pivot_marker:
			pivot_marker.texture = get_theme_icon("Anchor", "EditorIcons") if has_theme_icon("Anchor", "EditorIcons") else null
			pivot_marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
			pivot_marker.position.y = -pivot_marker.size.y - 2.0


@onready var graph: GraphEdit = get_parent()

var elements: Dictionary[String, Handle] = {}
var _paths: Dictionary = {}
var _nodes: Dictionary = {}
var _queued := false
var _zoom := 0.0
var _offset := Vector2.ZERO


func _ready() -> void:
	graph.scroll_offset_changed.connect(func(_value): request_layout())
	graph.draw.connect(_on_graph_draw)
	resized.connect(request_layout)
	visibility_changed.connect(request_layout)
	theme_changed.connect(request_layout)


func display(folded: Dictionary, nodes: Dictionary, data: Dictionary) -> void:
	_paths = folded
	_nodes = nodes
	for key in elements.keys():
		if not folded.has(key):
			var old := elements[key]
			elements.erase(key)
			graph.remove_child(old)
			old.queue_free()
	for key in folded:
		var path: Dictionary = folded[key]
		if not elements.has(key):
			var handle := Handle.new(key)
			elements[key] = handle
			graph.add_child(handle)
			var button := handle.button
			handle._refresh_icons()
			button.pressed.connect(expand_requested.emit.bind(key), CONNECT_DEFERRED)
			button.gui_input.connect(_button_input.bind(handle))
			button.mouse_entered.connect(_highlight.bind(key))
			button.mouse_exited.connect(_highlight.bind(key))
			handle.node_selected.connect(_highlight.bind(key))
			handle.node_deselected.connect(_highlight.bind(key))
		elements[key].show_pivot(data.nodes[key].get("is_pivot", false))
		var layer := int(data.nodes[key].get("edgar_layer", 0))
		var label: String = data.layer_names[layer] if layer >= 0 and layer < data.layer_names.size() else "Missing layer"
		elements[key].button.tooltip_text = "Expand %s · %s\n%s — %s\nClick the line to edit. Right-click for actions." % [key, label, path.from_node, path.to_node]
		if elements[key].selected:
			_highlight(key)
	request_layout()


func _button_input(event: InputEvent, handle: Handle) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		handle.button.accept_event()
		popup_requested.emit(handle.key, handle.get_rect().position + event.position * handle.button.scale * graph.zoom)


func _highlight(key: String) -> void:
	if not _paths.has(key) or not elements.has(key):
		return
	var handle := elements[key]
	handle.button.set_pressed_no_signal(handle.selected)
	var path: Dictionary = _paths[key]
	var active := handle.selected or handle.button.is_hovered()
	graph.set_connection_activity(_nodes[path.from_node].name, 0, _nodes[path.to_node].name, 0, float(active))


func _on_graph_draw() -> void:
	# GraphEdit has no zoom_changed signal. A programmatic scroll can also
	# redraw the canvas without emitting scroll_offset_changed.
	if _zoom != graph.zoom or _offset != graph.scroll_offset:
		request_layout()


func request_layout() -> void:
	if not _queued and is_inside_tree():
		_queued = true
		_layout.call_deferred()


func _layout() -> void:
	_queued = false
	if not is_visible_in_tree():
		return
	_zoom = graph.zoom
	_offset = graph.scroll_offset
	if elements.is_empty():
		return
	var viewport := Rect2(Vector2.ZERO, size).grow(32)
	var blocked: Array[Rect2] = []
	for node: GraphNode in _nodes.values():
		var rect := Rect2(node.position_offset * _zoom - _offset, node.size * _zoom).grow(2)
		if viewport.intersects(rect):
			blocked.append(rect)
	for key in elements:
		var path: Dictionary = _paths[key]
		var output: GraphNode = _nodes[path.from_node]
		var input: GraphNode = _nodes[path.to_node]
		var a := (output.position_offset + output.get_output_port_position(0)) * _zoom
		var b := (input.position_offset + input.get_input_port_position(0)) * _zoom
		var handle := elements[key]
		# A backwards Bezier can turn past its endpoints horizontally.
		var reach := maxf(0.0, a.x - b.x) * graph.connection_lines_curvature
		var bounds := Rect2(a - _offset, b - a).abs().grow_individual(reach, 0, reach, 0)
		if not viewport.intersects(bounds, true):
			# Hiding a selected GraphElement would clear the inspector on pan.
			if not handle.selected:
				handle.hide()
			handle.position_offset = (a + b) * 0.5 / _zoom
			continue
		var points := graph.get_connection_line(a, b)
		var minimum := handle.button.get_combined_minimum_size()
		handle.button.size = Vector2.ONE * maxf(minimum.x, minimum.y)
		var side := handle.button.get_theme_font_size("font_size") * 1.5 * clampf(_zoom, 0.65, 1.0)
		handle.button.scale = Vector2.ONE * side / (handle.button.size.x * _zoom)
		handle.size = handle.button.size * handle.button.scale
		handle.visible = _place(handle, points, blocked)


func _place(handle: Handle, points: PackedVector2Array, blocked: Array[Rect2]) -> bool:
	var extent := handle.size * _zoom
	var lengths := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		lengths.append(lengths[-1] + points[i - 1].distance_to(points[i]))
	# Prefer the middle of the actual tessellated curve. Try both sides if a
	# room or a crossing would hide this button. The toolbar is always available.
	var fallback := Rect2()
	for fraction in [0.5, 0.38, 0.62, 0.25, 0.75, 0.12, 0.88]:
		var distance: float = lengths[-1] * fraction
		var i := lengths.bsearch(distance)
		if i <= 0 or i >= lengths.size():
			continue
		var t := inverse_lerp(lengths[i - 1], lengths[i], distance)
		var center := points[i - 1].lerp(points[i], t) - _offset
		var rect := Rect2((center - extent * 0.5).round(), extent)
		if _overlaps(rect, blocked):
			continue
		if not fallback.has_area():
			fallback = rect
		if graph.get_connections_intersecting_with_rect(rect).size() <= 1:
			fallback = rect
			break
	if not fallback.has_area():
		return false
	handle.position_offset = (fallback.position + _offset) / _zoom
	blocked.append(fallback.grow(3))
	return true


static func _overlaps(rect: Rect2, blocked: Array[Rect2]) -> bool:
	for other in blocked:
		if rect.intersects(other):
			return true
	return false
