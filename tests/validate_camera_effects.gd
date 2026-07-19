extends SceneTree
## Validates that camera_effects.gd loads and its methods exist,
## and that all modified scripts compile without errors.

func _init() -> void:
	print("=== Camera Effects Validation ===")

	# 1. Load camera_effects.gd
	var fx_script: GDScript = load("res://scripts/camera_effects.gd")
	assert(fx_script != null, "camera_effects.gd should load")
	print("  [OK] camera_effects.gd loads")

	# 2. Check methods exist on a temporary instance
	# We need a Camera2D parent for the script to work. Create a quick scene.
	var cam := Camera2D.new()
	cam.name = "GameCamera"
	cam.position = Vector2(640, 360)

	var fx := Node.new()
	fx.name = "CameraEffects"
	fx.set_script(fx_script)
	cam.add_child(fx)

	# Add to tree so _ready fires
	get_root().add_child(cam)

	# Verify methods
	assert(fx.has_method("shake"), "should have shake method")
	assert(fx.has_method("hit_stop"), "should have hit_stop method")
	assert(fx.has_method("zoom_pulse"), "should have zoom_pulse method")
	print("  [OK] shake, hit_stop, zoom_pulse methods exist")

	# 3. Verify destructible_object.gd loads
	var dest_script: GDScript = load("res://scripts/destructible_object.gd")
	assert(dest_script != null, "destructible_object.gd should load")
	print("  [OK] destructible_object.gd loads")

	# 4. Verify ability_system.gd loads
	var ability_script: GDScript = load("res://scripts/ability_system.gd")
	assert(ability_script != null, "ability_system.gd should load")
	print("  [OK] ability_system.gd loads")

	# 5. Verify furniture scripts load
	for s in ["couch", "table", "lamp"]:
		var fscript: GDScript = load("res://scripts/furniture/%s.gd" % s)
		assert(fscript != null, "%s.gd should load" % s)
		print("  [OK] furniture/%s.gd loads" % s)

	# 6. Verify scene files contain CameraEffects
	var scenes_to_check := ["physics_test.tscn", "house_level.tscn"]
	for scn_name in scenes_to_check:
		var scn: PackedScene = load("res://scenes/%s" % scn_name)
		assert(scn != null, "%s should load" % scn_name)
		var instance := scn.instantiate()
		var found_cam: bool = false
		var found_fx: bool = false
		for child in instance.get_children():
			if child.name == "GameCamera" and child is Camera2D:
				found_cam = true
				for gc in child.get_children():
					if gc.name == "CameraEffects":
						found_fx = true
						assert(gc.has_method("shake"), "CameraEffects should have shake in %s" % scn_name)
		assert(found_cam, "GameCamera should exist in %s" % scn_name)
		assert(found_fx, "CameraEffects should be child of GameCamera in %s" % scn_name)
		instance.free()
		print("  [OK] %s has GameCamera > CameraEffects" % scn_name)

	print("\n=== All checks passed! ===")
	quit(0)
