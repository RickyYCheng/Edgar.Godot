# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const GraphView := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_view.gd")
const CorridorProjection := preload("res://addons/edgar.godot/editor/internal/graph_edit/corridor_projection.gd")
const GRAPH := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_view.tscn")
const MAIN := preload("res://addons/edgar.godot/editor/internal/main_view.tscn")
const VAULT := "res://examples/shared/dungeon/vault.edgar-graph"

var _viewport: SubViewport


func before_case(_case_def: VestDefs.Case) -> void:
	# Route real GraphEdit input through a dedicated viewport so desktop
	# pointer motion cannot interrupt a synthetic press or drag between frames.
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1280, 720)
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	Vest.get_tree().root.add_child(_viewport)


func after_case(_case_def: VestDefs.Case) -> void:
	_viewport.free()


func _edge(a: String, b: String) -> Dictionary:
	return {"from_node": a, "to_node": b}


func _read_graph(path: String) -> EdgarGraphResource:
	return ResourceLoader.load(path, "EdgarGraphResource", ResourceLoader.CACHE_MODE_IGNORE) as EdgarGraphResource


func _level() -> EdgarGraphResource:
	return EdgarGraphResource.from_dictionary({
		"nodes": {
			"A": {"edgar_layer": 0, "is_corridor_room": false, "position_offset": {"x": 20, "y": 160}},
			"H": {"edgar_layer": 2, "is_corridor_room": true, "position_offset": {"x": 380, "y": 120}},
			"B": {"edgar_layer": 1, "is_corridor_room": false, "position_offset": {"x": 780, "y": 160}},
		},
		"edges": [_edge("A", "H"), _edge("H", "B")],
		"layer_names": ["Rooms", "Other", "Halls"], "layers": [[], [], []],
	})


func _open(resource: Resource) -> GraphView:
	var view: GraphView = GRAPH.instantiate()
	_viewport.add_child(view)
	view.graph_resource = resource
	return view


func _wait(frames := 3) -> void:
	for i in frames:
		await Vest.get_tree().process_frame


