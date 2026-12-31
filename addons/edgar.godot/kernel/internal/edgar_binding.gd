# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

@tool
extends RefCounted

const ID := &"gdscript"
const Factory := preload("generator_factory.gd")


static func factory() -> Callable:
	return Factory.from_script("res://addons/edgar.godot/kernel/internal/edgar_gdscript_generator.gd")
