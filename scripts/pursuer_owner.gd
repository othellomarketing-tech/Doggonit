extends CharacterBody2D
class_name PursuerOwner
## PursuerOwner — AI-driven Owner that chases the dog, corrals, and reacts to hazards.
##
## Movement:
##   - Predicts where the dog is heading and moves to cut off (100px ahead).
##   - Speed: 250 px/s (slower than Bulldog's 350, faster than Chihuahua walking).
##   - Smooth acceleration matching the dog controller style.
##   - Wall avoidance via forward raycasts + lateral steering.
##
## Hazard reactions:
##   - Spark zones (collision layer 4): slow to 40% speed, steer away.
##   - Slippery floors (collision layer 2): 15% chance/sec to slip (0.5s stun),
##     wobbling velocity, leash disabled during slip.
##
## Debris reactions:
##   - If a RigidBody2D debris piece overlaps the line to the dog, add lateral
##     offset to the movement target to path around it.
##
## Leash casting:
##   - Sets pursuer_position on the sibling LeashController each frame.
##   - The leash controller's existing state machine handles the rest.
##   - Disables leash casting while slipping.

# ── Movement params ────────────────────────────────────────────────────────────

const MOVE_SPEED: float = 250.0
const ACCELERATION: float = 600.0
const FRICTION: float = 0.4
const PREDICTION_DISTANCE: float = 100.0  ## How far ahead of the dog to target

# ── Hazard params ──────────────────────────────────────────────────────────────

const HAZARD_SPEED_MULT: float = 0.4      ## Speed multiplier when in spark zone
const SLIP_CHANCE_PER_SEC: float = 0.15   ## 15% chance per second on slippery floor
const SLIP_DURATION: float = 0.5          ## Stun duration when slipping

# ── Debris avoidance ───────────────────────────────────────────────────────────

const DEBRIS_LATERAL_OFFSET: float = 80.0  ## Lateral offset when debris blocks path

# ── Leash params ───────────────────────────────────────────────────────────────

const LEASH_RANGE: float = 400.0  ## Max distance at which leash can be cast

# ── Visual ─────────────────────────────────────────────────────────────────────

const OWNER_COLOR: Color = Color(0.3, 0.4, 0.65, 1.0)  ## Blue-gray
const OWNER_SIZE: Vector2 = Vector2(30, 50)

# ── References ─────────────────────────────────────────────────────────────────

var _dog: CharacterBody2D = null
var _leash: Node2D = null
var _sprite: Sprite2D = null
var _floor_detector: Area2D = null
var _hazard_detector: Area2D = null

# ── State ──────────────────────────────────────────────────────────────────────

var _is_slipping: bool = false
var _slip_timer: float = 0.0
var _slip_roll_timer: float = 0.0
var _slip_wobble_phase: float = 0.0
var _in_hazard: bool = false
var _current_surface_factor: float = 1.0

# ── Raycast for debris / wall avoidance ────────────────────────────────────────

var _space_state: PhysicsDirectSpaceState2D = null
var _forward_rays: Array[RayCast2D] = []


func _ready() -> void:
	# Find dog sibling
	_dog = get_node_or_null("../Dog") as CharacterBody2D
	if _dog == null:
		push_error("PursuerOwner: Dog node not found as sibling")

	# Find leash controller sibling
	_leash = get_node_or_null("../LeashController") as Node2D
	if _leash == null:
		push_error("PursuerOwner: LeashController node not found as sibling")

	# ── Collision shape ──────────────────────────────────────────────────────
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = OWNER_SIZE
	shape.shape = rect
	add_child(shape, true)

	# ── Visual (colored rectangle) ───────────────────────────────────────────
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite"
	var img: Image = Image.create(int(OWNER_SIZE.x), int(OWNER_SIZE.y), false, Image.FORMAT_RGBA8)
	img.fill(OWNER_COLOR)
	_sprite.texture = ImageTexture.create_from_image(img)
	add_child(_sprite, true)

	# ── Floor detector (detects FloorZones on collision layer 2) ─────────────
	_floor_detector = Area2D.new()
	_floor_detector.name = "FloorDetector"
	_floor_detector.collision_layer = 0
	_floor_detector.collision_mask = 2  # layer 2 — floor zones
	var fd_shape := CollisionShape2D.new()
	var fd_rect := RectangleShape2D.new()
	fd_rect.size = OWNER_SIZE + Vector2(8, 8)
	fd_shape.shape = fd_rect
	_floor_detector.add_child(fd_shape, true)
	add_child(_floor_detector, true)

	# ── Hazard detector (detects spark zones on collision layer 4) ───────────
	_hazard_detector = Area2D.new()
	_hazard_detector.name = "HazardDetector"
	_hazard_detector.collision_layer = 0
	_hazard_detector.collision_mask = 4  # layer 4 — hazards
	var hd_shape := CollisionShape2D.new()
	var hd_circle := CircleShape2D.new()
	hd_circle.radius = 35.0
	hd_shape.shape = hd_circle
	_hazard_detector.add_child(hd_shape, true)
	add_child(_hazard_detector, true)

	# ── Forward raycasts for wall avoidance ──────────────────────────────────
	_create_wall_avoidance_rays()

	print("PursuerOwner: Initialized at ", global_position)


