# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends EditorPlugin
## Copied only into a disposable editor host. Wait for the real class scan.

const GRAPH_PATH := "res://contract.edgar-graph"
const GRAPH_COPY := "res://recovered.edgar-graph"
var _checks := 0
var _failures := 0


func _process(_delta: float) -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args[0] not in ["write", "reopen"]:
		set_process(false)
		return
	if EditorInterface.get_resource_filesystem().is_scanning():
		return
	var pending := [&"EdgarGodotGenerator", &"EdgarRenderer2D", &"EdgarGodot", &"EdgarGraphResource",
		&"EdgarFogOfWar2D", &"EdgarFogDataFormat", &"EdgarLoadableRenderer2D"]
	for entry in ProjectSettings.get_global_class_list():
		pending.erase(StringName(entry["class"]))
	if not pending.is_empty():
		return
	set_process(false)
	await _frames(5)
	var runner := load("res://addons/edgar_editor_contract/verify.gd") as GDScript
	_check(Engine.is_editor_hint() and runner and runner.call(&"check"), "editor generation")
	_check_template(args[0] == "write")
	var modes := load("res://addons/edgar_editor_contract/inspect_modes.gd") as GDScript
	if _check(modes and modes.can_instantiate(), "load Inspector checks"):
		await modes.new().run(args[0] == "write", _check, _frames)
	await _check_graph(args[0] == "write")
	print("Editor contract ", args[0], " checks=", _checks, " failures=", _failures)
	# Let the editor finish its own shutdown with --quit-after. The host
	# requires the completion marker above as well as a successful exit.


func _check_template(create: bool) -> void:
	const SOURCE := "res://addons/edgar.godot/templates/2d/room_scene_2d.tscn"
	const COPY := "res://contract_room.tscn"
	var plugin := load("res://addons/edgar.godot/edgar.godot.gd") as GDScript
	if create:
		if not _check(not FileAccess.file_exists(COPY), "unused room fixture"):
			return
		_check(plugin.call(&"_save_room_template", SOURCE) == ERR_INVALID_PARAMETER, "protect source template")
		_check(plugin.call(&"_save_room_template", COPY) == OK, "create room scene")
		EditorInterface.get_resource_filesystem().update_file(COPY)
	var source_uid := ResourceLoader.get_resource_uid(SOURCE)
	var copy_uid := ResourceLoader.get_resource_uid(COPY)
	_check(source_uid != ResourceUID.INVALID_ID and copy_uid != ResourceUID.INVALID_ID and copy_uid != source_uid,
			"independent room scene UID")
	var packed := load(COPY) as PackedScene
	if not _check(packed and packed.can_instantiate(), "load saved room scene"):
		return
	var room := packed.instantiate()
	_check(room.get_node_or_null("lnk") != null and room.get_node("lnk").has_method("bake"), "template designer")
	_check(room.get_meta("anchor", null) == Vector2(8, 6), "saved template anchor")
	_check(room.get_meta("lnk", {}).get("doors", []).size() == 4, "saved room doors")
	var anchor := room.get_node("lnk/EdgarAnchor2D") as Marker2D
	for i in 2:
		add_child(room)
		_check(ProjectSettings.settings_changed.is_connected(anchor.queue_redraw), "mounted anchor tracks colors")
		remove_child(room)
		_check(not ProjectSettings.settings_changed.is_connected(anchor.queue_redraw), "detached anchor ignores colors")
	room.free()


func _check_graph(create: bool) -> void:
	var files := EditorInterface.get_resource_filesystem()
	var graph_script := load("res://addons/edgar.godot/graph/edgar_graph_resource.gd") as GDScript
	var graph: Resource = graph_script.new()
	var extensions := ResourceSaver.get_recognized_extensions(graph)
	_check(extensions[0] == "edgar-graph" and extensions.count("edgar-graph") == 1, "one default graph saver")
	_check("edgar-graph" not in ResourceSaver.get_recognized_extensions(Resource.new()), "ordinary resources unchanged")
	if create:
		if not _check(not FileAccess.file_exists(GRAPH_PATH), "unused fixture path"):
			return
		_check(ResourceSaver.save(graph, GRAPH_PATH) == OK, "save new graph")
		files.update_file(GRAPH_PATH)
		await _frames(4)
	if not _check(files.get_file_type(GRAPH_PATH) == "Resource", "indexed as a Resource"):
		return
	graph = load(GRAPH_PATH)
	if not _check(graph and graph.get_script() == graph_script, "load actual graph class"):
		return
	_check(ResourceLoader.get_resource_uid(GRAPH_PATH) != ResourceUID.INVALID_ID, "native UID")
	_check(not FileAccess.file_exists(GRAPH_PATH + ".import"), "no importer")
	EditorInterface.edit_resource(graph)
	await _frames(8)
	var ui := EditorInterface.get_inspector()
	_check(ui.get_edited_object() == graph, "Inspector object")
	var rows := {}
	for row: EditorProperty in ui.find_children("*", "EditorProperty", true, false):
		if row.get_edited_object() == graph:
			rows[String(row.get_edited_property())] = row
	for field in ["minimum_room_distance", "room_template_repeat_mode_default", "room_template_repeat_mode_override"]:
		if not _check(rows.has(field), "Inspector field " + field):
			return
	_check(not rows.has("nodes") and not rows.has("_extra"), "graph data belongs to the canvas")
	if create:
		var property: EditorProperty = rows.minimum_room_distance
		property.emit_changed(&"minimum_room_distance", 9)
		rows.room_template_repeat_mode_default.emit_changed(&"room_template_repeat_mode_default", 0)
		rows.room_template_repeat_mode_override.emit_changed(&"room_template_repeat_mode_override", 1)
		await _frames(3)
		_check(graph.get("minimum_room_distance") == 9, "Inspector applied edit")
		_check_draft(graph)
		_check(ResourceSaver.save(graph) == OK, "save existing graph")
	_check(graph.get("minimum_room_distance") == 9, "Inspector value after save or restart")
	_check(graph.get("room_template_repeat_mode_default") == 0 and graph.get("room_template_repeat_mode_override") == 1,
			"Inspector repeat policies after save or restart")
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(GRAPH_PATH))
	_check(document is Dictionary and document.get("minimum_room_distance") == 9, "one JSON source")
	_check(graph.get("nodes").size() == 1 and document.nodes.size() == 1, "canvas and Inspector edit saved together")
	if create:
		await _check_graph_selection(graph)
		await _check_conflict_on_disable()
	EditorInterface.inspect_object(null)
	await _frames(2)


