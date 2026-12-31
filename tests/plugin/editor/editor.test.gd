# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const GraphFile := preload("res://addons/edgar.godot/graph/internal/graph_file.gd")
const GraphView := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_view.gd")
const GraphNodeView := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_node_view.gd")
const GRAPH := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_view.tscn")
const ROOM := preload("res://addons/edgar.godot/templates/2d/room_scene_2d.tscn")
const LayersPanel := preload("res://addons/edgar.godot/editor/internal/layers/layers_panel.gd")
const ROOM_VIEW := preload("res://addons/edgar.godot/editor/internal/graph_edit/graph_node_view.tscn")
const MAIN := preload("res://addons/edgar.godot/editor/internal/main_view.tscn")
const SHAFT := "res://examples/scene_rooms/shaft.tscn"
const GALLERY := "res://examples/scene_rooms/gallery.tscn"
const INHERITED := "res://tests/plugin/templates/fixtures/inherited_shaft.tscn"
const Palette := preload("res://addons/edgar.godot/internal/colors.gd")


func _read_graph(path: String) -> EdgarGraphResource:
	return ResourceLoader.load(path, "EdgarGraphResource", ResourceLoader.CACHE_MODE_IGNORE) as EdgarGraphResource


func _level() -> EdgarGraphResource:
	var level := EdgarGraphResource.new()
	level.nodes = {
		"A": {"edgar_layer": 2, "is_corridor_room": 0, "is_pivot": false},
		"B": {"edgar_layer": 1, "is_corridor_room": 0, "is_pivot": true},
	}
	level.edges = [{"from_node": "A", "to_node": "B"}]
	level.layer_names = ["Shore", "Cave", "Tower"]
	level.layers = [[], [], []]
	return level


func _saved_door_colors(door: EdgarDoor2D) -> Array:
	var packed := PackedScene.new()
	expect_equal(packed.pack(door), OK)
	var state := packed.get_state()
	var saved := []
	for index in state.get_node_property_count(0):
		if state.get_node_property_name(0, index) in [&"default_color", &"_editor_color"]:
			saved.append(state.get_node_property_value(0, index))
	return saved


func test_project_colors_update_inherited_values_and_preserve_local_overrides() -> void:
	var before := {}
	for key in Palette.DEFAULTS.get_color_list(Palette.GROUP):
		var path := Palette.PREFIX + key
		before[path] = ProjectSettings.get_setting(path, null)
	var path := Palette.PREFIX + "door"
	ProjectSettings.set_setting(path, Color.AQUA)
	Palette.register()
	var door := EdgarDoor2D.new()
	# Vest runs outside the editor, where tool previews are normally disabled.
	door._palette = Palette.new(door, &"default_color", &"door")
	expect_equal(door.default_color, Color.AQUA)
	expect_empty(_saved_door_colors(door))
	ProjectSettings.set_setting(path, Color.TEAL)
	await Vest.get_tree().process_frame
	expect_equal(door.default_color, Color.TEAL)
	var root := Vest.get_tree().root
	root.add_child(door)
	root.remove_child(door)
	ProjectSettings.set_setting(path, Color.LIME)
	await Vest.get_tree().process_frame
	expect_equal(door.default_color, Color.TEAL)
	root.add_child(door)
	expect_equal(door.default_color, Color.LIME)
	door.default_color = Color.CORAL
	ProjectSettings.set_setting(path, Color.INDIGO)
	await Vest.get_tree().process_frame
	expect_equal(door.default_color, Color.CORAL)
	expect_equal(_saved_door_colors(door), [Color.CORAL])
	door.default_color = Color.WHITE
	expect_equal(_saved_door_colors(door), [Color.WHITE])
	door.default_color = door.property_get_revert(&"default_color")
	expect_equal(door.default_color, Color.INDIGO)
	expect_empty(_saved_door_colors(door))
	for setting in before:
		ProjectSettings.set_setting(setting, before[setting])
	door.free()


