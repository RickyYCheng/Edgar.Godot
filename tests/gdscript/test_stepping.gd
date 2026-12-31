extends RefCounted

const GraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/graph_based_generator_grid_2d.gd")
const LayoutGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/layout_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")
const ManualDoorModeGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/doors/manual_door_mode_grid_2d.gd")
const PolygonGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/geometry/polygon_grid_2d.gd")
const RecursiveGraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/recursive_graph_based_generator_grid_2d.gd")
const RoomDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_description_grid_2d.gd")
const RoomTemplateGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/room_template_grid_2d.gd")
const SimulatedAnnealingEventArgs := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/solver/simulated_annealing_event_args.gd")

const F := preload("fixtures.gd")
const Oracle := preload("layout_oracle.gd")


func _trace(generator: GraphBasedGeneratorGrid2D) -> Array:
	var events := []
	generator.on_perturbed.connect(func(layout: LayoutGrid2D) -> void: events.append(["try", layout.rooms.size()]))
	generator.on_partial_valid.connect(func(layout: LayoutGrid2D) -> void: events.append(["part", Oracle.signature(layout)]))
	generator.on_simulated_annealing_event.connect(func(event: SimulatedAnnealingEventArgs) -> void: events.append(event.description))
	generator.on_valid.connect(func(layout: LayoutGrid2D) -> void: events.append(["final", Oracle.signature(layout)]))
	return events


func _drain(generator: GraphBasedGeneratorGrid2D, budgets: Array) -> Dictionary:
	var previous := generator.iterations_count
	for i in 20000:
		var count: int = budgets[i % budgets.size()]
		var result := generator.step(count, 0)
		if result.iterations < previous or result.iterations > previous + count:
			return {"status":"invalid_step"}
		if result.done:
			result.slices = i + 1
			return result
		if not generator.is_generating() or result.status != "running" or result.layout != null:
			return {"status":"invalid_state"}
		previous = result.iterations
	return {"status":"timeout"}


func test_slice_independence(check: Callable) -> void:
	for level in [F.simple(), F.basics(), F.corridors()]:
		var sync := F.generator(level)
		var events := _trace(sync)
		var signature := Oracle.signature(sync.generate_layout())
		check.call(not signature.is_empty(), "synchronous baseline")
		for budgets: Array in [[1], [3, 1, 7, 2], [2147483647]]:
			var sliced := F.generator(level)
			var trace := _trace(sliced)
			check.call(sliced.begin_generation() and sliced.is_generating(), "start")
			var final := _drain(sliced, budgets)
			check.call(final.status == "success" and not sliced.is_generating(), "complete")
			check.call(final.get("iterations") == sync.iterations_count and events == trace, "events and iterations")
			check.call(Oracle.signature(final.get("layout")) == signature, "same doors, shapes, and transforms")
			check.call(sliced.step().status == "idle", "terminal report delivered once")
		var unobserved := F.generator(level)
		check.call(Oracle.signature(unobserved.generate_layout()) == signature, "observers are RNG neutral")


func test_budget_validation_and_cancel(check: Callable) -> void:
	var gen := F.generator(F.simple())
	check.call(gen.step().status == "idle" and not gen.is_generating(), "idle")
	check.call(gen.begin_generation() and not gen.begin_generation() and not gen.generate_layout(), "reject reentry")
	for args: Array in [[0,0],[-1,1],[1,-1],[1,2147483648],[2147483648,0]]:
		var invalid := gen.step(args[0], args[1])
		check.call(invalid.status == "invalid_budget" and not invalid.done and invalid.iterations == 0, "invalid budget")
	var first := gen.step(1, 0)
	check.call(first.status == "running" and first.iterations == 1, "one observable perturbation")
	gen.cancel_generation()
	gen.cancel_generation()
	var cancelled := gen.step()
	check.call(cancelled.done and cancelled.status == "cancelled" and cancelled.iterations == 1 and not cancelled.layout, "cancelled")
	check.call(gen.step().status == "idle" and not gen.is_generating(), "cleared")
	gen.begin_generation()
	gen.cancel_generation()
	check.call(gen.begin_generation() and gen.step(1,0).status == "running", "replace unconsumed cancellation")
	gen.cancel_generation()
	check.call(gen.generate_layout() != null, "reuse synchronously")


