extends "../../kernel_contract/game.gd"
## Reuse the public contract fixture and check counter, not the standard-edition suite.

const LayoutCheck := preload("layout_check.gd")
const EDGES := [{"from_node": "A", "to_node": "H"}, {"from_node": "H", "to_node": "B"}]
const KERNEL := "res://addons/edgar.godot/kernel/"
const SCRIPTS := {"managed": "EdgarManagedGenerator.cs", "gdscript": "edgar_gdscript_generator.gd"}
var bindings := {}
var layouts := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["gdscript", "managed", "native"]:
		printerr("Expected installed kernel ID after --")
		quit(2)
		return
	var id := args[0]
	_check(EdgarGodot.Binding.ID == StringName(id), "active binding")
	_check_registration()
	_check(EdgarGodot.Binding.factory().is_valid(), "registered generator factory")
	var nodes := NODES.duplicate(true)
	nodes.H = {"edgar_layer": 1, "is_corridor_room": 1}
	nodes = JSON.parse_string(JSON.stringify(nodes))
	_check(nodes.H.is_corridor_room is float, "JSON numeric flag")
	var room := _link(4)
	var layers := [{"amber": room, "blue": room}, {"passage": _link(2)}]
	var primary := EdgarGodotGenerator.cons(nodes, EDGES, layers)
	# Replay the explicit graph with the editor defaults omitted on one room.
	var implicit := nodes.duplicate(true)
	implicit.A = {}
	var peer := EdgarGodotGenerator.cons(implicit, EDGES, layers, 0, 2, -1, id)
	var relaxed := EdgarGodotGenerator.cons(nodes, EDGES, layers, 0, 2, 0)
	_register([primary, peer, relaxed], id)
	if failures == 0:
		var first := _draw(primary, 0xffffffff)
		print("Expected errors: requests for the two inactive backends")
		for other in ["gdscript", "managed", "native"]:
			if other != id:
				_check(EdgarGodotGenerator.cons(nodes, EDGES, layers, 0, -1, -1, other) == null,
						"must reject " + other)
		var another := _draw(peer, 17)
		var baseline := _draw(primary, 0)
		_replay(peer, first, baseline)
		_check(_draw(primary, 17) == another, "peer replay")
		_policy(primary, relaxed)
		_negative_controls(first)
		await _reject_null_seed(primary)
		_steps(primary, first, baseline)
		await _async_checks(primary, first, baseline)
		await _frame_ownership(primary, first)
		await _finished_signal(primary, first)
		await _signal_only(nodes, layers, first)
	_check(layouts == 22, "all expected layouts validated")
	print("Kernel: %s layouts=%d checks=%d failures=%d" % [id, layouts, checks, failures])
	quit(0 if failures == 0 else 1)


func _check_registration() -> void:
	var public := {&"EdgarGodot": "edgar_godot.gd", &"EdgarGodotGenerator": "edgar_godot_generator.gd"}
	for entry in ProjectSettings.get_global_class_list():
		if String(entry.path).begins_with(KERNEL):
			_check(entry.path == KERNEL + public.get(entry["class"], ""), "kernel registration: " + entry.path)
			public.erase(entry["class"])
	_check(public.is_empty(), "all public kernel scripts registered")


func _link(width: int) -> Dictionary:
	return {"boundary": [Vector2i.ZERO, Vector2i(width, 0), Vector2i(width, 3), Vector2i(0, 3)],
			"doors": [[Vector2(0, 1), Vector2(0, 2)], [Vector2(width, 1), Vector2(width, 2)]]}


func _matches(impl: RefCounted, id: String) -> bool:
	if id == "native":
		return impl.get_class() == &"EdgarNativeGenerator"
	return impl.get_script() != null and impl.get_script().resource_path == KERNEL + "internal/" + SCRIPTS[id]


func _register(group: Array, backend: String) -> void:
	for gen: EdgarGodotGenerator in group:
		_check(gen != null and gen.get_backend() == backend, backend + " selection")
		if not gen:
			continue
		# Read-only evidence of the actual adapter, independent of the reported name.
		var impl: RefCounted = gen._generator
		_check(_matches(impl, backend), backend + " implementation")
		_check(not bindings.values().has(impl), backend + " separate instance")
		bindings[gen] = impl


func _draw(gen: EdgarGodotGenerator, value: int) -> Dictionary:
	var result := gen.generate_layout(value)
	for live: EdgarGodotGenerator in bindings:
		_check(live._generator == bindings[live] and _matches(live._generator, live.get_backend()), "stable adapter")
	var problem := LayoutCheck.problem(result)
	_check(problem.is_empty(), "%s seed=%s: %s" % [gen.get_backend(), value, problem])
	if problem.is_empty():
		layouts += 1
	return result.duplicate(true)


func _replay(peer: EdgarGodotGenerator, first: Dictionary, baseline: Dictionary) -> void:
	_check(_draw(peer, -1) == first, "signed replay after interleaving")
	_check(_draw(peer, 0) == baseline, "zero is an ordinary seed")
	_check(peer.generate_layout(-1) == first and peer.generate_layout(0) == baseline, "no implicit stream")


