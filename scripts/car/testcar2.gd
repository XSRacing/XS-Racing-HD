extends VehicleBody3D
## Simple car controller for VehicleBody3D (Godot 4.x).
##
## SETUP
##   1. Put this script on the VehicleBody3D that is the root of the car scene.
##   2. Make the VehicleWheel3D nodes direct children. Front wheels: tick "Use As Steering".
##   3. The car's nose must point towards +Z.
##   4. Player car: reads the Input Map (Accelerate, Brake, Handbrake, TurnLeft, TurnRight, Boost).
##      Reset (R) and Headlights (H) are created automatically if they are missing.
##   5. AI car: race_manager.gd sets is_player = false. The car then follows a Path3D
##      (set "Ai Path" below, or put the Path3D in the group "race_path").
##
## QUICK TUNING
##   Too slow ............ raise Engine Power or Max Speed Kmh
##   Wheelspin on launch . raise Friction Slip, or keep Traction Control on
##   Understeer .......... raise Steering > Max Steer Angle High Speed
##   Twitchy at speed .... lower Max Steer Angle High Speed, raise Stability
##   Rolls over .......... lower Center Of Mass Offset Y (more negative), raise Stability
##   Bouncy .............. raise Suspension > Damping
##   Bottoms out ......... raise Suspension > Stiffness
##   Won't drift ......... lower Handbrake Rear Grip

enum Drivetrain { RWD, FWD, AWD }

# ---------------------------------------------------------
# RACE INTERFACE (set by race_manager.gd)
# ---------------------------------------------------------
var is_player := true       # true keeps a lone test car drivable
var grid_position := 0
var can_race := true
var racer_name := ""
## ON = the AI drives this car even if it is the player (for example cruising after the finish).
var autopilot := false

# ---------------------------------------------------------
# PUBLIC STATE (read these from HUD scripts)
# ---------------------------------------------------------
var speed_kmh := 0.0
## Metres per second along the nose of the car. Negative when rolling backwards.
var forward_speed := 0.0
var boost_amount := 0.0
var is_boosting := false
var is_grounded := false

# ---------------------------------------------------------
# SETTINGS
# ---------------------------------------------------------
@export_group("Engine")
@export var drivetrain: Drivetrain = Drivetrain.RWD
## Push in newtons for each driven wheel.
@export_range(500.0, 20000.0, 50.0, "or_greater") var engine_power := 3500.0
@export_range(20.0, 600.0, 1.0, "or_greater", "suffix:km/h") var max_speed_kmh := 220.0
@export_range(5.0, 200.0, 1.0, "suffix:km/h") var reverse_max_speed_kmh := 50.0
## Cuts power when the driven wheels are spinning.
@export var traction_control := true

@export_group("Steering")
@export_range(1.0, 60.0, 0.5, "suffix:°") var max_steer_angle_low_speed := 32.0
@export_range(1.0, 60.0, 0.5, "suffix:°") var max_steer_angle_high_speed := 8.0
@export_range(10.0, 400.0, 1.0, "suffix:km/h") var steer_reduce_speed_kmh := 160.0
## How fast the wheels turn towards the input.
@export_range(0.1, 20.0, 0.1) var steer_speed := 3.0
## How fast the wheels return to centre.
@export_range(0.1, 20.0, 0.1) var steer_return_speed := 5.0
## Above 1 makes small stick movements gentler.
@export_range(0.5, 3.0, 0.05) var steer_input_exponent := 1.0
@export_range(0.0, 0.5, 0.01) var steering_deadzone := 0.05

@export_group("Brakes and Grip")
@export_range(0.0, 200.0, 0.5) var brake_force := 40.0
@export_range(0.5, 50.0, 0.1) var friction_slip := 10.5
## Rear grip left while the handbrake is held. Lower = more sliding.
@export_range(0.0, 1.0, 0.01) var handbrake_rear_grip := 0.35

@export_group("Chassis")
@export_range(100.0, 10000.0, 10.0, "or_greater", "suffix:kg") var mass_kg := 1000.0
@export var center_of_mass_offset := Vector3(0.0, -0.3, 0.0)
## Fights spinning and fishtailing. 0 = off.
@export_range(0.0, 3.0, 0.05) var stability := 1.0
## Pushes the car onto the road at speed.
@export_range(0.0, 5.0, 0.05) var downforce := 1.5
@export var brake_lights: Node3D
@export var reverse_lights: Node3D
@export var headlights: Node3D

