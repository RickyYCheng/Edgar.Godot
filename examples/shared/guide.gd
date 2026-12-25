# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends Control

signal example_requested(page: int)

const Ink := preload("ink.gd")
const BOOK := preload("art/notebook.svg")
const PENNANT := preload("art/pennant.svg")
const LOGO := preload("art/wordmark.svg")
const EMPTY_KEY := preload("art/empty_key.svg")
const KEY := preload("art/key.svg")
const SCENES := [
	"res://examples/minimap/the_vault.tscn",
	"res://examples/fog_of_war/lantern_light.tscn",
	"res://examples/streaming/room_by_room.tscn",
	"res://examples/physics_streaming/the_belfry.tscn",
	"res://examples/random_graph/secret_passages.tscn",
	"res://examples/scene_rooms/the_old_mine.tscn",
	"res://examples/multiplayer/two_wicks.tscn",
]
const TITLES := ["THE VAULT", "LANTERN LIGHT", "ROOM BY ROOM", "THE BELFRY",
	"SECRET PASSAGES", "THE OLD MINE", "TWO WICKS"]
const TOPICS := ["DUNGEON + MINIMAP", "FOG OF WAR", "ROOM STREAMING", "PHYSICS STREAMING",
	"RANDOM GRAPH", "SCENE PLATFORMER", "CO-OP REPLICATION"]
const NOTES := ["CLICK A ROOM ON THE MINIMAP TO WALK THERE.", "WALLS BLOCK SIGHT. EXPLORED TILES STAY DIM.",
	"DASHED ROOMS ARE UNLOADED. PRESS T TO TUNE.", "PRESS F TO FOLLOW A BEETLE ACROSS ROOMS.",
	"G CHANGES THE LINKS. L MOVES THE SAME ROOMS.", "V FOLDS THE EXPLORATION CHART AWAY.",
	"H TO HOST. J TO JOIN A LOCAL HOST. C TO LEAVE."]

@export var shade_edges := true
@export var victory := "VAULT OPEN!"

var page := 0
var map_seed := 0
var seed_label := ""
var count := 0
var total := 3
var won := false:
	set(value):
		if won == value:
			return
		won = value
		_arrival = 0.0
		set_process(won)
		queue_redraw()
var restart_hint := "G   NEW SEED"
var menu := false
var hints: Array[String] = []
var detail := ""
var status := ""
var _arrival := 0.0
var _cursor := 0
var _available: Array[int] = []
var _wash := GradientTexture2D.new()


static func available_pages() -> Array[int]:
	var pages: Array[int] = []
	for index in SCENES.size():
		if ResourceLoader.exists(SCENES[index]):
			pages.append(index)
	return pages


func _ready() -> void:
	# Only the menu needs a page number. The scene owns its gameplay.
	if owner:
		page = maxi(0, SCENES.find(owner.scene_file_path))
	_available = available_pages()
	set_process_input(_available.size() > 1)
	set_process(won)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color("19141cdb"), Color("19141c00")])
	_wash.gradient = fade
	_wash.width = 8
	_wash.height = 96
	_wash.fill_to = Vector2.DOWN


func _process(delta: float) -> void:
	_arrival = minf(1.0, _arrival + delta * 3.2)
	if _arrival >= 1.0:
		set_process(false)
	queue_redraw()


func _can_browse() -> bool:
	# A demo embedded in another game must never replace that game's scene.
	return _available.size() > 1 and (example_requested.has_connections() \
			or (owner != null and owner == get_tree().current_scene))


func _input(event: InputEvent) -> void:
	if not _can_browse():
		return
	var selection := -1
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB, KEY_ESCAPE:
				menu = not menu
				_cursor = maxi(0, _available.find(page))
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
				selection = event.keycode - KEY_1
				if not _available.has(selection):
					return
			KEY_UP, KEY_DOWN:
				if not menu:
					return
				_cursor = posmod(_cursor + (1 if event.keycode == KEY_DOWN else -1), _available.size())
			KEY_ENTER, KEY_KP_ENTER:
				if not menu:
					return
				selection = _available[_cursor]
			_:
				return
	elif menu and event is InputEventMouse:
		var p: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		var row := floori((p.y - 171) / 57.0)
		if row >= 0 and row < _available.size() and absf(p.x - 640) < 350:
			_cursor = row
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				selection = _available[_cursor]
	else:
		return
	# Changing the scene immediately detaches this Control from its viewport.
	get_viewport().set_input_as_handled()
	if selection >= 0:
		menu = false
		if selection != page:
			if example_requested.has_connections():
				example_requested.emit(selection)
			else:
				# F6 runs the scene on its own without the project host.
				get_tree().change_scene_to_file(SCENES[selection])
			return
	queue_redraw()


