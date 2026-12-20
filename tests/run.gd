extends SceneTree
## Run with --headless --script res://tests/run.gd after importing the project.
## Use the local runner directly to avoid the VestCLI static initializer cycle.

class ErrorLog extends Logger:
	var failed := false

	func _log_error(_function: String, _file: String, _line: int, _code: String,
			_rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != Logger.ERROR_TYPE_WARNING:
			failed = true


var errors := ErrorLog.new()


func _initialize() -> void:
	OS.add_logger(errors)
	Vest._register_scene_tree(self)
	_run.call_deferred()


func _run() -> void:
	var pattern := "res://tests/plugin/*.test.gd"
	var files := Vest.glob(pattern)
	var suite := await VestLocalRunner.new().run_glob(pattern, Vest.__.ONLY_DISABLED)
	print(TAPReporter.report(suite))
	var passed := _passed(suite)
	var complete := not files.is_empty() and suite.subsuites.size() == files.size()
	for child in suite.subsuites:
		complete = complete and child.size() > 0
	await process_frame
	var success := not errors.failed and complete and passed == suite.size()
	print("Vest: %d suites, %d/%d passed, result=%s" % [
		suite.subsuites.size(), passed, suite.size(), "PASS" if success else "FAIL"])
	quit(0 if success else 1)


func _passed(suite: VestResult.Suite) -> int:
	var count := 0
	for test in suite.cases:
		if test.status == VestResult.TEST_PASS:
			count += 1
	for child in suite.subsuites:
		count += _passed(child)
	return count