func test_graph_rename_reconnect_delete_and_immediate_switch() -> void:
	var editor: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(editor)
	var first := _level()
	editor.graph_resource = first
	editor._select("A")
	expect_equal(editor.inspector.layer.selected, 2)
	editor.inspector.room_name.text = "B"
	editor.inspector.finish_rename()
	expect_equal(editor.inspector.room_name.text, "A")
	editor.inspector.room_name.text = "Landing"
	editor.inspector.finish_rename()
	expect(editor.graph_edit.is_node_connected(&"Landing", 0, &"B", 0))
	editor._on_graph_edit_connection_request(&"B", 0, &"Landing", 0)
	editor._on_graph_edit_connection_request(&"B", 0, &"B", 0)
	expect_equal(editor.graph_edit.get_connection_list().size(), 1)
	editor.graph_resource = _level()
	expect(first.nodes.has("Landing"))
	expect_equal(first.edges.size(), 1)
	expect_equal(editor.graph_nodes.size(), 2)
	expect(editor.graph_edit.is_node_connected(&"A", 0, &"B", 0))
	editor._on_graph_edit_delete_nodes_request([&"B"])
	editor.save_current_graph()
	expect_empty(editor.graph_resource.edges)
	editor.free()


func test_graph_nodes_follow_the_host_theme() -> void:
	var editor: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(editor)
	editor.graph_resource = _level()
	var node: GraphNodeView = editor.graph_nodes["A"]
	for style in ["panel", "panel_selected", "titlebar", "titlebar_selected"]:
		expect_not(node.has_theme_stylebox_override(style))
	var theme := Theme.new()
	editor.theme = theme
	for color in [Color.BLACK, Color.WHITE]:
		var panel := StyleBoxFlat.new()
		panel.bg_color = color
		theme.set_stylebox("panel", "GraphNode", panel)
		await Vest.get_tree().process_frame
		expect_equal(node.get_theme_stylebox("panel"), panel)
		expect(node.summary.visible)
		expect_equal(node.summary.text, "Tower")
	editor.free()


func test_pivots_are_scoped_to_each_graph_and_changes_are_idempotent() -> void:
	var first: GraphView = GRAPH.instantiate()
	var second: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(first)
	Vest.get_tree().root.add_child(second)
	first.graph_resource = _level()
	second.graph_resource = _level()
	first._select("A")
	first.inspector.pivot.button_pressed = true
	first._select("B")
	second._select("B")
	expect_not(first.inspector.pivot.button_pressed)
	expect(second.inspector.pivot.button_pressed)
	var updates := []
	first.graph_resource.changed.connect(func(): updates.append(true))
	first.save_current_graph()
	first.save_current_graph()
	expect_equal(updates.size(), 1)
	first.graph_resource.minimum_room_distance = 2
	expect_equal(first.document.data.minimum_room_distance, 2)
	first.save_current_graph()
	expect_equal(updates.size(), 2)
	first.free()
	second.free()


func test_template_bakes_in_room_coordinates_and_generates() -> void:
	var room := ROOM.instantiate() as Node2D
	room.position = Vector2(100, -80)
	room.scale = Vector2(2, 2)
	Vest.get_tree().root.add_child(room)
	var designer: EdgarDesigner2D = room.get_node("lnk")
	var previous: Dictionary = room.get_meta("lnk")
	designer.bake()
	expect_equal(room.get_meta("lnk"), previous)
	expect_equal(room.get_meta("anchor"), Vector2(8, 6))
	designer.position = Vector2(-16, 32)
	designer.bake()
	expect_equal(room.get_meta("anchor"), Vector2(7, 8))
	expect_equal(room.get_meta("lnk").boundary[0], Vector2(-1, 2))
	expect_equal(room.get_meta("lnk").doors[0][0], Vector2(5, 2))
	room.free()
	var level := _level()
	level.layers = [[], [ROOM.resource_path], [ROOM.resource_path]]
	var gen := EdgarGodotGenerator.from_resource(level)
	expect(gen != null)
	if gen:
		expect_equal(gen.generate_layout_with_seed_injection(42).get("rooms", []).size(), 2)


