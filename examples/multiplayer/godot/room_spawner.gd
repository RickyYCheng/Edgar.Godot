# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends MultiplayerSpawner
## Godot scene replication for this example. The game only publishes room
## memberships. The spawner handles node lifetimes and native filters.

const Patrols := preload("../patrols.gd")

@export var actor_scene: PackedScene
@export var synchronizer_path := ^"Sync"

var _actors: Patrols
var _interest: EdgarRoomInterest
var _targets: Dictionary[StringName, MultiplayerSynchronizer] = {}
var _dirty: Dictionary[int, Dictionary] = {}


func _ready() -> void:
	_actors = get_node(spawn_path) as Patrols
	add_spawnable_scene(actor_scene.resource_path)
	_actors.bat_scene = actor_scene
	_interest = _actors.interest
	_interest.visibility_changed.connect(_mark)
	_actors.child_entered_tree.connect(_entered)
	_actors.child_exiting_tree.connect(_leaving)
	# The native spawner tracks child entry through ready. Register existing
	# patrols one at a time, after their parent has entered the new API.
	if is_multiplayer_authority():
		for actor in _actors.get_children():
			if actor.scene_file_path == actor_scene.resource_path:
				_actors.remove_child(actor)
				_actors.add_child(actor)


func _exit_tree() -> void:
	# Stop native auto-spawning before actors can re-enter without this adapter.
	clear_spawnable_scenes()
	_interest.visibility_changed.disconnect(_mark)
	if is_instance_valid(_actors):
		_actors.child_entered_tree.disconnect(_entered)
		_actors.child_exiting_tree.disconnect(_leaving)
	for actor_id in _targets.keys():
		_unwatch(actor_id)
	_dirty.clear()
	_actors = null
	_interest = null
	request_ready()


func _entered(actor: Node) -> void:
	if not is_inside_tree() or not is_multiplayer_authority() or actor.scene_file_path != actor_scene.resource_path:
		return
	var sync := actor.get_node(synchronizer_path) as MultiplayerSynchronizer
	_targets[actor.name] = sync
	sync.add_visibility_filter(_can_send.bind(actor.name))
	sync.public_visibility = true


func _can_send(peer_id: int, actor_id: StringName) -> bool:
	# Peer zero means broadcast in Godot.
	return peer_id > 0 and _interest.is_visible(peer_id, actor_id)


func _leaving(actor: Node) -> void:
	if actor.scene_file_path != actor_scene.resource_path:
		return
	# Native replication waits for ready on every spawn, including re-entry.
	actor.request_ready()
	_unwatch(actor.name)


func _unwatch(actor_id: StringName) -> void:
	var sync: MultiplayerSynchronizer = _targets.get(actor_id)
	if is_instance_valid(sync):
		# A synchronizer may outlive its spawner. Stop sending deltas before
		# removing the filter that restricted them to occupied rooms.
		sync.public_visibility = false
		sync.remove_visibility_filter(_can_send.bind(actor_id))
	_targets.erase(actor_id)


# A correction can move a bat out of a room and back in the same tick.
# Let Godot see only the final decision for each affected pair.
func _mark(peer_id: int, actor_id: StringName, _visible: bool) -> void:
	if peer_id <= 0 or not _targets.has(actor_id):
		return
	if _dirty.is_empty():
		_flush.call_deferred()
	if not _dirty.has(peer_id):
		_dirty[peer_id] = {}
	_dirty[peer_id][actor_id] = true


func _flush() -> void:
	var batch := _dirty
	_dirty = {}
	if not is_inside_tree() or not is_multiplayer_authority():
		return
	var peers := multiplayer.get_peers()
	for id in batch:
		if not peers.has(id):
			continue
		for actor_id in batch[id]:
			var sync: MultiplayerSynchronizer = _targets.get(actor_id)
			if is_instance_valid(sync) and sync.is_inside_tree():
				sync.update_visibility(id)
