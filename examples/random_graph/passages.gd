# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../dungeon/dungeon.gd"

var diagram := preload("diagram.gd").new()


func _ready() -> void:
	world.add_child(diagram)
	world.move_child(diagram, trail.get_index())
	super()
	_display_plan()


func _generate(value: int) -> void:
	super(value)
	diagram.vault = vault
	diagram.queue_redraw()


func _guide() -> void:
	super()
	hud.hints.insert(1, "B " + ("DUNGEON" if diagram.visible else "GRAPH"))
	var halls := 0
	for room in vault.floor_map.rooms.values():
		if room.is_corridor:
			halls += 1
	hud.detail = "%d ROOMS / %d HALLS" % [vault.centers.size() - halls, halls]


func _display_plan() -> void:
	rooms.visible = not diagram.visible
	$World/col.visible = not diagram.visible
	margins.visible = not diagram.visible
	_guide()


func _rewards() -> void:
	super()
	diagram.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if hud.menu:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		diagram.visible = not diagram.visible
		_display_plan()
	if diagram.visible and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var at: Vector2 = world.get_global_transform_with_canvas().affine_inverse() * event.position
		for id in vault.centers:
			var delta := (at - Vault.pixel(vault.centers[id])).abs()
			if delta.x < 228 and delta.y < 169:
				walk_to(vault.centers[id])
				return
	super(event)
