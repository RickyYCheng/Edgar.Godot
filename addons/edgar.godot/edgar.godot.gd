# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends EditorPlugin

const Palette := preload("internal/colors.gd")
const GraphLoader := preload("graph/edgar_graph_format_loader.gd")
const GraphSaver := preload("graph/edgar_graph_format_saver.gd")
const Graph := preload("graph/edgar_graph_resource.gd")
const GraphFile := preload("graph/internal/graph_file.gd")
const MAIN_VIEW_SCENE := "res://addons/edgar.godot/editor/internal/main_view.tscn"
const Kernel := preload("kernel/edgar_godot.gd")

var _bootstrap: GraphLoader
var _saver: GraphSaver
var _main_view: Control
var _main_dock
var _room_template_2d_file_dialog: EditorFileDialog


func _enter_tree() -> void:
	Palette.register()
	# A fresh editor may not have a global class cache for the first scan.
	if "edgar-graph" not in ResourceLoader.get_recognized_extensions_for_type("Resource"):
		_bootstrap = GraphLoader.new()
		ResourceLoader.add_resource_format_loader(_bootstrap)
	_install_saver()
	resource_saved.connect(_on_resource_saved)
	EditorInterface.get_resource_filesystem().script_classes_updated.connect(_classes_updated)

	if not _has_main_screen():
		# Own the main-screen dock instead of relying on the legacy screen wrapper.
		_main_dock = ClassDB.instantiate(&"EditorDock")
		_main_dock.title = _get_plugin_name()
		_main_dock.dock_icon = _get_plugin_icon()
		_main_dock.closable = false
		_main_dock.default_slot = ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_SLOT_MAIN_SCREEN")
		_main_dock.available_layouts = ClassDB.class_get_integer_constant(&"EditorDock", &"DOCK_LAYOUT_MAIN_SCREEN")
		call(&"add_dock", _main_dock)
		_main_dock.theme_changed.connect(_refresh_dock_icon, CONNECT_DEFERRED)
		_main_dock.visibility_changed.connect(_on_dock_visibility_changed)
		_on_dock_visibility_changed.call_deferred()

	if not ProjectSettings.has_setting(Kernel.PROXY_SETTING):
		ProjectSettings.set_setting(Kernel.PROXY_SETTING, Kernel.DEFAULT_PROXY)

	ProjectSettings.add_property_info({
		"name": Kernel.PROXY_SETTING,
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_FILE,
		"hint_string": "*.gd"
	})
	ProjectSettings.set_initial_value(Kernel.PROXY_SETTING, Kernel.DEFAULT_PROXY)

	add_tool_menu_item("Create Edgar Room Template Scene 2D", _on_create_room_template_2d)


func _disable_plugin() -> void:
	# Disabling a plugin cannot be vetoed by a failed save.
	if is_instance_valid(_main_view) and not _main_view.save_all():
		_main_view.recover_draft()


func _exit_tree() -> void:
	resource_saved.disconnect(_on_resource_saved)
	var files := EditorInterface.get_resource_filesystem()
	files.script_classes_updated.disconnect(_classes_updated)
	if files.filesystem_changed.is_connected(_ensure_view):
		files.filesystem_changed.disconnect(_ensure_view)
	if _bootstrap != null:
		ResourceLoader.remove_resource_format_loader(_bootstrap)
		_bootstrap = null
	if _saver != null:
		ResourceSaver.remove_resource_format_saver(_saver)
		_saver = null

	remove_tool_menu_item("Create Edgar Room Template Scene 2D")

	if is_instance_valid(_room_template_2d_file_dialog):
		_room_template_2d_file_dialog.queue_free()

	if is_instance_valid(_main_dock):
		_main_dock.theme_changed.disconnect(_refresh_dock_icon)
		_main_dock.visibility_changed.disconnect(_on_dock_visibility_changed)
		call(&"remove_dock", _main_dock)
		_main_dock.queue_free()
		_main_dock = null
	elif is_instance_valid(_main_view):
		_main_view.queue_free()
	_main_view = null


func _classes_updated() -> void:
	# The editor removes all script format instances after this signal.
	_bootstrap = null
	_saver = null
	_install_saver.call_deferred()


func _install_saver() -> void:
	if _saver == null and is_inside_tree():
		_saver = GraphSaver.new()
		_saver._editor_save = _save_graph
		ResourceSaver.add_resource_format_saver(_saver, true)


func _has_main_screen() -> bool:
	# Only older editors need the legacy main-screen registration.
	return not (ClassDB.class_exists(&"EditorDock") and ClassDB.class_has_integer_constant(&"EditorDock", &"DOCK_SLOT_MAIN_SCREEN"))


func _on_dock_visibility_changed() -> void:
	if is_instance_valid(_main_dock) and _main_dock.is_visible_in_tree():
		_ensure_view()