func test_cancel_in_callback(check: Callable) -> void:
	var gen := F.generator(F.simple())
	var called := []
	var weak: WeakRef = weakref(gen)
	gen.on_perturbed.connect(func(_layout: LayoutGrid2D) -> void:
		var current: GraphBasedGeneratorGrid2D = weak.get_ref()
		called.append(current.step().has("error") and not current.begin_generation())
		current.cancel_generation(), CONNECT_ONE_SHOT)
	gen.begin_generation()
	var stopped := gen.step(1, 0)
	check.call(stopped.status == "cancelled" and stopped.iterations == 1 and not gen.is_generating(), "immediate cancellation")
	check.call(called == [true] and gen.step().status == "idle", "callback cannot enter or consume another slice")
	check.call(gen.generate_layout() != null, "reuse after cancellation in callback")


func test_cooperative_deadline(check: Callable) -> void:
	var gen := F.generator(F.simple())
	# Cross the time budget deliberately. Setup may take multiple slices on a busy machine.
	gen.on_perturbed.connect(func(_layout: LayoutGrid2D) -> void: OS.delay_msec(4), CONNECT_ONE_SHOT)
	gen.begin_generation()
	var report: Dictionary
	for i in 1000:
		report = gen.step(10000, 1)
		if report.done or report.iterations > 0:
			break
	check.call(report.status == "running" and report.iterations == 1, "pause after a slow callback")
	check.call(report.elapsed_ms >= 1 and gen.is_generating(), "callback counts as active time")
	var final := _drain(gen, [16])
	check.call(final.status == "success" and final.elapsed_ms >= report.elapsed_ms, "resume after slice deadline")


func test_limits_and_tokens(check: Callable) -> void:
	var level := F.simple()
	var gen := F.generator(level)
	gen.configuration.early_stop_if_iterations_exceeded = 0
	gen.begin_generation()
	check.call(gen.step(1, 0).status == "iteration_limit" and gen.iterations_count == 1, "strict iteration cap")
	gen.configuration.early_stop_if_iterations_exceeded = -1
	gen.configuration.early_stop_if_time_exceeded = 0
	gen.begin_generation()
	check.call(gen.step().status == "time_limit" and gen.iterations_count == 0, "time limit")
	gen.configuration.early_stop_if_time_exceeded = -1
	var stop := [false]
	gen.set_cancellation_token(func() -> bool: return stop[0])
	gen.begin_generation()
	gen.step(1, 0)
	stop[0] = true
	check.call(gen.step().status == "cancelled" and gen.iterations_count == 1, "token between steps")
	gen.begin_generation()
	check.call(gen.step(1,0).status == "running", "token consumed")
	var elapsed := gen.time_total
	OS.delay_msec(40)
	check.call(gen.time_total == elapsed, "idle time does not advance the clock")
	gen.configuration.early_stop_if_time_exceeded = elapsed + 30
	check.call(gen.step(1, 0).status != "time_limit", "exclude time between calls")
	gen.cancel_generation()


func test_terminal_errors(check: Callable) -> void:
	var broken := GraphBasedGeneratorGrid2D.new(null)
	broken.begin_generation()
	var result := broken.step(1, 0)
	check.call(result.done and result.status == "error" and not result.error.is_empty(), "bad input")
	var level := LevelDescriptionGrid2D.new()
	var east := RoomTemplateGrid2D.new(PolygonGrid2D.get_square(4), ManualDoorModeGrid2D.new([F.door(4, 1, 4, 2)]))
	for id in 2:
		level.add_room(id, RoomDescriptionGrid2D.new(false, [east]))
	level.add_connection(0,1)
	var impossible := F.generator(level)
	impossible.begin_generation()
	var report := impossible.step(1, 0)
	check.call(report.status == "no_solution" and report.done and not report.layout and report.iterations == 0, "incompatible doors")