func _mouse(point: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.pressed = pressed
	event.button_mask = 1 << (button - 1) if pressed else 0
	_viewport.push_input(event, true)


func _pointer(start: Vector2, end: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = start
	motion.global_position = start
	_viewport.push_input(motion, true)
	_mouse(start, true, button)
	await _wait(1)
	if start != end:
		motion = InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = end
		motion.global_position = end
		motion.relative = end - start
		_viewport.push_input(motion, true)
		await _wait(1)
	_mouse(end, false, button)
	await _wait()


func test_selection_keeps_the_canvas_in_place_with_long_layer_names() -> void:
	var level := _level()
	level.layer_names[2] = "Passages ".repeat(20)
	var view := _open(level)
	for width in [1280, 540, 310, 900]:
		_viewport.size = Vector2i(width, 600)
		view.graph_edit.set_selected(null)
		await _wait()
		var canvas := view.graph_edit.get_rect()
		expect_equal(canvas.size.x, float(width))
		for key in ["A", "H"]:
			view._select(key)
			await _wait()
			expect_equal(view.inspector.key, key)
			expect_equal(view.graph_edit.get_rect(), canvas)
			for field in [view.inspector.room_name, view.inspector.room_type, view.inspector.layer,
					view.inspector.repeat_mode, view.inspector.pivot]:
				expect(view.get_global_rect().encloses(field.get_global_rect()), field.name)
		view.graph_nodes.B.selected = true
		await _wait()
		expect_not(view.inspector.visible)
		expect_equal(view.graph_edit.get_rect(), canvas)
		view.hide()
		await _wait()
		view.show()
		await _wait()
		expect_equal(view.graph_edit.get_rect(), canvas)


func test_layer_rename_reserves_height_and_cancel_never_deletes_or_commits() -> void:
	var main := MAIN.instantiate()
	_viewport.add_child(main)
	main.open_resource(_level())
	var list: VBoxContainer = main.layers_panel.layers_vbox
	var first := list.get_child(0)
	var second := list.get_child(1)
	# Exercise a theme where the name editor is taller than the title.
	first.rename_edit.add_theme_font_size_override("font_size", 26)
	await _wait()
	for collapsed in [false, true]:
		if collapsed:
			var toggle: Vector2 = first.collapse_button.get_global_rect().get_center()
			await _pointer(toggle, toggle)
		expect_equal(first.content_margin.visible, not collapsed)
		var header: Rect2 = first.header_panel.get_global_rect()
		var next: Vector2 = second.global_position
		var pencil: Vector2 = first.rename_button.get_global_rect().get_center()
		await _pointer(pencil, pencil)
		expect(first.rename_edit.has_focus())
		expect_not(first.delete_button.visible)
		first.rename_edit.text = "Changed but not submitted"
		await _wait()
		expect_equal(first.header_panel.get_global_rect(), header)
		expect_equal(second.global_position, next)
		var cancel: Vector2 = first.cancel_button.get_global_rect().get_center()
		await _pointer(cancel, cancel)
		expect_equal(main.graph_view.document.data.layer_names, ["Rooms", "Other", "Halls"])
		expect_not(main.graph_view.document.history.has_undo())
		expect_not(first.rename_edit.visible)
		expect_equal(first.collapse_button.text, "Rooms")
		expect_equal(second.global_position, next)
		expect(first.delete_button.visible)

	var next_position: Vector2 = second.global_position
	var edit: Vector2 = first.rename_button.get_global_rect().get_center()
	await _pointer(edit, edit)
	first.rename_edit.text = "Chambers"
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	_viewport.push_input(enter, true)
	await _wait()
	expect_equal(main.graph_view.document.data.layer_names[0], "Chambers")
	expect_equal(first.collapse_button.text, "Chambers")
	expect_not(first.content_margin.visible)
	expect_equal(second.global_position, next_position)
	main.graph_view.undo()
	await _wait()
	expect_equal(first.collapse_button.text, "Rooms")
	expect_not(first.content_margin.visible)
	expect_equal(second.global_position, next_position)


func test_fold_only_unambiguous_two_room_paths() -> void:
	var nodes: Dictionary = _level().nodes
	nodes.C = {"is_corridor_room": false}
	nodes.J = {"is_corridor_room": true}
	var ab := [_edge("A", "H"), _edge("H", "B")]
	for edges in [ab, [_edge("H", "B"), _edge("A", "H")], [_edge("A", "H"), _edge("B", "H")],
			[_edge("H", "A"), _edge("H", "B")]]:
		var view := CorridorProjection.new(nodes, edges, {})
		expect_equal(view.between("B", "A"), "H")
		expect_equal(view.edges, [{"from_node": "A", "to_node": "B", "via": "H"}])
	for edges in [[], [_edge("H", "A")], [_edge("A", "H"), _edge("H", "A")],
			ab + [_edge("C", "H")], ab + [_edge("B", "A")],
			ab + [_edge("B", "J"), _edge("J", "A")],
			[_edge("A", "H"), _edge("H", "J"), _edge("J", "B")]]:
		var view := CorridorProjection.new(nodes, edges, {})
		expect_empty(view.folded)
		expect_equal(view.edges, edges)


func test_real_handles_follow_native_curves_and_leave_history_untouched() -> void:
	var view := _open(load(VAULT).duplicate(true))
	await _wait()
	var graph := view.graph_edit
	expect_equal(view.graph_nodes.size(), 7)
	expect_equal(view.handles.elements.size(), 7)
	expect_equal(graph.get_connection_list().size(), 7)
	for zoom in [0.55, 0.85, 1.0]:
		graph.zoom = zoom
		graph.scroll_offset = Vector2(43, 52) * zoom
		await _wait()
		var visible_paths := []
		for edge in graph.get_connections_intersecting_with_rect(Rect2(Vector2.ZERO, graph.size)):
			visible_paths.append(view.projection.between(edge.from_node, edge.to_node))
		expect(not visible_paths.is_empty())
		for key in view.handles.elements:
			var button := view.handles.elements[key]
			if not button.visible:
				expect_not(key in visible_paths, key)
				continue
			var wire := graph.get_closest_connection_at_point(button.get_rect().get_center(), 2)
			expect_equal(String(wire.get("from_node", "")), view.projection.folded[key].from_node, key)
			expect_equal(String(wire.get("to_node", "")), view.projection.folded[key].to_node, key)
	view.frame_graph()
	await _wait()
	for button in view.handles.elements.values():
		expect(button.visible)
	var expand := view.handles.elements["Hall 1"].get_global_rect().get_center()
	await _pointer(expand, expand)
	expect_equal(view.inspector.key, "Hall 1")
	expect_equal(view.inspector.layer.selected, 1)
	expect_equal(view.graph_nodes.size(), 8)
	expect_equal(graph.get_connection_list().size(), 8)
	if view.graph_nodes.has("Hall 1"):
		var hall := view.graph_nodes["Hall 1"]
		expect_equal(hall.position_offset, view.document.position_of("Hall 1"))
		var fold := hall.collapse.get_global_rect().get_center()
		await _pointer(fold, fold)
		expect_not(view.graph_nodes.has("Hall 1"))
	view.show_all_corridors(true)
	expect_equal(view.graph_nodes.size(), 14)
	expect_equal(graph.get_connection_list().size(), 14)
	view.show_all_corridors(false)
	expect_empty(view._selected())
	expect_not(view.document.history.has_undo())


func test_crossing_curves_keep_each_handle_on_its_own_path() -> void:
	var level := _level()
	var nodes: Dictionary = level.nodes
	nodes.B.position_offset.y = 540
	nodes.C = nodes.A.duplicate(true)
	nodes.C.position_offset.y = 540
	nodes.D = nodes.B.duplicate(true)
	nodes.D.position_offset.y = 160
	nodes.J = nodes.H.duplicate(true)
	level.edges = [_edge("A", "H"), _edge("H", "B"), _edge("C", "J"), _edge("J", "D")]
	var view := _open(level)
	await _wait()
	for key in ["H", "J"]:
		var rect := view.handles.elements[key].get_rect()
		var wires := view.graph_edit.get_connections_intersecting_with_rect(rect)
		expect_equal(wires.size(), 1)
		if not wires.is_empty():
			expect_equal(view.projection.between(wires[0].from_node, wires[0].to_node), key)
	expect_not(view.handles.elements.H.get_rect().intersects(view.handles.elements.J.get_rect()))


func test_fit_keeps_rooms_clear_of_the_minimap() -> void:
	var view := _open(load(VAULT).duplicate(true))
	await _wait()
	var graph := view.graph_edit
	graph.minimap_size = Vector2(360, 240)
	view.frame_graph()
	await _wait()
	# Check the actual minimap with clearance for the scrollbar and grab handle.
	var map_area := Rect2(graph.size - graph.minimap_size, graph.minimap_size).grow(20)
	for node in view.graph_nodes.values():
		expect(Rect2(Vector2.ZERO, graph.size).encloses(node.get_rect()))
		expect_not(node.get_rect().intersects(map_area), node.name)
	graph.minimap_enabled = false
	var previous := graph.zoom
	view.frame_graph()
	expect(graph.zoom >= previous)


func test_hidden_nodes_keep_layer_pivot_and_repeat_metadata_after_undo() -> void:
	var view := _open(_level())
	view.expand_corridor("H")
	expect(view.inspector.pivot.tooltip_text.contains("origin"))
	view.inspector.pivot.button_pressed = true
	expect(view.inspector.pivot.tooltip_text.contains("Clear"))
	expect(view.graph_nodes.H.pivot_marker.visible)
	expect_equal(view.graph_nodes.H.summary.text, "Halls")
	view.inspector.repeat_mode.item_selected.emit(2)
	view.collapse_corridor("H")
	expect_equal(view.inspector.key, "H")
	expect(view.handles.elements.H.pivot_marker.visible)
	view.document.set_layers([[], []], ["Rooms", "Halls"], 1)
	expect_equal(view.document.data.nodes.H.edgar_layer, 1)
	expect_equal(view.document.data.nodes.B.edgar_layer, 0)
	expect_not(view.graph_nodes.has("H"))
	view.undo()
	expect_equal(view.document.data.nodes.H.edgar_layer, 2)
	expect_equal(view.document.data.nodes.B.edgar_layer, 1)
	view.expand_corridor("H")
	expect_equal(view.inspector.layer.selected, 2)
	expect(view.inspector.pivot.button_pressed)
	expect_equal(view.inspector.repeat_mode.selected, 2)
	view.collapse_corridor("H")
	view._on_graph_edit_connection_request(&"B", 0, &"A", 0)
	expect_equal(view.document.data.edges.size(), 2)
	view._on_graph_edit_delete_nodes_request([&"A"])
	expect(view.graph_nodes.has("H"))
	expect_not(view.graph_nodes.H.collapse.visible)
	expect_equal(view.document.data.edges, [_edge("H", "B")])
	view.undo()
	expect(view.projection.folded.has("H"))


func test_inspector_rename_drag_and_native_arrange_are_single_undo_steps() -> void:
	var view := _open(_level())
	await _wait()
	var room := view.graph_nodes.A
	var start := room.get_global_rect().get_center()
	var saved := room.position_offset
	await _pointer(start, start + Vector2(60, 40))
	var moved := room.position_offset
	expect_not(saved == moved)
	expect_equal(view.document.history.get_history_count(), 1)
	view.undo()
	expect_equal(room.position_offset, saved)
	view.redo()
	expect_equal(room.position_offset, moved)
	var field := view.inspector.room_name.get_global_rect().get_center()
	await _pointer(field, field)
	expect(view.inspector.room_name.has_focus())
	view.inspector.room_name.text = "Landing"
	view.inspector.room_name.text_submitted.emit("Landing")
	await _wait()
	expect(view.graph_nodes.has("Landing"))
	expect_equal(view.document.data.edges, [_edge("Landing", "H"), _edge("H", "B")])
	view.undo()
	expect(view.graph_nodes.has("A"))
	view.graph_edit.set_selected(null)
	view.graph_edit.arrange_nodes()
	expect_equal(view.document.history.get_history_count(), 2)
	view.undo()
	expect_equal(view.graph_nodes.A.position_offset, moved)
	expect_equal(view.document.data.nodes.H.position_offset, {"x": 380, "y": 120})


func _wire_point(view: GraphView) -> Vector2:
	var a := view.graph_nodes.A
	var b := view.graph_nodes.B
	var start := a.global_position + a.get_output_port_position(0) * view.graph_edit.zoom
	var end := b.global_position + b.get_input_port_position(0) * view.graph_edit.zoom
	return start.lerp(end, 0.25)


func _choose(popup: PopupMenu, label: String) -> void:
	expect(popup.visible)
	popup.hide()
	for i in popup.item_count:
		if popup.get_item_text(i) == label:
			popup.index_pressed.emit(i)
			return
	expect(false, "Missing action: " + label)


func test_short_corridor_keeps_room_ports_wire_and_handle_distinct() -> void:
	var view := _open(_level())
	# Simulate the large port hotzone in the scaled editor theme.
	var skin := Theme.new()
	skin.set_constant("port_hotzone_outer_extent", "GraphEdit", 26)
	var port := GradientTexture2D.new()
	port.width = 12
	port.height = 12
	skin.set_icon("port", "GraphNode", port)
	view.theme = skin
	await _wait()
	var graph := view.graph_edit
	var a := view.graph_nodes.A
	var b := view.graph_nodes.B
	view.document.move_rooms({"B": a.position_offset + Vector2(a.size.x + 56, 0)})
	view.frame_graph()
	await _wait()
	for zoom in [1.0, 0.75]:
		graph.zoom = zoom
		graph.scroll_offset = Vector2(-180, -80)
		await _wait()
		var output := a.global_position + a.get_output_port_position(0) * graph.zoom
		var input := b.global_position + b.get_input_port_position(0) * graph.zoom
		for end in [output, input]:
			await _pointer(end, end)
			expect_equal(view.inspector.key, "A" if end == output else "B")
			var sample: Vector2 = end.lerp((output + input) * 0.5, 0.4)
			await _pointer(sample, sample)
			expect_equal(view._selected(), ["H"])
			expect(view.projection.folded.has("H"))
	expect_not(view.document.data.nodes.H.has("editor_flipped"))


func test_wire_edits_a_folded_corridor_and_expanding_it_does_not_start_a_box() -> void:
	var view := _open(_level())
	await _wait()
	var point := _wire_point(view)
	await _pointer(point, point)
	expect_equal(view._selected(), ["H"])
	expect_equal(view.inspector.key, "H")
	expect_equal(view.inspector.layer.selected, 2)
	expect(view.handles.elements.H.button.button_pressed)
	view.inspector.layer.item_selected.emit(1)
	view.inspector.repeat_mode.item_selected.emit(3)
	view.inspector.room_name.text = "Arch"
	view.inspector.finish_rename()
	await _wait()
	expect_equal(view.inspector.key, "Arch")
	expect(view.projection.folded.has("Arch"))
	if view.handles.elements.has("Arch"):
		var presses := []
		view.graph_edit.gui_input.connect(func(event):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				presses.append(event.position))
		var expand := view.handles.elements.Arch.button.get_global_rect().get_center()
		await _pointer(expand, expand)
		expect_empty(presses)
		expect(view.graph_nodes.has("Arch"))
		expect_equal(view.inspector.key, "Arch")
		expect_equal(view.inspector.layer.selected, 1)
		expect_equal(view.inspector.repeat_mode.selected, 3)
		var motion := InputEventMouseMotion.new()
		motion.position = view.graph_nodes.A.get_global_rect().position - Vector2(15, 15)
		motion.global_position = motion.position
		_viewport.push_input(motion, true)
		await _wait()
		expect_equal(view._selected(), ["Arch"])


func test_right_click_and_box_can_delete_a_folded_corridor_and_undo() -> void:
	var view := _open(_level())
	await _wait()
	var handle := view.handles.elements.H
	var center := handle.button.get_global_rect().get_center()
	await _pointer(center, center, MOUSE_BUTTON_RIGHT)
	_choose(view._actions, "Delete corridor and disconnect")
	expect_equal(view.document.data.nodes.keys(), ["A", "B"])
	expect_empty(view.document.data.edges)
	view.undo()
	await _wait()
	expect_equal(view.document.data.edges, [_edge("A", "H"), _edge("H", "B")])
	handle = view.handles.elements.H
	var bounds := handle.button.get_global_rect().grow(30)
	await _pointer(bounds.position, bounds.end)
	expect_equal(view._selected(), ["H"])
	expect_equal(view.inspector.key, "H")
	var ids: Array[StringName] = [handle.name]
	view.graph_edit.delete_nodes_request.emit(ids)
	expect_not(view.document.data.nodes.has("H"))
	expect_empty(view.document.data.edges)
	view.undo()
	await _wait()
	var room := view.graph_nodes.A.get_global_rect()
	await _pointer(room.position - Vector2(18, 18), bounds.end + Vector2(0, 48))
	expect_equal(view._selected(), ["A", "H"])
	await _pointer(center, center, MOUSE_BUTTON_RIGHT)
	_choose(view._actions, "Delete selection")
	expect_equal(view.document.data.nodes.keys(), ["B"])
	view.undo()
	expect_equal(view.document.data.nodes.size(), 3)
	expect(view.projection.folded.has("H"))


func test_flipping_sides_is_manual_reversible_and_does_not_reverse_edges() -> void:
	var level := _level()
	var view := _open(level)
	await _wait()
	var nodes: Dictionary = level.nodes.duplicate(true)
	var edges: Array = level.edges.duplicate(true)
	var point := _wire_point(view)
	await _pointer(point, point, MOUSE_BUTTON_RIGHT)
	_choose(view._actions, "Flip sides")
	await _wait()
	expect(view.graph_edit.is_node_connected(&"B", 0, &"A", 0))
	expect_equal(view.document.data.edges, edges)
	view.undo()
	expect_equal(view.document.data.nodes, nodes)
	expect(view.graph_edit.is_node_connected(&"A", 0, &"B", 0))
	view.redo()
	view.save_current_graph()
	view.free()
	view = _open(level)
	expect(view.graph_edit.is_node_connected(&"B", 0, &"A", 0))
	view.document.move_rooms({"B": Vector2(-400, 200)})
	expect(view.graph_edit.is_node_connected(&"B", 0, &"A", 0))
	view.expand_corridor("H")
	expect(view.graph_edit.is_node_connected(&"A", 0, &"H", 0))
	expect(view.graph_edit.is_node_connected(&"H", 0, &"B", 0))
	view.collapse_corridor("H")
	view.document.replace_corridor(view.projection.corridors.H)
	expect(view.graph_edit.is_node_connected(&"B", 0, &"A", 0))
	view.document.flip_edge("B", "A")
	expect_equal(view.document.data.edges, [_edge("A", "B")])
	expect(view.graph_edit.is_node_connected(&"A", 0, &"B", 0))


func test_drag_connection_insert_and_replace_corridor_from_context_menu() -> void:
	var level := _level()
	level.edges = []
	var view := _open(level)
	await _wait()
	var a := view.graph_nodes.A
	var b := view.graph_nodes.B
	var start := a.global_position + a.get_output_port_position(0) * view.graph_edit.zoom
	var end := b.global_position + b.get_input_port_position(0) * view.graph_edit.zoom
	await _pointer(start, end)
	expect_equal(view.document.data.edges, [_edge("A", "B")])
	expect(view.document.data.edges[0].from_node is String)
	expect(view.document.data.edges[0].to_node is String)
	var point := start.lerp(end, 0.25)
	await _pointer(point, point, MOUSE_BUTTON_RIGHT)
	var popup := view._actions
	_choose(popup, "Insert corridor")
	await _wait()
	var key := view.inspector.key
	expect(view.projection.corridors.has(key))
	if view.projection.corridors.has(key):
		expect_equal(view.document.data.edges, [_edge("A", key), _edge(key, "B")])
		expect_equal(view.inspector.layer.selected, 2)
		view.collapse_corridor(key)
		await _wait()
		await _pointer(point, point, MOUSE_BUTTON_RIGHT)
		_choose(popup, "Replace with direct connection")
		expect_equal(view.document.data.edges, [_edge("A", "B")])
		expect_not(view.document.data.nodes.has(key))
		view.undo()
		expect(view.projection.folded.has(key))
		view.undo()
		expect_equal(view.document.data.edges, [_edge("A", "B")])
		view.undo()
		expect_empty(view.document.data.edges)


func test_stale_corridor_commands_cannot_delete_a_room_or_new_connections() -> void:
	var view := _open(_level())
	await _wait()
	var doc := view.document
	var path: Dictionary = view.projection.corridors.H
	view._on_handle_popup("H", Vector2(150, 100))
	expect(view._actions.visible)
	doc.set_property("H", "is_corridor_room", false)
	expect_not(view._actions.visible)
	expect_equal(view._actions.item_count, 0)
	var previous := doc.data.duplicate(true)
	doc.replace_corridor(path)
	expect_equal(doc.data, previous)
	view.undo()
	expect(view.projection.folded.has("H"))
	var third := doc.add_room(Vector2(540, 420))
	doc.connect_rooms("H", third)
	previous = doc.data.duplicate(true)
	doc.replace_corridor(path)
	expect_equal(doc.data, previous)
	view.undo()
	expect(view.projection.folded.has("H"))
	doc.connect_rooms("A", "B")
	previous = doc.data.duplicate(true)
	doc.replace_corridor(path)
	expect_equal(doc.data, previous)


func test_room_identifiers_survive_node_path_sanitizing_and_name_collisions() -> void:
	var view := _open(_level())
	view.document.rename("A", "Room/A")
	view.document.rename("B", "Room:A")
	view.document.rename("H", "Corridors")
	view.expand_corridor("Corridors")
	expect_equal(view.graph_nodes.size(), 3)
	var a := view.graph_nodes["Room/A"]
	var b := view.graph_nodes["Room:A"]
	expect_not(a.name == b.name)
	expect_not(view.graph_nodes.Corridors.name == view.handles.name)
	view.save_current_graph()
	var edges: Array = view.graph_resource.edges
	expect_equal(edges, [_edge("Room/A", "Corridors"), _edge("Corridors", "Room:A")])


func test_save_uses_real_graph_preserves_source_order_and_reproduces_seed() -> void:
	var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(VAULT))
	original.extra = "custom data"
	original.nodes.Entry.position_offset.custom = "snap group"
	original.nodes["Hall 1"].note = "metadata"
	original.edges[0].custom = "connection"
	var source := JSON.stringify(original, "\t", false)
	var path := "res://.vault-editor-%s.edgar-graph" % Time.get_ticks_usec()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(source)
	file.close()
	var level := load(path) as EdgarGraphResource
	var imported: Resource = load(VAULT)
	var before := EdgarGodotGenerator.from_resource(imported)
	var view := _open(level)
	view.expand_corridor("Hall 1")
	view.collapse_corridor("Hall 1")
	view.save_current_graph()
	expect_equal(FileAccess.get_file_as_string(path), source)
	view.document.flip_corridor("Hall 3")
	view.document.rename("Gallery", "Landing")
	view.document.rename("Landing", "Gallery")
	var entry := view.graph_nodes.Entry.position_offset
	view.graph_nodes.Entry.position_offset += Vector2(20, 0)
	view.save_current_graph()
	var stored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	expect_equal(stored.nodes.keys(), original.nodes.keys())
	expect_equal(stored.edges, original.edges)
	expect_equal(stored.extra, "custom data")
	expect_equal(stored.nodes.Entry.position_offset.get("custom"), "snap group")
	expect(stored.nodes["Hall 3"].get("editor_flipped", false) != original.nodes["Hall 3"].get("editor_flipped", false))
	expect_equal(stored.nodes["Hall 1"], original.nodes["Hall 1"])
	var live := EdgarGodotGenerator.from_resource(level)
	var disk := EdgarGodotGenerator.from_resource(_read_graph(path))
	expect(live != null and disk != null and before != null)
	if live and disk and before:
		for seed in [7, 42]:
			var expected := before.generate_layout_with_seed_injection(seed)
			expect_equal(expected.get("rooms", []).size(), 14)
			expect_equal(live.generate_layout_with_seed_injection(seed), expected)
			expect_equal(disk.generate_layout_with_seed_injection(seed), expected)
	view.graph_resource = _level()
	expect_not(view.document.history.has_undo())
	view.graph_resource = level
	expect(view.document.history.has_undo())
	view.undo()
	expect_equal(view.graph_nodes.Entry.position_offset, entry)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_graph_edits_round_trip_through_layer_removal_undo_and_reopen() -> void:
	var path := "res://.graph-crud-%d-%d.edgar-graph" % [OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"nodes": {}, "edges": [], "layers": [], "custom": 42}))
	file.close()
	var level := load(path) as EdgarGraphResource
	var view := _open(level)
	var first := view.document.add_room(Vector2(18, 20))
	var last := view.document.add_room(Vector2(440, 20))
	view.document.set_layers([[], []], ["Cells", "Halls"])
	view.document.connect_rooms(first, last)
	var via := view.document.insert_corridor(first, last, Vector2(223, 24))
	view.document.set_property(via, "edgar_layer", 1)
	view.document.set_property(via, "is_pivot", true)
	view.document.rename(first, "Cell A")
	expect(view.save_current_graph())
	var saved := _read_graph(path)
	expect_equal(saved.edges, [_edge("Cell A", via), _edge(via, last)])
	expect_equal(saved.nodes[via].edgar_layer, 1.0)
	expect(saved.nodes[via].is_pivot)
	view.document.set_layers([[]], ["Cells"], 1)
	expect(view.save_current_graph())
	expect_equal(_read_graph(path).nodes[via].edgar_layer, 0.0)
	view.undo()
	view.document.remove_rooms([via])
	expect(view.save_current_graph())
	expect_empty(_read_graph(path).edges)
	view.undo()
	expect(view.save_current_graph())
	view.graph_resource = null
	view.forget_graph(path)
	var restored := _read_graph(path)
	restored.take_over_path(path)
	view.graph_resource = restored
	expect_empty(view._selected())
	expect(view.projection.folded.has(via))
	expect_equal(view.document.data.layer_names, ["Cells", "Halls"])
	expect_equal(view.document.data.nodes[via].edgar_layer, 1.0)
	expect_equal(view.document.position_of("Cell A"), Vector2(18, 20))
	expect_not(view.document.history.has_undo())
	view.document.replace_corridor(view.projection.corridors[via])
	view.document.remove_rooms(["Cell A", last])
	expect(view.save_current_graph())
	var stored: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	expect_empty(stored.nodes)
	expect_empty(stored.edges)
	expect_equal(stored.custom, 42.0)
	view.graph_resource = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_pending_layer_rename_belongs_only_to_the_graph_being_left() -> void:
	var main := MAIN.instantiate()
	_viewport.add_child(main)
	var original := _level()
	var replacement := _level()
	main.open_resource(original)
	await _wait()
	var first: Node = main.layers_panel.layers_vbox.get_child(0)
	first.rename_button.pressed.emit()
	first.rename_edit.text = "Old graph only"
	expect_not(main.unsaved_status().is_empty())
	main.open_resource(replacement)
	_viewport.gui_release_focus()
	await _wait()
	expect_equal(original.layer_names[0], "Old graph only")
	expect_equal(replacement.layer_names[0], "Rooms")
	expect_not(main.graph_view.document.history.has_undo())
	expect_not(main.layers_panel.layers_vbox.get_child(0).rename_edit.visible)


