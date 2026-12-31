# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

const ID := &"gdscript"


static func factory() -> Callable:
	return EdgarGodot._script_factory("res://addons/edgar.godot/kernel/internal/edgar_gdscript_generator.gd")
