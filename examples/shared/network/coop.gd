# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../dungeon/dungeon.gd"
## This adapter is shared by the sight, streaming and co-op demos.

const StreamedRooms := preload("../dungeon/streamed_rooms.gd")
const StreamPolicy := preload("../dungeon/stream_policy.gd")
const Party := preload("party.gd")
const FogChannel := preload("fog_channel.gd")

@onready var party: Party = $Party
@onready var companion := $World/Rook
@onready var fog: EdgarFogOfWar2D = get_node_or_null("World/Fog")
@onready var channel: FogChannel = get_node_or_null("FogSync/Channel")
@onready var sync: EdgarFogSync = get_node_or_null("FogSync")

var remote_cell := Vector2i.ZERO
var fog_origin := Vector2i.ZERO
var include_companion := true
var loaded: int:
	get: return rooms.active.size() if rooms is StreamedRooms else 0

var _brush: Shader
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
	if rooms is StreamedRooms:
		rooms.policy.changed.connect(_configure_rooms)
	if fog and fog.material is ShaderMaterial:
		_brush = fog.material.shader
	if channel:
		channel.status_changed.connect(_guide)
	super()


func _place() -> void:
	super()
	remote_cell = cell + Vector2i.RIGHT
	companion.place(Vault.pixel(remote_cell) + FEET)
	if fog:
		# Include chains and hanging decorations outside the floor.
		var bounds := vault.floor_map.bounds.grow(5)
		fog_origin = bounds.position
		fog.position = Vector2(fog_origin * Vault.TILE)
		fog.field = EdgarFogGrid.new(bounds.size)
		chart.bind_sight(fog.field, fog_origin)
		_sight()
	_refresh_rooms()


func _configure_rooms() -> void:
	for chunk: EdgarLoadableRenderer2D in rooms.chunks.values():
		rooms.policy.apply(chunk, Vault.TILE)
	_refresh_rooms()


func _refresh_rooms() -> void:
	if not rooms is StreamedRooms:
		return
	var observers: Array[Vector2i] = [cell]
	if include_companion and companion.visible:
		observers.append(remote_cell)
	rooms.refresh(observers)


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
	_sight()
	_refresh_rooms()
	party.send_map(edgar_renderer.seed, generation, vault.layout_stamp(), cell, remote_cell,
		vault.collected, vault.escaped)
	_guide()


func _left(message: String) -> void:
	_snap_next = false
	_status = message
	companion.visible = false
	player.guest = false
	companion.guest = true
	include_companion = true
	chart.companion = Vector2.INF
	_remote_step = Vector2i.ZERO
	_clear_route()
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
	_refresh_rooms()
	_rewards()


func _sight() -> void:
	if not fog or party.guest:
		return
	var observers: Array[Vector2i] = [cell]
	if companion.visible:
		observers.append(remote_cell)
	vault.update_sight(fog.field, observers, fog_origin, fog.vision_radius)


func walk_to(destination: Vector2i) -> void:
	if fog and fog.field.state_at(destination - fog_origin) == EdgarFogGrid.State.HIDDEN:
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
				if _brush:
					fog.material.shader = EdgarFogOfWar2D.DEFAULT_SHADER if fog.material.shader == _brush else _brush
			KEY_T:
				if sync and not party.guest:
					sync.timing = (int(sync.timing) + 1) % 3 as EdgarFogSync.Timing
			KEY_P:
				if sync and not party.guest:
					sync.flush()
					_guide()
			KEY_U:
				if rooms is StreamedRooms:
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
			_sight()
			_refresh_rooms()
			_send_state()


func _process(delta: float) -> void:
	super(delta)
	if vault and companion.visible:
		companion.walk(Vault.pixel(remote_cell) + FEET, delta)
		chart.companion = (companion.position - FEET) / Vault.TILE


func _guide() -> void:
	super()
	if _brush and _brush != EdgarFogOfWar2D.DEFAULT_SHADER:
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
	if rooms is StreamedRooms and party.paired:
		info.append("U " + ("TEAM" if include_companion else "LOCAL"))
	if sync:
		if party.paired and channel:
			hud.detail += "    " + ("FOG REV %d" % sync.revision if party.guest else channel.transfer)
		var period := "INTERVAL" if party.guest else String.num(sync.interval, 3) + " S"
		var mode: String = ["ON CHANGE", period, "MANUAL"][sync.timing]
		info.append(("T " if not party.guest else "") + mode)
		if not party.guest and sync.timing == EdgarFogSync.Timing.MANUAL:
			info.append("P SEND")
	if party.guest:
		hud.hints.erase("G NEW SEED")
	hud.restart_hint = "WAITING FOR HOST" if party.guest else "G   NEW SEED"
	hud.status = "    /    ".join(info)
