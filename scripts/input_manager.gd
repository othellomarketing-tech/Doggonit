extends Node
## InputManager — Unified input abstraction layer for Doggonit.
##
## Handles keyboard (WASD/Arrows), gamepad (analog stick), and touch (virtual joystick)
## through Godot's InputMap, exposing a single normalized move_vector and action map.
## Autoloaded: available globally as InputManager.

signal input_changed(move_vector: Vector2, actions: Dictionary)

## Current movement input vector (normalized, world-space).
var move_vector := Vector2.ZERO

## Current action states: { "interact": bool, "ability": bool, "pause": bool }
var actions := {
    "interact": false,
    "ability": false,
    "dodge": false,
    "pause": false,
}

## If true, input processing is suspended (e.g., during cutscenes).
var suspended := false

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_delta: float) -> void:
    if suspended:
        return
    _update_move_vector()
    _update_actions()
    input_changed.emit(move_vector, actions.duplicate())

func _update_move_vector() -> void:
    # Keyboard + gamepad via InputMap actions
    var raw := Input.get_vector(
        "move_left", "move_right",
        "move_up", "move_down"
    )
    move_vector = raw if raw.length() <= 1.0 else raw.normalized()

func _update_actions() -> void:
    actions["interact"] = Input.is_action_just_pressed("interact")
    actions["ability"] = Input.is_action_just_pressed("ability")
    actions["dodge"] = Input.is_action_just_pressed("dodge")
    actions["pause"] = Input.is_action_just_pressed("pause")

## Returns the current movement vector (for polling systems).
func get_move_vector() -> Vector2:
    return move_vector

## Returns true if the named action was just pressed this frame.
func is_action_just_pressed(action_name: String) -> bool:
    return actions.get(action_name, false)

## Suspends or resumes input processing.
func set_suspended(value: bool) -> void:
    suspended = value
    if suspended:
        move_vector = Vector2.ZERO
        for key in actions:
            actions[key] = false