@export_group("Suspension")
@export_range(0.01, 1.0, 0.01, "suffix:m") var rest_length := 0.15
@export_range(0.01, 1.0, 0.01, "suffix:m") var suspension_travel := 0.2
@export_range(1.0, 200.0, 0.5) var stiffness := 45.0
@export_range(0.0, 2.0, 0.01) var damping := 0.85
## Applied as a negative roll influence (extra anti-roll), like the old controller.
@export_range(0.0, 1.0, 0.01) var roll_influence := 0.1

@export_group("Boost")
@export var boost_enabled := true
@export_range(1.0, 1000.0, 1.0, "or_greater") var boost_capacity := 100.0
@export_range(0.0, 500.0, 0.5) var boost_drain_per_sec := 30.0
@export_range(0.0, 500.0, 0.5) var boost_regen_per_sec := 10.0
@export_range(0.0, 10.0, 0.1, "suffix:s") var boost_regen_delay := 1.5
@export_range(0.0, 100.0, 1.0) var boost_min_to_start := 15.0
## Extra forward push in newtons while boosting.
@export_range(0.0, 20000.0, 50.0, "or_greater") var boost_extra_force := 3000.0
@export_range(0.0, 200.0, 1.0, "suffix:km/h") var boost_speed_bonus_kmh := 40.0

@export_group("Recovery")
@export var auto_respawn_when_flipped := true
@export_range(0.5, 20.0, 0.5, "suffix:s") var flip_respawn_time := 3.0
@export var kill_plane_y := -50.0
@export_range(0.0, 5.0, 0.05, "suffix:m") var respawn_height := 1.0

@export_group("AI")
## Racing line. Leave empty to use the first node in the group "race_path".
@export var ai_path: Path3D
@export_range(0.1, 1.0, 0.01) var ai_skill := 0.85
@export_range(0.0, 0.5, 0.01) var ai_skill_variation := 0.08
## Each AI car picks a random sideways offset from the line up to this many metres.
@export_range(0.0, 10.0, 0.1, "suffix:m") var ai_lane_spread := 1.5
@export_range(2.0, 40.0, 0.5, "suffix:m") var ai_lookahead_min := 8.0
@export_range(0.0, 2.0, 0.05, "suffix:s") var ai_lookahead_time := 0.35
## Speed through the tightest bends.
@export_range(10.0, 200.0, 1.0, "suffix:km/h") var ai_corner_speed_kmh := 70.0
@export var ai_use_boost := true
## Seconds without moving before the AI car is put back on the line.
@export_range(1.0, 15.0, 0.5, "suffix:s") var ai_stuck_time := 3.0

@export_group("Camera")
## All Camera3D nodes under the car are found automatically (for example under a "Cameras" node).
## They are used in scene-tree order. The first one is the starting view.
@export var action_camera_next: StringName = &"CameraNext"
## Hold this to switch to the look-back camera.
@export var action_look_back: StringName = &"LookBack"
## Name of the rear-view camera. It is left out of the CameraNext cycle.
@export var look_back_camera_name := "LookBackCam"
## AI cars delete their cameras so only the player's are used.
@export var remove_camera_on_ai := true
@export_range(0.0, 40.0, 0.5, "suffix:°") var camera_fov_speed_gain := 14.0
@export_range(0.0, 40.0, 0.5, "suffix:°") var camera_fov_boost_kick := 8.0

@export_group("Audio")
@export var engine_audio: AudioStreamPlayer3D
@export_range(0.1, 3.0, 0.05) var engine_pitch_idle := 0.6
@export_range(0.1, 5.0, 0.05) var engine_pitch_max := 2.2
@export_range(-60.0, 6.0, 0.5, "suffix:dB") var engine_volume_idle_db := -9.0
@export_range(-60.0, 6.0, 0.5, "suffix:dB") var engine_volume_full_db := 0.0

# ---------------------------------------------------------
# INTERNAL STATE
# ---------------------------------------------------------
var _wheels: Array[VehicleWheel3D] = []
var _front: Array[VehicleWheel3D] = []
var _rear: Array[VehicleWheel3D] = []
var _traction: Array[VehicleWheel3D] = []
var _wheelbase := 2.6

var _throttle := 0.0
var _brake_in := 0.0
var _handbrake := 0.0
var _steer_input := 0.0
var _boost_held := false
var _drive := 0.0
var _brake_cmd := 0.0
var _reversing := false
var _rear_grip := 1.0
var _lights_on := false

