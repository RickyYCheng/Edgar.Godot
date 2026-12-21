# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends RefCounted
## Single-line lettering on a ten-unit grid. Each slash lifts the pen.

const NIGHT := Color("242127")
const INK := Color("1d1920")
const BONE := Color("f6e9c6")
const FAINT := Color("b8a994")
const GOLD := Color("ffcb50")
const VERMILION := Color("f66142")
const MINT := Color("7ec6a2")

const ALPHABET := {
	"A": "0,10 2,4 4,0 5,1 7,10/1,7 6,6",
	"B": "0,10 0,0 4,0 6,1 6,3 4,5 1,5/4,5 7,6 7,8 5,10 1,10",
	"C": "7,1 4,0 1,1 0,5 1,9 4,10 7,9",
	"D": "0,10 0,0 4,0 7,2 8,6 6,9 2,10 0,10",
	"E": "6,0 0,0 0,10 6,10/0,5 5,5",
	"F": "0,10 0,0 6,0/0,5 5,5",
	"G": "7,1 4,0 1,1 0,5 1,9 4,10 7,9 7,6 4,6",
	"H": "0,0 0,10/7,0 7,10/1,5 6,5",
	"I": "0,0 3,0/2,0 1,10/0,10 3,10",
	"J": "1,0 6,0/5,0 5,8 4,10 1,10 0,8",
	"K": "0,0 0,10/7,0 0,6/3,4 7,10",
	"L": "0,0 0,10 6,10",
	"M": "0,10 1,0 5,6 9,0 10,10",
	"N": "0,10 0,0 7,10 7,0",
	"O": "2,0 5,0 7,2 7,7 6,9 4,10 1,9 0,5 1,1 3,0",
	"P": "0,10 0,0 5,0 7,2 6,5 4,6 1,6",
	"Q": "2,0 5,0 7,2 7,7 5,10 2,10 0,8 0,3 2,0/4,7 8,11",
	"R": "0,10 0,0 4,0 6,1 6,4 4,5 1,5/3,5 7,10",
	"S": "6,1 4,0 1,1 0,3 2,5 5,5 7,7 6,9 3,10 0,9",
	"T": "0,0 8,0/4,0 4,10",
	"U": "0,0 0,7 1,9 4,10 6,9 7,7 7,0",
	"V": "0,0 2,6 4,10 8,0",
	"W": "0,0 2,10 5,4 8,10 10,0",
	"X": "0,0 7,10/7,0 0,10",
	"Y": "0,0 4,5 7,0/4,5 4,10",
	"Z": "0,0 7,0 0,10 7,10",
	"0": "2,0 5,0 7,3 6,8 4,10 1,9 0,5 1,2 3,0",
	"1": "0,3 3,0 3,10/0,10 6,10",
	"2": "0,2 2,0 5,0 7,2 6,5 0,10 7,10",
	"3": "0,0 6,0 3,4 6,5 7,7 6,9 3,10 0,9",
	"4": "5,0 0,7 7,7/5,4 5,10",
	"5": "6,0 0,0 0,5 4,4 6,5 7,8 4,10 0,10",
	"6": "6,0 3,1 1,3 0,7 2,10 5,10 7,8 6,6 4,5 1,6",
	"7": "0,0 7,0 4,5 2,10",
	"8": "3,5 0,3 1,1 4,0 6,1 6,3 1,6 0,8 2,10 5,10 7,8 6,6 3,5",
	"9": "1,10 5,9 7,5 6,1 4,0 1,1 0,4 2,6 6,5",
	"/": "0,11 6,0", ".": "0,9 0,10", "+": "0,5 7,5/4,2 4,8",
	"-": "0,5 5,5", "!": "0,0 0,6/0,9 0,10", "?": "0,2 3,0 6,1 6,4 3,6/3,9 3,10",
}

static var _star := PackedVector2Array([Vector2(0, -1), Vector2(0.17, -0.19),
	Vector2(0.68, 0), Vector2(0.12, 0.22), Vector2(0, 1.1), Vector2(-0.18, 0.18),
	Vector2(-0.72, 0), Vector2(-0.13, -0.16)])
static var _pens := {}
static var _advances := {" ": 6.5}


static func _static_init() -> void:
	for letter in ALPHABET:
		var segments: Array[PackedVector2Array] = []
		var advance := 0.0
		for path in ALPHABET[letter].split("/"):
			var points := PackedVector2Array()
			for vertex in path.split(" "):
				var xy: PackedStringArray = vertex.split(",")
				var p := Vector2(float(xy[0]), float(xy[1]))
				advance = maxf(advance, p.x)
				# Lift and round the pen at sharp reversals, especially N and W.
				if points.size() > 1:
					var incoming := points[-2].direction_to(points[-1])
					if incoming.dot(points[-1].direction_to(p)) < -0.32:
						segments.append(points)
						points = PackedVector2Array([points[-1]])
				points.append(p)
			segments.append(points)
		_pens[letter] = segments
		_advances[letter] = advance + 3.6


static func width(text: String, height: float) -> float:
	var result := 0.0
	for letter in text:
		result += _advances.get(letter, 6.5)
	return maxf(0.0, result - 3.6) * height * 0.1


static func write(canvas: CanvasItem, text: String, at: Vector2, height: float, color := BONE,
		align := 0.0, weight := 0.168) -> void:
	var pen := at - Vector2(width(text, height) * align, 0)
	var scale := height * 0.1
	var index := 0
	for letter in text:
		if _pens.has(letter):
			var t := float(index * 37 + letter.unicode_at(0) * 7)
			var start := pen + Vector2(0, 0.31 * scale * sin(t * 2.1))
			var pose := Transform2D(0.067 * cos(t), start)
			pose.x *= scale
			pose.y = Vector2(sin(t) * 0.045 - 0.027, 1.0 + 0.038 * sin(t * 1.2)) * scale
			for points in _pens[letter]:
				var stroke: PackedVector2Array = pose * points
				canvas.draw_polyline(stroke, color, height * weight, true)
				canvas.draw_circle(stroke[0], height * weight * 0.5, color, true, -1, true)
				canvas.draw_circle(stroke[-1], height * weight * 0.49, color, true, -1, true)
		pen.x += scale * _advances.get(letter, 6.5)
		index += 1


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
