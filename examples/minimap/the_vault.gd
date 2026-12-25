# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends "../shared/dungeon/dungeon.gd"
## The floor plan and the painted dungeon stay in view together.

func _framing(snap := false) -> void:
	margins.overview = not close
	super(snap)
