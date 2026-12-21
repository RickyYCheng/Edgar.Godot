# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends VestTest

const State := EdgarFogGrid.State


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


func test_non_aligned_partial_rows_preserve_neighbors() -> void:
	var field := _sample()
	for x in 8:
		for width in [1, 7, 8, 11, 19, 28]:
			var area := Rect2i(x, 3, width, 17)
			var explored := field.read_region(area)
			var visible := field.read_region(area, true)
			var copy := EdgarFogGrid.new(field.size)
			copy.reset(true)
			expect(copy.restore_region(area, explored, visible))
			for y in field.size.y:
				for col in field.size.x:
					var p := Vector2i(col, y)
					var expected := field.state_at(p) if area.has_point(p) else State.VISIBLE
					if copy.state_at(p) != expected:
						fail("Bit mismatch in %s at %s" % [area, p])
						return
			copy.begin_visibility_pass()
			expect_equal(copy.state_at(Vector2i(40, 1)), State.EXPLORED)
	expect_empty(field.read_region(Rect2i(-1, 1, 10, 4)))
	expect_empty(field.read_region(Rect2i(2147483647, 0, 2, 1)))
	expect_not(field.valid_region(Rect2i(2, 0, 2147483647, 1), PackedByteArray()))
	expect_not(field.restore_region(Rect2i(2, 1, 2, 2), PackedByteArray([1, 0, 0, 0]), PackedByteArray([3, 0, 0, 0])))


func test_codec_save_choices_and_current_visibility_lifetime() -> void:
	var codec := EdgarFogCodec.new()
	for dense in [false, true]:
		var source := _sample()
		if dense:
			source.reset(true)
			source.paint_circle(Vector2i(8, 3), 3, false)
			source.begin_visibility_pass()
			source.paint_circle(Vector2i(20, 19), 2)
		for visible in [true, false]:
			codec.include_visibility = visible
			for compressed in [true, false]:
				codec.compress = compressed
				var data := codec.encode(source)
				var raw := 24 + source.snapshot().size() * (2 if visible else 1)
				expect(data.size() < raw if compressed else data.size() == raw)
				var copy := EdgarFogGrid.new(source.size)
				expect(codec.apply(copy, data))
				expect_equal(copy.snapshot(), source.snapshot())
				if visible:
					expect(_same(source, copy))
				else:
					expect_equal(copy.state_at(Vector2i(21, 15)), State.EXPLORED)
				copy.begin_visibility_pass()
				var mask := copy.read_region(Rect2i(Vector2i.ZERO, copy.size), true)
				expect_equal(mask.count(0), mask.size())


func test_wrong_shape_and_truncated_or_corrupt_batch_cannot_partially_apply() -> void:
	var source := _sample()
	var copy := EdgarFogGrid.new(source.size)
	var codec := EdgarFogCodec.new()
	codec.compress = false
	var data := codec.encode(source, [Rect2i(3, 3, 8, 8), Rect2i(20, 9, 11, 8)])
	expect_not(codec.apply(EdgarFogGrid.new(Vector2i(29, 43)), data))
	for length in data.size():
		expect_not(codec.apply(copy, data.slice(0, length)))
	var invalid := data.duplicate()
	invalid.encode_u16(40, 500)
	expect_not(codec.apply(copy, invalid))
	invalid = data.duplicate()
	invalid[-1] = 255
	expect_not(codec.apply(copy, invalid))
	expect_equal(copy.uniform_state, State.HIDDEN)
	expect(codec.apply(copy, data))
	expect_equal(copy.state_at(Vector2i(6, 8)), State.EXPLORED)
	expect_equal(copy.state_at(Vector2i(21, 12)), State.VISIBLE)
	expect_equal(copy.state_at(Vector2i(35, 20)), State.HIDDEN)


func test_fragment_cap_atomic_delivery_gaps_and_stale_map_id() -> void:
	var source := _sample()
	var sender := EdgarFogSync.new()
	var receiver := EdgarFogSync.new()
	sender.codec.compress = false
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
	var clock := EdgarFogSync.new()
	clock.timing = EdgarFogSync.Timing.MANUAL
	var field := _sample()
	clock.bind_field(field, 1)
	Vest.get_tree().root.add_child(clock)
	await Vest.get_tree().process_frame
	expect_equal(clock.revision, 0)
	expect_not(clock.is_processing())
	expect(clock.flush() > 0)
	expect_equal(clock.flush(), 0)
	clock.timing = EdgarFogSync.Timing.INTERVAL
	clock.interval = 1.0
	field.begin_visibility_pass()
	field.paint_circle(Vector2i(24, 10), 1)
	clock._process(0.8)
	expect_equal(clock.revision, 1)
	clock._process(0.3)
	expect_equal(clock.revision, 2)
	expect_not(clock.is_processing())
	clock.timing = EdgarFogSync.Timing.ON_CHANGE
	field.paint_circle(Vector2i(2, 11), 2)
	field.paint_circle(Vector2i(35, 26), 2)
	expect(clock.pending)
	await Vest.get_tree().process_frame
	await Vest.get_tree().process_frame
	expect_equal(clock.revision, 3)
	expect_not(clock.pending)
	clock.codec.include_visibility = false
	expect(clock.pending)
	clock.bind_field(null)
	expect_not(clock.pending)
	field.reset()
	expect_not(clock.pending)
	clock.free()


func test_one_snapshot_request_per_broken_frame_and_recovery_after_gap() -> void:
	var source := _sample()
	var sender := EdgarFogSync.new()
	var reader := EdgarFogSync.new()
	sender.max_packet_bytes = 64
	sender.codec.compress = false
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
	var sender := EdgarFogSync.new()
	var reader := EdgarFogSync.new()
	var source := _sample()
	sender.max_packet_bytes = 64
	sender.codec.compress = false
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
	var sender := EdgarFogSync.new()
	var a := EdgarFogSync.new()
	var b := EdgarFogSync.new()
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
