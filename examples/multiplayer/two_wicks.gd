# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/network/coop.gd"
## Room scenes, simulated bats and peer replicas have independent lifetimes.

const Actions := preload("actions.gd")
const Patrols := preload("patrols.gd")
const STRIKE_INTERVAL_MS := 320

@export var streaming: StreamPolicy
## Server limit on the guest's requests, measured from either teammate.
@export_range(0, 8) var replication_hops := 1:
	set(value):
		replication_hops = clampi(value, 0, 8)
		_origins.clear()
		if is_node_ready() and party.hosting and party.map_ready:
			_approve_rooms()

@onready var actions: Actions = $Actions
@onready var bats: Patrols = $World/Bats
@onready var flash: Node2D = $World/Flash

var _guest_rooms := PackedStringArray()
var _pending_rooms := false
var _origins := PackedStringArray()
var _allowed: Dictionary[String, int] = {}
var _next_hit := [0, 0]
var _replica := false
var _pulse := 0.0


func _ready() -> void:
	rooms.policy = streaming if streaming else StreamPolicy.new()
	rooms.active_changed.connect(_schedule_rooms)
	bats.can_draw = _can_draw
	actions.rooms_requested.connect(_request_rooms)
	actions.hit_requested.connect(_strike.bind(true))
	party.joining.connect(_joining)
	flash.draw.connect(_draw_flash)
	bats.child_order_changed.connect(_guide, CONNECT_DEFERRED)
	super()


func _generate(value: int) -> void:
	var previous := generation
	super(value)
	if generation != previous:
		_reset_patrol()


func _reset_patrol() -> void:
	_guest_rooms.clear()
	_origins.clear()
	_pulse = 0.0
	flash.queue_redraw()
	_next_hit = [0, 0]
	if party.guest:
		bats.clear()
	else:
		bats.populate(vault, generation)


func _can_draw(at: Vector2i, epoch: int) -> bool:
	return epoch == generation and rooms.active.has(vault.floor_map.room_at(at)) \
			and fog.field.state_at(at - fog_origin) == EdgarFogGrid.State.VISIBLE


func _joining() -> void:
	_replica = true
	_reset_patrol()


func _receive_map(value: int, epoch: int, stamp: int) -> void:
	super(value, epoch, stamp)
	_schedule_rooms()


func _left(message: String) -> void:
	_guest_rooms.clear()
	_next_hit[1] = 0
	bats.interest.clear_observers()
	super(message)
	if _replica:
		_replica = false
		_reset_patrol()


# Mounts and releases can occur together. Advertise only the final set and
# only after the guest has checked the generated map.
func _schedule_rooms() -> void:
	if party.guest and not _pending_rooms:
		_pending_rooms = true
		_send_rooms.call_deferred()


func _send_rooms() -> void:
	_pending_rooms = false
	if party.guest and party.map_ready:
		actions.request_rooms(PackedStringArray(rooms.active.keys()))


func _request_rooms(requested: PackedStringArray) -> void:
	if requested.size() > vault.centers.size():
		return
	_guest_rooms = requested
	_approve_rooms(true)


func _refresh_rooms() -> void:
	super()
	if party.hosting and party.map_ready and party.generation == generation:
		_approve_rooms()


func _approve_rooms(request_changed := false) -> void:
	var grid := vault.floor_map
	var origins := PackedStringArray([grid.room_at(cell), grid.room_at(remote_cell)])
	if origins != _origins:
		_origins = origins
		_allowed = grid.rooms_within_hops(origins, replication_hops)
	elif not request_changed:
		return
	var approved := PackedStringArray()
	for id in _guest_rooms:
		if _allowed.has(id):
			approved.append(id)
	bats.interest.set_observer_rooms(party.remote_id, approved)


func _unhandled_input(event: InputEvent) -> void:
	if not hud.menu and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
		if _pulse > 0.0 or not vault or vault.escaped or (party.guest and not party.map_ready):
			return
		_pulse = 1.0
		flash.position = Vault.pixel(cell)
		player.squash = 0.12
		if party.guest:
			actions.request_hit()
		else:
			_strike(false)
		return
	super(event)


func _process(delta: float) -> void:
	super(delta)
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - delta * 1000.0 / STRIKE_INTERVAL_MS)
		flash.queue_redraw()


func _draw_flash() -> void:
	if _pulse <= 0.0:
		return
	var radius := Patrols.REACH * Vault.TILE * (1.0 - _pulse * _pulse)
	for i in 12:
		var angle := TAU * i / 12 + _pulse * 0.21
		var width := 0.25 + 0.13 * cos(i * 3.2)
		var color := Ink.GOLD if i % 2 else Ink.BONE
		flash.draw_arc(Vector2.ZERO, radius, angle, angle + width, 9, Color(color, _pulse), 9 * _pulse, true)
		Ink.star(flash, Vector2.from_angle(angle) * radius, 19 * _pulse, color)


func _strike(remote: bool) -> void:
	var now := Time.get_ticks_msec()
	var index := int(remote)
	if now < _next_hit[index] or vault.escaped:
		return
	_next_hit[index] = now + STRIKE_INTERVAL_MS
	bats.strike(remote_cell if remote else cell)


func _statistics() -> String:
	return "BATS  %d" % bats.get_child_count()


func _guide() -> void:
	super()
	hud.hints.insert(2, "SPACE HIT")
