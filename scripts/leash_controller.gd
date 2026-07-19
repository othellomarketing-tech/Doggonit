extends Node2D
class_name LeashController
## LeashController — Manages the full leash-capture lifecycle.
##
## State machine: IDLE → CASTING → CONNECTED → CAPTURING → CAPTURED
## The leash tip is a lightweight physics point with inertia that follows the dog.
## Tension builds when connected and the dog is slow; drops when the dog is fast,
## the leash snags on furniture, or walls block line-of-sight.

# ── State machine ──────────────────────────────────────────────────────────────

enum State {
    IDLE,       ## Leash retracted, no threat
    CASTING,    ## Pursuer throws leash toward dog (rapid extension)
    CONNECTED,  ## Leash tip reached dog, tension starts building
    CAPTURING,  ## Tension above threshold, screen effects ramp
    CAPTURED    ## Capture succeeded, level ends
}

var current_state: State = State.IDLE

# ── Positions ──────────────────────────────────────────────────────────────────

## Pursuer position — updated each frame by the Owner AI or fixed for MVP.
var pursuer_position: Vector2 = Vector2(640, 100)

## Whether the pursuer is currently able to cast the leash (e.g., false when slipping).
var pursuer_can_cast: bool = true

## The leash tip's current position — driven by physics.
var tip_position: Vector2 = Vector2(640, 100)

## The leash tip's velocity (for inertia/swing simulation).
var tip_velocity: Vector2 = Vector2.ZERO

# ── Physics params ─────────────────────────────────────────────────────────────

## How strongly the tip pulls toward the dog (higher = snappier).
var follow_strength: float = 4.0

## Swing momentum decay factor (0.0 = no swing, 1.0 = perpetual swing).
var swing_damping: float = 0.85

## Max swing offset (pixels) added to tip position.
var max_swing_amplitude: float = 30.0

## How fast the leash extends during CASTING state (px/sec).
var cast_speed: float = 800.0

## Maximum leash length before it breaks/releases.
var max_leash_length: float = 600.0

# ── Tension params ─────────────────────────────────────────────────────────────

## Current tension [0.0, 1.0].
var tension: float = 0.0

## Base capture rate (full tension per second at zero speed, no escape bonus).
var capture_rate: float = 0.15

## Speed ratio below which tension builds (0.0-1.0 of max speed).
const SLOW_THRESHOLD: float = 0.3

## Speed ratio above which tension decreases (0.0-1.0 of max speed).
const FAST_THRESHOLD: float = 0.7

## How fast tension drops when dog is fast or snagged.
var tension_decay_rate: float = 0.3

## Tension threshold to enter CAPTURING state.
const CAPTURING_THRESHOLD: float = 0.4

## Tension threshold for near-capture effects.
const NEAR_CAPTURE_THRESHOLD: float = 0.7

# ── Dog reference ──────────────────────────────────────────────────────────────

var _dog: CharacterBody2D = null

# ── Leash visual reference ─────────────────────────────────────────────────────

var _leash_line: Node2D = null

# ── Raycast for snag/block detection ───────────────────────────────────────────

var _space_state: PhysicsDirectSpaceState2D = null
var _snagged: bool = false
var _snag_point: Vector2 = Vector2.ZERO
var _blocked: bool = false

# ── Signals ────────────────────────────────────────────────────────────────────

signal tension_changed(new_tension: float)
signal state_changed(new_state: int)
signal captured()

# ── State change cooldowns ─────────────────────────────────────────────────────

var _cast_timer: float = 0.0
var _capture_delay: float = 0.0
const CAST_RESET_DELAY: float = 2.0  ## Wait 2s before re-casting after disconnection
const INITIAL_CAST_DELAY: float = 1.5  ## Wait 1.5s before first cast


func _ready() -> void:
    # Find the dog sibling
    _dog = get_node_or_null("../Dog") as CharacterBody2D
    if _dog == null:
        push_error("LeashController: Dog node not found as sibling")

    # Create the leash line visual as a child
    var leash_line_script: GDScript = load("res://scripts/leash_line.gd")
    _leash_line = Node2D.new()
    _leash_line.name = "LeashLine"
    _leash_line.set_script(leash_line_script)
    add_child(_leash_line)

    # Start in IDLE, begin initial cast delay
    current_state = State.IDLE
    tip_position = pursuer_position
    _capture_delay = INITIAL_CAST_DELAY

    print("LeashController: Initialized — state=IDLE, pursuer=", pursuer_position)


func _physics_process(delta: float) -> void:
    if _dog == null:
        _dog = get_node_or_null("../Dog") as CharacterBody2D
        if _dog == null:
            return

    _space_state = get_world_2d().direct_space_state

    match current_state:
        State.IDLE:
            _process_idle(delta)
        State.CASTING:
            _process_casting(delta)
        State.CONNECTED:
            _process_connected(delta)
        State.CAPTURING:
            _process_capturing(delta)
        State.CAPTURED:
            pass  # Static — waiting for level reset

    # Update leash line visual each frame
    _update_leash_visual()