func test_graph_file_validation_and_document_round_trip() -> void:
	var document := {
		"nodes": _level().nodes,
		"edges": [{"from_node": "A", "to_node": "B"}],
		"layers": [[], [], []],
		"layer_names": ["Shore"]
	}
	expect(GraphFile.is_valid(document))
	for change in [{"nodes": {"A": []}}, {"edges": [{"to_node": "missing"}]}, {"layers": [1]}]:
		var broken := document.duplicate(true)
		broken.merge(change, true)
		expect_not(GraphFile.is_valid(broken))
	var path := "res://.graph-%s.edgar-graph" % Time.get_ticks_usec()
	var source := JSON.stringify(document, "\t")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(source)
	file.close()
	var level := load(path) as EdgarGraphResource
	var view: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(view)
	view.graph_resource = level
	expect_equal(view.document.data.layer_names.size(), 3)
	view.save_current_graph()
	expect_equal(FileAccess.get_file_as_string(path), source)
	view.add_at_center()
	view.save_current_graph()
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	expect_equal(parsed.nodes.size(), 3)
	expect_equal(parsed.layers.size(), 3)
	expect_equal(parsed.edges.size(), 1)
	view.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_graph_settings_reject_unsafe_values_but_allow_a_work_in_progress() -> void:
	var source := {
		"nodes": {"A": {}, "B": {"is_corridor_room": 0.0, "edgar_layer": 2.0}},
		"edges": [{"from_node": "A", "to_node": "B"}],
		"layers": [[]],
		"room_template_repeat_mode_default": 2.0,
		"minimum_room_distance": 0.0,
	}
	expect(GraphFile.is_valid(source))
	for change in [{"minimum_room_distance": "2"}, {"minimum_room_distance": -1},
			{"room_template_repeat_mode_default": 3}, {"room_template_repeat_mode_override": []}]:
		expect_not(GraphFile.is_valid(source.merged(change, true)))
	for room in [{"position_offset": {"x": INF}}, {"position_offset": {"y": NAN}},
			{"edgar_layer": 1.5}, {"is_pivot": 2}, {"repeat_mode": -2}, {"is_corridor_room": -1},
			{"editor_flipped": []}]:
		source.nodes.A = room
		expect_not(GraphFile.is_valid(source))
	source.nodes.A = {"editor_flipped": true}
	source.edges[0].editor_flipped = {}
	expect_not(GraphFile.is_valid(source))
	source.edges[0].editor_flipped = 0
	expect(GraphFile.is_valid(source))


func test_plugin_public_types_keep_the_edgar_prefix_and_script_uids() -> void:
	var public_types: Array[Script] = [
		EdgarGodot, EdgarGodotGenerator, EdgarGraphResource, EdgarGraphFormatLoader, EdgarGraphFormatSaver,
		EdgarRenderer2D, EdgarLoadableRenderer2D, EdgarMinimap2D,
		EdgarRoomTransform2D, EdgarRoomInterest, EdgarLayoutGrid,
		EdgarDesigner2D, EdgarAnchor2D, EdgarBoundary2D, EdgarDoor2D,
		EdgarFogGrid, EdgarFogBrush, EdgarFogPartition, EdgarFogDataFormat, EdgarFogSync, EdgarFogOfWar2D,
		EdgarFogRevealConfig2D, EdgarFogReveal2D, EdgarFogCellSightConfig2D, EdgarFogRadiusConfig2D,
	]
	var registered := {}
	for entry in ProjectSettings.get_global_class_list():
		var path: String = entry.path
		expect_not(path.begins_with("res://examples/"), path)
		if path.begins_with("res://addons/edgar.godot/"):
			expect_not("/internal/" in path, path)
			registered[String(entry["class"])] = path
	for type in public_types:
		var global := String(type.get_global_name())
		expect(global.begins_with("Edgar"), global)
		expect_equal(registered.get(global), type.resource_path)
		var stem := global.trim_suffix("2D").to_snake_case()
		if global.ends_with("2D"):
			stem += "_2d"
		expect_equal(type.resource_path.get_file(), stem + ".gd")
		registered.erase(global)
	expect_empty(registered)
	expect_equal(load("uid://nmm371y0kjra"), EdgarFogOfWar2D)
	expect_equal(load("uid://cjess7w71ko5d"), EdgarLoadableRenderer2D)