func _policy(strict: EdgarGodotGenerator, relaxed: EdgarGodotGenerator) -> void:
	var repeated := false
	var choices := {}
	for value in range(1, 9):
		for gen: EdgarGodotGenerator in [strict, relaxed]:
			var pair := {}
			for room in _draw(gen, value).get("rooms", []):
				pair[room.room] = room.template
			if pair.size() != 3:
				continue
			if gen == strict:
				_check(pair.A != pair.B, "inherited and explicit NoRepeat")
			else:
				repeated = repeated or pair.A == pair.B
				choices[pair.A + ":" + pair.B] = true
	_check(repeated and choices.size() > 1, "AllowRepeat and seed variation")


func _negative_controls(result: Dictionary) -> void:
	if not LayoutCheck.problem(result).is_empty():
		return
	for reason in ["room count", "missing door", "local door", "world door"]:
		var bad := result.duplicate(true)
		var a: Dictionary = bad.rooms.filter(func(r): return r.room == "A")[0]
		match reason:
			"room count": bad.rooms.pop_back()
			"missing door": a.doors.clear()
			"local door": a.doors[0].door_line.from.x = 99
			"world door": a.position.y += 1
		_check(LayoutCheck.problem(bad) == reason, "negative control: " + reason)


func _reject_null_seed(gen: EdgarGodotGenerator) -> void:
	print("Expected errors: null is not a seed in any generation mode")
	var reports := []
	var record := func(report): reports.append(report.status)
	gen.generation_finished.connect(record)
	_check(gen.generate_layout(null).is_empty(), "reject null seed")
	_check(not gen.begin_generation(null), "reject null manual seed")
	_check((await gen.generate_layout_async(null)).is_empty(), "reject null async seed")
	gen.generation_finished.disconnect(record)
	_check(reports.is_empty() and not gen.is_generating(), "rejected seeds never start a run")


func _steps(gen: EdgarGodotGenerator, replay: Dictionary, baseline: Dictionary) -> void:
	_check(gen.supports_stepping() and gen.step_generation().status == "idle", "incremental adapter")
	_check(gen.begin_generation(0xffffffff) and not gen.begin_generation(7), "one active run")
	_check(gen.is_generating() and gen.generate_layout(21).is_empty() and gen.generate_layout(0).is_empty(), "reject overlapping sync generation")
	for args in [[0,1],[-1,0],[2147483648,0],[1,-1],[1,2147483648]]:
		var invalid := gen.step_generation(args[0],args[1])
		_check(not invalid.done and invalid.status == "invalid_budget" and invalid.iterations == 0, "reject budget without consuming work")
	var last := 0
	var elapsed := 0
	for i in 100:
		var step := gen.step_generation(1, 0)
		_check(step.iterations >= last and step.iterations <= last + 1 and step.elapsed_ms >= elapsed, "cumulative progress")
		last = step.iterations
		elapsed = step.elapsed_ms
		if step.done:
			_check(i > 0 and step.status == "success" and step.layout == replay, "same seeded output")
			break
		_check(step.status == "running" and step.layout.is_empty(), "no partial layouts")
	_check(not gen.is_generating() and gen.step_generation().status == "idle", "terminal report is consumed")
	_check(gen.begin_generation(0) and gen.step_generation(10000, 0).layout == baseline, "stepped zero seed")
	gen.begin_generation(-2147483648)
	var first := gen.step_generation(1, 0)
	gen.cancel_generation()
	gen.cancel_generation()
	var cancelled := gen.step_generation()
	_check(cancelled.status == "cancelled" and cancelled.done and cancelled.iterations == first.iterations, "cancel preserves counters")
	_check(not gen.is_generating() and gen.step_generation().status == "idle", "idempotent cancel")
	gen.begin_generation(0)
	gen.cancel_generation()
	_check(gen.generate_layout(0) == baseline and gen.generate_layout(-1) == replay, "restart after cancel")
	_check(gen.step_generation().status == "idle", "no stale cancellation")
	for bad in ["x", true, 1.5, INF, NAN, -2147483649, 4294967296]:
		_check(not gen._generator.call("begin_generation", bad) and not gen.is_generating(), "raw seed validation")


func _async_checks(gen: EdgarGodotGenerator, replay: Dictionary, baseline: Dictionary) -> void:
	var invalid := await gen.generate_layout_async(1, 0, 1)
	_check(invalid.is_empty() and not gen.is_generating(), "invalid asynchronous budget")
	var start := Engine.get_process_frames()
	var result := await gen.generate_layout_async(-1, 1, 0)
	_check(result == replay and Engine.get_process_frames() > start, "await uses process frames")
	_check(await gen.generate_layout_async(0, 1, 1) == baseline, "asynchronous zero seed")
	var responses := []
	_collect(gen, responses)
	_check(gen.is_generating() and responses.is_empty(), "immediately reserved")
	_check((await gen.generate_layout_async(500)).is_empty() and gen.is_generating(), "refuse second await")
	gen.cancel_generation()
	_check(responses == [{}] and not gen.is_generating(), "cancellation resolves the pending await")
	_check(gen.begin_generation(-1), "immediately start next search")
	await process_frame
	var first := gen.step_generation(1, 0)
	_check(not first.done and first.iterations <= 1, "old callback did not advance replacement")
	gen.cancel_generation()
	_check(await gen.generate_layout_async(-1, 1, 0) == replay and responses == [{}], "replay after cancellation")


