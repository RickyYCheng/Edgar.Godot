@tool
extends EditorPlugin
## Test-only entry. Avoid referencing project classes until the initial scan is complete.

func _process(_delta: float) -> void:
	if EditorInterface.get_resource_filesystem().is_scanning():
		return
	var pending := [&"EdgarGodotGenerator", &"EdgarRenderer2D", &"EdgarGodot"]
	for entry in ProjectSettings.get_global_class_list():
		pending.erase(StringName(entry["class"]))
	if not pending.is_empty():
		return
	set_process(false)
	var runner := load("res://addons/edgar_editor_contract/verify.gd") as GDScript
	if not Engine.is_editor_hint() or not runner or not runner.call(&"check"):
		push_error("FAIL: editor generation contract")
