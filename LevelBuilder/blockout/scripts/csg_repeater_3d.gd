tool
class_name LbCSGRepeater extends CSGCombiner

# NOTE: Registered as custom type in plugin (csg_blockout.gd) inheriting CSGCombiner.
# Ensure pattern resource scripts are loaded (Godot should handle via class_name, but we force references for safety):
const _REF_GRID = preload("res://addons/LevelBuilder/blockout/scripts/patterns/grid_pattern.gd") # ensure subclass scripts loaded
const _REF_CIRC = preload("res://addons/LevelBuilder/blockout/scripts/patterns/circular_pattern.gd")
const _REF_SPIRAL = preload("res://addons/LevelBuilder/blockout/scripts/patterns/spiral_pattern.gd")
const _REF_NOISE = preload("res://addons/LevelBuilder/blockout/scripts/patterns/noise_pattern.gd")

const REPEATER_NODE_META = "REPEATED_NODE_META"
const MAX_INSTANCES = 200
const REGEN_THROTTLE_MS: int = 150
const _CORNER_MASKS: Array = [
	Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1),
	Vector3(1, 1, 0), Vector3(1, 0, 1), Vector3(0, 1, 1), Vector3(1, 1, 1)
]

var _dirty: bool = false
var _last_regen_ms: int = 0
var _template_node: Spatial
export var template_node_path: NodePath setget _set_template_path, _get_template_path
var _template_path: NodePath = NodePath("")
func _set_template_path(value: NodePath) -> void:
	_template_path = value
	_template_node = get_node_or_null(value) as Spatial if is_inside_tree() else null
	_mark_dirty()

func _get_template_path() -> NodePath:
	return _template_path
var _template_node_scene: PackedScene
export var template_node_scene: PackedScene setget _set_template_node_scene, _get_template_node_scene
func _set_template_node_scene(value: PackedScene) -> void:
	_template_node_scene = value
	_mark_dirty()

func _get_template_node_scene() -> PackedScene:
	return _template_node_scene
var _hide_template: bool = true
export var hide_template: bool = true setget _set_hide_template, _get_hide_template
func _set_hide_template(value: bool) -> void:
	_hide_template = value
	_update_template_visibility()

func _get_hide_template() -> bool:
	return _hide_template
## repeat & spacing removed (migrated into pattern resources)

# A single exported pattern resource (`pattern`) defines generation behavior.


# Rotation variation properties now managed via custom property list for collapsible enable group.
var _randomize_rotation: bool = false
var randomize_rotation: bool setget _set_randomize_rotation, _get_randomize_rotation
func _set_randomize_rotation(value: bool) -> void:
	_randomize_rotation = value
	_mark_dirty()
	property_list_changed_notify()

func _get_randomize_rotation() -> bool:
	return _randomize_rotation
var _randomize_rot_x: bool = false
var randomize_rot_x: bool setget _set_randomize_rot_x, _get_randomize_rot_x
func _set_randomize_rot_x(value: bool) -> void:
	_randomize_rot_x = value
	if _randomize_rotation: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_rot_x() -> bool:
	return _randomize_rot_x
var _randomize_rot_y: bool = false
var randomize_rot_y: bool setget _set_randomize_rot_y, _get_randomize_rot_y
func _set_randomize_rot_y(value: bool) -> void:
	_randomize_rot_y = value
	if _randomize_rotation: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_rot_y() -> bool:
	return _randomize_rot_y
var _randomize_rot_z: bool = false
var randomize_rot_z: bool setget _set_randomize_rot_z, _get_randomize_rot_z
func _set_randomize_rot_z(value: bool) -> void:
	_randomize_rot_z = value
	if _randomize_rotation: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_rot_z() -> bool:
	return _randomize_rot_z
# Per-axis rotation variance in degrees (0 = full 0..360 random for that axis; >0 jitters around original)
var _rotation_variance_x_deg: float = 0.0
var rotation_variance_x_deg: float setget _set_rotation_variance_x_deg, _get_rotation_variance_x_deg
func _set_rotation_variance_x_deg(value: float) -> void:
	_rotation_variance_x_deg = clamp(value, 0.0, 360.0)
	if _randomize_rotation and _randomize_rot_x: _mark_dirty()

