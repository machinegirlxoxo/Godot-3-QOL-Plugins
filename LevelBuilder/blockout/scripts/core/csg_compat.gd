tool
class_name LbBlockoutCompat
extends Reference
## Small helpers that Godot 3.5 lacks (Vector3.max/min, Basis.from_scale, ...) and the
## per-editor singleton store that replaces Godot 4's `static var`.

static func vmax(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z))

static func vmin(a: Vector3, b: Vector3) -> Vector3:
	return Vector3(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z))

static func v2max(a: Vector2, b: Vector2) -> Vector2:
	return Vector2(max(a.x, b.x), max(a.y, b.y))

static func basis_from_scale(s: Vector3) -> Basis:
	return Basis().scaled(s)

static func vec2_from_angle(a: float) -> Vector2:
	return Vector2(cos(a), sin(a))

static func snap_to(value: float, step: float) -> float:
	return stepify(value, step) if step > 0.0 else value

static func snap_vec(v: Vector3, step: float) -> Vector3:
	if step <= 0.0:
		return v
	return Vector3(stepify(v.x, step), stepify(v.y, step), stepify(v.z, step))

## Replacement for `static var`: values live on the Engine singleton so every script
## (and every reload of a script) sees the same instance.
static func store_get(key: String, default = null):
	var k: String = "lb_blockout/" + key
	if Engine.has_meta(k):
		return Engine.get_meta(k)
	return default

static func store_set(key: String, value) -> void:
	Engine.set_meta("lb_blockout/" + key, value)

static func store_clear(key: String) -> void:
	var k: String = "lb_blockout/" + key
	if Engine.has_meta(k):
		Engine.remove_meta(k)

## The EditorInterface of the running editor (Godot 3 has no EditorInterface singleton);
## the plugin stores it on load.
static func editor() -> EditorInterface:
	return store_get("editor_interface") as EditorInterface

## Godot 3's CSGBox has width/height/depth instead of Godot 4's `size`.
static func box_size(b) -> Vector3:
	return Vector3(b.width, b.height, b.depth)

static func set_box_size(b, v: Vector3) -> void:
	b.width = v.x
	b.height = v.y
	b.depth = v.z

## The plugin's UndoRedo (stored by the plugin on load).
static func undo() -> UndoRedo:
	return store_get("undo") as UndoRedo
