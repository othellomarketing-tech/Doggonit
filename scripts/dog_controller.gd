extends CharacterBody2D
class_name DogController
## DogController — Player-controlled dog with breed-driven physics.
##
## Reads input from InputManager autoload and applies breed-specific movement.
## Features: momentum/acceleration, turn radius, dodge burst, surface friction,
## tripping at high-speed sharp turns, and knockback transfer to RigidBody2Ds.

## Current breed data reference (duck-typed from BreedManager.BreedData).
var breed: Variant = null

## Current movement direction from input.
var input_direction: Vector2 = Vector2.ZERO

## Current speed for display/debug.
var current_speed: float = 0.0

# ── Dodge state ──────────────────────────────────────────────────────────────
var _dodge_cooldown_remaining: float = 0.0
var _is_dodging: bool = false
var _dodge_timer: float = 0.0
var _dodge_direction: Vector2 = Vector2.ZERO
var _last_input_direction: Vector2 = Vector2.ZERO

# ── Tumble state ─────────────────────────────────────────────────────────────
var _is_tumbling: bool = false
var _tumble_timer: float = 0.0
var _tumble_wobble_phase: float = 0.0
var _trip_check_cooldown: float = 0.0  ## prevents back-to-back trips
const TUMBLE_DURATION: float = 0.4
const TUMBLE_TRIP_COOLDOWN: float = 0.6

# ── Surface friction ─────────────────────────────────────────────────────────
var _current_surface_factor: float = 1.0  ## multiplied with breed friction
var _surface_particle_timer: float = 0.0
const SLIPPERY_TRAIL_INTERVAL: float = 0.05

# ── References ───────────────────────────────────────────────────────────────
var _floor_detector: Area2D = null
var _sprite: Sprite2D = null
var _trail_parent: Node2D = null
var _ability_system: Node = null

# Track previous velocity angle for tumble detection
var _previous_velocity_angle: float = 0.0


func _ready() -> void:
    # Connect to InputManager via scene tree (avoids compile-time autoload dependency)
    var im: Node = get_node_or_null("/root/InputManager")
    if im and im.has_signal("input_changed"):
        im.input_changed.connect(_on_input_changed)

    # Cache child references
    _floor_detector = get_node_or_null("FloorDetector") as Area2D
    _sprite = get_node_or_null("Sprite") as Sprite2D
    _trail_parent = get_node_or_null("Trails") as Node2D
    _ability_system = get_node_or_null("AbilitySystem")

    # Default to bulldog
    if breed == null:
        initialize("bulldog")


## Initialize with a specific breed by ID.
func initialize(breed_id: String) -> void:
    var bm: Node = get_node_or_null("/root/BreedManager")
    if bm == null:
        push_error("DogController: BreedManager not found")
        return

    breed = bm.get_breed(breed_id)
    if breed == null:
        push_error("DogController: Unknown breed '%s'" % breed_id)

    # Reset dodge/tumble state on breed switch
    _is_dodging = false
    _dodge_timer = 0.0
    _dodge_cooldown_remaining = 0.0
    _is_tumbling = false
    _tumble_timer = 0.0
    _trip_check_cooldown = 0.0

    # Re-initialize ability system on breed switch
    if _ability_system and _ability_system.has_method("initialize"):
        _ability_system.initialize(self)


func _on_input_changed(move_vector: Vector2, _actions: Dictionary) -> void:
    input_direction = move_vector
    if move_vector.length() > 0.01:
        _last_input_direction = move_vector


## Returns the dodge cooldown remaining (0.0 = ready). Used by UI.
func get_dodge_cooldown_ratio() -> float:
    if breed == null:
        return 0.0
    var total: float = float(breed.dodge_cooldown)
    if total <= 0.0:
        return 0.0
    return clampf(_dodge_cooldown_remaining / total, 0.0, 1.0)


## Returns true if the dog is currently dodging.
func is_dodging() -> bool:
    return _is_dodging


