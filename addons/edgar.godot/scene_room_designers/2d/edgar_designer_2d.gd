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
@icon("res://addons/edgar.godot/icons/designer.svg")
class_name EdgarDesigner2D
extends Node2D
## Author boundaries, doors and anchors in pixels. The room root stores the
## baked cell coordinates for generation without instantiating the scene.

@export_tool_button("Bake Room", "Save") var bake_button := bake
## Defaults to the unique %col layer or a sibling named col.
@export var source_layer: TileMapLayer
## Fallback for templates without a TileSet.
@export var tile_size := Vector2i(16, 16):
	get:
		var layer := source_layer
		if not is_instance_valid(layer):
			layer = get_node_or_null("%col") as TileMapLayer
		if not layer and get_parent():
			layer = get_parent().get_node_or_null("col") as TileMapLayer
		return layer.tile_set.tile_size if layer and layer.tile_set else tile_size.max(Vector2i.ONE)
## 0 identity, 1–3 quarter turns, 4–5 axis reflections, 6–7 diagonal reflections.
@export var transformations: PackedInt32Array = [0]


func _ready() -> void:
	if Engine.is_editor_hint():
		bake()
	else:
		hide()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		bake()


## No per-frame editor writes. Also callable by procedural template builders.
func bake() -> void:
	var room := owner as Node2D
	if not room:
		return
	var boundary := PackedVector2Array()
	var doors: Array[PackedVector2Array] = []
	var anchor := Vector2.ZERO
	var to_grid := Transform2D.IDENTITY.scaled(Vector2.ONE / Vector2(tile_size))
	for child in get_children():
		if not child is Node2D:
			continue
		var mapping: Transform2D = to_grid * child.get_relative_transform_to_parent(room)
		if child is EdgarBoundary2D and boundary.is_empty():
			boundary = mapping * (Transform2D(0, child.offset) * child.polygon)
		elif child is EdgarDoor2D:
			doors.append(mapping * child.points)
		elif child is EdgarAnchor2D:
			anchor = mapping.origin
		child.update_configuration_warnings()
	room.set_meta("lnk", {"boundary": boundary, "doors": doors, "transformations": transformations.duplicate()})
	room.set_meta("anchor", anchor)
	room.set_meta("tile_size", Vector2(tile_size))
	update_configuration_warnings()


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	var boundaries := 0
	var anchors := 0
	for child in get_children():
		if child is EdgarBoundary2D:
			boundaries += 1
		elif child is EdgarAnchor2D:
			anchors += 1
	if boundaries != 1:
		warnings.append("Add exactly one EdgarBoundary2D to define the room outline.")
	if anchors > 1:
		warnings.append("Only one EdgarAnchor2D can be used as the pivot.")
	if transformations.is_empty() or Array(transformations).any(func(id): return id < 0 or id > 7):
		warnings.append("Choose at least one transformation, with IDs from 0 to 7.")
	return warnings
