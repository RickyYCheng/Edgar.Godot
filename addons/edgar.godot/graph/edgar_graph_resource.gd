# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
@icon("res://addons/edgar.godot/icons/edgar_graph.svg")
class_name EdgarGraphResource
extends Resource
## An editable room graph. Keep node names and layer order when saving a draft.
## For in-place collection edits call emit_changed() after the graph is consistent.

const GraphFile := preload("internal/graph_file.gd")

@export_storage var nodes: Dictionary = {}:
	set(value):
		nodes = value
		_notify_change()
@export_storage var edges: Array = []:
	set(value):
		edges = value
		_notify_change()
@export_storage var layers: Array = []:
	set(value):
		layers = value
		_notify_change()
@export_storage var layer_names: Array = ["Layer 1"]:
	set(value):
		layer_names = value
		_notify_change()

## Minimum separation between rooms in grid cells.
@export_range(0, 2147483647) var minimum_room_distance := 0:
	set(value):
		if minimum_room_distance != value:
			minimum_room_distance = value
			_notify_change()

@export_group("Room Template Repeat", "room_template_repeat_mode_")
## Used for rooms that inherit the graph's repeat policy.
@export_enum("Default:-1", "Allow Repeat:0", "No Immediate:1", "No Repeat:2")
var room_template_repeat_mode_default := 2:
	set(value):
		if room_template_repeat_mode_default != value:
			room_template_repeat_mode_default = value
			_notify_change()

## Apply this policy to every room. Default keeps per-room settings.
@export_enum("Default:-1", "Allow Repeat:0", "No Immediate:1", "No Repeat:2")
var room_template_repeat_mode_override := -1:
	set(value):
		if room_template_repeat_mode_override != value:
			room_template_repeat_mode_override = value
			_notify_change()

@export_storage var _extra: Dictionary = {}
var _updating := false


func _notify_change() -> void:
	if not _updating:
		emit_changed()


## Make a graph from JSON-compatible data. Incomplete drafts can be edited
## and saved before they have all the templates required for generation.
static func from_dictionary(data: Dictionary) -> EdgarGraphResource:
	var graph := EdgarGraphResource.new()
	return graph if graph.replace_data(data) else null


## Apply a complete edit as one change. Invalid input leaves the graph untouched.
func replace_data(data: Dictionary) -> bool:
	if not GraphFile.is_valid(data):
		return false
	_updating = true
	_extra = data.duplicate(true)
	nodes = _extra.nodes
	edges = _extra.edges
	layers = _extra.layers
	# Empty typed arrays from callers may have a non-string element type.
	layer_names = []
	layer_names.assign(_extra.get("layer_names", []))
	while layer_names.size() < maxi(1, layers.size()):
		var index := layer_names.size() + 1
		var fallback := str(ProjectSettings.get_setting("layer_names/edgar/layer_%d" % index, ""))
		layer_names.append(fallback if not fallback.is_empty() else "Layer %d" % index)
	minimum_room_distance = int(data.get("minimum_room_distance", 0))
	room_template_repeat_mode_default = 2 if data.get("room_template_repeat_mode_default") == null \
		else int(data.room_template_repeat_mode_default)
	room_template_repeat_mode_override = -1 if data.get("room_template_repeat_mode_override") == null \
		else int(data.room_template_repeat_mode_override)
	for key in GraphFile.FIELDS:
		_extra.erase(key)
	_updating = false
	emit_changed()
	return true


## Returns a view of the data including extension fields. Duplicate it deeply
## before editing if the original graph is shared by multiple consumers.
func get_edgar_graph_data() -> Dictionary:
	var result := _extra.duplicate()
	for field in GraphFile.FIELDS:
		result[field] = get(field)
	return result
