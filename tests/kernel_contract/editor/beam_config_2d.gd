# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name ContractBeamConfig2D
extends EdgarFogRevealConfig2D
## Example consumer in the disposable host. Only the preset needs a global
## name to appear in the resource picker.

@export var reach := 2:
	set(value):
		reach = value
		emit_changed()


func uses_blockers() -> bool:
	return true


func create_reveal() -> EdgarFogReveal2D:
	return Beam.new(reach)


class Beam extends EdgarFogReveal2D:
	var _reach: int
	var _last: Transform2D

	func _init(reach: int) -> void:
		_reach = reach

	func needs_update(_delta: float) -> bool:
		return transform != _last

	func paint(brush: EdgarFogBrush) -> void:
		_last = transform
		var step := Vector2i(transform.x.normalized().round())
		for i in _reach + 1:
			var next := cell + step * i
			brush.field.paint_circle(next)
			if blocker_query.is_valid() and blocker_query.call(next):
				break