func _get_rotation_variance_x_deg() -> float:
	return _rotation_variance_x_deg
var _rotation_variance_y_deg: float = 0.0
var rotation_variance_y_deg: float setget _set_rotation_variance_y_deg, _get_rotation_variance_y_deg
func _set_rotation_variance_y_deg(value: float) -> void:
	_rotation_variance_y_deg = clamp(value, 0.0, 360.0)
	if _randomize_rotation and _randomize_rot_y: _mark_dirty()

func _get_rotation_variance_y_deg() -> float:
	return _rotation_variance_y_deg
var _rotation_variance_z_deg: float = 0.0
var rotation_variance_z_deg: float setget _set_rotation_variance_z_deg, _get_rotation_variance_z_deg
func _set_rotation_variance_z_deg(value: float) -> void:
	_rotation_variance_z_deg = clamp(value, 0.0, 360.0)
	if _randomize_rotation and _randomize_rot_z: _mark_dirty()

func _get_rotation_variance_z_deg() -> float:
	return _rotation_variance_z_deg
var _randomize_scale: bool = false
var randomize_scale: bool setget _set_randomize_scale, _get_randomize_scale
func _set_randomize_scale(value: bool) -> void:
	_randomize_scale = value
	_mark_dirty()
	property_list_changed_notify()

func _get_randomize_scale() -> bool:
	return _randomize_scale
var _scale_variance: float = 0.0
var scale_variance: float setget _set_scale_variance, _get_scale_variance
func _set_scale_variance(value: float) -> void:
	_scale_variance = clamp(value, 0.0, 1.0)
	if _randomize_scale:
		_mark_dirty()

func _get_scale_variance() -> float:
	return _scale_variance
# Per-axis scale variance (if zero => use global variance when axis toggle active)
var _scale_variance_x: float = 0.0
var scale_variance_x: float setget _set_scale_variance_x, _get_scale_variance_x
func _set_scale_variance_x(value: float) -> void:
	_scale_variance_x = clamp(value, 0.0, 1.0)
	if _randomize_scale and _randomize_scale_x: _mark_dirty()

func _get_scale_variance_x() -> float:
	return _scale_variance_x
var _scale_variance_y: float = 0.0
var scale_variance_y: float setget _set_scale_variance_y, _get_scale_variance_y
func _set_scale_variance_y(value: float) -> void:
	_scale_variance_y = clamp(value, 0.0, 1.0)
	if _randomize_scale and _randomize_scale_y: _mark_dirty()

func _get_scale_variance_y() -> float:
	return _scale_variance_y
var _scale_variance_z: float = 0.0
var scale_variance_z: float setget _set_scale_variance_z, _get_scale_variance_z
func _set_scale_variance_z(value: float) -> void:
	_scale_variance_z = clamp(value, 0.0, 1.0)
	if _randomize_scale and _randomize_scale_z: _mark_dirty()

func _get_scale_variance_z() -> float:
	return _scale_variance_z
# Per-axis scale randomization toggles (optional – if none enabled acts as uniform variance on all axes)
var _randomize_scale_x: bool = false
var randomize_scale_x: bool setget _set_randomize_scale_x, _get_randomize_scale_x
func _set_randomize_scale_x(value: bool) -> void:
	_randomize_scale_x = value
	if _randomize_scale: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_scale_x() -> bool:
	return _randomize_scale_x
var _randomize_scale_y: bool = false
var randomize_scale_y: bool setget _set_randomize_scale_y, _get_randomize_scale_y
func _set_randomize_scale_y(value: bool) -> void:
	_randomize_scale_y = value
	if _randomize_scale: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_scale_y() -> bool:
	return _randomize_scale_y