func _frame_ownership(gen: EdgarGodotGenerator, replay: Dictionary) -> void:
	var owner := RefCounted.new()
	var other := RefCounted.new()
	gen.generate_layout_async(10, 1, 0, owner)
	gen.cancel_generation(other)
	_check(gen.is_generating(), "a different caller cannot cancel this frame run")
	gen.cancel_generation(owner)
	_check(not gen.is_generating(), "the requester can cancel its own frame run")
	var previous := _temporary_requester(gen)
	_check(previous.get_ref() == null and gen.is_generating(), "the frame run does not own its requester")
	gen.cancel_generation()
	process_frame.connect(func():
		gen.cancel_generation()
		_check(gen.begin_generation(-1), "replace a search during frame delivery")
	, CONNECT_ONE_SHOT)
	gen.generate_layout_async(42, 2147483647, 0)
	await process_frame
	_check(gen.is_generating(), "a stale frame cannot finish the next manual search")
	var report := gen.step_generation(2147483647, 0)
	_check(report.layout == replay, "manual replay after an interrupted frame")


func _temporary_requester(gen: EdgarGodotGenerator) -> WeakRef:
	var requester := RefCounted.new()
	gen.generate_layout_async(10, 1, 0, requester)
	return weakref(requester)


func _collect(gen: EdgarGodotGenerator, responses: Array) -> void:
	responses.append(await gen.generate_layout_async(10, 1, 0))


func _finished_signal(gen: EdgarGodotGenerator, expected: Dictionary) -> void:
	var reports := []
	var listen := func(report: Dictionary) -> void:
		reports.append(report.status)
		report.layout.clear()
	gen.generation_finished.connect(listen)
	_check(gen.generate_layout(-1) == expected and reports == ["success"], "synchronous observer cannot change the layout")
	gen.begin_generation(1)
	gen.step_generation(0, 1)
	gen.step_generation(1, 0)
	_check(reports.size() == 1, "only terminal reports are signalled")
	gen.cancel_generation()
	gen.cancel_generation()
	_check(reports == ["success","cancelled"], "signal cancellation immediately")
	_check(gen.step_generation().status == "cancelled" and gen.step_generation().status == "idle" and reports.size() == 2, "no duplicate when polled")
	gen.begin_generation(-1)
	_check(gen.step_generation(10000,0).layout == expected and reports.size() == 3, "manual completion is observable")
	_check(await gen.generate_layout_async(-1, 1, 0) == expected and reports.size() == 4, "await and observer can coexist")
	gen.generation_finished.disconnect(listen)
	gen.generate_layout_async(-1, 1, 0)
	var report: Dictionary = await gen.generation_finished
	_check(report.done and report.status == "success" and report.layout == expected and not gen.is_generating(),
			"await the public signal for the complete terminal report")
	var next := []
	var weak: WeakRef = weakref(gen)
	gen.generation_finished.connect(func(_report):
		next.append(weak.get_ref().generate_layout(17)), CONNECT_ONE_SHOT)
	_check(await gen.generate_layout_async(-1, 1, 0) == expected and next.size() == 1 and not next[0].is_empty(), "reentrant listener cannot satisfy another await")
	var east := _link(5)
	east.doors.remove_at(0)
	var impossible := EdgarGodotGenerator.cons(NODES, [EDGE], [{"east":east}])
	if impossible:
		impossible.generation_finished.connect(listen)
		var result := await impossible.generate_layout_async(-1)
		_check(result.is_empty() and reports.size() == 5 and reports.back() == "no_solution", "no solution notification")
	else:
		_check(false, "geometrically impossible search is still valid input")


func _signal_only(nodes: Dictionary, layers: Array, expected: Dictionary) -> void:
	var gen := EdgarGodotGenerator.cons(nodes, EDGES, layers)
	var handle: WeakRef = weakref(gen)
	var reports := []
	gen.generation_finished.connect(func(report: Dictionary): reports.append(report))
	# No renderer, external owner or coroutine waiting for the return value.
	gen.generate_layout_async(-1, 1, 0)
	gen = null
	for frame in 100:
		if not reports.is_empty():
			break
		await process_frame
	await process_frame
	_check(reports.size() == 1 and reports[0].status == "success" and reports[0].layout == expected,
			"signal-only generation returns the complete layout")
	_check(handle.get_ref() == null, "frame subscription releases the standalone generator")