func _draw() -> void:
	if menu:
		_book()
		return
	if shade_edges:
		draw_texture_rect(_wash, Rect2(0, 0, 1280, 117), false)
		draw_texture_rect(_wash, Rect2(0, 611, 1280, -109), false)
	Ink.stamp(self, LOGO, Vector2(96, 50), 63)
	Ink.write(self, TITLES[page], Vector2(188, 32), 21, Ink.BONE, 0, 0.21)
	Ink.write(self, seed_label if seed_label else "SEED " + str(map_seed), Vector2(189, 64), 10, Ink.FAINT)
	if not detail.is_empty():
		Ink.write(self, detail, Vector2(704, 36), 15, Ink.INK, 0.5, 0.55)
		Ink.write(self, detail, Vector2(704, 36), 15, Ink.MINT, 0.5)
	for i in total:
		var p := Vector2(1228 - 49 * (total - 1 - i), 50)
		if i < count:
			Ink.stamp(self, KEY, p + Vector2(0, -2), 43, sin(i) * 0.14)
		else:
			Ink.stamp(self, EMPTY_KEY, p, 38, sin(i) * 0.14)
	_hints()
	if won:
		_victory()


func _victory() -> void:
	var drop := float(Tween.interpolate_value(-146.0, 146.0, _arrival, 1.0, Tween.TRANS_BACK, Tween.EASE_OUT))
	var center := Vector2(640, 346 + drop)
	Ink.stamp(self, PENNANT, center, 163)
	Ink.write(self, victory, center - Vector2(0, 42), 39, Ink.GOLD, 0.5, 0.214)
	Ink.write(self, restart_hint, center + Vector2(0, 47), 18, Ink.INK, 0.5, 0.55)
	Ink.write(self, restart_hint, center + Vector2(0, 47), 18, Ink.BONE, 0.5)


func _hints() -> void:
	var items := hints.duplicate()
	if won:
		items = ["M MAP"]
	if _can_browse():
		items.append("TAB EXAMPLES")
	var length := 0.0
	var height := 13.5
	for item: String in items:
		length += Ink.width(item, height)
	var gap := minf(62.0, (1200.0 - length) / maxi(1, items.size() - 1))
	var x := (1280.0 - length - gap * (items.size() - 1)) * 0.5
	if not status.is_empty():
		Ink.write(self, status, Vector2(640, 634), 12, Ink.INK, 0.5, 0.55)
		Ink.write(self, status, Vector2(640, 634), 12, Ink.MINT, 0.5)
	for item: String in items:
		var key := item.get_slice(" ", 0)
		var action := item.trim_prefix(key + " ")
		Ink.write(self, key, Vector2(x, 676), height, Ink.INK, 0, 0.5)
		Ink.write(self, key, Vector2(x, 676), height, Ink.GOLD, 0, 0.2)
		var pos := Vector2(x + Ink.width(key, height) + 1.01 * height, 676)
		Ink.write(self, action, pos, height, Ink.INK, 0, 0.5)
		Ink.write(self, action, pos, height, Ink.BONE)
		x += Ink.width(item, height) + gap


func _book() -> void:
	draw_rect(Rect2(0, 0, 1280, 720), Color("1c1920e6"))
	Ink.stamp(self, BOOK, Vector2(640, 360), 640)
	Ink.write(self, "FIELD NOTES", Vector2(640, 96), 34, Ink.INK, 0.5, 0.22)
	for row in _available.size():
		var i := _available[row]
		var top := 190.0 + row * 57
		var color := Color("a93d2c") if row == _cursor else Ink.INK
		if row == _cursor:
			Ink.star(self, Vector2(319, top + 10), 11, color)
			draw_line(Vector2(336, top + 33), Vector2(936, top + 29), Color("c06137"), 2, true)
		Ink.write(self, str(i + 1), Vector2(343, top), 17, color)
		Ink.write(self, TITLES[i], Vector2(387, top), 17, color, 0, 0.195)
		Ink.write(self, TOPICS[i], Vector2(949, top + 2), 13, color, 1)
	Ink.write(self, NOTES[_available[_cursor]], Vector2(640, 593), 12, Ink.INK, 0.5)
