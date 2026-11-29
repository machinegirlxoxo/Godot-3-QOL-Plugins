extends Spatial
# Builds a tiny test level in code and spawns an FPSController.

func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.7, 0.9)
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.4
	env.environment = e
	add_child(env)

	var sun := DirectionalLight.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)

	_add_box(Vector3(0, -0.5, 0), Vector3(60, 1, 60), Color(0.35, 0.4, 0.35))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(14):
		var sz := Vector3(rng.randf_range(1, 3), rng.randf_range(0.5, 3), rng.randf_range(1, 3))
		var pos := Vector3(rng.randf_range(-15, 15), sz.y * 0.5, rng.randf_range(-15, -4))
		_add_box(pos, sz, Color(rng.randf(), rng.randf(), rng.randf()).linear_interpolate(Color.white, 0.4))
	for i in range(6):
		_add_box(Vector3(6, 0.15 + i * 0.3, 4 - i * 0.8), Vector3(3, 0.3 + i * 0.3, 0.8), Color(0.7, 0.7, 0.75))

	var player = preload("res://addons/fps_controller/fps_controller.gd").new()
	player.translation = Vector3(0, 1, 5)
	add_child(player)
	player.connect("look_target_changed", self, "_on_look")

	# placeholder weapon
	var gun := MeshInstance.new()
	var m := CubeMesh.new()
	m.size = Vector3(0.08, 0.1, 0.5)
	gun.mesh = m
	var mat := SpatialMaterial.new()
	mat.albedo_color = Color(0.15, 0.15, 0.17)
	gun.material_override = mat
	player.weapon_holder.add_child(gun)

	# crosshair
	var cl := CanvasLayer.new()
	var lbl := Label.new()
	lbl.text = "+"
	lbl.anchor_left = 0.5
	lbl.anchor_right = 0.5
	lbl.anchor_top = 0.5
	lbl.anchor_bottom = 0.5
	lbl.margin_left = -6
	lbl.margin_top = -10
	cl.add_child(lbl)
	add_child(cl)


func _on_look(target) -> void:
	print("Looking at: ", target)


func _add_box(pos: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody.new()
	body.translation = pos
	var cs := CollisionShape.new()
	var bs := BoxShape.new()
	bs.extents = size * 0.5
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance.new()
	var cm := CubeMesh.new()
	cm.size = size
	mi.mesh = cm
	var mat := SpatialMaterial.new()
	mat.albedo_color = color
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)