func test_unmounted_editor_can_be_discarded_without_orphaning_controls() -> void:
	var before := Node.get_orphan_node_ids().size()
	MAIN.instantiate().free()
	ROOM_VIEW.instantiate().free()
	expect_equal(Node.get_orphan_node_ids().size(), before)


func _layer_editor() -> LayersPanel:
	var main := MAIN.instantiate()
	var panel := main.find_child("LayersPanel") as LayersPanel
	panel.get_parent().remove_child(panel)
	main.free()
	var viewport := SubViewport.new()
	viewport.gui_embed_subwindows = true
	viewport.size = Vector2i(1280, 800)
	Vest.get_tree().root.add_child(viewport)
	viewport.add_child(panel)
	return panel


func test_layer_template_crud_accepts_inherited_rooms_and_preserves_input() -> void:
	var panel := _layer_editor()
	var layers := [[SHAFT, GALLERY]]
	panel.refresh(layers, ["Ground"])
	var updates := []
	panel.layers_changed.connect(func(files, names, _removed):
		updates.append(files)
		panel.refresh(files, names)
	)
	var dialog := panel.layer_file_dialog
	panel._on_add_pressed(0)
	dialog.file_selected.emit(INHERITED)
	expect_equal(updates, [[[SHAFT, GALLERY, INHERITED]]])
	expect_equal(layers, [[SHAFT, GALLERY]])
	expect_equal(panel.layers_vbox.get_child(0).files_vbox.get_child_count(), 3)
	panel._on_remove_pressed(0, 1)
	expect_equal(panel._layers, [[SHAFT, INHERITED]])
	panel._on_browse_pressed(0, 0)
	dialog.file_selected.emit(GALLERY)
	expect_equal(panel._layers, [[GALLERY, INHERITED]])
	expect_equal(layers, [[SHAFT, GALLERY]])
	panel.get_viewport().free()


func test_layer_picker_ignores_duplicates_and_obsolete_rows() -> void:
	var panel := _layer_editor()
	var updates := []
	panel.layers_changed.connect(func(files, _names, _removed): updates.append(files))
	panel.refresh([[GALLERY, SHAFT]], ["Ground"])
	var dialog := panel.layer_file_dialog
	panel._on_browse_pressed(0, 0)
	dialog.file_selected.emit(SHAFT)
	panel._on_add_pressed(0)
	dialog.file_selected.emit(GALLERY)
	panel._on_remove_pressed(-1, 0)
	panel._on_remove_pressed(0, -1)
	expect_empty(updates)
	panel._on_browse_pressed(0, 1)
	panel.refresh([[GALLERY, SHAFT]], ["Ground"])
	dialog.file_selected.emit(INHERITED)
	expect_empty(updates)
	panel._on_browse_pressed(0, 1)
	panel.refresh([[GALLERY, INHERITED]], ["Upper"])
	dialog.file_selected.emit(SHAFT)
	expect_empty(updates)
	panel._on_add_pressed(0)
	dialog.canceled.emit()
	dialog.file_selected.emit(SHAFT)
	expect_empty(updates)
	panel.get_viewport().free()


