tool
class_name LbCSGPlayerReference extends Spatial
## Player scale reference for blockout: shows the character capsule, crouch and eye
## height, the height you can jump onto, the sprint-jump arc (forward = -Z), the
## steepest walkable slope and the highest step it walks up. Uses the project's player
## metrics unless overridden.
## Editor-only: removed when the game runs.

const GROUP: String = "csg_player_refs"

export var use_global_metrics: bool = true setget _set_use_global_metrics
func _set_use_global_metrics(value: bool) -> void:
	use_global_metrics = value
	_refresh()

export(float, 0.1, 10.0, 0.05) var character_height: float = 1.8 setget _set_character_height
func _set_character_height(value: float) -> void:
	character_height = max(value, 0.1)
	_refresh()
export(float, 0.05, 2.0, 0.01) var capsule_radius: float = 0.35 setget _set_capsule_radius
func _set_capsule_radius(value: float) -> void:
	capsule_radius = max(value, 0.05)
	_refresh()
export(float, 0.1, 5.0, 0.05) var crouch_height: float = 1.0 setget _set_crouch_height
func _set_crouch_height(value: float) -> void:
	crouch_height = max(value, 0.1)
	_refresh()
export(float, 0.05, 10.0, 0.05) var single_jump_height: float = 1.5 setget _set_single_jump_height
func _set_single_jump_height(value: float) -> void:
	single_jump_height = max(value, 0.05)
	_refresh()
export(float, 0.1, 20.0, 0.05) var sprint_jump_distance: float = 4.0 setget _set_sprint_jump_distance
func _set_sprint_jump_distance(value: float) -> void:
	sprint_jump_distance = max(value, 0.1)
	_refresh()
export(float, 1.0, 89.0, 0.5) var max_slope_angle: float = 45.0 setget _set_max_slope_angle
func _set_max_slope_angle(value: float) -> void:
	max_slope_angle = clamp(value, 1.0, 89.0)
	_refresh()

export var show_jump_arc: bool = true setget _set_show_jump_arc
func _set_show_jump_arc(value: bool) -> void:
	show_jump_arc = value
	_refresh()
export var show_slope: bool = true setget _set_show_slope
func _set_show_slope(value: bool) -> void:
	show_slope = value
	_refresh()

func _ready() -> void:
	if not Engine.is_editor_hint():
		queue_free()
		return
	if not is_in_group(GROUP):
		add_to_group(GROUP)
	var cfg: LbBlockoutConfig = LbBlockoutConfig.get_config()
	if not cfg.is_connected("player_metrics_changed", self, "_on_metrics_changed"):
		cfg.connect("player_metrics_changed", self, "_on_metrics_changed")

func _exit_tree() -> void:
	var cfg: LbBlockoutConfig = LbBlockoutConfig.get_config()
	if cfg.is_connected("player_metrics_changed", self, "_on_metrics_changed"):
		cfg.disconnect("player_metrics_changed", self, "_on_metrics_changed")

func _on_metrics_changed() -> void:
	if use_global_metrics:
		_refresh()

func _refresh() -> void:
	if is_inside_tree():
		update_gizmo()

## Effective metrics: the project's player metrics, or this node's overrides.
func metrics() -> Dictionary:
	if use_global_metrics:
		return LbBlockoutConfig.get_config().get_player_metrics()
	return {
		"character_height": character_height,
		"capsule_radius": capsule_radius,
		"crouch_height": crouch_height,
		"single_jump_height": single_jump_height,
		"sprint_jump_distance": sprint_jump_distance,
		"max_slope_angle": max_slope_angle,
		"walk_speed": LbBlockoutConfig.get_config().get_walk_speed(),
		"max_step_height": LbBlockoutConfig.get_config().get_max_step_height(),
	}
