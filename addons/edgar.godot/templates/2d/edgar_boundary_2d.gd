# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarBoundary2D
extends Polygon2D

const Palette := preload("../../internal/colors.gd")

# The native property omits white on save. A nullable override preserves it.
@export_storage var _editor_color: Variant:
	get: return _palette.override_color() if _palette else null
	set(value):
		if value is Color:
			color = value

var _palette: Palette


func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	if Engine.is_editor_hint():
		_palette = Palette.new(self, &"color", &"boundary_fill")


func _validate_property(property: Dictionary) -> void:
	if _palette and property.name == &"color":
		property.usage &= ~PROPERTY_USAGE_STORAGE


func _property_can_revert(property: StringName) -> bool:
	return property == &"color"


func _property_get_revert(property: StringName) -> Variant:
	return Palette.color(&"boundary_fill") if _property_can_revert(property) else null


func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray = []
	var pts := polygon
	if pts.size() < 4:
		warnings.append("Draw at least four corners with the polygon tool.")
	else:
		for i in range(pts.size()):
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			if a.is_equal_approx(b):
				warnings.append("Remove duplicate corner %d." % i)
			elif not _is_orthogonal(a, b):
				warnings.append("Edge %d→%d is not orthogonal (must be horizontal or vertical)." % [i, (i + 1) % pts.size()])
	return warnings


func _is_orthogonal(a: Vector2, b: Vector2) -> bool:
	return is_zero_approx(a.x - b.x) or is_zero_approx(a.y - b.y)


func _draw() -> void:
	if not Engine.is_editor_hint() or polygon.size() < 2:
		return
	var outline := Palette.color(&"outline")
	var valid := Palette.color(&"boundary_edge")
	var invalid := Palette.color(&"invalid_segment")
	for i in polygon.size():
		var a := polygon[i - 1] + offset
		var b := polygon[i] + offset
		var tint := valid if _is_orthogonal(a, b) else invalid
		draw_line(a, b, outline, 4.0, true)
		draw_line(a, b, tint, 2.0, true)
		draw_circle(a, 4.5, outline, true, -1, true)
		draw_circle(a, 3.0, tint, true, -1, true)