var _boost_regen_timer := 0.0
var _pad_time := 0.0
var _pad_accel := 0.0
var _pad_speed_bonus := 0.0

var _flip_timer := 0.0
var _stuck_timer := 0.0
var _tp_pending := false
var _tp_transform := Transform3D.IDENTITY

var _ai_skill_eff := 0.85
var _ai_lane := 0.0
var _ai_warned := false

var _cams: Array[Camera3D] = []
var _cam_fovs: Array[float] = []
var _cam_index := 0
var _look_back_cam: Camera3D
var _looking_back := false
var _rpm_ratio := 0.0


func _ready() -> void:
    _ensure_action(&"Reset", KEY_R)
    _ensure_action(&"Headlights", KEY_H)
    _ensure_action(action_camera_next, KEY_C)
    _ensure_action(action_look_back, KEY_B)

    _collect_wheels()
    apply_settings()
    boost_amount = boost_capacity
    add_to_group("racer")

    if ai_path == null:
        ai_path = get_tree().get_first_node_in_group("race_path") as Path3D
    _ai_skill_eff = clampf(ai_skill + randf_range(-ai_skill_variation, ai_skill_variation), 0.1, 1.0)
    _ai_lane = randf_range(-ai_lane_spread, ai_lane_spread)

    _setup_cameras()


## Pushes the exported values onto the body and wheels.
## Called at start. Call it again yourself after changing values in code.
func apply_settings() -> void:
    mass = mass_kg
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
    center_of_mass = center_of_mass_offset

    _traction.clear()
    for w in _wheels:
        var is_front := _front.has(w)
        w.wheel_rest_length = rest_length
        w.suspension_travel = suspension_travel
        w.suspension_stiffness = stiffness
        w.suspension_max_force = mass_kg * 6.0
        w.damping_compression = damping - 0.02
        w.damping_relaxation = damping + 0.03
        w.wheel_roll_influence = -roll_influence
        w.wheel_friction_slip = friction_slip

        match drivetrain:
            Drivetrain.RWD:
                w.use_as_traction = not is_front
            Drivetrain.FWD:
                w.use_as_traction = is_front
            Drivetrain.AWD:
                w.use_as_traction = true
        if w.use_as_traction:
            _traction.append(w)


func _physics_process(delta: float) -> void:
    _update_state()
    _read_input(delta)
    _update_pedals()
    _update_steering(delta)
    _update_boost(delta)
    _update_drive()
    _update_brakes_and_grip(delta)
    _apply_forces(delta)
    _update_recovery(delta)
    _update_lights()


func _process(delta: float) -> void:
    _update_camera(delta)
    _update_audio(delta)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if _tp_pending:
        state.transform = _tp_transform
        state.linear_velocity = Vector3.ZERO
        state.angular_velocity = Vector3.ZERO
        _tp_pending = false


# ---------------------------------------------------------
# PUBLIC API
# ---------------------------------------------------------

## Called by race_manager.gd: false = hold on the grid, true = go.
func set_race_enabled(enabled: bool) -> void:
    can_race = enabled


## Called by boost_zone.gd. accel is in m/s², duration in seconds.
func apply_boost(accel: float, duration: float, speed_bonus_kmh: float = 40.0) -> void:
    _pad_accel = accel
    _pad_time = duration
    _pad_speed_bonus = speed_bonus_kmh


## Adds (or removes, if negative) nitro, for pickups.
func add_boost(amount: float) -> void:
    boost_amount = clampf(boost_amount + amount, 0.0, boost_capacity)


## Puts the car back upright with zero speed. The AI goes back to the nearest spot on its line.
func respawn() -> void:
    _flip_timer = 0.0
    _stuck_timer = 0.0

    var pos := global_position
    var forward := global_basis.z

    if _is_ai() and ai_path != null and ai_path.curve != null and ai_path.curve.get_baked_length() > 1.0:
        var curve := ai_path.curve
        var offset := curve.get_closest_offset(ai_path.to_local(global_position))
        pos = _path_point(curve, offset)
        forward = _path_point(curve, offset + 3.0) - pos

    forward.y = 0.0
    if forward.length() < 0.1:
        forward = Vector3.BACK
    forward = forward.normalized()

    _tp_transform = Transform3D(Basis.looking_at(-forward, Vector3.UP), pos + Vector3.UP * respawn_height)
    _tp_pending = true


