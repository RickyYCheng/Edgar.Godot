extends SceneTree

const PROXY_SETTING := "Edgar/kernel/edgar_kernel_proxy"
const RECORDER := "res://addons/edgar.godot/kernel/internal/edgar_gdscript_generator.gd"
const POINTS := [Vector2i.ZERO, Vector2i(3, 0), Vector2i(3, 3), Vector2i(0, 3)]

var nodes := {"A": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "repeat_mode": 1.0}}
var link := {"boundary": POINTS, "doors": [[Vector2.ZERO, Vector2(1, 0), Vector2(2, 0)]]}
var layers := [{"template": link}]
var checks := 0
var failures := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in ["empty", "absent", "incompatible", "recording", "missing_managed", "missing_native"]:
		quit(2)
		return
	var recording := args[0] == "recording"
	var optional := args[0].begins_with("missing_")
	_check(EdgarGodot.Binding.ID == (StringName(args[0].trim_prefix("missing_")) if optional else &"gdscript"), "installed binding")
	_check(ResourceLoader.exists(RECORDER) == (not optional and args[0] != "empty"), "consumer setup")
	if optional:
		_check(not EdgarGodot.Binding.factory().is_valid(), "unavailable optional backend")
	if args[0] == "absent":
		_check(not DirAccess.dir_exists_absolute("res://addons/edgar.godot/kernel/edgar.gdscript"),
				"adapter installed without the GDScript kernel")
	_check(EdgarGodot.new() is RefCounted, "public kernel")
	_check(EdgarGodot.get_proxy() == null, "no bundled proxy")
	_check(not EdgarGodotGenerator.resource_valid(null), "null resource")
	_check(not EdgarGodotGenerator.resource_valid(Resource.new()), "unmarked resource")
	print("Expected errors: uninitialized generator, unavailable backends and invalid inputs")
	var blank := EdgarGodotGenerator.new()
	_check(blank.get_backend() == &"", "no backend before construction")
	blank.inject_seed(1)
	_check(blank.generate_layout().is_empty(), "blank generation")
	_check(blank.generate_layout_with_seed_injection(1).is_empty(), "blank seeded generation")
	for id in [&"managed", &"native", &"res://recording_proxy.gd"]:
		_check(EdgarGodotGenerator.cons(nodes, [], layers, 0, -1, -1, id) == null, "no fallback: " + id)
	_check(EdgarGodotGenerator.from_resource(Resource.new()) == null, "invalid resource")
	_check(EdgarGodotGenerator.cons(nodes, [], layers, 1.5) == null, "fractional distance")
	_check(EdgarGodotGenerator.cons(nodes, [], layers, -1) == null, "negative distance")
	_check(EdgarGodotGenerator.cons(nodes, [], layers, 0, -1, 3) == null, "invalid mode")
	_check(EdgarGodotGenerator.cons(nodes, [], [{}]) == null, "missing template")
	_check(EdgarGodotGenerator.cons({"A": {"edgar_layer": 1, "is_corridor_room": true}}, [], layers) == null, "bad layer")
	_check(EdgarGodotGenerator.cons(nodes, [{"from_node": "A", "to_node": "B"}], layers) == null, "bad edge")
	_check(EdgarGodotGenerator.cons(nodes, [], [{"template": {"boundary": POINTS, "doors": [[]]}}]) == null, "bad door")
	if recording:
		if not _recording():
			quit(1)
			return
	else:
		_check(EdgarGodotGenerator.cons(nodes, [], layers) == null, "missing installed kernel")
		_check(EdgarGodotGenerator.cons(nodes, [], layers, 0, -1, -1, &"gdscript") == null, "no script backend")
	print("API contract (%s): %s checks, %s failures" % [args[0], checks, failures])
	quit(0 if failures == 0 else 1)


