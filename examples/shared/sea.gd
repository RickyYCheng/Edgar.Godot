extends Node2D
## A few repeating shoals, foam crests and glints at different speeds.
const WAVE := preload("ink/wave.svg")
const ROCK := preload("ink/rock.svg")
const INK := Color("147f99")

const PALETTES := [
	["1596af", "5ce3c8"], ["17678d", "42bdb3"], ["2568ac", "64deed"],
	["214a72", "4388a3"], ["b45577", "ffa766"], ["168a8a", "a5ecad"], ["43579f", "72b4dd"]
]
var palette := 0
var time := 0.0
var crests: Array[Vector2] = []
var fish: Array[Vector2] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 125
	for i in 100:
		crests.append(Vector2(rng.randf_range(-50, 1330), rng.randf_range(-10, 730)))
	for i in 9:
		fish.append(Vector2(rng.randf_range(0, 1280), rng.randf_range(0, 720)))


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color(PALETTES[palette][0]))
	for ring in 9:
		var outline := PackedVector2Array()
		for i in 96:
			var theta := i * TAU / 96
			var wave := 1 + sin(theta * 8 + ring * 0.6 + time * 0.18) * 0.05 + cos(theta * 14) * 0.025
			var extent := Vector2(915, 517) * wave * (1 - ring * 0.076)
			outline.append(Vector2(630, 346) + Vector2.from_angle(theta) * extent)
		draw_colored_polygon(outline, Color(PALETTES[palette][0]).lerp(Color(PALETTES[palette][1]), ring / 9.0))
	for i in fish.size():
		var p := fish[i]
		p.x = fposmod(p.x + time * 16, 1400) - 60
		for j in 3:
			var head := p + Vector2(-j * 14, j * 10 + sin(time * 2 + j) * 3)
			var tail := head + Vector2(-18, 3 * sin(time * 5 + j))
			var color := Color(INK, 0.44)
			draw_line(head, tail, color, 2, true)
			draw_circle(head - Vector2(5, 0), 3.4, color, true, -1, true)
			draw_colored_polygon([tail, tail + Vector2(-6,-4), tail + Vector2(-6,4)], color)
	for i in crests.size():
		var point := crests[i] + Vector2(sin(i + time * 0.58) * 14, cos(time + i) * 2.5)
		var strength := 0.5 + 0.5 * sin(time * 1.2 + i * 7.07)
		if i % 4 == 0:
			var extent := Vector2(42 + strength * 25, 17)
			draw_texture_rect(WAVE, Rect2(point - extent / 2, extent), false, Color(1,1,1,0.25 + strength * 0.65))
		elif i % 4 == 1:
			var size := 1 + strength * 6
			draw_line(point - Vector2.DOWN * size, point + Vector2.DOWN * size, Color("f7ffcf"), 2, true)
			draw_line(point - Vector2.RIGHT * size, point + Vector2.RIGHT * size, Color("f7ffcf"), 2, true)
		else:
			var end := point + Vector2(16 + strength * 35, -1)
			draw_line(point, end, Color("9ef7da87"), 3, true)
			draw_line(end + Vector2(6,0), end + Vector2(10,0), Color("d0ffdfb0"), 2, true)
	for p in [Vector2(21, 196), Vector2(1164, 284), Vector2(978, 560), Vector2(415, 112)]:
		draw_texture_rect(ROCK, Rect2(p, Vector2(72,52)), false)
		draw_texture_rect(ROCK, Rect2(p + Vector2(56,37), Vector2(35,24)), false)
