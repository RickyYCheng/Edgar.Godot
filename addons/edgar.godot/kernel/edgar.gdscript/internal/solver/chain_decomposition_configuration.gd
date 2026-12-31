extends RefCounted

const ChainDecompositionConfiguration := preload("chain_decomposition_configuration.gd")

enum TreeComponentStrategy { BREADTH_FIRST, DEPTH_FIRST }
var max_tree_size := 8
var merge_small_chains := true
var start_tree_with_multiple_vertices := true
var tree_component_strategy := TreeComponentStrategy.BREADTH_FIRST
var prefer_small_cycles := true

func smart_clone() -> ChainDecompositionConfiguration:
	var copy := ChainDecompositionConfiguration.new()
	copy.max_tree_size = max_tree_size
	copy.merge_small_chains = merge_small_chains
	copy.start_tree_with_multiple_vertices = start_tree_with_multiple_vertices
	copy.tree_component_strategy = tree_component_strategy
	copy.prefer_small_cycles = prefer_small_cycles
	return copy