# ---------------------------------------------------------
# SETUP HELPERS
# ---------------------------------------------------------

func _collect_wheels() -> void:
    _wheels.clear()
    _front.clear()
    _rear.clear()

    for child in get_children():
        if child is VehicleWheel3D:
            _wheels.append(child)

    for w in _wheels:
        if w.use_as_steering:
            _front.append(w)

    # No steering wheels ticked: treat the wheels at the nose (+Z) as the front.
    if _front.is_empty():
        for w in _wheels:
            if w.position.z > 0.0:
                w.use_as_steering = true
                _front.append(w)

    for w in _wheels:
        if not _front.has(w):
            _rear.append(w)

    if not _front.is_empty() and not _rear.is_empty():
        var front_z := 0.0
        var rear_z := 0.0
        for w in _front:
            front_z += w.position.z
        for w in _rear:
            rear_z += w.position.z
        _wheelbase = maxf(absf(front_z / float(_front.size()) - rear_z / float(_rear.size())), 0.5)


func _ensure_action(action: StringName, key: Key) -> void:
    if InputMap.has_action(action):
        return
    InputMap.add_action(action)
    var event := InputEventKey.new()
    event.physical_keycode = key
    InputMap.action_add_event(action, event)


func _is_ai() -> bool:
    return autopilot or not is_player


# ---------------------------------------------------------
# INPUT
# ---------------------------------------------------------

func _update_state() -> void:
    speed_kmh = linear_velocity.length() * 3.6
    forward_speed = linear_velocity.dot(global_basis.z)

    is_grounded = false
    for w in _wheels:
        if w.is_in_contact():
            is_grounded = true
            break


func _read_input(delta: float) -> void:
    _throttle = 0.0
    _brake_in = 0.0
    _handbrake = 0.0
    _steer_input = 0.0
    _boost_held = false

    if not can_race:     # holding on the grid
        return

    if _is_ai():
        _ai_update(delta)
        return

    _throttle = Input.get_action_strength("Accelerate")
    _brake_in = Input.get_action_strength("Brake")
    _handbrake = Input.get_action_strength("Handbrake")
    _boost_held = Input.is_action_pressed("Boost")

    var raw := Input.get_axis("TurnRight", "TurnLeft")    # positive = left
    if absf(raw) < steering_deadzone:
        raw = 0.0
    _steer_input = signf(raw) * pow(absf(raw), steer_input_exponent)

    if Input.is_action_just_pressed("Headlights"):
        _lights_on = not _lights_on
    if Input.is_action_just_pressed("Reset"):
        respawn()


func _update_pedals() -> void:
    _reversing = false

    if not can_race:
        _drive = 0.0
        _brake_cmd = 1.0
        return

    _drive = _throttle
    _brake_cmd = _brake_in

    if _throttle < 0.05 and _brake_in > 0.05 and forward_speed < 1.0 and not _is_ai():
        # The brake pedal doubles as reverse once the car has stopped.
        _reversing = true
        _drive = _brake_in
        _brake_cmd = 0.0
    elif _throttle > 0.05 and forward_speed < -1.0:
        # Rolling backwards: the gas pedal brakes first.
        _drive = 0.0
        _brake_cmd = _throttle


# ---------------------------------------------------------
# DRIVING
# ---------------------------------------------------------

func _max_steer_rad() -> float:
    var speed_factor := clampf(absf(forward_speed) * 3.6 / maxf(steer_reduce_speed_kmh, 1.0), 0.0, 1.0)
    return deg_to_rad(lerpf(max_steer_angle_low_speed, max_steer_angle_high_speed, speed_factor))


func _update_steering(delta: float) -> void:
    var target := _steer_input * _max_steer_rad()
    var rate := steer_return_speed if absf(target) < absf(steering) else steer_speed
    steering = move_toward(steering, target, rate * delta)


func _update_boost(delta: float) -> void:
    if not boost_enabled:
        is_boosting = false
        return

    var wants := _boost_held and _drive > 0.0 and not _reversing
    if is_boosting:
        if not wants or boost_amount <= 0.0:
            is_boosting = false
    elif wants and boost_amount >= boost_min_to_start:
        is_boosting = true

    if is_boosting:
        boost_amount = maxf(boost_amount - boost_drain_per_sec * delta, 0.0)
        _boost_regen_timer = boost_regen_delay
    else:
        _boost_regen_timer -= delta
        if _boost_regen_timer <= 0.0:
            boost_amount = minf(boost_amount + boost_regen_per_sec * delta, boost_capacity)