var _randomize_scale_z: bool = false
var randomize_scale_z: bool setget _set_randomize_scale_z, _get_randomize_scale_z
func _set_randomize_scale_z(value: bool) -> void:
	_randomize_scale_z = value
	if _randomize_scale: _mark_dirty()
	property_list_changed_notify()

func _get_randomize_scale_z() -> bool:
	return _randomize_scale_z
var _position_jitter: float = 0.0
export var position_jitter: float = 0.0 setget _set_position_jitter, _get_position_jitter
func _set_position_jitter(value: float) -> void:
	_position_jitter = max(0.0, value)
	_mark_dirty()

func _get_position_jitter() -> float:
	return _position_jitter
var _random_seed: int = 0
export var random_seed: int = 0 setget _set_random_seed, _get_random_seed
func _set_random_seed(value: int) -> void:
	_random_seed = value
	_mark_dirty()

func _get_random_seed() -> int:
	return _random_seed
# Estimated instance count (read-only in inspector; updated internally)
var estimated_instances: int = 0

var rng: RandomNumberGenerator
var _generation_in_progress := false
var _pattern: Resource
export var pattern: Resource setget _set_pattern, _get_pattern
func _set_pattern(value: Resource) -> void:
	if value == _pattern:
		return
	# Reject non-CSGPattern resources
	if value != null and not (value is LbCSGPattern):
		push_warning("Assigned pattern is not a CSGPattern-derived resource; ignoring.")
		return
	# Prevent assigning the abstract base directly (must use subclass)
	# NOTE: get_class() returns the native class ("Resource"), not the script class_name,
	# so the check must go through the attached script's global name.
	if value != null and _is_base_pattern_script(value.get_script()):
		push_warning("Cannot assign base CSGPattern directly. Please use a concrete pattern (Grid, Circular, Spiral...).")
		return
	# Disconnect old
	if _pattern and _pattern.is_connected("changed", self, "_on_pattern_changed"):
		_pattern.disconnect("changed", self, "_on_pattern_changed")
	_pattern = value
	if _pattern and not _pattern.is_connected("changed", self, "_on_pattern_changed"):
		_pattern.connect("changed", self, "_on_pattern_changed")
	_mark_dirty()

func _get_pattern() -> Resource:
	return _pattern
func _is_base_pattern_script(script: Script) -> bool:
	return script != null and script.resource_path.get_file() == "csg_pattern.gd"

func _ready() -> void:
	_template_node = get_node_or_null(_template_path) as Spatial
	rng = RandomNumberGenerator.new()
	# Provide a default pattern if none assigned (through setter for signal wiring).
	if pattern == null:
		self.pattern = LbCSGGridPattern.new()
	_mark_dirty()

func _on_pattern_changed() -> void:
	# Called when the assigned pattern resource's exported properties are edited in inspector.
	_mark_dirty()

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint(): return
	if _dirty and not _generation_in_progress:
		var now := OS.get_ticks_msec()
		if now - _last_regen_ms < REGEN_THROTTLE_MS:
			return # 保留 _dirty，下帧再试，形成节流
		_last_regen_ms = now
		_dirty = false
		call_deferred("repeat_template")

func _exit_tree() -> void:
	# Only clean up in editor; at runtime instances belong to the scene
	if not Engine.is_editor_hint():
		return
	clear_children()

func _mark_dirty() -> void:
	_dirty = true

func _update_template_visibility() -> void:
	if not is_inside_tree():
		return
	if is_instance_valid(_template_node):
		_template_node.visible = not _hide_template

func clear_children() -> void:
	# Clear existing children except the template node
	var children_to_remove: Array = []
	for child in get_children():
		if child.has_meta(REPEATER_NODE_META):
			children_to_remove.append(child)
	# Remove children immediately for better performance
	for child in children_to_remove:
		remove_child(child)
		child.queue_free()