func test_recursive_and_interleaved(check: Callable) -> void:
	var level := F.simple()
	level.clusters = [[0,1,2,3]]
	var nested := RecursiveGraphBasedGeneratorGrid2D.new(level)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	nested.inject_random_generator(rng)
	var expected := Oracle.signature(nested.generate_layout())
	rng.seed = 12
	var other := F.generator(level)
	var other_expected := Oracle.signature(F.generator(level).generate_layout())
	nested.begin_generation()
	other.begin_generation()
	check.call(nested.step(1, 0).status == "running" and nested.iterations_count == 1, "outer iteration")
	check.call(other.step(1, 0).status == "running" and nested.step(1,0).status == "running", "inner work is sliced")
	var done := _drain(nested,[1])
	check.call(done.status == "success" and done.iterations == 1 and Oracle.signature(done.layout) == expected, "recursive output")
	check.call(Oracle.signature(_drain(other,[2]).layout) == other_expected, "independent RNGs")
	nested.begin_generation()
	nested.step(1,0)
	nested.step(1,0)
	nested.cancel_generation()
	check.call(nested.step().status == "cancelled" and nested.generate_layout() != null, "discard a suspended inner generator")


func test_repeated_corridor_chain(check: Callable) -> void:
	var level := LevelDescriptionGrid2D.new()
	var room := RoomDescriptionGrid2D.new(false, [F.template(7,7)])
	var corridor := RoomDescriptionGrid2D.new(true, [F.hallway(3)])
	for i in 10:
		level.add_room("Room %d" % i, room)
		if i:
			var hall := "Hall %d" % i
			level.add_room(hall, corridor)
			level.add_connection("Room %d" % (i - 1), hall)
			level.add_connection(hall, "Room %d" % i)
	var gen := F.generator(level)
	var good := 0
	for i in 100:
		gen.begin_generation()
		var final := _drain(gen, [1, 2, 16])
		if final.status == "success" and Oracle.valid(level, final.layout):
			good += 1
	check.call(good == 100, "100 valid string-ID corridor layouts, got %d" % good)


func test_cancel_during_final_validation_and_assembly(check: Callable) -> void:
	var level := F.simple()
	var expected := Oracle.signature(F.generator(level).generate_layout())
	for stage in ["validation", "room", "door", "observer"]:
		var gen := F.generator(level)
		gen.configuration.early_stop_if_iterations_exceeded = -1
		var owner: WeakRef = weakref(gen)
		var events := []
		gen.on_valid.connect(func(layout: LayoutGrid2D): events.append(Oracle.signature(layout)))
		var stop := func() -> bool:
			var active: GraphBasedGeneratorGrid2D = owner.get_ref()
			if stage == "validation":
				return active._validation != null and active._validation.cursor == 2
			if not active._build:
				return false
			if stage == "room":
				return active._build.vertex == 1
			if stage == "door":
				return active._build.edge == 1
			return active._valid_snapshot != null and active._build.edge == 1
		check.call(gen.set_cancellation_token(stop) and gen.begin_generation(), "schedule stop during " + stage)
		var report := gen.step(10000, 0)
		check.call(report.status == "cancelled" and report.done and report.layout == null and events.is_empty(),
				"cancel during " + stage + " before publishing a valid layout")
		var rng := RandomNumberGenerator.new()
		rng.seed = 12
		gen.inject_random_generator(rng)
		check.call(Oracle.signature(gen.generate_layout()) == expected and events == [expected],
				"clean restart after interrupting " + stage)
