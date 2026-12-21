# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends EdgarMinimap2D

const Ink := preload("../shared/ink.gd")

var discovered := {}
var fogged := false
var active := {}
var companion := Vector2.INF:
	set(value):
		if companion != value:
			companion = value
			queue_redraw()


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(6, 5), Vector2(size.x - 5, 1),
		size - Vector2(2, 8), Vector2(1, size.y - 3)]), Color("19151ee6"))
	super()
	if companion.is_finite():
		draw_circle(project(companion), 4, Ink.MINT, true, -1, true)


func draw_room(room: Dictionary, polygon: PackedVector2Array) -> void:
	if fogged and room.room not in discovered:
		return
	var tint := Ink.FAINT if room.is_corridor else Ink.BONE
	if not active.is_empty() and room.room not in active:
		tint = Color("5f5560")
	draw_colored_polygon(polygon, tint)
	var stroke := polygon.duplicate()
	stroke.append(polygon[0])
	draw_polyline(stroke, Ink.INK, 1.5, true)


func draw_marker(pixel: Vector2) -> void:
	draw_circle(pixel, 5.4, Ink.INK, true, -1, true)
	draw_circle(pixel, 3.6, Ink.VERMILION, true, -1, true)
