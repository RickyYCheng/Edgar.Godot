# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## Hand-drawn letters on a ten-unit grid. The SVG stores three weights of the same strokes.

const NIGHT := Color("242127")
const INK := Color("1d1920")
const BONE := Color("f6e9c6")
const FAINT := Color("b8a994")
const GOLD := Color("ffcb50")
const VERMILION := Color("f66142")
const MINT := Color("7ec6a2")

const DAB := preload("../art/dab.svg")
const LETTERING := preload("../art/lettering.svg")
const GLYPHS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/.+-!?"
const WIDTHS := [7, 7, 7, 8, 6, 6, 7, 7, 3, 6, 7, 6, 10, 7, 7, 7, 8, 7, 7, 8, 7, 8,
	10, 7, 7, 7, 7, 6, 7, 7, 7, 7, 7, 7, 7, 7, 6, 0, 7, 5, 0, 6]
const TRACKING := 3.6
const SPACE := 6.5

static var _star := PackedVector2Array([Vector2(0, -1), Vector2(0.17, -0.19),
	Vector2(0.68, 0), Vector2(0.12, 0.22), Vector2(0, 1.1), Vector2(-0.18, 0.18),
	Vector2(-0.72, 0), Vector2(-0.13, -0.16)])


static func width(text: String, height: float) -> float:
	var result := 0.0
	for letter in text:
		var glyph := GLYPHS.find(letter)
		result += WIDTHS[glyph] + TRACKING if glyph >= 0 else SPACE
	return maxf(0.0, result - TRACKING) * height * 0.1


static func write(canvas: CanvasItem, text: String, at: Vector2, height: float, color := BONE,
		align := 0.0, weight := 0.168) -> void:
	var pen := at
	if align != 0.0:
		pen.x -= width(text, height) * align
	var band := 8 if weight > 0.35 else (4 if weight > 0.185 else 0)
	var scale := height * 0.1
	var index := 0
	for letter in text:
		var glyph := GLYPHS.find(letter)
		if glyph >= 0:
			var t := float(index * 37 + letter.unicode_at(0) * 7)
			var start := pen + Vector2(0, 0.31 * scale * sin(t * 2.1))
			var pose := Transform2D(0.067 * cos(t), start)
			pose.x *= scale
			pose.y = Vector2(sin(t) * 0.045 - 0.027, 1.0 + 0.038 * sin(t * 1.2)) * scale
			var tile := Vector2(glyph % 11, band + glyph / 11)
			canvas.draw_set_transform_matrix(pose)
			canvas.draw_texture_rect_region(LETTERING, Rect2(-5, -4, 20, 20),
				Rect2(tile * 80, Vector2(80, 80)), color)
			pen.x += scale * (WIDTHS[glyph] + TRACKING)
		else:
			pen.x += scale * SPACE
		index += 1
	canvas.draw_set_transform(Vector2.ZERO)


static func dot(canvas: CanvasItem, at: Vector2, radius: float, color: Color) -> void:
	# Allow for the two-unit margin around the 28-unit brush mark.
	var half := Vector2.ONE * radius * (16.0 / 14.0)
	canvas.draw_texture_rect(DAB, Rect2(at - half, half * 2.0), false, color)


static func stamp(canvas: CanvasItem, art: Texture2D, center: Vector2, height: float,
		angle := 0.0, tint := Color.WHITE, flip := false) -> void:
	var size := art.get_size() * height / art.get_height()
	canvas.draw_set_transform(center, angle, Vector2(-1 if flip else 1, 1))
	canvas.draw_texture_rect(art, Rect2(-size * 0.5, size), false, tint)
	canvas.draw_set_transform(Vector2.ZERO)


static func star(canvas: CanvasItem, at: Vector2, radius: float, color := GOLD) -> void:
	if radius <= 0:
		return
	# Triangulate at unit size so the final frames of a burst keep distinct vertices.
	canvas.draw_set_transform(at, 0, Vector2.ONE * radius)
	canvas.draw_colored_polygon(_star, color)
	canvas.draw_set_transform(Vector2.ZERO)
