extends SceneTree
## test_scoring.gd — Validates the ScoreManager autoload scoring logic.
## Run with: godot --headless --script tests/test_scoring.gd

var _initialized: bool = false

func _init() -> void:
    print("=== ScoreManager Validation ===")
    # Don't test in _init — autoloads may not be ready yet.
    # Use _process for one-shot deferred execution.


func _process(_delta: float) -> bool:
    if _initialized:
        return false
    _initialized = true

    var sm: Node = root.get_node_or_null("ScoreManager")
    if sm == null:
        # Try alternate path
        sm = root.get_node_or_null("/root/ScoreManager")

    if sm == null:
        # List all children to debug
        print("Root children:")
        for child: Node in root.get_children():
            print("  - %s (%s)" % [child.name, child.get_class()])
        printerr("FAIL: ScoreManager autoload not found")
        quit(1)
        return false

    print("  ✓ ScoreManager autoload registered")

    _tests(sm)
    quit(0)
    return true


func _tests(sm: Node) -> void:
    # ── Test 1: Destruction scoring ──────────────────────────────────────────
    print("\n── Test 1: Destruction scoring ──")
    sm.reset()
    assert_eq(sm.current_score, 0, "score starts at 0")
    assert_eq(sm.chain_multiplier, 1.0, "chain starts at 1.0")

    # Simulate phase_changed: phase 1 = 100 pts, phase 2 = 200, etc.
    sm._on_phase_changed(1, 0, null)
    assert_eq(sm.current_score, 150, "phase 1 = 100 × 1.5 (first hit chain) = 150")
    assert_eq(sm.chain_multiplier, 1.5, "chain → 1.5× on first hit")

    sm._on_phase_changed(2, 1, null)
    assert_eq(sm.current_score, 550, "phase 2 = 200 × 2.0 = 400, total 550")
    assert_eq(sm.chain_multiplier, 2.0, "chain → 2.0× on second hit")

    sm._on_phase_changed(3, 2, null)
    assert_eq(sm.current_score, 1750, "phase 3 = 400 × 3.0 = 1200, total 1750")
    assert_eq(sm.chain_multiplier, 3.0, "chain → 3.0× capped")

    sm._on_phase_changed(4, 3, null)
    assert_eq(sm.current_score, 4150, "phase 4 = 800 × 3.0 = 2400, total 4150")

    # ── Test 2: Chain decay ──────────────────────────────────────────────────
    print("\n── Test 2: Chain decay ──")
    # Force _last_destruction_time far enough in the past relative to now
    var now: float = Time.get_ticks_msec() / 1000.0
    sm._last_destruction_time = now - 5.0  # 5s ago — past the 2s reset window
    sm._process(0.01)
    assert_eq(sm.chain_multiplier, 1.0, "chain resets to 1.0× after 2s idle")

    sm._on_phase_changed(1, 0, null)
    assert_eq(sm.chain_multiplier, 1.5, "new chain starts at 1.5× after reset")

    # ── Test 3: Near-capture escape ──────────────────────────────────────────
    print("\n── Test 3: Near-capture escape ──")
    sm.reset()
    assert_eq(sm.near_captures_escaped, 0, "no escapes yet")

    sm._on_tension_changed(0.8)
    assert_eq(sm.highest_tension_reached, 0.8, "highest_tension tracked")
    assert_true(sm._was_near_capture, "_was_near_capture set at tension >= 0.7")

    sm._on_tension_changed(0.2)
    assert_eq(sm.current_score, 500, "500 pts for near-capture escape")
    assert_eq(sm.near_captures_escaped, 1, "escape counter incremented")
    assert_false(sm._was_near_capture, "_was_near_capture reset after escape")

    # No double-count without re-entering near-capture
    sm._on_tension_changed(0.1)
    assert_eq(sm.near_captures_escaped, 1, "no double-count: _was_near_capture already false")

    # Second escape cycle
    sm._on_tension_changed(0.9)
    sm._on_tension_changed(0.1)
    assert_eq(sm.near_captures_escaped, 2, "second escape counted")
    assert_eq(sm.current_score, 1000, "two 500pt escapes = 1000")

    # ── Test 4: Momentum scoring ─────────────────────────────────────────────
    print("\n── Test 4: Momentum scoring ──")
    sm.reset()

    sm.add_momentum_time(0.5)
    assert_eq(sm.current_score, 0, "no points for < 1s momentum")

    sm.add_momentum_time(0.5)
    assert_eq(sm.current_score, 50, "50 pts for 1s of momentum")

    sm.add_momentum_time(2.0)
    assert_eq(sm.current_score, 150, "100 more pts for 2 more seconds")

    # ── Test 5: Score persistence ────────────────────────────────────────────
    print("\n── Test 5: Score persistence across scoring types ──")
    sm.reset()
    sm._on_phase_changed(1, 0, null)       # 150
    sm.add_momentum_time(1.0)               # +50 = 200
    sm._on_tension_changed(0.8)             # near-capture flag
    sm._on_tension_changed(0.2)             # +500 = 700
    assert_eq(sm.current_score, 700, "score persists: destruction + momentum + escape")

    print("\n=== ALL TESTS PASSED ===")


# ── Helpers ──

func assert_eq(actual: Variant, expected: Variant, label: String) -> void:
    if actual != expected:
        printerr("FAIL: %s — expected %s, got %s" % [label, str(expected), str(actual)])
        quit(1)
    print("  ✓ %s" % label)

func assert_true(condition: bool, label: String) -> void:
    if not condition:
        printerr("FAIL: %s — expected true" % label)
        quit(1)
    print("  ✓ %s" % label)

func assert_false(condition: bool, label: String) -> void:
    if condition:
        printerr("FAIL: %s — expected false" % label)
        quit(1)
    print("  ✓ %s" % label)
