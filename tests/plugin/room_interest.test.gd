# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest


func test_room_sets_are_independent_and_membership_is_a_value() -> void:
	var first := EdgarRoomInterest.new()
	var other := EdgarRoomInterest.new()
	var rooms := PackedStringArray(["Crypt", "Crypt", "", "Shrine"])
	first.set_observer_rooms(0, rooms)
	rooms.clear()
	expect_not(first.has_room(0, ""))
	expect(first.has_room(0, "Crypt") and first.has_room(0, "Shrine"))
	expect_not(other.has_room(0, "Crypt"))
	first.set_observer_rooms(0, [])
	expect_not(first.has_room(0, "Crypt"))


func test_swapping_rooms_at_a_door_preserves_continuous_interest() -> void:
	var interest := EdgarRoomInterest.new()
	var events := []
	var observe := func(observer, actor, visible):
		expect_equal(interest.is_visible(observer, actor), visible)
		events.append([observer, actor, visible])
	interest.visibility_changed.connect(observe)
	interest.set_actor_rooms(&"Moth", ["Crypt"])
	interest.set_observer_rooms(7, ["Crypt"])
	interest.set_observer_rooms(8, ["Shrine"])
	interest.set_actor_rooms(&"Moth", ["Crypt", "Shrine"])
	interest.set_actor_rooms(&"Moth", ["Shrine", "Crypt", "Shrine"])
	interest.set_observer_rooms(7, ["Shrine"])
	interest.set_actor_rooms(&"Moth", ["Shrine"])
	expect_equal(events, [[7, &"Moth", true], [8, &"Moth", true]])
	interest.set_observer_rooms(8, [])
	interest.clear_observers()
	expect_equal(events.slice(2), [[8, &"Moth", false], [7, &"Moth", false]])
	interest.set_observer_rooms(9, ["Shrine"])
	expect(interest.is_visible(9, &"Moth"))
	interest.set_actor_rooms(&"Moth", [])
	expect_not(interest.is_visible(9, &"Moth"))
	expect_equal(events.back(), [9, &"Moth", false])
	interest.visibility_changed.disconnect(observe)


func test_a_caller_can_sample_the_final_tick_instead_of_consuming_every_change() -> void:
	var interest := EdgarRoomInterest.new()
	var check := interest.is_visible.bind(&"Guard")
	interest.set_observer_rooms(10, ["Bell"])
	interest.set_actor_rooms(&"Guard", ["Bell"])
	expect(check.call(10))
	interest.set_actor_rooms(&"Guard", ["Choir"])
	interest.set_actor_rooms(&"Guard", ["Bell"])
	expect(check.call(10))
	expect_not(check.call(11))
	interest.set_actor_rooms(&"Guard", [])
	expect_not(check.call(10))


func test_snapshots_deduplicate_doorways_and_do_not_alias_the_index() -> void:
	var interest := EdgarRoomInterest.new()
	var player := 1 << 40
	interest.set_observer_rooms(player, ["Vault", "Crypt"])
	interest.set_observer_rooms(0, ["Crypt"])
	interest.set_actor_rooms(&"Guard", ["Vault", "Crypt"])
	interest.set_actor_rooms(&"Moth", ["Vault"])
	interest.set_actor_rooms(&"Beetle", ["Garden"])
	var actors := interest.actors_for(player)
	expect_equal(actors.size(), 2)
	expect(actors.has(&"Guard"))
	expect(actors.has(&"Moth"))
	actors.clear()
	expect_equal(interest.actors_for(player).size(), 2)
	var observers := interest.observers_for(&"Guard")
	observers.sort()
	expect_equal(observers, [0, player])
	interest.set_observer_rooms(player, [])
	interest.set_actor_rooms(&"Guard", ["Vault"])
	expect_empty(interest.actors_for(player))
	expect_empty(interest.actors_for(0))
	expect_empty(interest.observers_for(&"Guard"))
	expect_equal(observers, [0, player])


func test_removing_an_actor_from_a_callback_cancels_pending_arrivals() -> void:
	var interest := EdgarRoomInterest.new()
	interest.set_observer_rooms(1, ["Vault"])
	interest.set_observer_rooms(2, ["Vault"])
	var events := []
	var remove := func(observer: int, actor: StringName, visible: bool):
		events.append([observer, visible])
		if visible:
			interest.set_actor_rooms(actor, [])
	interest.visibility_changed.connect(remove)
	interest.set_actor_rooms(&"Moth", ["Vault"])
	interest.visibility_changed.disconnect(remove)
	expect_equal(events.size(), 2)
	if events.size() == 2:
		var first: int = events.front()[0]
		expect(first in [1, 2])
		expect_equal(events, [[first, true], [first, false]])
	expect_not(interest.is_visible(1, &"Moth"))
	expect_not(interest.is_visible(2, &"Moth"))