func _graph_file() -> EdgarGraphResource:
	var path := "res://.session-%d-%d.edgar-graph" % [OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"nodes": {}, "edges": [], "layers": []}))
	file.close()
	var graph := load(path) as EdgarGraphResource
	return graph


func test_moving_an_open_file_preserves_selection_and_undo_after_switching() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var first := _graph_file()
	var second := _graph_file()
	editor.open_resource(first)
	editor.open_resource(second)
	editor.graph_view.document.add_room(Vector2(12, 8))
	var path := second.resource_path
	var moved := path.get_basename() + "-moved.edgar-graph"
	expect_equal(DirAccess.rename_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(moved)), OK)
	second.take_over_path(moved)
	editor._on_filesystem_changed()
	expect_equal(editor.open_files, [first.resource_path, moved])
	expect_equal(editor.item_list.get_selected_items(), PackedInt32Array([1]))
	# A move can trigger a reload before the user switches files.
	second = _read_graph(moved).duplicate(true) as EdgarGraphResource
	second.take_over_path(moved)
	editor.open_resource(first)
	expect_equal(_read_graph(moved).nodes.size(), 1)
	editor.open_resource(second)
	editor.graph_view.undo()
	expect_empty(editor.graph_view.document.data.nodes)
	editor.close_file(moved)
	expect_empty(_read_graph(moved).nodes)
	expect(editor.graph_view.graph_resource == first)
	editor.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(first.resource_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(moved))


func test_deleted_files_are_pruned_before_loading_the_next_graph() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var keep := _graph_file()
	var current := _graph_file()
	var next := _graph_file()
	for graph in [keep, current, next, current]:
		editor.open_resource(graph)
	editor.graph_view.document.add_room(Vector2.ZERO)
	var recovered: Array[EdgarGraphResource] = []
	editor.recovery_requested.connect(func(draft): recovered.append(draft))
	var deleted := current.resource_path
	for graph in [current, next]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(graph.resource_path))
		graph.resource_path = ""
	editor._on_filesystem_changed()
	expect(editor.graph_view.graph_resource == keep)
	expect_equal(editor.open_files, [keep.resource_path])
	expect_false(FileAccess.file_exists(deleted))
	expect_empty(current.nodes)
	expect_equal(recovered.size(), 1)
	if not recovered.is_empty():
		expect_empty(recovered[0].resource_path)
		expect_equal(recovered[0].nodes.size(), 1)
		var copy := deleted.get_basename() + "-recovery.edgar-graph"
		expect_equal(ResourceSaver.save(recovered[0], copy), OK)
		expect_equal(_read_graph(copy).nodes.size(), 1)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(copy))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(keep.resource_path))
	editor._on_filesystem_changed()
	expect_empty(editor.open_files)
	expect(editor.graph_view.document == null)
	expect(editor.banner.visible)
	expect_equal(recovered.size(), 1)
	editor.free()


func test_save_as_adopts_the_new_file_and_preserves_undo_only_after_success() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var graph := _graph_file()
	var path := graph.resource_path
	var copy := path.get_basename() + "-copy.edgar-graph"
	editor.open_resource(graph)
	var view: GraphView = editor.graph_view
	var key := view.document.add_room(Vector2.ZERO)
	graph.minimum_room_distance = 4
	view._select(key)
	view.inspector.room_name.text = "Arrival"
	expect_equal(view.save_from_inspector(copy), OK)
	expect(editor.unsaved_status().contains(path))
	expect_empty(_read_graph(path).nodes)
	expect(_read_graph(copy).nodes.has("Arrival"))
	expect_equal(_read_graph(copy).minimum_room_distance, 4)
	expect_empty(graph.nodes)
	graph.take_over_path(copy)
	editor.on_resource_saved(graph)
	expect_equal(editor.open_files, [copy])
	expect_empty(editor.unsaved_status())
	expect(graph.nodes.has("Arrival"))
	view.undo()
	expect(editor.unsaved_status().contains(copy))
	expect(view.save_current_graph())
	expect(_read_graph(copy).nodes.has(key))
	expect_empty(_read_graph(path).nodes)
	editor.free()
	for file in [path, copy]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))