func _update_drive() -> void:
    var pool: Array[VehicleWheel3D] = _traction if not _traction.is_empty() else _wheels
    var force := 0.0

    if _drive > 0.0 and not pool.is_empty():
        var limit_kmh := reverse_max_speed_kmh if _reversing else max_speed_kmh
        if is_boosting:
            limit_kmh += boost_speed_bonus_kmh

        # Power fades out smoothly as the car approaches its top speed.
        var ratio := clampf(absf(forward_speed) * 3.6 / maxf(limit_kmh, 1.0), 0.0, 1.0)
        force = engine_power * _drive * (1.0 - pow(ratio, 4.0))

        if traction_control:
            var grip := 0.0
            for w in pool:
                grip += w.get_skidinfo()
            grip /= float(pool.size())
            if grip < 0.6:
                force *= lerpf(1.0, grip, 0.7)

        if _reversing:
            force = -force * 0.5

    engine_force = force


func _update_brakes_and_grip(delta: float) -> void:
    brake = _brake_cmd * brake_force

    # The handbrake drops rear grip so the tail slides.
    _rear_grip = move_toward(_rear_grip, lerpf(1.0, handbrake_rear_grip, _handbrake), 8.0 * delta)
    for w in _rear:
        w.wheel_friction_slip = friction_slip * _rear_grip


func _apply_forces(delta: float) -> void:
    if is_grounded:
        var speed := linear_velocity.length()
        apply_central_force(-global_basis.y * speed * speed * downforce)
        var yaw_rate := angular_velocity.dot(global_basis.y)
        apply_torque(-global_basis.y * yaw_rate * mass * stability)

    if is_boosting:
        apply_central_force(global_basis.z * boost_extra_force)

    if _pad_time > 0.0:
        _pad_time -= delta
        if forward_speed * 3.6 < max_speed_kmh + _pad_speed_bonus:
            apply_central_force(global_basis.z * _pad_accel * mass)


func _update_recovery(delta: float) -> void:
    if global_position.y < kill_plane_y:
        respawn()
        return

    var upside_down := global_basis.y.dot(Vector3.UP) < 0.25
    if auto_respawn_when_flipped and upside_down and speed_kmh < 15.0:
        _flip_timer += delta
        if _flip_timer >= flip_respawn_time:
            respawn()
    else:
        _flip_timer = 0.0


func _update_lights() -> void:
    if brake_lights:
        brake_lights.visible = _brake_cmd > 0.05 or _handbrake > 0.05
    if reverse_lights:
        reverse_lights.visible = _reversing
    if headlights:
        headlights.visible = _lights_on


# ---------------------------------------------------------
# AI (follows a closed Path3D, +Z forward)
# ---------------------------------------------------------

func _path_point(curve: Curve3D, offset: float) -> Vector3:
    return ai_path.to_global(curve.sample_baked(fposmod(offset, curve.get_baked_length())))


func _ai_update(delta: float) -> void:
    if ai_path == null or ai_path.curve == null or ai_path.curve.get_baked_length() < 1.0:
        if not _ai_warned:
            push_warning("%s: no usable Ai Path (assign it, or add the Path3D to group 'race_path')" % name)
            _ai_warned = true
        _brake_in = 1.0
        return

    var curve := ai_path.curve
    var offset := curve.get_closest_offset(ai_path.to_local(global_position))
    var speed := linear_velocity.length()
    var look := ai_lookahead_min + speed * ai_lookahead_time

    # Aim at a point ahead on the line, moved sideways into this car's lane.
    var target := _path_point(curve, offset + look)
    var heading := _path_point(curve, offset + look + 2.0) - target
    heading.y = 0.0
    if heading.length() > 0.01:
        target += heading.normalized().cross(Vector3.UP) * _ai_lane

    var local_target := to_local(target)
    var angle := atan2(local_target.x, local_target.z)    # positive = target is on the left

    # Pure pursuit: the wheel angle that curves the car onto the target.
    var wheel_angle := atan(2.0 * _wheelbase * sin(angle) / maxf(look, 1.0))
    _steer_input = clampf(wheel_angle / maxf(_max_steer_rad(), 0.01), -1.0, 1.0)

    # Look at how sharply the line bends further ahead and slow down for it.
    var p1 := _path_point(curve, offset + look)
    var p2 := _path_point(curve, offset + look * 2.5)
    var p3 := _path_point(curve, offset + look * 4.0)
    var d1 := (p2 - p1) * Vector3(1.0, 0.0, 1.0)
    var d2 := (p3 - p2) * Vector3(1.0, 0.0, 1.0)
    var bend := clampf(maxf(d1.angle_to(d2), absf(angle)) / 0.5, 0.0, 1.0)

    var cruise_kmh := max_speed_kmh * _ai_skill_eff
    var target_kmh := lerpf(cruise_kmh, minf(ai_corner_speed_kmh, cruise_kmh), bend)
    var diff := target_kmh - speed * 3.6

    if diff > 0.0:
        _throttle = clampf(diff / 8.0, 0.0, 1.0)
    else:
        _brake_in = clampf(-diff / 20.0, 0.0, 1.0)

    _boost_held = ai_use_boost and bend < 0.15 and diff > 5.0

    # Stuck against a wall or a car: go back to the line.
    if speed < 1.5 and _throttle > 0.3:
        _stuck_timer += delta
        if _stuck_timer >= ai_stuck_time:
            respawn()
    else:
        _stuck_timer = 0.0