## Returns true if the dog is currently tumbling.
func is_tumbling() -> bool:
    return _is_tumbling


func _physics_process(delta: float) -> void:
    if breed == null:
        return

    var max_spd: float = float(breed.max_speed)
    var accel: float = float(breed.acceleration)
    var turn_rad: float = float(breed.turn_radius)
    var fric: float = float(breed.friction)
    var knock_mult: float = float(breed.knockback_multiplier)
    var breed_mass: float = float(breed.mass)
    var dodge_force: float = float(breed.dodge_force)
    var dodge_dur: float = float(breed.dodge_duration)
    var dodge_cd: float = float(breed.dodge_cooldown)
    var stab: float = float(breed.stability)

    # ── Ability system processing ────────────────────────────────────────────────
    if _ability_system and _ability_system.has_method("_process_ability"):
        _ability_system._process_ability(delta)

    if Input.is_action_just_pressed("ability"):
        if _ability_system and _ability_system.has_method("trigger_ability"):
            _ability_system.trigger_ability()

    # ── Tick cooldowns ───────────────────────────────────────────────────────
    if _dodge_cooldown_remaining > 0.0:
        _dodge_cooldown_remaining -= delta

    if _trip_check_cooldown > 0.0:
        _trip_check_cooldown -= delta

    # ── Update surface friction factor ───────────────────────────────────────
    _update_surface_factor()

    # ── Bulldoze: full movement override ─────────────────────────────────────
    if _ability_system and _ability_system.is_active and _ability_system.active_ability_name == "bulldoze":
        velocity = _ability_system.bulldoze_direction * max_spd * 1.5
        current_speed = velocity.length()
        move_and_slide()
        _apply_knockback(knock_mult, breed_mass)
        _emit_surface_trail(delta)
        if _ability_system.has_method("_emit_zoomies_trail"):
            _ability_system._emit_zoomies_trail(delta)
        # Interrupt bulldoze on wall collision
        if get_slide_collision_count() > 0:
            if _ability_system.has_method("interrupt_ability"):
                _ability_system.interrupt_ability()
        return

    # ── Handle dodge input ───────────────────────────────────────────────────
    _check_dodge_input(dodge_force, dodge_dur, dodge_cd)

    # ── Dodge state: override velocity ───────────────────────────────────────
    if _is_dodging:
        _dodge_timer -= delta
        if _dodge_timer <= 0.0:
            _is_dodging = false
        else:
            # Dodge velocity with slight falloff
            var t: float = _dodge_timer / dodge_dur
            velocity = _dodge_direction * dodge_force * t
            # Allow slight steering during dodge
            if input_direction.length() > 0.01:
                var steer: float = clampf(delta * 500.0 * t, 0.0, 1.0)
                velocity = velocity.lerp(_dodge_direction.rotated(
                    wrapf(input_direction.angle() - _dodge_direction.angle(), -PI, PI) * steer
                ), steer * 0.3)
            current_speed = velocity.length()
            move_and_slide()
            _apply_knockback(knock_mult, breed_mass)
            _emit_surface_trail(delta)
            return

    # ── Tumble state: wobble with reduced control ────────────────────────────
    if _is_tumbling:
        _tumble_timer -= delta
        if _tumble_timer <= 0.0:
            _is_tumbling = false
            if _sprite:
                _sprite.rotation = 0.0
        else:
            _tumble_wobble_phase += delta * 25.0
            # Wobble the velocity direction
            var wobble: float = sin(_tumble_wobble_phase) * delta * 8.0
            velocity = velocity.rotated(wobble)
            # Reduced friction during tumble (keep sliding)
            velocity = velocity.move_toward(Vector2.ZERO, fric * _current_surface_factor * max_spd * delta * 0.3)
            # Limited control: player can influence recovery direction
            if input_direction.length() > 0.01:
                var recovery: float = 0.3  ## reduced control factor during tumble
                var steer: Vector2 = input_direction * accel * recovery * delta
                velocity += steer
            current_speed = velocity.length()
            _animate_tumble_sprite()
            move_and_slide()
            _apply_knockback(knock_mult, breed_mass)
            _emit_surface_trail(delta)
            return

    # ── Normal movement (with zoomies modifiers) ─────────────────────────────
    # Apply zoomies speed & acceleration multipliers
    if _ability_system:
        if _ability_system.has_method("get_speed_mult"):
            max_spd *= _ability_system.get_speed_mult()
        if _ability_system.has_method("get_accel_mult"):
            accel *= _ability_system.get_accel_mult()

    var effective_friction: float = fric * _current_surface_factor
    var target_vel: Vector2 = input_direction * max_spd

    if input_direction.length() > 0.01:
        # Smooth acceleration toward target
        velocity = velocity.move_toward(target_vel, accel * delta)

        # Turn radius limitation
        var cur_angle: float = velocity.angle()
        var tgt_angle: float = input_direction.angle()
        var diff: float = wrapf(tgt_angle - cur_angle, -PI, PI)
        var rate: float = PI * 60.0 / maxf(turn_rad, 1.0)
        var turn: float = clampf(diff, -rate * delta, rate * delta)
        velocity = velocity.rotated(turn)

        # ── Trip detection: sharp turn at high speed ─────────────────────────
        _check_trip(stab, max_spd, diff, turn)
    else:
        velocity = velocity.move_toward(Vector2.ZERO, effective_friction * max_spd * delta)

    # Apply zoomies wobble
    if _ability_system and _ability_system.has_method("get_wobble"):
        var zw: float = _ability_system.get_wobble(delta)
        if zw != 0.0:
            velocity = velocity.rotated(zw)

    _previous_velocity_angle = velocity.angle()
    current_speed = velocity.length()
    move_and_slide()

    # Knockback to RigidBody2D objects on collision
    _apply_knockback(knock_mult, breed_mass)

    # Trail particles on slippery surfaces
    _emit_surface_trail(delta)
    if _ability_system and _ability_system.has_method("_emit_zoomies_trail"):
        _ability_system._emit_zoomies_trail(delta)

    # ── Momentum scoring: award points when dog is above 80% max speed ─────────
    if breed != null:
        var max_spd_final: float = float(breed.max_speed)
        if _ability_system and _ability_system.has_method("get_speed_mult"):
            max_spd_final *= _ability_system.get_speed_mult()
        if current_speed > max_spd_final * 0.8:
            var sm: Node = get_node_or_null("/root/ScoreManager")
            if sm and sm.has_method("add_momentum_time"):
                sm.add_momentum_time(delta)


