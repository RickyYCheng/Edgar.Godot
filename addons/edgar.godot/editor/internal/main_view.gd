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
@onready var minimum_room_distance_spinbox: SpinBox = %MinimumRoomDistanceSpinBox
@onready var repeat_default_option: OptionButton = %RepeatDefaultOption
@onready var repeat_override_option: OptionButton = %RepeatOverrideOption
@onready var property_collapse_button: Button = %PropertyCollapseButton
@onready var property_content: MarginContainer = %PropertyContent
@onready var property_header: PanelContainer = %PropertyHeader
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
	graph_view.settings_changed.connect(_refresh_settings)
	minimum_room_distance_spinbox.value_changed.connect(_on_room_distance_changed)
	repeat_default_option.item_selected.connect(_on_repeat_default_changed)
	repeat_override_option.item_selected.connect(_on_repeat_override_changed)
	property_collapse_button.pressed.connect(_on_property_collapse_toggle)
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().filesystem_changed.connect(_on_filesystem_changed)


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
		layers_scroll.add_theme_stylebox_override("panel", get_theme_stylebox("panel", "Panel"))

	if is_instance_valid(property_collapse_button):
		property_collapse_button.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")

	if is_instance_valid(property_header):
		var base := get_theme_color("base_color", "Editor")
		var contrast := get_theme_color("contrast_color", "Editor")
		var header_style := StyleBoxFlat.new()
		header_style.content_margin_left = 6
		header_style.content_margin_top = 2
		header_style.content_margin_right = 6
		header_style.content_margin_bottom = 2
		header_style.bg_color = base.lerp(contrast, 0.1)
		header_style.set_corner_radius_all(3)
		property_header.add_theme_stylebox_override("panel", header_style)
	_applying_theme = false


func open_resource(resource: EdgarGraphResource) -> void:
	if not resource:
		return
	graph_view.graph_resource = resource
	if graph_view.graph_resource != resource:
		return
	_active_path = resource.resource_path
	if _active_path not in open_files:
		open_files.append(_active_path)
	_refresh_settings()
	_refresh_files_list()
	_update_visibility()


func _refresh_settings() -> void:
	var data := graph_view.document.data
	layers_panel.refresh(data.layers, data.layer_names)
	minimum_room_distance_spinbox.set_value_no_signal(data.minimum_room_distance)
	repeat_default_option.select(int(data.room_template_repeat_mode_default) + 1)
	repeat_override_option.select(int(data.room_template_repeat_mode_override) + 1)


func _update_visibility() -> void:
	var has_resource: bool = graph_view.graph_resource != null
	banner.visible = not has_resource
	content.visible = has_resource
	save_all_button.disabled = not has_resource
	graph_toolbar.visible = has_resource


func _toggle_graph_focus(enabled: bool) -> void:
	$Margin/MainVBox/Content/SidePanel.visible = not enabled
	await get_tree().process_frame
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
		graph_view.save_current_graph()


func _on_room_distance_changed(value: float) -> void:
	_change_setting("minimum_room_distance", int(value))


func _on_repeat_default_changed(index: int) -> void:
	_change_setting("room_template_repeat_mode_default", index - 1)


func _on_repeat_override_changed(index: int) -> void:
	_change_setting("room_template_repeat_mode_override", index - 1)


func _change_setting(key: String, value: int) -> void:
	if graph_view.document:
		graph_view.document.set_option(key, value)
		graph_view.save_current_graph()


func _on_property_collapse_toggle() -> void:
	property_content.visible = not property_content.visible
	if property_content.visible:
		property_collapse_button.icon = get_theme_icon("GuiTreeArrowDown", "EditorIcons")
	else:
		property_collapse_button.icon = get_theme_icon("GuiTreeArrowRight", "EditorIcons")


func unsaved_status() -> String:
	if not graph_view.has_pending_edits():
		return ""
	return "Save changes to the Edgar graph %s?" % _active_path


func save_all() -> bool:
	# Inactive graphs have already been saved when switching files.
	var saved := graph_view.save_current_graph()
	_refresh_files_list()
	return saved


func recover_draft() -> bool:
	graph_view.finish_edits()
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
	if closing_current:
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
				return
			open_files.remove_at(index)
			graph_view.forget_graph(next)
		layers_panel.refresh()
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
