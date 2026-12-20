extends Node2D
## Artwork is anchored at the room center. Only the sails and prize animate.
const CAY := preload("ink/cay.svg")
const PALM := preload("ink/palm.svg")
const SPROUT := preload("ink/sprig.svg")
const FLOWER := preload("ink/flower.svg")
const SAILS := preload("ink/sails.svg")
const LANDMARKS := [preload("ink/inn.svg"), preload("ink/beacon.svg"), preload("ink/mill.svg")]

var index := 0
var rotor: Sprite2D


func _ready() -> void:
	if index == 2:
		rotor = Sprite2D.new()
		rotor.texture = SAILS
		rotor.position = Vector2(-20, -106)
		rotor.scale = Vector2.ONE * 0.49
		add_child(rotor)
	else:
		set_process(false)
	var bounce := create_tween()
	scale = Vector2(0.5, 0.2)
	bounce.tween_property(self, "scale", Vector2.ONE, 0.48).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	rotor.rotation += delta * 0.65


func _draw() -> void:
	draw_texture_rect(CAY, Rect2(-180, -114, 360, 240), false)
	match index:
		0:
			draw_texture_rect(PALM, Rect2(-139, -111, 98, 118), false)
			draw_texture_rect(PALM, Rect2(38, -89, 78, 92), false, Color.WHITE, false)
			draw_texture_rect(LANDMARKS[index], Rect2(-92, -151, 190, 180), false)
		1:
			draw_texture_rect(PALM, Rect2(-125, -144, 122, 145), false)
			draw_texture_rect(PALM, Rect2(68, -96, 77, 89), false)
			draw_texture_rect(LANDMARKS[index], Rect2(-68, -175, 173, 202), false)
		2:
			draw_texture_rect(PALM, Rect2(31, -113, 116, 136), false)
			draw_texture_rect(LANDMARKS[index], Rect2(-95, -184, 194, 200), false)
	for plant in [Vector2(-116, 0), Vector2(85, 8), Vector2(-86, 23)]:
		draw_texture_rect(SPROUT, Rect2(plant, Vector2(23, 23)), false)
		draw_texture_rect(FLOWER, Rect2(plant + Vector2(16, -6), Vector2(19, 19)), false)
