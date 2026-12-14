extends Control
## Save to: res://scripts/ui/options_menu.gd
## Attach to the ROOT Control of res://scenes/ui/options/opt_root.tscn.
## Builds the whole menu in code (same approach as your HUD and Console), so the
## empty opt_audio / opt_control / opt_graphics / opt_profile stubs are not needed.
##
## Works from the main menu (set Back Scene) and in-race as an overlay (leave Back Scene
## empty: Back just closes it). Gamepad: D-pad/stick to move, A to press, B to go back,
## LB / RB to switch tabs.

## Scene to return to on Back, e.g. uid://ctd4dbp33wuir (menu.tscn). Empty = just close.
@export_file("*.tscn") var back_scene := ""
## Optional: your Clickuper font so the menu matches the rest of the game.
@export var ui_font: Font
@export var font_size := 28

const SECTIONS := ["video", "audio", "controls", "gameplay", "accessibility"]
const LABEL_W := 380.0

const PRETTY := {
	&"Accelerate": "Accelerate", &"Brake": "Brake / Reverse",
	&"TurnLeft": "Steer Left", &"TurnRight": "Steer Right",
	&"Handbrake": "Handbrake", &"Boost": "Boost",
	&"ShiftUp": "Shift Up", &"ShiftDown": "Shift Down",
	&"CameraNext": "Change Camera", &"LookBack": "Look Back",
	&"Reset": "Reset Car", &"Headlights": "Headlights", &"Pause": "Pause",
}

const WheelCalibration := preload("res://scripts/ui/wheel_calibration.gd")
const TRIAL_KEYS := ["window_mode", "resolution"]
const TRIAL_SECONDS := 10.0

var _tabs: TabContainer
var _main: Control                       # the menu itself; disabled while a modal is open
var _wizard: Control
var _trial_overlay: Control
var _trial_label: Label
var _trial_snapshot: Dictionary = {}     # values to go back to if the player doesn't confirm
var _trial_deadline_ms := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # so it works while the race is paused
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if ui_font:
		theme = Theme.new()
		theme.default_font = ui_font
	if theme == null:
		theme = Theme.new()
	theme.default_font_size = font_size
	set_process(false)    # only runs while the 10 second countdown is showing
	_build()


func _exit_tree() -> void:
	# Never leave the game in an unconfirmed display mode.
	for k in _trial_snapshot:
		Settings.set_value("video", k, _trial_snapshot[k])
	_trial_snapshot.clear()
	Settings.save_settings()


func _process(_delta: float) -> void:
	if _trial_overlay == null:
		set_process(false)
		return
	var left := ceili((_trial_deadline_ms - Time.get_ticks_msec()) / 1000.0)
	if left <= 0:
		_end_trial(false)
		return
	_trial_label.text = "Keep these display settings?\nReverting in %d seconds..." % left


func _unhandled_input(event: InputEvent) -> void:
	if _trial_overlay:                        # Esc / B during the countdown = revert
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_end_trial(false)
		return
	if _wizard:                               # the wizard handles its own input
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()
	elif event is InputEventJoypadButton and event.pressed and _tabs:
		var count := _tabs.get_tab_count()
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			_tabs.current_tab = wrapi(_tabs.current_tab - 1, 0, count)
		elif event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			_tabs.current_tab = wrapi(_tabs.current_tab + 1, 0, count)


# ---------------------------------------------------------------- layout

func _build(keep_tab := 0) -> void:
	for c in get_children():
		c.queue_free()

	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.8)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 80)
	add_child(margin)
	_main = margin

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	var title := Label.new()
	title.text = "OPTIONS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", font_size * 2)
	root.add_child(title)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)

	_build_graphics(_page("Graphics"))
	_build_audio(_page("Audio"))
	_build_controls(_page("Controls"))
	_build_gameplay(_page("Gameplay"))
	_build_accessibility(_page("Accessibility"))

	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	bar.add_theme_constant_override("separation", 24)
	root.add_child(bar)

	var reset := Button.new()
	reset.text = "Reset This Tab"
	reset.pressed.connect(_reset_current_tab)
	bar.add_child(reset)

	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(_back)
	bar.add_child(back)

	_tabs.current_tab = clampi(keep_tab, 0, _tabs.get_tab_count() - 1)
	_tabs.tab_changed.connect(func(_i: int) -> void: _focus_first.call_deferred())
	_focus_first.call_deferred()


func _page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 14)
	scroll.add_child(box)
	return box


func _focus_first() -> void:
	if _tabs == null or _tabs.get_current_tab_control() == null:
		return
	for c in _tabs.get_current_tab_control().find_children("*", "Control", true, false):
		if c.focus_mode == Control.FOCUS_ALL and c.is_visible_in_tree():
			c.grab_focus()
			return


func _back() -> void:
	Settings.save_settings()
	if back_scene != "":
		get_tree().change_scene_to_file(back_scene)
	else:
		queue_free()


func _reset_current_tab() -> void:
	var i := _tabs.current_tab
	Settings.reset_section(SECTIONS[i])
	if SECTIONS[i] == "controls":
		Settings.reset_bindings()
	_build(i)


