# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const _FogSync := preload("res://examples/shared/network/fog/fog_sync.gd")
const State := EdgarFogGrid.State


class TaggedFormat extends EdgarFogDataFormat:
	func encode(field: EdgarFogGrid, regions: Array[Rect2i] = []) -> PackedByteArray:
		return PackedByteArray([0x7f]) + super.encode(field, regions)

	func apply(field: EdgarFogGrid, bytes: PackedByteArray) -> bool:
		return bytes.size() > 1 and bytes[0] == 0x7f and super.apply(field, bytes.slice(1))


func _sample(size := Vector2i(43, 29)) -> EdgarFogGrid:
	var field := EdgarFogGrid.new(size)
	field.paint_circle(Vector2i(8, 10), 7)
	field.paint_circle(size - Vector2i(8, 9), 6)
	field.begin_visibility_pass()
	field.paint_circle(size / 2, 6)
	return field


func _same(a: EdgarFogGrid, b: EdgarFogGrid) -> bool:
	var all := Rect2i(Vector2i.ZERO, a.size)
	return a.size == b.size and a.snapshot() == b.snapshot() and a.read_region(all, true) == b.read_region(all, true)


func test_unused_mask_bits_never_turn_an_unchanged_reset_into_a_full_transfer() -> void:
	for size in [Vector2i.ONE, Vector2i(8, 3), Vector2i(16, 2), Vector2i(65, 65)]:
		var field := EdgarFogGrid.new(size)
		var sender := _FogSync.new()
		sender.data_format.compress = false
		sender.timing = _FogSync.Timing.MANUAL
		sender.bind_field(field)
		var rows := PackedInt32Array()
		for y in size.y:
			rows.append_array([0, size.x])
		field.paint_rows(0, rows)
		var canonical := field.snapshot()
		expect(sender.flush() > 0)
		field.reset(true)
		expect_equal(field.snapshot(), canonical)
		expect_equal(sender.flush(), 0)
		# Older full reveals set every padding bit. They represent the same map.
		var legacy := canonical.duplicate()
		legacy.fill(255)
		expect(field.restore(legacy))
		expect_equal(field.uniform_state, State.VISIBLE)
		expect_equal(field.snapshot(), canonical)
		expect_equal(sender.flush(), 0)
		expect_equal(sender.revision, 1)
		expect_equal(legacy.count(255), legacy.size())
		field.begin_visibility_pass()
		expect(sender.flush() > 0)
		expect(field.restore(legacy, false))
		expect_equal(field.uniform_state, State.EXPLORED)
		expect_equal(sender.flush(), 0)
		expect(sender.flush(true) > 0)
		sender.free()


func test_fragment_cap_atomic_delivery_gaps_and_stale_map_id() -> void:
	var source := _sample()
	var sender := _FogSync.new()
	var receiver := _FogSync.new()
	sender.data_format.compress = false
	sender.max_packet_bytes = 64
	sender.bind_field(source, 13)
	receiver.bind_field(EdgarFogGrid.new(source.size), 13, false)
	var packets: Array[PackedByteArray] = []
	var misses := []
	sender.packet_ready.connect(packets.append)
	receiver.snapshot_needed.connect(func(): misses.append(true))
	var total := sender.flush()
	expect(packets.size() > 2)
	var bytes := 0
	for packet in packets:
		bytes += packet.size()
		expect(packet.size() <= 64)
		expect_equal(receiver.field.uniform_state, State.HIDDEN)
		expect(receiver.receive_packet(packet))
	expect_equal(bytes, total)
	expect_equal(receiver.revision, 1)
	expect(_same(source, receiver.field))
	expect_not(receiver.receive_packet(packets[0]))
	expect_not(sender.receive_packet(packets[0]))
	expect_equal(receiver.flush(true), 0)
	var old := packets.back() as PackedByteArray
	packets.clear()
	source.paint_circle(Vector2i(1, 1), 2)
	expect(sender.flush() < total)
	expect_equal(packets.size(), 1)
	expect(receiver.receive_packet(packets[0]))
	expect(_same(source, receiver.field))
	packets.clear()
	source.paint_circle(Vector2i(10, 1), 1)
	sender.flush()
	packets.clear()
	source.paint_circle(Vector2i(20, 1), 1)
	sender.flush()
	expect_not(receiver.receive_packet(packets[0]))
	expect_equal(misses.size(), 1)
	for packet in sender.snapshot_packets():
		expect(receiver.receive_packet(packet))
	expect(_same(source, receiver.field))
	receiver.bind_field(EdgarFogGrid.new(source.size), 14, false)
	expect_not(receiver.receive_packet(old))
	expect_not(receiver.receive_packet(sender.snapshot_packets()[0]))
	expect_equal(receiver.field.uniform_state, State.HIDDEN)
	sender.free()
	receiver.free()


