# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends Control

signal recovery_requested(graph: EdgarGraphResource)

const GraphView := preload("graph_edit/graph_view.gd")
const GraphToolbar := preload("graph_edit/graph_toolbar.gd")
const LayersPanel := preload("layers/layers_panel.gd")
const GRAPH_ICON := preload("../../icons/edgar_graph.svg")

enum OpenAction { FILE = 100, QUICK }

# Banner (splash screen)
@onready var banner: Control = %Banner
@onready var banner_new_button: Button = %BannerNewButton
@onready var banner_open_button: Button = %BannerOpenButton

# Title bar
@onready var create_button: Button = %CreateButton
@onready var open_button: MenuButton = %OpenButton
@onready var save_all_button: Button = %SaveAllButton
@onready var version_label: Label = %VersionLabel

# Content
@onready var content: HSplitContainer = %Content
@onready var filter_edit: LineEdit = %FilterEdit
@onready var item_list: ItemList = %ItemList
@onready var graph_view: GraphView = %GraphView
@onready var graph_toolbar: GraphToolbar = %GraphToolbar
@onready var layers_panel: LayersPanel = $"Margin/MainVBox/Content/SidePanel/LayersSplit/LayersPanel"
@onready var layers_scroll: ScrollContainer = %LayersScroll

# Context menu
@onready var files_popup_menu: PopupMenu = %FilesPopupMenu

# Dialogs
@onready var new_dialog: FileDialog = $NewDialog
@onready var open_dialog: FileDialog = $OpenDialog
@onready var quick_open_dialog: ConfirmationDialog = $QuickOpenDialog
@onready var quick_open_filter: LineEdit = $QuickOpenDialog/VBox/FilterEdit
@onready var quick_open_list: ItemList = $QuickOpenDialog/VBox/QuickOpenList

# Open files tracking
var open_files: Array[String] = []
var _active_path := ""
var _quick_paths: PackedStringArray = []
var _applying_theme := false
var _finishing_edits := false


