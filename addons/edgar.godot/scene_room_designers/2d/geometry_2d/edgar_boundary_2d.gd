# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarBoundary2D
extends Polygon2D

func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	
	if Engine.is_editor_hint() \
	and color == Color.WHITE:
		color = Color("55dfbd29")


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
	for i in polygon.size():
		var a := polygon[i - 1] + offset
		var b := polygon[i] + offset
		var tint := Color("65efd1") if _is_orthogonal(a, b) else Color("ff626a")
		draw_line(a, b, Color("18223c"), 4.0, true)
		draw_line(a, b, tint, 2.0, true)
		draw_circle(a, 4.5, Color("18223c"), true, -1, true)
		draw_circle(a, 3.0, tint, true, -1, true)