# Load scene dependencies only after the filesystem has indexed their UIDs.
# In particular, startup may still have paths from a previous installation.
func _ensure_view() -> void:
	if is_instance_valid(_main_view) or not is_inside_tree():
		return
	var files := EditorInterface.get_resource_filesystem()
	if files.get_file_type(MAIN_VIEW_SCENE).is_empty():
		if not files.filesystem_changed.is_connected(_ensure_view):
			files.filesystem_changed.connect(_ensure_view, CONNECT_ONE_SHOT)
		return
	var scene := load(MAIN_VIEW_SCENE) as PackedScene
	if not scene:
		return
	_main_view = scene.instantiate()
	_main_view.recovery_requested.connect(_recover_graph)
	if is_instance_valid(_main_dock):
		_main_dock.add_child(_main_view)
	else:
		EditorInterface.get_editor_main_screen().add_child(_main_view)


func _make_visible(next_visible: bool) -> void:
	if next_visible:
		_ensure_view()
	if is_instance_valid(_main_dock):
		if next_visible:
			_main_dock.make_visible()
	elif is_instance_valid(_main_view):
		_main_view.visible = next_visible


func _get_plugin_name() -> String:
	return "Edgar"


func _get_plugin_icon() -> Texture2D:
	# Use the main screen's current SVG palette, including live theme changes.
	var icon: Texture2D = preload("icons/edgar.svg")
	var native := EditorInterface.get_editor_theme().get_icon("2D", "EditorIcons") as DPITexture
	if native and icon is DPITexture:
		return DPITexture.create_from_string(icon.get_source(), native.base_scale, native.saturation, native.color_map)
	return icon


func _refresh_dock_icon() -> void:
	if is_instance_valid(_main_dock):
		_main_dock.dock_icon = _get_plugin_icon()


func _handles(object: Object) -> bool:
	return object is Graph and object.resource_path.ends_with(".edgar-graph")


func _apply_changes() -> void:
	if is_instance_valid(_main_view):
		_main_view.finish_edits()


func _get_unsaved_status(for_scene: String) -> String:
	if not for_scene.is_empty() or not is_instance_valid(_main_view):
		return ""
	return _main_view.unsaved_status()


func _save_external_data() -> void:
	# Godot also calls this during teardown after the user selected Discard.
	if is_instance_valid(_main_view) and not EditorInterface.is_exiting():
		_main_view.save_all()


# The native Inspector calls the format saver even if another editor failed
# to apply its changes. Use the same draft and conflict check for both routes.
func _save_graph(graph: Graph, path: String) -> Error:
	if is_instance_valid(_main_view) and _main_view.graph_view.graph_resource == graph:
		_main_view.finish_edits()
		return _main_view.graph_view.save_from_inspector(path)
	return GraphFile.write(path, graph.get_edgar_graph_data())


func _on_resource_saved(resource: Resource) -> void:
	if not _handles(resource):
		return
	if is_instance_valid(_main_view) and _main_view.graph_view.graph_resource == resource:
		_main_view.on_resource_saved(resource)
	elif EditorInterface.get_inspector().get_edited_object() == resource:
		# The FileSystem dock first inspects an unsaved resource. Only after
		# the dialog succeeds does it have a path the graph editor can open.
		EditorInterface.edit_resource(resource)


func _recover_graph(graph: Graph) -> void:
	push_warning("Edgar: use Save Resource As in the Inspector to keep the recovered graph.")
	# EditorInterface outlives the plugin when the user disables it.
	EditorInterface.inspect_object.call_deferred(graph)


func _edit(object: Object) -> void:
	if _handles(object):
		_ensure_view()
		if is_instance_valid(_main_view):
			_main_view.open_resource(object)


func _on_create_room_template_2d() -> void:
	if not is_instance_valid(_room_template_2d_file_dialog):
		_room_template_2d_file_dialog = EditorFileDialog.new()
		_room_template_2d_file_dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		_room_template_2d_file_dialog.access = EditorFileDialog.ACCESS_RESOURCES
		_room_template_2d_file_dialog.filters = PackedStringArray(["*.tscn ; Scene Files"])
		_room_template_2d_file_dialog.title = "Save Room Template Scene 2D As"
		_room_template_2d_file_dialog.current_file = "new_room_scene_2d.tscn"
		_room_template_2d_file_dialog.file_selected.connect(_on_room_template_2d_path_selected)
		EditorInterface.get_base_control().add_child(_room_template_2d_file_dialog)
	_room_template_2d_file_dialog.popup_centered_ratio(0.5)


func _on_room_template_2d_path_selected(target_path: String) -> void:
	var error := _save_room_template(target_path)
	if error != OK:
		push_error("Edgar: cannot create template at %s (%s)" % [target_path, error_string(error)])
		return
	EditorInterface.get_resource_filesystem().update_file(target_path)
	EditorInterface.open_scene_from_path(target_path)


static func _save_room_template(target_path: String) -> Error:
	const TEMPLATE := "res://addons/edgar.godot/templates/2d/room_scene_2d.tscn"
	if target_path == TEMPLATE or not target_path.begins_with("res://") or target_path.get_extension() != "tscn" \
			or ".." in target_path.split("/") or target_path.contains("\\"):
		return ERR_INVALID_PARAMETER
	var template := load(TEMPLATE) as PackedScene
	if not template:
		return ERR_CANT_OPEN
	# A new resource has its own identity and retains all template dependencies.
	return ResourceSaver.save(template.duplicate(), target_path)