func _create_wall_avoidance_rays() -> void:
	# Create 3 forward-facing raycasts at angles: straight, ±30°
	var angles: Array[float] = [0.0, deg_to_rad(30.0), deg_to_rad(-30.0)]
	var ray_length: float = 60.0

	for ang: float in angles:
		var ray := RayCast2D.new()
		ray.target_position = Vector2.RIGHT.rotated(ang) * ray_length
		ray.collision_mask = 1  # layer 1 — walls / static
		ray.collide_with_areas = false
		ray.enabled = false  # we'll force-update manually
		add_child(ray)
		_forward_rays.append(ray)


func _physics_process(delta: float) -> void:
	if _dog == null:
		return

	_space_state = get_world_2d().direct_space_state

	# ── Update surface detection ─────────────────────────────────────────────
	_update_surface_factor()
	_update_hazard_detection()

	# ── Slip state ───────────────────────────────────────────────────────────
	if _is_slipping:
		_process_slip(delta)
		_move_and_update_leash()
		return

	# Check for slip on slippery surface
	_check_slip_trigger(delta)

	# ── Compute movement target ──────────────────────────────────────────────
	var target: Vector2 = _compute_movement_target()
	var to_target: Vector2 = target - global_position

	# ── Debris avoidance ─────────────────────────────────────────────────────
	to_target = _apply_debris_avoidance(to_target)

	# ── Wall avoidance ───────────────────────────────────────────────────────
	to_target = _apply_wall_avoidance(to_target)

	# ── Apply movement ───────────────────────────────────────────────────────
	var effective_speed: float = MOVE_SPEED
	if _in_hazard:
		effective_speed *= HAZARD_SPEED_MULT

	var dir: Vector2 = to_target.normalized() if to_target.length() > 0.01 else Vector2.ZERO
	var target_vel: Vector2 = dir * effective_speed

	velocity = velocity.move_toward(target_vel, ACCELERATION * delta)
	velocity = velocity.move_toward(Vector2.ZERO, FRICTION * effective_speed * delta * 0.1)

	_move_and_update_leash()

	# ── Face movement direction ──────────────────────────────────────────────
	_update_facing()


func _process_slip(delta: float) -> void:
	_slip_timer -= delta
	if _slip_timer <= 0.0:
		_is_slipping = false
		if is_instance_valid(_sprite):
			_sprite.rotation = 0.0
		return

	_slip_wobble_phase += delta * 20.0
	var wobble: float = sin(_slip_wobble_phase) * delta * 12.0
	velocity = velocity.rotated(wobble)
	# Slow deceleration during slip
	velocity = velocity.move_toward(Vector2.ZERO, FRICTION * MOVE_SPEED * delta * 0.2)

	# Animate sprite wobble
	if is_instance_valid(_sprite):
		_sprite.rotation = sin(_slip_wobble_phase * 1.5) * 0.15
		# Flash color to indicate stun
		_sprite.modulate = Color(1.0, 0.7, 0.7, 1.0)
	else:
		pass


func _check_slip_trigger(delta: float) -> void:
	if _current_surface_factor > 0.15:
		_slip_roll_timer = 0.0
		return

	_slip_roll_timer += delta
	if _slip_roll_timer < 1.0:
		return
	_slip_roll_timer -= 1.0

	if randf() < SLIP_CHANCE_PER_SEC:
		_is_slipping = true
		_slip_timer = SLIP_DURATION
		_slip_wobble_phase = 0.0
		print("PursuerOwner: Slipped on slippery surface!")


