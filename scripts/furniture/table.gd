extends "res://scripts/destructible_object.gd"
## Table — Multi-phase destructible furniture that tilts, loses legs, and flips.
##
## Phase 0: Intact — wide, thin RigidBody2D (tabletop on legs).
## Phase 1: Legs weaken — visual shake on impact.
## Phase 2: Leg breaks — one leg becomes a separate RigidBody2D, table tilts.
## Phase 3: Collapse — table top flips and slides, can pin/stun anything underneath.

var _top_sprite: Sprite2D = null
var _leg_sprites: Array[Sprite2D] = []
var _leg_broken: bool = false
var _has_collapsed: bool = false
var _shake_intensity: float = 0.0
var _shake_active: bool = false


func initialize(config: Dictionary) -> void:
	super.initialize(config)
	_create_visuals(config)


func _create_visuals(config: Dictionary) -> void:
	var dims: Dictionary = config.get("dimensions", {"width": 120, "height": 16})
	var w: float = float(dims.get("width", 120.0))
	var top_h: float = float(dims.get("height", 16.0))
	var leg_h: float = 40.0
	var leg_w: float = 12.0

	# ── Table top (wide, thin, brown) ──
	_top_sprite = Sprite2D.new()
	_top_sprite.name = "Top"
	var top_img: Image = Image.create(int(w), int(top_h), false, Image.FORMAT_RGBA8)
	top_img.fill(Color(0.55, 0.35, 0.15))  # medium brown
	_top_sprite.texture = ImageTexture.create_from_image(top_img)
	_top_sprite.position = Vector2(0, -leg_h / 2.0)
	add_child(_top_sprite, true)

	# ── Legs (two dark rectangles below the top) ──
	var leg_positions: Array = [
		Vector2(-w / 3.0, leg_h / 2.0),
		Vector2(w / 3.0, leg_h / 2.0),
	]
	for i: int in range(2):
		var leg := Sprite2D.new()
		leg.name = "Leg%d" % i
		var leg_img: Image = Image.create(int(leg_w), int(leg_h), false, Image.FORMAT_RGBA8)
		leg_img.fill(Color(0.3, 0.18, 0.08))  # dark brown
		leg.texture = ImageTexture.create_from_image(leg_img)
		leg.position = leg_positions[i]
		add_child(leg, true)
		_leg_sprites.append(leg)

	# ── Collision shape — covers full table including legs ──
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(w, top_h + leg_h)
	shape.shape = rect
	shape.position = Vector2(0, 0)
	add_child(shape, true)


func _compute_angle_factor(_force: float, local_angle: float) -> float:
	# Table: hits from below/side are more damaging to legs (shear force).
	# Hits from above just push the table down.
	var from_side: float = absf(cos(local_angle))  # 1.0 = horizontal/side hit
	var from_below: float = maxf(-sin(local_angle), 0.0)  # 1.0 = hit from directly below

	# Side and below hits do extra leg damage
	return lerpf(0.3, 2.0, from_side * 0.7 + from_below * 0.3)


func _advance_phase(new_phase: int) -> void:
	if new_phase <= phase:
		return

	match new_phase:
		1:
			_phase_legs_weaken()
		2:
			_phase_leg_breaks()
		3:
			_phase_collapse()

	super._advance_phase(new_phase)


func _process(delta: float) -> void:
	if _shake_active and _shake_intensity > 0.01:
		_shake_intensity = maxf(_shake_intensity - delta * 4.0, 0.0)
		var shake_x: float = sin(Time.get_ticks_msec() * 0.04) * _shake_intensity * 3.0
		var shake_y: float = cos(Time.get_ticks_msec() * 0.05) * _shake_intensity * 2.0
		if is_instance_valid(_top_sprite):
			_top_sprite.position.x = shake_x
			_top_sprite.position.y = -20.0 + shake_y
		if _shake_intensity < 0.01:
			_shake_active = false
			if is_instance_valid(_top_sprite):
				_top_sprite.position.x = 0.0
				_top_sprite.position.y = -20.0


func _phase_legs_weaken() -> void:
	_shake_active = true
	_shake_intensity = 1.0


func _phase_leg_breaks() -> void:
	if _leg_broken:
		return
	_leg_broken = true
	_shake_active = false

	# Pop one leg off as a separate RigidBody2D
	if _leg_sprites.size() > 0 and is_instance_valid(_leg_sprites[0]):
		var leg: Sprite2D = _leg_sprites[0]
		var global_pos: Vector2 = leg.global_position
		leg.queue_free()
		_leg_sprites.remove_at(0)

		var leg_piece := RigidBody2D.new()
		leg_piece.position = global_pos + Vector2(randf_range(-5, 5), randf_range(-5, 5))
		leg_piece.mass = 1.0
		leg_piece.linear_damp = 0.6
		leg_piece.angular_damp = 1.5

		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(10, 35)
		shape.shape = rect
		leg_piece.add_child(shape, true)

		var sprite := Sprite2D.new()
		var img: Image = Image.create(10, 35, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.3, 0.18, 0.08))
		sprite.texture = ImageTexture.create_from_image(img)
		leg_piece.add_child(sprite, true)

		get_parent().add_child(leg_piece)

		var scatter_speed: float = randf_range(100.0, 250.0)
		var dir: Vector2 = _last_impact_direction.rotated(randf_range(-0.4, 0.4))
		leg_piece.linear_velocity = dir * scatter_speed
		leg_piece.angular_velocity = randf_range(-4.0, 4.0)

	# Apply a tilt to the table body — it's now unstable on one leg
	angular_velocity += randf_range(-8.0, 8.0)
	# Shift center of mass slightly
	center_of_mass = Vector2(20.0, 0.0)


func _phase_collapse() -> void:
	if _has_collapsed:
		return
	_has_collapsed = true

	# Hide remaining visuals
	if is_instance_valid(_top_sprite):
		_top_sprite.hide()
	for leg: Sprite2D in _leg_sprites:
		if is_instance_valid(leg):
			leg.hide()

	# Flip the table top with strong angular impulse
	angular_velocity += randf_range(-25.0, 25.0)
	var flip_impulse: Vector2 = _last_impact_direction * 400.0
	apply_central_impulse(flip_impulse)

	# Spawn debris from remaining leg
	if _leg_sprites.size() > 0 and is_instance_valid(_leg_sprites[0]):
		var leg: Sprite2D = _leg_sprites[0]
		var global_pos: Vector2 = leg.global_position
		leg.queue_free()

		var piece := RigidBody2D.new()
		piece.position = global_pos
		piece.mass = 0.8
		piece.linear_damp = 0.5
		piece.angular_damp = 1.5
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(10, 35)
		shape.shape = rect
		piece.add_child(shape, true)
		var sprite := Sprite2D.new()
		var img: Image = Image.create(10, 35, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.3, 0.18, 0.08))
		sprite.texture = ImageTexture.create_from_image(img)
		piece.add_child(sprite, true)
		get_parent().add_child(piece)
		piece.linear_velocity = _last_impact_direction * randf_range(150.0, 300.0)
		piece.angular_velocity = randf_range(-6.0, 6.0)

	_leg_sprites.clear()

	# Spawn table top as debris
	var top_debris_config: Dictionary = {
		"count": 3,
		"mass_range": [1.0, 3.0],
		"size_range": [20, 35],
		"colors": ["#8B6914", "#7A5C10", "#6B4F0E"],
		"speed_range": [100.0, 300.0],
	}
	var saved: Dictionary = debris_config
	debris_config = top_debris_config
	_spawn_debris_cluster(global_position, _last_impact_direction)
	debris_config = saved
