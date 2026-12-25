# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "coop.gd"
## Choose whose positions load local scenery. Replication uses its own set of rooms.

const StreamPolicy := preload("../dungeon/stream_policy.gd")

@export var streaming: StreamPolicy = StreamPolicy.new():
	set(value):
		if value == streaming:
			return
		streaming = value if value else StreamPolicy.new()
		if is_node_ready():
			_bind_streaming()

var include_companion := true
var loaded: int:
	get: return rooms.active.size()


func _ready() -> void:
	_bind_streaming()
	party.joining.connect(_use_local_rooms)
	super()


func _bind_streaming() -> void:
	rooms.policy = streaming


func _use_local_rooms() -> void:
	include_companion = false


func _left(message: String) -> void:
	include_companion = true
	super(message)


func _players_changed() -> void:
	super()
	_refresh_rooms()


func _refresh_rooms() -> void:
	var observers: Array[Vector2i] = [cell]
	if include_companion and companion.visible:
		observers.append(remote_cell)
	rooms.refresh(observers)


func _unhandled_input(event: InputEvent) -> void:
	if not hud.menu and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_U:
		include_companion = not include_companion
		_refresh_rooms()
		_guide()
		return
	super(event)


func _guide() -> void:
	super()
	if party.paired:
		hud.status += "    /    U " + ("TEAM" if include_companion else "LOCAL")