func test_close_all_releases_sessions_without_opening_intermediate_files() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var first := _graph_file()
	var second := _graph_file()
	editor.open_resource(second)
	editor.open_resource(first)
	editor.open_resource(second)
	var changes := []
	second.changed.connect(func(): changes.append(true))
	editor.graph_view.document.add_room(Vector2.ZERO)
	var opened := []
	editor.graph_view.canvas_changed.connect(func():
		if editor.graph_view.graph_resource == first:
			opened.append(true)
	)
	editor._on_files_popup_menu_id_pressed(1)
	expect_equal(changes, [true])
	expect_empty(opened)
	expect_empty(editor.open_files)
	expect_equal(_read_graph(second.resource_path).nodes.size(), 1)
	editor.open_resource(second)
	expect_not(editor.graph_view.document.history.has_undo())
	editor.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(first.resource_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(second.resource_path))


func test_reloading_keeps_unsaved_changes_and_undo_with_or_without_reselecting() -> void:
	for reselect in [true, false]:
		var view: GraphView = GRAPH.instantiate()
		Vest.get_tree().root.add_child(view)
		var first := _graph_file()
		var path := first.resource_path
		view.graph_resource = first
		view.document.add_room(Vector2.ZERO)
		var replacement := _read_graph(path).duplicate(true) as EdgarGraphResource
		replacement.take_over_path(path)
		expect(first.resource_path.is_empty())
		if reselect:
			view.graph_resource = replacement
		expect_equal(view.document.data.nodes.size(), 1)
		expect(view.save_current_graph())
		expect(view.graph_resource == replacement)
		expect_equal(replacement.nodes.size(), 1)
		expect_equal(_read_graph(path).nodes.size(), 1)
		view.graph_resource = _level()
		view.graph_resource = replacement
		view.undo()
		expect_empty(view.document.data.nodes)
		expect(view.save_current_graph())
		expect_empty(_read_graph(path).nodes)
		view.free()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_save_preserves_external_metadata_and_refuses_mixed_graph_revisions() -> void:
	var view: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(view)
	var graph := _graph_file()
	var path := graph.resource_path
	view.graph_resource = graph
	var doc := view.document
	var from := doc.add_room(Vector2.ZERO)
	var to := doc.add_room(Vector2(510, 60))
	expect(view.save_current_graph())
	doc.rename(from, "Entry")
	var external: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	external.edges.append({"from_node": from, "to_node": to})
	var file := FileAccess.open(path, FileAccess.WRITE)
	var changed := JSON.stringify(external)
	file.store_string(changed)
	file.close()
	expect_equal(doc.write(graph), ERR_BUSY)
	expect_equal(FileAccess.get_file_as_string(path), changed)
	expect(doc.data.nodes.has("Entry"))
	expect(graph.nodes.has(from))
	external.edges.clear()
	external.extra = "from another tool"
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(external))
	file.close()
	expect(view.save_current_graph())
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	expect_equal(saved.extra, "from another tool")
	expect(saved.nodes.has("Entry"))
	expect(GraphFile.is_valid(saved))
	view.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_reselecting_an_updated_resource_reopens_a_clean_document() -> void:
	var view: GraphView = GRAPH.instantiate()
	Vest.get_tree().root.add_child(view)
	var graph := _level()
	view.graph_resource = graph
	var nodes: Dictionary = graph.nodes
	nodes["New"] = {"edgar_layer": 0, "is_corridor_room": false}
	view.graph_resource = graph
	expect(view.graph_nodes.has("New"))
	expect_not(view.document.history.has_undo())
	view.free()


