extends "res://game.gd"

const GraphBasedGeneratorGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/graph_based_generator_grid_2d.gd")
const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")

## White-box adapter checks only. Reuse the Game fixture, but do not run its public suite.

func _initialize() -> void:
	var first := _level(NODES, -1, -1)
	var second := _level(NODES, 2, -1)
	if first and second:
		var pool := first.get_room_description("A").room_templates
		_check(pool[0] == first.get_room_description("B").room_templates[0] and pool[0].repeat_mode == 2,
				"implicit and explicit default share identity")
		_check(pool[0] != pool[1] and pool[0] != second.get_room_description("A").room_templates[0],
				"separate entries and levels")
	var nodes := NODES.duplicate(true)
	nodes.B.repeat_mode = 1
	var inherited := _level(nodes, 1, -1)
	if inherited:
		_check(inherited.get_room_description("A").room_templates[0]
				== inherited.get_room_description("B").room_templates[0], "explicit graph default")
	nodes.A.repeat_mode = 0
	nodes.B.repeat_mode = 2
	nodes["C"] = {"edgar_layer": 1, "is_corridor_room": false, "repeat_mode": 0}
	for forced in [-1, 0]:
		var level := _level(nodes, 1, forced)
		if not level:
			continue
		var a := level.get_room_description("A").room_templates[0]
		var b := level.get_room_description("B").room_templates[0]
		_check((a == b) == (forced == 0) and a.repeat_mode == 0, "effective mode cache")
		_check(a != level.get_room_description("C").room_templates[0] and level.minimum_room_distance == 3,
				"layer isolation and room distance")
	print("GD identity (white-box): %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _level(nodes: Dictionary, default_mode: int, override_mode: int) -> LevelDescriptionGrid2D:
	var gen := EdgarGodotGenerator.cons(nodes, [EDGE], [LAYERS[0], LAYERS[0]],
			3.0, default_mode, override_mode, &"gdscript")
	_check(gen != null, "level construction")
	if not gen:
		return null
	# Only this test inspects reference identity, before the solver can relax repeat policies.
	var adapter: RefCounted = gen._generator
	var solver: GraphBasedGeneratorGrid2D = adapter._generator
	return solver._level