# ── Private helpers ──────────────────────────────────────────────────────────

func _check_dodge_input(force: float, duration: float, cooldown: float) -> void:
    var im: Node = get_node_or_null("/root/InputManager")
    if im == null:
        return
    if not im.is_action_just_pressed("dodge"):
        return
    if _dodge_cooldown_remaining > 0.0:
        return
    if _is_dodging:
        return
    if _is_tumbling:
        return  # can't dodge while tumbling

    # Determine dodge direction: current velocity direction, or last input direction if stationary
    if velocity.length() > 10.0:
        _dodge_direction = velocity.normalized()
    elif _last_input_direction.length() > 0.01:
        _dodge_direction = _last_input_direction.normalized()
    else:
        _dodge_direction = Vector2.RIGHT  # default facing right

    _is_dodging = true
    _dodge_timer = duration
    _dodge_cooldown_remaining = cooldown

    # Apply dodge cooldown multiplier from abilities (e.g. Nimble: 0.8x = 20% faster)
    var dodge_mult: float = 1.0
    if _ability_system and _ability_system.has_method("get_dodge_cooldown_mult"):
        dodge_mult = _ability_system.get_dodge_cooldown_mult()
    _dodge_cooldown_remaining *= dodge_mult

    # Visual feedback: briefly brighten the sprite
    if _sprite:
        _sprite.modulate = Color(1.5, 1.5, 1.5, 1.0)


