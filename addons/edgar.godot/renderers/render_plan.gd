# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Resolve every selected room before the first layer is cleared. Each layer
## receives separate template instances so post-processing can edit them.

const INTERRUPTED := "Edgar: the layout or a destination layer changed during rendering."
const FILTERS := [&"room_inclusions", &"room_exceptions", &"edgar_layer_inclusions",
		&"edgar_layer_exceptions", &"tile_inclusions", &"tile_exceptions"]

class Room:
	var data: Dictionary
	var template: Node
	var placement: EdgarRoomTransform2D
	var pixels: Vector2


class Target:
	var layer: TileMapLayer
	var rooms: Array[Room] = []
	var _parent: Node
	var _in_tree: bool

	func _init(destination: TileMapLayer) -> void:
		layer = destination
		_parent = layer.get_parent()
		_in_tree = layer.is_inside_tree()

	func available(layers: Array[TileMapLayer]) -> bool:
		return is_instance_valid(layer) and not layer.is_queued_for_deletion() \
				and layer.get_parent() == _parent and (not _in_tree or layer.is_inside_tree()) \
				and layer in layers


var targets: Array[Target] = []
var source: Dictionary
## Owned by the template proxy for this pass only.
var template_cache := {}


func _init(layout: Dictionary) -> void:
	source = layout


func prepare(layers: Array[TileMapLayer], accepts: Callable, load_room: Callable, place: Callable) -> String:
	if not source.get("rooms") is Array or source.rooms.is_empty():
		return "Edgar: generate a layout before rendering."
	var rooms: Array = source.rooms.duplicate()
	for room in rooms:
		if not _valid_room(room):
			return "Edgar: incomplete room in layout."
	var seen := {}
	for layer in layers:
		if is_instance_valid(layer) and not layer.is_queued_for_deletion() and not seen.has(layer):
			for key in FILTERS:
				if layer.has_meta(key) and not layer.get_meta(key) is Dictionary:
					return "Edgar: %s on layer %s must be a dictionary." % [key, layer.name]
			if typeof(layer.get_meta("tiled_layer", layer.name)) not in [TYPE_STRING, TYPE_STRING_NAME]:
				return "Edgar: tiled_layer on layer %s must be a name." % layer.name
			seen[layer] = true
			targets.append(Target.new(layer))

	for target in targets:
		for room in rooms:
			if not target.available(layers):
				return INTERRUPTED
			var selected: bool = accepts.call(target.layer, room)
			if not selected:
				continue
			var job := Room.new()
			job.data = room
			job.template = load_room.call(room.template)
			if not is_instance_valid(job.template):
				return "Edgar: could not load room %s" % room.template
			if job.template.get_parent() or job.template.is_inside_tree():
				return "Edgar: room loaders must return a detached instance for %s" % room.template
			# The instances stay alive through all synchronous callbacks.
			job.template.queue_free()
			var boundary := boundary_of(job.template.get_meta("lnk", {}))
			if boundary.is_empty():
				return "Edgar: missing room boundary in %s" % room.template
			var pixels: Variant = job.template.get_meta("origin_tile_size", job.template.get_meta("tile_size", Vector2.ONE))
			if not (pixels is Vector2 or pixels is Vector2i) or not Vector2(pixels).is_finite():
				return "Edgar: invalid tile size in %s" % room.template
			job.pixels = Vector2(pixels)
			job.placement = place.call(room, boundary)
			target.rooms.append(job)
	template_cache.clear()
	return ""


static func _valid_room(room: Variant) -> bool:
	return room is Dictionary and room.get("room") is String and room.get("template") is String \
			and room.get("transformation") is int and room.transformation >= 0 and room.transformation < 8 \
			and typeof(room.get("edgar_layer", 0)) in [TYPE_INT, TYPE_FLOAT] \
			and EdgarRoomTransform2D.is_grid_point(room.get("position")) \
			and not EdgarRoomTransform2D.outline(room.get("outline")).is_empty()


static func boundary_of(link: Variant) -> PackedVector2Array:
	return EdgarRoomTransform2D.outline(link.get("boundary")) if link is Dictionary else PackedVector2Array()
