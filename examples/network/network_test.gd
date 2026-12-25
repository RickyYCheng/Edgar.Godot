# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../dungeon/dungeon.gd"
## This adapter is shared by the sight, streaming and co-op demos.

const Party := preload("party.gd")
const SNAPSHOT_INTERVAL_MS := 500

@onready var party: Party = $Party
@onready var sync: EdgarFogSync = $FogSync

var _resync_requested := false
var _resync_after := 0
var _remote_step := Vector2i.ZERO
var _remote_cooldown := 0.0
var _snap_next := false
var _status := ""
var _transfer := ""


func _ready() -> void:
	party.page = page
	party.connected.connect(_welcome)
	party.disconnected.connect(_left)
	party.move_requested.connect(_request)
	party.map_received.connect(_receive_map)
	party.map_accepted.connect(_send_baseline)
	party.state_received.connect(_receive_state)
	party.fog_received.connect(sync.receive_packet)
	party.snapshot_requested.connect(_snapshot)
	sync.packet_ready.connect(party.send_fog)
	sync.published.connect(_published)
	sync.snapshot_needed.connect(party.request_snapshot)
	sync.applied.connect(func(_revision: int): _guide())
	sync.schedule_changed.connect(_guide)
	super()


func _start(host: bool) -> void:
	if party.peer:
		return
	var error: Error = party.start(host)
	_status = "" if error == OK else error_string(error).to_upper()
	_guide()


func _welcome() -> void:
	_resync_requested = false
	_resync_after = 0
	_status = ""
	companion.visible = true
	companion.place(Vault.pixel(remote_cell) + FEET)
	_remote_step = Vector2i.ZERO
	_remote_cooldown = 0
	sync.bind_field(null)
	_transfer = ""
	_sight()
	_refresh_rooms()
	party.send_map(edgar_renderer.seed, generation, vault.layout_stamp(), cell, remote_cell,
		vault.collected, vault.escaped, sync.timing)
	_guide()


func _send_baseline() -> void:
	# Wait until the guest has generated and verified this map. Even manual
	# mode needs one initial snapshot, independent of the movement updates.
	if _has_fog:
		sync.bind_field(fog.field, generation)
		sync.flush()
	_guide()


func _left(message: String) -> void:
	_resync_requested = false
	_snap_next = false
	_status = message
	_transfer = ""
	companion.visible = false
	player.guest = false
	companion.guest = true
	include_companion = true
	chart.companion = Vector2.INF
	_remote_step = Vector2i.ZERO
	_clear_route()
	sync.bind_field(null)
	_sight()
	_refresh_rooms()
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
	include_companion = false
	var previous := generation
	super._generate(value)
	if generation == previous or vault.layout_stamp() != stamp:
		party.close("MAP MISMATCH")
		return
	generation = epoch
	_snap_next = true
	if _has_fog:
		sync.bind_field(fog.field, generation, false)


func _send_state(ack := false) -> void:
	if party.hosting and party.paired:
		party.send_state(cell, remote_cell, vault.collected, vault.escaped, sync.timing, ack)


func _receive_state(host: Vector2i, other: Vector2i, keys: int, won: bool, timing: int, ack: bool) -> void:
	if ack and cell == other:
		_clear_route()
	remote_cell = host
	cell = other
	vault.collected = keys
	vault.escaped = won
	sync.timing = timing
	if _snap_next:
		_snap_next = false
		player.place(Vault.pixel(cell) + FEET)
		companion.place(Vault.pixel(remote_cell) + FEET)
		_framing(true)
	_refresh_rooms()
	_rewards()


func _sight() -> void:
	if not party.guest:
		super()


func _snapshot() -> void:
	if _has_fog and party.hosting and party.paired:
		_resync_requested = true


# Coalesce retries without dropping a request during the cooldown. This
# example has one reader, so recovery uses the regular publisher budget.
func _resync() -> void:
	var now := Time.get_ticks_msec()
	if sync.transmitting or now < _resync_after:
		return
	_resync_requested = false
	_resync_after = now + SNAPSHOT_INTERVAL_MS
	sync.flush(true)


func _published(_revision: int, packet_count: int, byte_count: int) -> void:
	if party.hosting and party.paired:
		_transfer = "FOG %d B / %d PKT" % [byte_count, packet_count]
		_guide()


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_H: _start(true)
			KEY_J: _start(false)
			KEY_C: party.close()
			KEY_T:
				if _has_fog and not party.guest:
					sync.timing = (int(sync.timing) + 1) % 3 as EdgarFogSync.Timing
					_send_state()
			KEY_P:
				if _has_fog and not party.guest:
					sync.flush()
					_guide()
			KEY_U:
				if _streams:
					include_companion = not include_companion
					_refresh_rooms()
					_guide()
	super(event)


func _request(dir: Vector2i) -> void:
	# Accept at most one pending cardinal input, never a position.
	if _remote_step == Vector2i.ZERO:
		_remote_step = dir


func _physics_process(delta: float) -> void:
	if party.hosting and party.paired:
		if _resync_requested:
			_resync()
		_remote_cooldown = _remote_cooldown - delta if _remote_cooldown > 0 else 0.0
		if _remote_cooldown <= 0.000001 and _remote_step != Vector2i.ZERO:
			var previous := remote_cell
			remote_cell = vault.step(remote_cell, _remote_step)
			_remote_step = Vector2i.ZERO
			_remote_cooldown += STEP
			if remote_cell != previous:
				_sight()
				_refresh_rooms()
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
			_send_state()


func _guide() -> void:
	super()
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
	if _streams and party.paired:
		info.append("U " + ("TEAM" if include_companion else "LOCAL"))
	if _has_fog:
		if party.paired:
			hud.detail += "    " + ("FOG REV %d" % sync.revision if party.guest else _transfer)
		var period := "INTERVAL" if party.guest else String.num(sync.interval, 3) + " S"
		var mode: String = ["ON CHANGE", period, "MANUAL"][sync.timing]
		info.append(("T " if not party.guest else "") + mode)
		if not party.guest and sync.timing == EdgarFogSync.Timing.MANUAL:
			info.append("P SEND")
	if party.guest:
		hud.hints.erase("G NEW SEED")
	hud.restart_hint = "WAITING FOR HOST" if party.guest else "G   NEW SEED"
	hud.status = "    /    ".join(info)
