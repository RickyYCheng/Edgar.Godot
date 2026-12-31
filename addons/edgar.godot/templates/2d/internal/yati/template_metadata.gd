# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@abstract
extends RefCounted
## Read room geometry without instantiating a scene or loading tile textures.

const DictionaryBuilder := preload("../../../../third_party/yati/DictionaryBuilder.gd")
const DataLoader := preload("../../../../third_party/yati/DataLoader.gd")
const PostProcessor := preload("post_processor.gd")


static func parse(template_path: String) -> Dictionary:
	var content: Variant = DataLoader.get_tiled_file_content(template_path, template_path.get_base_dir())
	if content == null:
		return {}
	var data: Variant = DictionaryBuilder.new().get_dictionary(content, template_path)
	return from_map(data) if data is Dictionary else {}


static func from_map(data: Dictionary) -> Dictionary:
	var tile := _vector(data.get("tilewidth"), data.get("tileheight"))
	if not tile.is_finite() or tile.x <= 0 or tile.y <= 0 or not data.get("layers") is Array:
		return {}
	var lnk: Dictionary = {}
	for layer in data.layers:
		if layer is Dictionary and layer.get("name") is String and layer.name == "lnk":
			lnk = layer
			break
	if not lnk.get("objects") is Array:
		return {}
	var operations := PostProcessor.parse_transformations(_property(lnk, "transformations"))
	if operations.is_empty():
		return {}

	# YATI projects object origins and their local points separately. Only
	# the anchor includes the layer offset. Polygon and door cells are local.
	var offset := _position(lnk) + _vector(lnk.get("offsetx", 0), lnk.get("offsety", 0))
	var projection := Transform2D.IDENTITY
	var orientation: Variant = data.get("orientation", "")
	if not orientation is String:
		return {}
	if orientation == "isometric":
		var height: Variant = data.get("height", 0)
		if not (height is float or height is int):
			return {}
		var slope := tile.x / (tile.y * 2.0)
		projection = Transform2D(Vector2(slope, 0.5), Vector2(-slope, 0.5), Vector2(height * tile.x * 0.5, 0))
		offset.x += (height * 0.5 - 0.5) * tile.x

	var anchor := Vector2.ZERO
	var boundary := PackedVector2Array()
	var doors: Array[PackedVector2Array] = []
	for object in lnk.objects:
		if not object is Dictionary:
			return {}
		var label: Variant = object.get("name", "")
		if not label is String:
			return {}
		var role := _property(object, "lnk")
		if label == "Anchor" or role == "anchor":
			anchor = (offset + projection * _position(object)) / tile
		elif label == "Boundary" or role == "boundary":
			boundary = _points(object, "polygon", projection, tile)
			if boundary.size() < 4:
				return {}
		elif role == "door":
			var line := _points(object, "polyline", projection, tile)
			if line.size() < 2:
				return {}
			doors.append(line)
	if boundary.is_empty() or not anchor.is_finite():
		return {}
	return {
		"anchor": anchor,
		"tile_size": tile,
		"lnk": {"boundary": boundary, "doors": doors, "transformations": operations},
	}


static func _points(object: Dictionary, key: String, projection: Transform2D, tile: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	if not object.get(key) is Array:
		return points
	var origin := projection * _position(object)
	for vertex in object[key]:
		if not vertex is Dictionary:
			return PackedVector2Array()
		var local := _vector(vertex.get("x"), vertex.get("y"))
		var point := (origin + projection.basis_xform(local)) / tile
		if not point.is_finite():
			return PackedVector2Array()
		points.append(point)
	return points


static func _vector(x: Variant, y: Variant) -> Vector2:
	if not (x is float or x is int) or not (y is float or y is int):
		return Vector2.INF
	return Vector2(x, y)


static func _position(object: Dictionary) -> Vector2:
	return _vector(object.get("x", 0), object.get("y", 0))


static func _property(object: Dictionary, key: String) -> String:
	if object.get("properties") is Array:
		for entry in object.properties:
			if entry is Dictionary and entry.get("name") is String and entry.name == key:
				return str(entry.get("value", ""))
	return ""
