extends Node2D

const PIP := preload("ink/pip.svg")
const NORI := preload("ink/nori.svg")
const SKIFF := preload("ink/skiff.svg")
const STAR := preload("ink/star.svg")

var time := 0.0
var sailor: Texture2D = PIP
var velocity := Vector2.ZERO
var facing := 1
var on_land := false
var wakes: Array[Vector2] = []
var _distance := 0.0


func _process(delta: float) -> void:
	time += delta
	if absf(velocity.x) > 0.1:
		facing = signf(velocity.x)
	_distance += velocity.length() * delta
	if _distance > 6 and not on_land:
		wakes.push_front(position)
		_distance = 0.0
		if wakes.size() > 13:
			wakes.pop_back()
	elif velocity.is_zero_approx() and not wakes.is_empty():
		wakes.pop_back()
	queue_redraw()


func celebrate() -> void:
	var hop := create_tween()
	hop.tween_property(self, "scale", Vector2(1.25, 0.8), 0.09)
	hop.tween_property(self, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	for i in 9:
		var spark := Sprite2D.new()
		spark.texture = STAR
		spark.scale = Vector2.ONE * 0.24
		spark.position = Vector2(0, -36)
		add_child(spark)
		var tween := spark.create_tween().set_parallel()
		var target := Vector2.from_angle(i * TAU / 9) * (85 + 10 * (i % 3))
		tween.tween_property(spark, "position", target + Vector2(0, -56), 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark, "rotation", PI, 0.65)
		tween.tween_property(spark, "scale", Vector2.ZERO, 0.4).set_delay(0.28)
		tween.chain().tween_callback(spark.queue_free)


func _draw() -> void:
	for i in wakes.size():
		var radius := 9.0 * (1.0 - i / 14.0)
		var place := wakes[i] - position
		draw_circle(place + Vector2(0, sin(i) * 7), radius, Color("d0ffffaa"), true, -1, true)
	var bob := sin(time * 3.2)
	draw_set_transform(Vector2(0, 2), 0, Vector2(1, 0.22))
	draw_circle(Vector2.ZERO, 41, Color("15445677"), true, -1, true)
	if on_land:
		var hop := absf(sin(time * 12)) * minf(velocity.length() / 40.0, 7)
		draw_set_transform(Vector2(0, -hop), bob * 0.05, Vector2(facing, 1))
		draw_texture_rect(sailor, Rect2(-35, -71 + bob, 70, 76), false)
		return
	draw_set_transform(Vector2(0, -12 + bob * 2), bob * 0.05 + velocity.x * 0.00035, Vector2(facing, 1))
	draw_texture_rect(sailor, Rect2(-35, -64 + bob, 70, 76), false)
	draw_texture_rect(SKIFF, Rect2(-45, -17, 90, 45), false)
