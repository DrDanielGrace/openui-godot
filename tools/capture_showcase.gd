extends SceneTree

## Captures rendered PNG screenshots of the running demo into assets/.
## Requires a real display (windowed run) — headless has no GPU framebuffer:
##   Godot --path . --script res://tools/capture_showcase.gd

var main
var shots_done = 0
const DIR := "res://assets"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var scene = load("res://demo/main.tscn")
	main = scene.instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	var f := Engine.get_process_frames()
	match f:
		150:  # let preset 1 finish streaming + world settle
			_snap("showcase_hangar")
		152:
			main._apply_surface_mode(1)
			main.world.on_world_command("SetAlertMode", {"mode": "red"})
			main.world.on_world_command("SetThrusters", {"power": 100})
		300:
			_snap("showcase_holo_alert")
		302:
			main._apply_surface_mode(0)
			main._launch_preset(2)
			main.inspector.visible = true
		600:
			_snap("showcase_charts")
			return true  # quit
	return false


func _snap(name: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(DIR) + "/" + name + ".png"
	var err := img.save_png(path)
	prints("capture", name, "->", path, "err=", err,
		"size=", img.get_size())
	shots_done += 1