func _check_trip(stability: float, max_spd: float, angle_diff: float, _turn_amount: float) -> void:
    if _trip_check_cooldown > 0.0:
        return
    if _is_tumbling:
        return
    if _is_dodging:
        return

    var speed_ratio: float = velocity.length() / maxf(max_spd, 1.0)
    if speed_ratio < 0.7:
        return

    # Check for >120° change between input direction and velocity direction
    var abs_diff: float = absf(angle_diff)
    if abs_diff < deg_to_rad(120.0):
        return

    # Stability check: lower stability = more likely to trip
    # Use deterministic threshold crossing rather than pure RNG for predictable feel,
    # but add a small random element to avoid 100% predictability
    var trip_chance: float = 1.0 - stability
    var roll: float = randf()
    if roll > trip_chance:
        return  # stable — no trip

    # Enter tumble
    _is_tumbling = true
    _tumble_timer = TUMBLE_DURATION
    _tumble_wobble_phase = 0.0
    _trip_check_cooldown = TUMBLE_TRIP_COOLDOWN

    # Initial tumble gives velocity a random nudge for chaotic feel
    velocity = velocity.rotated(randf_range(-0.3, 0.3))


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


func _emit_surface_trail(delta: float) -> void:
    if _current_surface_factor >= 0.2:
        _surface_particle_timer = 0.0
        return

    _surface_particle_timer += delta
    if _surface_particle_timer < SLIPPERY_TRAIL_INTERVAL:
        return
    _surface_particle_timer -= SLIPPERY_TRAIL_INTERVAL

    # Spawn a small fading trail particle
    if _trail_parent == null:
        _trail_parent = Node2D.new()
        _trail_parent.name = "Trails"
        add_child(_trail_parent)

    var particle: ColorRect = ColorRect.new()
    particle.size = Vector2(4, 4)
    particle.position = Vector2(-2, -2)  # center on dog
    particle.color = Color(0.6, 0.8, 1.0, 0.7)
    _trail_parent.add_child(particle)

    # Start a tween to fade and shrink
    var tween: Tween = create_tween()
    tween.tween_property(particle, "color:a", 0.0, 0.4)
    tween.parallel().tween_property(particle, "scale", Vector2(0.2, 0.2), 0.4)
    tween.tween_callback(particle.queue_free)


func _animate_tumble_sprite() -> void:
    if _sprite == null:
        return
    # Spin the sprite during tumble for visual feedback
    _sprite.rotation += _tumble_wobble_phase * 0.1


func _apply_knockback(knock_mult: float, breed_mass: float) -> void:
    var ability_knock_mult: float = 1.0
    if _ability_system and _ability_system.has_method("get_knockback_mult"):
        ability_knock_mult = _ability_system.get_knockback_mult()

    for i: int in range(get_slide_collision_count()):
        var col: KinematicCollision2D = get_slide_collision(i)
        var c: Node = col.get_collider()
        if c is RigidBody2D:
            var force: Vector2 = velocity * knock_mult * breed_mass * 0.5 * ability_knock_mult
            (c as RigidBody2D).apply_central_impulse(force)

            # If the object is a DestructibleObject, trigger its destruction system.
            # Use duck-typing (has_method) to avoid hard compile-time dependency.
            if c.has_method("_on_impact"):
                var impact_force: float = force.length()
                var impact_angle: float = force.angle()
                c._on_impact(impact_force, impact_angle, breed_mass)


## Resets visual state after dodge ends (called via deferred check or in process).
func _process(_delta: float) -> void:
    # Reset sprite modulate after dodge
    if not _is_dodging and _sprite and _sprite.modulate != Color.WHITE:
        _sprite.modulate = _sprite.modulate.lerp(Color.WHITE, 0.2)