func test_manual_interval_and_per_frame_coalescing() -> void:
	var clock := _FogSync.new()
	clock.timing = _FogSync.Timing.MANUAL
	var field := _sample()
	clock.bind_field(field, 1)
	Vest.get_tree().root.add_child(clock)
	await Vest.get_tree().process_frame
	expect_equal(clock.revision, 0)
	expect_not(clock.is_processing())
	expect(clock.flush() > 0)
	expect_equal(clock.flush(), 0)
	clock.timing = _FogSync.Timing.INTERVAL
	clock.interval = 1.0
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(24, 10), 1)
	clock._process(0.8)
	expect_equal(clock.revision, 1)
	clock._process(0.3)
	expect_equal(clock.revision, 2)
	expect_not(clock.is_processing())
	clock.timing = _FogSync.Timing.ON_CHANGE
	field.paint_circle(Vector2i(2, 11), 2)
	field.paint_circle(Vector2i(35, 26), 2)
	expect(clock.pending)
	await Vest.get_tree().process_frame
	await Vest.get_tree().process_frame
	expect_equal(clock.revision, 3)
	expect_not(clock.pending)
	clock.data_format.include_visibility = false
	expect(clock.pending)
	clock.bind_field(null)
	expect_not(clock.pending)
	field.reset()
	expect_not(clock.pending)
	clock.free()


func test_one_snapshot_request_per_broken_frame_and_recovery_after_gap() -> void:
	var source := _sample()
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.max_packet_bytes = 64
	sender.data_format.compress = false
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var packets: Array[PackedByteArray] = []
	var requests := []
	sender.packet_ready.connect(packets.append)
	reader.snapshot_needed.connect(func(): requests.append(true))
	sender.flush()
	for i in 2:
		expect(packets.size() >= 4)
		var before := reader.field.snapshot()
		expect(reader.receive_packet(packets[0]))
		for packet in packets.slice(2):
			expect_not(reader.receive_packet(packet))
		expect_equal(requests.size(), i + 1)
		expect_equal(reader.field.snapshot(), before)
		for packet in sender.snapshot_packets():
			expect(reader.receive_packet(packet))
		expect(_same(source, reader.field))
		packets.clear()
		source.paint_circle(Vector2i(20, 12), 15, false)
		sender.flush()
	sender.free()
	reader.free()


func test_packet_listener_can_edit_without_interleaving_revisions_or_old_maps() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	sender.max_packet_bytes = 64
	sender.data_format.compress = false
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var sent := []
	var frames := []
	sender.packet_ready.connect(func(packet: PackedByteArray):
		sent.append(packet)
		if sent.size() == 1:
			source.paint_circle(Vector2i.ZERO)
			expect_equal(sender.flush(), 0)
		expect(reader.receive_packet(packet))
	)
	sender.published.connect(func(serial: int, count: int, bytes: int):
		frames.append([serial, count, bytes]))
	var bytes := sender.flush()
	expect_equal(frames, [[1, sent.size(), bytes]])
	expect(sender.pending)
	expect_equal(reader.field.state_at(Vector2i.ZERO), State.HIDDEN)
	sender.flush()
	expect(_same(source, reader.field))
	expect_equal(frames.size(), 2)
	var prior := sent.size()
	sender.packet_ready.connect(func(_packet): sender.bind_field(null), CONNECT_ONE_SHOT)
	sender.flush(true)
	expect_equal(sent.size(), prior + 1)
	expect_equal(frames.size(), 2)
	expect_not(sender.pending)
	sender.free()
	reader.free()


func test_late_join_does_not_consume_another_readers_pending_pass() -> void:
	var sender := _FogSync.new()
	var a := _FogSync.new()
	var b := _FogSync.new()
	var field := _sample(Vector2i(1033, 35))
	sender.bind_field(field)
	a.bind_field(EdgarFogGrid.new(field.size), 0, false)
	b.bind_field(EdgarFogGrid.new(field.size), 0, false)
	sender.packet_ready.connect(a.receive_packet)
	sender.flush()
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(0, 4), 1)
	field.paint_circle(Vector2i(1029, 2), 4)
	for packet in sender.snapshot_packets():
		expect(b.receive_packet(packet))
	expect(sender.pending)
	expect(_same(b.field, field))
	expect_not(_same(a.field, field))
	sender.packet_ready.connect(b.receive_packet)
	sender.flush()
	expect(_same(a.field, field))
	expect(_same(b.field, field))
	expect_equal(a.revision, b.revision)
	sender.free()
	a.free()
	b.free()


