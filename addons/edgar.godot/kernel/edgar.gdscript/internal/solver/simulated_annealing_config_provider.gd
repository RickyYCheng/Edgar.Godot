extends RefCounted

const _SimulatedAnnealingConfig := preload("simulated_annealing_config.gd")
const _SimulatedAnnealingConfigProvider := preload("simulated_annealing_config_provider.gd")

var _fixed: _SimulatedAnnealingConfig
var _per_chain: Array[_SimulatedAnnealingConfig] = []

func _init(config: Variant = null) -> void:
	if config == null:
		_fixed = _SimulatedAnnealingConfig.new()
	elif config is _SimulatedAnnealingConfig:
		_fixed = config
	elif config is Array:
		_per_chain.assign(config)

func get_config(number: int) -> _SimulatedAnnealingConfig:
	if number < 0:
		return null
	if _fixed:
		return _fixed
	return _per_chain[number] if number < _per_chain.size() else null

func get_all_configs() -> Array[_SimulatedAnnealingConfig]:
	if _fixed:
		return [_fixed]
	return _per_chain.duplicate()

func smart_clone() -> _SimulatedAnnealingConfigProvider:
	if _fixed:
		return _SimulatedAnnealingConfigProvider.new(_fixed.smart_clone())
	var copies: Array[_SimulatedAnnealingConfig] = []
	for config in _per_chain:
		copies.append(config.smart_clone())
	return _SimulatedAnnealingConfigProvider.new(copies)
