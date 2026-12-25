# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## Only a guest who has opened this example can receive the round.

const Party := preload("../party.gd")
const Gallery := preload("../../examples.gd")

@export var party: Party
@onready var sync: MultiplayerSynchronizer = $Properties


func _enter_tree() -> void:
	# Keep the same Dungeon/Party path when mixing the gallery and F6.
	# An existing branch API already has a root chosen by its caller.
	var tree := get_tree()
	var world := party.get_parent()
	var branch := world.get_parent()
	if not branch is Gallery or multiplayer != tree.get_multiplayer():
		return
	var scope := branch.get_path()
	tree.set_multiplayer(MultiplayerAPI.create_default_interface(), scope)
	world.tree_exited.connect(tree.set_multiplayer.bind(null, scope), CONNECT_ONE_SHOT)


func _ready() -> void:
	sync.add_visibility_filter(_can_send)
	sync.delta_synchronized.connect(party.apply_round)
	# Let the host fill the round before publishing it to a new guest.
	party.connected.connect(_share_round, CONNECT_DEFERRED)


func _can_send(id: int) -> bool:
	return id > 0 and party.hosting and id == party.remote_id


func _share_round() -> void:
	if is_inside_tree() and party.hosting and party.paired:
		sync.update_visibility(party.remote_id)