func test_delta_tracks_net_changes_and_omits_visibility_for_exploration_only() -> void:
	for visibility in [true, false]:
		var sender := _FogSync.new()
		var reader := _FogSync.new()
		var grid := EdgarFogGrid.new(Vector2i(1031, 57))
		grid.paint_circle(Vector2i(127, 4), 3)
		sender.data_format.include_visibility = visibility
		sender.bind_field(grid)
		reader.bind_field(EdgarFogGrid.new(grid.size), 0, false)
		sender.packet_ready.connect(reader.receive_packet)
		sender.flush()
		grid.begin_visibility_pass()
		grid.paint_circle(Vector2i(127, 4), 3)
		expect_equal(sender.flush(), 0)
		expect_equal(sender.revision, 1)
		expect_not(sender.pending)
		grid.begin_visibility_pass()
		var dimmed := sender.flush()
		expect((dimmed > 0) == visibility)
		grid.paint_circle(Vector2i(10, 31))
		grid.paint_circle(Vector2i(994, 17))
		var bytes := sender.flush()
		expect(bytes > 0 and bytes <= 48)
		expect_equal(reader.field.snapshot(), grid.snapshot())
		expect_equal(reader.field.state_at(Vector2i(994, 17)), State.VISIBLE if visibility else State.EXPLORED)
		if visibility:
			expect(_same(grid, reader.field))
		grid.paint_circle(Vector2i(10, 31), 0, false)
		grid.paint_circle(Vector2i(10, 31))
		expect_equal(sender.flush(), 0)
		expect_equal(reader.revision, sender.revision)
		sender.free()
		reader.free()


func test_late_join_sees_a_pending_change_that_is_undone_before_flush() -> void:
	var source := EdgarFogGrid.new(Vector2i(135, 9))
	var sender := _FogSync.new()
	var a := _FogSync.new()
	var b := _FogSync.new()
	sender.bind_field(source, 3)
	a.bind_field(EdgarFogGrid.new(source.size), 3, false)
	b.bind_field(EdgarFogGrid.new(source.size), 3, false)
	sender.packet_ready.connect(a.receive_packet)
	sender.flush()
	source.paint_circle(Vector2i(128, 3))
	for packet in sender.snapshot_packets():
		expect(b.receive_packet(packet))
	expect_not(_same(a.field, b.field))
	sender.packet_ready.connect(b.receive_packet)
	source.paint_circle(Vector2i(128, 3), 0, false)
	expect(sender.flush() > 0)
	expect(_same(source, a.field))
	expect(_same(source, b.field))
	expect_equal(a.revision, b.revision)
	sender.free()
	a.free()
	b.free()


func test_custom_format_and_explicit_snapshots_survive_unchanged_passes() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.data_format = TaggedFormat.new()
	reader.data_format = TaggedFormat.new()
	var grid := EdgarFogGrid.new(Vector2i(31, 9))
	sender.bind_field(grid)
	reader.bind_field(EdgarFogGrid.new(grid.size), 0, false)
	sender.packet_ready.connect(reader.receive_packet)
	expect(sender.flush() > 0)
	grid.reset()
	expect_equal(sender.flush(), 0)
	grid.paint_circle(Vector2i(4, 5))
	expect(sender.flush() > 0)
	expect_equal(reader.revision, 2)
	expect(_same(grid, reader.field))
	expect(sender.flush(true) > 0)
	expect_equal(reader.revision, 3)
	sender.send_deltas = false
	expect(sender.flush() > 0)
	grid.paint_circle(Vector2i(5, 5))
	expect(sender.flush() > 0)
	expect(_same(grid, reader.field))
	expect_equal(reader.revision, 5)
	sender.free()
	reader.free()


# This format sends up to two individual cell rectangles without compression.
class PairFormat extends EdgarFogDataFormat:
	signal comparing

	func sparse_edit_limit() -> int:
		comparing.emit()
		return 2

	func encode_delta(field: EdgarFogGrid, _areas: Array[Rect2i], edits: Array[Rect2i]) -> PackedByteArray:
		return encode(field, edits)


func test_data_format_chooses_the_delta_limit_independently_of_compression() -> void:
	var source := EdgarFogGrid.new(Vector2i(48, 32))
	var data_format := PairFormat.new()
	data_format.compress = false
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.data_format = data_format
	reader.data_format = data_format
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender.packet_ready.connect(reader.receive_packet)
	expect(sender.flush() > 0)
	source.paint_circle(Vector2i(1, 2))
	source.paint_circle(Vector2i(29, 10))
	var cells: Array[Rect2i] = [Rect2i(1, 2, 1, 1), Rect2i(29, 10, 1, 1)]
	expect_equal(sender.flush(), _FogSync.HEADER + data_format.encode(source, cells).size())
	expect(_same(source, reader.field))
	source.paint_circle(Vector2i(1, 3))
	source.paint_circle(Vector2i(29, 11))
	source.paint_circle(Vector2i(6, 6))
	expect_equal(sender.flush(), _FogSync.HEADER + data_format.encode(source, [Rect2i(1, 3, 29, 9)]).size())
	expect(_same(source, reader.field))
	sender.free()
	reader.free()


