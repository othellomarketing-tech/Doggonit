extends "res://scripts/destructible_object.gd"
## Lamp — Tall, fragile destructible that tips, shatters, and sparks.
##
## Phase 0: Intact — tall, thin RigidBody2D, easy to tip over.
## Phase 1: Tips over — lamp rotates and falls; directional glow effect shifts.
## Phase 2: Shatters — breaks into 4-6 tiny glass shard RigidBody2D objects.
## Phase 3: Sparks — 2-second spark hazard zone (Area2D) where it shattered.

var _body_sprite: Sprite2D = null
var _shade_sprite: Sprite2D = null
var _glow_sprite: Sprite2D = null
var _tipped: bool = false
var _shattered: bool = false
var _sparks_active: bool = false
var _spark_zone: Area2D = null
var _spark_timer: float = 0.0
const SPARK_DURATION: float = 2.0


func initialize(config: Dictionary) -> void:
    super.initialize(config)
    _create_visuals(config)


func _create_visuals(config: Dictionary) -> void:
    var dims: Dictionary = config.get("dimensions", {"width": 16, "height": 60})
    var w: float = float(dims.get("width", 16.0))
    var h: float = float(dims.get("height", 60.0))

    # ── Lamp body (pole + base) ──
    _body_sprite = Sprite2D.new()
    _body_sprite.name = "Body"
    var body_img: Image = Image.create(int(w), int(h), false, Image.FORMAT_RGBA8)
    body_img.fill(Color(0.15, 0.15, 0.15))  # dark metal
    _body_sprite.texture = ImageTexture.create_from_image(body_img)
    add_child(_body_sprite, true)

    # ── Lamp shade (wider, at top) ──
    var shade_w: float = w * 2.5
    var shade_h: float = 14.0
    _shade_sprite = Sprite2D.new()
    _shade_sprite.name = "Shade"
    var shade_img: Image = Image.create(int(shade_w), int(shade_h), false, Image.FORMAT_RGBA8)
    shade_img.fill(Color(0.9, 0.85, 0.7))  # cream/beige shade
    _shade_sprite.texture = ImageTexture.create_from_image(shade_img)
    _shade_sprite.position = Vector2(0, -h / 2.0 - shade_h / 2.0)
    add_child(_shade_sprite, true)

    # ── Glow effect (semi-transparent circle near shade) ──
    _glow_sprite = Sprite2D.new()
    _glow_sprite.name = "Glow"
    var glow_size: float = 40.0
    var glow_img: Image = Image.create(int(glow_size), int(glow_size), false, Image.FORMAT_RGBA8)
    glow_img.fill(Color(1.0, 0.95, 0.7, 0.5))  # warm yellow glow
    _glow_sprite.texture = ImageTexture.create_from_image(glow_img)
    _glow_sprite.position = Vector2(0, -h / 2.0 - shade_h - glow_size / 4.0)
    add_child(_glow_sprite, true)

    # ── Collision shape (tall and thin — easy to tip) ──
    var shape := CollisionShape2D.new()
    var rect := RectangleShape2D.new()
    rect.size = Vector2(w * 1.5, h + shade_h)
    shape.shape = rect
    add_child(shape, true)

    # Low angular damp makes it easy to tip
    angular_damp = 0.3


func _compute_angle_factor(_force: float, local_angle: float) -> float:
    # Lamp: side hits tip it over easily. Direct hits from any angle do high damage
    # because it's fragile. The main thing is it tips before it shatters.
    var from_side: float = absf(cos(local_angle))
    # Side hits: 2.0x damage (easy to tip and break)
    # Top/down hits: 1.0x damage
    return lerpf(1.0, 2.5, from_side)


func _advance_phase(new_phase: int) -> void:
    if new_phase <= phase:
        return

    match new_phase:
        1:
            _phase_tip_over()
        2:
            _phase_shatter()
        3:
            _phase_sparks()

    super._advance_phase(new_phase)

    # Stronger shake for lamp shatter — overrides the base class shake
    if new_phase == 2:
        var cam: Camera2D = get_viewport().get_camera_2d()
        if cam and cam.has_method("shake"):
            cam.shake(8.0, 0.25)


