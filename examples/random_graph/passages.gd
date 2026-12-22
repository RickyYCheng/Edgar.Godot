# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../dungeon/dungeon.gd"

const Generator := preload("random_graph_test.gd")

@onready var graph: Generator = $EdgarRenderer2D

@onready var diagram := preload("diagram.gd").new()
var _compare := true


func _ready() -> void:
	add_child(diagram)
	move_child(diagram, hud.get_index())
	super()


func _generate(value: int) -> void:
	var previous := generation
	super(value)
	if previous != generation:
		diagram.read(graph, vault, world.transform)


func _view_rect() -> Rect2:
	if diagram.visible:
		return Rect2(654, 158, 582, 424)
	return super()


func _framing(snap := false) -> void:
	diagram.visible = _compare and not close
	super(snap or diagram.visible)
	if diagram.visible:
		diagram.placement = world.transform
		diagram.queue_redraw()


func _guide() -> void:
	hud.hints.assign(["G NEW LINKS", "L NEW LAYOUT", "R REPLAY",
		"B " + ("EXPAND" if diagram.visible else "COMPARE"), "M " + ("MAP" if close else "ZOOM IN")])
	hud.detail = "%d ROOMS / %d HALLS" % [vault.centers.size() - graph.links.size(), graph.links.size()]
	hud.seed_label = "LINKS %d    /    LAYOUT %d" % [graph.graph_seed, graph.seed]
	hud.restart_hint = "G   NEW LINKS"
	hud.status = "CLICK A CARD OR THE FLOOR TO WALK" if diagram.visible else "WASD MOVE    /    CLICK WALK"
	hud.queue_redraw()


func _rewards() -> void:
	super()
	diagram.locate(cell)


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_G:
				graph.graph_seed = (graph.graph_seed + 1) % 10000
				_generate(graph.seed)
				return
			KEY_L:
				# Some adjacent seeds solve to the same room positions.
				var before := vault.centers
				for attempt in 8:
					_generate((graph.seed + 1) % 10000)
					if vault.centers != before:
						break
				return
			KEY_B:
				_compare = not diagram.visible
				close = false
				_framing(true)
				_guide()
				return
	if diagram.visible and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var id := diagram.room_at(diagram.get_global_transform_with_canvas().affine_inverse() * event.position)
		if not id.is_empty():
			walk_to(vault.centers[id])
			return
	super(event)