func _process_idle(delta: float) -> void:
    # Tip stays retracted at pursuer
    tip_position = tip_position.lerp(pursuer_position, delta * 10.0)
    tip_velocity = Vector2.ZERO
    tension = maxf(tension - tension_decay_rate * delta, 0.0)

    _capture_delay -= delta
    if _capture_delay <= 0.0:
        # Only cast if within range, has line-of-sight, and pursuer can cast
        var dog_pos: Vector2 = _dog.global_position
        var dist_to_dog: float = (dog_pos - pursuer_position).length()

        if not pursuer_can_cast:
            # Pursuer is disabled (e.g., slipping) — reset delay, stay in IDLE
            _capture_delay = CAST_RESET_DELAY
            return

        if dist_to_dog > 400.0:
            return  # Too far — wait for pursuer to get closer

        if _check_los_blocked(pursuer_position, dog_pos):
            return  # Wall blocking — wait for clear shot

        # Begin casting toward the dog
        _change_state(State.CASTING)
        _cast_timer = 0.0


func _process_casting(delta: float) -> void:
    # Rapidly extend leash tip toward dog position
    var dog_pos: Vector2 = _dog.global_position
    var to_dog: Vector2 = dog_pos - tip_position
    var dist: float = to_dog.length()

    if dist < 50.0:
        # Tip reached dog — connect
        _change_state(State.CONNECTED)
        tip_velocity = Vector2.ZERO
        return

    # Move tip toward dog at cast speed
    var dir: Vector2 = to_dog.normalized()
    tip_position += dir * cast_speed * delta
    tip_velocity = dir * cast_speed

    # Also check if cast exceeded max length
    if (tip_position - pursuer_position).length() > max_leash_length:
        # Leash broke — reset
        _reset_to_idle()


func _process_connected(delta: float) -> void:
    var dog_pos: Vector2 = _dog.global_position

    # ── Check line-of-sight blocking (walls) ───────────────────────────────────
    _blocked = _check_los_blocked(pursuer_position, dog_pos)

    # ── Check snagging (furniture intersection) ────────────────────────────────
    _snagged = _check_snag(pursuer_position, dog_pos)

    # ── Update leash tip physics ───────────────────────────────────────────────
    # Tip follows dog with inertia
    var to_dog: Vector2 = dog_pos - tip_position
    var follow_force: Vector2 = to_dog * follow_strength

    # Apply leash_escape_bonus — reduces effective follow strength
    var escape_bonus: float = _get_leash_escape_bonus()
    var effective_follow: float = follow_strength * (1.0 - escape_bonus * 0.5)
    follow_force = to_dog * effective_follow

    # Swing momentum: tip velocity persists with damping
    tip_velocity += follow_force * delta
    tip_velocity *= swing_damping

    # Clamp swing amplitude
    var swing_offset: Vector2 = tip_velocity * delta
    if swing_offset.length() > max_swing_amplitude:
        swing_offset = swing_offset.normalized() * max_swing_amplitude

    tip_position += swing_offset

    # If snagged, clamp tip to snag point
    if _snagged:
        tip_position = _snag_point
        tip_velocity = Vector2.ZERO

    # If blocked, tip can't move past the blocking point
    if _blocked and not _snagged:
        # Clamp to pursuer position — leash effectively retracts
        tip_position = tip_position.move_toward(pursuer_position, 200.0 * delta)

    # Check if dog escaped too far
    var leash_length: float = (tip_position - pursuer_position).length()
    if leash_length > max_leash_length * 1.5:
        # Dog broke free
        _reset_to_idle()
        return

    # ── Update tension ─────────────────────────────────────────────────────────
    _update_tension(delta)

    # Check if tension crossed into CAPTURING
    if tension >= CAPTURING_THRESHOLD:
        _change_state(State.CAPTURING)


func _process_capturing(delta: float) -> void:
    var dog_pos: Vector2 = _dog.global_position

    # Continue same physics as CONNECTED
    _blocked = _check_los_blocked(pursuer_position, dog_pos)
    _snagged = _check_snag(pursuer_position, dog_pos)

    if not _snagged and not _blocked:
        var to_dog: Vector2 = dog_pos - tip_position
        var escape_bonus: float = _get_leash_escape_bonus()
        var effective_follow: float = follow_strength * (1.0 - escape_bonus * 0.5)
        tip_velocity += to_dog * effective_follow * delta
        tip_velocity *= swing_damping
        tip_position += tip_velocity * delta
    else:
        tip_velocity = Vector2.ZERO

    if _snagged:
        tip_position = _snag_point
    if _blocked:
        tip_position = tip_position.move_toward(pursuer_position, 200.0 * delta)

    # Update tension
    _update_tension(delta)

    # Check for full capture
    if tension >= 1.0:
        _change_state(State.CAPTURED)
        captured.emit()
    elif tension < CAPTURING_THRESHOLD:
        # Tension dropped — go back to connected
        _change_state(State.CONNECTED)

    var leash_length: float = (tip_position - pursuer_position).length()
    if leash_length > max_leash_length * 1.5:
        _reset_to_idle()


