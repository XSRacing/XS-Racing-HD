extends TextureRect
## Minimap: shows player + AI on the track image.

## World XZ range that matches this texture (calibrate to your track)
@export var map_world_min := Vector2(-150, -150)  # X, Z
@export var map_world_max := Vector2(150, 150)

@export var player_color := Color(0.3, 0.95, 1.0, 1.0)
@export var ai_color := Color(1.0, 0.35, 0.35, 1.0)
@export var marker_size := Vector2(12, 12)

@onready var player_marker: Control = $PlayerMarker
@onready var ai_root: Node2D = $AiMarkers

var _ai_markers: Array[Control] = []


func _ready() -> void:
	if player_marker:
		player_marker.size = marker_size
		player_marker.pivot_offset = marker_size * 0.5
		player_marker.modulate = player_color


func _process(_delta: float) -> void:
	var racers := get_tree().get_nodes_in_group("racer")
	var ai_i := 0

	for racer in racers:
		if not is_instance_valid(racer):
			continue

		var local := world_to_map(racer.global_position)

		if racer.get("is_player") == true:
			if player_marker:
				player_marker.position = local - player_marker.pivot_offset
				player_marker.rotation = -racer.global_rotation.y
		else:
			var m := _get_ai_marker(ai_i)
			m.position = local - m.pivot_offset
			m.rotation = -racer.global_rotation.y
			ai_i += 1

	for i in range(ai_i, _ai_markers.size()):
		_ai_markers[i].visible = false


func world_to_map(world_pos: Vector3) -> Vector2:
	var map_size := size
	if map_size.x < 1.0 or map_size.y < 1.0:
		map_size = custom_minimum_size

	var nx := clampf(inverse_lerp(map_world_min.x, map_world_max.x, world_pos.x), 0.0, 1.0)
	var nz := clampf(inverse_lerp(map_world_min.y, map_world_max.y, world_pos.z), 0.0, 1.0)
	nz = 1.0 - nz  # flip if markers are mirrored vertically

	return Vector2(nx * map_size.x, nz * map_size.y)


func _get_ai_marker(index: int) -> Control:
	while _ai_markers.size() <= index:
		var m := ColorRect.new()
		m.size = marker_size
		m.pivot_offset = marker_size * 0.5
		m.color = ai_color
		ai_root.add_child(m)
		_ai_markers.append(m)
	_ai_markers[index].visible = true
	return _ai_markers[index]