func repeat_template() -> void:
	if _generation_in_progress:
		return
	_generation_in_progress = true
	clear_children()

	var template_node = _template_node if is_instance_valid(_template_node) else null
	var using_scene = false
	# Determine template source
	if not template_node:
		if not template_node_scene or not template_node_scene.can_instantiate():
			_generation_in_progress = false
			return
		self.template_node = template_node_scene.instance()
		using_scene = true
		add_child(template_node)

	# Use pattern estimation for early-out check
	var template_size := _get_template_size(template_node)
	var ctx_cap := {"template_size": template_size, "rng": rng, "position_jitter": _position_jitter}
	var estimate := 0
	if pattern:
		estimate = pattern.get_estimated_count(ctx_cap)
	if estimate <= 1:
		estimated_instances = 0
		if using_scene:
			remove_child(template_node)
			template_node.queue_free()
		_generation_in_progress = false
		return

	rng.seed = _random_seed
	var positions = _generate_positions(template_size)
	# Cap by truncation instead of aborting (preserve generated instances)
	if positions.size() > MAX_INSTANCES:
		push_warning("CSGRepeater: Generated count %s exceeds cap %s. Truncating." % [positions.size(), MAX_INSTANCES])
		positions = positions.slice(0, MAX_INSTANCES)

	# Exact count: deduct the origin template only when index 0 is the origin
	estimated_instances = positions.size()
	if not positions.empty() and (positions[0].length_squared() < 0.0000001):
		estimated_instances -= 1

	for i in range(positions.size()):
		var position = positions[i]
		if i == 0 and (position.length_squared() < 0.0000001):
			continue
		var instance = template_node.duplicate()
		if instance == null:
			continue
		instance.set_meta(REPEATER_NODE_META, true)
		instance.transform.origin = position
		# Ensure instance is visible regardless of template visibility
		if instance is Spatial:
			instance.visible = true
		_apply_variations(instance)
		add_child(instance)

	if using_scene:
		remove_child(template_node)
		template_node.queue_free()
	else:
		_update_template_visibility()
	_generation_in_progress = false

func _generate_positions(template_size: Vector3) -> Array:
	var ctx: Dictionary = {"template_size": template_size, "rng": rng, "position_jitter": _position_jitter}
	if pattern == null:
		return []
	return pattern.generate(ctx)


# -- Geometry-based spacing helpers -------------------------------------------------

func _get_template_size(template_node: Node) -> Vector3:
	if template_node == null or not (template_node is Spatial):
		return Vector3.ONE
	var aabb := _get_combined_aabb(template_node)
	var size: Vector3 = aabb.size
	if size.x <= 0.0001: size.x = 1.0
	if size.y <= 0.0001: size.y = 1.0
	if size.z <= 0.0001: size.z = 1.0
	return size

func _get_combined_aabb(node: Node) -> AABB:
	var found: bool = false
	var combined: AABB = AABB()
	if node is Spatial and node.has_method("get_aabb"):
		var aabb: AABB = node.get_aabb()
		combined = aabb
		found = true
	for child in node.get_children():
		if not (child is Spatial):
			continue
		var child_aabb: AABB = _get_combined_aabb(child)
		if child_aabb.size == Vector3.ZERO:
			continue
		var child_3d: Spatial = child
		for mask in _CORNER_MASKS:
			var corner: Vector3 = child_3d.transform * (child_aabb.position + mask * child_aabb.size)
			if found:
				combined = combined.expand(corner)
			else:
				combined = AABB(corner, Vector3.ZERO)
				found = true
	return combined if found else AABB(Vector3.ZERO, Vector3.ZERO)

func _apply_material_recursive(node: Node, material: Material) -> void:
	if node is CSGShape:
		node.material_override = material
	for child in node.get_children():
		_apply_material_recursive(child, material)