func test_detached_view_pauses_graph_subscriptions_and_reconciles_on_return() -> void:
	var resource := _level()
	var view := _open(resource)
	var document := view.document
	var source: WeakRef = weakref(resource)
	var history: WeakRef = weakref(document.history)
	_viewport.remove_child(view)
	expect_not(resource.changed.has_connections())
	expect_not(document.history.version_changed.has_connections())
	expect_not(Vest.get_tree().process_frame.is_connected(view.frame_graph))
	resource.minimum_room_distance = 7
	expect_not(document.history.has_undo())
	_viewport.add_child(view)
	expect_equal(view.document, document)
	expect_equal(document.data.minimum_room_distance, 7)
	expect(document.history.has_undo())
	view.undo()
	expect_equal(document.data.minimum_room_distance, 0)
	view.free()
	document = null
	resource = null
	expect_equal(history.get_ref(), null)
	expect_equal(source.get_ref(), null)


func test_a_graph_assigned_by_an_exit_listener_subscribes_only_after_return() -> void:
	var view := _open(_level())
	var next := _level()
	view.tree_exiting.connect(func(): view.graph_resource = next, CONNECT_ONE_SHOT)
	_viewport.remove_child(view)
	expect_equal(view.graph_resource, next)
	expect_not(next.changed.has_connections())
	expect_not(view.document.history.version_changed.has_connections())
	expect_not(Vest.get_tree().process_frame.is_connected(view.frame_graph))
	_viewport.add_child(view)
	expect_equal(next.changed.get_connections().size(), 1)
	expect_equal(view.document.history.version_changed.get_connections().size(), 1)
