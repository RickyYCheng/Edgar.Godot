# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted
## One replaceable subscription. Godot may already be delivering the old
## signal when its source changes. Bind a revision, never the source object:
## binding a Resource to its own signal would keep it alive.

var revision := 0
var _source: Signal
var _slot: Callable


func watch(source: Signal, handler: Callable) -> void:
	if source == _source and source.is_connected(_slot):
		return
	clear()
	_source = source
	_slot = handler.bind(revision)
	_source.connect(_slot)


func clear() -> void:
	if _source.get_object() and _source.is_connected(_slot):
		_source.disconnect(_slot)
	_source = Signal()
	_slot = Callable()
	revision += 1