# ---------------------------------------------------------------- row helpers

func _row(page: Control, text: String, control: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = LABEL_W
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	page.add_child(h)


func _header(page: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.4, 0.85, 1.0))
	page.add_child(l)


func _slider(page: Control, text: String, section: String, key: String,
		lo: float, hi: float, step: float, percent := false, suffix := "") -> void:
	var box := HBoxContainer.new()
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Settings.get_value(section, key)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.x = 320
	var val := Label.new()
	val.custom_minimum_size.x = 110
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.text = _fmt(s.value, step, percent, suffix)
	s.value_changed.connect(func(v: float) -> void:
		Settings.set_value(section, key, v)
		val.text = _fmt(v, step, percent, suffix))
	box.add_child(s)
	box.add_child(val)
	_row(page, text, box)


func _fmt(v: float, step: float, percent: bool, suffix: String) -> String:
	if percent:
		return "%d%%" % roundi(v * 100.0)
	return "%s%s" % [snappedf(v, step), suffix]


func _toggle(page: Control, text: String, section: String, key: String) -> void:
	var c := CheckButton.new()
	c.button_pressed = Settings.get_value(section, key)
	c.toggled.connect(func(on: bool) -> void: Settings.set_value(section, key, on))
	_row(page, text, c)


func _option(page: Control, text: String, section: String, key: String,
		labels: Array, values: Array = [], trial := false) -> void:
	var ob := OptionButton.new()
	for l in labels:
		ob.add_item(str(l))
	var cur: Variant = Settings.get_value(section, key)
	var idx: int = values.find(cur) if not values.is_empty() else int(cur)
	ob.select(maxi(idx, 0))
	ob.item_selected.connect(func(i: int) -> void:
		var v: Variant = values[i] if not values.is_empty() else i
		if trial:
			_change_with_trial(key, v)
		else:
			Settings.set_value(section, key, v))
	_row(page, text, ob)


# ---------------------------------------------------------------- tabs

func _build_graphics(p: VBoxContainer) -> void:
	_option(p, "Window Mode", "video", "window_mode",
		["Windowed", "Fullscreen", "Exclusive Fullscreen"], [], true)
	var res_labels: Array = []
	for r in Settings.RESOLUTIONS:
		res_labels.append("%d x %d" % [r.x, r.y])
	_option(p, "Resolution (windowed)", "video", "resolution", res_labels, [], true)
	_toggle(p, "VSync", "video", "vsync")
	_option(p, "FPS Limit", "video", "fps_cap",
		["30", "60", "120", "144", "165", "240", "Unlimited"], [30, 60, 120, 144, 165, 240, 0])
	_option(p, "Anti-Aliasing (MSAA)", "video", "msaa", ["Off", "2x", "4x", "8x"])
	if not Settings.is_compatibility_renderer():
		_slider(p, "Render Scale", "video", "render_scale", 0.5, 1.0, 0.05, true)
	_slider(p, "Field of View Offset", "video", "fov_offset", -15.0, 15.0, 1.0, false, "°")


func _build_audio(p: VBoxContainer) -> void:
	_slider(p, "Master", "audio", "master", 0.0, 1.0, 0.05, true)
	_slider(p, "Music", "audio", "music", 0.0, 1.0, 0.05, true)
	_slider(p, "Effects", "audio", "fx", 0.0, 1.0, 0.05, true)
	_slider(p, "Car / Engine", "audio", "car", 0.0, 1.0, 0.05, true)
	_slider(p, "Voice", "audio", "voice", 0.0, 1.0, 0.05, true)
	_slider(p, "Environment", "audio", "environment", 0.0, 1.0, 0.05, true)


func _build_controls(p: VBoxContainer) -> void:
	_slider(p, "Stick / Trigger Deadzone", "controls", "stick_deadzone", 0.0, 0.5, 0.01)
	_slider(p, "Steering Linearity", "controls", "steer_linearity", 0.5, 3.0, 0.05)
	_slider(p, "Vibration", "controls", "vibration", 0.0, 1.0, 0.05, true)

	_header(p, "Racing Wheel")
	_toggle(p, "Use Racing Wheel", "wheel", "enabled")
	var status := Label.new()
	status.text = ("Calibrated: %s" % Settings.get_value("wheel", "device_name")) \
		if Settings.get_value("wheel", "calibrated") else "Not calibrated"
	_row(p, "Status", status)
	var calibrate := Button.new()
	calibrate.text = "Calibrate Racing Wheel..."
	calibrate.pressed.connect(_open_wizard)
	p.add_child(calibrate)

	_header(p, "Key Bindings   (select, then press the new key or button; Esc cancels)")
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	for t in ["", "Keyboard", "Gamepad"]:
		var l := Label.new()
		l.text = t
		l.custom_minimum_size.x = LABEL_W if t == "" else 260.0
		head.add_child(l)
	p.add_child(head)

	for action in Settings.REMAPPABLE:
		if not InputMap.has_action(action):
			continue
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 20)
		pair.add_child(RebindButton.new(action, "key"))
		pair.add_child(RebindButton.new(action, "pad"))
		_row(p, PRETTY.get(action, String(action)), pair)

	var reset := Button.new()
	reset.text = "Reset Bindings"
	reset.pressed.connect(func() -> void:
		Settings.reset_bindings()
		get_tree().call_group("rebind_buttons", "refresh"))
	p.add_child(reset)


