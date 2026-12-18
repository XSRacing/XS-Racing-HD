extends Node3D
## Put this on your root Node3D (or any node in the scene).
## Spawns 1 player + AI on the grid in random order, runs a countdown, then releases them.
## Works for both car races (VehicleBody3D) and on-foot races (CharacterBody3D).
##
## Every racer scene needs these on its script:
##   var is_player := false
##   var grid_position := 0
##   var can_race := false
##   func set_race_enabled(enabled: bool) -> void

@export var car_scene: PackedScene
@export var runner_scene: PackedScene
@export var player_car_scene: PackedScene
@export var player_runner_scene: PackedScene

## Node that holds the car grid Marker3D slots (your "road" node is fine, only Marker3Ds are used)
@export var car_grid: Node
## Node that holds the foot-race slots. Leave empty to reuse the car grid.
@export var foot_grid: Node

## Racing line the AI cars follow (drag your Path3D here)
@export var ai_path: Path3D

## Height added to each slot so wheels/feet don't spawn inside the road
@export var spawn_height := 0.5
@export var ai_count := 5
## Your car's visible front is +Z. If the grid markers point their -Z down the track,
## leave this on so cars are turned around when placed.
@export var car_faces_plus_z := true
@export var countdown_seconds := 3
@export var total_laps := 3

signal countdown_tick(value: int)   # 3, 2, 1, then 0 = GO
signal race_started

var racers: Array = []
var _lap_manager: Node
var _player_hud: CanvasLayer = null


func _ready() -> void:
    _lap_manager = get_tree().get_first_node_in_group("lap_manager")
    if _lap_manager == null:
        push_warning("RaceManager: no node in group 'lap_manager' found")
    start_race(false)   # false = cars, true = on foot


func _connect_lap_manager() -> void:
    if _lap_manager == null:
        return

    if _lap_manager.lap_completed.is_connected(_on_lap_completed):
        return

    _lap_manager.lap_completed.connect(_on_lap_completed)
    _lap_manager.positions_changed.connect(_on_positions_changed)
    _lap_manager.race_finished.connect(_on_race_finished)


func _get_player_hud() -> CanvasLayer:
    if _player_hud and is_instance_valid(_player_hud):
        return _player_hud

    for racer in racers:
        if racer.is_player:
            _player_hud = racer.get_node_or_null("HUD") as CanvasLayer
            return _player_hud
    return null


func update_hud_positions() -> void:
    var hud := _get_player_hud()
    if not hud:
        return

    # Prefer lap_manager order when available
    if _lap_manager and _lap_manager.order.size() > 0:
        for i in _lap_manager.order.size():
            var racer = _lap_manager.order[i]
            if racer.is_player:
                if hud.has_method("set_position"):
                    hud.set_position(i + 1)
                return

    # Fallback: grid / spawn order
    for i in racers.size():
        var car = racers[i]
        if car.is_player:
            if hud.has_method("set_position"):
                hud.set_position(i + 1)
            return


func _on_lap_completed(lap: int, _time: float, _is_best: bool, _delta: float) -> void:
    var hud := _get_player_hud()
    if not hud:
        return

    var total := total_laps
    if _lap_manager:
        total = _lap_manager.total_laps

    # lap = laps finished; show next lap number (capped at total)
    var display_lap := clampi(lap + 1, 1, total)
    if lap >= total:
        display_lap = total

    if hud.has_method("set_lap"):
        hud.set_lap(display_lap, total)
    if hud.has_method("on_lap_completed"):
        hud.on_lap_completed()


func _on_positions_changed(order: Array) -> void:
    var hud := _get_player_hud()
    if not hud:
        return

    for i in order.size():
        var racer = order[i]
        if racer.is_player:
            if hud.has_method("set_position"):
                hud.set_position(i + 1)
            break


func _on_race_finished(_total_time: float) -> void:
    pass


func start_race(on_foot: bool) -> void:
    _clear_racers()
    _player_hud = null

    var grid := foot_grid if (on_foot and foot_grid != null) else car_grid
    var slots := _get_slots(grid)
    if slots.size() < ai_count + 1:
        push_error("RaceManager: need %d slots, found %d" % [ai_count + 1, slots.size()])
        return

    var player_scene := player_runner_scene if on_foot else player_car_scene
    var ai_scene := runner_scene if on_foot else car_scene

    # 1 player + AI, shuffled so the grid order is random
    var entries: Array = [{"scene": player_scene, "player": true}]
    for i in ai_count:
        entries.append({"scene": ai_scene, "player": false})
    entries.shuffle()

    for i in entries.size():
        var racer = entries[i].scene.instantiate()

        # Set these BEFORE add_child so _ready() sees them
        racer.is_player = entries[i].player
        racer.grid_position = i + 1
        if not entries[i].player and "debug_enabled" in racer:
            racer.debug_enabled = false
        if not entries[i].player and not on_foot and ai_path != null:
            if "ai_path" in racer:
                racer.ai_path = ai_path
            elif "path" in racer:
                racer.path = ai_path
        add_child(racer)

        var t: Transform3D = slots[i].global_transform
        t.origin += Vector3.UP * spawn_height
        if car_faces_plus_z and not on_foot:
            t.basis = t.basis.rotated(Vector3.UP, PI)
        racer.global_transform = t

        racer.add_to_group("racer")
        if entries[i].player:
            racer.add_to_group("player")
        racer.set_race_enabled(false)

        if _lap_manager:
            _lap_manager.register_racer(racer)
        racers.append(racer)

    # Connect once after all racers are registered
    _connect_lap_manager()

    # Let HUD nodes finish _ready()
    await get_tree().process_frame

    _player_hud = _get_player_hud()
    if _player_hud:
        _player_hud.set_position(1)
        var total := total_laps
        if _lap_manager:
            total = _lap_manager.total_laps
        _player_hud.set_lap(1, total)

    await _run_countdown()

    for racer in racers:
        if is_instance_valid(racer):
            racer.set_race_enabled(true)
    race_started.emit()

    # Refresh place at green light
    update_hud_positions()


func _run_countdown() -> void:
    for n in range(countdown_seconds, 0, -1):
        countdown_tick.emit(n)
        await get_tree().create_timer(1.0).timeout
    countdown_tick.emit(0)   # GO


func _clear_racers() -> void:
    for racer in racers:
        if is_instance_valid(racer):
            racer.queue_free()
    racers.clear()
    _player_hud = null
    if _lap_manager:
        _lap_manager.reset_run()


func _get_slots(grid: Node) -> Array:
    var slots: Array = grid.get_children().filter(func(n): return n is Marker3D)
    slots.sort_custom(func(a, b): return String(a.name).naturalnocasecmp_to(String(b.name)) < 0)
    return slots
