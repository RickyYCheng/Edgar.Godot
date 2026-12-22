# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends HBoxContainer

signal focus_toggled(enabled: bool)

const GraphView := preload("edgar_graph_edit.gd")

var _view: GraphView
var _undo := Button.new()
var _redo := Button.new()
var _add_room := Button.new()
var _fit := Button.new()
var _corridors := MenuButton.new()
var _focus := Button.new()


func setup(view: GraphView) -> void:
	_view = view
	add_child(VSeparator.new())
	_add(_undo, "Undo", view.undo)
	_add(_redo, "Redo", view.redo)
	_add(_add_room, "Add room", view.add_at_center)
	_corridors.text = "Corridors"
	_corridors.about_to_popup.connect(_build_menu)
	_corridors.get_popup().index_pressed.connect(_choose_corridor)
	add_child(_corridors)
	_add(_fit, "Fit", view.frame_graph)
	_focus.toggle_mode = true
	_focus.toggled.connect(focus_toggled.emit)
	_focus.flat = true
	_focus.tooltip_text = "Toggle files and template layers"
	add_child(_focus)
	_icons()
	theme_changed.connect(_icons)
	view.canvas_changed.connect(_refresh)


func _add(button: Button, label: String, action: Callable) -> void:
	button.text = label
	button.flat = true
	button.pressed.connect(action)
	add_child(button)


func _icons() -> void:
	_undo.icon = get_theme_icon("RotateLeft", "EditorIcons")
	_redo.icon = get_theme_icon("RotateRight", "EditorIcons")
	_undo.text = ""
	_redo.text = ""
	_add_room.icon = get_theme_icon("Add", "EditorIcons")
	_corridors.icon = get_theme_icon("NavigationLink2D", "EditorIcons")
	_fit.icon = get_theme_icon("CenterView", "EditorIcons")
	_focus.icon = get_theme_icon("DistractionFree", "EditorIcons")


func _refresh() -> void:
	_corridors.disabled = _view.projection.corridors.is_empty()
	var history := _view.document.history
	_undo.disabled = not history.has_undo()
	_redo.disabled = not history.has_redo()
	_undo.tooltip_text = "Undo " + history.get_current_action_name().to_lower() if history.has_undo() else "Undo"
	_redo.tooltip_text = "Redo " + history.get_action_name(history.get_current_action() + 1).to_lower() if history.has_redo() else "Redo"


func _build_menu() -> void:
	var popup := _corridors.get_popup()
	popup.clear()
	popup.add_icon_item(get_theme_icon("ExpandTree", "EditorIcons"), "Expand all")
	popup.add_icon_item(get_theme_icon("CollapseTree", "EditorIcons"), "Collapse all")
	popup.add_separator()
	for key in _view.projection.corridors:
		popup.add_check_item(key)
		popup.set_item_checked(-1, not _view.projection.folded.has(key))
		popup.set_item_metadata(-1, key)


func _choose_corridor(index: int) -> void:
	if index <= 1:
		_view.show_all_corridors(index == 0)
		return
	var key: String = _corridors.get_popup().get_item_metadata(index)
	if _view.projection.folded.has(key):
		_view.expand_corridor(key)
	else:
		_view.collapse_corridor(key)
