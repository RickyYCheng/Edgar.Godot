# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/platformer/platformer.gd"
## The camera is an observer of the simulation. Following an enemy or
## zooming out cannot accidentally keep any part of the level loaded.

const Ink := preload("../shared/ink.gd")
const Room := preload("streamed_room.gd")
const Beetle := preload("beetle.gd")
const ROOM := preload("streamed_room.tscn")
const BEETLE := preload("beetle.tscn")

@onready var readout: Node2D = $HUD/Readout

var rooms: Array[Room] = []
var beetles: Array[Beetle] = []
var _watch := -1
var _intro := true


func _ready() -> void:
	overview = true
	readout.draw.connect(_draw_rooms)
	super()
	hud.hints.assign(["AD RUN", "SPACE JUMP", "WS CLIMB", "F FOLLOW", "M MAP", "G SEED"])


func _present_terrain() -> void:
	for group in [$Rooms, $Patrols]:
		for node in group.get_children():
			group.remove_child(node)
			node.queue_free()
	rooms.clear()
	beetles.clear()
	_watch = -1
	# The two disabled template layers supply tile data. Only the streamed
	# payloads enter the rendering and physics servers.
	var relics := $Relics.get_children()
	var offset: Vector2i = edgar_renderer.cell_offset()
	var joints: Array[Vector2i] = []
	for data in edgar_renderer.layout.rooms:
		var area := EdgarRoomTransform2D.bounds(data.outline, data.position + Vector2(offset))
		# Each side describes the same connection. Take the right edge once.
		for door in data.doors:
			var lip := Vector2(door.door_line.from).max(door.door_line.to)
			var joint := Vector2i(data.position + lip) + offset
			if joint.x == area.end.x:
				joints.append(joint)
		var room := ROOM.instantiate() as Room
		room.name = data.room
		$Rooms.add_child(room)
		var items := Node2D.new()
		items.visible = false
		$Relics.add_child(items)
		for relic: Node2D in relics:
			if area.has_point(Vector2i((relic.position / TILE).floor())):
				relic.reparent(items, false)
		room.build(area, edgar_renderer, terrain, $Details, spawn, items)
		rooms.append(room)
	rooms.sort_custom(func(a, b): return a.area.position.x < b.area.position.x)
	joints.sort()
	for i in joints.size():
		var bug := BEETLE.instantiate() as Beetle
		$Patrols.add_child(bug)
		bug.place(joints[i], terrain, 1 if i % 2 == 0 else -1)
		beetles.append(bug)
	_refresh_rooms()


func _refresh_rooms(delta := 0.0) -> void:
	var players := PackedVector2Array([player.global_position])
	var bodies := players.duplicate()
	for bug in beetles:
		bodies.append(bug.global_position)
	for room in rooms:
		room.refresh(players, bodies, delta)


func drive(delta: float, axis: Vector2, jump: bool, held: bool) -> void:
	if (_intro or _watch >= 0) and (axis != Vector2.ZERO or jump):
		_intro = false
		_watch = -1
		overview = false
	_refresh_rooms(delta)
	for bug in beetles:
		bug.walk(delta)
	super(delta, axis, jump, held)


func _unhandled_input(event: InputEvent) -> void:
	if not hud.menu and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F:
			_intro = false
			_watch += 1
			if _watch >= beetles.size():
				_watch = -1
			overview = false
			return
		if event.keycode == KEY_M:
			_intro = false
			_watch = -1
	super(event)


func _process(delta: float) -> void:
	super(delta)
	readout.visible = not hud.menu and not hud.won
	if not readout.visible:
		return
	var caption := "MOVE TO PLAY    F TO FOLLOW A BEETLE" if overview else "WICK    PLAYER VIEW"
	if _watch >= 0:
		caption = "BEETLE %d    MOVE TO RETURN TO WICK" % (_watch + 1)
	if hud.status != caption:
		hud.status = caption
		hud.queue_redraw()
	readout.queue_redraw()


func _frame(weight: float) -> void:
	if _watch < 0 or overview:
		super(weight)
		return
	camera.zoom = camera.zoom.lerp(Vector2.ONE * 0.88, weight)
	camera.position = camera.position.lerp(beetles[_watch].position + Vector2(0, -117), weight)
	sky.scroll = camera.position.x * 0.07


func _draw_rooms() -> void:
	for i in rooms.size():
		var room := rooms[i]
		var art := room.scenery.is_loaded()
		var physical := room.solids.is_loaded()
		var color := Ink.GOLD if art else (Ink.MINT if physical else Ink.FAINT)
		var state := "FULL" if art else ("COLLISION ONLY" if physical else "UNLOADED")
		var x := 530.0 + 192.0 * i
		var title := String(room.name).to_upper()
		Ink.write(readout, title, Vector2(x, 23), 15, Ink.INK, 0.5, 0.57)
		Ink.write(readout, title, Vector2(x, 23), 15, Ink.BONE, 0.5, 0.2)
		Ink.write(readout, state, Vector2(x, 53), 11, Ink.INK, 0.5, 0.58)
		Ink.write(readout, state, Vector2(x, 53), 11, color, 0.5)
		readout.draw_line(Vector2(x - 80, 46), Vector2(x + 80, 44), color, 2.5, true)
	var view := get_global_transform_with_canvas()
	for i in beetles.size():
		var bug := beetles[i]
		var at := view * bug.doorway
		var start := at - Vector2(0, 120 if overview else 215)
		var end := at + Vector2(0, 100 if overview else 125)
		readout.draw_dashed_line(start, end, Color(Ink.INK, 0.7), 4, 9)
		readout.draw_dashed_line(start, end, Color(Ink.BONE, 0.76), 1.5, 9)
		if overview:
			var p := view * bug.position - Vector2(0, 47)
			Ink.dot(readout, p, 14, Ink.INK)
			Ink.dot(readout, p, 11, Ink.GOLD)
			Ink.write(readout, str(i + 1), p - Vector2(0, 6), 12, Ink.INK, 0.5, 0.23)
