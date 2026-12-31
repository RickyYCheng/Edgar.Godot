# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends VBoxContainer

signal layers_changed(layers: Array, names: Array, deleted: int)

const SceneMetadata := preload("../../../kernel/internal/scene_metadata.gd")
const SceneTemplate := preload("../../../templates/2d/internal/scene_template.gd")
const LayerSection := preload("layer_section.gd")
const SECTION_SCENE := preload("layer_section.tscn")

@onready var layers_vbox: VBoxContainer = $"LayersScroll/LayersVBox"
@onready var layer_file_dialog: FileDialog = $"LayerFileDialog"
@onready var add_layer_button: Button = $LayersHeader/AddLayerButton

var _layers: Array = []
var _names: Array = []
var _picker_layer := -1
var _picker_file := -1


func _ready() -> void:
	layer_file_dialog.file_selected.connect(_on_layer_file_selected)
	layer_file_dialog.canceled.connect(_reset_picker)
	add_layer_button.pressed.connect(_on_add_layer)
	_update_theme()
	theme_changed.connect(_update_theme, CONNECT_DEFERRED)


func _update_theme() -> void:
	add_layer_button.icon = get_theme_icon("Add", "EditorIcons")


func has_pending_rename() -> bool:
	for section: LayerSection in layers_vbox.get_children():
		if section.has_pending_rename():
			return true
	return false


func finish_rename() -> void:
	for section: LayerSection in layers_vbox.get_children():
		section.finish_rename()


func refresh(layers: Array = [], names: Array = []) -> void:
	# A file choice belongs to the rows that opened it, even when the
	# next graph happens to have identical layers.
	if _picker_layer >= 0 and (not is_same(layers, _layers) or not is_same(names, _names)):
		_reset_picker()
		layer_file_dialog.hide()
	var same_rows := layers == _layers and names.size() == _names.size()
	var old_names := _names
	_layers = layers
	_names = names
	if same_rows:
		# Renaming a layer (including undo) keeps its fold state and scroll position.
		for i in names.size():
			if names[i] != old_names[i]:
				var section := layers_vbox.get_child(i) as LayerSection
				section.set_layer_name(names[i])
		return
	for child: LayerSection in layers_vbox.get_children():
		# Losing focus during removal must not rename a replacement row.
		child.add_pressed.disconnect(_on_add_pressed)
		child.browse_pressed.disconnect(_on_browse_pressed)
		child.remove_pressed.disconnect(_on_remove_pressed)
		child.rename_pressed.disconnect(_on_rename_pressed)
		child.delete_pressed.disconnect(_on_delete_pressed)
		layers_vbox.remove_child(child)
		child.queue_free()

	for i in names.size():
		var section: LayerSection = SECTION_SCENE.instantiate()
		layers_vbox.add_child(section)
		section.setup(i, names[i], layers[i] if i < layers.size() else [])
		section.delete_button.disabled = names.size() == 1
		section.add_pressed.connect(_on_add_pressed)
		section.browse_pressed.connect(_on_browse_pressed)
		section.remove_pressed.connect(_on_remove_pressed)
		section.rename_pressed.connect(_on_rename_pressed)
		section.delete_pressed.connect(_on_delete_pressed)


func _reset_picker() -> void:
	_picker_layer = -1
	_picker_file = -1


func _on_add_pressed(layer_index: int) -> void:
	if layer_index < 0 or layer_index >= _names.size():
		return
	_picker_layer = layer_index
	_picker_file = -1
	layer_file_dialog.popup_centered()


func _has_file(layer: int, file: int) -> bool:
	return layer >= 0 and layer < _layers.size() and file >= 0 and file < _layers[layer].size()


func _on_browse_pressed(layer_index: int, file_index: int) -> void:
	if not _has_file(layer_index, file_index):
		return
	_picker_layer = layer_index
	_picker_file = file_index
	layer_file_dialog.popup_centered()


func _on_remove_pressed(layer_index: int, file_index: int) -> void:
	if not _has_file(layer_index, file_index):
		return
	var layers := _copy_layers()
	layers[layer_index].remove_at(file_index)
	layers_changed.emit(layers, _names, -1)


func _on_layer_file_selected(path: String) -> void:
	var layer := _picker_layer
	var file := _picker_file
	_reset_picker()
	if path.is_empty() or layer < 0 or layer >= _names.size():
		return
	if file >= 0 and not _has_file(layer, file):
		return
	if layer < _layers.size():
		var selected := SceneMetadata.resolve(path)
		for reference: String in _layers[layer]:
			if SceneMetadata.resolve(reference) == selected:
				return
	if path.get_extension() in ["tscn", "scn"] and not SceneTemplate.has_room_metadata(path):
		push_warning("Edgar: missing room metadata (lnk, anchor or tile_size) in " + path)
		return
	var layers := _copy_layers()
	if file >= 0:
		layers[layer][file] = path
	else:
		layers[layer].append(path)
	layers_changed.emit(layers, _names, -1)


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
