tool
class_name LbBlockoutGrid
extends Reference
## Grid size and snapping shared by every CSG Blockout tool (saved per project in the
## editor's project metadata, so project.godot is never touched).

signal changed()

const SIZES: Array = [0.125, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
const DEFAULT_SIZE: float = 1.0
const META_SECTION: String = "csg_blockout"

var size: float = DEFAULT_SIZE
var snap_enabled: bool = true

static func get_grid():
	var g = LbBlockoutCompat.store_get("grid")
	if g == null:
		g = load("res://addons/LevelBuilder/blockout/scripts/core/csg_grid.gd").new()
		g._load()
		LbBlockoutCompat.store_set("grid", g)
	return g

func _settings() -> EditorSettings:
	var ed = LbBlockoutCompat.editor()
	return ed.get_editor_settings() if ed != null else null

func _load() -> void:
	var st = _settings()
	if st == null:
		return
	var s = st.get_project_metadata(META_SECTION, "grid_size", DEFAULT_SIZE)
	if s is float or s is int:
		size = _nearest(float(s))
	var sn = st.get_project_metadata(META_SECTION, "grid_snap", true)
	if sn is bool:
		snap_enabled = sn

func _save() -> void:
	var st = _settings()
	if st != null:
		st.set_project_metadata(META_SECTION, "grid_size", size)
		st.set_project_metadata(META_SECTION, "grid_snap", snap_enabled)

func _nearest(v: float) -> float:
	var best: float = SIZES[0]
	for s in SIZES:
		if abs(s - v) < abs(best - v):
			best = s
	return best

func set_size(v: float) -> void:
	var n: float = _nearest(v)
	if is_equal_approx(n, size):
		return
	size = n
	_save()
	emit_signal("changed")

func set_snap_enabled(v: bool) -> void:
	if v == snap_enabled:
		return
	snap_enabled = v
	_save()
	emit_signal("changed")

func snap(v: float) -> float:
	return stepify(v, size) if snap_enabled else v

func snap_vec(v: Vector3) -> Vector3:
	return Vector3(snap(v.x), snap(v.y), snap(v.z)) if snap_enabled else v
