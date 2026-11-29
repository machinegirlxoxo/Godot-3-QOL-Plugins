extends KinematicBody
# FPSController - drop-in first person controller for Godot 3.x
#
# Add an "FPSController" node to your scene and press play. It builds its own
# CollisionShape / Head / Camera / RayCast / WeaponHolder at runtime unless you
# already added nodes with those names (Head, Head/Camera, Head/Camera/RayCast,
# Head/WeaponHolder, CollisionShape).
#
# Interaction: if the ray hits something with an `interact(player)` method,
# pressing the interact action (E) calls it.

signal jumped
signal landed(impact_speed)
signal crouch_changed(is_crouching)
signal look_target_changed(target)
signal interacted(target)

# ---------------------------------------------------------------- Movement
export var walk_speed := 5.0
export var sprint_speed := 8.0
export var crouch_speed := 2.5
export var acceleration := 10.0
export var air_acceleration := 2.0
export var friction := 12.0
export var jump_velocity := 5.5
export var gravity := 18.0
export var max_slope_degrees := 45.0

# ---------------------------------------------------------------- Look
export var mouse_sensitivity := 0.0025
export var invert_y := false
export var max_pitch_degrees := 89.0
export var capture_mouse := true
export var base_fov := 75.0
export var sprint_fov_boost := 8.0
export var fov_smooth := 8.0

# ---------------------------------------------------------------- Body
export var stand_height := 1.8
export var crouch_height := 1.0
export var body_radius := 0.4
export var eye_offset := 0.15
export var crouch_transition := 12.0

# ---------------------------------------------------------------- Headbob
export var headbob_enabled := true
export var bob_frequency := 2.0
export var bob_amplitude_y := 0.05
export var bob_amplitude_x := 0.03
export var bob_sprint_multiplier := 1.4
export var bob_crouch_multiplier := 0.6
export var bob_smooth := 10.0

# ---------------------------------------------------------------- Camera tilt
export var tilt_enabled := true
export var strafe_tilt_degrees := 2.5
export var tilt_smooth := 8.0
export var landing_dip_scale := 0.02
export var max_landing_dip := 0.2
export var landing_recover := 8.0

# ---------------------------------------------------------------- Weapon sway
export var weapon_scene: PackedScene
export var weapon_rest_position := Vector3(0.28, -0.25, -0.5)
export var sway_enabled := true
export var sway_amount := 0.0015
export var sway_max_degrees := 6.0
export var sway_smooth := 10.0
export var move_sway := 0.01
export var weapon_bob_amount := 0.01
export var weapon_roll_follow := 0.5
export var sprint_pose_enabled := true
export var sprint_pose_rotation_degrees := Vector3(8, -18, 6)

# ---------------------------------------------------------------- Raycast
export var interact_distance := 3.0
export var interact_action := "fps_interact"
export(int, LAYERS_3D_PHYSICS) var raycast_collision_mask := 1
export var raycast_collide_with_areas := false

# ---------------------------------------------------------------- Input
export var auto_create_input_actions := true

# ---------------------------------------------------------------- Runtime
var camera: Camera
var head: Spatial
var raycast: RayCast
var weapon_holder: Spatial
var collision_shape: CollisionShape

var velocity := Vector3.ZERO
var is_crouching := false
var is_sprinting := false

var _capsule: CapsuleShape
var _height := 1.8
var _pitch := 0.0
var _mouse_delta := Vector2.ZERO
var _bob_phase := 0.0
var _bob_strength := 0.0
var _was_on_floor := true
var _prev_vy := 0.0
var _land_dip := 0.0
var _roll := 0.0
var _sway_rot := Vector3.ZERO
var _sway_pos := Vector3.ZERO
var _sprint_blend := 0.0
var _look_target = null


func _ready() -> void:
	if auto_create_input_actions:
		_create_input_actions()
	_build_nodes()
	_height = stand_height
	_apply_height(_height)
	camera.fov = base_fov
	if weapon_scene:
		weapon_holder.add_child(weapon_scene.instance())
	if capture_mouse:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


# ================================================================ Setup
func _build_nodes() -> void:
	collision_shape = get_node_or_null("CollisionShape")
	if collision_shape == null:
		collision_shape = CollisionShape.new()
		collision_shape.name = "CollisionShape"
		add_child(collision_shape)
	if collision_shape.shape is CapsuleShape:
		_capsule = collision_shape.shape
	else:
		_capsule = CapsuleShape.new()
		collision_shape.shape = _capsule
	_capsule.radius = body_radius
	collision_shape.rotation_degrees = Vector3(90, 0, 0)

	head = get_node_or_null("Head")
	if head == null:
		head = Spatial.new()
		head.name = "Head"
		add_child(head)

	camera = head.get_node_or_null("Camera")
	if camera == null:
		camera = Camera.new()
		camera.name = "Camera"
		camera.near = 0.05
		head.add_child(camera)
	camera.current = true

	raycast = camera.get_node_or_null("RayCast")
	if raycast == null:
		raycast = RayCast.new()
		raycast.name = "RayCast"
		camera.add_child(raycast)
	raycast.enabled = true
	raycast.cast_to = Vector3(0, 0, -interact_distance)
	raycast.collision_mask = raycast_collision_mask
	raycast.collide_with_areas = raycast_collide_with_areas
	raycast.collide_with_bodies = true
	raycast.add_exception(self)

	weapon_holder = head.get_node_or_null("WeaponHolder")
	if weapon_holder == null:
		weapon_holder = Spatial.new()
		weapon_holder.name = "WeaponHolder"
		head.add_child(weapon_holder)
	weapon_holder.translation = weapon_rest_position


