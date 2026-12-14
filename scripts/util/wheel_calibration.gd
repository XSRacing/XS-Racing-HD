extends Control
## Save to: res://scripts/ui/wheel_calibration.gd
## Opened by options_menu.gd ("Calibrate Racing Wheel..."). Builds its own UI.
##
## Hands-free wizard (you are sitting at a wheel, not a mouse). It never asks which axis is
## which: it watches every axis, notices the one that moved, and waits for you to hold the
## position for a moment before recording it.
##   1. Move the wheel         -> picks the device
##   2. Hands off              -> baseline of every axis
##   3. Full left / right / centre   -> steering axis + extents + centre
##   4. Throttle press / release     -> throttle axis, full + rest values
##   5. Brake press / release        -> brake axis (may share an axis with the throttle)
##   6. Verify with live bars, then Save
## Rest values for the pedals are read AFTER the first press on purpose: many wheels report
## 0 for a pedal until it has been touched once, which would give a wrong "rest" otherwise.

signal finished(saved: bool)

enum Step {
	PICK_DEVICE, BASELINE,
	STEER_LEFT, STEER_RIGHT, STEER_CENTER,
	THROTTLE_PRESS, THROTTLE_RELEASE,
	BRAKE_PRESS, BRAKE_RELEASE,
	VERIFY,
}

const AXES := 10                # JOY_AXIS_MAX
const MOVE_THRESHOLD := 0.4     # how far an axis must move to count as "that's the one"
const HOLD_SECONDS := 0.8       # how long to hold a position before it is recorded
const STABLE_EPS := 0.03        # axis jitter we ignore
const MIN_SPAN := 0.3           # smallest believable travel for a pedal

var _step := Step.PICK_DEVICE
var _device := -1
var _initial: Dictionary = {}   # device id -> axis readings when the wizard opened
var _rest := PackedFloat32Array()
var _prev := PackedFloat32Array()
var _cur := PackedFloat32Array()
var _stable := 0.0
var _hold_axis := -1
var _hold_val := 0.0
var _hold := 0.0
var _result: Dictionary = {}

var _msg: Label
var _device_label: Label
var _progress: ProgressBar
var _live: VBoxContainer
var _steer_bar: ProgressBar
var _throttle_bar: ProgressBar
var _brake_bar: ProgressBar
var _save_btn: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_set_step(Step.PICK_DEVICE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close(false)


func _input(event: InputEvent) -> void:
	# While measuring, wheel movement must not drive the menu focus or press buttons.
	if _step != Step.VERIFY and (event is InputEventJoypadMotion or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.85)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 0)
	center.add_child(panel)

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	margin.add_child(box)

	var title := Label.new()
	title.text = "RACING WHEEL CALIBRATION"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_msg = Label.new()
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size.x = 820
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_msg)

	_device_label = Label.new()
	_device_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_device_label)

	_progress = ProgressBar.new()
	_progress.min_value = 0.0
	_progress.max_value = 1.0
	_progress.show_percentage = false
	_progress.custom_minimum_size.y = 24
	box.add_child(_progress)

	_live = VBoxContainer.new()
	_live.add_theme_constant_override("separation", 10)
	_steer_bar = _live_bar("Steering", -1.0)
	_throttle_bar = _live_bar("Throttle", 0.0)
	_brake_bar = _live_bar("Brake", 0.0)
	box.add_child(_live)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 24)
	box.add_child(buttons)

	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(func() -> void: _close(false))
	buttons.add_child(cancel)

	var redo := Button.new()
	redo.text = "Start Over"
	redo.pressed.connect(func() -> void: _set_step(Step.PICK_DEVICE))
	buttons.add_child(redo)

	_save_btn = Button.new()
	_save_btn.text = "Save"
	_save_btn.pressed.connect(_save)
	buttons.add_child(_save_btn)

	cancel.grab_focus.call_deferred()


func _live_bar(label_text: String, lo: float) -> ProgressBar:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size.x = 160
	row.add_child(l)
	var bar := ProgressBar.new()
	bar.min_value = lo
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size.y = 24
	row.add_child(bar)
	_live.add_child(row)
	return bar


# ---------------------------------------------------------------- step machine