func _build_gameplay(p: VBoxContainer) -> void:
	_option(p, "ABS", "gameplay", "abs_mode", ["Car default", "Always on", "Off"])
	_option(p, "Traction Control", "gameplay", "traction_mode", ["Car default", "Always on", "Off"])
	_option(p, "Speed Units", "gameplay", "speed_units", ["km/h", "mph", "m/s"])
	_option(p, "Default Camera", "gameplay", "default_camera", ["Bonnet", "Cockpit", "Far"])


func _build_accessibility(p: VBoxContainer) -> void:
	_slider(p, "Camera Shake", "accessibility", "screen_shake", 0.0, 1.0, 0.05, true)
	_toggle(p, "Speed FOV Effect", "accessibility", "speed_fov")


# ---------------------------------------------------------------- modals

## Hides and disables the menu underneath so keyboard, mouse and gamepad focus
## can only reach the modal on top (hidden controls are skipped by focus navigation).
func _set_modal(on: bool) -> void:
	if _main:
		_main.visible = not on
		_main.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT


func _open_wizard() -> void:
	_set_modal(true)
	_wizard = WheelCalibration.new()
	_wizard.finished.connect(func(_saved: bool) -> void:
		_wizard = null
		_set_modal(false)
		_build(_tabs.current_tab))
	add_child(_wizard)


## Applies a window mode / resolution change immediately, then asks the player to confirm.
## If they don't (or can't see the screen), it reverts by itself after TRIAL_SECONDS.
func _change_with_trial(key: String, value: Variant) -> void:
	if _trial_snapshot.is_empty():
		for k in TRIAL_KEYS:
			_trial_snapshot[k] = Settings.get_value("video", k)
	Settings.set_value("video", key, value)
	_show_trial()


func _show_trial() -> void:
	if _trial_overlay:
		return
	_set_modal(true)
	_trial_deadline_ms = Time.get_ticks_msec() + int(TRIAL_SECONDS * 1000.0)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_trial_overlay = dim
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	margin.add_child(box)

	_trial_label = Label.new()
	_trial_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trial_label.custom_minimum_size.x = 640
	box.add_child(_trial_label)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 32)
	box.add_child(row)
	var keep := Button.new()
	keep.text = "Keep"
	keep.pressed.connect(_end_trial.bind(true))
	row.add_child(keep)
	var revert := Button.new()
	revert.text = "Revert"
	revert.pressed.connect(_end_trial.bind(false))
	row.add_child(revert)

	revert.grab_focus.call_deferred()   # the safe choice is the default one
	set_process(true)
	_process(0.0)


func _end_trial(keep: bool) -> void:
	if _trial_overlay == null:
		return
	_trial_overlay.queue_free()
	_trial_overlay = null
	if not keep:
		for k in _trial_snapshot:
			Settings.set_value("video", k, _trial_snapshot[k])
	_trial_snapshot.clear()
	set_process(false)
	_set_modal(false)
	_build(_tabs.current_tab)   # redraw the dropdowns with the values that actually stuck


# ---------------------------------------------------------------- rebind button

class RebindButton extends Button:
	var action: StringName
	var slot: String                 # "key" or "pad"
	var _listening := false

	func _init(a: StringName, s: String) -> void:
		action = a
		slot = s
		custom_minimum_size.x = 260.0

	func _ready() -> void:
		add_to_group("rebind_buttons")
		set_process_input(false)
		pressed.connect(_begin)
		refresh()

	func refresh() -> void:
		text = Settings.get_binding_text(action, slot)

	func _begin() -> void:
		text = "Press input..."
		await get_tree().process_frame   # so the press that opened this isn't captured
		_listening = true
		set_process_input(true)

	func _end() -> void:
		_listening = false
		set_process_input(false)
		get_tree().call_group("rebind_buttons", "refresh")

	func _input(event: InputEvent) -> void:
		if not _listening:
			return
		var new_event: InputEvent = null
		if slot == "key" and event is InputEventKey and event.pressed and not event.echo:
			get_viewport().set_input_as_handled()
			if event.physical_keycode == KEY_ESCAPE:
				_end()
				return
			if event.physical_keycode == 0:
				return
			var k := InputEventKey.new()
			k.physical_keycode = event.physical_keycode
			new_event = k
		elif slot == "pad" and event is InputEventJoypadButton and event.pressed:
			get_viewport().set_input_as_handled()
			var b := InputEventJoypadButton.new()
			b.button_index = event.button_index
			new_event = b
		elif slot == "pad" and event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
			get_viewport().set_input_as_handled()
			var m := InputEventJoypadMotion.new()
			m.axis = event.axis
			m.axis_value = signf(event.axis_value)
			new_event = m
		elif slot == "pad" and event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_end()
			return
		if new_event:
			Settings.set_binding(action, new_event)
			_end()