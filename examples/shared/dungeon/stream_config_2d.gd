# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Resource
## Distances are in dungeon tiles. Each scene keeps its own tuning.

const StreamConfig2D := preload("stream_config_2d.gd")

## Load a room when a player is this close to its bounds.
@export_range(0, 32, 0.5, "suffix:tiles") var preload_margin := 7.0:
	set(value):
		if not is_finite(value):
			return
		value = clampf(value, 0.0, 32.0)
		if preload_margin == value:
			return
		preload_margin = value
		emit_changed()
## Additional distance before a loaded room can be released.
@export_range(0, 32, 0.5, "suffix:tiles") var unload_margin := 2.0:
	set(value):
		if not is_finite(value):
			return
		value = clampf(value, 0.0, 32.0)
		if unload_margin == value:
			return
		unload_margin = value
		emit_changed()
## Follow graph connections from each occupied room, independently of distance.
## One hop includes the connecting corridor and the next chamber. Zero disables it.
@export_range(0, 8) var room_hops := 0:
	set(value):
		value = clampi(value, 0, 8)
		if room_hops == value:
			return
		room_hops = value
		emit_changed()
## Keep everything in the camera frame, including during overview.
@export var include_viewport := false:
	set(value):
		if include_viewport == value:
			return
		include_viewport = value
		emit_changed()
## Wait after all checks miss. Returning cancels the countdown.
@export_range(0, 60, 0.25, "suffix:s") var unload_delay := 0.0:
	set(value):
		if not is_finite(value):
			return
		value = clampf(value, 0.0, 60.0)
		if unload_delay == value:
			return
		unload_delay = value
		emit_changed()
## Manual time advances with the +1 SEC button in Room by Room.
@export var unload_clock := EdgarLoadableRenderer2D.UnloadClock.GAME:
	set(value):
		if unload_clock == value:
			return
		unload_clock = value
		emit_changed()


func apply(chunk: EdgarLoadableRenderer2D, tile_size: float) -> void:
	chunk.preload_margin = preload_margin * tile_size
	chunk.unload_margin = unload_margin * tile_size
	chunk.unload_delay = unload_delay
	chunk.unload_clock = unload_clock
	chunk.include_viewport = include_viewport


func copy_from(other: StreamConfig2D) -> void:
	# Reconfigure all rooms once, after the complete preset is in place.
	if not other or other == self:
		return
	var blocked := is_blocking_signals()
	set_block_signals(true)
	preload_margin = other.preload_margin
	unload_margin = other.unload_margin
	room_hops = other.room_hops
	unload_delay = other.unload_delay
	include_viewport = other.include_viewport
	unload_clock = other.unload_clock
	set_block_signals(blocked)
	if not blocked:
		emit_changed()


static func camera() -> StreamConfig2D:
	var result := StreamConfig2D.new()
	result.unload_delay = 1.25
	result.include_viewport = true
	return result
