# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends CharacterBody2D
## Foot-origin character. The input port is shared by the keyboard and
## physics tests. Ladders and collision bodies come from the generated map.

const Actor := preload("../shared/actor.gd")
const TILE := 64
const SPEED := 424.0
const CLIMB := 312.0
const GRAVITY := 1920.0
const JUMP := 888.0
# Just over one tile of horizontal travel at full speed.
const COYOTE_TIME := 0.16
const BUFFER := 0.14
const PLANK_MASK := 2

@onready var actor: Actor = $Wick

var ladders: Array[Vector3i] = []
var climbing := false
var _rope := Vector3i.ZERO
var _coyote := 0.0
var _buffer := 0.0
var _drop := 0.0
var _detach := 0.0


func place(at: Vector2, rails: Array[Vector3i]) -> void:
	ladders = rails
	position = at
	velocity = Vector2.ZERO
	climbing = false
	_coyote = 0
	_buffer = 0
	_drop = 0
	_detach = 0
	actor.reset_pose()
	actor.height = 111
	actor.squash = 0.14
	set_collision_mask_value(PLANK_MASK, true)
	reset_physics_interpolation()


func drive(delta: float, axis: Vector2, jump: bool, held: bool) -> void:
	var grounded := is_on_floor() and not climbing
	_drop = maxf(0, _drop - delta)
	_detach = maxf(0, _detach - delta)
	if not grounded:
		_coyote = maxf(0, _coyote - delta)
	_buffer = BUFFER if jump else maxf(0, _buffer - delta)
	if axis.y and not climbing and not _detach and not _drop:
		_attach(axis.y)
	if climbing:
		if jump or (axis.x and not axis.y):
			climbing = false
			_detach = 0.16
			_coyote = COYOTE_TIME if jump else 0.0
		else:
			_climb(axis.y, delta)
			_animate(delta)
			return
	if jump and axis.y > 0 and grounded:
		_drop = 0.18
		_buffer = 0.0
		_coyote = 0.0
		velocity.y = 120
	set_collision_mask_value(PLANK_MASK, _drop <= 0)
	var acceleration := 4200.0 if grounded else 3000.0
	velocity.x = move_toward(velocity.x, axis.x * SPEED, acceleration * delta)
	if _buffer > 0 and _coyote > 0:
		_buffer = 0
		_coyote = 0
		velocity.y = -JUMP
		actor.squash = -0.09
		if grounded:
			actor.kick_dust(0.65)
	elif not held and velocity.y < -320:
		velocity.y = -320
	velocity.y = minf(velocity.y + GRAVITY * delta, 1280.0)
	var falling := velocity.y
	move_and_slide()
	# Arm from this move's contact. A jump, a drop or a teleport must
	# never reuse the floor flag left over from a previous move.
	if is_on_floor():
		_coyote = COYOTE_TIME
	if not grounded and is_on_floor() and falling > 320:
		actor.squash = 0.17
		actor.kick_dust(clampf(falling / 850.0, 0.5, 1.24))
	_animate(delta)


func _attach(vertical: float) -> void:
	for rail in ladders:
		if absf(position.x - (rail.x + 0.5) * TILE) > 35:
			continue
		var top := float(rail.y * TILE)
		var bottom := float(rail.z * TILE)
		if position.y < top - 5 or position.y > bottom + 4:
			continue
		if (vertical < 0 and position.y <= top + 1) or (vertical > 0 and position.y >= bottom - 1):
			continue
		_rope = rail
		climbing = true
		_coyote = 0
		velocity = Vector2.ZERO
		position.x = (rail.x + 0.5) * TILE
		return


func _climb(vertical: float, delta: float) -> void:
	var top := float(_rope.y * TILE)
	var bottom := float(_rope.z * TILE)
	var end := clampf(position.y + vertical * CLIMB * delta, top, bottom)
	set_collision_mask_value(PLANK_MASK, false)
	velocity = Vector2(0, (end - position.y) / delta)
	move_and_slide()
	if (vertical < 0 and position.y <= top + 0.1) or (vertical > 0 and position.y >= bottom - 0.1):
		climbing = false
		velocity.y = 0
		set_collision_mask_value(PLANK_MASK, true)
		_coyote = COYOTE_TIME


func _animate(delta: float) -> void:
	var state := Actor.Motion.GROUND
	if climbing:
		state = Actor.Motion.LADDER
	elif not is_on_floor():
		state = Actor.Motion.AIR
	actor.advance(get_position_delta(), delta, state)
