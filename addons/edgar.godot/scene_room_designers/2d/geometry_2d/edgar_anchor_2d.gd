# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarAnchor2D
extends Marker2D

func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED


func _draw() -> void:
	if Engine.is_editor_hint():
		draw_circle(Vector2.ZERO, 9, Color("18223c"), true, -1, true)
		draw_circle(Vector2.ZERO, 7, Color("ff7965"), false, 2, true)
		draw_circle(Vector2.ZERO, 3, Color("fff1bc"), true, -1, true)
