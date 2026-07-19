extends Node2D
## Physics test scene controller — verifies physics engine, collision, and FPS.
## Shows dodge cooldown, surface type, tumble/dodge state, and leash tension.

var fps_accum: float = 0.0
var fps_counter: int = 0


func _ready() -> void:
    print("=== Doggonit Physics Test Scene ===")
    print("  Controls: WASD/Arrows to move, Shift=Dodge, 1=Bulldog, 2=Chihuahua")
    var bm: Node = get_node_or_null("/root/BreedManager")
    if bm:
        print("  Breeds available: ", bm.get_all_breed_ids())

    # Initialize score manager and reset for a new run
    var sm: Node = get_node_or_null("/root/ScoreManager")
    if sm and sm.has_method("reset"):
        sm.reset()
    if sm and sm.has_method("initialize"):
        sm.initialize()
        print("  ScoreManager initialized")


func _process(delta: float) -> void:
    fps_accum += delta
    fps_counter += 1
    if fps_accum >= 0.5:
        var fps: int = int(float(fps_counter) / fps_accum)
        var label: Label = get_node_or_null("UI/FPSLabel") as Label
        if label:
            var spd: float = _get_dog_speed()
            label.text = "FPS: %d | Speed: %.0f" % [fps, spd]
        fps_accum = 0.0
        fps_counter = 0

    # Breed switching via keyboard
    if Input.is_key_pressed(KEY_1):
        _switch_breed("bulldog")
    if Input.is_key_pressed(KEY_2):
        _switch_breed("chihuahua")

    # Update dodge cooldown label
    _update_dodge_label()

    # Update surface label
    _update_surface_label()

    # Update state label (dodging / tumbling)
    _update_state_label()

    # Update ability cooldown label
    _update_ability_label()

    # Update leash tension display
    _update_leash_display(delta)

    # Update score display
    _update_score_label()


func _get_dog_speed() -> float:
    var dog_node: Node = get_node_or_null("Dog")
    if dog_node and dog_node is CharacterBody2D:
        return float((dog_node as CharacterBody2D).get("current_speed"))
    return 0.0


func _get_dog_controller() -> Node:
    return get_node_or_null("Dog")


func _switch_breed(breed_id: String) -> void:
    var dog_node: Node = get_node_or_null("Dog")
    if dog_node and dog_node.has_method("initialize"):
        dog_node.initialize(breed_id)
        var breed_label: Label = get_node_or_null("UI/BreedLabel") as Label
        if breed_label:
            var bm: Node = get_node_or_null("/root/BreedManager")
            if bm:
                var bd: Variant = bm.get_breed(breed_id)
                if bd:
                    breed_label.text = "Breed: " + str(bd.display_name) + " (mass=" + str(bd.mass) + "kg)"


func _update_dodge_label() -> void:
    var label: Label = get_node_or_null("UI/DodgeLabel") as Label
    if label == null:
        return
    var dog: Node = _get_dog_controller()
    if dog == null:
        return

    var cooldown_ratio: float = 0.0
    if dog.has_method("get_dodge_cooldown_ratio"):
        cooldown_ratio = float(dog.get_dodge_cooldown_ratio())

    if dog.has_method("is_dodging") and dog.is_dodging():
        label.text = "Dodge: BURST!"
        label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
    elif cooldown_ratio > 0.0:
        var remaining: float = cooldown_ratio
        label.text = "Dodge: %.1fs" % remaining
        label.add_theme_color_override("font_color", Color(0.4, 0.4, 0.4))
    else:
        label.text = "Dodge: READY"
        label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))


func _update_surface_label() -> void:
    var label: Label = get_node_or_null("UI/SurfaceLabel") as Label
    if label == null:
        return
    var dog: Node = _get_dog_controller()
    if dog == null:
        return

    var sf: float = 1.0
    if dog.get("_current_surface_factor") != null:
        sf = float(dog.get("_current_surface_factor"))

    var surface_name: String = "default"
    if sf <= 0.11:
        surface_name = "slippery (kitchen)"
    elif sf >= 0.79:
        surface_name = "carpet"
    elif sf <= 0.51:
        surface_name = "default floor"

    label.text = "Surface: %s (%.2f)" % [surface_name, sf]


