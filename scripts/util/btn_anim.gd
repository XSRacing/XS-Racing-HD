extends Button

signal scene_requested(scene_path: String)

@export_group("Motion & Response")
@export var anim_speed: float = 14.0
@export var flash_decay_speed: float = 8.0
@export var hover_glitch_burst: float = 0.12
@export var press_glitch_burst: float = 0.35

@export_group("Reveal & Bounds")
@export var sync_bounds_on_resize: bool = true
@export var auto_reveal_on_ready: bool = false
@export var reveal_duration: float = 0.65

@export_group("Audio")
@export var hover_sound: AudioStream
@export var press_sound: AudioStream
@export var pitch_jitter: float = 0.06
@export var hover_volume_db: float = -4.0
@export var press_volume_db: float = 0.0
@export var audio_bus: StringName = &"Master"

@export_group("Navigation")
@export_file("*.tscn") var target_scene: String = ""
@export var quit_on_press: bool = false
@export var quit_delay: float = 0.15

var _target_hover: float = 0.0
var _target_press: float = 0.0
var _hover: float = 0.0
var _press: float = 0.0
var _press_flash: float = 0.0
var _glitch: float = 0.0

var _hover_player: AudioStreamPlayer
var _press_player: AudioStreamPlayer


func _ready() -> void:
    flat = true
    _setup_audio_players()

    mouse_entered.connect(_on_mouse_entered)
    mouse_exited.connect(_on_mouse_exited)
    focus_entered.connect(_on_mouse_entered)
    focus_exited.connect(_on_mouse_exited)
    button_down.connect(_on_button_down)
    button_up.connect(_on_button_up)
    pressed.connect(_on_pressed)

    if sync_bounds_on_resize:
        resized.connect(_sync_shader_bounds)
        _sync_shader_bounds()

    var mat := _get_shader_material()
    if mat:
        mat.set_shader_parameter("hover_amount", 0.0)
        mat.set_shader_parameter("press_amount", 0.0)
        mat.set_shader_parameter("press_flash", 0.0)
        mat.set_shader_parameter("glitch_amount", 0.0)

    if auto_reveal_on_ready:
        play_reveal(reveal_duration)


func _process(delta: float) -> void:
    var blend := clampf(delta * anim_speed, 0.0, 1.0)
    _hover = lerpf(_hover, _target_hover, blend)
    _press = lerpf(_press, _target_press, blend)

    _press_flash = maxf(0.0, _press_flash - delta * flash_decay_speed)
    var base_glitch := _hover * hover_glitch_burst + _press * press_glitch_burst
    _glitch = lerpf(_glitch, base_glitch, clampf(delta * 10.0, 0.0, 1.0))

    var mat := _get_shader_material()
    if mat:
        mat.set_shader_parameter("hover_amount", _hover)
        mat.set_shader_parameter("press_amount", _press)
        mat.set_shader_parameter("press_flash", _press_flash)
        mat.set_shader_parameter("glitch_amount", _glitch)


func play_reveal(duration: float = 0.65) -> void:
    var mat := _get_shader_material()
    if not mat:
        return

    mat.set_shader_parameter("scan_wipe", 0.0)
    var tween := create_tween()
    tween.tween_property(mat, "shader_parameter/scan_wipe", 1.0, duration)\
        .set_trans(Tween.TRANS_CUBIC)\
        .set_ease(Tween.EASE_OUT)


func trigger_glitch(intensity: float = 0.75, duration: float = 0.25) -> void:
    var mat := _get_shader_material()
    if not mat:
        return

    var tween := create_tween()
    tween.tween_method(
        func(val: float) -> void:
            _glitch = maxf(_glitch, val)
            mat.set_shader_parameter("glitch_amount", _glitch),
        intensity,
        0.0,
        duration
    ).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)


func _setup_audio_players() -> void:
    if hover_sound:
        _hover_player = AudioStreamPlayer.new()
        _hover_player.stream = hover_sound
        _hover_player.volume_db = hover_volume_db
        _hover_player.bus = audio_bus
        add_child(_hover_player)

    if press_sound:
        _press_player = AudioStreamPlayer.new()
        _press_player.stream = press_sound
        _press_player.volume_db = press_volume_db
        _press_player.bus = audio_bus
        add_child(_press_player)


func _play_with_pitch_variation(player: AudioStreamPlayer) -> void:
    if not player or not player.stream:
        return
    var jitter := randf_range(-pitch_jitter, pitch_jitter)
    player.pitch_scale = maxf(0.1, 1.0 + jitter)
    player.play()


func _on_mouse_entered() -> void:
    if _target_hover < 0.5:
        _play_with_pitch_variation(_hover_player)
    _target_hover = 1.0


func _on_mouse_exited() -> void:
    _target_hover = 0.0
    _target_press = 0.0


func _on_button_down() -> void:
    _target_press = 1.0
    _press_flash = 1.0
    _play_with_pitch_variation(_press_player)


func _on_button_up() -> void:
    _target_press = 0.0


func _on_pressed() -> void:
    if quit_on_press:
        # Short delay so the press sound can play before the game closes.
        await get_tree().create_timer(quit_delay).timeout
        get_tree().quit()
        return

    if target_scene.is_empty():
        return

    # Always announce the request so a parent/manager can handle it
    # (e.g. a persistent root scene that swaps children).
    scene_requested.emit(target_scene)

    # If nothing is listening, change the scene directly.
    if scene_requested.get_connections().is_empty():
        _change_scene(target_scene)


func _change_scene(path: String) -> void:
    if not ResourceLoader.exists(path):
        push_warning("btn_anim: target scene not found: %s" % path)
        return
    get_tree().change_scene_to_file(path)


func _sync_shader_bounds() -> void:
    var mat := _get_shader_material()
    if mat and mat.shader and _has_uniform(mat, "text_bounds_px"):
        mat.set_shader_parameter("text_bounds_px", size)


func _get_shader_material() -> ShaderMaterial:
    return material as ShaderMaterial


func _has_uniform(mat: ShaderMaterial, uniform_name: StringName) -> bool:
    for param in mat.shader.get_shader_uniform_list():
        if param.get("name") == uniform_name:
            return true
    return false