func _set_step(step: Step, note := "") -> void:
	_step = step
	_stable = 0.0
	_hold = 0.0
	_hold_axis = -1
	_progress.value = 0.0
	if _device >= 0:
		_prev = _read(_device)
	if step == Step.PICK_DEVICE:
		_device = -1
		_result.clear()
		_device_label.text = ""
		_initial.clear()
	var texts := {
		Step.PICK_DEVICE: "Turn your wheel (or press a pedal) so the game can tell which device to use.",
		Step.BASELINE: "Take your hands off the wheel and your feet off the pedals, and let everything settle.",
		Step.STEER_LEFT: "Turn the wheel fully LEFT and hold it there.",
		Step.STEER_RIGHT: "Now turn the wheel fully RIGHT and hold it there.",
		Step.STEER_CENTER: "Let go of the wheel and let it return to the centre.",
		Step.THROTTLE_PRESS: "Press the THROTTLE pedal all the way down and hold it.",
		Step.THROTTLE_RELEASE: "Release the throttle.",
		Step.BRAKE_PRESS: "Press the BRAKE pedal all the way down and hold it.",
		Step.BRAKE_RELEASE: "Release the brake.",
		Step.VERIFY: "Check the bars below. Turning right should fill the steering bar to the right. Save if it all looks correct, or Start Over.",
	}
	_msg.text = (note + "\n\n" if note != "" else "") + texts[step]
	_progress.visible = step != Step.VERIFY
	_live.visible = step == Step.VERIFY
	_save_btn.visible = step == Step.VERIFY


func _process(delta: float) -> void:
	match _step:
		Step.PICK_DEVICE:
			_pick_device()
		Step.BASELINE:
			if _wait_stable(delta, -1, 1.5):
				_rest = _cur.duplicate()
				_set_step(Step.STEER_LEFT)
		Step.STEER_LEFT:
			var hit := _detect_hold(delta, -1, [])
			if not hit.is_empty():
				_result["steer_axis"] = hit["axis"]
				_result["steer_left"] = hit["value"]
				_set_step(Step.STEER_RIGHT)
		Step.STEER_RIGHT:
			var axis: int = _result["steer_axis"]
			var left_dir := signf(_result["steer_left"] - _rest[axis])
			var hit := _detect_hold(delta, axis, [], {"axis": axis, "sign": left_dir})
			if not hit.is_empty():
				_result["steer_right"] = hit["value"]
				_set_step(Step.STEER_CENTER)
		Step.STEER_CENTER:
			var axis: int = _result["steer_axis"]
			if _wait_stable(delta, axis, 1.2, [_result["steer_left"], _result["steer_right"]]):
				_result["steer_center"] = _cur[axis]
				_set_step(Step.THROTTLE_PRESS)
		Step.THROTTLE_PRESS:
			var hit := _detect_hold(delta, -1, [_result["steer_axis"]])
			if not hit.is_empty():
				_result["throttle_axis"] = hit["axis"]
				_result["throttle_full"] = hit["value"]
				_set_step(Step.THROTTLE_RELEASE)
		Step.THROTTLE_RELEASE:
			var axis: int = _result["throttle_axis"]
			if _wait_stable(delta, axis, 1.0, [_result["throttle_full"]]):
				_result["throttle_rest"] = _cur[axis]
				if absf(_result["throttle_full"] - _result["throttle_rest"]) < MIN_SPAN:
					_set_step(Step.THROTTLE_PRESS, "That pedal barely moved. Try again.")
				else:
					_set_step(Step.BRAKE_PRESS)
		Step.BRAKE_PRESS:
			# Some wheels put throttle and brake on ONE axis (opposite directions), so the
			# throttle axis stays allowed here, but only when it moves the other way.
			var t_dir := signf(_result["throttle_full"] - _result["throttle_rest"])
			var hit := _detect_hold(delta, -1, [_result["steer_axis"]],
				{"axis": _result["throttle_axis"], "sign": t_dir})
			if not hit.is_empty():
				_result["brake_axis"] = hit["axis"]
				_result["brake_full"] = hit["value"]
				_set_step(Step.BRAKE_RELEASE)
		Step.BRAKE_RELEASE:
			var axis: int = _result["brake_axis"]
			if _wait_stable(delta, axis, 1.0, [_result["brake_full"]]):
				_result["brake_rest"] = _cur[axis]
				if absf(_result["brake_full"] - _result["brake_rest"]) < MIN_SPAN:
					_set_step(Step.BRAKE_PRESS, "That pedal barely moved. Try again.")
				else:
					_result["calibrated"] = true
					_set_step(Step.VERIFY)
		Step.VERIFY:
			_cur = _read(_device)
			_steer_bar.value = Wheel.steer_value(_cur[_result["steer_axis"]],
				_result["steer_center"], _result["steer_left"], _result["steer_right"])
			_throttle_bar.value = Wheel.pedal_value(_cur[_result["throttle_axis"]],
				_result["throttle_rest"], _result["throttle_full"])
			_brake_bar.value = Wheel.pedal_value(_cur[_result["brake_axis"]],
				_result["brake_rest"], _result["brake_full"])


