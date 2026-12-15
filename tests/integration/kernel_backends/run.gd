extends "res://game.gd"
## Reuse the public contract fixture and check counter, not the standard-edition suite.

const LayoutCheck := preload("res://layout_check.gd")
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
	_check(DirAccess.dir_exists_absolute(KERNEL + "edgar.aot") == (id == "managed"), "C# source isolation")
	_check(DirAccess.dir_exists_absolute(KERNEL + "edgar.gdscript") == (id == "gdscript"), "GD source isolation")
	var nodes := NODES.duplicate(true)
	nodes.H = {"edgar_layer": 1, "is_corridor_room": 1}
	nodes = JSON.parse_string(JSON.stringify(nodes))
	_check(nodes.H.is_corridor_room is float, "JSON numeric flag")
	var room := _link(4)
	var layers := [{"amber": room, "blue": room}, {"passage": _link(2)}]
	var primary := EdgarGodotGenerator.cons(nodes, EDGES, layers)
	var peer := EdgarGodotGenerator.cons(nodes, EDGES, layers, 0, 2, -1, id)
	var relaxed := EdgarGodotGenerator.cons(nodes, EDGES, layers, 0, 2, 0)
	_register([primary, peer, relaxed], id)
	if failures == 0:
		primary.inject_seed(0xffffffff)
		var first := _draw(primary)
		for other in ["gdscript", "managed", "native"]:
			if other != id:
				_check(EdgarGodotGenerator.cons(nodes, EDGES, layers, 0, -1, -1, other) == null,
						"must reject " + other)
		var another := _draw(peer, 17)
		var next := _draw(primary)
		_replay(peer, first, next)
		_check(_draw(primary, 17) == another, "peer replay")
		_policy(primary, relaxed)
		_negative_controls(first)
	_check(layouts == 22, "all expected layouts validated")
	print("Kernel: %s layouts=%d checks=%d failures=%d" % [id, layouts, checks, failures])
	quit(0 if failures == 0 else 1)


func _link(width: int) -> Dictionary:
	return {"boundary": [Vector2i.ZERO, Vector2i(width, 0), Vector2i(width, 3), Vector2i(0, 3)],
			"doors": [[Vector2(0, 1), Vector2(0, 2)], [Vector2(width, 1), Vector2(width, 2)]]}


func _matches(impl: RefCounted, id: String) -> bool:
	if id == "native":
		return impl.get_class() == &"EdgarNativeGenerator"
	return impl.get_script() != null and impl.get_script().resource_path == KERNEL + SCRIPTS[id]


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


func _draw(gen: EdgarGodotGenerator, value: Variant = null) -> Dictionary:
	var result := gen.generate_layout() if value == null else gen.generate_layout_with_seed_injection(value)
	for live: EdgarGodotGenerator in bindings:
		_check(live._generator == bindings[live] and _matches(live._generator, live.get_backend()), "stable adapter")
	var problem := LayoutCheck.problem(result)
	_check(problem.is_empty(), "%s seed=%s: %s" % [gen.get_backend(), value, problem])
	if problem.is_empty():
		layouts += 1
	return result.duplicate(true)


func _replay(peer: EdgarGodotGenerator, first: Dictionary, second: Dictionary) -> void:
	_check(_draw(peer, -1) == first, "signed replay after interleaving")
	_check(_draw(peer) == second, "independent consecutive request")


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
