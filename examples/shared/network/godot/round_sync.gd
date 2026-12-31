# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## Only a guest who has opened this example can receive the round.

const Party := preload("../party.gd")

@export var party: Party
@onready var sync: MultiplayerSynchronizer = $Properties


func _enter_tree() -> void:
	# Use paths relative to the playable scene for both F5 and F6.
	# An existing branch API already has a root chosen by its caller.
	var tree := get_tree()
	var world := party.get_parent()
	if multiplayer != tree.get_multiplayer() or not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	var scope := world.get_path()
	var api := MultiplayerAPI.create_default_interface()
	tree.set_multiplayer(api, scope)
	world.tree_exited.connect(_release_scope.bind(tree, scope, api), CONNECT_ONE_SHOT)


static func _release_scope(tree: SceneTree, scope: NodePath, api: MultiplayerAPI) -> void:
	if tree.get_multiplayer(scope) == api:
		tree.set_multiplayer(null, scope)


func _ready() -> void:
	sync.add_visibility_filter(_can_send)
	sync.public_visibility = true
	sync.delta_synchronized.connect(party.apply_round)
	# Let the host fill the round before publishing it to a new guest.
	party.connected.connect(_share_round, CONNECT_DEFERRED)


func _exit_tree() -> void:
	party.connected.disconnect(_share_round)
	sync.delta_synchronized.disconnect(party.apply_round)
	sync.public_visibility = false
	sync.remove_visibility_filter(_can_send)
	request_ready()


func _can_send(id: int) -> bool:
	return id > 0 and party.hosting and id == party.remote_id


func _share_round() -> void:
	if is_inside_tree() and party.hosting and party.paired:
		sync.update_visibility(party.remote_id)
