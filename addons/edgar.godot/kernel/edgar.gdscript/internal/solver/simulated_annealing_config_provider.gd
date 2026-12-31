extends RefCounted

const SimulatedAnnealingConfig := preload("simulated_annealing_config.gd")
const SimulatedAnnealingConfigProvider := preload("simulated_annealing_config_provider.gd")

var _fixed: SimulatedAnnealingConfig
var _per_chain: Array[SimulatedAnnealingConfig] = []

func _init(config: Variant = null) -> void:
	if config == null:
		_fixed = SimulatedAnnealingConfig.new()
	elif config is SimulatedAnnealingConfig:
		_fixed = config
	elif config is Array:
		_per_chain.assign(config)

func get_config(number: int) -> SimulatedAnnealingConfig:
	if number < 0:
		return null
	if _fixed:
		return _fixed
	return _per_chain[number] if number < _per_chain.size() else null

func get_all_configs() -> Array[SimulatedAnnealingConfig]:
	if _fixed:
		return [_fixed]
	return _per_chain.duplicate()

func smart_clone() -> SimulatedAnnealingConfigProvider:
	if _fixed:
		return SimulatedAnnealingConfigProvider.new(_fixed.smart_clone())
	var copies: Array[SimulatedAnnealingConfig] = []
	for config in _per_chain:
		copies.append(config.smart_clone())
	return SimulatedAnnealingConfigProvider.new(copies)
