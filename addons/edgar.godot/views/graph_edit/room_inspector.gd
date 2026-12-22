# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends HFlowContainer

signal rename_requested(key: String, new_name: String)
signal property_changed(key: String, field: String, value: Variant)

@onready var room_name: LineEdit = $Name
@onready var room_type: OptionButton = $Type
@onready var layer: OptionButton = $Layer
@onready var repeat_mode: OptionButton = $Repeat
@onready var pivot: Button = $Pivot

var key := ""


func _ready() -> void:
	_icons()
	theme_changed.connect(_icons)
	room_name.custom_maximum_size.x = 22 * room_name.get_theme_font_size("font_size")
	room_name.text_submitted.connect(func(_value): room_name.release_focus())
	room_name.focus_exited.connect(finish_rename)
	room_type.item_selected.connect(func(i): property_changed.emit(key, "is_corridor_room", i == 1))
	layer.item_selected.connect(func(i): property_changed.emit(key, "edgar_layer", i))
	repeat_mode.item_selected.connect(func(i): property_changed.emit(key, "repeat_mode", i - 1))
	pivot.toggled.connect(func(value): property_changed.emit(key, "is_pivot", value))


func _icons() -> void:
	if has_theme_icon("Pin", "EditorIcons"):
		pivot.icon = get_theme_icon("Pin", "EditorIcons")
		pivot.text = ""
		room_type.set_item_icon(0, get_theme_icon("GraphNode", "EditorIcons"))
		room_type.set_item_icon(1, get_theme_icon("NavigationLink2D", "EditorIcons"))


func inspect(id: String, data: Dictionary) -> void:
	if id != key or not room_name.has_focus():
		room_name.text = id
	key = id
	visible = not key.is_empty()
	if not visible:
		return
	var room: Dictionary = data.nodes[id]
	room_type.select(int(bool(room.get("is_corridor_room", false))))
	layer.clear()
	for label in data.layer_names:
		layer.add_item(label)
	var index := int(room.get("edgar_layer", 0))
	layer.select(index if index >= 0 and index < layer.item_count else -1)
	repeat_mode.select(clampi(int(room.get("repeat_mode", -1)) + 1, 0, 3))
	pivot.set_pressed_no_signal(room.get("is_pivot", false))


func finish_rename() -> void:
	if key.is_empty() or room_name.text == key:
		return
	var candidate := room_name.text.strip_edges()
	room_name.text = key
	if candidate != key and not candidate.is_empty():
		rename_requested.emit(key, candidate)
