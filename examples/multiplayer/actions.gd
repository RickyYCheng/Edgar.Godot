# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## Only Two Wicks accepts patrol commands. All positions, paths and damage
## are resolved in the simulation.

signal rooms_requested(rooms: PackedStringArray)
signal hit_requested

const Party := preload("../shared/network/party.gd")

@export var party: Party


func request_rooms(rooms: PackedStringArray) -> void:
	if party.guest and party.map_ready:
		_request_rooms.rpc_id(1, party.generation, rooms)


@rpc("any_peer", "call_remote", "reliable")
func _request_rooms(epoch: int, requested: PackedStringArray) -> void:
	if party.accepts_input(epoch):
		rooms_requested.emit(requested)


func request_hit() -> void:
	if party.guest and party.map_ready:
		_request_hit.rpc_id(1, party.generation)


@rpc("any_peer", "call_remote", "reliable")
func _request_hit(epoch: int) -> void:
	if party.accepts_input(epoch):
		hit_requested.emit()