func _reset_to_idle() -> void:
    _change_state(State.IDLE)
    tip_velocity = Vector2.ZERO
    _snagged = false
    _blocked = false
    _capture_delay = CAST_RESET_DELAY
    tension = maxf(tension - 0.1, 0.0)


func _update_tension(delta: float) -> void:
    var dog_speed: float = _get_dog_speed()
    var max_spd: float = _get_dog_max_speed()
    var speed_ratio: float = dog_speed / maxf(max_spd, 1.0)
    var escape_bonus: float = _get_leash_escape_bonus()

    if _snagged or _blocked:
        # Tension drops when blocked or snagged
        tension = maxf(tension - tension_decay_rate * delta, 0.0)
    elif speed_ratio < SLOW_THRESHOLD:
        # Dog is slow — tension builds
        var rate: float = capture_rate * (1.0 - speed_ratio) * (1.0 - escape_bonus)
        tension = minf(tension + rate * delta, 1.0)
    elif speed_ratio > FAST_THRESHOLD:
        # Dog is fast — tension drops
        tension = maxf(tension - tension_decay_rate * delta, 0.0)
    else:
        # Dog at medium speed — slight decay
        tension = maxf(tension - tension_decay_rate * 0.3 * delta, 0.0)

    tension_changed.emit(tension)


func _get_dog_speed() -> float:
    if _dog and _dog.get("current_speed") != null:
        return float(_dog.get("current_speed"))
    return 0.0


func _get_dog_max_speed() -> float:
    if _dog and _dog.get("breed") != null:
        var breed = _dog.get("breed")
        if breed != null:
            return float(breed.get("max_speed"))
    return 400.0


func _get_leash_escape_bonus() -> float:
    if _dog and _dog.get("breed") != null:
        var breed = _dog.get("breed")
        if breed != null:
            return float(breed.get("leash_escape_bonus"))
    return 0.0


# ── Collision detection ────────────────────────────────────────────────────────


## Checks if a StaticBody2D wall blocks line-of-sight between pursuer and dog.
func _check_los_blocked(from: Vector2, to: Vector2) -> bool:
    if _space_state == null:
        return false

    var query := PhysicsRayQueryParameters2D.create(from, to)
    query.exclude = [_dog]
    # Only check static bodies (walls); RigidBody2D is pass-through for LOS
    query.collision_mask = 1  ## layer 1 — world static
    query.collide_with_areas = false

    var result: Dictionary = _space_state.intersect_ray(query)
    return not result.is_empty()


## Checks if the leash line intersects a RigidBody2D (furniture) — snagging.
func _check_snag(from: Vector2, to: Vector2) -> bool:
    if _space_state == null:
        return false

    # Check midpoint of leash for RigidBody2D intersection
    # Use a shorter ray at multiple sample points for better coverage
    var sample_count: int = 3
    for i: int in range(sample_count):
        var t: float = float(i + 1) / float(sample_count + 1)
        var sample_from: Vector2 = from.lerp(to, t - 0.05)
        var sample_to: Vector2 = from.lerp(to, t + 0.05)

        var query := PhysicsRayQueryParameters2D.create(sample_from, sample_to)
        query.exclude = [_dog]
        query.collision_mask = 1  ## layer 1 — includes RigidBody2D furniture
        query.collide_with_areas = false

        var result: Dictionary = _space_state.intersect_ray(query)
        if not result.is_empty():
            var collider: Node = result.get("collider")
            if collider is RigidBody2D:
                _snag_point = result.get("position", to)
                return true
            if collider is StaticBody2D:
                # Interior wall — treat as snag too
                if collider.has_meta("breakable") and collider.get_meta("breakable"):
                    _snag_point = result.get("position", to)
                    return true

    return false


# ── State machine ──────────────────────────────────────────────────────────────


func _change_state(new_state: State) -> void:
    if current_state == new_state:
        return
    var old_state: State = current_state
    current_state = new_state
    state_changed.emit(new_state)
    print("LeashController: ", State.keys()[old_state], " → ", State.keys()[new_state])


# ── Visual update ──────────────────────────────────────────────────────────────


func _update_leash_visual() -> void:
    if _leash_line and _leash_line.has_method("update_line"):
        _leash_line.update_line(
            pursuer_position,
            tip_position,
            tension,
            current_state
        )


# ── Public API ─────────────────────────────────────────────────────────────────


## Returns current tension [0.0, 1.0] for UI display.
func get_tension() -> float:
    return tension


## Returns current state enum value.
func get_state() -> int:
    return current_state


## Returns whether the leash is currently connected or capturing.
func is_threatening() -> bool:
    return current_state == State.CONNECTED or current_state == State.CAPTURING


## Forces a reset to IDLE (e.g. level restart).
func force_reset() -> void:
    _reset_to_idle()
    tension = 0.0
