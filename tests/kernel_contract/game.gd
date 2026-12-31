extends SceneTree
## Public API only. Run with the complete plugin or the standalone kernel files.

const EDGE := {"from_node": "A", "to_node": "B"}
const NODES := {
	"A": {"edgar_layer": 0.0, "is_corridor_room": 0.0},
	"B": {"edgar_layer": 0, "is_corridor_room": false, "repeat_mode": 2},
}
const LINK := {
	"boundary": [Vector2i.ZERO, Vector2i(6, 0), Vector2i(6, 4), Vector2i(0, 4)],
	"doors": [[Vector2(0, 1), Vector2(0, 2), Vector2(0, 3)], [Vector2(6, 1), Vector2(6, 2)]],
	"transformations": [0.0, 2.0],
}
const LAYERS := [{"west": LINK, "east": LINK}]
var checks := 0
var failures := 0


func _initialize() -> void:
	var plugin := OS.get_cmdline_user_args().has("plugin")
	_check((EdgarGodot.get_proxy() != null) == plugin, "proxy discovery")
	_check(not DirAccess.dir_exists_absolute("res://addons/edgar.godot/kernel/edgar.aot"), "no C# algorithm")
	if plugin:
		for file: String in ["EdgarManagedKernel.cs", "EdgarManagedGenerator.cs"]:
			var path := "res://addons/edgar.godot/kernel/internal/" + file
			_check(not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".uid"), "excluded " + file)
	var first := EdgarGodotGenerator.cons(NODES, [EDGE], LAYERS)
	var second := EdgarGodotGenerator.cons(NODES, [EDGE], LAYERS, 0, 2, -1)
	_check(first != null and second != null, "three and six arguments")
	if first and second:
		_generate(first, second)
	_resource()
	_corridor()
	_failures()
	print("GDScript Game: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _generate(first: EdgarGodotGenerator, second: EdgarGodotGenerator) -> void:
	_check(first.get_backend() == &"gdscript" and second.get_backend() == &"gdscript", "fixed GDScript package")
	first.inject_seed(0xffffffff)
	second.inject_seed(17)
	var layout := first.generate_layout()
	_check(layout.get("rooms", []).size() == 2, "nonempty pair")
	if layout.is_empty():
		return
	_check(not layout.has("backend") and first.get_backend() == &"gdscript", "binding belongs to the instance")
	var other := second.generate_layout()
	var next := first.generate_layout()
	_check(not next.is_empty() and not other.is_empty(), "repeated and independent generation")
	_check(second.generate_layout_with_seed_injection(-1) == layout, "signed seed replay across instances")
	_check(second.generate_layout() == next, "independent RNG sequence")
	_check(first.generate_layout_with_seed_injection(17) == other, "interleaved seed replay")
	var a: Dictionary = layout.rooms[0]
	var b: Dictionary = layout.rooms[1]
	_check(a.template != b.template, "shared no-repeat pool with distinct entries")
	for room: Dictionary in layout.rooms:
		_check(room.template in LAYERS[0] and room.transformation in [0, 2], "template and transform")
		_check(room.position is Vector2 and room.outline.size() == 4 and room.outline.all(
				func(p): return p is Vector2), "Vector2 position and outline")
		_check(room.doors.size() == 1 and room.doors[0].from_room == room.room
				and room.doors[0].to_room == (b.room if room == a else a.room), "adjacency")
		var line: Dictionary = room.doors[0].door_line
		_check(line.from is Vector2 and line.to is Vector2 and line.from.distance_to(line.to) == 1,
				"polyline segments are individual doors")
	var left: Dictionary = a.doors[0].door_line
	var right: Dictionary = b.doors[0].door_line
	_check(a.position + left.from == b.position + right.to
			and a.position + left.to == b.position + right.from, "opposite coincident world doors")


func _resource() -> void:
	var level := Resource.new()
	level.set_meta("is_edgar_graph", true)
	level.set_meta("nodes", {"A": NODES.A})
	level.set_meta("edges", [])
	level.set_meta("layers", [["res://room.tscn"]])
	var gen := EdgarGodotGenerator.from_resource(level, &"gdscript")
	_check(gen != null and gen.get_backend() == &"gdscript", "explicit resource backend")
	var result := gen.generate_layout_with_seed_injection(42) if gen else {}
	_check(not result.is_empty() and result.rooms[0].template == "res://room.tscn"
			and result.rooms[0].transformation in [0, 3], "scene metadata")
	level.set_meta("layers", [["res://inherited_room.tscn"]])
	var inherited := EdgarGodotGenerator.from_resource(level, &"gdscript")
	var inherited_layout := inherited.generate_layout_with_seed_injection(42) if inherited else {}
	_check(not inherited_layout.is_empty() and inherited_layout.rooms[0].template == "res://inherited_room.tscn"
			and inherited_layout.rooms[0].transformation in [0, 3], "inherited scene metadata without an adapter")


func _corridor() -> void:
	var nodes := NODES.duplicate(true)
	nodes["H"] = {"edgar_layer": 1.0, "is_corridor_room": 1.0}
	var edges := [{"from_node": "A", "to_node": "H"}, {"from_node": "H", "to_node": "B"}]
	var gen := EdgarGodotGenerator.cons(nodes, edges, [LAYERS[0], {"hall": LINK}], 1, 2, 0, &"gdscript")
	_check(gen != null and gen.get_backend() == &"gdscript", "explicit factory backend")
	var result := gen.generate_layout_with_seed_injection(12) if gen else {}
	_check(result.get("rooms", []).size() == 3, "real three-room corridor")
	if result.is_empty():
		return
	var halls: Array = result.rooms.filter(func(r): return r.is_corridor)
	_check(halls.size() == 1 and halls[0].room == "H" and halls[0].template == "hall"
			and halls[0].doors.size() == 2, "numeric corridor flag, layer and neighbors")


func _failures() -> void:
	print("Expected errors: missing backend, malformed polygon and incompatible doors")
	for id in [&"managed", &"native"]:
		_check(EdgarGodotGenerator.cons(NODES, [EDGE], LAYERS, 0, -1, -1, id) == null,
				"explicit unavailable backend never falls back: " + id)
	var broken := LINK.duplicate(true)
	broken.boundary[1] = Vector2i(3, 1)
	_check(EdgarGodotGenerator.cons(NODES, [EDGE], [{"broken": broken}]) == null, "invalid geometry")
	var one_side := LINK.duplicate(true)
	one_side.transformations = [0]
	one_side.doors = [LINK.doors[0]]
	var gen := EdgarGodotGenerator.cons(NODES, [EDGE], [{"left": one_side}], 0, -1, -1, &"gdscript")
	_check(gen != null, "incompatible doors reach the solver")
	if gen:
		_check(gen.get_backend() == &"gdscript", "selected backend before generation")
		_check(gen.generate_layout_with_seed_injection(42).is_empty(), "generation failure returns {}")
		_check(gen.get_backend() == &"gdscript", "failure preserves binding")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
