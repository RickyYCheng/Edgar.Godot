@tool
extends SceneTree
## The test plugin calls check() in the editor. --script runs it again in Game.

const ROOM := "res://examples/scene_rooms/shaft.tscn"
const NODES := {
	"A": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "is_pivot": false},
	"B": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "is_pivot": true},
	"C": {"edgar_layer": 0.0, "is_corridor_room": 0.0, "is_pivot": false},
}
const EDGES := [{"from_node": "A", "to_node": "B"}, {"from_node": "B", "to_node": "C"}]


func _initialize() -> void:
	quit(0 if check() else 1)


static func check() -> bool:
	print("Generation contract: editor_hint=", Engine.is_editor_hint())
	var proxy := EdgarGodot.get_proxy()
	if not proxy:
		return false
	var link: Dictionary = proxy.call(&"get_lnk", ROOM)
	var direct := EdgarGodotGenerator.cons(NODES, EDGES, [{ROOM: link}], 0, 0, -1)
	var level := EdgarGraphResource.new()
	level.set_meta("is_edgar_graph", true)
	level.set_meta("nodes", NODES)
	level.set_meta("edges", EDGES)
	level.set_meta("layers", [[ROOM]])
	level.set_meta("room_template_repeat_mode_default", 0)
	var resource := EdgarGodotGenerator.from_resource(level)
	if not direct or not resource or direct.get_backend() != EdgarGodot.Binding.ID or resource.get_backend() != direct.get_backend():
		return false
	var renderer := EdgarRenderer2D.new()
	renderer.level = level
	var passed := _generate(renderer, direct, resource)
	renderer.free()
	return passed


static func _generate(renderer: EdgarRenderer2D, direct: EdgarGodotGenerator, resource: EdgarGodotGenerator) -> bool:
	if not renderer.generator or renderer.generator.get_backend() != direct.get_backend():
		return false
	var button: Callable = renderer.get("_generate_layout_btn")
	if not button.is_valid() or button.get_object() != renderer or button.get_method() != &"generate_layout":
		return false
	var samples := []
	for value in [42, 123, 42]:
		var expected := direct.generate_layout_with_seed_injection(value)
		resource.inject_seed(value)
		if expected.get("rooms", []).size() != 3 or resource.generate_layout() != expected:
			return false
		renderer.seed = value
		renderer.anchor_offset = Vector2.INF
		var accepted: Variant = button.call()
		if not is_same(accepted, renderer.layout):
			return false
		if renderer.layout.get("rooms", []).size() != 3 or not renderer.anchor_offset.is_finite():
			return false
		for room: Dictionary in expected.rooms:
			if room.template != ROOM or room.doors.size() != (2 if room.room == "B" else 1):
				return false
			room.edgar_layer = NODES[room.room].edgar_layer
			room.is_pivot = NODES[room.room].is_pivot
		if expected != renderer.layout:
			return false
		samples.append([renderer.layout, renderer.anchor_offset])
	if samples[0] != samples[2]:
		return false
	print("Generation PASS: editor_hint=", Engine.is_editor_hint(), " backend=", renderer.generator.get_backend(),
			" rooms=3 calls=3 replay=true sha256=", var_to_bytes(samples).hex_encode().sha256_text())
	return true