func _apply_variations(instance: Spatial) -> void:
	if _randomize_rotation:
		var final_rot := instance.rotation
		if _randomize_rot_x:
			if _rotation_variance_x_deg > 0.0:
				final_rot.x += rng.randf_range(-deg2rad(_rotation_variance_x_deg), deg2rad(_rotation_variance_x_deg))
			else:
				final_rot.x = rng.randf() * TAU
		if _randomize_rot_y:
			if _rotation_variance_y_deg > 0.0:
				final_rot.y += rng.randf_range(-deg2rad(_rotation_variance_y_deg), deg2rad(_rotation_variance_y_deg))
			else:
				final_rot.y = rng.randf() * TAU
		if _randomize_rot_z:
			if _rotation_variance_z_deg > 0.0:
				final_rot.z += rng.randf_range(-deg2rad(_rotation_variance_z_deg), deg2rad(_rotation_variance_z_deg))
			else:
				final_rot.z = rng.randf() * TAU
		instance.rotation = final_rot
	if _randomize_scale:
		# If any axis toggles are on, apply independent variance per axis; else uniform.
		var use_axes = _randomize_scale_x or _randomize_scale_y or _randomize_scale_z
		if use_axes:
			var sx = instance.scale.x
			var sy = instance.scale.y
			var sz = instance.scale.z
			if _randomize_scale_x:
				var vx = (_scale_variance_x if _scale_variance_x > 0.0 else _scale_variance)
				sx *= max(0.1, 1.0 + rng.randf_range(-vx, vx))
			if _randomize_scale_y:
				var vy = (_scale_variance_y if _scale_variance_y > 0.0 else _scale_variance)
				sy *= max(0.1, 1.0 + rng.randf_range(-vy, vy))
			if _randomize_scale_z:
				var vz = (_scale_variance_z if _scale_variance_z > 0.0 else _scale_variance)
				sz *= max(0.1, 1.0 + rng.randf_range(-vz, vz))
			instance.scale = Vector3(sx, sy, sz)
		else:
			var scale_factor = max(0.1, 1.0 + rng.randf_range(-_scale_variance, _scale_variance))
			instance.scale *= scale_factor

func regenerate() -> void:
	_mark_dirty()

# -- Custom property list (Godot 4.5 group enable support) -------------------------
func _get_property_list() -> Array:
	var props: Array = []

	# Keep default exported properties (engine already exposes them). Only inject
	# the rotation variation cluster with group enable + subgroup organization.

	# Group header for random rotation feature.
	# Variation Options parent group
	props.append({
		"name": "Variation Options",
		"type": TYPE_NIL,
		"usage": PROPERTY_USAGE_GROUP
	})
	# Rotation subgroup under Variation Options
	props.append({
		"name": "Rotation Randomization",
		"type": TYPE_NIL,
		"usage": PROPERTY_USAGE_GROUP
	})
	# Enabling checkbox on group header via PROPERTY_HINT_NONE.
	props.append({
		"name": "randomize_rotation",
		"type": TYPE_BOOL,
		"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR,
		"hint": PROPERTY_HINT_NONE
	})
	# Per-axis random toggles
	props.append(_prop_bool("randomize_rot_x"))
	if _randomize_rotation and _randomize_rot_x:
		props.append({
			"name": "rotation_variance_x_deg",
			"type": TYPE_REAL,
			"hint": PROPERTY_HINT_RANGE,
			"hint_string": "0,360,0.1,degrees",
			"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR
		})
	props.append(_prop_bool("randomize_rot_y"))
	if _randomize_rotation and _randomize_rot_y:
		props.append({
			"name": "rotation_variance_y_deg",
			"type": TYPE_REAL,
			"hint": PROPERTY_HINT_RANGE,
			"hint_string": "0,360,0.1,degrees",
			"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR
		})
	props.append(_prop_bool("randomize_rot_z"))
	if _randomize_rotation and _randomize_rot_z:
		props.append({
			"name": "rotation_variance_z_deg",
			"type": TYPE_REAL,
			"hint": PROPERTY_HINT_RANGE,
			"hint_string": "0,360,0.1,degrees",
			"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR
		})

	# Subgroup for locked rotations (should reside inside Rotation Randomization group)
	# (Locked rotations removed as per user request)

	# Scale variation subgroup under Variation Options
	props.append({
		"name": "Scale Variation",
		"type": TYPE_NIL,
		"usage": PROPERTY_USAGE_GROUP
	})
	props.append({
		"name": "randomize_scale",
		"type": TYPE_BOOL,
		"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR,
		"hint": PROPERTY_HINT_NONE
	})
	props.append(_prop_float_range("scale_variance", "0,1,0.01"))
	props.append(_prop_bool("randomize_scale_x"))
	if _randomize_scale and _randomize_scale_x:
		props.append(_prop_float_range("scale_variance_x", "0,1,0.01"))
	props.append(_prop_bool("randomize_scale_y"))
	if _randomize_scale and _randomize_scale_y:
		props.append(_prop_float_range("scale_variance_y", "0,1,0.01"))
	props.append(_prop_bool("randomize_scale_z"))
	if _randomize_scale and _randomize_scale_z:
		props.append(_prop_float_range("scale_variance_z", "0,1,0.01"))

	# Read-only instance count display
	props.append({
		"name": "estimated_instances",
		"type": TYPE_INT,
		"usage": PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_STORAGE
	})

	return props

