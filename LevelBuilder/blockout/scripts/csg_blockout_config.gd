tool
class_name LbBlockoutConfig
extends Reference
## Project-wide settings (stored in ProjectSettings under addons/csg_blockout/...).

enum MaterialPreset { NONE = 0, GRID_LIGHT = 1, GRID_DARK = 2, GRID_ORANGE = 3, CUSTOM = 4 }

const SETTING_MATERIAL_PRESET: String = "addons/csg_blockout/material_preset"
const SETTING_CUSTOM_MATERIAL_PATH: String = "addons/csg_blockout/custom_material_path"
const SETTING_CHARACTER_HEIGHT: String = "addons/csg_blockout/player_metrics/character_height"
const SETTING_SINGLE_JUMP_HEIGHT: String = "addons/csg_blockout/player_metrics/single_jump_height"
const SETTING_SPRINT_JUMP_DISTANCE: String = "addons/csg_blockout/player_metrics/sprint_jump_distance"
const SETTING_CAPSULE_RADIUS: String = "addons/csg_blockout/player_metrics/capsule_radius"
const SETTING_CROUCH_HEIGHT: String = "addons/csg_blockout/player_metrics/crouch_height"
const SETTING_MAX_SLOPE: String = "addons/csg_blockout/player_metrics/max_slope_angle"
const SETTING_WALK_SPEED: String = "addons/csg_blockout/player_metrics/walk_speed"
const SETTING_MAX_STEP_HEIGHT: String = "addons/csg_blockout/player_metrics/max_step_height"
const SETTING_ROOM_WALL_THICKNESS: String = "addons/csg_blockout/room/wall_thickness"
const SETTING_ROOM_FLOOR_THICKNESS: String = "addons/csg_blockout/room/floor_thickness"
const SETTING_ROOM_OPEN_TOP: String = "addons/csg_blockout/room/open_top"
const SETTING_ROOM_HEIGHT: String = "addons/csg_blockout/room/height"
const SETTING_DOOR_SIZE: String = "addons/csg_blockout/openings/door_size"
const SETTING_WINDOW_SIZE: String = "addons/csg_blockout/openings/window_size"
const SETTING_WINDOW_SILL: String = "addons/csg_blockout/openings/window_sill_height"
const SETTING_OPENING_FRAME: String = "addons/csg_blockout/openings/add_frame"
const SETTING_FRAME_WIDTH: String = "addons/csg_blockout/openings/frame_width"

const DEFAULT_CHARACTER_HEIGHT: float = 1.8
const DEFAULT_SINGLE_JUMP_HEIGHT: float = 1.5
const DEFAULT_SPRINT_JUMP_DISTANCE: float = 4.0
const DEFAULT_CAPSULE_RADIUS: float = 0.35
const DEFAULT_CROUCH_HEIGHT: float = 1.0
const DEFAULT_MAX_SLOPE: float = 45.0
const DEFAULT_WALK_SPEED: float = 3.5
const DEFAULT_MAX_STEP_HEIGHT: float = 0.3
const DEFAULT_ROOM_WALL_THICKNESS: float = 0.25
const DEFAULT_ROOM_FLOOR_THICKNESS: float = 0.25
const DEFAULT_ROOM_OPEN_TOP: bool = true
const DEFAULT_ROOM_HEIGHT: float = 3.0
const DEFAULT_DOOR_SIZE: Vector2 = Vector2(1.0, 2.1)
const DEFAULT_WINDOW_SIZE: Vector2 = Vector2(1.2, 1.2)
const DEFAULT_WINDOW_SILL: float = 0.9
const DEFAULT_OPENING_FRAME: bool = false
const DEFAULT_FRAME_WIDTH: float = 0.1
const MIN_METRIC: float = 0.01

signal config_saved()
signal material_preset_changed(preset)
signal player_metrics_changed()

## Install folder of the addon, set by the editor plugin.
static func get_plugin_path() -> String:
	return LbBlockoutCompat.store_get("plugin_path", "res://addons/LevelBuilder/blockout")

static func set_plugin_path(p: String) -> void:
	LbBlockoutCompat.store_set("plugin_path", p)