func _process(delta: float) -> void:
    # Spark timer countdown and visual
    if _sparks_active:
        _spark_timer -= delta
        if _spark_timer <= 0.0:
            _cleanup_sparks()
        elif is_instance_valid(_spark_zone):
            # Pulse the spark zone visibility
            var pulse: float = absf(sin(_spark_timer * 15.0))
            _spark_zone.modulate.a = lerpf(0.2, 0.6, pulse)

    # While tipped but not shattered, make the glow flicker
    if _tipped and not _shattered and is_instance_valid(_glow_sprite):
        var flicker: float = 0.7 + sin(Time.get_ticks_msec() * 0.03) * 0.3
        _glow_sprite.modulate.a = flicker * 0.5


func _phase_tip_over() -> void:
    if _tipped:
        return
    _tipped = true

    # Apply strong angular impulse to tip the lamp over
    var tip_direction: float = 1.0 if _last_impact_direction.x > 0 else -1.0
    angular_velocity += tip_direction * randf_range(12.0, 20.0)

    # Also push it slightly in impact direction
    apply_central_impulse(_last_impact_direction * 150.0)

    # Reduce glow (lamp is falling)
    if is_instance_valid(_glow_sprite):
        _glow_sprite.modulate = Color(1.0, 0.95, 0.7, 0.3)


func _phase_shatter() -> void:
    if _shattered:
        return
    _shattered = true

    # Store position for spark zone
    var shatter_pos: Vector2 = global_position

    # Hide all visuals
    if is_instance_valid(_body_sprite):
        _body_sprite.hide()
    if is_instance_valid(_shade_sprite):
        _shade_sprite.hide()
    if is_instance_valid(_glow_sprite):
        _glow_sprite.queue_free()
        _glow_sprite = null

    # Spawn 5-6 glass shard RigidBody2Ds
    var shard_count: int = randi_range(5, 6)
    var shard_colors: Array = [
        Color(0.9, 0.9, 0.85, 0.9),
        Color(0.85, 0.88, 0.9, 0.85),
        Color(0.95, 0.93, 0.8, 0.9),
        Color(0.8, 0.82, 0.88, 0.85),
    ]

    for i: int in range(shard_count):
        var shard := RigidBody2D.new()
        shard.position = shatter_pos + Vector2(randf_range(-10, 10), randf_range(-10, 10))
        shard.mass = randf_range(0.1, 0.3)
        shard.linear_damp = 0.3
        shard.angular_damp = 1.0

        var shard_size: float = randf_range(4.0, 10.0)
        var shape := CollisionShape2D.new()
        var rect := RectangleShape2D.new()
        rect.size = Vector2(shard_size, shard_size * randf_range(0.4, 1.0))
        shape.shape = rect
        shard.add_child(shape, true)

        var sprite := Sprite2D.new()
        var img: Image = Image.create(int(rect.size.x), int(rect.size.y), false, Image.FORMAT_RGBA8)
        img.fill(shard_colors[i % shard_colors.size()])
        sprite.texture = ImageTexture.create_from_image(img)
        shard.add_child(sprite, true)

        get_parent().add_child(shard)

        var scatter_speed: float = randf_range(100.0, 350.0)
        var scatter_angle: float = _last_impact_direction.angle() + randf_range(-1.2, 1.2)
        shard.linear_velocity = Vector2.RIGHT.rotated(scatter_angle) * scatter_speed
        shard.angular_velocity = randf_range(-15.0, 15.0)


func _phase_sparks() -> void:
    if _sparks_active:
        return
    _sparks_active = true
    _spark_timer = SPARK_DURATION

    # Create spark hazard zone Area2D
    _spark_zone = Area2D.new()
    _spark_zone.name = "SparkZone"
    _spark_zone.position = global_position
    _spark_zone.collision_layer = 4   # hazard layer
    _spark_zone.collision_mask = 0     # detect nothing, only be detected
    _spark_zone.set_meta("hazard_type", "spark")
    _spark_zone.set_meta("stun_duration", 0.5)

    var shape := CollisionShape2D.new()
    var circle := CircleShape2D.new()
    circle.radius = 45.0
    shape.shape = circle
    _spark_zone.add_child(shape, true)

    # Visual indicator: pulsing circle of sparks
    var indicator := ColorRect.new()
    indicator.name = "SparkIndicator"
    indicator.size = Vector2(90, 90)
    indicator.position = Vector2(-45, -45)
    indicator.color = Color(0.2, 0.4, 1.0, 0.3)  # blue electric spark
    _spark_zone.add_child(indicator, true)

    get_parent().add_child(_spark_zone)


func _cleanup_sparks() -> void:
    _sparks_active = false
    if is_instance_valid(_spark_zone):
        _spark_zone.queue_free()
        _spark_zone = null
