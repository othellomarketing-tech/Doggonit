extends Node
## AbilitySystem — Manages active and passive breed abilities for DogController.
##
## Added as a child of the Dog CharacterBody2D. Handles cooldown tracking,
## active-ability state machines (bulldoze / zoomies), and exposes passive
## stat modifiers that dog_controller reads each physics frame.
##
## Active abilities are triggered by the "ability" input action (Space key).

## Emitted when an active ability begins.
signal ability_activated(ability_name: String)

## Emitted when an active ability ends (expires or is interrupted).
signal ability_ended(ability_name: String)

# ── References ─────────────────────────────────────────────────────────────────
var _dog: CharacterBody2D = null
var _sprite: Sprite2D = null
var _trail_parent: Node2D = null

# ── Active ability state ───────────────────────────────────────────────────────
var active_ability_name: String = ""       ## "bulldoze", "zoomies", or ""
var is_active: bool = false
var cooldown_remaining: float = 0.0
var active_timer: float = 0.0
var cooldown_total: float = 0.0

# ── Passive ability name ───────────────────────────────────────────────────────
var passive_ability_name: String = ""      ## "heavy_knockback", "nimble", or ""

# ── Bulldoze state ─────────────────────────────────────────────────────────────
var bulldoze_direction: Vector2 = Vector2.ZERO
var bulldoze_knockback_mult: float = 3.0
var bulldoze_duration: float = 0.5

# ── Zoomies state ──────────────────────────────────────────────────────────────
var zoomies_wobble_phase: float = 0.0
var zoomies_wobble_hz: float = 8.0
var zoomies_speed_mult: float = 1.5
var zoomies_duration: float = 0.8

# ── Zoomies trail particles ────────────────────────────────────────────────────
var _zoomies_trail_timer: float = 0.0
const ZOOMIES_TRAIL_INTERVAL: float = 0.03  ## spawn trail sprite every 30ms
const ZOOMIES_TRAIL_LIFETIME: float = 0.3
const ZOOMIES_TRAIL_COLOR: Color = Color(1.0, 0.85, 0.4, 0.6)  ## warm amber


## Initialize this ability system for a specific dog.
## Called once when the AbilitySystem node is first created, and again
## whenever the breed changes (dog_controller.initialize()).
func initialize(dog: CharacterBody2D) -> void:
    _dog = dog
    if _dog:
        _sprite = _dog.get_node_or_null("Sprite") as Sprite2D
        _trail_parent = _dog.get_node_or_null("Trails") as Node2D

    # Reset all active state on breed switch
    _reset_state()

    # Read breed-specific ability config
    if _dog and _dog.get("breed") != null:
        var breed: Variant = _dog.get("breed")
        if breed != null:
            passive_ability_name = str(breed.get("passive_ability")) if breed.get("passive_ability") != null else ""
            active_ability_name = str(breed.get("active_ability")) if breed.get("active_ability") != null else ""
            _configure_active_ability(breed)


## Reset all ability state (called on breed switch).
func _reset_state() -> void:
    is_active = false
    cooldown_remaining = 0.0
    active_timer = 0.0
    bulldoze_direction = Vector2.ZERO
    zoomies_wobble_phase = 0.0
    _zoomies_trail_timer = 0.0


## Configure active ability parameters from breed data (duck-typed).
func _configure_active_ability(breed: Variant) -> void:
    match active_ability_name:
        "bulldoze":
            bulldoze_duration = float(breed.get("bulldoze_duration")) if breed.get("bulldoze_duration") != null else 0.5
            cooldown_total = float(breed.get("bulldoze_cooldown")) if breed.get("bulldoze_cooldown") != null else 3.0
            bulldoze_knockback_mult = float(breed.get("bulldoze_knockback_mult")) if breed.get("bulldoze_knockback_mult") != null else 3.0
        "zoomies":
            zoomies_duration = float(breed.get("zoomies_duration")) if breed.get("zoomies_duration") != null else 0.8
            cooldown_total = float(breed.get("zoomies_cooldown")) if breed.get("zoomies_cooldown") != null else 2.0
            zoomies_speed_mult = float(breed.get("zoomies_speed_mult")) if breed.get("zoomies_speed_mult") != null else 1.5
            zoomies_wobble_hz = float(breed.get("zoomies_wobble_hz")) if breed.get("zoomies_wobble_hz") != null else 8.0
        _:
            cooldown_total = 0.0


## Attempt to trigger the active ability. Returns true if the ability activated.
func trigger_ability() -> bool:
    if is_active or cooldown_remaining > 0.0:
        return false
    if active_ability_name == "":
        return false

    is_active = true

    match active_ability_name:
        "bulldoze":
            _start_bulldoze()
        "zoomies":
            _start_zoomies()

    ability_activated.emit(active_ability_name)
    return true


## Begin the bulldoze charge. Locks direction based on current velocity or facing.
func _start_bulldoze() -> void:
    active_timer = bulldoze_duration

    # Direction: use current velocity if moving, otherwise last input or default RIGHT
    if _dog and _dog.velocity.length() > 10.0:
        bulldoze_direction = _dog.velocity.normalized()
    elif _dog and _dog.get("_last_input_direction") != null:
        var lid: Vector2 = _dog.get("_last_input_direction")
        if lid.length() > 0.01:
            bulldoze_direction = lid.normalized()
        else:
            bulldoze_direction = Vector2.RIGHT
    else:
        bulldoze_direction = Vector2.RIGHT

    # Camera: zoom in for impact feel
    var cam: Camera2D = _dog.get_viewport().get_camera_2d()
    if cam and cam.has_method("zoom_pulse"):
        cam.zoom_pulse(1.1, 0.3)

    # Visual: darken + warm tint for "powering through" look
    if _sprite:
        _sprite.modulate = Color(0.55, 0.45, 0.35, 1.0)


