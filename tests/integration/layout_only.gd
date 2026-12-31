# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends SceneTree
## Build a floor index and route room interest without any rendering,
## replication, generator, editor or template scripts installed.


func _initialize() -> void:
	var valid := _check()
	print("Layout only ", "PASS" if valid else "FAIL")
	quit(0 if valid else 1)


func _check() -> bool:
	var room := {
		"room": "entry",
		"position": Vector2i(-3, 2),
		"outline": [Vector2i.ZERO, Vector2i(3, 0), Vector2i(3, 2), Vector2i(0, 2)],
	}
	var grid := EdgarLayoutGrid.from_layout({"rooms": [room]})
	if not grid or grid.path(Vector2i(-3, 2), Vector2i(-1, 3)).size() != 4:
		return false
	var interest := EdgarRoomInterest.new()
	interest.set_observer_rooms(1, [grid.room_at(Vector2i(-3, 2))])
	interest.set_actor_rooms(&"guard", [grid.room_at(Vector2i(-1, 3))])
	return interest.is_visible(1, &"guard")