# ---------------------------------------------------------
# CAMERAS
# ---------------------------------------------------------

func _setup_cameras() -> void:
    var found := find_children("*", "Camera3D", true, false)

    # AI cars: delete every camera (and with it any HUD labels parented to them).
    if not (is_player and not autopilot):
        for c in found:
            if remove_camera_on_ai:
                c.queue_free()
            else:
                (c as Camera3D).current = false
        return

    _cams.clear()
    _cam_fovs.clear()
    for c in found:
        if c.name == look_back_camera_name:
            _look_back_cam = c as Camera3D
        else:
            _cams.append(c as Camera3D)
            _cam_fovs.append((c as Camera3D).fov)

    if _cams.is_empty() and _look_back_cam != null:
        _cams.append(_look_back_cam)
        _cam_fovs.append(_look_back_cam.fov)
        _look_back_cam = null
    if _cams.is_empty():
        return
    _cams[0].make_current()


func _update_camera(delta: float) -> void:
    if _cams.is_empty():
        return

    # Look back while the button is held.
    var back := _look_back_cam != null and Input.is_action_pressed(action_look_back)
    if back != _looking_back:
        _looking_back = back
        if back:
            _look_back_cam.make_current()
        else:
            _cams[_cam_index].make_current()
    if back:
        return

    # Switch camera.
    if _cams.size() > 1 and Input.is_action_just_pressed(action_camera_next):
        _cams[_cam_index].fov = _cam_fovs[_cam_index]    # put the old camera's FOV back
        _cam_index = (_cam_index + 1) % _cams.size()
        _cams[_cam_index].make_current()

    # Widen the view with speed and boost.
    var speed_ratio := clampf(speed_kmh / maxf(max_speed_kmh, 1.0), 0.0, 1.0)
    var target_fov := _cam_fovs[_cam_index] + speed_ratio * camera_fov_speed_gain
    if is_boosting:
        target_fov += camera_fov_boost_kick
    var cam := _cams[_cam_index]
    cam.fov = lerpf(cam.fov, target_fov, 1.0 - exp(-4.0 * delta))


# ---------------------------------------------------------
# AUDIO
# ---------------------------------------------------------

func _update_audio(delta: float) -> void:
    if engine_audio == null:
        return

    # Fake a 5-speed gearbox from road speed: revs climb in each gear, then drop on the next.
    var gear_pos := minf(clampf(speed_kmh / maxf(max_speed_kmh, 1.0), 0.0, 1.0) * 5.0, 4.999)
    var target_rpm := lerpf(0.3, 1.0, gear_pos - floorf(gear_pos))
    target_rpm = maxf(target_rpm, _throttle * 0.5)
    _rpm_ratio = lerpf(_rpm_ratio, target_rpm, 1.0 - exp(-10.0 * delta))

    engine_audio.pitch_scale = lerpf(engine_pitch_idle, engine_pitch_max, _rpm_ratio)
    var engine_load := clampf(_throttle * 0.6 + _rpm_ratio * 0.4, 0.0, 1.0)
    engine_audio.volume_db = lerpf(engine_volume_idle_db, engine_volume_full_db, engine_load)