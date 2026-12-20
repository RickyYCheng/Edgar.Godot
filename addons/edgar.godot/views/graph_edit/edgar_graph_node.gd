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
	var rename := Button.new()
	rename.flat = true
	rename.tooltip_text = "Rename room"
	if has_theme_icon("Edit", "EditorIcons"):
		rename.icon = get_theme_icon("Edit", "EditorIcons")
	else:
		rename.text = "✎"
	rename.pressed.connect(_edit_name)
	get_titlebar_hbox().add_child(rename)
	line_edit.focus_exited.connect(_finish_edit)
	line_edit.gui_input.connect(_name_input)
	is_pivot_button.toggled.connect(_style.unbind(1))
	room_type_button.item_selected.connect(_style.unbind(1))
	_style()


func _style() -> void:
	var accent := Color("6eceb8") if room_type_button.selected == 0 else Color("94acff")
	if is_pivot_button.button_pressed:
		accent = Color("ffc46b")
	var base := get_theme_color("base_color", "Editor") if has_theme_color("base_color", "Editor") else Color("30344a")
	var text_color := get_theme_color("font_color", "Label")
	for box_name in ["panel", "panel_selected", "titlebar", "titlebar_selected"]:
		var box := StyleBoxFlat.new()
		var header: bool = box_name.begins_with("titlebar")
		var selected_box: bool = box_name.ends_with("_selected")
		box.bg_color = base.lerp(accent, 0.24 if header else 0.04)
		box.border_color = accent if selected_box else base.lerp(accent, 0.48)
		box.set_border_width_all(2 if selected_box else 1)
		box.set_content_margin_all(7)
		if header:
			box.corner_radius_top_left = 8
			box.corner_radius_top_right = 8
			box.border_width_bottom = 0
			box.border_width_top = 3
		else:
			box.corner_radius_bottom_left = 8
			box.corner_radius_bottom_right = 8
			box.border_width_top = 0
		add_theme_stylebox_override(box_name, box)
	add_theme_color_override("title_color", text_color)
	set_slot_color_left(0, accent)
	set_slot_color_right(0, accent)


func _edit_name() -> void:
	line_edit.show()
	line_edit.grab_focus()
	line_edit.select_all()


func _name_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		line_edit.text = room_name
		line_edit.release_focus()
		line_edit.accept_event()


func _finish_edit() -> void:
	room_name = line_edit.text
	line_edit.hide()
	reset_size()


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
	_style()


func _on_line_edit_text_submitted(_new_text: String) -> void:
	line_edit.release_focus()
