# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Resource
## Distances are in dungeon tiles. Each instance keeps its own tuning.

## Load a room when a player is this close to its bounds.
@export_range(0, 32, 0.5, "suffix:tiles") var preload_margin := 7.0:
	set(value):
		preload_margin = clampf(value, 0.0, 32.0)
		emit_changed()
## Additional distance before a loaded room can be released.
@export_range(0, 32, 0.5, "suffix:tiles") var unload_margin := 2.0:
	set(value):
		unload_margin = clampf(value, 0.0, 32.0)
		emit_changed()
## Optional square around each player, on top of the point check.
@export_range(0, 32, 0.5, "suffix:tiles") var region_radius := 0.0:
	set(value):
		region_radius = clampf(value, 0.0, 32.0)
		emit_changed()
## Keep everything in the camera frame, including during overview.
@export var include_viewport := false:
	set(value):
		include_viewport = value
		emit_changed()
## Wait after all checks miss. Returning cancels the countdown.
@export_range(0, 60, 0.25, "suffix:s") var unload_delay := 0.0:
	set(value):
		unload_delay = clampf(value, 0.0, 60.0)
		emit_changed()
## Manual time advances with the +1 SEC button in Room by Room.
@export var unload_clock := EdgarLoadableRenderer2D.UnloadClock.GAME:
	set(value):
		unload_clock = value
		emit_changed()


func apply(chunk: EdgarLoadableRenderer2D, tile_size: float) -> void:
	chunk.preload_margin = preload_margin * tile_size
	chunk.unload_margin = unload_margin * tile_size
	chunk.unload_delay = unload_delay
	chunk.unload_clock = unload_clock
	chunk.include_viewport = include_viewport


func copy_from(other: Resource) -> void:
	# Reconfigure all rooms once, after the complete preset is in place.
	set_block_signals(true)
	preload_margin = other.preload_margin
	unload_margin = other.unload_margin
	region_radius = other.region_radius
	unload_delay = other.unload_delay
	include_viewport = other.include_viewport
	unload_clock = other.unload_clock
	set_block_signals(false)
	emit_changed()


static func camera():
	var result = new()
	result.preload_margin = 0.5
	result.unload_margin = 0.5
	result.region_radius = 6.0
	result.unload_delay = 1.25
	result.include_viewport = true
	return result