static func get_config():
	var inst = LbBlockoutCompat.store_get("config")
	if inst == null:
		inst = load("res://addons/LevelBuilder/blockout/scripts/csg_blockout_config.gd").new()
		inst._ensure_settings_exist()
		LbBlockoutCompat.store_set("config", inst)
	return inst

func _ensure_settings_exist() -> void:
	_register(SETTING_MATERIAL_PRESET, MaterialPreset.GRID_LIGHT, TYPE_INT, PROPERTY_HINT_ENUM, "None,Grid Light,Grid Dark,Grid Orange,Custom")
	_register(SETTING_CHARACTER_HEIGHT, DEFAULT_CHARACTER_HEIGHT, TYPE_REAL)
	_register(SETTING_SINGLE_JUMP_HEIGHT, DEFAULT_SINGLE_JUMP_HEIGHT, TYPE_REAL)
	_register(SETTING_SPRINT_JUMP_DISTANCE, DEFAULT_SPRINT_JUMP_DISTANCE, TYPE_REAL)
	_register(SETTING_CAPSULE_RADIUS, DEFAULT_CAPSULE_RADIUS, TYPE_REAL)
	_register(SETTING_CROUCH_HEIGHT, DEFAULT_CROUCH_HEIGHT, TYPE_REAL)
	_register(SETTING_MAX_SLOPE, DEFAULT_MAX_SLOPE, TYPE_REAL)
	_register(SETTING_WALK_SPEED, DEFAULT_WALK_SPEED, TYPE_REAL)
	_register(SETTING_MAX_STEP_HEIGHT, DEFAULT_MAX_STEP_HEIGHT, TYPE_REAL)
	_register(SETTING_ROOM_WALL_THICKNESS, DEFAULT_ROOM_WALL_THICKNESS, TYPE_REAL)
	_register(SETTING_ROOM_FLOOR_THICKNESS, DEFAULT_ROOM_FLOOR_THICKNESS, TYPE_REAL)
	_register(SETTING_ROOM_OPEN_TOP, DEFAULT_ROOM_OPEN_TOP, TYPE_BOOL)
	_register(SETTING_ROOM_HEIGHT, DEFAULT_ROOM_HEIGHT, TYPE_REAL)
	_register(SETTING_DOOR_SIZE, DEFAULT_DOOR_SIZE, TYPE_VECTOR2)
	_register(SETTING_WINDOW_SIZE, DEFAULT_WINDOW_SIZE, TYPE_VECTOR2)
	_register(SETTING_WINDOW_SILL, DEFAULT_WINDOW_SILL, TYPE_REAL)
	_register(SETTING_OPENING_FRAME, DEFAULT_OPENING_FRAME, TYPE_BOOL)
	_register(SETTING_FRAME_WIDTH, DEFAULT_FRAME_WIDTH, TYPE_REAL)

func _register(path: String, default_value, type: int, hint: int = PROPERTY_HINT_NONE, hint_string: String = "") -> void:
	if not ProjectSettings.has_setting(path):
		ProjectSettings.set_setting(path, default_value)
	ProjectSettings.set_initial_value(path, default_value)
	ProjectSettings.add_property_info({"name": path, "type": type, "hint": hint, "hint_string": hint_string})

func _get_setting(path: String, default_value):
	return ProjectSettings.get_setting(path) if ProjectSettings.has_setting(path) else default_value

func positive_float(path: String, default_value: float) -> float:
	var v = _get_setting(path, default_value)
	if (v is float or v is int) and not is_nan(float(v)) and not is_inf(float(v)) and float(v) > 0.0:
		return float(v)
	return default_value