func test_changing_a_format_during_delta_selection_requires_a_new_snapshot() -> void:
	var source := _sample()
	var previous := PairFormat.new()
	var sender := _FogSync.new()
	sender.data_format = previous
	sender.bind_field(source)
	expect(sender.flush() > 0)
	var replacement := EdgarFogDataFormat.new()
	replacement.compress = false
	previous.comparing.connect(func(): sender.data_format = replacement, CONNECT_ONE_SHOT)
	source.paint_circle(Vector2i.ZERO)
	expect_equal(sender.flush(), 0)
	expect_equal(sender.revision, 1)
	expect(sender.pending)
	expect_equal(sender.flush(), _FogSync.HEADER + replacement.encode(source).size())
	expect_equal(sender.revision, 2)
	previous.include_visibility = false
	expect_not(sender.pending)
	replacement.include_visibility = false
	expect(sender.pending)
	sender.free()


class MeteredSender extends _FogSync:
	var now := 0

	func _clock_usec() -> int:
		return now

	func tick(ms: int) -> void:
		now += ms * 1000
		_process(ms / 1000.0)


func _metered(source: EdgarFogGrid) -> MeteredSender:
	var sender := MeteredSender.new()
	sender.max_packet_bytes = 64
	sender.max_bytes_per_second = 640
	sender.timing = _FogSync.Timing.MANUAL
	sender.data_format.compress = false
	sender.bind_field(source)
	return sender


func test_a_format_switch_discards_unsent_fragments_and_restarts_with_a_snapshot() -> void:
	var source := _sample()
	var sender := _metered(source)
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var sent: Array[int] = []
	var applied: Array[int] = []
	sender.packet_ready.connect(reader.receive_packet)
	sender.published.connect(func(rev, _count, _bytes): sent.append(rev))
	reader.applied.connect(applied.append)
	expect(sender.flush() > sender.max_packet_bytes)
	expect(sender.transmitting)
	var replacement := TaggedFormat.new()
	sender.data_format = replacement
	reader.data_format = replacement
	expect_not(sender.transmitting)
	expect(sender.pending)
	sender.max_bytes_per_second = 0
	expect(sender.flush() > 0)
	expect_equal(sent, [2])
	expect_equal(applied, [2])
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_paced_manual_flush_is_atomic_and_keeps_later_edits_pending() -> void:
	var source := _sample()
	var initial := _sample()
	var sender := _metered(source)
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var packets: Array[PackedByteArray] = []
	var reports := []
	sender.packet_ready.connect(packets.append)
	sender.packet_ready.connect(reader.receive_packet)
	sender.published.connect(func(rev, count, bytes): reports.append([rev, count, bytes]))
	var total := sender.flush()
	expect(total > 128)
	expect_equal(packets.size(), 1)
	expect(sender.transmitting and sender.pending and sender.is_processing())
	source.paint_circle(Vector2i.ZERO)
	sender.tick(99)
	expect_equal(packets.size(), 1)
	sender.tick(1)
	expect_equal(packets.size(), 2)
	for i in 15:
		if not sender.transmitting:
			break
		expect_equal(reader.revision, 0)
		expect_equal(reader.field.uniform_state, State.HIDDEN)
		expect_empty(reports)
		sender.tick(100)
	expect_equal(reports, [[1, packets.size(), total]])
	var sent := 0
	for packet in packets:
		sent += packet.size()
	expect_equal(sent, total)
	expect(_same(initial, reader.field))
	expect(sender.pending and not sender.transmitting)
	expect_not(sender.is_processing())
	expect(sender.flush() > 0)
	sender.tick(1000)
	expect(_same(source, reader.field))
	expect_not(sender.pending)
	expect_equal(reports.size(), 2)
	sender.free()
	reader.free()


func test_busy_publisher_coalesces_updates_and_paces_requested_snapshots() -> void:
	var field := _sample()
	var sender := _metered(field)
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(field.size), 0, false)
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	for i in 25:
		field.paint_circle(Vector2i(i, 0))
		expect_equal(sender.flush(i == 20), 0)
	expect_equal(packets.size(), 1)
	sender.tick(60000)
	# Even after a minute of inactivity, at most 100 ms of credit plus one packet.
	expect_equal(packets.size(), 3)
	for i in 30:
		if not sender.pending:
			break
		sender.tick(100)
	expect_not(sender.is_processing())
	expect_equal(reader.revision, 2)
	expect_equal(sender.revision, 2)
	expect(_same(field, reader.field))
	var serial := 1
	for packet in packets:
		var next := packet.decode_u32(8)
		expect(next >= serial)
		serial = next
		expect(bool(packet.decode_u32(12) & _FogSync.FULL))
	sender.free()
	reader.free()


