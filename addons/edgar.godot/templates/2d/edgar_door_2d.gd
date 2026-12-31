# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarDoor2D
extends Line2D

const Palette := preload("../../internal/colors.gd")

# The native property omits white on save. A nullable override preserves it.
@export_storage var _editor_color: Variant:
	get: return _palette.override_color() if _palette else null
	set(value):
		if value is Color:
			default_color = value

var _palette: Palette


func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	if Engine.is_editor_hint():
		_palette = Palette.new(self, &"default_color", &"door")


func _validate_property(property: Dictionary) -> void:
	if _palette and property.name == &"default_color":
		property.usage &= ~PROPERTY_USAGE_STORAGE


func _property_can_revert(property: StringName) -> bool:
	return property == &"default_color"


func _property_get_revert(property: StringName) -> Variant:
	return Palette.color(&"door") if _property_can_revert(property) else null


func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray = []
	var pts := points
	if pts.size() < 2:
		warnings.append("Draw an opening with at least two points.")
	else:
		for i in range(pts.size() - 1):
			if pts[i].is_equal_approx(pts[i + 1]):
				warnings.append("Door segment %d has zero length." % i)
			elif not _is_orthogonal(pts[i], pts[i + 1]):
				warnings.append("Segment %d→%d is not orthogonal (must be horizontal or vertical)." % [i, i + 1])
	return warnings


func _is_orthogonal(a: Vector2, b: Vector2) -> bool:
	return is_zero_approx(a.x - b.x) or is_zero_approx(a.y - b.y)


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var outline := Palette.color(&"outline")
	var valid := Palette.color(&"door_end")
	var invalid := Palette.color(&"invalid_segment")
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var normal := a.direction_to(b).orthogonal() * 7
		var tint := valid if _is_orthogonal(a, b) else invalid
		for end in [a, b]:
			draw_line(end - normal, end + normal, outline, 6, true)
			draw_line(end - normal, end + normal, tint, 3, true)
