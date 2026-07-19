extends "res://scripts/destructible_object.gd"
## Couch — Heavy, multi-phase destructible furniture.
##
## Phase 0: Intact — high mass (25), full collision, dark brown frame + lighter cushions.
## Phase 1: Cushions shift — visual wobble, cushion sprites offset from frame.
## Phase 2: Cushions pop — 2-3 small cushion RigidBody2Ds fly off in impact direction.
## Phase 3: Frame collapses — frame breaks into 3-4 debris pieces, all scatter.
## Phase 4: Debris state — leftover pieces are lightweight trip hazards.

var _frame_sprite: Sprite2D = null
var _cushion_sprites: Array[Sprite2D] = []
var _cushions_popped: bool = false
var _frame_collapsed: bool = false

# Cushion offset tracking for Phase 1 wobble
var _cushion_offset: Vector2 = Vector2.ZERO
var _wobble_active: bool = false
var _wobble_intensity: float = 0.0


func initialize(config: Dictionary) -> void:
	super.initialize(config)
	_create_visuals(config)


func _create_visuals(config: Dictionary) -> void:
	var dims: Dictionary = config.get("dimensions", {"width": 150, "height": 60})
	var w: float = float(dims.get("width", 150.0))
	var h: float = float(dims.get("height", 60.0))
	var cushion_h: float = h * 0.35

	# ── Frame (dark brown, full size) ──
	_frame_sprite = Sprite2D.new()
	_frame_sprite.name = "Frame"
	var frame_img: Image = Image.create(int(w), int(h), false, Image.FORMAT_RGBA8)
	frame_img.fill(Color(0.35, 0.18, 0.05))  # dark brown
	_frame_sprite.texture = ImageTexture.create_from_image(frame_img)
	add_child(_frame_sprite, true)

	# ── Cushions (lighter brown, sitting on top of frame) ──
	var cushion_colors: Array = [
		Color(0.82, 0.60, 0.35),  # tan
		Color(0.78, 0.55, 0.30),  # warm brown
		Color(0.85, 0.62, 0.38),  # light tan
	]
	var cushion_count: int = 3
	var cushion_w: float = w / float(cushion_count) - 4.0

	for i: int in range(cushion_count):
		var cushion := Sprite2D.new()
		cushion.name = "Cushion%d" % i
		var c_img: Image = Image.create(int(cushion_w), int(cushion_h), false, Image.FORMAT_RGBA8)
		c_img.fill(cushion_colors[i])
		cushion.texture = ImageTexture.create_from_image(c_img)
		cushion.position = Vector2(
			-w / 2.0 + cushion_w / 2.0 + float(i) * (cushion_w + 4.0),
			-h / 2.0 + cushion_h / 2.0
		)
		add_child(cushion, true)
		_cushion_sprites.append(cushion)

	# ── Collision shape (frame-sized) ──
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(w, h)
	shape.shape = rect
	add_child(shape, true)


func _compute_angle_factor(_force: float, local_angle: float) -> float:
	# Couch: hits from above (onto cushions) pop cushions more easily.
	# Hits from the side hit the frame — less cushion damage, more structural.
	var from_above: float = absf(sin(local_angle))  # 1.0 when hitting straight down/up
	var from_side: float = absf(cos(local_angle))   # 1.0 when hitting from the side

	# Above hits: high damage to cushions (early phases), less to frame
	# Side hits: more even damage spread
	return lerpf(0.5, 1.8, from_above * 0.6 + from_side * 0.4)


func _advance_phase(new_phase: int) -> void:
	if new_phase <= phase:
		return

	var old_phase: int = phase

	match new_phase:
		1:
			_phase_cushions_shift()
		2:
			_phase_cushions_pop()
		3:
			_phase_frame_collapse()

	super._advance_phase(new_phase)


func _process(_delta: float) -> void:
	if not _wobble_active:
		return
	# Animate cushion wobble in Phase 1
	_wobble_intensity = maxf(_wobble_intensity - _delta * 3.0, 0.0)
	if _wobble_intensity < 0.01:
		_wobble_active = false
		for c: Sprite2D in _cushion_sprites:
			if is_instance_valid(c):
				c.position += _cushion_offset
		_cushion_offset = Vector2.ZERO
		return

	var wobble_x: float = sin(Time.get_ticks_msec() * 0.02) * _wobble_intensity * 5.0
	var wobble_y: float = cos(Time.get_ticks_msec() * 0.025) * _wobble_intensity * 3.0
	for c: Sprite2D in _cushion_sprites:
		if is_instance_valid(c):
			c.position = c.position - _cushion_offset + Vector2(wobble_x, wobble_y)

	_cushion_offset = Vector2(wobble_x, wobble_y)


func _phase_cushions_shift() -> void:
	# Start wobble animation on cushions
	_wobble_active = true
	_wobble_intensity = 1.0
	_cushion_offset = Vector2.ZERO


func _phase_cushions_pop() -> void:
	if _cushions_popped:
		return
	_cushions_popped = true
	_wobble_active = false

	# Spawn cushion RigidBody2Ds flying in impact direction
	var cushion_mass: float = 1.5
	for c: Sprite2D in _cushion_sprites:
		if not is_instance_valid(c):
			continue
		var global_pos: Vector2 = c.global_position
		c.queue_free()

		var piece := RigidBody2D.new()
		piece.position = global_pos
		piece.mass = cushion_mass
		piece.linear_damp = 0.8
		piece.angular_damp = 1.5

		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(30, 14)
		shape.shape = rect
		piece.add_child(shape, true)

		var sprite := Sprite2D.new()
		var img: Image = Image.create(30, 14, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.82, 0.60, 0.35))
		sprite.texture = ImageTexture.create_from_image(img)
		piece.add_child(sprite, true)

		get_parent().add_child(piece)

		var scatter_speed: float = randf_range(150.0, 350.0)
		var scatter_angle: float = _last_impact_direction.angle() + randf_range(-0.6, 0.6)
		piece.linear_velocity = Vector2.RIGHT.rotated(scatter_angle) * scatter_speed
		piece.angular_velocity = randf_range(-8.0, 8.0)

	_cushion_sprites.clear()


func _phase_frame_collapse() -> void:
	if _frame_collapsed:
		return
	_frame_collapsed = true

	# Hide the frame sprite
	if is_instance_valid(_frame_sprite):
		_frame_sprite.hide()

	# Spawn 3-4 frame debris pieces in a cluster
	var frame_debris_config: Dictionary = {
		"count": 4,
		"mass_range": [0.8, 2.5],
		"size_range": [18, 30],
		"colors": ["#5C2E0A", "#4A2508", "#3D1E06", "#6B3410"],
		"speed_range": [120.0, 350.0],
	}
	var saved_debris: Dictionary = debris_config
	debris_config = frame_debris_config
	_spawn_debris_cluster(global_position, _last_impact_direction)
	debris_config = saved_debris
