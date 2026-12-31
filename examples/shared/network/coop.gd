# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../dungeon/dungeon.gd"
## Host movement and guest input for the two-player dungeon examples.

const TeamSight := preload("../dungeon/team_sight.gd")
const Party := preload("party.gd")
const FogChannel := preload("fog_channel.gd")

@onready var party: Party = $Party
@onready var companion := $World/Rook
@onready var fog: TeamSight = get_node_or_null("TeamSight")
@onready var sync: FogChannel = get_node_or_null("FogSync")

var remote_cell := Vector2i.ZERO

var _remote_step := Vector2i.ZERO
var _remote_cooldown := 0.0
var _snap_next := false
var _status := ""


func _ready() -> void:
	party.example = scene_file_path
	companion.guest = true
	party.connected.connect(_welcome)
	party.disconnected.connect(_left)
	party.move_requested.connect(_request)
	party.map_received.connect(_receive_map)
	party.state_received.connect(_receive_state)
	if sync:
		sync.status_changed.connect(_guide)
	super()


func _exit_tree() -> void:
	if is_instance_valid(sync):
		sync.reset()


func _notification(what: int) -> void:
	# Party closes silently on exit. Restore solo play once all child nodes
	# are back, including the local patrols that were absent on a guest.
	if what == NOTIFICATION_POST_ENTER_TREE and is_node_ready() and not party.peer:
		_left("OFFLINE")


func _place() -> void:
	super()
	remote_cell = cell + Vector2i.RIGHT
	companion.place(Vault.pixel(remote_cell) + FEET)
	if fog:
		fog.build(vault)
		if sync:
			sync.shared_field = fog.field
	# Guests receive the authoritative cells after the layout is verified.
	if not party.guest:
		_players_changed()


func _start(host: bool) -> void:
	if party.peer:
		return
	var error: Error = party.start(host)
	_status = "" if error == OK else error_string(error).to_upper()
	_guide()


func _welcome() -> void:
	_status = ""
	companion.visible = true
	companion.place(Vault.pixel(remote_cell) + FEET)
	_remote_step = Vector2i.ZERO
	_remote_cooldown = 0
	_players_changed()
	party.send_map(edgar_renderer.seed, generation, vault.layout_stamp(), cell, remote_cell,
		vault.collected, vault.escaped)
	_guide()


func _left(message: String) -> void:
	_snap_next = false
	_status = message
	companion.visible = false
	player.guest = false
	companion.guest = true
	chart.companion = Vector2.INF
	_remote_step = Vector2i.ZERO
	_clear_route()
	_players_changed()
	_guide()


func _generate(value: int) -> void:
	if party.guest:
		return
	_status = ""
	var previous := generation
	super(value)
	if party.paired and generation != previous:
		_welcome()


func _receive_map(value: int, epoch: int, stamp: int) -> void:
	_status = ""
	player.guest = true
	companion.guest = false
	companion.visible = true
	var previous := generation
	super._generate(value)
	if generation == previous or vault.layout_stamp() != stamp:
		party.close("MAP MISMATCH")
		return
	generation = epoch
	_snap_next = true


func _send_state(ack := false) -> void:
	if party.hosting and party.paired:
		party.send_state(cell, remote_cell, vault.collected, vault.escaped, ack)


func _receive_state(host: Vector2i, other: Vector2i, keys: int, won: bool, ack: bool) -> void:
	if ack and cell == other:
		_clear_route()
	remote_cell = host
	cell = other
	vault.collected = keys
	vault.escaped = won
	if _snap_next:
		_snap_next = false
		player.place(Vault.pixel(cell) + FEET)
		companion.place(Vault.pixel(remote_cell) + FEET)
		_framing(true)
	_players_changed()
	_rewards()


func _players_changed() -> void:
	if not fog or (party.guest and sync):
		return
	var observers: Array[Vector2i] = [cell]
	if companion.visible:
		observers.append(remote_cell)
	fog.observe(observers)


func walk_to(destination: Vector2i) -> void:
	if fog and fog.state_at(destination) == EdgarFogGrid.State.HIDDEN:
		_clear_route()
		return
	super(destination)


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_H: _start(true)
			KEY_J: _start(false)
			KEY_C: party.close()
			KEY_F:
				if fog:
					fog.toggle_brush()
			KEY_T:
				if sync and not party.guest:
					sync.timing = (int(sync.timing) + 1) % 3 as FogChannel.Timing
			KEY_P:
				if sync and not party.guest:
					sync.flush()
					_guide()
	super(event)


func _request(dir: Vector2i) -> void:
	# Accept at most one pending cardinal input, never a position.
	if _remote_step == Vector2i.ZERO:
		_remote_step = dir


func _physics_process(delta: float) -> void:
	if party.hosting and party.paired:
		_remote_cooldown = _remote_cooldown - delta if _remote_cooldown > 0 else 0.0
		if _remote_cooldown <= 0.000001 and _remote_step != Vector2i.ZERO:
			var previous := remote_cell
			remote_cell = vault.step(remote_cell, _remote_step)
			_remote_step = Vector2i.ZERO
			_remote_cooldown += STEP
			if remote_cell != previous:
				_players_changed()
				_rewards()
			# The guest must also be able to continue after a rejected move.
			_send_state(true)
	if party.waiting:
		# The round trip is part of the step, not an extra delay after it.
		_cooldown = maxf(0.0, _cooldown - delta)
	else:
		super(delta)


func _step(dir: Vector2i) -> void:
	if party.guest:
		party.request_move(dir)
	else:
		var previous := cell
		super(dir)
		if cell != previous:
			_players_changed()
			_send_state()


func _process(delta: float) -> void:
	super(delta)
	if vault and companion.visible:
		companion.walk(Vault.pixel(remote_cell) + FEET, delta)
		chart.companion = (companion.position - FEET) / Vault.TILE


func _guide() -> void:
	super()
	if fog and fog.has_brush:
		hud.hints.insert(2, "F BRUSH")
	var info := PackedStringArray()
	if not _status.is_empty():
		info.append(_status)
	if not party.peer:
		info.append("H HOST    J JOIN")
	elif not party.paired:
		info.append("WAITING" if party.hosting else "JOINING")
	else:
		info.append("HOST" if party.hosting else "GUEST")
	if party.peer:
		info.append("C LEAVE")
	if sync:
		if party.paired:
			hud.detail += "    " + ("FOG REV %d" % sync.revision if party.guest else sync.transfer)
		var period := "INTERVAL" if party.guest else String.num(sync.interval, 3) + " S"
		var mode: String = ["ON CHANGE", period, "MANUAL"][sync.timing]
		info.append(("T " if not party.guest else "") + mode)
		if not party.guest and sync.timing == FogChannel.Timing.MANUAL:
			info.append("P SEND")
	if party.guest:
		hud.hints.erase("G NEW SEED")
	hud.restart_hint = "WAITING FOR HOST" if party.guest else "G   NEW SEED"
	hud.status = "    /    ".join(info)