func test_undoing_an_inspector_edit_before_saving_restores_the_live_value() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var graph := _graph_file()
	var path := graph.resource_path
	editor.open_resource(graph)
	var view: GraphView = editor.graph_view
	graph.minimum_room_distance = 13
	view.undo()
	expect_equal(graph.minimum_room_distance, 0)
	expect_empty(editor.unsaved_status())
	expect_equal(view.save_from_inspector(path), OK)
	expect_equal(_read_graph(path).minimum_room_distance, 0)
	view.redo()
	expect_equal(graph.minimum_room_distance, 13)
	expect(editor.unsaved_status().contains(path))
	expect_equal(view.save_from_inspector(path), OK)
	expect_equal(_read_graph(path).minimum_room_distance, 13)
	editor.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_inspector_edits_preserve_unsaved_rooms_undo_and_the_live_graph() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var graph := _graph_file()
	var path := graph.resource_path
	editor.open_resource(graph)
	var view: GraphView = editor.graph_view
	var doc := view.document
	var key := doc.add_room(Vector2.ZERO)
	graph.minimum_room_distance = 6
	expect_equal(doc.data.minimum_room_distance, 6)
	expect_equal(view.graph_resource.minimum_room_distance, 6)
	expect(doc.is_dirty())
	graph.minimum_room_distance = 0
	expect_equal(doc.data.minimum_room_distance, 0)
	graph.minimum_room_distance = 8
	expect_equal(ResourceSaver.save(graph), OK)
	expect(editor.graph_view.save_current_graph())
	expect_equal(graph.nodes.size(), 1)
	expect(graph.nodes.has(key))
	expect_equal(_read_graph(path).minimum_room_distance, 8)
	expect(doc.history.has_undo())
	editor.graph_view.undo()
	expect(editor.graph_view.save_current_graph())
	expect_equal(_read_graph(path).minimum_room_distance, 0)
	expect_equal(_read_graph(path).nodes.size(), 1)
	editor.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_room_uids_display_the_resolved_file_and_prevent_duplicate_choices() -> void:
	var panel := _layer_editor()
	var uid := ResourceUID.path_to_uid(SHAFT)
	expect(uid.begins_with("uid://"))
	panel.refresh([[uid]], ["Ground"])
	var section := panel.layers_vbox.get_child(0)
	expect_not(section.warn_label.visible)
	expect_equal(section.files_vbox.get_child(0).path_label.text, SHAFT.get_file())
	var updates := []
	panel.layers_changed.connect(func(files, _names, _removed): updates.append(files))
	panel._on_add_pressed(0)
	panel.layer_file_dialog.file_selected.emit(SHAFT)
	expect_empty(updates)
	expect_equal(panel._layers, [[uid]])
	panel.get_viewport().free()


func test_unsaved_status_tracks_edits_undo_pending_input_and_successful_writes() -> void:
	var editor := MAIN.instantiate()
	Vest.get_tree().root.add_child(editor)
	var graph := _graph_file()
	var path := graph.resource_path
	editor.open_resource(graph)
	var view: GraphView = editor.graph_view
	expect_empty(editor.unsaved_status())
	var key := view.document.add_room(Vector2.ZERO)
	expect(editor.unsaved_status().contains(path))
	view.undo()
	expect_empty(editor.unsaved_status())
	view.redo()
	editor.save_all()
	expect_empty(editor.unsaved_status())
	view._select(key)
	view.inspector.room_name.text = "New entry"
	expect(editor.unsaved_status().contains(path))
	view.finish_edits()
	expect(view.document.data.nodes.has("New entry"))
	expect_not(_read_graph(path).nodes.has("New entry"))
	editor.save_all()
	expect_empty(editor.unsaved_status())
	expect(_read_graph(path).nodes.has("New entry"))
	view.graph_nodes["New entry"].position_offset += Vector2(42, 0)
	expect(editor.unsaved_status().contains(path))
	editor.free()
	expect_not(_read_graph(path).nodes["New entry"].position_offset.x == 42.0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
