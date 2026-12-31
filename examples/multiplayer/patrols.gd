# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node2D
## Permanent simulation root. Room scenery can disappear without taking
## its occupants with it. A bat only needs a route on the simulating side.

const Vault := preload("../shared/dungeon/vault.gd")
const Bat := preload("bat.gd")
const PATROLS := {"Entry": "Gallery", "Forge": "Crypt", "Shrine": "Library"}
const REACH := 4

var bat_scene: PackedScene = preload("bat.tscn")
var interest := EdgarRoomInterest.new()
var can_draw: Callable

var _vault: Vault


func _ready() -> void:
	child_entered_tree.connect(_spawned)
	child_exiting_tree.connect(_despawned)


func clear() -> void:
	interest.clear_observers()
	for bat in get_children():
		remove_child(bat)
		bat.queue_free()
	_vault = null


func populate(vault: Vault, generation: int) -> void:
	clear()
	_vault = vault
	for id in PATROLS:
		var path := vault.route(vault.centers[id], vault.centers[PATROLS[id]])
		if path.size() < 4:
			continue
		var bat := bat_scene.instantiate() as Bat
		bat.name = id + "Bat"
		bat.generation = generation
		bat.route = path.slice(2)
		bat.cell = bat.route.front()
		add_child(bat)


func _track(previous: Vector2i, bat: Bat) -> void:
	var grid := _vault.floor_map
	var from := grid.room_at(previous)
	var to := grid.room_at(bat.cell)
	if from != to and grid.can_step(previous, bat.cell):
		# The bat is in flight between these cells until the next step.
		interest.set_actor_rooms(bat.name, [from, to])
	else:
		interest.set_actor_rooms(bat.name, [to])


func _spawned(bat: Bat) -> void:
	bat.can_draw = can_draw
	if _vault and not bat.route.is_empty():
		bat.moved.connect(_track.bind(bat))
		_track(bat.cell, bat)


func _despawned(bat: Bat) -> void:
	if bat.moved.is_connected(_track.bind(bat)):
		bat.moved.disconnect(_track.bind(bat))
	bat.can_draw = Callable()
	interest.set_actor_rooms(bat.name, [])


func strike(from: Vector2i) -> void:
	if not _vault or _vault.escaped:
		return
	for bat: Bat in get_children():
		if from.distance_squared_to(bat.cell) > REACH * REACH:
			continue
		# Don't strike through a wall or a locked door.
		var path := _vault.floor_map.path(from, bat.cell, _vault.blocked)
		if path.is_empty() or path.size() > REACH + 1:
			continue
		bat.health -= 1
		if bat.health <= 0:
			remove_child(bat)
			bat.queue_free()
