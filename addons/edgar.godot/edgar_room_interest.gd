# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

class_name EdgarRoomInterest
extends RefCounted
## An actor is relevant to an observer while their room sets overlap.
## IDs belong to the caller. No scene, transport or update clock is required.

## Emitted when a pair gains its first shared room or loses its last.
signal visibility_changed(observer_id: int, actor_id: StringName, visible: bool)

var _observers := _RoomSets.new()
var _actors := _RoomSets.new()
var _pending: Dictionary[Array, bool] = {}
var _notifying := false


## Replace the rooms watched by a player, camera or other observer.
## An empty array removes the observer.
func set_observer_rooms(observer_id: int, rooms: PackedStringArray) -> void:
	_replace_observer(observer_id, rooms)
	_notify()


## Replace the rooms an actor occupies. Supply both sides of a doorway
## while crossing it, or an empty array to remove the actor.
func set_actor_rooms(actor_id: StringName, rooms: PackedStringArray) -> void:
	_replace_actor(actor_id, rooms)
	_notify()


## Apply one simulation tick before publishing changes in visibility.
## Each supplied ID replaces its whole set. Omitted IDs keep their rooms.
func update_rooms(observers: Dictionary[int, PackedStringArray],
		actors: Dictionary[StringName, PackedStringArray]) -> void:
	for observer_id in observers:
		_replace_observer(observer_id, observers[observer_id])
	for actor_id in actors:
		_replace_actor(actor_id, actors[actor_id])
	_notify()


func has_room(observer_id: int, room: String) -> bool:
	return _observers.by_id.has(observer_id) and _observers.by_id[observer_id].has(room)


## Can be bound directly as a predicate with is_visible.bind(actor_id).
func is_visible(observer_id: int, actor_id: StringName) -> bool:
	return _actors.by_id.has(actor_id) and _observers.overlaps(observer_id, _actors.by_id[actor_id])


## Unordered snapshot for one observer. Each actor occurs once, even across a door.
func actors_for(observer_id: int) -> Array[StringName]:
	var actors: Array[StringName] = []
	actors.assign(_observers.matches(observer_id, _actors))
	return actors


## Unordered snapshot of the observers interested in one actor.
func observers_for(actor_id: StringName) -> Array[int]:
	var observers: Array[int] = []
	observers.assign(_actors.matches(actor_id, _observers))
	return observers


func clear_observers() -> void:
	if not _notifying and not visibility_changed.has_connections():
		_observers = _RoomSets.new()
		return
	for observer_id in _observers.by_id.keys():
		_replace_observer(observer_id, [])
	_notify()


func _replace_observer(observer_id: int, rooms: PackedStringArray) -> void:
	var other := _actors if _notifying or visibility_changed.has_connections() else null
	var changes := _observers.replace(observer_id, rooms, other)
	for actor_id in changes:
		_record(observer_id, actor_id, changes[actor_id])


func _replace_actor(actor_id: StringName, rooms: PackedStringArray) -> void:
	var other := _observers if _notifying or visibility_changed.has_connections() else null
	var changes := _actors.replace(actor_id, rooms, other)
	for observer_id in changes:
		_record(observer_id, actor_id, changes[observer_id])


# A listener may remove an actor or observer before the other recipients
# have been notified. Two opposite transitions cancel until delivered.
func _record(observer_id: int, actor_id: StringName, visible: bool) -> void:
	var pair := [observer_id, actor_id]
	if not _pending.erase(pair):
		_pending[pair] = visible


func _notify() -> void:
	if _notifying or _pending.is_empty():
		return
	_notifying = true
	while not _pending.is_empty():
		for pair in _pending.keys():
			if _pending.has(pair):
				var visible := _pending[pair]
				_pending.erase(pair)
				visibility_changed.emit(pair[0], pair[1], visible)
	_notifying = false


# Index both sides the same way. Changing a room only visits occupants of
# the affected rooms, even in a level with many observers and actors.
class _RoomSets:
	var by_id: Dictionary[Variant, Dictionary] = {}
	var by_room: Dictionary[String, Dictionary] = {}

	func matches(id: Variant, other: _RoomSets) -> Array:
		if not by_id.has(id):
			return []
		var result := {}
		for room in by_id[id]:
			if other.by_room.has(room):
				result.merge(other.by_room[room])
		return result.keys()

	func overlaps(id: Variant, rooms: Dictionary) -> bool:
		if not by_id.has(id):
			return false
		var own := by_id[id]
		if own.size() < rooms.size():
			var swap := rooms
			rooms = own
			own = swap
		for room in rooms:
			if own.has(room):
				return true
		return false

	func replace(id: Variant, rooms: PackedStringArray, other: _RoomSets) -> Dictionary:
		var previous: Dictionary = by_id.get(id, {})
		if rooms.size() == 1 and previous.size() == 1 and previous.has(rooms[0]):
			return {}
		var next := {}
		for room in rooms:
			if not room.is_empty():
				next[room] = true
		if previous == next:
			return {}
		if next.is_empty():
			by_id.erase(id)
		else:
			by_id[id] = next

		var affected := {}
		for room in previous:
			if next.has(room):
				continue
			by_room[room].erase(id)
			if by_room[room].is_empty():
				by_room.erase(room)
			if other and other.by_room.has(room):
				affected.merge(other.by_room[room])
		for room in next:
			if previous.has(room):
				continue
			if not by_room.has(room):
				by_room[room] = {}
			by_room[room][id] = true
			if other and other.by_room.has(room):
				affected.merge(other.by_room[room])

		# Compare complete sets so moving from A to B never briefly hides an
		# actor visible in both. Finish the update before calling listeners.
		var changes := {}
		for key in affected:
			var now := other.overlaps(key, next)
			if now != other.overlaps(key, previous):
				changes[key] = now
		return changes