func test_switch_streams_and_change_budget_while_fragmented() -> void:
	var field := _sample()
	var sender := _metered(field)
	var packets: Array[PackedByteArray] = []
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(field.size), 0, false)
	sender.packet_ready.connect(packets.append)
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	var stale := packets.front() as PackedByteArray
	expect_equal(reader.revision, 0)
	field.reset(true)
	sender.bind_field(field, 7)
	reader.bind_field(EdgarFogGrid.new(field.size), 7, false)
	sender.flush()
	expect_equal(packets.size(), 1)
	expect_not(reader.receive_packet(stale))
	sender.tick(100)
	expect_equal(packets.size(), 2)
	expect_equal(packets[1].decode_u32(4), 7)
	sender.max_bytes_per_second = 0
	sender.tick(0)
	expect_equal(reader.revision, 1)
	expect(_same(field, reader.field))
	expect_not(sender.pending)
	sender.free()
	reader.free()


func test_late_join_mid_transfer_and_interval_edits_converge() -> void:
	var field := _sample()
	var sender := _metered(field)
	var a := _FogSync.new()
	var b := _FogSync.new()
	a.bind_field(EdgarFogGrid.new(field.size), 0, false)
	b.bind_field(EdgarFogGrid.new(field.size), 0, false)
	sender.packet_ready.connect(a.receive_packet)
	sender.timing = _FogSync.Timing.INTERVAL
	sender.interval = 0.5
	sender.tick(500)
	expect(sender.transmitting)
	field.paint_circle(Vector2i.ZERO)
	for packet in sender.snapshot_packets():
		expect(b.receive_packet(packet))
	expect(_same(field, b.field))
	sender.packet_ready.connect(b.receive_packet)
	field.paint_circle(Vector2i.ZERO, 0, false)
	for i in 25:
		sender.tick(100)
		if not sender.pending:
			break
	expect_equal(sender.revision, 2)
	expect_equal(b.revision, a.revision)
	expect(_same(field, a.field))
	expect(_same(field, b.field))
	expect_not(sender.pending)
	a.free()
	b.free()
	sender.free()


func test_32_bit_revision_wrap_rejects_the_previous_snapshot() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender._revision = 0xfffffffe
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	var stale := sender.snapshot_packets()
	expect_equal(reader.revision, 0xffffffff)
	for i in 2:
		source.paint_circle(Vector2i(i, 0))
		expect(sender.flush() > 0)
		expect_equal(reader.revision, i)
		expect_not(reader.receive_packet(stale.front()))
		expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_rebind_during_restore_never_advances_the_new_map() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	var next := EdgarFogGrid.new(source.size)
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	reader.field.changed.connect(func(_area): reader.bind_field(next, 1, false), CONNECT_ONE_SHOT)
	sender.packet_ready.connect(reader.receive_packet)
	var applied := []
	reader.applied.connect(applied.append)
	sender.flush()
	expect_empty(applied)
	expect_equal(reader.revision, 0)
	expect_equal(reader.field, next)
	expect_equal(next.uniform_state, State.HIDDEN)
	sender.bind_field(source, 1)
	sender.flush()
	expect_equal(applied, [1])
	expect(_same(source, next))
	reader.free()
	sender.free()


func test_edits_spanning_the_whole_field_still_send_only_changed_cells() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var grid := EdgarFogGrid.new(Vector2i(96, 72))
	sender.bind_field(grid, 7)
	reader.bind_field(EdgarFogGrid.new(grid.size), 7, false)
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	var edits: Dictionary[Vector2i, State] = {
		Vector2i.ZERO: State.EXPLORED,
		grid.size - Vector2i.ONE: State.VISIBLE,
	}
	expect(grid.set_cells(edits))
	var count := sender.flush()
	expect(count > 0 and count < 44)
	expect_not(bool(packets[0].decode_u32(12) & _FogSync.FULL))
	expect(_same(grid, reader.field))
	grid.reset()
	expect(sender.flush() > 0)
	expect(bool(packets[1].decode_u32(12) & _FogSync.FULL))
	expect(_same(grid, reader.field))
	sender.free()
	reader.free()