func _prop_bool(name: String) -> Dictionary:
	return {
		"name": name,
		"type": TYPE_BOOL,
		"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR
	}



func _prop_float_range(name: String, hint_str: String) -> Dictionary:
	return {
		"name": name,
		"type": TYPE_REAL,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": hint_str,
		"usage": PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR
	}

func get_instance_count() -> int:
	if pattern == null:
		return 0
	var ctx := {"template_size": Vector3.ONE, "rng": rng, "position_jitter": _position_jitter}
	return int(min(pattern.get_estimated_count(ctx), MAX_INSTANCES))

func apply_template() -> void:
	if get_child_count() == 0:
		return
	var target_owner: Node = owner
	if target_owner == null:
		if get_tree() and get_tree().edited_scene_root:
			target_owner = get_tree().edited_scene_root
		else:
			target_owner = self

	var stack: Array = []
	stack.append_array(get_children())
	while stack.size() > 0:
		var node: Node = stack.pop_back()
		node.set_owner(target_owner)
		stack.append_array(node.get_children())

# Alias for clarity in UI
func bake_instances() -> void:
	if get_child_count() == 0:
		return
	var target_owner: Node = owner
	if target_owner == null:
		if get_tree() and get_tree().edited_scene_root:
			target_owner = get_tree().edited_scene_root
		else:
			target_owner = self

	var baked: Array = []
	for child in get_children():
		if child.has_meta(REPEATER_NODE_META):
			baked.append(child)
			var stack: Array = []
			stack.append_array(child.get_children())
			while stack.size() > 0:
				var node: Node = stack.pop_back()
				baked.append(node)
				stack.append_array(node.get_children())
	if baked.empty():
		return

	# Editor classes are reached dynamically: this script also runs in exported games,
	# where EditorInterface / UndoRedo don't exist.
	var um: Object = _editor_undo_redo()
	if um != null:
		um.call("create_action", LbBlockoutI18n.t("BAKE"))
		for node in baked:
			um.call("add_undo_reference", node)
			um.call("add_do_property", node, "owner", target_owner)
			um.call("add_undo_property", node, "owner", node.owner)
		um.call("add_do_method", self, "_bake_clear_meta", baked)
		um.call("add_undo_method", self, "_bake_restore_meta", baked)
		um.call("commit_action")
	else:
		for node in baked:
			node.set_owner(target_owner)
		_bake_clear_meta(baked)

func _bake_clear_meta(nodes: Array) -> void:
	for node in nodes:
		if is_instance_valid(node):
			node.remove_meta(REPEATER_NODE_META)

func _bake_restore_meta(nodes: Array) -> void:
	for node in nodes:
		if is_instance_valid(node):
			node.set_meta(REPEATER_NODE_META, true)

## The editor's undo manager, or null outside the editor.
func _editor_undo_redo() -> Object:
	if not Engine.is_editor_hint() or not Engine.has_singleton("EditorInterface"):
		return null
	return Engine.get_singleton("EditorInterface").call("get_editor_undo_redo")
