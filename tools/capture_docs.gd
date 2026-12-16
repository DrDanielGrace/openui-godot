extends SceneTree

## Captures the 4 documentation screenshots into docs/screenshots/:
##   1_planet_midnight  — preset 1, midnight theme, dual view
##   2_planet_paper     — preset 1, warm archival paper theme
##   3_charts_svg       — preset 3, charts + SVG/Scatter/Flashcard showcase
##   4_shop_hud         — preset 2, RPG merchant HUD
##   Godot --path . --script res://tools/capture_docs.gd   (windowed)

var main
const DIR := "res://docs/screenshots"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var scene = load("res://demo/main.tscn")
	main = scene.instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	var f := Engine.get_process_frames()
	match f:
		150:
			_snap("1_planet_midnight")
		152:
			main._cycle_theme(Button.new())  # midnight -> paper
		300:
			_snap("2_planet_paper")
		302:
			main._cycle_theme(Button.new())  # paper -> emerald
			main._cycle_theme(Button.new())  # emerald -> midnight
			main._launch_preset(2)
		1000:
			_snap("3_charts_svg")
		1002:
			main._launch_preset(1)
		1400:
			_snap("4_shop_hud")
			return true
	return false


func _snap(name: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(DIR) + "/" + name + ".png"
	var err := img.save_png(path)
	prints("capture", name, "->", path, "err=", err, "size=", img.get_size())
