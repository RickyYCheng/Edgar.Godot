# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "rooms.gd"
## Stream the artwork while keeping topology and key state in the world model.

signal active_changed

const PAYLOAD := preload("payload.tscn")
const StreamConfig2D := preload("stream_config_2d.gd")

var active := {}
var linked: Dictionary[String, int] = {}
var chunks: Dictionary[String, EdgarLoadableRenderer2D] = {}
var stream_config: StreamConfig2D:
	set(value):
		if stream_config == value:
			return
		if stream_config and _mounted:
			stream_config.changed.disconnect(_apply_config)
		stream_config = value if value else StreamConfig2D.new()
		if _mounted:
			stream_config.changed.connect(_apply_config)
			_apply_config()
var sight_mask := 0
var _mounted := false
var _observers: Array[Vector2i] = []
var _origins := PackedStringArray()
var _hops := -1


func _enter_tree() -> void:
	_mounted = true
	if stream_config:
		stream_config.changed.connect(_apply_config)


func _ready() -> void:
	if stream_config:
		_apply_config()


func _exit_tree() -> void:
	_mounted = false
	if stream_config:
		stream_config.changed.disconnect(_apply_config)
	request_ready()


func build(model: Vault, renderer: EdgarRenderer2D) -> void:
	if not stream_config:
		stream_config = StreamConfig2D.new()
	active.clear()
	linked.clear()
	_hops = -1
	_observers.clear()
	chunks.clear()
	super(model, renderer)


func _make_room(id: String, renderer: EdgarRenderer2D) -> void:
	var room := vault.floor_map.rooms[id]
	var rect := EdgarRoomTransform2D.bounds(room.outline, room.position)
	var chunk := EdgarLoadableRenderer2D.new()
	chunk.name = id
	chunk.payload_scene = PAYLOAD
	chunk.layout = {"rooms": [room]}
	chunk.anchor_offset = renderer.anchor_offset
	chunk.bounds = Rect2((rect.position + renderer.cell_offset()) * Vault.TILE, rect.size * Vault.TILE)
	if sight_mask:
		_add_trigger(chunk, id)
	stream_config.apply(chunk, Vault.TILE)
	chunk.interest_policy = _wants_room.bind(id)
	chunk.content_loaded.connect(_load_room.bind(id))
	chunk.content_unloaded.connect(_unload_room.bind(id))
	add_child(chunk)
	chunks[id] = chunk


func _add_trigger(chunk: EdgarLoadableRenderer2D, id: String) -> void:
	# The room must still detect incoming sight after releasing its artwork.
	var trigger := Area2D.new()
	trigger.monitorable = false
	trigger.collision_layer = 0
	trigger.collision_mask = sight_mask
	var footprint := CollisionPolygon2D.new()
	footprint.polygon = vault.outline(id)
	trigger.add_child(footprint)
	chunk.add_child(trigger)
	chunk.activation_area = trigger


func _apply_config() -> void:
	if not _mounted:
		return
	for chunk in chunks.values():
		stream_config.apply(chunk, Vault.TILE)
	if _hops >= 0:
		_sample()


func refresh(observers: Array[Vector2i]) -> void:
	_observers = observers.duplicate()
	_sample()


func _sample() -> void:
	var hops := stream_config.room_hops
	var points := PackedVector2Array()
	var origins := PackedStringArray()
	for cell in _observers:
		points.append(to_global(Vault.pixel(cell)))
		if hops > 0:
			origins.append(vault.floor_map.room_at(cell))
	if hops != _hops or origins != _origins:
		_hops = hops
		_origins = origins
		linked = vault.floor_map.rooms_within_hops(origins, hops)
	for chunk in chunks.values():
		chunk.refresh_for_positions(points)


func _wants_room(_chunk: EdgarLoadableRenderer2D, hits: int, id: String) -> bool:
	return hits != 0 or linked.has(id)


func _load_room(parent: Node, id: String) -> void:
	active[id] = true
	_decorate(parent, id)
	active_changed.emit()


func _unload_room(id: String) -> void:
	active.erase(id)
	relics.erase(id)
	active_changed.emit()