func _recording() -> bool:
	# Load the double only after discovery to exercise ownership of the factory.
	var first := EdgarGodotGenerator.cons(nodes, [], layers)
	_check(first != null, "three arguments")
	if not first:
		return false
	_check(first.get_backend() == &"gdscript", "fixed package binding")
	var recorder: Variant = load(RECORDER)
	_check(recorder.calls.size() == 1, "rejected requests never reached the adapter")
	var call: Array = recorder.calls[0]
	_check(call.slice(3) == [0, -1, -1], "defaults")
	_check(call[0].A.edgar_layer is int and call[0].A.repeat_mode == 1 and call[0].A.is_corridor_room is bool, "JSON values")
	_check(call[2][0].template.boundary is PackedVector2Array and call[2][0].template.doors[0].size() == 3, "polyline")
	_check(call[2][0].template.transformations == PackedInt32Array([0]), "identity")
	var second := EdgarGodotGenerator.cons(nodes, [], layers, 7, 2, 0)
	_check(second != null and recorder.calls[1].slice(3) == [7, 2, 0], "six arguments")
	var directed := EdgarGodotGenerator.cons(nodes, [], layers, 5, 0, 1, &"gdscript")
	_check(directed != null and recorder.calls[2].slice(3) == [5, 0, 1], "explicit script adapter")
	recorder.response = {"rooms": [_room("A")]}
	_check(not first.supports_stepping() and not first.begin_generation(), "synchronous-only adapter")
	var notifications := []
	first.generation_finished.connect(func(report):
		notifications.append(report.status)
		report.layout.clear())
	first.inject_seed(11)
	second.inject_seed(22)
	var layout := first.generate_layout()
	second.generate_layout_with_seed_injection(33)
	first.generate_layout()
	_check(recorder.calls.slice(3) == [[0, "seed", 11], [1, "seed", 22], [0, "generate"],
			[1, "seeded", 33], [0, "generate"]], "instance ownership and method dispatch")
	_check(layout.rooms[0].outline[0] is Vector2 and (layout.rooms[0].outline as PackedVector2Array).size() == 4, "renderer outline")
	_check(layout.rooms[0].template == "template" and layout.rooms[0].transformation == 0, "room data")
	ProjectSettings.set_setting(PROXY_SETTING, "res://recording_proxy.gd")
	var proxy := EdgarGodot.get_proxy()
	_check(proxy != null, "configured proxy")
	if not proxy:
		return false
	proxy.set("link", link)
	var level := Resource.new()
	level.set_meta("is_edgar_graph", true)
	level.set_meta("nodes", {"A": nodes.A, "B": {"edgar_layer": 1, "is_corridor_room": false}})
	level.set_meta("edges", [{"from_node": "A", "to_node": "B"}])
	level.set_meta("layers", [["template"], PackedStringArray(["template"])])
	level.set_meta("minimum_room_distance", 2.0)
	level.set_meta("room_template_repeat_mode_default", 1.0)
	var graph := EdgarGodotGenerator.from_resource(level, &"gdscript")
	_check(graph != null and proxy.get("requests") == ["template"], "resource and template cache")
	_check(recorder.calls.back().slice(3) == [2, 1, -1] and recorder.calls.back()[1] == level.get_meta("edges"), "resource options and edge")
	ProjectSettings.set_setting(PROXY_SETTING, "")
	_check(EdgarGodot.get_proxy() == null, "proxy setting changed")
	var scene_level := Resource.new()
	scene_level.set_meta("is_edgar_graph", true)
	scene_level.set_meta("nodes", nodes)
	scene_level.set_meta("edges", [])
	scene_level.set_meta("layers", [["res://room.tscn"]])
	_check(EdgarGodotGenerator.from_resource(scene_level) != null, "scene metadata without proxy")
	_check(recorder.calls.back()[2][0]["res://room.tscn"].transformations == PackedInt32Array([0, 3]), "scene transformations")
	var a := _room("A")
	var b := _room("B")
	a.doors = [_door("A", "B")]
	b.doors = [_door("B", "A")]
	recorder.response = {"rooms": [a, b]}
	_check(graph.generate_layout().rooms[1].doors == b.doors, "local door endpoints")
	print("Expected errors: incomplete room set, missing door, broken outline, wrong template")
	recorder.response = {"rooms": [a]}
	_check(graph.generate_layout().is_empty(), "missing room")
	a.doors = []
	recorder.response = {"rooms": [a, b]}
	_check(graph.generate_layout().is_empty(), "missing door")
	a.outline = []
	recorder.response = {"rooms": [a]}
	_check(first.generate_layout_with_seed_injection(8).is_empty(), "invalid outline")
	a.outline = POINTS
	a.template = "not-a-template"
	_check(first.generate_layout().is_empty(), "unknown template")
	_check(notifications == ["success", "success", "error", "error"], "synchronous adapter reports each terminal result")
	_numeric_inputs(recorder, first)
	return true


