extends Node2D
## Main scene entry point — loads and launches the physics test scene.

func _ready() -> void:
	print("Doggonit v0.1.0 — Main scene loaded")
	print("Launching physics test scene...")
	# Defer scene change to avoid "busy" error during _ready
	call_deferred("_launch_test_scene")


func _launch_test_scene() -> void:
	var test_scene: PackedScene = load("res://scenes/physics_test.tscn")
	if test_scene:
		get_tree().change_scene_to_packed(test_scene)
	else:
		push_error("Could not load physics_test.tscn")