func _compute_movement_target() -> Vector2:
	# Predict where the dog is heading
	var dog_pos: Vector2 = _dog.global_position
	var dog_vel: Vector2 = Vector2.ZERO

	# Get dog's velocity if available
	if _dog.get("velocity") != null:
		dog_vel = _dog.velocity

	if dog_vel.length() > 10.0:
		# Predict ahead in movement direction
		var pred_dir: Vector2 = dog_vel.normalized()
		return dog_pos + pred_dir * PREDICTION_DISTANCE
	else:
		# Dog is stationary — just move toward dog
		return dog_pos


func _apply_debris_avoidance(direction: Vector2) -> Vector2:
	if _space_state == null or direction.length() < 1.0:
		return direction

	var from: Vector2 = global_position
	var to: Vector2 = _dog.global_position

	var query := PhysicsRayQueryParameters2D.create(from, to)
	query.exclude = [self, _dog]
	query.collision_mask = 1  # layer 1 — includes RigidBody2D and StaticBody2D
	query.collide_with_areas = false

	var result: Dictionary = _space_state.intersect_ray(query)
	if result.is_empty():
		return direction

	var collider: Node = result.get("collider")
	if collider is RigidBody2D:
		# Debris between owner and dog — add lateral offset
		var right: Vector2 = Vector2(direction.y, -direction.x).normalized()
		# Pick lateral direction based on position hash for consistency
		var lateral_sign: float = 1.0 if hash(collider.get_instance_id()) % 2 == 0 else -1.0
		return (direction + right * lateral_sign * DEBRIS_LATERAL_OFFSET)

	# If it's a StaticBody2D (wall), don't modify — wall avoidance handles it
	return direction


func _apply_wall_avoidance(direction: Vector2) -> Vector2:
	if direction.length() < 1.0:
		return direction

	# Orient rays toward movement direction
	var move_angle: float = direction.angle()

	# Update ray directions
	for i: int in range(_forward_rays.size()):
		var ray: RayCast2D = _forward_rays[i]
		var ray_angle: float
		match i:
			0: ray_angle = 0.0
			1: ray_angle = deg_to_rad(30.0)
			2: ray_angle = deg_to_rad(-30.0)
		ray.target_position = Vector2.RIGHT.rotated(move_angle + ray_angle) * 60.0

	# Force update rays
	var avoidance: Vector2 = Vector2.ZERO
	for ray: RayCast2D in _forward_rays:
		ray.force_raycast_update()
		if ray.is_colliding():
			# Steer away from collision normal
			var normal: Vector2 = ray.get_collision_normal()
			avoidance += normal * (60.0 - ray.target_position.length())  # stronger closer

	if avoidance.length() > 0.01:
		return (direction + avoidance).normalized() * direction.length()

	return direction


func _update_surface_factor() -> void:
	if _floor_detector == null:
		_current_surface_factor = 1.0
		return

	var areas: Array[Area2D] = _floor_detector.get_overlapping_areas()
	var best_factor: float = 1.0

	for area: Area2D in areas:
		var st: String = str(area.get_meta("surface_type", ""))
		match st:
			"slippery":
				best_factor = minf(best_factor, 0.1)
			"carpet":
				best_factor = maxf(best_factor, 0.8)
			"default":
				best_factor = 0.5

	_current_surface_factor = best_factor


func _update_hazard_detection() -> void:
	if _hazard_detector == null:
		_in_hazard = false
		return

	var areas: Array[Area2D] = _hazard_detector.get_overlapping_areas()
	_in_hazard = false

	for area: Area2D in areas:
		if area.has_meta("hazard_type"):
			_in_hazard = true
			break


func _move_and_update_leash() -> void:
	# Apply surface friction to velocity
	move_and_slide()

	# Update leash controller with our position
	if _leash != null:
		_leash.set("pursuer_position", global_position)
		# Tell leash controller whether we can cast (disabled during slip)
		if _leash.get("pursuer_can_cast") != null:
			_leash.set("pursuer_can_cast", not _is_slipping)


func _update_facing() -> void:
	if _sprite == null:
		return

	# Face toward movement direction
	if velocity.length() > 10.0:
		var angle: float = velocity.angle()
		_sprite.rotation = angle
		# Owner is taller than wide — show which way they face
	else:
		# Face toward dog when stationary
		if _dog != null:
			var to_dog: Vector2 = _dog.global_position - global_position
			if to_dog.length() > 1.0:
				_sprite.rotation = to_dog.angle()

	# Reset modulate when not slipping
	if not _is_slipping and _sprite.modulate != Color.WHITE:
		_sprite.modulate = _sprite.modulate.lerp(Color.WHITE, 0.15)