func _ready() -> void:
	var config := ConfigFile.new()
	config.load("res://addons/edgar.godot/plugin.cfg")
	version_label.text = "v" + config.get_value("plugin", "version")
	graph_toolbar.setup(graph_view)
	graph_toolbar.focus_toggled.connect(_toggle_graph_focus)
	_apply_theme()
	_update_visibility()
	open_button.get_popup().id_pressed.connect(_on_open_menu_id_pressed)
	layers_panel.layers_changed.connect(_on_layers_changed)
	graph_view.settings_changed.connect(_refresh_layers)


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().filesystem_changed.connect(_on_filesystem_changed)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(_on_filesystem_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_apply_theme()


func _apply_theme() -> void:
	if _applying_theme:
		return
	_applying_theme = true

	create_button.icon = get_theme_icon("New", "EditorIcons")
	create_button.tooltip_text = "Create a new file"

	open_button.icon = get_theme_icon("Load", "EditorIcons")
	open_button.tooltip_text = "Open a file"

	save_all_button.icon = get_theme_icon("Save", "EditorIcons")
	save_all_button.text = "Save"
	save_all_button.tooltip_text = "Save the current graph"

	banner_new_button.icon = get_theme_icon("New", "EditorIcons")
	banner_open_button.icon = get_theme_icon("Load", "EditorIcons")

	if is_instance_valid(filter_edit):
		filter_edit.right_icon = get_theme_icon("Search", "EditorIcons")
	if is_instance_valid(item_list):
		item_list.add_theme_stylebox_override("panel", get_theme_stylebox("panel", "Panel"))

	if is_instance_valid(layers_scroll):
		layers_scroll.custom_minimum_size.x = 17 * filter_edit.get_theme_font_size("font_size")
		layers_scroll.add_theme_stylebox_override("panel", get_theme_stylebox("panel", "Panel"))
	_applying_theme = false


func open_resource(resource: EdgarGraphResource) -> void:
	if not resource:
		return
	if graph_view.graph_resource != resource:
		finish_edits()
	graph_view.graph_resource = resource
	if graph_view.graph_resource != resource:
		return
	_active_path = resource.resource_path
	if _active_path not in open_files:
		open_files.append(_active_path)
	_refresh_layers()
	_refresh_files_list()
	_update_visibility()


func _refresh_layers() -> void:
	var data := graph_view.document.data
	layers_panel.refresh(data.layers, data.layer_names)


func _update_visibility() -> void:
	var has_resource: bool = graph_view.graph_resource != null
	banner.visible = not has_resource
	content.visible = has_resource
	save_all_button.disabled = not has_resource
	graph_toolbar.visible = has_resource


func _toggle_graph_focus(enabled: bool) -> void:
	$Margin/MainVBox/Content/SidePanel.visible = not enabled
	var current := graph_view.document
	await get_tree().process_frame
	if is_inside_tree() and graph_view.document == current:
		graph_view.frame_graph()


func _refresh_files_list() -> void:
	item_list.clear()
	var query := filter_edit.text.strip_edges().to_lower()
	for path: String in open_files:
		if not query.is_empty() and query not in path.to_lower():
			continue
		var index := item_list.add_item(path.get_file(), GRAPH_ICON)
		item_list.set_item_metadata(index, path)
		item_list.set_item_tooltip(index, path)
		if path == _active_path:
			item_list.select(index)


func _on_layers_changed(layers: Array, names: Array, deleted: int) -> void:
	if graph_view.document:
		graph_view.document.set_layers(layers, names, deleted)
		if not _finishing_edits:
			graph_view.save_current_graph()


func finish_edits() -> void:
	# Inspector saves and file switches already own the write. Finish the
	# focused layer first without entering ResourceSaver a second time.
	_finishing_edits = true
	layers_panel.finish_rename()
	graph_view.finish_edits()
	_finishing_edits = false


func unsaved_status() -> String:
	if not graph_view.has_pending_edits() and not layers_panel.has_pending_rename():
		return ""
	return "Save changes to the Edgar graph %s?" % _active_path


func save_all() -> bool:
	# Inactive graphs have already been saved when switching files.
	finish_edits()
	var saved := graph_view.save_current_graph()
	_refresh_files_list()
	return saved


func recover_draft() -> bool:
	finish_edits()
	var draft := EdgarGraphResource.from_dictionary(graph_view.document.snapshot(graph_view.graph_resource))
	if not draft:
		push_warning("Edgar: cannot recover an invalid graph draft.")
		return false
	recovery_requested.emit(draft)
	return true


func close_file(path: String) -> void:
	_close_files([path])


func _close_files(paths: Array[String]) -> void:
	if paths.is_empty():
		return
	var closing_current := _active_path in paths
	var inspecting_current := closing_current and Engine.is_editor_hint() \
			and EditorInterface.get_inspector().get_edited_object() == graph_view.graph_resource
	if closing_current:
		finish_edits()
		var exists := FileAccess.file_exists(_active_path)
		if not exists and graph_view.has_pending_edits() and not recover_draft():
			return
		if not graph_view.close_graph(exists):
			return
	# Prune the whole batch before selecting a replacement. Never open a
	# deleted file or a tab that is about to close.
	var index := 0
	var remaining: Array[String] = []
	for path in open_files:
		if path == _active_path:
			index = remaining.size()
		if path in paths:
			graph_view.forget_graph(path)
		else:
			remaining.append(path)
	open_files = remaining
	if closing_current:
		_active_path = ""
		while not open_files.is_empty():
			index = mini(index, open_files.size() - 1)
			var next := open_files[index]
			var resource := _load_graph(next)
			if resource:
				open_resource(resource)
				if inspecting_current:
					EditorInterface.inspect_object(resource, "", true)
				return
			open_files.remove_at(index)
			graph_view.forget_graph(next)
		layers_panel.refresh()
		if inspecting_current:
			EditorInterface.inspect_object(null)
	_refresh_files_list()
	_update_visibility()


func on_resource_saved(resource: Resource) -> void:
	if resource == graph_view.graph_resource and resource.resource_path != _active_path \
			and resource.resource_path.ends_with(".edgar-graph"):
		var doc := graph_view.document
		doc.accept_save(graph_view.graph_resource, doc.snapshot(graph_view.graph_resource))
		_on_filesystem_changed()


func _on_filesystem_changed() -> void:
	# Godot may update resource_path on a move, or clear it on deletion.
	# Keep the last known path until the file list has been reconciled.
	if graph_view.graph_resource:
		var path := graph_view.graph_resource.resource_path
		if path != _active_path and not path.is_empty() and FileAccess.file_exists(path):
			var index := open_files.find(_active_path)
			if path in open_files:
				open_files.erase(_active_path)
			elif index >= 0:
				open_files[index] = path
			_active_path = path
			graph_view.document.path = path
			_refresh_files_list()
	_close_files(open_files.filter(func(path): return not FileAccess.file_exists(path)))


func _load_graph(path: String) -> EdgarGraphResource:
	if not FileAccess.file_exists(path):
		return null
	return ResourceLoader.load(path, "EdgarGraphResource") as EdgarGraphResource


func _edit_graph(path: String) -> void:
	var resource := _load_graph(path)
	if resource:
		EditorInterface.edit_resource(resource)


func _create_empty_file(path: String) -> void:
	var error := ResourceSaver.save(EdgarGraphResource.new(), path)
	if error != OK:
		push_error("Edgar: cannot create graph at %s (%s)" % [path, error_string(error)])
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	_edit_graph(path)


#region Title bar


func _on_create_button_pressed() -> void:
	new_dialog.current_file = "untitled"
	new_dialog.popup_centered()


func _on_save_all_button_pressed() -> void:
	save_all()


func _on_open_button_about_to_popup() -> void:
	_build_open_menu()


func _on_open_menu_id_pressed(id: int) -> void:
	match id:
		OpenAction.FILE:
			open_dialog.popup_centered()
		OpenAction.QUICK:
			_build_quick_open()
			quick_open_dialog.popup_centered()


func _build_open_menu() -> void:
	var menu := open_button.get_popup()
	menu.clear()
	menu.add_icon_item(get_theme_icon("Load", "EditorIcons"), "Open...", OpenAction.FILE)
	menu.add_icon_item(get_theme_icon("Load", "EditorIcons"), "Quick Open...", OpenAction.QUICK)


func _build_quick_open() -> void:
	quick_open_filter.text = ""
	quick_open_filter.right_icon = get_theme_icon("Search", "EditorIcons")
	quick_open_list.add_theme_stylebox_override("panel", get_theme_stylebox("panel", "Panel"))
	_quick_paths.clear()
	_collect_graphs(EditorInterface.get_resource_filesystem().get_filesystem())
	_quick_paths.sort()
	_on_quick_open_filter_changed("")
	quick_open_filter.grab_focus.call_deferred()


func _collect_graphs(directory: EditorFileSystemDirectory) -> void:
	for i in directory.get_file_count():
		var path := directory.get_file_path(i)
		if path.ends_with(".edgar-graph"):
			_quick_paths.append(path)
	for i in directory.get_subdir_count():
		_collect_graphs(directory.get_subdir(i))


func _on_quick_open_filter_changed(new_text: String) -> void:
	quick_open_list.clear()
	var query := new_text.strip_edges().to_lower()
	for path in _quick_paths:
		var caption := path.trim_prefix("res://").trim_suffix(".edgar-graph")
		if query.is_empty() or query in caption.to_lower():
			var index := quick_open_list.add_item(caption, GRAPH_ICON)
			quick_open_list.set_item_metadata(index, path)
	if quick_open_list.item_count > 0:
		quick_open_list.select(0)


func _on_quick_open_confirmed() -> void:
	var selected := quick_open_list.get_selected_items()
	if selected.size() > 0:
		var path: String = quick_open_list.get_item_metadata(selected[0])
		_edit_graph(path)


func _on_quick_open_item_activated(index: int) -> void:
	if index < 0 or index >= quick_open_list.item_count:
		return
	var path: String = quick_open_list.get_item_metadata(index)
	quick_open_dialog.hide()
	_edit_graph(path)


#endregion


#region Banner buttons


func _on_banner_new_pressed() -> void:
	new_dialog.current_file = "untitled"
	new_dialog.popup_centered()


func _on_banner_open_pressed() -> void:
	_build_quick_open()
	quick_open_dialog.popup_centered()


#endregion


#region New dialog (Create)


func _on_new_dialog_file_selected(path: String) -> void:
	if path.get_extension() != "edgar-graph":
		path = path.trim_suffix(".") + ".edgar-graph"
	if FileAccess.file_exists(path):
		push_warning("Edgar: the graph already exists. Choose a different name.")
		return
	_create_empty_file(path)


#endregion


#region Open dialog


func _on_open_dialog_file_selected(path: String) -> void:
	_edit_graph(path)


#endregion


#region Files list


func _on_files_list_item_clicked(index: int, _at_position: Vector2, mouse_button: int) -> void:
	if index < 0 or index >= item_list.item_count:
		return

	var path: String = item_list.get_item_metadata(index)

	if mouse_button == MOUSE_BUTTON_LEFT or mouse_button == MOUSE_BUTTON_RIGHT:
		_edit_graph(path)

	if mouse_button == MOUSE_BUTTON_RIGHT:
		files_popup_menu.position = get_viewport().get_mouse_position()
		files_popup_menu.popup()

	if mouse_button == MOUSE_BUTTON_MIDDLE:
		close_file(path)


func _on_files_list_item_activated(index: int) -> void:
	if index >= 0 and index < item_list.item_count:
		var path: String = item_list.get_item_metadata(index)
		_edit_graph(path)


func _on_filter_edit_text_changed(_new_text: String) -> void:
	_refresh_files_list()


#endregion


#region Files context menu


func _on_files_popup_menu_id_pressed(id: int) -> void:
	if graph_view.graph_resource == null:
		return
	var current_path := _active_path

	match id:
		0:  # Close
			close_file(current_path)
		1:  # Close All
			_close_files(open_files)
		2:  # Close Others
			_close_files(open_files.filter(func(path): return path != current_path))
		3:  # Copy Path
			DisplayServer.clipboard_set(current_path)
		4:  # Show in FileSystem
			EditorInterface.get_file_system_dock().navigate_to_path(current_path)


func _on_files_popup_menu_about_to_popup() -> void:
	files_popup_menu.clear()
	files_popup_menu.add_icon_item(get_theme_icon("Close", "EditorIcons"), "Close", 0)
	files_popup_menu.add_icon_item(get_theme_icon("CloseScene", "EditorIcons"), "Close All", 1)
	files_popup_menu.add_icon_item(get_theme_icon("GuiClose", "EditorIcons"), "Close Others", 2)
	files_popup_menu.add_separator()
	files_popup_menu.add_icon_item(get_theme_icon("ActionCopy", "EditorIcons"), "Copy Path", 3)
	files_popup_menu.add_icon_item(get_theme_icon("ShowInFileSystem", "EditorIcons"), "Show in FileSystem", 4)


#endregion
