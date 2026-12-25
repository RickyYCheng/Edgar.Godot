# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/platformer/platformer.gd"
## This chart follows the climber even while it is folded away.

@onready var survey := $HUD/Survey

var _chart_open := true


func _ready() -> void:
	key_collected.connect(_mark_survey)
	super()
	hud.hints.insert(4, "V CHART")


func _present_terrain() -> void:
	$Dressing.build(edgar_renderer, terrain, true, spawn)
	$Masonry.read(terrain, true)
	survey.rebuild(terrain, edgar_renderer.ladders, bounds)
	survey.track(player.position - Vector2(0, 39))
	_mark_survey()


func _mark_survey() -> void:
	var marks := PackedVector2Array()
	for key in keys:
		if key.visible:
			marks.append(key.position)
	survey.mark(marks, gate.position)


func drive(delta: float, axis: Vector2, jump: bool, held: bool) -> void:
	super(delta, axis, jump, held)
	survey.track(player.position - Vector2(0, 39))


func _unhandled_input(event: InputEvent) -> void:
	if not hud.menu and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
		_chart_open = not _chart_open
	super(event)


func _process(delta: float) -> void:
	super(delta)
	survey.visible = _chart_open and not overview and not hud.menu
