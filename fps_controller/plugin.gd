tool
extends EditorPlugin

func _enter_tree():
	add_custom_type(
		"FPSController",
		"KinematicBody",
		preload("res://addons/fps_controller/fps_controller.gd"),
		preload("res://addons/fps_controller/icon.png")
	)

func _exit_tree():
	remove_custom_type("FPSController")
