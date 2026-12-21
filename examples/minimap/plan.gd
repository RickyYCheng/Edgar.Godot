# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends EdgarMinimap2D
## Project a second view of the world's visibility grid onto the plan.
## Pins and lettering stay above the veil, even between network updates.

const Ink := preload("../shared/ink.gd")
const FRAME := preload("../art/chart.svg")
const PAPER := Color("1c1821")

@onready var veil: EdgarFogOfWar2D = $Veil
@onready var legend: Node2D = $Legend
@onready var pins: Node2D = $Pins

var active := {}
var fogged: bool:
	get: return veil.visible
	set(value):
		veil.visible = value
		queue_redraw()
var companion := Vector2.INF:
	set(value):
		if companion != value:
			companion = value
			pins.queue_redraw()

var _origin := Vector2i.ZERO


func _ready() -> void:
	super()
	veil.fog_color = PAPER
	projection_changed.connect(_fit_veil)
	legend.draw.connect(_draw_legend)
	pins.draw.connect(_draw_pins)


func bind_sight(field: EdgarFogGrid, origin: Vector2i) -> void:
	_origin = origin
	veil.field = field
	_fit_veil()


func _fit_veil() -> void:
	veil.position = project(_origin)
	veil.scale = (project(Vector2.ONE) - project(Vector2.ZERO)) / veil.tile_size


func _draw() -> void:
	draw_rect(Rect2(Vector2(6, 6), size - Vector2(13, 14)), PAPER)
	super()
	legend.queue_redraw()
	pins.queue_redraw()


func draw_room(room: Dictionary, polygon: PackedVector2Array) -> void:
	var tint := Color("d1b887") if room.is_corridor else Ink.BONE
	if not fogged and not active.is_empty() and room.room not in active:
		tint = Color("695d68")
	draw_colored_polygon(polygon, tint)
	var stroke := polygon.duplicate()
	stroke.append(polygon[0])
	draw_polyline(stroke, PAPER, 1.5, true)


func draw_marker(_pixel: Vector2) -> void:
	# The marker belongs to the upper drawing layer.
	pass


func _marker_changed() -> void:
	if pins:
		pins.queue_redraw()


func _draw_legend() -> void:
	legend.draw_texture_rect(FRAME, Rect2(Vector2.ZERO, size), false)
	Ink.write(legend, "MINIMAP", Vector2(32, 16), 10, Ink.GOLD)
	if fogged:
		_swatch(45, Ink.BONE, "IN SIGHT")
		_swatch(154, Ink.BONE.lerp(PAPER, veil.explored_opacity), "EXPLORED")
	elif not active.is_empty():
		_swatch(42, Ink.BONE, "LOADED")
		_swatch(140, Color("695d68"), "UNLOADED")
	else:
		Ink.write(legend, "CLICK TO WALK", Vector2(size.x * 0.5, size.y - 28), 10, Ink.FAINT, 0.5)


func _draw_pins() -> void:
	if companion.is_finite():
		_pin(project(companion), Ink.MINT)
	if marker.is_finite():
		_pin(project(marker), Ink.VERMILION)


func _swatch(x: float, color: Color, label: String) -> void:
	var p := Vector2(x, size.y - 29)
	legend.draw_rect(Rect2(p, Vector2(11, 10)), color)
	Ink.write(legend, label, p + Vector2(19, 1), 9, Ink.BONE)


func _pin(p: Vector2, color: Color) -> void:
	Ink.dot(pins, p, 6.1, Ink.INK)
	Ink.dot(pins, p, 4.3, color)
	Ink.dot(pins, p - Vector2(1, 1.5), 1.2, Ink.BONE)
