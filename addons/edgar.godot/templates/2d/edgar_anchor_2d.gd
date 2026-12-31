# SPDX-FileCopyrightText: 2025-2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
class_name EdgarAnchor2D
extends Marker2D

const Palette := preload("../../internal/colors.gd")


func _init() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	if Engine.is_editor_hint():
		ProjectSettings.settings_changed.connect(queue_redraw)


func _draw() -> void:
	if Engine.is_editor_hint():
		draw_circle(Vector2.ZERO, 9, Palette.color(&"outline"), true, -1, true)
		draw_circle(Vector2.ZERO, 7, Palette.color(&"anchor_ring"), false, 2, true)
		draw_circle(Vector2.ZERO, 3, Palette.color(&"anchor_center"), true, -1, true)
