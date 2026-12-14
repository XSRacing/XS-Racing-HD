extends Node
## Autoload name: Settings   (add it in Project Settings > Globals > Autoload, ABOVE Console)
## Save to: res://scripts/util/settings.gd
##
## One place that owns every player option: data, save/load (user://settings.cfg),
## applying to the engine, and small helpers the car / HUD / camera scripts call.
## The options menu only talks to this script.

signal changed(section: String, key: String, value: Variant)

## Two files, both in your custom user dir ("XS Racing"):
##  - GLOBAL_PATH  : things tied to this PC / hardware  -> video, audio, wheel calibration
##  - PROFILE_PATH : things tied to the player          -> controls, gameplay, accessibility, key bindings
## A second profile on the same PC therefore keeps its own steering feel and bindings
## but shares the monitor and speaker setup.
const GLOBAL_PATH := "user://settings.cfg"
const PROFILE_PATH := "user://settings_%s.cfg"
const GLOBAL_SECTIONS: Array[String] = ["video", "audio", "wheel"]
const VERSION := 2

## Key in settings -> bus name in default_bus_layout.tres (note: "Enviroment" is spelled
## the way your bus is spelled. If you fix the typo in the layout, fix it here too).
const BUSES := {
	"master": "Master",
	"music": "Music",
	"fx": "FX",
	"voice": "Voice",
	"car": "car",
	"environment": "Enviroment",
}

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160),
]

## Actions the player may rebind. Names must match your Input Map exactly.
const REMAPPABLE: Array[StringName] = [
	&"Accelerate", &"Brake", &"TurnLeft", &"TurnRight", &"Handbrake", &"Boost",
	&"ShiftUp", &"ShiftDown", &"CameraNext", &"LookBack", &"Reset", &"Headlights", &"Pause",
]

const STICK_ACTIONS: Array[StringName] = [&"TurnLeft", &"TurnRight", &"Accelerate", &"Brake"]

const DEFAULTS := {
	"video": {
		"window_mode": 0,      # 0 windowed, 1 fullscreen (borderless), 2 exclusive fullscreen
		"resolution": 2,       # index into RESOLUTIONS, used in windowed mode
		"vsync": true,
		"fps_cap": 120,        # 0 = unlimited (matches run/max_fps in project.godot)
		"msaa": 0,             # 0 off, 1 2x, 2 4x, 3 8x
		"render_scale": 1.0,   # hidden on the Compatibility renderer
		"fov_offset": 0.0,     # degrees added to each car camera's own FOV
	},
	"audio": {
		"master": 1.0, "music": 1.0, "fx": 1.0, "voice": 1.0, "car": 1.0, "environment": 1.0,
	},
	"controls": {
		"stick_deadzone": 0.2,   # same as the 0.2 already in your Input Map
		"steer_linearity": 1.0,  # multiplies the car's steer_input_exponent
		"vibration": 1.0,
	},
	"gameplay": {
		"abs_mode": 0,           # 0 car default, 1 always on, 2 off
		"traction_mode": 0,      # 0 car default, 1 always on, 2 off
		"speed_units": 0,        # 0 km/h, 1 mph, 2 m/s
		"default_camera": 0,     # index in the alphabetical camera list: Bonnet, Cockpit, Far
	},
	"accessibility": {
		"screen_shake": 1.0,     # multiplier on camera shake
		"speed_fov": true,       # FOV widening with speed
	},
	# Racing wheel. Written by the calibration wizard (wheel_calibration.gd), read by the
	# Wheel autoload (wheel.gd). Axis values are raw joypad axis readings.
	"wheel": {
		"enabled": false,
		"calibrated": false,
		"device_name": "",
		"steer_axis": 0, "steer_left": -1.0, "steer_center": 0.0, "steer_right": 1.0,
		"throttle_axis": 1, "throttle_rest": -1.0, "throttle_full": 1.0,
		"brake_axis": 2, "brake_rest": -1.0, "brake_full": 1.0,
	},
}

var _data: Dictionary = {}
var _profile_id := ""
var _base_db: Dictionary = {}        # bus name -> the dB you designed in the editor
var _default_events: Dictionary = {} # action -> Array[InputEvent] from the Input Map
var _saved_bindings: Dictionary = {} # action -> Array[Dictionary] from the config file
var _rebound: Dictionary = {}        # actions the player changed (only these get saved)
var _applied_bindings: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cache_bus_levels()
	_profile_id = _current_profile_id()
	var profile := get_node_or_null("/root/Profile")
	if profile and profile.has_signal("profile_changed"):
		profile.profile_changed.connect(_on_profile_changed)
	load_settings()
	reapply_bindings()
	apply_all()


# ---------------------------------------------------------------- public API

func get_value(section: String, key: String) -> Variant:
	return _data.get(section, {}).get(key, DEFAULTS[section][key])


