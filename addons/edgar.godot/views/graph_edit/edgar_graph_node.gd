# MIT License
#
# Copyright (c) 2025 RickyYC
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

@tool
class_name EdgarGraphNode
extends GraphNode

signal change_name(old_name: String, new_name: String)

@onready var room_type_button: OptionButton = $RoomTypeButton
@onready var edgar_layer_button: OptionButton = $EdgarLayerButton
@onready var is_pivot_button: CheckButton = $IsPivotButton
@onready var repeat_mode_button: OptionButton = $RepeatModeButton
@onready var line_edit: LineEdit = $LineEdit

var room_name: String:
	set(value):
		var previous := String(name)
		var candidate := value.strip_edges().validate_node_name()
		if candidate.is_empty() or _has_sibling(candidate):
			line_edit.text = previous
			return
		name = candidate
		room_name = name
		line_edit.text = room_name
		title = room_name
		if previous != room_name:
			change_name.emit(previous, room_name)


func _has_sibling(candidate: String) -> bool:
	for sibling in get_parent().get_children():
		if sibling != self and sibling.name == candidate:
			return true
	return false


func _ready() -> void:
	line_edit.focus_exited.connect(_finish_edit)
	line_edit.gui_input.connect(_name_input)


func _name_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		line_edit.text = room_name
		line_edit.release_focus()
		line_edit.accept_event()


func _finish_edit() -> void:
	room_name = line_edit.text


func refresh_layer_options(layer_names: Array) -> void:
	var previous := edgar_layer_button.selected
	edgar_layer_button.clear()
	for layer_name in layer_names:
		edgar_layer_button.add_item(str(layer_name))
	if not layer_names.is_empty():
		edgar_layer_button.select(clampi(previous, 0, layer_names.size() - 1))


func get_data() -> Dictionary:
	return {
		"position_offset": {"x": position_offset.x, "y": position_offset.y},
		"is_corridor_room": maxi(0, room_type_button.selected),
		"edgar_layer": maxi(0, edgar_layer_button.selected),
		"is_pivot": is_pivot_button.button_pressed,
		"repeat_mode": repeat_mode_button.selected - 1,
	}


func set_data(data: Dictionary) -> void:
	var pos: Dictionary = data.get("position_offset", {})
	position_offset = Vector2(pos.get("x", 0), pos.get("y", 0))
	room_type_button.select(clampi(int(data.get("is_corridor_room", 0)), 0, 1))
	if edgar_layer_button.item_count > 0:
		edgar_layer_button.select(clampi(int(data.get("edgar_layer", 0)), 0, edgar_layer_button.item_count - 1))
	is_pivot_button.button_pressed = data.get("is_pivot", false)
	repeat_mode_button.select(clampi(int(data.get("repeat_mode", -1)) + 1, 0, 3))


func _on_line_edit_text_submitted(_new_text: String) -> void:
	line_edit.release_focus()
