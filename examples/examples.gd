# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The project entry point owns one example at a time. Each scene also runs on its own.

const Guide := preload("shared/guide.gd")

@export_enum("The Vault", "Lantern Light", "Room by Room", "The Belfry", "Secret Passages", "The Old Mine", "Two Wicks")
var start_page := 0

var active: Node
var _available: Array[int] = []
var _pending := -1


func _ready() -> void:
	_available = Guide.available_pages()
	if not _available.is_empty():
		_open(start_page if start_page in _available else _available[0])


func select(page: int) -> void:
	if page not in _available:
		return
	# Input may arrive twice before the frame ends. Only load the last selection.
	if _pending == -1:
		_apply_selection.call_deferred()
	_pending = page


func _apply_selection() -> void:
	var page := _pending
	_pending = -1
	if is_inside_tree() and not is_queued_for_deletion() and (not active or active.hud.page != page):
		_open(page)


func _open(page: int) -> void:
	var scene := load(Guide.SCENES[page]) as PackedScene
	if not scene:
		return
	var next := scene.instantiate()
	if active:
		active.free()
	active = next
	add_child(active)
	var guide: Guide = active.hud
	guide.example_requested.connect(select)
