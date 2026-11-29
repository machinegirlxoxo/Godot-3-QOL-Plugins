tool
extends Spatial
class_name VegetationGrass, "res://addons/LevelBuilder/grass_node/icon.svg"
# VegetationGrass - one node that does everything:
#   * add it like any other node (Add Node > VegetationGrass), no script attaching needed
#   * all VegetationField settings are on this node (area, density, blades, colours, wind, terrain...)
#   * "Global Settings": quality preset, density scale, blade caps, distances, colour grade, wind scale
#   * "Collision": grass bends away from bodies walking through it
#       - Group empty  -> every body that touches the grass area pushes it
#       - Group "player" (or "player, npc") -> only bodies in those groups (or children of such nodes)
# The native VegetationField is created as a hidden child, so it is never saved into your scene.

const NativeField = preload("res://addons/LevelBuilder/vegetation/VegetationField.gdns")
const BaseShader = preload("res://addons/LevelBuilder/grass_node/grass_interactive.shader")

const GROUP := "vegetation_grass"
const MAX_SLOTS := 16
const PRESET_NAMES := "Low,Medium,High,Ultra,Custom"
const CUSTOM := 4
const PRESETS := [
	{"global_density_scale": 0.35, "global_max_blades": 2, "global_max_segments": 1, "global_view_distance": 60.0, "global_lod_near": 12.0, "global_lod_mid": 30.0},
	{"global_density_scale": 0.65, "global_max_blades": 3, "global_max_segments": 2, "global_view_distance": 90.0, "global_lod_near": 20.0, "global_lod_mid": 50.0},
	{"global_density_scale": 1.0, "global_max_blades": 4, "global_max_segments": 3, "global_view_distance": 130.0, "global_lod_near": 30.0, "global_lod_mid": 70.0},
	{"global_density_scale": 1.35, "global_max_blades": 6, "global_max_segments": 4, "global_view_distance": 220.0, "global_lod_near": 55.0, "global_lod_mid": 120.0},
]

# [group, prefix, [ [name, type, default, hint, hint_string, kind] ... ]]
# kind: "" = always, "g" = grass mode only, "m" = mesh mode only, "n" = node only (not sent to the field),
#       "s" = node only + hidden storage (data written by the painter)
var _layout := []
var _defs := {}      # name -> definition
var _vals := {}      # name -> value the user set (never contains global-setting results)
var _pushed := {}    # name -> value last sent to the native field

var _field = null
var _shader: Shader
var _tex: ImageTexture
var _img: Image
var _area: Area
var _area_shape: CollisionShape
var _tracked := {}   # instance_id -> entry
var _pushers := []   # manual entries (add_pusher)
var _last_data := PoolRealArray()
var _flush_queued := false
var _tex_dirty := true
var _blank: ImageTexture      # empty density map used until something is painted -> no grass by default

func _init() -> void:
	_build_layout()