func _numeric_inputs(recorder: Variant, generator: EdgarGodotGenerator) -> void:
	# Standalone callers can supply JSON values through plain Resource metadata.
	var json := JSON.new()
	_check(json.parse('{"nodes":{"A":{"edgar_layer":0,"is_corridor_room":1,"is_pivot":false,"repeat_mode":-1}}, "edges":[], "layers":[["res://room.tscn"]], "minimum_room_distance":3, "room_template_repeat_mode_default":2, "room_template_repeat_mode_override":0}') == OK, "JSON graph")
	var level := Resource.new()
	level.set_meta("is_edgar_graph", true)
	for key in json.data:
		level.set_meta(key, json.data[key])
	var raw: Dictionary = level.get_meta("nodes").A
	_check(raw.edgar_layer is float and raw.is_corridor_room is float and raw.is_pivot is bool, "JSON number and boolean types")
	_check(EdgarGodotGenerator.from_resource(level) != null, "JSON graph accepted")
	var call: Array = recorder.calls.back()
	_check(call[0].A.is_corridor_room is bool and call[0].A.is_corridor_room and not call[0].A.is_pivot, "JSON flags")
	_check(call[0].A.repeat_mode is int and call[0].A.repeat_mode == -1 and call.slice(3) == [3, 2, 0], "JSON mode precedence inputs")
	_check(call[3] is int and call[4] is int and call[5] is int and raw.repeat_mode is float, "integer adapter boundary, original preserved")
	var variants := {"A": raw, "B": {"edgar_layer": 0, "is_corridor_room": true, "repeat_mode": 2},
			"C": {"edgar_layer": 1, "is_corridor_room": false, "repeat_mode": 0}}
	var choices := [{"one": link, "two": link}, {"one": link}]
	_check(EdgarGodotGenerator.cons(variants, [], choices) != null, "mixed implicit and explicit modes")
	call = recorder.calls.back()
	_check(call[0].A.repeat_mode == -1 and call[0].B.repeat_mode == 2 and call[0].C.repeat_mode == 0 \
			and call[2][0].keys() == ["one", "two"] and call[2][1].keys() == ["one"], "separate template entries, layers and modes")
	var transformed := link.duplicate()
	transformed.transformations = [0.0, 7.0]
	_check(EdgarGodotGenerator.cons(nodes, [], [{"template": transformed}], 2147483647.0, 0.0, -1.0) != null, "integer bounds")
	_check(recorder.calls.back()[2][0].template.transformations == PackedInt32Array([0, 7]), "integral transformation IDs")
	generator.inject_seed(-2147483648.0)
	generator.inject_seed(0xffffffff)
	_check(recorder.calls[-2] == [0, "seed", -2147483648] and recorder.calls[-1] == [0, "seed", -1], "signed and randi seeds")
	print("Expected errors: invalid numeric domains")
	var before: int = recorder.calls.size()
	for value in [INF, -INF, NAN, 0.5, 2147483648, "0", true, null]:
		_check(EdgarGodotGenerator.cons(nodes, [], layers, value) == null, "invalid distance: %s" % value)
	for value in [-1, 2, 0.25, NAN, "0", "true", null]:
		var bad := nodes.duplicate(true)
		bad.A.is_corridor_room = value
		_check(EdgarGodotGenerator.cons(bad, [], layers) == null, "invalid corridor: %s" % value)
	for field in ["edgar_layer", "repeat_mode", "is_pivot"]:
		for invalid in [0.5, null]:
			var bad := nodes.duplicate(true)
			bad.A[field] = invalid
			_check(EdgarGodotGenerator.cons(bad, [], layers) == null, "invalid %s: %s" % [field, invalid])
	for value in [8, -1, 0.5, NAN, "1"]:
		transformed.transformations = [value]
		_check(EdgarGodotGenerator.cons(nodes, [], [{"template": transformed}]) == null, "invalid transform: %s" % value)
	for value in [Vector2(1.5, 1), Vector2(INF, 2), Vector2(2147483648.0, 0)]:
		var bad := link.duplicate()
		bad.doors = [[Vector2.ZERO, value]]
		_check(EdgarGodotGenerator.cons(nodes, [], [{"template": bad}]) == null, "invalid coordinate")
	level.set_meta("room_template_repeat_mode_override", "0")
	_check(EdgarGodotGenerator.from_resource(level) == null, "string override in metadata")
	generator.inject_seed(1.5)
	for value in [4294967296, -2147483649, NAN, "1", false]:
		_check(generator.generate_layout_with_seed_injection(value).is_empty(), "invalid seed: %s" % value)
	_check(recorder.calls.size() == before, "invalid numbers never reached the backend")


func _room(name: String) -> Dictionary:
	return {"room": name, "template": "template", "outline": POINTS, "is_corridor": false,
		"position": Vector2.ZERO, "transformation": 0, "doors": []}


func _door(a: String, b: String) -> Dictionary:
	return {"from_room": a, "to_room": b, "door_line": {"from": Vector2.ZERO, "to": Vector2.RIGHT}}


func _check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		push_error("FAIL: " + label)
