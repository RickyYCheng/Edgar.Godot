# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## Resolve every selected room before the first layer is cleared. Each layer
## receives separate template instances so post-processing can edit them.

const INTERRUPTED := "Edgar: the layout or a destination layer changed during rendering."
const FILTERS := {
	&"room_inclusions": TYPE_STRING, &"room_exceptions": TYPE_STRING,
	&"edgar_layer_inclusions": TYPE_INT, &"edgar_layer_exceptions": TYPE_INT,
	&"tile_inclusions": TYPE_VECTOR4I, &"tile_exceptions": TYPE_VECTOR4I,
}

class Room:
	var data: Dictionary
	var template: Node
	var placement: EdgarRoomTransform2D
	var pixels: Vector2
	var operation: int


class Target:
	var layer: TileMapLayer
	var rooms: Array[Room] = []
	var source_name: String
	var selected_tiles: Dictionary
	var include_only: bool
	var _parent: Node
	var _in_tree: bool

	func _init(destination: TileMapLayer) -> void:
		layer = destination
		# Clearing and room callbacks can change the layer's metadata. Use the
		# validated selection for this pass and pick up edits on the next one.
		source_name = layer.get_meta("tiled_layer", layer.name)
		var included: Dictionary = layer.get_meta("tile_inclusions", {})
		include_only = not included.is_empty()
		selected_tiles = included.duplicate() if include_only else layer.get_meta("tile_exceptions", {}).duplicate()
		_parent = layer.get_parent()
		_in_tree = layer.is_inside_tree()

	func available(layers: Array[TileMapLayer]) -> bool:
		return is_instance_valid(layer) and not layer.is_queued_for_deletion() \
				and layer.get_parent() == _parent and (not _in_tree or layer.is_inside_tree()) \
				and layer in layers


var targets: Array[Target] = []
var source: Dictionary
var interrupted := false
## Owned by the template proxy for this pass only.
var template_cache := {}


func _init(layout: Dictionary) -> void:
	source = layout


static func layout_issue(layout: Dictionary) -> String:
	if not layout.get("rooms") is Array or layout.rooms.is_empty():
		return "Edgar: generate a layout before rendering."
	for room in layout.rooms:
		if not _valid_room(room):
			return "Edgar: incomplete room in layout."
	return ""


func prepare(layers: Array[TileMapLayer], accepts: Callable, load_room: Callable, place: Callable) -> String:
	var error := layout_issue(source)
	if not error.is_empty():
		return error
	var rooms: Array = source.rooms.duplicate()
	var seen := {}
	for layer in layers:
		if is_instance_valid(layer) and not layer.is_queued_for_deletion() and not seen.has(layer):
			for key in FILTERS:
				if layer.has_meta(key):
					var issue := _filter_issue(layer.get_meta(key), FILTERS[key])
					if not issue.is_empty():
						return "Edgar: %s on layer %s %s." % [key, layer.name, issue]
			if typeof(layer.get_meta("tiled_layer", layer.name)) not in [TYPE_STRING, TYPE_STRING_NAME]:
				return "Edgar: tiled_layer on layer %s must be a name." % layer.name
			seen[layer] = true
			targets.append(Target.new(layer))
	if not layers.is_empty() and targets.is_empty():
		return "Edgar: none of the configured destination layers are available."

	for target in targets:
		for room in rooms:
			if interrupted or not target.available(layers):
				return INTERRUPTED
			var selected: bool = accepts.call(target.layer, room)
			if interrupted:
				return INTERRUPTED
			if not selected:
				continue
			var job := Room.new()
			job.data = room
			job.operation = room.transformation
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
			if not (pixels is Vector2 or pixels is Vector2i) or not Vector2(pixels).is_finite() \
					or pixels.x <= 0 or pixels.y <= 0:
				return "Edgar: invalid tile size in %s" % room.template
			job.pixels = Vector2(pixels)
			job.placement = place.call(room, boundary)
			target.rooms.append(job)
	template_cache.clear()
	return ""


static func _filter_issue(filter: Variant, key_type: int) -> String:
	if not filter is Dictionary:
		return "must be a dictionary"
	for key in filter:
		match key_type:
			TYPE_STRING:
				if not (key is String or key is StringName):
					return "expects room names"
			TYPE_INT:
				if not key is int or key < 0:
					return "expects non-negative integer layer indices"
			TYPE_VECTOR4I:
				if not key is Vector4i:
					return "expects Vector4i tile keys"
		if not valid_flag(filter[key]):
			return "expects Boolean values"
	return ""


static func valid_flag(value: Variant) -> bool:
	return value is bool or ((value is int or value is float) and (value == 0 or value == 1))


static func _valid_layer(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= Vector2i.MAX.x and value == int(value)


# A public query can run without a prepared plan. Check only the requested
# entries here so filtering N rooms does not rescan an N-entry dictionary.
static func matches_room(layer: TileMapLayer, room: Dictionary) -> bool:
	if not is_instance_valid(layer) or layer.is_queued_for_deletion():
		return false
	var id: Variant = room.get("room")
	var index: Variant = room.get("edgar_layer", 0)
	if not (id is String or id is StringName) or id.is_empty() or not _valid_layer(index):
		return false
	return _matches(id, layer.get_meta("room_inclusions", {}), layer.get_meta("room_exceptions", {})) \
			and _matches(int(index), layer.get_meta("edgar_layer_inclusions", {}), layer.get_meta("edgar_layer_exceptions", {}))


static func _matches(key: Variant, included: Variant, excluded: Variant) -> bool:
	if not included is Dictionary or not excluded is Dictionary:
		return false
	var include_only: bool = not included.is_empty()
	var flag: Variant = included.get(key, false) if include_only else excluded.get(key, false)
	return valid_flag(flag) and bool(flag) == include_only


static func _valid_room(room: Variant) -> bool:
	if not room is Dictionary:
		return false
	return room.get("room") is String and not room.room.is_empty() \
			and room.get("template") is String and not room.template.is_empty() \
			and room.get("transformation") is int and room.transformation >= 0 and room.transformation < 8 \
			and _valid_layer(room.get("edgar_layer", 0)) \
			and valid_flag(room.get("is_pivot", false)) \
			and EdgarRoomTransform2D.is_grid_point(room.get("position")) \
			and not EdgarRoomTransform2D.outline(room.get("outline")).is_empty()


static func boundary_of(link: Variant) -> PackedVector2Array:
	return EdgarRoomTransform2D.outline(link.get("boundary")) if link is Dictionary else PackedVector2Array()