func _build_layout() -> void:
	var R = PROPERTY_HINT_RANGE
	_layout = [
		["Field", "", [
			["mode", TYPE_INT, 0, PROPERTY_HINT_ENUM, "Grass,Mesh", ""],
			["area_size", TYPE_VECTOR2, Vector2(100, 100), 0, "", ""],
			["density", TYPE_REAL, 6.0, 0, "", ""],
			["max_instances", TYPE_INT, 4000000, 0, "", ""],
			["seed", TYPE_INT, 1, 0, "", ""],
			["chunk_size", TYPE_REAL, 16.0, 0, "", ""],
			["build_budget_ms", TYPE_REAL, 4.0, 0, "", ""],
			["max_slope_deg", TYPE_REAL, 50.0, R, "0,90,1", ""],
			["density_map", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Texture", ""],
		]],
		["Terrain", "", [
			["y_offset", TYPE_REAL, 0.0, 0, "", ""],
			["heightmap", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Texture", ""],
			["heightmap_size", TYPE_VECTOR2, Vector2(100, 100), 0, "", ""],
			["height_scale", TYPE_REAL, 10.0, 0, "", ""],
			["height_offset", TYPE_REAL, 0.0, 0, "", ""],
			["snap_to_surface", TYPE_BOOL, true, 0, "", "n"],
			["surface_map", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Texture", "s"],
			["surface_min", TYPE_REAL, 0.0, 0, "", "s"],
			["surface_range", TYPE_REAL, 1.0, 0, "", "s"],
		]],
		["Distance", "", [
			["view_distance", TYPE_REAL, 120.0, 0, "", ""],
			["lod_near", TYPE_REAL, 30.0, 0, "", ""],
			["lod_mid", TYPE_REAL, 70.0, 0, "", ""],
		]],
		["Blades", "", [
			["blade_height", TYPE_REAL, 0.6, 0, "", "g"],
			["blade_width", TYPE_REAL, 0.05, 0, "", "g"],
			["height_variation", TYPE_REAL, 0.4, 0, "", "g"],
			["blades_per_tuft", TYPE_INT, 4, R, "1,8,1", "g"],
			["blade_segments", TYPE_INT, 3, R, "1,6,1", "g"],
			["tuft_radius", TYPE_REAL, 0.12, 0, "", "g"],
		]],
		["Look", "", [
			["color_base", TYPE_COLOR, Color(0.07, 0.22, 0.04, 1.0), 0, "", "g"],
			["color_tip", TYPE_COLOR, Color(0.42, 0.62, 0.14, 1.0), 0, "", "g"],
			["color_variation", TYPE_REAL, 0.25, R, "0,1,0.01", "g"],
			["roughness", TYPE_REAL, 0.3, R, "0,1,0.01", "g"],
			["specular", TYPE_REAL, 0.5, R, "0,1,0.01", "g"],
			["translucency", TYPE_REAL, 0.8, R, "0,2,0.01", "g"],
			["translucency_color", TYPE_COLOR, Color(0.62, 0.85, 0.12, 1.0), 0, "", "g"],
			["normal_up_blend", TYPE_REAL, 0.35, R, "0,1,0.01", "g"],
			["blade_curvature", TYPE_REAL, 0.9, R, "0,1.5,0.01", "g"],
			["custom_shader", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Shader", "g"],
		]],
		["Wind", "", [
			["wind_strength", TYPE_REAL, 0.35, 0, "", "g"],
			["wind_speed", TYPE_REAL, 1.2, 0, "", "g"],
			["wind_scale", TYPE_REAL, 0.08, 0, "", "g"],
			["wind_dir", TYPE_VECTOR2, Vector2(1, 0.3), 0, "", "g"],
		]],
		["Mesh Mode", "", [
			["mesh", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Mesh", "m"],
			["mesh_lod", TYPE_OBJECT, null, PROPERTY_HINT_RESOURCE_TYPE, "Mesh", "m"],
			["mesh_source", TYPE_NODE_PATH, NodePath(""), 0, "", "m"],
			["lod_switch_distance", TYPE_REAL, 40.0, 0, "", "m"],
			["min_scale", TYPE_REAL, 0.8, 0, "", "m"],
			["max_scale", TYPE_REAL, 1.25, 0, "", "m"],
			["cast_shadows", TYPE_BOOL, false, 0, "", "m"],
		]],
		["Global Settings", "global_", [
			["global_enabled", TYPE_BOOL, true, 0, "", "n"],
			["global_preset", TYPE_INT, 2, PROPERTY_HINT_ENUM, PRESET_NAMES, "n"],
			["global_density_scale", TYPE_REAL, 1.0, R, "0.05,5,0.05", "n"],
			["global_max_blades", TYPE_INT, 4, R, "1,8,1", "n"],
			["global_max_segments", TYPE_INT, 3, R, "1,6,1", "n"],
			["global_view_distance", TYPE_REAL, 130.0, R, "0,600,1", "n"],
			["global_lod_near", TYPE_REAL, 30.0, R, "0,400,1", "n"],
			["global_lod_mid", TYPE_REAL, 70.0, R, "0,500,1", "n"],
			["global_brightness", TYPE_REAL, 1.0, R, "0.2,2,0.01", "n"],
			["global_saturation", TYPE_REAL, 1.0, R, "0,2,0.01", "n"],
			["global_wind_strength", TYPE_REAL, 1.0, R, "0,3,0.05", "n"],
			["global_wind_speed", TYPE_REAL, 1.0, R, "0,3,0.05", "n"],
		]],
		["Collision", "collision_", [
			["collision_enabled", TYPE_BOOL, true, 0, "", "n"],
			["collision_group", TYPE_STRING, "", 0, "", "n"],
			["collision_mask", TYPE_INT, 1048575, PROPERTY_HINT_LAYERS_3D_PHYSICS, "", "n"],
			["collision_include_static", TYPE_BOOL, false, 0, "", "n"],
			["collision_include_areas", TYPE_BOOL, false, 0, "", "n"],
			["collision_max_pushers", TYPE_INT, 8, R, "1,16,1", "n"],
			["collision_radius_padding", TYPE_REAL, 0.35, R, "0,3,0.05", "n"],
			["collision_min_radius", TYPE_REAL, 0.5, R, "0.05,5,0.05", "n"],
			["collision_max_radius", TYPE_REAL, 3.0, R, "0.1,10,0.1", "n"],
			["collision_strength", TYPE_REAL, 1.0, R, "0,3,0.05", "n"],
			["collision_sink", TYPE_REAL, 0.35, R, "0,1,0.01", "n"],
			["collision_detect_height", TYPE_REAL, 0.0, 0, "", "n"],
		]],
	]
	_defs.clear()
	for g in _layout:
		for p in g[2]:
			_defs[p[0]] = {"type": p[1], "def": p[2], "hint": p[3], "hs": p[4], "kind": p[5]}

# ------------------------------------------------------------------ property plumbing

func _get_property_list() -> Array:
	var out := []
	var grass = int(_vals.get("mode", 0)) == 0
	for g in _layout:
		out.append({"name": g[0], "type": TYPE_NIL, "hint_string": g[1], "usage": PROPERTY_USAGE_GROUP})
		for p in g[2]:
			var usage = PROPERTY_USAGE_DEFAULT
			if (p[5] == "g" and not grass) or (p[5] == "m" and grass) or p[5] == "s":
				usage = PROPERTY_USAGE_STORAGE     # kept in the scene, hidden in the inspector
			out.append({"name": p[0], "type": p[1], "hint": p[3], "hint_string": p[4], "usage": usage})
	return out

func _get(name: String):
	if _defs.has(name):
		return _vals.get(name, _defs[name].def)
	return null

func _set(name: String, value) -> bool:
	if not _defs.has(name):
		return false
	_vals[name] = value
	if name == "global_preset":
		_apply_preset(int(value))
	elif PRESETS[0].has(name) and is_inside_tree() and int(_get("global_preset")) != CUSTOM:
		_vals["global_preset"] = CUSTOM     # edited by hand -> Custom
		property_list_changed_notify()
	elif name == "mode" and is_inside_tree():
		property_list_changed_notify()
	_queue_flush()
	return true

func _apply_preset(index: int) -> void:
	if index >= 0 and index < PRESETS.size():
		for k in PRESETS[index]:
			_vals[k] = PRESETS[index][k]
		if is_inside_tree():
			property_list_changed_notify()

# ------------------------------------------------------------------ lifecycle

func _enter_tree() -> void:
	add_to_group(GROUP)

func _ready() -> void:
	_shader = BaseShader.duplicate()
	_img = Image.new()
	_img.create(MAX_SLOTS, 3, false, Image.FORMAT_RGBAF)
	_tex = ImageTexture.new()
	_tex.create_from_image(_img, 0)
	_shader.set_default_texture_param("interactors", _tex)
	_create_field()
	if not Engine.editor_hint:
		_create_detector()
	set_process(not Engine.editor_hint)

func _create_field() -> void:
	_field = NativeField.new()
	_field.name = "_VegetationField"     # no owner: hidden in the scene tree and never saved
	_push_all()
	add_child(_field)

func _create_detector() -> void:
	_area = Area.new()
	_area.name = "_GrassDetector"
	_area.collision_layer = 0
	_area.collision_mask = int(_get("collision_mask"))
	_area.monitorable = false
	_area_shape = CollisionShape.new()
	_area_shape.shape = BoxShape.new()
	_area.add_child(_area_shape)
	add_child(_area)
	_area.connect("body_entered", self, "_on_enter")
	_area.connect("body_exited", self, "_on_exit")
	_area.connect("area_entered", self, "_on_enter")
	_area.connect("area_exited", self, "_on_exit")
	_update_detector()

func _queue_flush() -> void:
	if _flush_queued or _field == null:
		return
	_flush_queued = true
	call_deferred("_flush")

func _flush() -> void:
	_flush_queued = false
	if _field == null or not is_instance_valid(_field):
		return
	_push_all()
	_update_detector()

# ------------------------------------------------------------------ global settings -> field values

func _effective_values() -> Dictionary:
	var v := {}
	for g in _layout:
		for p in g[2]:
			if p[5] != "n" and p[5] != "s":
				v[p[0]] = _vals.get(p[0], p[2])
	v["custom_shader"] = v["custom_shader"] if v["custom_shader"] != null else _shader
	# Nothing painted yet -> an all-black density map, so a new node does not cover the area in grass.
	if v["density_map"] == null:
		v["density_map"] = _get_blank()
	# Painted on arbitrary geometry: the painter recorded the surface height, the field follows it.
	var sm = _get("surface_map")
	if v["heightmap"] == null and sm != null and bool(_get("snap_to_surface")):
		v["heightmap"] = sm
		v["heightmap_size"] = v["area_size"]
		v["y_offset"] = 0.0
		v["height_offset"] = float(_get("surface_min"))
		v["height_scale"] = float(_get("surface_range"))
	var ms = v["mesh_source"]
	if ms is NodePath and not ms.is_empty() and is_inside_tree() and has_node(ms):
		v["mesh_source"] = get_node(ms).get_path()
	if int(v["mode"]) != 0 or not bool(_get("global_enabled")):
		return v
	v["density"] = float(v["density"]) * float(_get("global_density_scale"))
	v["blades_per_tuft"] = int(min(int(v["blades_per_tuft"]), int(_get("global_max_blades"))))
	v["blade_segments"] = int(min(int(v["blade_segments"]), int(_get("global_max_segments"))))
	var view = _or(float(_get("global_view_distance")), float(v["view_distance"]))
	var near = _or(float(_get("global_lod_near")), float(v["lod_near"]))
	var mid = _or(float(_get("global_lod_mid")), float(v["lod_mid"]))
	mid = min(mid, view)
	near = min(near, mid)
	v["view_distance"] = view
	v["lod_near"] = near
	v["lod_mid"] = mid
	var bri = float(_get("global_brightness"))
	var sat = float(_get("global_saturation"))
	v["color_base"] = _grade(v["color_base"], sat, bri)
	v["color_tip"] = _grade(v["color_tip"], sat, bri)
	v["wind_strength"] = float(v["wind_strength"]) * float(_get("global_wind_strength"))
	v["wind_speed"] = float(v["wind_speed"]) * float(_get("global_wind_speed"))
	return v

func _push_all() -> void:
	if _field == null:
		return
	var eff = _effective_values()
	for k in eff:
		if _pushed.has(k) and typeof(_pushed[k]) == typeof(eff[k]) and _pushed[k] == eff[k]:
			continue
		_pushed[k] = eff[k]
		_field.set(k, eff[k])

func _get_blank() -> ImageTexture:
	if _blank == null:
		var im = Image.new()
		im.create(4, 4, false, Image.FORMAT_L8)
		im.fill(Color(0, 0, 0, 1))
		_blank = ImageTexture.new()
		_blank.create_from_image(im, 0)
	return _blank

static func _or(override_value: float, own_value: float) -> float:
	return override_value if override_value > 0.0 else own_value

static func _grade(c: Color, sat: float, bri: float) -> Color:
	if is_equal_approx(sat, 1.0) and is_equal_approx(bri, 1.0):
		return c
	return Color.from_hsv(c.h, clamp(c.s * sat, 0.0, 1.0), clamp(c.v * bri, 0.0, 1.0), c.a)

# ------------------------------------------------------------------ public API

func rebuild() -> void:
	# painted textures are edited in place: hand them to the field again so it re-reads the pixels
	_pushed.erase("density_map")
	_pushed.erase("heightmap")
	_push_all()
	if _field:
		_field.rebuild()

func get_stats():
	return _field.get_stats() if _field else {}

func get_field():
	return _field

func is_vegetation_grass() -> bool:
	return true

func set_preset(preset) -> void:
	var idx = preset
	if typeof(preset) == TYPE_STRING:
		idx = PRESET_NAMES.split(",").find(preset)
	if idx < 0:
		push_warning("VegetationGrass: unknown preset " + str(preset))
		return
	_set("global_preset", int(idx))

# set_global("density_scale", 0.5) / set_global("view_distance", 80.0) / set_global("brightness", 0.9)
func set_global(key: String, value) -> void:
	var n = "global_" + key
	if not _defs.has(n):
		push_warning("VegetationGrass: unknown global setting " + key)
		return
	_vals[n] = value
	if PRESETS[0].has(n):
		_vals["global_preset"] = CUSTOM
	_queue_flush()

func get_global(key: String):
	return _get("global_" + key)

# Make a node that is not a physics body (e.g. a plain Spatial) push the grass.
func add_pusher(node: Spatial, radius := 0.8, height := 1.8) -> void:
	for e in _pushers:
		if e.node == node:
			return
	_pushers.append({"node": node, "radius": radius, "height": height, "s": 0.0, "leaving": false, "fixed": true})

func remove_pusher(node: Spatial) -> void:
	for e in _pushers:
		if e.node == node:
			e.leaving = true

static func set_preset_all(tree: SceneTree, preset) -> void:
	for n in tree.get_nodes_in_group(GROUP):
		n.set_preset(preset)

static func set_global_all(tree: SceneTree, key: String, value) -> void:
	for n in tree.get_nodes_in_group(GROUP):
		n.set_global(key, value)

# ------------------------------------------------------------------ collision detection

func _update_detector() -> void:
	if _area == null:
		return
	_area.collision_mask = int(_get("collision_mask"))
	_area.monitoring = bool(_get("collision_enabled"))
	var size: Vector2 = _get("area_size")
	var h = float(_get("collision_detect_height"))
	if h <= 0.0:
		h = max(float(_get("height_scale")), 0.0) + 40.0
	var base = float(_get("y_offset")) + float(_get("height_offset")) - 20.0
	(_area_shape.shape as BoxShape).extents = Vector3(size.x * 0.5, h * 0.5, size.y * 0.5)
	_area_shape.translation = Vector3(0, base + h * 0.5, 0)

func _on_enter(body) -> void:
	if not _accepts(body):
		return
	var id = body.get_instance_id()
	if _tracked.has(id):
		_tracked[id].leaving = false
		return
	_tracked[id] = {"node": body, "box": _local_box(body), "s": 0.0, "leaving": false, "fixed": false}

func _on_exit(body) -> void:
	var id = body.get_instance_id()
	if _tracked.has(id):
		_tracked[id].leaving = true

func _accepts(body) -> bool:
	if body == _area or not (body is Spatial):
		return false
	if body is StaticBody and not bool(_get("collision_include_static")):
		return false
	if body is Area and not bool(_get("collision_include_areas")):
		return false
	var groups = String(_get("collision_group")).strip_edges()
	if groups == "":
		return true     # no group set -> all collisions
	var names = []
	for g in groups.split(","):
		if g.strip_edges() != "":
			names.append(g.strip_edges())
	if names.empty():
		return true
	var n = body
	while n != null and n != get_tree().root:
		for g in names:
			if n.is_in_group(g):
				return true
		n = n.get_parent()
	return false

# Bounding box of all of a body's collision shapes, in the body's local space.
func _local_box(body) -> AABB:
	var box := AABB()
	var have := false
	for owner_id in body.get_shape_owners():
		if body.is_shape_owner_disabled(owner_id):
			continue
		var xf: Transform = body.shape_owner_get_transform(owner_id)
		for i in range(body.shape_owner_get_shape_count(owner_id)):
			var bb: AABB = xf.xform(_shape_aabb(body.shape_owner_get_shape(owner_id, i)))
			box = bb if not have else box.merge(bb)
			have = true
	if not have:
		box = AABB(Vector3(-0.4, 0.0, -0.4), Vector3(0.8, 1.6, 0.8))
	return box

func _shape_aabb(s) -> AABB:
	if s is SphereShape:
		return AABB(Vector3(-s.radius, -s.radius, -s.radius), Vector3(s.radius, s.radius, s.radius) * 2.0)
	if s is CapsuleShape:     # Godot 3 capsules run along local Z
		var hz = s.height * 0.5 + s.radius
		return AABB(Vector3(-s.radius, -s.radius, -hz), Vector3(s.radius * 2.0, s.radius * 2.0, hz * 2.0))
	if s is CylinderShape:
		return AABB(Vector3(-s.radius, -s.height * 0.5, -s.radius), Vector3(s.radius * 2.0, s.height, s.radius * 2.0))
	if s is BoxShape:
		return AABB(-s.extents, s.extents * 2.0)
	var m = s.get_debug_mesh()
	return m.get_aabb() if m else AABB(Vector3(-0.4, 0.0, -0.4), Vector3(0.8, 1.6, 0.8))

func _process(delta: float) -> void:
	if _field == null or _img == null:
		return
	var list := []
	_collect(_tracked, delta, list)
	var pushers_dict := {}
	for i in range(_pushers.size()):
		pushers_dict[i] = _pushers[i]
	_collect(pushers_dict, delta, list)
	for i in range(_pushers.size() - 1, -1, -1):
		var e = _pushers[i]
		if not is_instance_valid(e.node) or (e.leaving and e.s <= 0.0):
			_pushers.remove(i)

	var limit = int(_get("collision_max_pushers"))
	if list.size() > limit:
		var cam = get_viewport().get_camera()
		var ref = cam.global_transform.origin if cam else global_transform.origin
		list = _nearest(list, ref, limit)

	var data := PoolRealArray()
	var strength = float(_get("collision_strength"))
	var sink = float(_get("collision_sink"))
	for item in list:
		data.append_array([item.cx, item.base, item.cz, item.r, item.base, item.h, item.s * strength, sink])
	if data == _last_data and not _tex_dirty:
		return
	_last_data = data
	_tex_dirty = false
	_img.fill(Color(0, 0, 0, 0))
	_img.lock()
	for i in range(list.size()):
		var j = i * 8
		_img.set_pixel(i, 0, Color(data[j], data[j + 1], data[j + 2], data[j + 3]))
		_img.set_pixel(i, 1, Color(data[j + 4], data[j + 5], data[j + 6], data[j + 7]))
	_img.set_pixel(0, 2, Color(list.size(), 0, 0, 0))
	_img.unlock()
	_tex.set_data(_img)

func _nearest(list: Array, ref: Vector3, limit: int) -> Array:
	for item in list:
		item["d"] = Vector2(item.cx - ref.x, item.cz - ref.z).length_squared()
	list.sort_custom(self, "_by_distance")
	return list.slice(0, limit - 1)

func _by_distance(a, b) -> bool:
	return a.d < b.d

func _collect(source: Dictionary, delta: float, out: Array) -> void:
	var pad = float(_get("collision_radius_padding"))
	var rmin = float(_get("collision_min_radius"))
	var rmax = float(_get("collision_max_radius"))
	for id in source.keys():
		var e = source[id]
		if not is_instance_valid(e.node) or not e.node.is_inside_tree():
			if e.fixed:
				e.leaving = true
				e.s = 0.0
			else:
				_tracked.erase(id)
			continue
		e.s = move_toward(e.s, 0.0 if e.leaving else 1.0, delta * 6.0)
		if e.leaving and e.s <= 0.0:
			if not e.fixed:
				_tracked.erase(id)
			continue
		var item := {"s": e.s}
		if e.fixed:
			var o: Vector3 = e.node.global_transform.origin
			item["cx"] = o.x
			item["cz"] = o.z
			item["base"] = o.y
			item["h"] = e.height
			item["r"] = clamp(e.radius, rmin, rmax)
		else:
			var wb: AABB = e.node.global_transform.xform(e.box)
			var c = wb.position + wb.size * 0.5
			item["cx"] = c.x
			item["cz"] = c.z
			item["base"] = wb.position.y
			item["h"] = max(wb.size.y, 0.1)
			item["r"] = clamp(max(wb.size.x, wb.size.z) * 0.5 + pad, rmin, rmax)
		out.append(item)