func test_a_changed_listener_can_supply_the_next_packet_without_interleaving_revisions() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := EdgarFogGrid.new(Vector2i(12, 5))
	source.paint_circle(Vector2i.ZERO)
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	sender.flush()
	source.paint_circle(Vector2i.ONE)
	sender.flush()
	var calls := []
	reader.field.changed.connect(func(_area):
		calls.append("change")
		if calls.size() == 1:
			expect(reader.receive_packet(packets[1]))
	)
	reader.applied.connect(func(rev): calls.append(rev))
	reader.snapshot_needed.connect(func(): calls.append("gap"))
	expect(reader.receive_packet(packets[0]))
	expect_equal(calls, ["change", 1, "change", 2])
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_revision_zero_retains_its_order_after_a_gap() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender._revision = 0xfffffffe
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	sender.flush()
	var stale := sender.snapshot_packets()
	for packet in packets:
		expect(reader.receive_packet(packet))
	for i in 3:
		packets.clear()
		source.paint_circle(Vector2i(i, 0))
		sender.flush()
		if i == 1:
			continue
		for packet in packets:
			expect_equal(reader.receive_packet(packet), i == 0)
	expect_equal(reader.revision, 0)
	for packet in stale:
		expect_not(reader.receive_packet(packet))
	expect_equal(reader.revision, 0)
	for packet in sender.snapshot_packets():
		expect(reader.receive_packet(packet))
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_stale_or_duplicate_fragments_cannot_interrupt_a_newer_snapshot() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	sender.data_format.compress = false
	sender.max_packet_bytes = 64
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var requests := []
	reader.snapshot_needed.connect(func(): requests.append(true))
	sender.flush()
	var older := sender.snapshot_packets()
	source.paint_circle(Vector2i.ZERO)
	sender.flush()
	var current := sender.snapshot_packets()
	expect(reader.receive_packet(current[0]))
	expect_not(reader.receive_packet(older[0]))
	expect_not(reader.receive_packet(older[1]))
	for packet in current.slice(1):
		expect(reader.receive_packet(packet))
		expect_not(reader.receive_packet(packet))
	expect_empty(requests)
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


class InteractiveFormat extends EdgarFogDataFormat:
	signal encoded

	func encode(field: EdgarFogGrid, regions: Array[Rect2i] = []) -> PackedByteArray:
		var bytes := super.encode(field, regions)
		encoded.emit()
		return bytes


func test_a_data_format_cannot_publish_the_previous_map_under_a_new_stream_id() -> void:
	var sender := _FogSync.new()
	var data_format := InteractiveFormat.new()
	sender.data_format = data_format
	var first := _sample()
	var second := EdgarFogGrid.new(first.size)
	sender.bind_field(first, 1)
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	data_format.encoded.connect(sender.bind_field.bind(second, 2), CONNECT_ONE_SHOT)
	expect_equal(sender.flush(), 0)
	expect_empty(packets)
	expect_equal(sender.revision, 0)
	expect(sender.pending)
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(second.size), 2, false)
	sender.packet_ready.connect(reader.receive_packet)
	expect(sender.flush() > 0)
	expect_equal(reader.revision, 1)
	expect(_same(second, reader.field))
	data_format.encoded.connect(sender.bind_field.bind(first, 3), CONNECT_ONE_SHOT)
	expect_empty(sender.snapshot_packets())
	sender.free()
	reader.free()


func test_an_edit_during_encoding_is_kept_for_the_next_publication() -> void:
	var data_format := InteractiveFormat.new()
	var source := _sample()
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.data_format = data_format
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	source.paint_circle(Vector2i.ONE)
	data_format.encoded.connect(source.paint_circle.bind(Vector2i.ZERO), CONNECT_ONE_SHOT)
	expect_equal(sender.flush(), 0)
	expect(sender.pending)
	expect(sender.flush() > 0)
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_a_repair_can_arrive_synchronously_from_snapshot_needed() -> void:
	var source := _sample()
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender.data_format.compress = false
	sender.max_packet_bytes = 64
	sender.flush()
	reader.snapshot_needed.connect(func():
		for packet in sender.snapshot_packets():
			expect(reader.receive_packet(packet))
	)
	source.paint_circle(Vector2i.ZERO)
	sender.packet_ready.connect(reader.receive_packet)
	sender.flush()
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_a_manual_flush_on_the_first_change_includes_the_whole_pass() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 8))
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var sizes: Array[int] = []
	sender.timing = _FogSync.Timing.MANUAL
	# Register before the publisher. Listener order must not delay the second region.
	source.changed.connect(func(_area): sizes.append(sender.flush()))
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	sender.packet_ready.connect(reader.receive_packet)
	expect(sender.flush() > 0)
	source.batch_update(func(field: EdgarFogGrid):
		field.paint_circle(Vector2i.ONE)
		field.paint_circle(Vector2i(700, 2))
	)
	expect_equal(sizes.size(), 2)
	expect(sizes[0] > 0)
	expect_equal(sizes[1], 0)
	expect_equal(reader.revision, 2)
	expect(_same(source, reader.field))
	expect_not(sender.pending)
	reader.free()
	sender.free()


