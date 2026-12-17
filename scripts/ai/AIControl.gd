extends VehicleBody3D

## Racer interface (set by race_manager.gd)
var is_player := false
var grid_position := 0
var can_race := false

## Racing line (set by race_manager.gd from its "Ai Path" export)
@export var path: Path3D
@export var max_engine_force := 1200.0
@export var max_steer := 0.5            # Radians.
@export var look_ahead := 12.0          # Metres along the path.
@export var max_speed := 40.0           # m/s.
@export var corner_speed_factor := 25.0

var curve: Curve3D


func set_race_enabled(enabled: bool) -> void:
	can_race = enabled


func _ready() -> void:
	if path == null:
		push_warning("AIControl: no path assigned on " + name)
		return
	curve = path.curve


func _physics_process(delta: float) -> void:
	# Hold on the grid until the countdown finishes.
	if not can_race or curve == null:
		engine_force = 0.0
		brake = 30.0
		return

	# Find where we are on the path.
	var local_pos = path.to_local(global_position)
	var closest = curve.get_closest_offset(local_pos)
	var length = curve.get_baked_length()

	# Target point ahead (look further ahead at speed).
	var speed = linear_velocity.length()
	var target_offset = fposmod(closest + look_ahead + speed * 0.3, length)
	var target = path.to_global(curve.sample_baked(target_offset))

	# Steering: angle to target in the car's local space (+Z is forward here).
	var local_target = to_local(target)
	var angle = atan2(local_target.x, local_target.z)
	steering = move_toward(steering, clamp(angle, -max_steer, max_steer), 3.0 * delta)

	# Speed control.
	var target_speed = clamp(max_speed - abs(angle) * corner_speed_factor, 10.0, max_speed)
	if speed < target_speed:
		engine_force = max_engine_force
		brake = 0.0
	else:
		engine_force = 0.0
		brake = 20.0