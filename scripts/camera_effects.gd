extends Node
## CameraEffects — Screen shake, hit-stop, and zoom pulse for visual polish.
## Attach to a Camera2D node. Call from anywhere via get_viewport().get_camera_2d().

var _base_position: Vector2
var _rng := RandomNumberGenerator.new()

# ── Screen shake state ────────────────────────────────────────────────────────
var _shake_intensity: float = 0.0
var _shake_duration: float = 0.0
var _shake_elapsed: float = 0.0
var _shake_active: bool = false

# ── Zoom pulse state ──────────────────────────────────────────────────────────
var _zoom_pulsing: bool = false
var _zoom_target: Vector2 = Vector2.ONE
var _zoom_original: Vector2 = Vector2.ONE
var _zoom_duration: float = 0.0
var _zoom_elapsed: float = 0.0


func _ready() -> void:
	var camera := get_parent() as Camera2D
	if camera:
		_base_position = camera.position
	_rng.randomize()


func _process(delta: float) -> void:
	var camera := get_parent() as Camera2D
	if camera == null:
		return

	# ── Screen shake with exponential decay ───────────────────────────────────
	if _shake_active:
		_shake_elapsed += delta
		if _shake_elapsed >= _shake_duration:
			_shake_active = false
			camera.position = _base_position
		else:
			var t: float = _shake_elapsed / _shake_duration
			var decay: float = (1.0 - t) * (1.0 - t)  # quadratic ease-out
			var offset := Vector2(
				_rng.randf_range(-1.0, 1.0),
				_rng.randf_range(-1.0, 1.0)
			) * _shake_intensity * decay
			camera.position = _base_position + offset

	# ── Zoom pulse: lerp to target then back ──────────────────────────────────
	if _zoom_pulsing:
		_zoom_elapsed += delta
		var t: float = _zoom_elapsed / _zoom_duration
		if t >= 1.0:
			camera.zoom = _zoom_original
			_zoom_pulsing = false
		else:
			# Sine curve: 0 → 1 → 0 over the duration
			var pulse_t: float = sin(t * PI)
			camera.zoom = _zoom_original.lerp(_zoom_target, pulse_t)


# ── Public API ────────────────────────────────────────────────────────────────

## Triggers camera shake with given intensity (pixel offset) and duration (seconds).
## Decays exponentially — strongest at the start, quickly settling.
func shake(intensity: float, duration: float) -> void:
	_shake_intensity = intensity
	_shake_duration = maxf(duration, 0.001)
	_shake_elapsed = 0.0
	_shake_active = true


## Brief hit-stop: freezes the game for `duration` seconds.
## Uses Engine.time_scale. Max duration is clamped to 0.08s to avoid unresponsiveness.
## The internal timer ignores time_scale so it can restore after the freeze.
func hit_stop(duration: float) -> void:
	duration = minf(duration, 0.08)
	if duration <= 0.0:
		return
	Engine.time_scale = 0.0
	# Use ignore_time_scale=true so the timer fires even during freeze
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0


## Smoothly pulses the camera zoom to `target_zoom` and back over `duration` seconds.
## e.g. zoom_pulse(1.1, 0.3) for a brief "crunch" in, zoom_pulse(0.95, 0.3) for a "whoosh" out.
func zoom_pulse(target_zoom: float, duration: float) -> void:
	var camera := get_parent() as Camera2D
	if camera == null:
		return
	_zoom_original = camera.zoom
	_zoom_target = Vector2(target_zoom, target_zoom)
	_zoom_duration = maxf(duration, 0.001)
	_zoom_elapsed = 0.0
	_zoom_pulsing = true
