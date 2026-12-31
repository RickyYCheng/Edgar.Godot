extends SceneTree
## Run with the GDScript source present alongside the installed binding.
## --script res://tests/integration/kernel_backends/parity.gd -- 8 [graph ...]

const Reference := preload("res://addons/edgar.godot/kernel/internal/edgar_gdscript_generator.gd")
const GRAPHS := {
	"tree": [[0, 1], [1, 2], [2, 3], [1, 4], [4, 5], [4, 6], [3, 7], [2, 8], [7, 9], [5, 10], [9, 11]],
	"star": [[0, 1], [0, 2], [0, 3], [0, 4]],
	"ring": [[0, 1], [1, 2], [2, 3], [3, 0]],
	"joint": [[0, 1], [1, 2], [2, 3], [3, 0], [2, 4], [4, 5], [5, 6], [6, 2]],
	"bridge": [[0, 1], [1, 2], [2, 3], [3, 0], [2, 4], [4, 5], [5, 6], [6, 7], [7, 8], [8, 5]],
	"tail": [[3, 0], [0, 1], [1, 2], [2, 3], [1, 4], [2, 5], [3, 6], [0, 7], [7, 8], [6, 9], [4, 10]],
	"ladder": [[0, 1], [1, 2], [0, 3], [1, 4], [2, 5], [3, 4], [4, 5]],
	"triple": [[0, 1], [1, 2], [2, 3], [0, 4], [1, 5], [2, 6], [3, 7], [4, 5], [5, 6], [6, 7]],
	"grid": [[0, 1], [1, 2], [0, 3], [1, 4], [2, 5], [3, 4], [4, 5], [3, 6], [4, 7], [5, 8], [6, 7], [7, 8]],
	"grid_r": [[8, 7], [7, 6], [8, 5], [7, 4], [6, 3], [4, 5], [3, 4], [2, 5], [1, 4], [0, 3], [1, 2], [0, 1]],
	"triangle": [[0, 1], [1, 2], [0, 2]],
	"twin_triangle": [[0, 1], [1, 2], [0, 2], [1, 3], [2, 3]],
	"pinwheel": [[0, 1], [1, 2], [2, 3], [3, 0], [0, 4], [1, 4], [2, 4], [3, 4]],
}
enum Halls { NONE, ALL, MIXED }

var checked := 0
var solved := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var count := int(args[0]) if args else 2
	var factory := EdgarGodot.Binding.factory()
	if count <= 0 or not factory.is_valid() or not Reference.is_available():
		printerr("Expected a positive sample count, a working binding and the GDScript source.")
		quit(2)
		return
	var graphs := Array(args.slice(1)) if args.size() > 1 else GRAPHS.keys()
	for graph: String in graphs:
		if not GRAPHS.has(graph):
			printerr("Unknown graph ", graph)
			quit(2)
			return
		for mode in Halls.values():
			_compare(factory, graph, mode, count)
	print("Parity: %s checked=%d solved=%d failures=%d" % [EdgarGodot.Binding.ID, checked, solved, failures])
	quit(0 if checked > 0 and failures == 0 else 1)


func _compare(factory: Callable, graph: String, mode: int, count: int) -> void:
	var pairs: Array = GRAPHS[graph]
	var nodes := {}
	var edges := []
	var size := 0
	for pair in pairs:
		size = maxi(size, maxi(pair[0], pair[1]) + 1)
	for i in size:
		nodes[str(i)] = {"edgar_layer": 0, "is_corridor_room": false, "repeat_mode": 0}
	for i in pairs.size():
		var a := str(pairs[i][0])
		var b := str(pairs[i][1])
		if mode == Halls.ALL or (mode == Halls.MIXED and i % 3 == 0):
			var hall := "h" + str(i)
			nodes[hall] = {"edgar_layer": 1, "is_corridor_room": true, "repeat_mode": 0}
			edges.append({"from_node": a, "to_node": hall})
			a = hall
		edges.append({"from_node": a, "to_node": b})
	var layers := [{"A": _room(5, 5), "B": _room(4, 6)}, {"H": _room(2, 2)}]
	var reference := Reference.cons(nodes, edges, layers, 0, -1, -1)
	var target: RefCounted = factory.call(nodes, edges, layers, 0, -1, -1)
	var label := "%s halls=%s" % [graph, Halls.find_key(mode)]
	if not reference or not target:
		printerr("Cannot construct ", label)
		failures += 1
		return
	for i in count:
		# Each explicit seed is followed by a continuation of its random stream.
		var value: Variant = i * 187713 - 17 if i % 2 == 0 else null
		var expected := _finish(reference, value, 13)
		var actual := _finish(target, value, 5 if i % 2 == 0 else 41)
		checked += 1
		# Dictionary equality ignores insertion order and container typing.
		if expected.is_empty() or expected != actual or var_to_bytes(expected.layout) != var_to_bytes(actual.layout):
			printerr("Mismatch ", label, " sample=", i, " seed=", value,
					" expected=", expected.get("status"), "/", expected.get("iterations"),
					" actual=", actual.get("status"), "/", actual.get("iterations"))
			failures += 1
			return
		solved += int(expected.status == "success")


func _finish(generator: RefCounted, value: Variant, budget: int) -> Dictionary:
	if not generator.begin_generation(value):
		return {}
	# The adapter's iteration limit also bounds this test in case a run stalls.
	for i in 12002:
		var step: Dictionary = generator.step_generation(budget, 0)
		if not step.done:
			continue
		if step.status not in ["success", "iteration_limit"]:
			return {}
		if step.status == "success" and step.layout.get("rooms", []).is_empty():
			return {}
		if step.status == "iteration_limit" and not step.layout.is_empty():
			return {}
		for room in step.layout.get("rooms", []):
			room.outline = PackedVector2Array(room.outline)
		return {"status": step.status, "iterations": step.iterations, "layout": step.layout}
	generator.cancel_generation()
	return {}


func _room(width: int, height: int) -> Dictionary:
	var doors: Array[PackedVector2Array] = []
	for y in height:
		for x in [0, width]:
			doors.append(PackedVector2Array([Vector2(x, y), Vector2(x, y + 1)]))
	for x in width:
		for y in [0, height]:
			doors.append(PackedVector2Array([Vector2(x, y), Vector2(x + 1, y)]))
	return {
		"boundary": PackedVector2Array([Vector2.ZERO, Vector2(width, 0), Vector2(width, height), Vector2(0, height)]),
		"doors": doors, "transformations": [0, 1, 2, 3],
	}
