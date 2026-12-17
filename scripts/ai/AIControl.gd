extends VehicleBody3D

@export var path: Path3D 
@export var max_engine_force := 1200.0 
@export var max_steer := 0.5 			# Radians. 
@export var look_ahead := 12.0 			# Metres along the path.
@export var max_speed := 40.0 			# M/S (Metres Per Second).
@export var corner_speed_factor := 25.0

var curve: Curve3D 
var progress := 0.0

func _ready():
# Finds the path 
	var local_pos = path.to_local(global_position)
	var closest = curve.get_closest_offset(local_pos)
	var length = curve.get_baked_length() 
# Targets point ahead 	
	var target_offset = fposmod(closest + look_ahead, length)
	var target = path.to_global(curve.sample_baked(target_offset))
# Steering (angle to target in car's local space) 
	var local_target = to_local(target)
	var angle = atan2(local_target.x, -local_target.z) #-Z is forward
	steering = move_toward(steering, clamp(angle, -max_steer, max_steer), 3.0 * delta) 
# Speed Control 
	var speed = linear_velocity.length() 
	var target_speed = clamp(max_speed - abs(angle) * corner_speed_factor, 10.0, max_speed)
	
	if speed < target_speed:
		engine_force = max_engine_force 
		brake = 0.0 
	else: 
		engine_force = 0.0 
		brake = 20.0 