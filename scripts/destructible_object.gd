extends RigidBody2D
## DestructibleObject — Base class for all breakable furniture in Doggonit.
## NOTE: No class_name — referenced via file path extends in headless builds.
##
## Objects break non-linearly through multiple phases based on impact speed,
## angle, and force. NOT a simple health-bar system — angle of attack matters.
##
## Subclasses override _advance_phase() to define furniture-specific break behavior.
## Chain reactions are handled via body_entered signal and contact monitoring.

## Current remaining durability (decreases with damage).
var current_durability: float = 200.0

## Maximum durability (set from JSON config via initialize()).
var max_durability: float = 200.0

## Current destruction phase (0 = intact).
var phase: int = 0

## Durability thresholds as fractions of max (e.g. [0.75, 0.5, 0.25, 0.0]).
## Phase N triggers when current_durability/max_durability drops below threshold[N].
var phase_thresholds: Array[float] = [0.75, 0.5, 0.25, 0.0]

## Minimum impact force magnitude to register any damage at all.
var min_impact_force: float = 50.0

## Debris configuration loaded from JSON.
var debris_config: Dictionary = {}

## Furniture type identifier (e.g. "couch", "table", "lamp").
var furniture_type: String = "generic"

## Has this object been fully destroyed (final phase reached)?
var is_destroyed: bool = false

## Direction of the last meaningful impact — used for debris scatter direction.
var _last_impact_direction: Vector2 = Vector2.UP

## Track collision cooldown frame to prevent duplicate processing within same step.
var _last_impact_frame: int = -1

## Whether the object is currently undergoing an _advance_phase call (reentrancy guard).
var _advancing: bool = false

# ── Signals ────────────────────────────────────────────────────────────────────

## Emitted when the object transitions to a new destruction phase.
signal phase_changed(new_phase: int, old_phase: int)

## Emitted when the object reaches its final phase and is fully destroyed.
signal destroyed()


# ── Lifecycle ───────────────────────────────────────────────────────────────────

func _ready() -> void:
    # Enable contact monitoring so we detect chain reactions (debris hitting us).
    contact_monitor = true
    max_contacts_reported = 4
    if not body_entered.is_connected(_on_body_entered):
        body_entered.connect(_on_body_entered)


## Initialize this destructible from a furniture JSON config dictionary.
## Call this right after instantiation, before adding to the scene tree.
func initialize(config: Dictionary) -> void:
    max_durability = float(config.get("durability", 200.0))
    current_durability = max_durability
    phase_thresholds.assign(config.get("phase_thresholds", [0.75, 0.5, 0.25, 0.0]))
    min_impact_force = float(config.get("min_impact_force", 50.0))
    mass = float(config.get("mass", 10.0))
    debris_config = config.get("debris", {})
    furniture_type = str(config.get("type", "generic"))


# ── Impact / Damage ────────────────────────────────────────────────────────────

## Called when this object is struck by a dog, debris, or another destructible.
## @param force: float — magnitude of impact force
## @param angle: float — world-space direction of impact in radians
## @param source_mass: float — mass of the impacting body
func _on_impact(force: float, angle: float, source_mass: float) -> void:
    if is_destroyed or _advancing:
        return

    if force < min_impact_force:
        return

    _last_impact_direction = Vector2.RIGHT.rotated(angle)

    # Compute angle factor: head-on hits do more damage than glancing blows.
    var impact_dir: Vector2 = _last_impact_direction
    var local_angle: float = impact_dir.angle_to(transform.y)  # relative to object's up
    var angle_factor: float = _compute_angle_factor(force, local_angle)

    # Durability per phase transition — how much durability each phase "costs".
    var phases_count: int = maxi(phase_thresholds.size(), 1)
    var durability_per_phase: float = max_durability / float(phases_count)

    # Core damage formula
    var damage: float = force * source_mass * angle_factor / maxf(durability_per_phase, 1.0)

    current_durability -= damage
    current_durability = maxf(current_durability, 0.0)

    # Check for phase advancement
    _check_phase_advance()


## Override in subclasses for furniture-specific angle behavior.
## Default: head-on impacts do up to 1.5× damage; glancing blows as low as 0.4×.
func _compute_angle_factor(_force: float, local_angle: float) -> float:
    var head_on: float = absf(cos(local_angle))
    return lerpf(0.4, 1.5, head_on)


# ── Phase System ───────────────────────────────────────────────────────────────

## Checks durability thresholds and triggers phase transitions.
func _check_phase_advance() -> void:
    if is_destroyed or _advancing:
        return

    var durability_ratio: float = current_durability / maxf(max_durability, 1.0)

    # Check each threshold beyond current phase. We may skip phases if damage is high.
    for i: int in range(phase + 1, phase_thresholds.size()):
        if durability_ratio <= phase_thresholds[i]:
            _advance_phase(i)