## Begin zoomies: rapid, chaotic speed burst with wobble.
func _start_zoomies() -> void:
    active_timer = zoomies_duration
    zoomies_wobble_phase = 0.0
    _zoomies_trail_timer = 0.0

    # Camera: zoom out for speed feel
    var cam: Camera2D = _dog.get_viewport().get_camera_2d()
    if cam and cam.has_method("zoom_pulse"):
        cam.zoom_pulse(0.95, 0.3)

    # Visual: slightly brightened, energetic look
    if _sprite:
        _sprite.modulate = Color(1.3, 1.25, 1.1, 1.0)


## Tick cooldown and active timer. Called by dog_controller._physics_process().
func _process_ability(delta: float) -> void:
    if cooldown_remaining > 0.0:
        cooldown_remaining -= delta

    if is_active:
        active_timer -= delta
        if active_timer <= 0.0:
            _end_ability()


## End the current active ability and start its cooldown.
func _end_ability() -> void:
    var ended_name: String = active_ability_name
    is_active = false
    cooldown_remaining = cooldown_total

    # Per-ability cleanup
    match ended_name:
        "bulldoze":
            bulldoze_direction = Vector2.ZERO
        "zoomies":
            pass

    # Reset visual
    if _sprite:
        _sprite.modulate = Color.WHITE

    ability_ended.emit(ended_name)


## Interrupt the current active ability early (e.g. bulldoze hit a wall).
func interrupt_ability() -> void:
    if not is_active:
        return
    # End with a shorter cooldown penalty (50% of full cooldown)
    _end_ability()
    cooldown_remaining = cooldown_total * 0.5


# ── Passive / active modifiers (called by dog_controller each frame) ────────────

## Returns the knockback multiplier from abilities.
## Heavy Knockback passive: 1.5x. Bulldoze active: 3.0x (stacked: 4.5x total).
func get_knockback_mult() -> float:
    var mult: float = 1.0
    if passive_ability_name == "heavy_knockback":
        mult *= 1.5
    if is_active and active_ability_name == "bulldoze":
        mult *= bulldoze_knockback_mult
    return mult


## Returns the speed multiplier for zoomies (1.0 if not zoomies).
func get_speed_mult() -> float:
    if is_active and active_ability_name == "zoomies":
        return zoomies_speed_mult
    return 1.0


## Returns the acceleration multiplier for zoomies (1.0 if not zoomies).
func get_accel_mult() -> float:
    if is_active and active_ability_name == "zoomies":
        return 2.0
    return 1.0


## Returns wobble angle (radians) for the current frame during zoomies.
## Oscillates velocity direction by ±30° at the configured frequency.
func get_wobble(delta: float) -> float:
    if not is_active or active_ability_name != "zoomies":
        return 0.0
    zoomies_wobble_phase += delta * zoomies_wobble_hz * TAU
    return deg_to_rad(30.0) * sin(zoomies_wobble_phase)


## Returns dodge cooldown multiplier from passives.
## Nimble: 0.8 (20% faster recovery).
func get_dodge_cooldown_mult() -> float:
    if passive_ability_name == "nimble":
        return 0.8
    return 1.0


# ── Cooldown display ───────────────────────────────────────────────────────────

## Returns the ability cooldown ratio (0.0 = ready, 1.0 = full cooldown).
func get_cooldown_ratio() -> float:
    if cooldown_total <= 0.0:
        return 0.0
    return clampf(cooldown_remaining / cooldown_total, 0.0, 1.0)


## Returns the remaining active ability time (0.0 if not active).
func get_active_ratio() -> float:
    if not is_active:
        return 0.0
    match active_ability_name:
        "bulldoze":
            if bulldoze_duration <= 0.0:
                return 0.0
            return clampf(active_timer / bulldoze_duration, 0.0, 1.0)
        "zoomies":
            if zoomies_duration <= 0.0:
                return 0.0
            return clampf(active_timer / zoomies_duration, 0.0, 1.0)
    return 0.0


# ── Zoomies trail effect ───────────────────────────────────────────────────────

## Spawns motion-trail particles behind the dog during zoomies.
## Called by dog_controller each physics frame while zoomies is active.
func _emit_zoomies_trail(delta: float) -> void:
    if not is_active or active_ability_name != "zoomies":
        return

    _zoomies_trail_timer += delta
    if _zoomies_trail_timer < ZOOMIES_TRAIL_INTERVAL:
        return
    _zoomies_trail_timer -= ZOOMIES_TRAIL_INTERVAL

    if _dog == null:
        return

    # Ensure trail parent exists
    if _trail_parent == null:
        _trail_parent = Node2D.new()
        _trail_parent.name = "Trails"
        _dog.add_child(_trail_parent)

    var particle: ColorRect = ColorRect.new()
    particle.size = Vector2(6, 6)
    particle.position = Vector2(-3, -3)
    particle.color = ZOOMIES_TRAIL_COLOR
    _trail_parent.add_child(particle)

    var tween: Tween = _dog.create_tween()
    tween.tween_property(particle, "color:a", 0.0, ZOOMIES_TRAIL_LIFETIME)
    tween.parallel().tween_property(particle, "scale", Vector2(0.15, 0.15), ZOOMIES_TRAIL_LIFETIME)
    tween.tween_callback(particle.queue_free)
