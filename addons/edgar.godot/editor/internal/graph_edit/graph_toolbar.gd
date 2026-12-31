# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends HBoxContainer

signal focus_toggled(enabled: bool)

const GraphView := preload("graph_view.gd")

var _view: GraphView
var _undo: Button
var _redo: Button
var _add_room: Button
var _fit: Button
var _corridors: MenuButton
var _focus: Button


func setup(view: GraphView) -> void:
	_view = view
	add_child(VSeparator.new())
	_undo = _add("Undo", view.undo)
	_redo = _add("Redo", view.redo)
	_add_room = _add("Add room", view.add_at_center)
	_corridors = MenuButton.new()
	_corridors.text = "Corridors"
	_corridors.about_to_popup.connect(_build_menu)
	_corridors.get_popup().index_pressed.connect(_choose_corridor)
	add_child(_corridors)
	_fit = _add("Fit", view.frame_graph)
	_focus = Button.new()
	_focus.toggle_mode = true
	_focus.toggled.connect(focus_toggled.emit)
	_focus.flat = true
	_focus.tooltip_text = "Toggle files and template layers"
	add_child(_focus)
	_icons()
	theme_changed.connect(_icons)
	view.canvas_changed.connect(_refresh)


func _add(label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.flat = true
	button.pressed.connect(action)
	add_child(button)
	return button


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