func test_a_partial_team_pass_cannot_escape_in_a_forced_or_late_join_snapshot() -> void:
	var source := EdgarFogGrid.new(Vector2i(800, 8))
	var sender := _FogSync.new()
	sender.timing = _FogSync.Timing.MANUAL
	sender.bind_field(source)
	source.batch_update(func(field: EdgarFogGrid):
		field.paint_circle(Vector2i.ONE)
		expect_empty(sender.snapshot_packets())
		expect_equal(sender.flush(true), 0)
		expect_equal(sender.revision, 0)
		field.paint_circle(Vector2i(700, 2))
	)
	expect(sender.pending)
	expect(sender.flush() > 0)
	expect_equal(sender.revision, 1)
	sender.free()


func test_rebind_during_a_grid_notification_does_not_dirty_the_next_stream() -> void:
	var old := _sample()
	var next := _sample()
	var sender := _FogSync.new()
	old.regions_changed.connect(func(_areas, _generation):
		sender.bind_field(next, 2)
		sender.flush()
	, CONNECT_ONE_SHOT)
	sender.bind_field(old, 1)
	sender.flush()
	old.paint_circle(Vector2i.ZERO)
	expect_equal(sender.field, next)
	expect_equal(sender.revision, 1)
	expect_not(sender.pending)
	expect_not(old.regions_changed.has_connections())
	sender.free()
	expect_not(next.regions_changed.has_connections())


func test_a_previous_format_notification_cannot_cancel_a_replacement_snapshot() -> void:
	var sender := _metered(_sample())
	var previous := EdgarFogDataFormat.new()
	var current := EdgarFogDataFormat.new()
	current.compress = false
	previous.changed.connect(func():
		sender.data_format = current
		sender.flush()
	, CONNECT_ONE_SHOT)
	sender.data_format = previous
	previous.include_visibility = false
	expect(sender.transmitting)
	expect_not(previous.changed.has_connections())
	sender.free()
	expect_not(current.changed.has_connections())


func test_returning_to_the_same_grid_cannot_revive_its_old_callback() -> void:
	var sender := _FogSync.new()
	var source := _sample()
	var old_grid: WeakRef = weakref(source)
	var old_format: WeakRef = weakref(sender.data_format)
	source.regions_changed.connect(func(_areas, _generation):
		var current := sender.field
		sender.bind_field(null)
		sender.bind_field(current, 11)
		sender.flush()
	, CONNECT_ONE_SHOT)
	sender.bind_field(source, 10)
	sender.flush()
	source.paint_circle(Vector2i.ZERO)
	expect_not(sender.pending)
	expect_equal(sender.revision, 1)
	source = null
	sender.bind_field(null)
	sender.data_format = EdgarFogDataFormat.new()
	expect_equal(old_grid.get_ref(), null)
	expect_equal(old_format.get_ref(), null)
	sender.free()


func test_a_reader_cannot_join_fragments_across_data_format_changes() -> void:
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	sender.data_format.compress = false
	sender.max_packet_bytes = 64
	sender.bind_field(source)
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	var fragments := sender.snapshot_packets()
	expect(fragments.size() > 1)
	expect(reader.receive_packet(fragments.front()))
	reader.data_format = EdgarFogDataFormat.new()
	for fragment in fragments.slice(1):
		reader.receive_packet(fragment)
	expect_equal(reader.field.uniform_state, State.HIDDEN)
	for fragment in fragments:
		expect(reader.receive_packet(fragment))
	expect(_same(source, reader.field))
	reader.free()
	sender.free()


func test_unmounted_publisher_releases_subscriptions_and_resumes_with_a_new_baseline() -> void:
	var root := Vest.get_tree().root
	var source := _sample()
	var sender := _metered(source)
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	root.add_child(sender)
	sender.flush()
	expect(sender.transmitting)
	var revision := sender.revision
	root.remove_child(sender)
	expect_not(source.regions_changed.has_connections())
	expect_not(sender.data_format.changed.has_connections())
	expect_not(sender.transmitting)
	expect_not(sender.is_processing())
	expect_empty(sender.snapshot_packets())
	source.paint_circle(Vector2i.ZERO)
	sender.data_format = EdgarFogDataFormat.new()
	expect_not(sender.data_format.changed.has_connections())
	packets.clear()
	sender.max_bytes_per_second = 0
	root.add_child(sender)
	expect_equal(source.regions_changed.get_connections().size(), 1)
	sender.flush()
	expect_equal(sender.revision, revision + 1)
	var reader := _FogSync.new()
	reader.bind_field(EdgarFogGrid.new(source.size), 0, false)
	for packet in packets:
		expect(reader.receive_packet(packet))
	expect(_same(source, reader.field))
	sender.free()
	reader.free()