func _check_graph_selection(graph: Resource) -> void:
	var other := load("res://examples/physics_streaming/belfry.edgar-graph")
	EditorInterface.edit_resource(other)
	await _frames(6)
	var inspector := EditorInterface.get_inspector()
	_check(inspector.get_edited_object() == other, "opening a graph follows its Inspector")
	for list: ItemList in EditorInterface.get_base_control().find_children("ItemList", "ItemList", true, false):
		if list.item_count != 2 or list.get_item_metadata(1) != other.resource_path:
			continue
		list.item_clicked.emit(1, Vector2.ZERO, MOUSE_BUTTON_MIDDLE)
		await _frames(4)
		_check(inspector.get_edited_object() == graph, "closing the current graph inspects its replacement")
		list.item_clicked.emit(0, Vector2.ZERO, MOUSE_BUTTON_MIDDLE)
		await _frames(4)
		_check(inspector.get_edited_object() == null, "closing the last graph clears its Inspector")
		return
	_check(false, "open graph list")


func _add_room() -> bool:
	var add: Button
	for button: Button in EditorInterface.get_base_control().find_children("*", "Button", true, false):
		if button.text == "Add room":
			add = button
			break
	if not _check(add != null, "Edgar toolbar opened for the graph"):
		return false
	add.pressed.emit()
	return true


func _check_draft(graph: Resource) -> void:
	if not _add_room():
		return
	var original := FileAccess.get_file_as_string(GRAPH_PATH)
	var outside: Dictionary = JSON.parse_string(original)
	outside.nodes = {"External": {}}
	var revision := JSON.stringify(outside)
	var file := FileAccess.open(GRAPH_PATH, FileAccess.WRITE)
	file.store_string(revision)
	file.close()
	_check(ResourceSaver.save(graph) == ERR_BUSY, "Inspector cannot overwrite a conflicting edit")
	_check(FileAccess.get_file_as_string(GRAPH_PATH) == revision, "preserved external revision")
	_check(ResourceSaver.save(graph, GRAPH_COPY) == OK, "save draft to a separate file")
	var copy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GRAPH_COPY))
	_check(copy.nodes.size() == 1 and not copy.nodes.has("External") and copy.minimum_room_distance == 9,
			"copy includes canvas and Inspector changes")
	_check(graph.resource_path == GRAPH_PATH and ResourceSaver.save(graph) == ERR_BUSY, "original still conflicted")
	_check(FileAccess.get_file_as_string(GRAPH_PATH) == revision, "copy left the source untouched")
	file = FileAccess.open(GRAPH_PATH, FileAccess.WRITE)
	file.store_string(original)
	file.close()


func _check_conflict_on_disable() -> void:
	EditorInterface.get_resource_filesystem().update_file(GRAPH_COPY)
	var graph := load(GRAPH_COPY)
	EditorInterface.edit_resource(graph)
	await _frames(8)
	if not _add_room():
		return
	var outside := JSON.stringify({"nodes": {"External": {}}, "edges": [], "layers": []})
	var file := FileAccess.open(GRAPH_COPY, FileAccess.WRITE)
	file.store_string(outside)
	file.close()
	# Real plugin removal cannot be vetoed by a failed save.
	EditorInterface.set_plugin_enabled("edgar.godot", false)
	await _frames(6)
	var draft := EditorInterface.get_inspector().get_edited_object() as Resource
	EditorInterface.set_plugin_enabled("edgar.godot", true)
	await _frames(8)
	_check(FileAccess.get_file_as_string(GRAPH_COPY) == outside, "disable left the changed file alone")
	if not _check(draft and draft != graph and draft.resource_path.is_empty() and draft.get_script() == graph.get_script(),
			"Inspector owns the unsaved draft after disable"):
		return
	_check(EditorInterface.get_inspector().get_edited_object() == draft, "draft still selected after reactivation")
	_check(draft.get("nodes").size() == 2 and graph.get("nodes").size() == 1, "recovered pending room")
	_check(ResourceSaver.get_recognized_extensions(draft).count("edgar-graph") == 1, "one saver after reactivation")
	const RECOVERY := "res://after-disable.edgar-graph"
	_check(ResourceSaver.save(draft, RECOVERY) == OK and load(RECOVERY).get("nodes").size() == 2,
			"saved a separate draft after reactivation")


func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> bool:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("FAIL: " + label)
	return ok
