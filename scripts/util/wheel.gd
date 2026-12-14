extends Node
## Autoload name: Wheel   (add it AFTER Settings in the autoload list)
## Save to: res://scripts/util/wheel.gd
##
## Reads a calibrated racing wheel straight from the joypad axes and exposes clean values:
##   Wheel.active    true when enabled + calibrated + the device is plugged in
##   Wheel.steer     -1 (full left) .. +1 (full right)
##   Wheel.throttle  0 .. 1
##   Wheel.brake     0 .. 1
## The car reads these instead of the Input Map while Wheel.active is true, so the raw
## wheel axes never fight with your stick/trigger bindings. Wheel BUTTONS (paddles, etc.)
## are ordinary joypad buttons and can be rebound in Options > Controls.

var active := false
var device := -1
var steer := 0.0
var throttle := 0.0
var brake := 0.0

var _cfg: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.changed.connect(_on_setting_changed)
	Input.joy_connection_changed.connect(func(_id: int, _connected: bool) -> void: _refresh_device())
	_reload()


func _physics_process(_delta: float) -> void:
	if not active:
		steer = 0.0
		throttle = 0.0
		brake = 0.0
		return
	steer = steer_value(_axis(_cfg["steer_axis"]), _cfg["steer_center"], _cfg["steer_left"], _cfg["steer_right"])
	throttle = pedal_value(_axis(_cfg["throttle_axis"]), _cfg["throttle_rest"], _cfg["throttle_full"])
	brake = pedal_value(_axis(_cfg["brake_axis"]), _cfg["brake_rest"], _cfg["brake_full"])


## Steering: maps the raw axis around the calibrated centre so full left / full right
## each reach exactly -1 / +1, even on wheels whose two halves are not symmetrical.
func steer_value(v: float, center: float, left: float, right: float) -> float:
	var d := v - center
	var r := right - center
	var l := left - center
	var out := 0.0
	if d * r > 0.0:
		out = d / r
	elif l != 0.0:
		out = -d / l
	return clampf(out, -1.0, 1.0)


## Pedal: 0 at the calibrated rest value, 1 at the calibrated full-press value.
## Works for inverted pedals (rest +1, full -1) because it divides by the signed span.
func pedal_value(v: float, rest: float, full: float) -> float:
	var span := full - rest
	if absf(span) < 0.05:
		return 0.0
	var t := clampf((v - rest) / span, 0.0, 1.0)
	return 0.0 if t < 0.02 else t


func _axis(index: Variant) -> float:
	return Input.get_joy_axis(device, int(index) as JoyAxis)


func _on_setting_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "wheel":
		_reload()


func _reload() -> void:
	_cfg = Settings.get_section("wheel")
	_refresh_device()


func _refresh_device() -> void:
	device = -1
	active = false
	if not (_cfg.get("enabled", false) and _cfg.get("calibrated", false)):
		return
	for id in Input.get_connected_joypads():
		if Input.get_joy_name(id) == _cfg.get("device_name", ""):
			device = id
			break
	active = device >= 0