func _create_input_actions() -> void:
	_ensure_action("fps_forward", KEY_W)
	_ensure_action("fps_back", KEY_S)
	_ensure_action("fps_left", KEY_A)
	_ensure_action("fps_right", KEY_D)
	_ensure_action("fps_jump", KEY_SPACE)
	_ensure_action("fps_sprint", KEY_SHIFT)
	_ensure_action("fps_crouch", KEY_C)
	_ensure_action(interact_action, KEY_E)


func _ensure_action(action: String, scancode: int) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.scancode = scancode
	InputMap.action_add_event(action, ev)


func _apply_height(h: float) -> void:
	_capsule.height = max(h - 2.0 * body_radius, 0.0)
	collision_shape.translation.y = h * 0.5
	head.translation.y = h - eye_offset


# ================================================================ Input
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		var dy: float = event.relative.y * mouse_sensitivity
		if invert_y:
			dy = -dy
		var lim := deg2rad(max_pitch_degrees)
		_pitch = clamp(_pitch - dy, -lim, lim)
		head.rotation.x = _pitch
		_mouse_delta += event.relative


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	elif event is InputEventMouseButton and event.pressed \
			and capture_mouse and Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	elif event.is_action_pressed(interact_action):
		if is_instance_valid(_look_target):
			emit_signal("interacted", _look_target)
			if _look_target.has_method("interact"):
				_look_target.interact(self)


# ================================================================ Physics
func _physics_process(delta: float) -> void:
	var input_vec := Vector2(
		Input.get_action_strength("fps_right") - Input.get_action_strength("fps_left"),
		Input.get_action_strength("fps_back") - Input.get_action_strength("fps_forward")
	).limit_length(1.0)

	_update_crouch(delta)

	is_sprinting = Input.is_action_pressed("fps_sprint") and input_vec.y < -0.1 and not is_crouching

	var speed := walk_speed
	if is_crouching:
		speed = crouch_speed
	elif is_sprinting:
		speed = sprint_speed

	var on_floor := is_on_floor()
	var dir := global_transform.basis * Vector3(input_vec.x, 0, input_vec.y)

	var h := Vector3(velocity.x, 0, velocity.z)
	var rate := acceleration if on_floor else air_acceleration
	if dir.length() < 0.01 and on_floor:
		rate = friction
	h = h.linear_interpolate(dir * speed, clamp(rate * delta, 0.0, 1.0))
	velocity.x = h.x
	velocity.z = h.z

	var snap := Vector3.DOWN * 0.5
	if on_floor and Input.is_action_just_pressed("fps_jump") and not _blocked_above():
		velocity.y = jump_velocity
		snap = Vector3.ZERO
		emit_signal("jumped")
	elif on_floor:
		velocity.y = 0.0
	else:
		velocity.y -= gravity * delta
		snap = Vector3.ZERO

	_prev_vy = velocity.y
	velocity = move_and_slide_with_snap(velocity, snap, Vector3.UP, true, 4, deg2rad(max_slope_degrees), false)

	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor and _prev_vy < -2.0:
		var impact := -_prev_vy
		_land_dip = min(_land_dip + impact * landing_dip_scale, max_landing_dip)
		emit_signal("landed", impact)
	_was_on_floor = now_floor

	_update_look_target()


func _update_crouch(delta: float) -> void:
	var wants := Input.is_action_pressed("fps_crouch")
	var was := is_crouching
	if wants:
		is_crouching = true
	elif is_crouching and _can_stand():
		is_crouching = false
	if was != is_crouching:
		emit_signal("crouch_changed", is_crouching)
	var target := crouch_height if is_crouching else stand_height
	_height = lerp(_height, target, clamp(crouch_transition * delta, 0.0, 1.0))
	_apply_height(_height)


func _can_stand() -> bool:
	return not test_move(global_transform, Vector3.UP * (stand_height - crouch_height))


func _blocked_above() -> bool:
	return test_move(global_transform, Vector3.UP * 0.2)


func _update_look_target() -> void:
	var t = null
	if raycast.is_colliding():
		t = raycast.get_collider()
	if t != _look_target:
		_look_target = t
		emit_signal("look_target_changed", t)