func set_value(section: String, key: String, value: Variant, apply := true) -> void:
	_data[section][key] = value
	if apply:
		_apply(section, key)
	changed.emit(section, key, value)


func get_section(section: String) -> Dictionary:
	return _data.get(section, {}).duplicate()


func reset_section(section: String) -> void:
	for key in DEFAULTS[section]:
		set_value(section, key, DEFAULTS[section][key])


func apply_all() -> void:
	for section in _data:
		for key in _data[section]:
			_apply(section, key)


func is_compatibility_renderer() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Car scripts: `abs_enabled = Settings.resolve_assist("abs", abs_enabled)`
## Returns the player's forced choice, or the car's own value when set to "Car default".
func resolve_assist(assist: String, car_default: bool) -> bool:
	match int(get_value("gameplay", assist + "_mode")):
		1: return true
		2: return false
	return car_default


## HUD: `_speed_label.text = Settings.format_speed(v)`   (v in metres per second)
func format_speed(metres_per_second: float) -> String:
	match int(get_value("gameplay", "speed_units")):
		1: return "%d mph" % roundi(metres_per_second * 2.23694)
		2: return "%d m/s" % roundi(metres_per_second)
	return "%d km/h" % roundi(metres_per_second * 3.6)


## Controller rumble scaled by the Vibration option.
func rumble(device: int, weak: float, strong: float, duration: float) -> void:
	var scale: float = get_value("controls", "vibration")
	if scale > 0.0:
		Input.start_joy_vibration(device, clampf(weak * scale, 0.0, 1.0),
			clampf(strong * scale, 0.0, 1.0), duration)


# ---------------------------------------------------------------- save / load

func load_settings() -> void:
	_data = DEFAULTS.duplicate(true)
	var global_cfg := ConfigFile.new()
	global_cfg.load(GLOBAL_PATH)             # a missing file is fine: defaults are used
	_read_sections(global_cfg, false)

	var personal_cfg := ConfigFile.new()
	if personal_cfg.load(_personal_path()) != OK:
		# First run for this profile, or a file saved before profiles existed:
		# start from whatever the global file holds.
		personal_cfg = global_cfg
	_read_sections(personal_cfg, true)

	_saved_bindings.clear()
	if personal_cfg.has_section("bindings"):
		for action in personal_cfg.get_section_keys("bindings"):
			_saved_bindings[StringName(action)] = personal_cfg.get_value("bindings", action, [])


func save_settings() -> void:
	var global_cfg := ConfigFile.new()
	var personal_cfg := ConfigFile.new()
	global_cfg.set_value("meta", "version", VERSION)
	personal_cfg.set_value("meta", "version", VERSION)
	for section in _data:
		var cfg := global_cfg if GLOBAL_SECTIONS.has(section) else personal_cfg
		for key in _data[section]:
			cfg.set_value(section, key, _data[section][key])
	for action in _rebound:
		var arr: Array = []
		for e in InputMap.action_get_events(action):
			var d := _event_to_dict(e)
			if not d.is_empty():
				arr.append(d)
		personal_cfg.set_value("bindings", String(action), arr)
	global_cfg.save(GLOBAL_PATH)
	personal_cfg.save(_personal_path())


## personal == false reads the GLOBAL sections, true reads everything else.
func _read_sections(cfg: ConfigFile, personal: bool) -> void:
	for section in DEFAULTS:
		if GLOBAL_SECTIONS.has(section) == personal:
			continue
		for key in DEFAULTS[section]:
			var def: Variant = DEFAULTS[section][key]
			var v: Variant = cfg.get_value(section, key, def)
			if typeof(v) != typeof(def):
				v = float(v) if (def is float and v is int) else def
			_data[section][key] = v


func _current_profile_id() -> String:
	var profile := get_node_or_null("/root/Profile")
	if profile == null:
		return ""
	var id: String = str(profile.get("player_id"))
	return id.validate_filename()


func _personal_path() -> String:
	return PROFILE_PATH % (_profile_id if _profile_id != "" else "guest")


## Profile.profile_changed fires when a profile is created. A brand-new profile inherits
## the current settings (so nothing resets mid-menu); an existing one loads its own file.
func _on_profile_changed() -> void:
	var id := _current_profile_id()
	if id == _profile_id:
		return
	_profile_id = id
	if FileAccess.file_exists(_personal_path()):
		reset_bindings()
		load_settings()
		reapply_bindings()
		apply_all()
	else:
		save_settings()


# ---------------------------------------------------------------- key bindings

## Call again after a car spawns if Reset/Headlights are NOT in your Input Map
## (testcar2.gd creates missing actions at runtime). Safe to call any number of times.
func reapply_bindings() -> void:
	for action in REMAPPABLE:
		if not InputMap.has_action(action):
			continue
		if not _default_events.has(action):
			_default_events[action] = InputMap.action_get_events(action)
		if _applied_bindings.has(action) or not _saved_bindings.has(action):
			continue
		_applied_bindings[action] = true
		var events: Array = []
		for d in _saved_bindings[action]:
			var e := _dict_to_event(d)
			if e:
				events.append(e)
		InputMap.action_erase_events(action)
		for e in events:
			InputMap.action_add_event(action, e)
		_rebound[action] = true


