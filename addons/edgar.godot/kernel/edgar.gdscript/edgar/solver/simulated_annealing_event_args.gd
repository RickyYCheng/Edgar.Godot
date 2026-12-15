class_name SimulatedAnnealingEventArgs
extends RefCounted

enum Type { LAYOUT_GENERATED, RANDOM_RESTART, OUT_OF_ITERATIONS, STAGE_TWO_FAILURE }
var type: Type
var description: String:
	get: return Type.keys()[type].to_pascal_case()
var iterations_since_last_event: int
var iterations_total: int
var layouts_generated: int
var chain_number: int
var resets_iterations_since_last_event: bool

func _init(kind: Type, number: int, iterations: int, previous: int, generated: int) -> void:
	type = kind
	chain_number = number
	iterations_total = iterations
	iterations_since_last_event = iterations - previous
	layouts_generated = generated
	resets_iterations_since_last_event = kind != Type.STAGE_TWO_FAILURE
