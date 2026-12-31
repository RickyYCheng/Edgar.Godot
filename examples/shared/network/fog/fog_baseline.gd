# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## The publisher's last complete view. Read only the regions changed since
## that publication, including cells that may have changed back.

var _previous: EdgarFogGrid
var _visibility: bool


func _init(grid: EdgarFogGrid, visibility: bool) -> void:
	_visibility = visibility
	_previous = EdgarFogGrid.new(grid.size)
	update(grid, [Rect2i(Vector2i.ZERO, grid.size)])


func matches(grid: EdgarFogGrid) -> bool:
	if _previous.size != grid.size or _previous.snapshot() != grid.snapshot():
		return false
	var all := Rect2i(Vector2i.ZERO, grid.size)
	return not _visibility or _previous.read_region(all, true) == grid.read_region(all, true)


func changes(grid: EdgarFogGrid, areas: Array[Rect2i], limit: int) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	for area in areas:
		var before := _previous.read_region(area)
		var after := grid.read_region(area)
		var old_sight := _previous.read_region(area, true) if _visibility else PackedByteArray()
		var new_sight := grid.read_region(area, true) if _visibility else PackedByteArray()
		for byte in after.size():
			var changed := before[byte] ^ after[byte]
			if _visibility:
				changed |= old_sight[byte] ^ new_sight[byte]
			if not changed:
				continue
			for bit in 8:
				if changed & (1 << bit):
					if result.size() >= limit:
						return areas
					var index := byte * 8 + bit
					var cell := Vector2i(index % area.size.x, index / area.size.x)
					result.append(Rect2i(area.position + cell, Vector2i.ONE))
	return result


func update(grid: EdgarFogGrid, areas: Array[Rect2i]) -> void:
	for area in areas:
		var sight := grid.read_region(area, true) if _visibility else PackedByteArray()
		_previous.restore_region(area, grid.read_region(area), sight)
