extends CanvasLayer

@onready var position_label: Label = $Root/PositionLabel
@onready var lap_label: Label = $Root/LapLabel
@onready var lap_time_label: Label = $Root/LapTimeLabel
@onready var speed_label: Label = $Root/SpeedLabel

var car: VehicleBody3D
var lap_time := 0.0
var current_lap := 1
var total_laps := 3
var race_position := 1


func _ready() -> void:
    car = get_parent() as VehicleBody3D
    if car and not car.is_player:
        visible = false
        return

    # Safe defaults so we never show empty "P" or "0/0"
    _refresh_position()
    _refresh_lap()
    speed_label.text = "000"
    lap_time_label.text = "0:00.0"


func _process(delta: float) -> void:
    if not car or not car.is_player:
        return

    speed_label.text = "%03d" % int(car.speed_kmh)

    if car.can_race:
        lap_time += delta
    lap_time_label.text = _format_time(lap_time)


func _format_time(t: float) -> String:
    var mins := int(t) / 60
    var secs := fmod(t, 60.0)
    return "%d:%04.1f" % [mins, secs]


func _refresh_position() -> void:
    position_label.text = "P%d" % race_position


func _refresh_lap() -> void:
    lap_label.text = "%d/%d" % [current_lap, total_laps]


# ---------- Called by RaceManager ----------

func set_position(pos: int) -> void:
    race_position = pos
    _refresh_position()


func set_lap(lap: int, total: int) -> void:
    current_lap = max(lap, 1)
    total_laps = max(total, 1)
    _refresh_lap()


func on_lap_completed() -> void:
    lap_time = 0.0
