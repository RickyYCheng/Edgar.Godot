extends RefCounted
## Contract double only. Records calls and returns a fixture supplied by the test.

static var calls: Array = []
static var response: Dictionary
var _index: int


static func cons(nodes: Dictionary, edges: Array, layers: Array, distance: int, default_mode: int, override_mode: int) -> RefCounted:
	var recorder := new()
	recorder._index = calls.size()
	calls.append([nodes, edges, layers, distance, default_mode, override_mode])
	return recorder


func inject_seed(seed: int) -> void:
	calls.append([_index, "seed", seed])


func generate_layout() -> Dictionary:
	calls.append([_index, "generate"])
	return response.duplicate(true)


func generate_layout_with_seed_injection(seed: int) -> Dictionary:
	calls.append([_index, "seeded", seed])
	return response.duplicate(true)