# ================================================================ Visuals
func _process(delta: float) -> void:
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var on_floor := is_on_floor()
	var moving := on_floor and hspeed > 0.5
	var local_vel := global_transform.basis.xform_inv(velocity)

	# ---- bob strength / phase (shared by camera and weapon)
	var mult := 1.0
	if is_sprinting:
		mult = bob_sprint_multiplier
	elif is_crouching:
		mult = bob_crouch_multiplier
	var target_strength := 0.0
	if moving:
		target_strength = clamp(hspeed / walk_speed, 0.0, 1.5) * mult
		_bob_phase = fposmod(_bob_phase + hspeed * delta * bob_frequency, TAU)
	_bob_strength = lerp(_bob_strength, target_strength, clamp(bob_smooth * delta, 0.0, 1.0))

	_land_dip = lerp(_land_dip, 0.0, clamp(landing_recover * delta, 0.0, 1.0))

	# ---- camera: headbob + landing dip
	var cam_pos := Vector3.ZERO
	if headbob_enabled:
		cam_pos.x = sin(_bob_phase) * bob_amplitude_x * _bob_strength
		cam_pos.y = sin(_bob_phase * 2.0) * bob_amplitude_y * _bob_strength
	cam_pos.y -= _land_dip
	camera.translation = cam_pos

	# ---- camera: strafe tilt (roll) + landing pitch
	var target_roll := 0.0
	if tilt_enabled:
		target_roll = -local_vel.x / sprint_speed * deg2rad(strafe_tilt_degrees)
	_roll = lerp(_roll, target_roll, clamp(tilt_smooth * delta, 0.0, 1.0))
	camera.rotation = Vector3(-_land_dip * 0.5, 0.0, _roll)

	# ---- FOV
	var target_fov := base_fov
	if is_sprinting and hspeed > walk_speed * 0.9:
		target_fov += sprint_fov_boost
	camera.fov = lerp(camera.fov, target_fov, clamp(fov_smooth * delta, 0.0, 1.0))

	# ---- weapon sway
	var target_rot := Vector3.ZERO
	var target_pos := Vector3.ZERO
	if sway_enabled:
		var lim := deg2rad(sway_max_degrees)
		target_rot = Vector3(
			clamp(_mouse_delta.y * sway_amount, -lim, lim),
			clamp(_mouse_delta.x * sway_amount, -lim, lim),
			clamp(_mouse_delta.x * sway_amount * 0.5, -lim, lim))
		target_pos = Vector3(
			-local_vel.x * move_sway,
			-velocity.y * move_sway * 0.5,
			-local_vel.z * move_sway)
		target_pos.x = clamp(target_pos.x, -0.08, 0.08)
		target_pos.y = clamp(target_pos.y, -0.08, 0.08)
		target_pos.z = clamp(target_pos.z, -0.08, 0.08)
	_mouse_delta = Vector2.ZERO
	var s: float = clamp(sway_smooth * delta, 0.0, 1.0)
	_sway_rot = _sway_rot.linear_interpolate(target_rot, s)
	_sway_pos = _sway_pos.linear_interpolate(target_pos, s)

	var wbob := Vector3.ZERO
	if headbob_enabled:
		wbob = Vector3(
			sin(_bob_phase) * weapon_bob_amount * 0.5,
			sin(_bob_phase * 2.0) * weapon_bob_amount,
			0.0) * _bob_strength

	var sprint_target := 1.0 if (sprint_pose_enabled and is_sprinting and hspeed > walk_speed * 0.9) else 0.0
	_sprint_blend = lerp(_sprint_blend, sprint_target, clamp(8.0 * delta, 0.0, 1.0))
	var sprint_rot := Vector3(
		deg2rad(sprint_pose_rotation_degrees.x),
		deg2rad(sprint_pose_rotation_degrees.y),
		deg2rad(sprint_pose_rotation_degrees.z)) * _sprint_blend

	weapon_holder.translation = weapon_rest_position + _sway_pos + wbob + Vector3(0, -_land_dip * 0.5, 0)
	weapon_holder.rotation = _sway_rot + sprint_rot + Vector3(0, 0, _roll * weapon_roll_follow)


# ================================================================ Public API
func get_look_target():
	return _look_target if is_instance_valid(_look_target) else null


func get_look_point() -> Vector3:
	return raycast.get_collision_point() if raycast.is_colliding() else Vector3.ZERO


func get_look_normal() -> Vector3:
	return raycast.get_collision_normal() if raycast.is_colliding() else Vector3.ZERO


# Long-range ray from the camera centre (for shooting). Returns the
# intersect_ray dictionary (empty if nothing hit).
func cast_ray(distance := 100.0, mask := 0xFFFFFFFF, collide_with_areas := false) -> Dictionary:
	var from := camera.global_transform.origin
	var to := from - camera.global_transform.basis.z * distance
	return get_world().direct_space_state.intersect_ray(from, to, [self], mask, true, collide_with_areas)
