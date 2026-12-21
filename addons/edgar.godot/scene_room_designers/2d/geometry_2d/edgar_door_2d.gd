# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarDoor2D
extends Line2D

func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	
	if Engine.is_editor_hint() \
	and default_color == Color.WHITE:
		default_color = Color("ffc34acc")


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
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var normal := a.direction_to(b).orthogonal() * 7
		var tint := Color("ffda6c") if _is_orthogonal(a, b) else Color("ff626a")
		for end in [a, b]:
			draw_line(end - normal, end + normal, Color("18223c"), 6, true)
			draw_line(end - normal, end + normal, tint, 3, true)