func get_room_wall_thickness() -> float: return positive_float(SETTING_ROOM_WALL_THICKNESS, DEFAULT_ROOM_WALL_THICKNESS)
func get_room_floor_thickness() -> float: return positive_float(SETTING_ROOM_FLOOR_THICKNESS, DEFAULT_ROOM_FLOOR_THICKNESS)
func get_room_height() -> float: return positive_float(SETTING_ROOM_HEIGHT, DEFAULT_ROOM_HEIGHT)
func get_room_open_top() -> bool: return bool(_get_setting(SETTING_ROOM_OPEN_TOP, DEFAULT_ROOM_OPEN_TOP))
func get_capsule_radius() -> float: return positive_float(SETTING_CAPSULE_RADIUS, DEFAULT_CAPSULE_RADIUS)
func get_crouch_height() -> float: return positive_float(SETTING_CROUCH_HEIGHT, DEFAULT_CROUCH_HEIGHT)
func get_max_slope_angle() -> float: return positive_float(SETTING_MAX_SLOPE, DEFAULT_MAX_SLOPE)
func get_walk_speed() -> float: return positive_float(SETTING_WALK_SPEED, DEFAULT_WALK_SPEED)
func get_max_step_height() -> float: return positive_float(SETTING_MAX_STEP_HEIGHT, DEFAULT_MAX_STEP_HEIGHT)
func get_character_height(fallback: float = DEFAULT_CHARACTER_HEIGHT) -> float: return positive_float(SETTING_CHARACTER_HEIGHT, fallback)
func get_single_jump_height(fallback: float = DEFAULT_SINGLE_JUMP_HEIGHT) -> float: return positive_float(SETTING_SINGLE_JUMP_HEIGHT, fallback)
func get_sprint_jump_distance(fallback: float = DEFAULT_SPRINT_JUMP_DISTANCE) -> float: return positive_float(SETTING_SPRINT_JUMP_DISTANCE, fallback)
func get_frame_width() -> float: return positive_float(SETTING_FRAME_WIDTH, DEFAULT_FRAME_WIDTH)
func get_window_sill_height() -> float: return positive_float(SETTING_WINDOW_SILL, DEFAULT_WINDOW_SILL)
func get_opening_frame() -> bool: return bool(_get_setting(SETTING_OPENING_FRAME, DEFAULT_OPENING_FRAME))
func set_opening_frame(v: bool) -> void: ProjectSettings.set_setting(SETTING_OPENING_FRAME, v)

func _get_size(path: String, default_value: Vector2) -> Vector2:
	var v = _get_setting(path, default_value)
	if v is Vector2 and v.x > 0.0 and v.y > 0.0:
		return v
	return default_value

func get_door_size() -> Vector2: return _get_size(SETTING_DOOR_SIZE, DEFAULT_DOOR_SIZE)
func get_window_size() -> Vector2: return _get_size(SETTING_WINDOW_SIZE, DEFAULT_WINDOW_SIZE)

func get_player_metrics() -> Dictionary:
	return {
		"height": get_character_height(), "radius": get_capsule_radius(), "crouch": get_crouch_height(),
		"step": get_max_step_height(), "slope": get_max_slope_angle(), "walk_speed": get_walk_speed(),
		"jump_height": get_single_jump_height(), "jump_distance": get_sprint_jump_distance(),
	}

func get_material_preset() -> int:
	return int(_get_setting(SETTING_MATERIAL_PRESET, MaterialPreset.GRID_LIGHT))

func set_material_preset(v: int) -> void:
	ProjectSettings.set_setting(SETTING_MATERIAL_PRESET, v)
	emit_signal("material_preset_changed", v)

func get_preset_material(preset: int) -> Material:
	var file_name: String = ""
	match preset:
		MaterialPreset.GRID_LIGHT: file_name = "mat_grid_light.tres"
		MaterialPreset.GRID_DARK: file_name = "mat_grid_dark.tres"
		MaterialPreset.GRID_ORANGE: file_name = "mat_grid_orange.tres"
		_: return null
	var p: String = get_plugin_path().plus_file("res/materials").plus_file(file_name)
	return load(p) as Material if ResourceLoader.exists(p) else null

func get_active_material() -> Material:
	var preset: int = get_material_preset()
	if preset == MaterialPreset.CUSTOM:
		var path: String = str(_get_setting(SETTING_CUSTOM_MATERIAL_PATH, ""))
		return load(path) as Material if path != "" and ResourceLoader.exists(path) else null
	return get_preset_material(preset)

func save_config() -> void:
	ProjectSettings.save()
	emit_signal("config_saved")
