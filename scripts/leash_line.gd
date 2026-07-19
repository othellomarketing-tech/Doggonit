extends Node2D
## LeashLine — Visual renderer for the leash.
##
## Draws a bezier-curved line from pursuer to leash tip each frame.
## Color and width change based on tension and state.

# ── Current values (updated each frame by LeashController) ────────────────────

var _pursuer_pos: Vector2 = Vector2.ZERO
var _tip_pos: Vector2 = Vector2.ZERO
var _tension: float = 0.0
var _state: int = 0  ## LeashController.State enum value

# ── Visual params ──────────────────────────────────────────────────────────────

## Base line width in pixels.
const BASE_WIDTH: float = 3.0

## Maximum line width during capturing.
const MAX_WIDTH: float = 5.0

## How much the line sags (0.0 = straight, 1.0 = deep curve).
const SAG_AMOUNT: float = 0.15

## Number of segments for the bezier curve (higher = smoother).
const CURVE_SEGMENTS: int = 32

# ── Colors ─────────────────────────────────────────────────────────────────────

const COLOR_IDLE: Color       = Color(0.3, 0.3, 0.3, 0.5)     ## Gray, transparent
const COLOR_CONNECTED_LO: Color = Color(0.2, 0.8, 0.2, 0.8)    ## Green
const COLOR_CONNECTED_MID: Color = Color(0.9, 0.9, 0.2, 0.85)  ## Yellow
const COLOR_CAPTURING: Color  = Color(1.0, 0.2, 0.1, 0.9)      ## Red
const COLOR_CAPTURED: Color   = Color(1.0, 0.0, 0.0, 1.0)      ## Bright red, full alpha


## Called by LeashController each frame to push latest data.
func update_line(pursuer_pos: Vector2, tip_pos: Vector2, tension: float, state: int) -> void:
	_pursuer_pos = pursuer_pos
	_tip_pos = tip_pos
	_tension = tension
	_state = state
	queue_redraw()


func _draw() -> void:
	var start: Vector2 = to_local(_pursuer_pos)
	var end: Vector2 = to_local(_tip_pos)

	# Determine color based on state and tension
	var color: Color
	var state_enum = _state  # matches LeashController.State

	# State values: IDLE=0, CASTING=1, CONNECTED=2, CAPTURING=3, CAPTURED=4
	match state_enum:
		0:  # IDLE
			color = COLOR_IDLE
		1:  # CASTING
			color = COLOR_IDLE.lerp(COLOR_CONNECTED_LO, 0.3)
		2:  # CONNECTED
			# Lerp from green to yellow based on tension (0.0 → 0.4 range)
			var t: float = clampf(_tension / 0.4, 0.0, 1.0)
			color = COLOR_CONNECTED_LO.lerp(COLOR_CONNECTED_MID, t)
		3:  # CAPTURING
			# Lerp from yellow to red based on tension (0.4 → 1.0 range)
			var ct: float = clampf((_tension - 0.4) / 0.6, 0.0, 1.0)
			color = COLOR_CONNECTED_MID.lerp(COLOR_CAPTURING, ct)
		4:  # CAPTURED
			color = COLOR_CAPTURED
		_:
			color = COLOR_IDLE

	# Determine width
	var width: float = BASE_WIDTH
	if state_enum == 3:  # CAPTURING
		width = lerpf(BASE_WIDTH, MAX_WIDTH, _tension)
	elif state_enum == 4:  # CAPTURED
		width = MAX_WIDTH

	# Draw bezier-curved line with sag
	var mid: Vector2 = (start + end) * 0.5
	# Sag is perpendicular to the line, downward
	var line_dir: Vector2 = (end - start).normalized()
	var sag_dir: Vector2 = Vector2(line_dir.y, -line_dir.x)  # perpendicular
	var sag_length: float = (start.distance_to(end)) * SAG_AMOUNT
	var control: Vector2 = mid + sag_dir * sag_length

	# Draw the curve using multiple line segments
	var points: PackedVector2Array = PackedVector2Array()
	for i: int in range(CURVE_SEGMENTS + 1):
		var t_val: float = float(i) / float(CURVE_SEGMENTS)
		var pt: Vector2 = _quadratic_bezier(start, control, end, t_val)
		points.append(pt)

	# Draw polyline with anti-aliased width
	draw_polyline(points, color, width, true)


## Quadratic bezier: B(t) = (1-t)² * P0 + 2(1-t)t * P1 + t² * P2
func _quadratic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var u: float = 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2
