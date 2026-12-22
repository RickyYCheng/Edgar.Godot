# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends VBoxContainer

signal layers_changed(layers: Array, names: Array, deleted: int)

const LayerSection := preload("layer_section.gd")
const SectionScene = preload("res://addons/edgar.godot/views/layer_section.tscn")

@onready var layers_vbox: VBoxContainer = $"LayersScroll/LayersVBox"
@onready var layer_file_dialog: FileDialog = $"LayerFileDialog"
@onready var add_layer_button: Button = $"AddLayerButton"

var _layers: Array = []
var _names: Array = []
var _current_layer_index: int = -1


func _ready() -> void:
	layer_file_dialog.file_selected.connect(_on_layer_file_selected)
	layers_vbox.add_theme_constant_override("separation", 6)
	add_layer_button.icon = get_theme_icon("Add", "EditorIcons")
	add_layer_button.tooltip_text = "Add layer"
	add_layer_button.pressed.connect(_on_add_layer)


func refresh(layers: Array = [], names: Array = []) -> void:
	if layers == _layers and names == _names:
		return
	_layers = layers
	_names = names
	for child in layers_vbox.get_children():
		layers_vbox.remove_child(child)
		child.queue_free()

	for i in names.size():
		var section: LayerSection = SectionScene.instantiate()
		layers_vbox.add_child(section)
		section.setup(i, names[i], layers[i] if i < layers.size() else [])
		section.add_pressed.connect(_on_add_pressed)
		section.browse_pressed.connect(_on_browse_pressed)
		section.remove_pressed.connect(_on_remove_pressed)
		section.rename_pressed.connect(_on_rename_pressed)
		section.delete_pressed.connect(_on_delete_pressed)


func _on_add_pressed(layer_index: int) -> void:
	_current_layer_index = layer_index
	layer_file_dialog.remove_meta("replace_index")
	layer_file_dialog.popup_centered()


func _on_browse_pressed(layer_index: int, file_index: int) -> void:
	_current_layer_index = layer_index
	layer_file_dialog.set_meta("replace_index", file_index)
	layer_file_dialog.popup_centered()


func _on_remove_pressed(layer_index: int, file_index: int) -> void:
	var layers := _copy_layers()
	if layer_index >= layers.size():
		return
	var files: Array = layers[layer_index]
	if file_index >= files.size():
		return
	files.remove_at(file_index)
	layers[layer_index] = files
	layers_changed.emit(layers, _names, -1)


func _on_layer_file_selected(path: String) -> void:
	if path.get_extension() in ["tscn", "scn"]:
		if not _validate_edgar_room_scene(path):
			return

	var layers := _copy_layers()
	if _current_layer_index < 0 or _current_layer_index >= layers.size():
		return
	var replace_index: int = layer_file_dialog.get_meta("replace_index", -1)
	layer_file_dialog.remove_meta("replace_index")
	if replace_index >= 0:
		if replace_index < layers[_current_layer_index].size():
			layers[_current_layer_index][replace_index] = path
	else:
		var files: Array = layers[_current_layer_index]
		if not path in files:
			files.append(path)
		layers[_current_layer_index] = files
	layers_changed.emit(layers, _names, -1)


## Validates that a .tscn/.scn scene conforms to the Edgar room convention:
## the root node must have "lnk", "anchor", and "tile_size" metadata.
func _validate_edgar_room_scene(path: String) -> bool:
	var scene: PackedScene = load(path)
	if scene == null:
		push_warning("Edgar: Failed to load scene: " + path)
		return false

	var state := scene.get_state()
	if state.get_node_count() == 0:
		push_warning("Edgar: Scene has no nodes: " + path)
		return false

	# Check root node (index 0) for required metadata
	var has_lnk := false
	var has_anchor := false
	var has_tile_size := false
	for i in range(state.get_node_property_count(0)):
		var prop_name: String = state.get_node_property_name(0, i)
		match prop_name:
			"metadata/lnk":
				has_lnk = true
			"metadata/anchor":
				has_anchor = true
			"metadata/tile_size":
				has_tile_size = true

	if not (has_lnk and has_anchor and has_tile_size):
		push_warning("Edgar: Scene does not conform to Edgar room convention (missing lnk/anchor/tile_size metadata): " + path)
		return false

	return true


func _on_add_layer() -> void:
	var names := _names.duplicate()
	names.append("Layer %d" % (names.size() + 1))
	var layers := _copy_layers()
	layers.append([])
	layers_changed.emit(layers, names, -1)


func _on_delete_pressed(layer_index: int) -> void:
	if _names.size() <= 1 or layer_index < 0 or layer_index >= _names.size():
		return
	var names := _names.duplicate()
	names.remove_at(layer_index)
	var layers := _copy_layers()
	layers.remove_at(layer_index)
	layers_changed.emit(layers, names, layer_index)


func _on_rename_pressed(layer_index: int, new_name: String) -> void:
	if layer_index < 0 or layer_index >= _names.size() or new_name.strip_edges().is_empty():
		return
	var names := _names.duplicate()
	names[layer_index] = new_name.strip_edges()
	layers_changed.emit(_layers, names, -1)


func _copy_layers() -> Array:
	var layers := _layers.duplicate(true)
	while layers.size() < _names.size():
		layers.append([])
	return layers