func test_all_observers_have_left_before_the_first_disconnect_notification() -> void:
	var interest := EdgarRoomInterest.new()
	interest.set_actor_rooms(&"Guard", ["Vault"])
	for player in [1, 2, 3]:
		interest.set_observer_rooms(player, ["Vault"])
	var events := []
	var on_change := func(observer, actor, visible):
		events.append([observer, actor, visible])
		expect_empty(interest.observers_for(&"Guard"))
		interest.set_actor_rooms(&"Newcomer", ["Vault"])
	interest.visibility_changed.connect(on_change)
	interest.clear_observers()
	interest.visibility_changed.disconnect(on_change)
	expect_equal(events.size(), 3)
	for player in [1, 2, 3]:
		expect(events.has([player, &"Guard", false]))
	interest.set_observer_rooms(4, ["Vault"])
	expect(interest.is_visible(4, &"Newcomer"))


func test_moving_together_in_one_tick_preserves_replicas_and_never_reports_a_pass_by() -> void:
	var interest := EdgarRoomInterest.new()
	interest.update_rooms({1: ["Vault"], 2: ["Crypt"]},
		{&"Guard": ["Vault"], &"Moth": ["Crypt"], &"Bat": ["Gallery"]})
	var events := []
	var on_change := func(observer, actor, visible):
		events.append([observer, actor, visible])
		expect(interest.is_visible(1, &"Guard"))
		expect_not(interest.is_visible(1, &"Moth"))
		expect(interest.is_visible(2, &"Guard"))
		expect_not(interest.is_visible(2, &"Moth"))
	interest.visibility_changed.connect(on_change)
	interest.update_rooms({1: ["Crypt"]}, {&"Guard": ["Crypt"], &"Moth": []})
	interest.visibility_changed.disconnect(on_change)
	expect_equal(events.size(), 2)
	expect(events.has([2, &"Guard", true]))
	expect(events.has([2, &"Moth", false]))
	interest.update_rooms({1: [], 2: ["Gallery"]}, {})
	expect_empty(interest.actors_for(1))
	expect_equal(interest.actors_for(2), [&"Bat"])


func test_incremental_updates_match_direct_intersection_for_both_sides() -> void:
	var interest := EdgarRoomInterest.new()
	var observers := {}
	var actors := {}
	var visible := {}
	var emitted := {}
	var errors := []
	interest.visibility_changed.connect(func(observer, actor, value):
		var key := [observer, actor]
		if emitted.has(key) or visible.has(key) == value:
			errors.append(key)
		emitted[key] = true
		if value:
			visible[key] = true
		else:
			visible.erase(key)
	)
	var random := RandomNumberGenerator.new()
	random.seed = 812
	for step in 300:
		emitted.clear()
		var rooms := PackedStringArray()
		for j in random.randi_range(0, 4):
			rooms.append(str(random.randi_range(0, 10)))
		if step % 3 == 0:
			var moving: Dictionary[int, PackedStringArray] = {}
			var crossing: Dictionary[StringName, PackedStringArray] = {}
			for i in 3:
				moving[random.randi_range(1, 6)] = rooms.slice(i)
				crossing[StringName("Bat%d" % random.randi_range(1, 12))] = rooms.slice(0, i + 1)
			observers.merge(moving, true)
			actors.merge(crossing, true)
			interest.update_rooms(moving, crossing)
		elif random.randi() % 2:
			var id := random.randi_range(1, 6)
			observers[id] = rooms
			interest.set_observer_rooms(id, rooms)
		else:
			var actor := StringName("Bat%d" % random.randi_range(1, 12))
			actors[actor] = rooms
			interest.set_actor_rooms(actor, rooms)
		for observer in observers:
			for actor in actors:
				var shared := false
				for room in actors[actor]:
					if observers[observer].has(room):
						shared = true
						break
				if visible.has([observer, actor]) != shared or interest.is_visible(observer, actor) != shared:
					fail("Unexpected membership at step %d" % step)
					return
	expect_empty(errors)
