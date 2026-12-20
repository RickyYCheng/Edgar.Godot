extends Node2D
## Foreground motion lives above the fog but below the logbook.

const MOON := preload("ink/moon.svg")
const GULL := preload("ink/gull.svg")
var night := false
var time := 0.0


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


func _draw() -> void:
	if night:
		var center := Vector2(883, 103 + sin(time) * 4)
		for i in 6:
			draw_circle(center, 64 + i * 14, Color("ffc8680c"), true, -1, true)
		draw_texture_rect(MOON, Rect2(center - Vector2(58, 56), Vector2(116, 112)), false)
		for i in 62:
			var pos := Vector2((i * 1117) % 1260, (i * 2737) % 586 + 24)
			pos += Vector2(8 * sin(time * 0.7 + i), 12 * cos(time * 0.42 + i))
			var light := maxf(0, sin(time * 1.5 + i * 1.22))
			draw_circle(pos, 7 * light, Color("ffdc6629"), true, -1, true)
			draw_circle(pos, 3 * light, Color("fff6a9"), true, -1, true)
	else:
		for i in 3:
			var p := Vector2(fposmod(802 + time * 28 - i * 64, 1550) - 120, 109 + sin(time * 1.5 + i) * 8 + i * 16)
			var extent := Vector2(66, 42) * (1.0 - 0.18 * i)
			draw_texture_rect(GULL, Rect2(p, extent), false)
