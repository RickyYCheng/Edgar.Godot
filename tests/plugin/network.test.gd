extends VestTest

const GAME := preload("res://examples/network/network_test.tscn")


func _peer(label: String) -> Node:
	var tree := Vest.get_tree()
	var branch := Node.new()
	branch.name = label
	tree.root.add_child(branch)
	tree.set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var game := GAME.instantiate()
	branch.add_child(game)
	return game


func _wait_for(check: Callable) -> bool:
	var end := Time.get_ticks_msec() + 3000
	while not check.call():
		if Time.get_ticks_msec() >= end:
			return false
		await Vest.get_tree().process_frame
	return true


func test_local_pair_syncs_seed_late_join_position_and_rewards() -> void:
	var host := _peer("Server")
	var guest := _peer("Client")
	host.port = 0
	host._start(true)
	expect(host._peer != null)
	if host._peer:
		host._reroll()
		host._collect(0)
		guest.port = host._peer.host.get_local_port()
		guest._start(false)
		expect(await _wait_for(func(): return guest.hud.collected == 1))
		expect_equal(host.edgar_renderer.layout, guest.edgar_renderer.layout)
		expect_not(host.courier.sailor == guest.courier.sailor)
		expect_equal(host._remote.sailor, guest.courier.sailor)
		expect_equal(guest._remote.sailor, host.courier.sailor)
		expect_not(host.courier.position == guest.courier.position)
		guest._reroll()
		expect_equal(guest.edgar_renderer.seed, 11)
		host._reroll()
		expect(await _wait_for(func(): return guest.edgar_renderer.seed == 12))
		expect_equal(guest.hud.collected, 0)
		guest.courier.position = guest._prizes[1].position
		expect(await _wait_for(func(): return guest.hud.collected == 1 and host.hud.collected == 1))
		expect(host._remote.visible)
		guest._close()
		expect_equal(guest.courier.sailor, host.courier.sailor)
		expect(await _wait_for(func(): return host._remote == null))
	for game in [host, guest]:
		var branch: Node = game.get_parent()
		game.free()
		Vest.get_tree().set_multiplayer(null, branch.get_path())
		branch.free()
