extends Node
## ScoreManager — Autoload singleton for run-scope scoring in Doggonit.
##
## Tracks current_score, chain_multiplier, near_captures_escaped, and
## highest_tension_reached. Listens to destructible phase_changed signals,
## leash tension_changed, and receives momentum time from the dog controller.
##
## Registered as an autoload in project.godot — always available as ScoreManager.

# ── Public score state ─────────────────────────────────────────────────────────

var current_score: int = 0
var chain_multiplier: float = 1.0
var near_captures_escaped: int = 0
var highest_tension_reached: float = 0.0

# ── Chain tracking ────────────────────────────────────────────────────────────

var _last_destruction_time: float = -999.0
var _chain_level: int = 0
const CHAIN_WINDOW: float = 1.5         ## seconds to extend the chain
const CHAIN_RESET: float = 2.0           ## seconds without destruction → reset to 1.0×
const CHAIN_LEVEL_1_MULT: float = 1.5   ## 1st hit in window
const CHAIN_LEVEL_2_MULT: float = 2.0   ## 2nd hit in window
const CHAIN_LEVEL_3_MULT: float = 3.0   ## 3rd+ hits (capped)

# ── Near-capture tracking ─────────────────────────────────────────────────────

var _was_near_capture: bool = false
const NEAR_CAPTURE_TENSION: float = 0.7
const ESCAPE_TENSION: float = 0.3
const ESCAPE_BONUS: int = 500

# ── Momentum tracking ─────────────────────────────────────────────────────────

var _momentum_accum: float = 0.0
const MOMENTUM_SCORE_PER_SECOND: int = 50

# ── Signals ───────────────────────────────────────────────────────────────────

signal score_changed(new_score: int)
signal chain_changed(new_multiplier: float)

# ── Lifecycle ─────────────────────────────────────────────────────────────────

func _ready() -> void:
    # Autoload _ready fires before the main scene is built.
    # Connections are deferred to initialize(), called from the scene script.
    set_process(true)


func _process(_delta: float) -> void:
    # ── Chain decay ──────────────────────────────────────────────────────────
    if chain_multiplier > 1.0:
        var now: float = Time.get_ticks_msec() / 1000.0
        if now - _last_destruction_time >= CHAIN_RESET:
            chain_multiplier = 1.0
            _chain_level = 0
            chain_changed.emit(1.0)


## Call this from the scene script _ready() after the scene tree is built.
## Walks the tree to find destructible objects and the leash controller,
## connecting to their signals.
func initialize() -> void:
    var root: Node = get_tree().root
    _connect_to_destructibles(root)
    _connect_to_leash(root)


## Resets all score state for a new run.
func reset() -> void:
    current_score = 0
    chain_multiplier = 1.0
    near_captures_escaped = 0
    highest_tension_reached = 0.0
    _last_destruction_time = -999.0
    _chain_level = 0
    _was_near_capture = false
    _momentum_accum = 0.0
    score_changed.emit(0)
    chain_changed.emit(1.0)

# ── Destruction Scoring ───────────────────────────────────────────────────────

func _connect_to_destructibles(node: Node) -> void:
    for child: Node in node.get_children():
        if child.has_signal("phase_changed"):
            if not child.phase_changed.is_connected(_on_phase_changed):
                child.phase_changed.connect(_on_phase_changed.bind(child))
        _connect_to_destructibles(child)


## Called when any destructible object changes phase.
## Awards points: phase 1=100, 2=200, 3=400, 4=800, all × chain_multiplier.
func _on_phase_changed(new_phase: int, _old_phase: int, destructible: Node) -> void:
    var furniture_type: String = "generic"
    if destructible != null and destructible.get("furniture_type") != null:
        furniture_type = str(destructible.get("furniture_type"))

    # Phase points lookup (phase 0 has no points)
    var phase_points: Array[int] = [0, 100, 200, 400, 800]
    var base: int = phase_points[new_phase] if new_phase < phase_points.size() else 800

    # ── Update chain multiplier ────────────────────────────────────────────
    var now: float = Time.get_ticks_msec() / 1000.0
    if now - _last_destruction_time < CHAIN_WINDOW:
        _chain_level += 1
    else:
        _chain_level = 1

    match _chain_level:
        1: chain_multiplier = CHAIN_LEVEL_1_MULT
        2: chain_multiplier = CHAIN_LEVEL_2_MULT
        _: chain_multiplier = CHAIN_LEVEL_3_MULT  # 3rd+ capped

    _last_destruction_time = now

    # Award points
    var points: int = int(float(base) * chain_multiplier)
    current_score += points

    score_changed.emit(current_score)
    chain_changed.emit(chain_multiplier)

    print("ScoreManager: +%d pts (%s phase %d, chain %.1f×) → total: %d" %
            [points, furniture_type, new_phase, chain_multiplier, current_score])

# ── Leash / Near-Capture Scoring ──────────────────────────────────────────────

func _connect_to_leash(root: Node) -> void:
    # Search for LeashController anywhere in the tree
    var leash: Node = _find_node_by_name(root, "LeashController")
    if leash == null:
        push_warning("ScoreManager: LeashController not found in scene tree")
        return
    if leash.has_signal("tension_changed"):
        if not leash.tension_changed.is_connected(_on_tension_changed):
            leash.tension_changed.connect(_on_tension_changed)
        print("ScoreManager: Connected to LeashController.tension_changed")


func _on_tension_changed(new_tension: float) -> void:
    # Track highest tension reached
    if new_tension > highest_tension_reached:
        highest_tension_reached = new_tension

    # Near-capture detection: tension >= 0.7
    if new_tension >= NEAR_CAPTURE_TENSION:
        _was_near_capture = true

    # Escape bonus: tension drops below 0.3 after having been near capture
    if _was_near_capture and new_tension < ESCAPE_TENSION:
        _was_near_capture = false
        near_captures_escaped += 1
        current_score += ESCAPE_BONUS
        score_changed.emit(current_score)
        print("ScoreManager: +%d near-capture escape! Escapes: %d → total: %d" %
                [ESCAPE_BONUS, near_captures_escaped, current_score])

# ── Momentum Scoring ──────────────────────────────────────────────────────────

## Called from dog controller every physics frame when dog speed > 80% max.
## Accumulates time and awards 50 points per whole second.
func add_momentum_time(delta: float) -> void:
    _momentum_accum += delta
    var awarded: bool = false
    while _momentum_accum >= 1.0:
        _momentum_accum -= 1.0
        current_score += MOMENTUM_SCORE_PER_SECOND
        awarded = true
    if awarded:
        score_changed.emit(current_score)

# ── Utility ───────────────────────────────────────────────────────────────────

func _find_node_by_name(node: Node, target_name: String) -> Node:
    if node.name == target_name:
        return node
    for child: Node in node.get_children():
        var found: Node = _find_node_by_name(child, target_name)
        if found:
            return found
    return null