# ---------------------------------------------------------------- measuring helpers

func _read(dev: int) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	for i in AXES:
		a.append(Input.get_joy_axis(dev, i as JoyAxis))
	return a


func _pick_device() -> void:
	var ids := Input.get_connected_joypads()
	if ids.is_empty():
		_device_label.text = "No controller detected. Plug in your wheel."
		return
	for id in ids:
		var now := _read(id)
		if not _initial.has(id):
			_initial[id] = now
			continue
		var start: PackedFloat32Array = _initial[id]
		for i in AXES:
			if absf(now[i] - start[i]) > 0.5:
				_device = id
				var device_name := Input.get_joy_name(id)
				_result["device_name"] = device_name
				_device_label.text = "Device: %s" % device_name
				_set_step(Step.BASELINE)
				return
	_device_label.text = "%d controller(s) detected." % ids.size()


## Waits until the given axis (or every axis when axis == -1) has stopped moving for
## `seconds`. `away_from` lists values the axis must NOT be near (e.g. still holding a
## full press). Leaves the latest readings in _cur.
func _wait_stable(delta: float, axis: int, seconds: float, away_from: Array = []) -> bool:
	_cur = _read(_device)
	var moved := 0.0
	for i in AXES:
		if axis >= 0 and i != axis:
			continue
		moved = maxf(moved, absf(_cur[i] - _prev[i]))
	_prev = _cur
	var ok := moved < STABLE_EPS
	if axis >= 0:
		for v in away_from:
			if absf(_cur[axis] - float(v)) < MIN_SPAN:
				ok = false
	_stable = _stable + delta if ok else 0.0
	_progress.value = clampf(_stable / seconds, 0.0, 1.0)
	return _stable >= seconds


## Finds the axis that moved furthest from its baseline and, once it has been held steady
## for HOLD_SECONDS, returns {"axis": int, "value": float}. Returns {} until then.
##  only      : restrict to one axis (-1 = any)
##  exclude   : axes to ignore completely
##  opposite  : {"axis": int, "sign": float} -> on that axis, ignore movement in that direction
func _detect_hold(delta: float, only: int, exclude: Array, opposite := {}) -> Dictionary:
	_cur = _read(_device)
	var best := -1
	var best_dev := 0.0
	for i in AXES:
		if (only >= 0 and i != only) or exclude.has(i):
			continue
		var d := _cur[i] - _rest[i]
		if not opposite.is_empty() and i == opposite["axis"] and signf(d) == opposite["sign"]:
			continue
		if absf(d) > absf(best_dev):
			best = i
			best_dev = d
	if best < 0 or absf(best_dev) < MOVE_THRESHOLD:
		_hold_axis = -1
		_hold = 0.0
		_progress.value = 0.0
		return {}
	if best != _hold_axis or absf(_cur[best] - _hold_val) > STABLE_EPS:
		_hold_axis = best
		_hold_val = _cur[best]
		_hold = 0.0
	else:
		_hold += delta
	_progress.value = clampf(_hold / HOLD_SECONDS, 0.0, 1.0)
	if _hold >= HOLD_SECONDS:
		var out := {"axis": best, "value": _cur[best]}
		_hold_axis = -1
		_hold = 0.0
		return out
	return {}


# ---------------------------------------------------------------- finish

func _save() -> void:
	for key in _result:
		Settings.set_value("wheel", key, _result[key], false)
	Settings.set_value("wheel", "enabled", true)
	Settings.save_settings()
	_close(true)


func _close(saved: bool) -> void:
	finished.emit(saved)
	queue_free()