func _update_state_label() -> void:
    var label: Label = get_node_or_null("UI/StateLabel") as Label
    if label == null:
        return
    var dog: Node = _get_dog_controller()
    if dog == null:
        label.text = ""
        return

    var is_tumbling: bool = false
    var is_dodging: bool = false
    if dog.has_method("is_tumbling"):
        is_tumbling = dog.is_tumbling()
    if dog.has_method("is_dodging"):
        is_dodging = dog.is_dodging()

    if is_dodging:
        label.text = "[DODGING]"
        label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
    elif is_tumbling:
        label.text = "[TUMBLING!]"
        label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.1))
    else:
        label.text = ""


func _update_ability_label() -> void:
    var label: Label = get_node_or_null("UI/AbilityLabel") as Label
    if label == null:
        return
    var ability_system: Node = get_node_or_null("Dog/AbilitySystem")
    if ability_system == null:
        label.text = "Ability: --"
        return

    if ability_system.is_active:
        label.text = "Ability: ACTIVE"
        label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.8))
    elif ability_system.has_method("get_cooldown_ratio"):
        var ratio: float = ability_system.get_cooldown_ratio()
        if ratio > 0.0:
            var remaining: float = float(ability_system.get("cooldown_remaining"))
            label.text = "Ability: %.1fs" % remaining
            label.add_theme_color_override("font_color", Color(0.4, 0.4, 0.4))
        else:
            label.text = "Ability: READY"
            label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.8))
    else:
        label.text = "Ability: READY"
        label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.8))


func _update_score_label() -> void:
    var label: Label = get_node_or_null("UI/ScoreLabel") as Label
    if label == null:
        return
    var sm: Node = get_node_or_null("/root/ScoreManager")
    if sm and sm.get("current_score") != null:
        label.text = "Score: %d" % int(sm.get("current_score"))

func _update_leash_display(delta: float) -> void:
    var leash: Node = get_node_or_null("LeashController")
    if leash == null:
        return

    var tension: float = 0.0
    var state: int = 0

    if leash.has_method("get_tension"):
        tension = leash.get_tension()
    if leash.has_method("get_state"):
        state = leash.get_state()

    # Update tension label
    var tension_label: Label = get_node_or_null("UI/TensionLabel") as Label
    if tension_label:
        var tension_pct: int = int(tension * 100)
        # State values: IDLE=0, CASTING=1, CONNECTED=2, CAPTURING=3, CAPTURED=4
        var state_names: Array[String] = ["IDLE", "CAST", "CONN", "CAPT!", "CAUGHT!"]
        var sname: String = state_names[state] if state < state_names.size() else "???"
        tension_label.text = "Leash: %s | %d%%" % [sname, tension_pct]

        # Color based on tension
        if tension < 0.4:
            tension_label.add_theme_color_override("font_color", Color(0.5, 0.9, 0.3))
        elif tension < 0.7:
            tension_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
        else:
            tension_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.1))

    # Update leash state label
    var state_label: Label = get_node_or_null("UI/LeashStateLabel") as Label
    if state_label:
        var dog_speed: float = _get_dog_speed()
        var blocked: bool = leash.get("_blocked") if leash.get("_blocked") != null else false
        var snagged: bool = leash.get("_snagged") if leash.get("_snagged") != null else false

        var extras: String = ""
        if snagged:
            extras += " [SNAGGED]"
        if blocked:
            extras += " [BLOCKED]"
        state_label.text = "Speed: %.0f%s" % [dog_speed, extras]

    # Update vignette overlay
    var vignette: ColorRect = get_node_or_null("UI/Vignette") as ColorRect
    if vignette:
        # Vignette alpha = tension * 0.6 (darkens edges proportionally)
        var alpha: float = tension * 0.6
        vignette.color = Color(0, 0, 0, alpha)

    # Update capture flash
    var flash: ColorRect = get_node_or_null("UI/CaptureFlash") as ColorRect
    if flash:
        if state == 4:  # CAPTURED
            flash.visible = true
            flash.color = Color(1, 0, 0, 0.4)
        else:
            flash.visible = false
            flash.color = Color(1, 0, 0, 0)

    # Update score label
    var score_label: Label = get_node_or_null("UI/ScoreLabel") as Label
    if score_label:
        var sm: Node = get_node_or_null("/root/ScoreManager")
        if sm and sm.get("current_score") != null:
            var sc: int = int(sm.current_score)
            var mult: float = float(sm.chain_multiplier)
            score_label.text = "Score: %d  (%.1f×)" % [sc, mult]
            # Flash brighter when chain multiplier is active
            if mult > 1.5:
                score_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
            elif mult > 1.0:
                score_label.add_theme_color_override("font_color", Color(1.0, 1.0, 0.6))
            else:
                score_label.add_theme_color_override("font_color", Color.WHITE)