func test_continuous_trail_replays_over_fragmented_updates_and_save_restore() -> void:
	var field := EdgarFogGrid.new(Vector2i(243, 85))
	var brush := EdgarFogBrush.new(field, Rect2(-1920, -600, 3840, 1200))
	var peer := EdgarFogGrid.new(field.size)
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	sender.max_packet_bytes = 64
	sender.bind_field(field, 65)
	reader.bind_field(peer, 65, false)
	sender.packet_ready.connect(reader.receive_packet)
	brush.paint_stroke(Vector2(-1800, -350), Vector2(620, 212), 115.75)
	expect(sender.flush() > 64)
	for i in 8:
		field.begin_visibility_pass()
		brush.paint_circle(Vector2(620 + 33.5 * i, 212 + 16.2 * i), 180.25)
		brush.paint_circle(Vector2(-400, 282 - 42.75 * i), 200.5)
		expect(sender.flush() > 0)
		expect_equal(peer.snapshot(), field.snapshot())
		var all := Rect2i(Vector2i.ZERO, field.size)
		expect_equal(field.read_region(all, true), peer.read_region(all, true))
	var saved := field.snapshot()
	field.reset()
	expect(field.restore(saved, false))
	expect_equal(brush.state_at(Vector2(-1800, -350)), State.EXPLORED)
	sender.free()
	reader.free()


func test_send_only_the_coarse_field_and_skip_changes_within_a_block() -> void:
	var source := EdgarFogGrid.new(Vector2i(98, 67))
	var map := EdgarFogPartition.new(source, Vector2i(4, 3))
	var replica := EdgarFogGrid.new(map.field.size)
	var host := _FogSync.new()
	var guest := _FogSync.new()
	host.bind_field(map.field, 20)
	guest.bind_field(replica, 20, false)
	host.packet_ready.connect(guest.receive_packet)
	source.paint_circle(Vector2i(4, 3))
	expect(host.flush() > 0)
	expect_equal(replica.state_at(Vector2i.ONE), State.VISIBLE)
	expect(map.field.snapshot().size() * 10 < source.snapshot().size())
	source.paint_circle(Vector2i(5, 4))
	expect_not(host.pending)
	expect_equal(host.flush(), 0)
	source.begin_visibility_pass()
	expect(host.flush() > 0)
	expect_equal(replica.state_at(Vector2i.ONE), State.EXPLORED)
	host.free()
	guest.free()


func test_first_display_field_read_can_bind_a_coarse_publisher() -> void:
	var view := EdgarFogOfWar2D.new()
	view.tile_size = 4
	view.width = 33
	view.height = 23
	view.partition_size = Vector2i(4, 3)
	var sender := _FogSync.new()
	sender.bind_field(view.display_field, 16)
	expect_equal(sender.field.size, Vector2i(3, 2))
	expect_equal(sender.field, view.display_field)
	expect_not_equal(sender.field, view.field)
	view.field.paint_circle(Vector2i(8, 5))
	expect_equal(sender.field.state_at(Vector2i(2, 1)), State.VISIBLE)
	sender.free()
	view.free()


func test_remounted_reader_keeps_its_revision_but_requires_a_fresh_snapshot() -> void:
	var root := Vest.get_tree().root
	var sender := _FogSync.new()
	var reader := _FogSync.new()
	var source := _sample()
	var copy := EdgarFogGrid.new(source.size)
	sender.bind_field(source)
	reader.bind_field(copy, 0, false)
	root.add_child(reader)
	var repair := []
	reader.snapshot_needed.connect(func(): repair.append(reader.revision))
	var packets: Array[PackedByteArray] = []
	sender.packet_ready.connect(packets.append)
	sender.flush()
	var old := packets.duplicate()
	for packet in packets:
		expect(reader.receive_packet(packet))
	packets.clear()
	source.paint_circle(Vector2i.ZERO)
	sender.flush()
	for packet in packets:
		expect(reader.receive_packet(packet))
	root.remove_child(reader)
	expect_not(reader.data_format.changed.has_connections())
	packets.clear()
	source.paint_circle(Vector2i(3, 1))
	sender.flush()
	for packet in packets:
		expect_not(reader.receive_packet(packet))
	expect_empty(repair)
	root.add_child(reader)
	for packet in old:
		expect_not(reader.receive_packet(packet))
	for packet in packets:
		expect_not(reader.receive_packet(packet))
	expect_equal(repair, [2])
	expect_equal(reader.revision, 2)
	expect_not(_same(copy, source))
	for packet in sender.snapshot_packets():
		expect(reader.receive_packet(packet))
	expect_equal(reader.revision, sender.revision)
	expect(_same(copy, source))
	sender.free()
	reader.free()
