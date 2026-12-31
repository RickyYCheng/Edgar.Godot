# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends GraphNode

signal collapse_requested(key: String)

@onready var summary: Label = $Layer/Summary
@onready var layer_icon: TextureRect = $Layer/Icon

var key: String
@onready var collapse := Button.new()
@onready var type_icon := TextureRect.new()
@onready var pivot_marker := TextureRect.new()
var _corridor := false


func _ready() -> void:
	var bar := get_titlebar_hbox()
	for icon in [type_icon, pivot_marker]:
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(icon)
	bar.move_child(type_icon, 0)
	collapse.flat = true
	collapse.focus_mode = Control.FOCUS_NONE
	collapse.mouse_filter = Control.MOUSE_FILTER_STOP
	collapse.tooltip_text = "Collapse this corridor into its connection"
	collapse.pressed.connect(func(): collapse_requested.emit(key), CONNECT_DEFERRED)
	bar.add_child(collapse)
	_refresh_theme()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_refresh_theme()


func _refresh_theme() -> void:
	$Layer.custom_minimum_size.x = summary.get_theme_font_size("font_size") * 7
	_icon(type_icon, "NavigationLink2D" if _corridor else "GraphNode")
	_icon(layer_icon, "CanvasLayer")
	_icon(pivot_marker, "Anchor")
	collapse.icon = get_theme_icon("CollapseTree", "EditorIcons") if has_theme_icon("CollapseTree", "EditorIcons") else null
	collapse.text = "" if collapse.icon else "⌄"


func _icon(rect: TextureRect, icon: StringName) -> void:
	rect.texture = get_theme_icon(icon, "EditorIcons") if has_theme_icon(icon, "EditorIcons") else null


func display(id: String, room: Dictionary, layers: Array, collapsible: bool) -> void:
	key = id
	title = id
	var index := int(room.get("edgar_layer", 0))
	_corridor = bool(room.get("is_corridor_room", false))
	collapse.visible = collapsible
	pivot_marker.visible = room.get("is_pivot", false)
	summary.text = layers[index] if index >= 0 and index < layers.size() else "Missing layer"
	tooltip_text = ("Corridor" if _corridor else "Room") + " · " + title + "\n" + summary.text
	if pivot_marker.visible:
		tooltip_text += "\nLayout pivot"
	if _corridor and not collapsible:
		tooltip_text += "\nOnly a single corridor between two distinct rooms can be collapsed."
	_refresh_theme()
	reset_size()
