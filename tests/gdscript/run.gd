extends SceneTree

const LevelDescriptionGrid2D := preload("res://addons/edgar.godot/kernel/edgar.gdscript/internal/grid/level_description_grid_2d.gd")

const Fixtures := preload("fixtures.gd")
const Oracle := preload("layout_oracle.gd")

var cases := 0
var checks := 0
var current_case := ""
var failures: Array[String] = []

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		_fail(current_case + ": " + label)

func _fail(message: String) -> void:
	failures.append(message)
	printerr("FAILED: ", message)

func _suite(script: GDScript, expected_cases: int, expected_checks: int) -> void:
	var name := script.resource_path.get_file()
	var before_cases := cases
	var before_checks := checks
	for method: Dictionary in script.get_script_method_list():
		var test_name: String = method.name
		if not test_name.begins_with("test_"):
			continue
		current_case = name + "::" + test_name
		var start := checks
		var instance: RefCounted = script.new()
		instance.call(test_name, check)
		if checks == start:
			_fail(current_case + ": no checks executed")
		cases += 1
	var executed := cases - before_cases
	var observed := checks - before_checks
	print("%s: %d cases, %d checks" % [name, executed, observed])
	if executed != expected_cases or observed != expected_checks:
		_fail("%s: expected %d cases, %d checks" % [name, expected_cases, expected_checks])

func _init() -> void:
	_suite(preload("test_geometry.gd"), 10, 208)
	_suite(preload("test_graphs.gd"), 7, 41)
	_suite(preload("test_spaces.gd"), 6, 43)
	_suite(preload("test_generation.gd"), 14, 72)
	_suite(preload("test_contracts.gd"), 14, 52)
	_suite(preload("test_stepping.gd"), 9, 95)
	var examples: Array[LevelDescriptionGrid2D] = [Fixtures.simple(), Fixtures.basics()]
	for distance: int in [0,1,2,4]:
		var spaced := Fixtures.corridors()
		spaced.minimum_room_distance = distance
		examples.append(spaced)
	examples.append(Fixtures.complex_dungeon())
	for level in examples:
		current_case = "Edgar.Examples rooms=%d distance=%d" % [level.get_graph().vertices_count, level.minimum_room_distance]
		cases += 1
		var generator := Fixtures.generator(level)
		generator.configuration.early_stop_if_iterations_exceeded = 12000
		var layout := generator.generate_layout()
		print(current_case, " iterations=", generator.iterations_count, " time=", generator.time_total)
		check(Oracle.valid(level, layout), "invalid layout: " + generator.error)
	if examples.size() != 7:
		_fail("Expected seven independent example inputs")
	if cases > 0 and failures.is_empty():
		print("%d cases passed, %d checks" % [cases, checks])
		quit(0)
	else:
		printerr("%d failures, %d cases, %d checks" % [failures.size(), cases, checks])
		quit(1)
