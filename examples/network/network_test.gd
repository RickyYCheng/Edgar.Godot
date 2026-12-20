extends "../shared/voyage.gd"
## Local two-window demonstration. Only the host chooses the next seed.
## Peers exchange coordinates in the generated map, never object paths or code.

@export_range(0, 65535) var port := 12345

var _peer: ENetMultiplayerPeer
var _remote: Node2D
var _elapsed := 0.0


func _ready() -> void:
	super()
	multiplayer.peer_connected.connect(_joined)
	multiplayer.peer_disconnected.connect(_left)
	multiplayer.connection_failed.connect(_close)
	multiplayer.server_disconnected.connect(_close)
	_status("Solo   •   Open a second window to sail together")


func _exit_tree() -> void:
	_close()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_H: _start(true)
			KEY_J: _start(false)
			KEY_C: _close()
	super(event)


func _start(hosting: bool) -> void:
	_close()
	_peer = ENetMultiplayerPeer.new()
	_peer.set_bind_ip("127.0.0.1")
	var error := _peer.create_server(port, 1) if hosting else _peer.create_client("127.0.0.1", port)
	if error != OK:
		_close()
		_status(error_string(error))
		return
	multiplayer.multiplayer_peer = _peer
	_status("Hosting on localhost" if hosting else "Joining localhost…")


func _close() -> void:
	if not _peer:
		return
	var previous := _peer
	_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	previous.close()
	_left(0)
	_status("Solo")


func _joined(id: int) -> void:
	if multiplayer.is_server():
		_receive_seed.rpc_id(id, edgar_renderer.seed)
		for i in _prizes.size():
			if not _prizes[i].visible:
				_award.rpc_id(id, edgar_renderer.seed, i)
	_remote = preload("../shared/courier.gd").new()
	_remote.modulate = Color(0.55, 0.9, 1, 0.9)
	_remote.z_index = 5
	_remote.hide()
	stage.add_child(_remote)
	_status("Hosting   •   2 sailors" if multiplayer.is_server() else "Joined   •   2 sailors")


func _left(_id: int) -> void:
	if _remote:
		_remote.queue_free()
		_remote = null
	if _peer:
		_status("Waiting for a sailor")


func _reroll() -> void:
	if _peer and not multiplayer.is_server():
		_status("Only the host can change the tide")
		return
	super()
	if _peer:
		_receive_seed.rpc(edgar_renderer.seed)


@rpc("authority", "reliable")
func _receive_seed(value: int) -> void:
	_generate(value)


func _process(delta: float) -> void:
	super(delta)
	_elapsed += delta
	if _remote and _peer and _elapsed > 0.05 and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_elapsed = 0
		_receive_position.rpc(edgar_renderer.seed, courier.position)


@rpc("any_peer", "unreliable_ordered")
func _receive_position(value: int, point: Vector2) -> void:
	if _remote and value == edgar_renderer.seed and point.is_finite():
		_remote.position = stage.to_local(stage.to_global(point).clamp(_sailing_area.position, _sailing_area.end))
		_remote.set("on_land", _on_land(_remote.position))
		_remote.show()
		if multiplayer.is_server():
			_check_stars(_remote.position)


func _collect(index: int) -> void:
	if _peer and not multiplayer.is_server():
		return
	super(index)
	if _remote:
		_award.rpc(edgar_renderer.seed, index)


@rpc("authority", "reliable")
func _award(value: int, index: int) -> void:
	if value == edgar_renderer.seed and index >= 0 and index < _prizes.size() and _prizes[index].visible:
		_prizes[index].hide()
		hud.collected += 1
		hud.queue_redraw()
		courier.celebrate()
