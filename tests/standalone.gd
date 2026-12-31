# SPDX-FileCopyrightText: 2026 RickyYCheng
# SPDX-License-Identifier: MIT

extends SceneTree
## Exercise actual installations, each with its own empty Godot cache.
## godot --headless --script res://tests/standalone.gd

const PLUGIN := "addons/edgar.godot"
const KERNEL := PLUGIN + "/kernel/"
const BRIDGE := KERNEL + "internal/edgar_gdscript_generator.gd"
const CHECKS := "tests/kernel_contract/"
const STARTUP := "tests/integration/startup"
const EDITOR := "addons/edgar_editor_contract"
const MODES := ["minimal", "plugin", "gdscript", "empty", "absent", "incompatible", "recording"]

var _runs := 0
var _failures := 0


func _initialize() -> void:
	var modes := OS.get_cmdline_user_args()
	if modes.is_empty():
		modes = PackedStringArray(MODES)
	for mode in modes:
		if mode not in MODES:
			printerr("Unknown installation: ", mode)
			quit(2)
			return
		_test_installation(mode)
	print("Standalone: %d installations, %d processes, %d failures" % [modes.size(), _runs, _failures])
	quit(0 if _runs > 0 and _failures == 0 else 1)


func _test_installation(mode: String) -> void:
	print("Checking installation: ", mode)
	# Directory lifetime covers all processes, including editor restarts.
	var host := DirAccess.create_temp("edgar-" + mode)
	if not host or not _prepare(host.get_current_dir(), mode):
		_failures += 1
		printerr("Could not prepare ", mode)
		return
	var path := host.get_current_dir()
	if not _run(path, ["--import"], "DONE"):
		return
	if mode == "minimal":
		_run(path, ["res://" + STARTUP + "/main.tscn", "--quit-after", "600"], "Startup graph PASS")
		return
	if mode == "plugin":
		_run(path, ["--script", "res://host.gd", "--quit-after", "1200"], "GDScript host: [1-9][0-9]* checks, 0 failures")
		for pass_name in ["write", "reopen"]:
			_run(path, ["--editor", "--quit-after", "600", "--", pass_name],
					"Editor contract %s checks=[1-9][0-9]* failures=0" % pass_name)
		_run(path, ["--script", "res://" + EDITOR + "/verify.gd"], "Generation PASS: editor_hint=false")
	if mode in ["plugin", "gdscript"]:
		var args := PackedStringArray(["--script", "res://game.gd", "--quit-after", "1200"])
		if mode == "plugin":
			args.append_array(["--", "plugin"])
		_run(path, args, "GDScript Game: [1-9][0-9]* checks, 0 failures", true)
		_run(path, ["--script", "res://gdscript_identity.gd"], "GD identity .*: [1-9][0-9]* checks, 0 failures")
	else:
		_run(path, ["--script", "res://run.gd", "--", mode],
				"API contract \\(%s\\): [1-9][0-9]* checks, 0 failures" % mode, true)


func _prepare(path: String, mode: String) -> bool:
	var config := FileAccess.get_file_as_string("res://" + CHECKS + "project.godot.in")
	if mode == "minimal":
		config += '\n[editor_plugins]\n\nenabled=PackedStringArray("res://%s/plugin.cfg")\n' % PLUGIN
	elif mode == "plugin":
		config += '\n[editor_plugins]\n\nenabled=PackedStringArray("res://%s/plugin.cfg", "res://%s/plugin.cfg")\n' % [PLUGIN, EDITOR]
	var project := FileAccess.open(path.path_join("project.godot"), FileAccess.WRITE)
	if not project or not project.store_string(config):
		return false
	project.close()
	if mode == "minimal":
		return _copy(path, PLUGIN) and _copy(path, STARTUP)
	for file in ["room.tscn", "inherited_room.tscn", "recording_proxy.gd", "game.gd", "run.gd"]:
		if not _copy(path, CHECKS + file, file):
			return false
	if mode in ["gdscript", "plugin"] and not _copy(path, CHECKS + "gdscript_identity.gd", "gdscript_identity.gd"):
		return false
	if mode == "plugin":
		return _copy(path, PLUGIN) and _copy(path, "examples") and _copy(path, CHECKS + "editor", EDITOR) \
			and _copy(path, CHECKS + "host.gd", "host.gd")
	for script in ["edgar_godot.gd", "edgar_godot_generator.gd", "internal/edgar_binding.gd", "internal/scene_metadata.gd"]:
		if not _copy(path, KERNEL + script):
			return false
	match mode:
		"gdscript":
			return _copy(path, BRIDGE) and _copy(path, KERNEL + "edgar.gdscript")
		"absent":
			return _copy(path, BRIDGE)
		"incompatible":
			return _copy(path, CHECKS + "recording_proxy.gd", BRIDGE)
		"recording":
			return _copy(path, CHECKS + "recording_generator.gd", BRIDGE)
	return mode == "empty"


func _copy(host: String, source: String, destination := "") -> bool:
	if destination.is_empty():
		destination = source
	var src := "res://" + source
	var dst := host.path_join(destination)
	if DirAccess.dir_exists_absolute(src):
		var folder := DirAccess.open(src)
		if not folder or DirAccess.make_dir_recursive_absolute(dst) != OK:
			return false
		for name in folder.get_directories() + folder.get_files():
			if name == "edgar.aot" or name.ends_with(".cs") or name.ends_with(".cs.uid"):
				continue
			if folder.is_link(name) or not _copy(host, source.path_join(name), destination.path_join(name)):
				return false
		return true
	return DirAccess.make_dir_recursive_absolute(dst.get_base_dir()) == OK and DirAccess.copy_absolute(src, dst) == OK


func _run(path: String, arguments: PackedStringArray, required: String, rejection_cases := false) -> bool:
	var args := PackedStringArray(["--headless", "--path", path])
	args.append_array(arguments)
	var output := []
	var code := OS.execute(OS.get_executable_path(), args, output, true, false)
	_runs += 1
	var log := "\n".join(output)
	var complete := RegEx.create_from_string(required).search(log) != null
	var ok := code == 0 and complete
	for line in log.split("\n"):
		if line.contains("ERROR:") and not (rejection_cases and line.begins_with("ERROR: Edgar:")):
			ok = false
		if line.contains("FAIL:") or line.contains("leaked at exit"):
			ok = false
	if not ok:
		_failures += 1
		printerr("Failed ", arguments, " exit=", code, " marker=", complete, "\n", log.right(4000))
	return ok