## Transition to a specific phase. Override in subclasses for furniture behavior.
## The base implementation handles cleanup at the final phase.
func _advance_phase(new_phase: int) -> void:
    if new_phase <= phase or _advancing:
        return

    _advancing = true
    var old_phase: int = phase
    phase = new_phase
    phase_changed.emit(new_phase, old_phase)

    # ── Camera effects ──────────────────────────────────────────────────────────
    var cam: Camera2D = get_viewport().get_camera_2d()
    if cam:
        # Heavy furniture (couch, table) triggers brief hit-stop on any phase change
        if furniture_type in ["couch", "table"]:
            if cam.has_method("hit_stop"):
                cam.hit_stop(0.05)

        # Phase 2+ triggers screen shake (subclasses may override intensity)
        if new_phase >= 2:
            if cam.has_method("shake"):
                cam.shake(4.0, 0.15)

    # Final phase: mark destroyed and apply debris-state physics
    if new_phase >= phase_thresholds.size() - 1:
        is_destroyed = true
        destroyed.emit()
        # Post-destruction: lightweight debris behavior
        mass = maxf(mass * 0.35, 0.5)
        linear_damp = 1.5
        angular_damp = 3.0

    _advancing = false


# ── Chain Reactions ────────────────────────────────────────────────────────────

## Detects when another body collides with this destructible.
## Handles both: debris hitting furniture AND furniture hitting furniture.
func _on_body_entered(body: Node) -> void:
    if body == self or _advancing:
        return

    # Prevent duplicate processing within the same physics frame
    var current_frame: int = Engine.get_physics_frames()
    if current_frame == _last_impact_frame:
        return
    _last_impact_frame = current_frame

    # We only care about RigidBody2D impacts (debris, other furniture, etc.).
    # CharacterBody2D impacts (dog) are handled by dog_controller._apply_knockback().
    if not (body is RigidBody2D):
        return

    var other: RigidBody2D = body as RigidBody2D

    # Compute relative velocity
    var rel_vel: Vector2 = other.linear_velocity - linear_velocity
    var rel_speed: float = rel_vel.length()

    # Minimum relative speed threshold — prevents resting contacts from causing damage
    if rel_speed < 40.0:
        return

    var impact_force: float = rel_speed * other.mass * 0.5
    var impact_angle: float = rel_vel.angle()

    _on_impact(impact_force, impact_angle, other.mass)


# ── Debris Spawning Helpers ────────────────────────────────────────────────────

## Spawns a single piece of debris as a RigidBody2D at the given position.
## Debris is NOT itself a DestructibleObject — keeps chain reactions manageable.
func _spawn_debris_piece(pos: Vector2, size: float, piece_mass: float, color: Color,
        velocity_dir: Vector2, speed_range: Vector2) -> RigidBody2D:
    var debris := RigidBody2D.new()
    debris.position = pos
    debris.mass = piece_mass
    debris.linear_damp = 1.0
    debris.angular_damp = 2.0

    # Collision shape
    var shape := CollisionShape2D.new()
    var rect := RectangleShape2D.new()
    rect.size = Vector2(size, size)
    shape.shape = rect
    debris.add_child(shape, true)

    # Visual
    var sprite := Sprite2D.new()
    var img: Image = Image.create(int(size), int(size), false, Image.FORMAT_RGBA8)
    img.fill(color)
    sprite.texture = ImageTexture.create_from_image(img)
    debris.add_child(sprite, true)

    # Add to scene now so physics can process it
    var p: Node = get_parent()
    if p == null:
        push_error("DestructibleObject: Cannot spawn debris — no parent node")
        debris.queue_free()
        return debris
    p.add_child(debris)

    # Apply random scatter velocity
    var scatter_speed: float = randf_range(speed_range.x, speed_range.y)
    var scatter_angle: float = velocity_dir.angle() + randf_range(-0.5, 0.5)
    debris.linear_velocity = Vector2.RIGHT.rotated(scatter_angle) * scatter_speed
    debris.angular_velocity = randf_range(-5.0, 5.0)

    return debris


## Spawns multiple debris pieces from debris_config. Returns array of created RigidBody2Ds.
func _spawn_debris_cluster(center: Vector2, impact_dir: Vector2) -> Array[RigidBody2D]:
    var pieces: Array[RigidBody2D] = []
    var count: int = debris_config.get("count", 3)
    var mass_range: Array = debris_config.get("mass_range", [0.5, 2.0])
    var size_range: Array = debris_config.get("size_range", [10, 20])
    var colors: Array = debris_config.get("colors", ["#888888", "#666666"])
    var speed_range: Array = debris_config.get("speed_range", [100.0, 300.0])

    for i: int in range(count):
        var offset: Vector2 = Vector2(
            randf_range(-30.0, 30.0),
            randf_range(-30.0, 30.0)
        )
        var size: float = randf_range(float(size_range[0]), float(size_range[1]))
        var piece_mass: float = randf_range(float(mass_range[0]), float(mass_range[1]))
        var color_str: String = str(colors[i % colors.size()])
        var color: Color = Color(color_str)

        var debris := _spawn_debris_piece(
            center + offset,
            size, piece_mass, color,
            impact_dir,
            Vector2(float(speed_range[0]), float(speed_range[1]))
        )
        pieces.append(debris)

    return pieces