func set_binding(action: StringName, event: InputEvent) -> void:
	# Take the input away from any other action so two actions never share it.
	for other in REMAPPABLE:
		if other == action or not InputMap.has_action(other):
			continue
		for old in InputMap.action_get_events(other):
			if _same_input(old, event):
				InputMap.action_erase_event(other, old)
				_rebound[other] = true
	# Replace this action's existing event of the same kind (keyboard vs gamepad).
	for old in InputMap.action_get_events(action):
		if _slot_of(old) == _slot_of(event):
			InputMap.action_erase_event(action, old)
	InputMap.action_add_event(action, event)
	_rebound[action] = true


func reset_bindings() -> void:
	for action in _default_events:
		InputMap.action_erase_events(action)
		for e in _default_events[action]:
			InputMap.action_add_event(action, e)
	_rebound.clear()
	_saved_bindings.clear()
	_applied_bindings.clear()


## slot is "key" or "pad".
func get_binding_text(action: StringName, slot: String) -> String:
	for e in InputMap.action_get_events(action):
		if _slot_of(e) == slot:
			return e.as_text().replace(" (Physical)", "")
	return "Unbound"


func _slot_of(e: InputEvent) -> String:
	if e is InputEventKey:
		return "key"
	if e is InputEventJoypadButton or e is InputEventJoypadMotion:
		return "pad"
	return "other"


func _same_input(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		return a.physical_keycode == b.physical_keycode and a.physical_keycode != 0
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return a.button_index == b.button_index
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		return a.axis == b.axis and signf(a.axis_value) == signf(b.axis_value)
	return false


func _event_to_dict(e: InputEvent) -> Dictionary:
	if e is InputEventKey:
		return {"t": "key", "pk": e.physical_keycode}
	if e is InputEventJoypadButton:
		return {"t": "btn", "i": e.button_index}
	if e is InputEventJoypadMotion:
		return {"t": "axis", "a": e.axis, "v": signf(e.axis_value)}
	return {}


func _dict_to_event(d: Variant) -> InputEvent:
	if not d is Dictionary:
		return null
	match d.get("t", ""):
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = int(d.get("pk", 0)) as Key
			return k
		"btn":
			var b := InputEventJoypadButton.new()
			b.button_index = int(d.get("i", 0)) as JoyButton
			return b
		"axis":
			var m := InputEventJoypadMotion.new()
			m.axis = int(d.get("a", 0)) as JoyAxis
			m.axis_value = float(d.get("v", 1.0))
			return m
	return null


# ---------------------------------------------------------------- applying

func _apply(section: String, key: String) -> void:
	match section:
		"video": _apply_video(key)
		"audio": _apply_audio(key)
		"controls": _apply_controls(key)
		# gameplay + accessibility are read on demand by the car / HUD / camera scripts.


func _apply_video(key: String) -> void:
	var v: Variant = _data["video"][key]
	match key:
		"window_mode", "resolution":
			_apply_window()
		"vsync":
			DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
		"fps_cap":
			Engine.max_fps = int(v)
		"msaa":
			get_viewport().msaa_3d = int(v) as Viewport.MSAA
		"render_scale":
			if not is_compatibility_renderer():
				get_viewport().scaling_3d_scale = float(v)


func _apply_window() -> void:
	var mode: int = _data["video"]["window_mode"]
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	match mode:
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var size: Vector2i = RESOLUTIONS[clampi(int(_data["video"]["resolution"]), 0, RESOLUTIONS.size() - 1)]
			DisplayServer.window_set_size(size)
			var rect := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			DisplayServer.window_set_position(rect.position + (rect.size - size) / 2)


func _cache_bus_levels() -> void:
	for key in BUSES:
		var idx := AudioServer.get_bus_index(BUSES[key])
		if idx >= 0:
			_base_db[BUSES[key]] = AudioServer.get_bus_volume_db(idx)


## The slider is an ATTENUATION on top of the level you mixed in the editor
## (Master -8.4 dB, car -2.9 dB, ...), so 100% always sounds exactly like your mix.
func _apply_audio(key: String) -> void:
	var bus_name: String = BUSES.get(key, "")
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var value: float = _data["audio"][key]
	AudioServer.set_bus_volume_db(idx, _base_db.get(bus_name, 0.0) + linear_to_db(maxf(value, 0.0001)))
	AudioServer.set_bus_mute(idx, value <= 0.001)


func _apply_controls(key: String) -> void:
	if key == "stick_deadzone":
		for action in STICK_ACTIONS:
			if InputMap.has_action(action):
				InputMap.action_set_deadzone(action, float(_data["controls"]["stick_deadzone"]))