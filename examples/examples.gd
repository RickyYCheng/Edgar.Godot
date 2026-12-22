# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Node
## The project entry point owns one example at a time. Each scene also runs on its own.

const Guide := preload("shared/guide.gd")

@export_enum("The Vault", "Lantern Light", "Room by Room", "The Belfry", "Secret Passages", "The Old Mine", "Two Wicks")
var start_page := 0

var active: Node
var _pending := -1


func _enter_tree() -> void:
	# Keep RPC paths relative to this host. A peer running a scene with F6
	# then sees the same Dungeon/Party path as one running the project.
	get_tree().set_multiplayer(SceneMultiplayer.new(), get_path())


func _ready() -> void:
	_open(start_page)


func _exit_tree() -> void:
	get_tree().set_multiplayer(null, get_path())


func select(page: int) -> void:
	if page < 0 or page >= Guide.SCENES.size():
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
