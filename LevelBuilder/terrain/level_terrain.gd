tool
extends Spatial
class_name LevelTerrain, "res://addons/LevelBuilder/icon.svg"
# Terrain created and edited from the Level Builder tab.
#   * height lives in a float image (0..1, multiplied by height_scale), drawn by vertex displacement
#   * texture painting uses a 4-channel splat map (one channel per texture layer)
#   * grass layers (VegetationGrass nodes) are children; they follow the terrain height automatically
# You normally never add this node by hand: use Level Builder > New Terrain.

const TerrainShader = preload("res://addons/LevelBuilder/terrain/terrain.shader")
const GrassScript = preload("res://addons/LevelBuilder/grass_node/vegetation_grass.gd")
const GROUP := "level_terrain"
const LAYERS := 8              # texture layers (two RGBA splat maps)
const MIN_LAYERS := 4          # layers shown by default; more are added from the Textures panel
const DATA_DIR := "level_builder"

enum { H_RAISE, H_SMOOTH, H_FLATTEN, H_RESTORE }

# Emitted whenever the real (CPU) mesh was rebuilt from the heightmap. Anything that reads mesh data
# (voxel / SDF / probe based GI such as RTGI plugins) can connect to this or define
# `on_terrain_changed(terrain)` and join the group "level_terrain_listeners".
signal terrain_changed
const LISTENER_GROUP := "level_terrain_listeners"
const COLLISION_NAME := "TerrainCollision"
const NAV_NAME := "TerrainNavigation"
const NAV_GROUP := "level_terrain_navsource"
var _idx_cache := PoolIntArray()
var _idx_cache_w := 0
var _idx_cache_h := 0

export(Vector2) var size := Vector2(128, 128) setget set_size
export(float, 1.0, 600.0) var height_scale := 40.0 setget set_height_scale
export var generate_collision := true
# Closes the terrain into a watertight volume: vertical walls around the edge plus a bottom cap, so GI / RTGI / baked
# lighting cannot leak in under or through the edge of the (otherwise paper-thin) ground. 0 = open sheet.
export(float, 0.0, 100.0) var skirt_depth := 2.0 setget set_skirt_depth

var height_map: Texture      # saved: float heightmap (.res next to the scene)
var splat_map: Texture       # saved: RGBA splat weights of layers 1-4 (.res next to the scene)
var splat2_map: Texture      # saved: RGBA splat weights of layers 5-8
var base_map: Texture        # saved: the "restore point" heights the Restore brush paints back (.res next to the scene)
var layer_count := MIN_LAYERS            # how many texture layers are in use (4..8)
var layer_tex := [null, null, null, null, null, null, null, null]
var layer_color := [Color(0.28, 0.45, 0.16), Color(0.45, 0.33, 0.2), Color(0.5, 0.5, 0.5), Color(0.78, 0.72, 0.5),
		Color(0.9, 0.9, 0.9), Color(0.55, 0.62, 0.7), Color(0.6, 0.25, 0.2), Color(0.25, 0.25, 0.28)]
var layer_tile := [4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0, 4.0]    # metres per texture repeat

var height_img: Image        # editable copies (editor only)
var splat_img: Image
var splat2_img: Image
var base_img: Image          # restore point (same size as height_img)
var _base_dirty := false
var _height_tex: ImageTexture
var _splat_tex: ImageTexture
var _splat2_tex: ImageTexture
var _h_dirty := false
var _s_dirty := false
var _mesh_inst: MeshInstance
var _mat: ShaderMaterial
var _body: StaticBody

# ------------------------------------------------------------------ properties

func _get_property_list() -> Array:
	var out := [
		{"name": "height_map", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "Texture", "usage": PROPERTY_USAGE_STORAGE},
		{"name": "splat_map", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "Texture", "usage": PROPERTY_USAGE_STORAGE},
		{"name": "splat2_map", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "Texture", "usage": PROPERTY_USAGE_STORAGE},
		{"name": "base_map", "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "Texture", "usage": PROPERTY_USAGE_STORAGE},
		{"name": "layer_count", "type": TYPE_INT, "usage": PROPERTY_USAGE_STORAGE},
	]
	for i in range(LAYERS):
		out.append({"name": "layer%d/texture" % i, "type": TYPE_OBJECT, "hint": PROPERTY_HINT_RESOURCE_TYPE, "hint_string": "Texture"})
		out.append({"name": "layer%d/color" % i, "type": TYPE_COLOR})
		out.append({"name": "layer%d/tile_size" % i, "type": TYPE_REAL})
	return out

func _get(prop):
	if prop.begins_with("layer") and "/" in prop:
		var parts = prop.split("/")
		var i = int(parts[0].substr(5))
		if i >= 0 and i < LAYERS:
			match parts[1]:
				"texture":
					return layer_tex[i]
				"color":
					return layer_color[i]
				"tile_size":
					return layer_tile[i]
	return null

func _set(prop, value) -> bool:
	if prop.begins_with("layer") and "/" in prop:
		var parts = prop.split("/")
		var i = int(parts[0].substr(5))
		if i >= 0 and i < LAYERS:
			set_layer(i, parts[1], value)
			return true
	return false

func set_layer(i: int, key: String, value) -> void:
	match key:
		"texture":
			layer_tex[i] = value
		"color":
			layer_color[i] = value
		"tile_size":
			layer_tile[i] = max(float(value), 0.05)
	_apply_material()

func set_layer_count(n: int) -> void:
	layer_count = int(clamp(n, MIN_LAYERS, LAYERS))

func set_size(v: Vector2) -> void:
	size = Vector2(max(v.x, 1.0), max(v.y, 1.0))
	if _mesh_inst != null:
		_rebuild_mesh()
		_apply_material()
		if Engine.editor_hint:
			relink_all()

func set_skirt_depth(v: float) -> void:
	skirt_depth = max(v, 0.0)
	if _mesh_inst != null:
		_rebuild_mesh()

func set_height_scale(v: float) -> void:
	height_scale = max(v, 0.1)
	if _mesh_inst != null:
		_rebuild_mesh()
		_apply_material()
		if Engine.editor_hint:
			relink_all()

func is_level_terrain() -> bool:
	return true

# ------------------------------------------------------------------ lifecycle

func _enter_tree() -> void:
	add_to_group(GROUP)

func _ready() -> void:
	if height_map == null:
		create_flat(129)
	if splat_map == null:
		create_splat(512)
	if splat2_map == null:
		create_splat2(int(splat_map.get_width()))
	_rebuild_mesh()
	_apply_material()
	if not Engine.editor_hint:
		_build_collision()

func _tex_res() -> Vector2:
	if height_img != null:
		return Vector2(height_img.get_width(), height_img.get_height())
	if height_map != null:
		return Vector2(height_map.get_width(), height_map.get_height())
	return Vector2(129, 129)

func _rebuild_mesh() -> void:
	if _mesh_inst == null:
		_mesh_inst = MeshInstance.new()
		_mesh_inst.name = "_TerrainMesh"      # no owner: never saved in the scene
		_mat = ShaderMaterial.new()
		_mat.shader = TerrainShader
		add_child(_mesh_inst)
	_mesh_inst.material_override = _mat
	_mesh_inst.set_custom_aabb(AABB(Vector3(-size.x * 0.5, -skirt_depth - 1.0, -size.y * 0.5), Vector3(size.x, height_scale + skirt_depth + 2.0, size.y)))
	bake_mesh()

# Image with the heights, whether we are editing (height_img) or running a saved scene (height_map only).
func _height_image() -> Image:
	if height_img != null:
		return height_img
	if height_map == null:
		return null
	var src = height_map.get_data()
	if src == null or src.is_empty():
		return null
	var im = Image.new()
	im.copy_from(src)
	if im.is_compressed():
		im.decompress()
	im.convert(Image.FORMAT_RF)
	return im

# Build a REAL displaced mesh from the heightmap. The shader still displaces on the GPU (instant feedback
# while sculpting), but the mesh itself now carries the true heights and normals too, so GI / baking /
# voxelisation plugins that read mesh data see the sculpted terrain instead of a flat plane.
func bake_mesh() -> void:
	if _mesh_inst == null:
		return
	var im = _height_image()
	if im == null:
		return
	var w = im.get_width()
	var h = im.get_height()
	if w < 2 or h < 2:
		return
	var hs := PoolRealArray()
	hs.resize(w * h)
	im.lock()
	for y in range(h):
		for x in range(w):
			hs[y * w + x] = im.get_pixel(x, y).r * height_scale
	im.unlock()
	var verts := PoolVector3Array()
	var norms := PoolVector3Array()
	var uvs := PoolVector2Array()
	var cols := PoolColorArray()
	verts.resize(w * h)
	norms.resize(w * h)
	uvs.resize(w * h)
	cols.resize(w * h)
	var sx = size.x / float(w - 1)
	var sz = size.y / float(h - 1)
	for y in range(h):
		var ym = int(max(y - 1, 0))
		var yp = int(min(y + 1, h - 1))
		for x in range(w):
			var xm = int(max(x - 1, 0))
			var xp = int(min(x + 1, w - 1))
			var i = y * w + x
			verts[i] = Vector3(x * sx - size.x * 0.5, hs[i], y * sz - size.y * 0.5)
			norms[i] = Vector3((hs[y * w + xm] - hs[y * w + xp]) / (2.0 * sx), 1.0, (hs[ym * w + x] - hs[yp * w + x]) / (2.0 * sz)).normalized()
			uvs[i] = Vector2(float(x) / (w - 1), float(y) / (h - 1))
			cols[i] = Color(0, 0, 0, 1)
	if _idx_cache_w != w or _idx_cache_h != h:
		_idx_cache = PoolIntArray()
		_idx_cache.resize((w - 1) * (h - 1) * 6)
		var k = 0
		for y in range(h - 1):
			for x in range(w - 1):
				var a = y * w + x
				var b = a + 1
				var c = a + w
				var d = c + 1
				_idx_cache[k] = a
				_idx_cache[k + 1] = b
				_idx_cache[k + 2] = c
				_idx_cache[k + 3] = b
				_idx_cache[k + 4] = d
				_idx_cache[k + 5] = c
				k += 6
		_idx_cache_w = w
		_idx_cache_h = h
	var idx := _idx_cache
	if skirt_depth > 0.001:
		idx = _add_skirt(verts, norms, uvs, cols, hs, w, h, idx)
	var arrays := []
	arrays.resize(ArrayMesh.ARRAY_MAX)
	arrays[ArrayMesh.ARRAY_VERTEX] = verts
	arrays[ArrayMesh.ARRAY_NORMAL] = norms
	arrays[ArrayMesh.ARRAY_TEX_UV] = uvs
	arrays[ArrayMesh.ARRAY_COLOR] = cols
	arrays[ArrayMesh.ARRAY_INDEX] = idx
	var am = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_inst.mesh = am
	_mesh_inst.material_override = _mat
	# RTGI only feeds ShaderMaterials it finds as a surface material (not material_override), so set it there too.
	# The override still wins for rendering, so nothing changes visually.
	_mesh_inst.set_surface_material(0, _mat)
	emit_signal("terrain_changed")
	if is_inside_tree():
		get_tree().call_group(LISTENER_GROUP, "on_terrain_changed", self)

# Appends the four side walls and the bottom cap (all facing outwards) and returns the extended index array.
func _add_skirt(verts: PoolVector3Array, norms: PoolVector3Array, uvs: PoolVector2Array, cols: PoolColorArray, hs: PoolRealArray, w: int, h: int, idx: PoolIntArray) -> PoolIntArray:
	var out := idx
	var floor_y = -skirt_depth
	var hx = size.x * 0.5
	var hz = size.y * 0.5
	var top_c = Color(0, 1, 0, 1)
	var bot_c = Color(1, 1, 0, 1)
	# the four sides: sample list of (x, z) edge points, outward normal
	var sides := []
	var s0 := []
	var s1 := []
	var s2 := []
	var s3 := []
	for x in range(w):
		s0.append(Vector3(x, 0, 0))              # z = -hz  (north)
		s1.append(Vector3(x, 0, h - 1))          # z = +hz  (south)
	for y in range(h):
		s2.append(Vector3(0, 0, y))              # x = -hx  (west)
		s3.append(Vector3(w - 1, 0, y))          # x = +hx  (east)
	sides = [[s0, Vector3(0, 0, -1)], [s1, Vector3(0, 0, 1)], [s2, Vector3(-1, 0, 0)], [s3, Vector3(1, 0, 0)]]
	for side in sides:
		var pts: Array = side[0]
		var nrm: Vector3 = side[1]
		var base = verts.size()
		var n = pts.size()
		verts.resize(base + n * 2)
		norms.resize(base + n * 2)
		uvs.resize(base + n * 2)
		cols.resize(base + n * 2)
		for k in range(n):
			var gx = int(pts[k].x)
			var gz = int(pts[k].z)
			var px = gx * (size.x / float(w - 1)) - hx
			var pz = gz * (size.y / float(h - 1)) - hz
			verts[base + k] = Vector3(px, hs[gz * w + gx], pz)
			verts[base + n + k] = Vector3(px, floor_y, pz)
			norms[base + k] = nrm
			norms[base + n + k] = nrm
			var uv = Vector2(float(gx) / (w - 1), float(gz) / (h - 1))
			uvs[base + k] = uv
			uvs[base + n + k] = uv
			cols[base + k] = top_c
			cols[base + n + k] = bot_c
		for k in range(n - 1):
			out = _quad(out, verts, base + k, base + k + 1, base + n + k + 1, base + n + k, nrm)
	# bottom cap
	var cb = verts.size()
	verts.resize(cb + 4)
	norms.resize(cb + 4)
	uvs.resize(cb + 4)
	cols.resize(cb + 4)
	var corners = [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]
	for k in range(4):
		verts[cb + k] = Vector3(corners[k].x, floor_y, corners[k].y)
		norms[cb + k] = Vector3(0, -1, 0)
		uvs[cb + k] = Vector2(corners[k].x / size.x + 0.5, corners[k].y / size.y + 0.5)
		cols[cb + k] = bot_c
	out = _quad(out, verts, cb, cb + 1, cb + 2, cb + 3, Vector3(0, -1, 0))
	return out

# Two triangles for a quad a,b,c,d, wound so the front face looks along `outward` (Godot front faces are clockwise).
func _quad(idx: PoolIntArray, verts: PoolVector3Array, a: int, b: int, c: int, d: int, outward: Vector3) -> PoolIntArray:
	var n1 = (verts[b] - verts[a]).cross(verts[c] - verts[a])
	var n2 = (verts[c] - verts[a]).cross(verts[d] - verts[a])
	var flip = (n1 + n2).dot(outward) > 0.0
	if flip:
		idx.append_array(PoolIntArray([a, c, b, a, d, c]))
	else:
		idx.append_array(PoolIntArray([a, b, c, a, c, d]))
	return idx

# Cheap enough to call a few times a second while sculpting on normal resolutions; big ones wait for the stroke end.
func bake_mesh_live() -> void:
	if _tex_res().x <= 129.0:
		bake_mesh()

func _apply_material() -> void:
	if _mat == null:
		return
	var res = _tex_res()
	_mat.set_shader_param("height_tex", height_map)
	_mat.set_shader_param("splat_tex", splat_map)
	_mat.set_shader_param("splat2_tex", splat2_map)
	_mat.set_shader_param("terrain_size", size)
	_mat.set_shader_param("height_scale", height_scale)
	_mat.set_shader_param("tex_res", res)
	for i in range(LAYERS):
		_mat.set_shader_param("tex%d" % i, layer_tex[i])
		_mat.set_shader_param("color%d" % i, layer_color[i])
		_mat.set_shader_param("tile%d" % i, 1.0 / max(layer_tile[i], 0.05))

# Runtime collision from the heightmap (the editor does not need it).
func _build_collision() -> void:
	if not generate_collision or height_map == null:
		return
	if has_node(COLLISION_NAME):
		return      # a baked collider is saved in the scene, no need to generate one
	var src: Image = height_map.get_data()
	if src == null or src.is_empty():
		return
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RF)
	var w = src.get_width()
	var h = src.get_height()
	var data := PoolRealArray()
	data.resize(w * h)
	src.lock()
	for y in range(h):
		for x in range(w):
			data[y * w + x] = src.get_pixel(x, y).r * height_scale
	src.unlock()
	var shape = HeightMapShape.new()
	shape.map_width = w
	shape.map_depth = h
	shape.map_data = data
	_body = StaticBody.new()
	_body.name = "_TerrainBody"
	var cs = CollisionShape.new()
	cs.shape = shape
	cs.scale = Vector3(size.x / float(w - 1), 1.0, size.y / float(h - 1))
	_body.add_child(cs)
	add_child(_body)

# ------------------------------------------------------------------ baking (collision / navigation)

func _free_child(n: String) -> void:
	var c = get_node_or_null(n)
	if c != null:
		remove_child(c)
		c.free()

func has_baked_collision() -> bool:
	return has_node(COLLISION_NAME)

func has_baked_navigation() -> bool:
	return has_node(NAV_NAME)

# Bake a StaticBody + HeightMapShape that is saved with the scene (shape data goes to level_builder/*_collision.res).
func bake_collision(scene_root) -> bool:
	prepare_edit()
	var im = _height_image()
	if im == null:
		return false
	var w = im.get_width()
	var h = im.get_height()
	var data := PoolRealArray()
	data.resize(w * h)
	im.lock()
	for y in range(h):
		for x in range(w):
			data[y * w + x] = im.get_pixel(x, y).r * height_scale
	im.unlock()
	var shape = HeightMapShape.new()
	shape.map_width = w
	shape.map_depth = h
	shape.map_data = data
	_free_child(COLLISION_NAME)
	var body = StaticBody.new()
	body.name = COLLISION_NAME
	add_child(body, true)
	var cs = CollisionShape.new()
	cs.name = "CollisionShape"
	cs.shape = shape
	cs.scale = Vector3(size.x / float(w - 1), 1.0, size.y / float(h - 1))
	body.add_child(cs, true)
	_save_tex(shape, _data_base() + "_collision.res")
	if scene_root != null:
		body.owner = scene_root
		cs.owner = scene_root
	return true

# Bake a Navigation + NavigationMeshInstance child from the real terrain mesh. Returns the polygon count (0 = nothing walkable).
func bake_navigation(scene_root, cell_size := 0.5, agent_radius := 0.5, agent_height := 1.8, max_climb := 0.5, max_slope := 45.0) -> int:
	bake_mesh()
	if _mesh_inst == null:
		return 0
	_free_child(NAV_NAME)
	_mesh_inst.add_to_group(NAV_GROUP)
	var nav = Navigation.new()
	nav.name = NAV_NAME
	add_child(nav, true)
	var nmi = NavigationMeshInstance.new()
	nmi.name = "NavigationMeshInstance"
	nav.add_child(nmi, true)
	var nm = NavigationMesh.new()
	nm.set_cell_size(max(cell_size, 0.05))
	nm.set_cell_height(max(cell_size * 0.5, 0.05))
	nm.set_agent_radius(agent_radius)
	nm.set_agent_height(agent_height)
	nm.set_agent_max_climb(max_climb)
	nm.set_agent_max_slope(max_slope)
	nm.set_parsed_geometry_type(NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES)
	nm.set_source_geometry_mode(NavigationMesh.SOURCE_GEOMETRY_GROUPS_EXPLICIT)
	nm.set_source_group_name(NAV_GROUP)
	nmi.navmesh = nm
	nmi.bake_navigation_mesh()
	var polys = nm.get_polygon_count()
	_save_tex(nm, _data_base() + "_navmesh.res")
	if scene_root != null:
		nav.owner = scene_root
		nmi.owner = scene_root
	return polys

func clear_baked() -> void:
	_free_child(COLLISION_NAME)
	_free_child(NAV_NAME)

# ------------------------------------------------------------------ data creation / loading

func create_flat(res: int, level := 0.25) -> void:
	height_img = Image.new()
	height_img.create(res, res, false, Image.FORMAT_RF)
	height_img.fill(Color(level, 0, 0, 1))
	if _height_tex == null:
		_height_tex = ImageTexture.new()
	_height_tex.create_from_image(height_img, Texture.FLAG_FILTER)
	height_map = _height_tex
	_h_dirty = false
	set_restore_point()
	if _mesh_inst != null:
		_rebuild_mesh()
		_apply_material()

func create_splat(res: int) -> void:
	splat_img = Image.new()
	splat_img.create(res, res, false, Image.FORMAT_RGBA8)
	splat_img.fill(Color(1, 0, 0, 0))
	if _splat_tex == null:
		_splat_tex = ImageTexture.new()
	_splat_tex.create_from_image(splat_img, Texture.FLAG_FILTER)
	splat_map = _splat_tex
	_s_dirty = false
	create_splat2(res)
	_apply_material()

func create_splat2(res: int) -> void:
	splat2_img = Image.new()
	splat2_img.create(res, res, false, Image.FORMAT_RGBA8)
	splat2_img.fill(Color(0, 0, 0, 0))
	if _splat2_tex == null:
		_splat2_tex = ImageTexture.new()
	_splat2_tex.create_from_image(splat2_img, Texture.FLAG_FILTER)
	splat2_map = _splat2_tex
	_apply_material()

# Remember the current heights as the "restore point": the Restore brush paints back towards it.
func set_restore_point() -> void:
	if height_img == null:
		return
	if base_img == null:
		base_img = Image.new()
	base_img.copy_from(height_img)
	_base_dirty = true

func has_restore_point() -> bool:
	return base_img != null and height_img != null and base_img.get_width() == height_img.get_width() and base_img.get_height() == height_img.get_height()

# Put the whole terrain back to the restore point.
func restore_all_to_base() -> void:
	prepare_edit()
	if not has_restore_point():
		return
	height_img.copy_from(base_img)
	_h_dirty = true
	flush()
	bake_mesh()

# Load the images behind the saved textures so they can be edited.
func prepare_edit() -> void:
	if height_img == null:
		var src = null
		if height_map != null:
			src = height_map.get_data()
		if src == null or src.is_empty():
			create_flat(129)
		else:
			height_img = Image.new()
			height_img.copy_from(src)
			if height_img.is_compressed():
				height_img.decompress()
			height_img.convert(Image.FORMAT_RF)
			if height_map is ImageTexture:
				_height_tex = height_map
			else:
				_height_tex = ImageTexture.new()
				_height_tex.create_from_image(height_img, Texture.FLAG_FILTER)
				height_map = _height_tex
				_apply_material()
	if splat_img == null:
		var s2 = null
		if splat_map != null:
			s2 = splat_map.get_data()
		if s2 == null or s2.is_empty():
			create_splat(512)
		else:
			splat_img = Image.new()
			splat_img.copy_from(s2)
			if splat_img.is_compressed():
				splat_img.decompress()
			splat_img.convert(Image.FORMAT_RGBA8)
			if splat_map is ImageTexture:
				_splat_tex = splat_map
			else:
				_splat_tex = ImageTexture.new()
				_splat_tex.create_from_image(splat_img, Texture.FLAG_FILTER)
				splat_map = _splat_tex
				_apply_material()
	if splat2_img == null and splat_img != null:
		var s3 = null
		if splat2_map != null:
			s3 = splat2_map.get_data()
		if s3 == null or s3.is_empty() or s3.get_width() != splat_img.get_width():
			create_splat2(splat_img.get_width())
		else:
			splat2_img = Image.new()
			splat2_img.copy_from(s3)
			if splat2_img.is_compressed():
				splat2_img.decompress()
			splat2_img.convert(Image.FORMAT_RGBA8)
			if splat2_map is ImageTexture:
				_splat2_tex = splat2_map
			else:
				_splat2_tex = ImageTexture.new()
				_splat2_tex.create_from_image(splat2_img, Texture.FLAG_FILTER)
				splat2_map = _splat2_tex
				_apply_material()
	if base_img == null and height_img != null:
		var bsrc = null
		if base_map != null:
			bsrc = base_map.get_data()
		if bsrc != null and not bsrc.is_empty() and bsrc.get_width() == height_img.get_width() and bsrc.get_height() == height_img.get_height():
			base_img = Image.new()
			base_img.copy_from(bsrc)
			if base_img.is_compressed():
				base_img.decompress()
			base_img.convert(Image.FORMAT_RF)
		else:
			set_restore_point()

# Upload edited pixels to the GPU (cheap, same size).
func flush() -> void:
	if _h_dirty and height_img != null and _height_tex != null:
		_height_tex.set_data(height_img)
		_h_dirty = false
	if _s_dirty and splat_img != null and _splat_tex != null:
		_splat_tex.set_data(splat_img)
		if splat2_img != null and _splat2_tex != null:
			_splat2_tex.set_data(splat2_img)
		_s_dirty = false

func rebuild_textures() -> void:
	if height_img != null:
		_height_tex.create_from_image(height_img, Texture.FLAG_FILTER)
		height_map = _height_tex
	if splat_img != null:
		_splat_tex.create_from_image(splat_img, Texture.FLAG_FILTER)
		splat_map = _splat_tex
	if splat2_img != null and _splat2_tex != null:
		_splat2_tex.create_from_image(splat2_img, Texture.FLAG_FILTER)
		splat2_map = _splat2_tex
	_h_dirty = false
	_s_dirty = false
	_rebuild_mesh()
	_apply_material()

func restore_height(bytes: PoolByteArray) -> void:
	if height_img == null:
		return
	var w = height_img.get_width()
	var h = height_img.get_height()
	height_img.create_from_data(w, h, false, Image.FORMAT_RF, bytes)
	_h_dirty = true
	flush()
	bake_mesh()

# Both splat maps (layers 1-4 and 5-8) as [PoolByteArray, PoolByteArray]; used for undo.
func splat_snapshot() -> Array:
	return [splat_img.get_data(), splat2_img.get_data() if splat2_img != null else PoolByteArray()]

func restore_splat(data) -> void:
	if splat_img == null:
		return
	var b1 = data
	var b2 = null
	if data is Array:
		b1 = data[0]
		b2 = data[1] if data.size() > 1 else null
	var w = splat_img.get_width()
	var h = splat_img.get_height()
	splat_img.create_from_data(w, h, false, Image.FORMAT_RGBA8, b1)
	if b2 != null and splat2_img != null and b2.size() > 0:
		splat2_img.create_from_data(w, h, false, Image.FORMAT_RGBA8, b2)
	_s_dirty = true
	flush()

# ------------------------------------------------------------------ saving

func _data_base() -> String:
	var dir = "res://" + DATA_DIR
	var stem = str(name)
	var tree = get_tree()
	var root = tree.edited_scene_root if (tree != null and Engine.editor_hint) else null
	if root != null and root.filename != "":
		dir = root.filename.get_base_dir().trim_suffix("/") + "/" + DATA_DIR
		stem = root.filename.get_file().get_basename() + "_" + stem
	return dir + "/" + stem

func _path_for(tex, suffix: String) -> String:
	if tex != null:
		var p = tex.resource_path
		if p.begins_with("res://") and p.get_extension().to_lower() == "res":
			return p
	return _data_base() + suffix

func _save_tex(tex, path: String) -> void:
	if tex == null:
		return
	var d = Directory.new()
	if not d.dir_exists(path.get_base_dir()):
		d.make_dir_recursive(path.get_base_dir())
	if ResourceSaver.save(path, tex) != OK:
		push_warning("Level Builder: could not save " + path)
		return
	if tex.resource_path != path:
		tex.take_over_path(path)

# Write heightmap and splat map next to the scene so the scene only stores references.
func save_data() -> void:
	flush()
	_save_tex(height_map, _path_for(height_map, "_height.res"))
	_save_tex(splat_map, _path_for(splat_map, "_splat.res"))
	_save_tex(splat2_map, _path_for(splat2_map, "_splat2.res"))
	if base_img != null and (_base_dirty or base_map == null):
		var bpath = _path_for(base_map, "_base.res")
		if not (base_map is ImageTexture):
			base_map = ImageTexture.new()
		base_map.create_from_image(base_img, 0)
		_base_dirty = false
		_save_tex(base_map, bpath)

# ------------------------------------------------------------------ sampling / picking

func _falloff(d: float, hardness: float) -> float:
	if hardness >= 1.0:
		return 1.0
	var f = clamp((1.0 - d) / max(1.0 - hardness, 0.001), 0.0, 1.0)
	return f * f * (3.0 - 2.0 * f)

# Bilinear height (0..1) from a LOCKED image.
func _sample01(img: Image, x: float, z: float) -> float:
	var w = img.get_width()
	var h = img.get_height()
	var fx = clamp((x / size.x + 0.5) * (w - 1), 0.0, w - 1.0)
	var fz = clamp((z / size.y + 0.5) * (h - 1), 0.0, h - 1.0)
	var x0 = int(fx)
	var z0 = int(fz)
	var x1 = int(min(x0 + 1, w - 1))
	var z1 = int(min(z0 + 1, h - 1))
	var tx = fx - x0
	var tz = fz - z0
	var top = lerp(img.get_pixel(x0, z0).r, img.get_pixel(x1, z0).r, tx)
	var bot = lerp(img.get_pixel(x0, z1).r, img.get_pixel(x1, z1).r, tx)
	return lerp(top, bot, tz)

# Height in metres at a local x/z.
func height_at_local(x: float, z: float) -> float:
	if height_img == null:
		return 0.0
	height_img.lock()
	var v = _sample01(height_img, x, z)
	height_img.unlock()
	return v * height_scale

# Surface normal (terrain-local) at a local x/z.
func normal_at_local(x: float, z: float) -> Vector3:
	var e = max(size.x, size.y) / max(_tex_res().x - 1.0, 1.0)
	var hl = height_at_local(x - e, z)
	var hr = height_at_local(x + e, z)
	var hd = height_at_local(x, z - e)
	var hu = height_at_local(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()

# World ray -> terrain-local hit position (Vector3) or null.
func raycast(origin: Vector3, dir: Vector3):
	if height_img == null:
		return null
	var inv = global_transform.affine_inverse()
	var o: Vector3 = inv.xform(origin)
	var d: Vector3 = inv.basis.xform(dir).normalized()
	var mn = Vector3(-size.x * 0.5, 0.0, -size.y * 0.5)
	var mx = Vector3(size.x * 0.5, height_scale + 1.0, size.y * 0.5)
	var t0 = 0.0
	var t1 = 100000.0
	for axis in range(3):
		var oa = o[axis]
		var da = d[axis]
		if abs(da) < 0.00000001:
			if oa < mn[axis] or oa > mx[axis]:
				return null
		else:
			var ta = (mn[axis] - oa) / da
			var tb = (mx[axis] - oa) / da
			if ta > tb:
				var tmp = ta
				ta = tb
				tb = tmp
			t0 = max(t0, ta)
			t1 = min(t1, tb)
			if t0 > t1:
				return null
	var base_step = max(size.x, size.y) / float(height_img.get_width() - 1) * 0.7
	var t = t0
	var prev_t = t0
	var first = true
	var result = null
	height_img.lock()
	while t <= t1:
		var p = o + d * t
		var below = p.y <= _sample01(height_img, p.x, p.z) * height_scale
		if below:
			if first:
				break
			var a = prev_t
			var b = t
			for _i in range(14):
				var m = (a + b) * 0.5
				var pm = o + d * m
				if pm.y <= _sample01(height_img, pm.x, pm.z) * height_scale:
					b = m
				else:
					a = m
			var ph = o + d * b
			ph.y = _sample01(height_img, ph.x, ph.z) * height_scale
			result = ph
			break
		first = false
		prev_t = t
		t += base_step * (1.0 + t * 0.01)
	height_img.unlock()
	return result

# ------------------------------------------------------------------ brushes

# mode: H_RAISE (amount is signed, 0..1 height units), H_SMOOTH / H_FLATTEN (amount = blend 0..1, target = 0..1 height)
func dab_height(mode: int, c: Vector2, radius: float, hardness: float, amount: float, target := 0.0) -> void:
	if height_img == null:
		return
	var w = height_img.get_width()
	var h = height_img.get_height()
	var fx = (c.x / size.x + 0.5) * (w - 1)
	var fy = (c.y / size.y + 0.5) * (h - 1)
	var rx = radius / size.x * (w - 1)
	var ry = radius / size.y * (h - 1)
	var x0 = int(max(0, floor(fx - rx)))
	var x1 = int(min(w - 1, ceil(fx + rx)))
	var y0 = int(max(0, floor(fy - ry)))
	var y1 = int(min(h - 1, ceil(fy + ry)))
	if x0 > x1 or y0 > y1:
		return
	var base: Image = null
	if mode == H_RESTORE:
		if not has_restore_point():
			return
		base = base_img
		base.lock()
	height_img.lock()
	var bw = x1 - x0 + 1
	var buf := PoolRealArray()
	if mode == H_SMOOTH:
		buf.resize(bw * (y1 - y0 + 1))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var s = 0.0
				for oy in range(-1, 2):
					var py = int(clamp(y + oy, 0, h - 1))
					for ox in range(-1, 2):
						s += height_img.get_pixel(int(clamp(x + ox, 0, w - 1)), py).r
				buf[(y - y0) * bw + (x - x0)] = s / 9.0
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx = (x - fx) / max(rx, 0.0001)
			var dy = (y - fy) / max(ry, 0.0001)
			var d = sqrt(dx * dx + dy * dy)
			if d > 1.0:
				continue
			var fall = _falloff(d, hardness)
			var cur = height_img.get_pixel(x, y).r
			var nv = cur
			match mode:
				H_RAISE:
					nv = clamp(cur + amount * fall, 0.0, 1.0)
				H_SMOOTH:
					nv = lerp(cur, buf[(y - y0) * bw + (x - x0)], clamp(amount * fall, 0.0, 1.0))
				H_FLATTEN:
					nv = lerp(cur, target, clamp(amount * fall, 0.0, 1.0))
				H_RESTORE:
					var orig = base.get_pixel(x, y).r
					nv = lerp(cur, orig, clamp(amount * fall, 0.0, 1.0))
					if abs(orig - nv) < 0.0004 and fall > 0.0:
						nv = orig
			height_img.set_pixel(x, y, Color(nv, 0, 0, 1))
	height_img.unlock()
	if base != null:
		base.unlock()
	_h_dirty = true

# Paint texture layer `layer` (0..LAYERS-1) into the splat maps.
func dab_splat(layer: int, c: Vector2, radius: float, hardness: float, amount: float) -> void:
	if splat_img == null or splat2_img == null:
		return
	var w = splat_img.get_width()
	var h = splat_img.get_height()
	var fx = (c.x / size.x + 0.5) * (w - 1)
	var fy = (c.y / size.y + 0.5) * (h - 1)
	var rx = radius / size.x * (w - 1)
	var ry = radius / size.y * (h - 1)
	var x0 = int(max(0, floor(fx - rx)))
	var x1 = int(min(w - 1, ceil(fx + rx)))
	var y0 = int(max(0, floor(fy - ry)))
	var y1 = int(min(h - 1, ceil(fy + ry)))
	if x0 > x1 or y0 > y1:
		return
	var wrap = int(max(layer_count, layer + 1))
	splat_img.lock()
	splat2_img.lock()
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx = (x - fx) / max(rx, 0.0001)
			var dy = (y - fy) / max(ry, 0.0001)
			var d = sqrt(dx * dx + dy * dy)
			if d > 1.0:
				continue
			var a = _falloff(d, hardness) * amount
			var c1 = splat_img.get_pixel(x, y)
			var c2 = splat2_img.get_pixel(x, y)
			var v = [c1.r, c1.g, c1.b, c1.a, c2.r, c2.g, c2.b, c2.a]
			v[layer] = lerp(v[layer], 1.0, a)
			var others = 0.0
			for i in range(LAYERS):
				if i != layer:
					others += v[i]
			var rem = 1.0 - v[layer]
			if others > 0.0001:
				var f = rem / others
				for i in range(LAYERS):
					if i != layer:
						v[i] *= f
			else:
				v[(layer + 1) % wrap] = rem
			splat_img.set_pixel(x, y, Color(v[0], v[1], v[2], v[3]))
			splat2_img.set_pixel(x, y, Color(v[4], v[5], v[6], v[7]))
	splat_img.unlock()
	splat2_img.unlock()
	_s_dirty = true

func fill_splat(layer: int) -> void:
	if splat_img == null or splat2_img == null:
		return
	var v = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	v[clamp(layer, 0, LAYERS - 1)] = 1.0
	splat_img.fill(Color(v[0], v[1], v[2], v[3]))
	splat2_img.fill(Color(v[4], v[5], v[6], v[7]))
	_s_dirty = true
	flush()

func fill_height(level: float) -> void:
	if height_img == null:
		return
	height_img.fill(Color(level, 0, 0, 1))
	set_restore_point()
	_h_dirty = true
	flush()
	bake_mesh()

# ------------------------------------------------------------------ generators

func generate_noise(seed_value: int, features: float, amplitude: float, base: float, octaves := 5) -> void:
	prepare_edit()
	var n = OpenSimplexNoise.new()
	n.seed = seed_value
	n.octaves = octaves
	n.period = max(size.x, size.y) / max(features, 0.1)
	n.persistence = 0.5
	var w = height_img.get_width()
	var h = height_img.get_height()
	height_img.lock()
	for y in range(h):
		var wz = (float(y) / (h - 1) - 0.5) * size.y
		for x in range(w):
			var wx = (float(x) / (w - 1) - 0.5) * size.x
			var v = clamp(base + n.get_noise_2d(wx, wz) * amplitude, 0.0, 1.0)
			height_img.set_pixel(x, y, Color(v, 0, 0, 1))
	height_img.unlock()
	set_restore_point()
	_h_dirty = true
	flush()
	bake_mesh()

# Resample the red channel of any image onto the terrain.
func import_heightmap(src: Image) -> void:
	prepare_edit()
	var im = Image.new()
	im.copy_from(src)
	if im.is_compressed():
		im.decompress()
	var sw = im.get_width()
	var sh = im.get_height()
	var w = height_img.get_width()
	var h = height_img.get_height()
	im.lock()
	height_img.lock()
	for y in range(h):
		var fy = float(y) / (h - 1) * (sh - 1)
		var y0 = int(fy)
		var y1 = int(min(y0 + 1, sh - 1))
		var ty = fy - y0
		for x in range(w):
			var fx = float(x) / (w - 1) * (sw - 1)
			var x0 = int(fx)
			var x1 = int(min(x0 + 1, sw - 1))
			var tx = fx - x0
			var top = lerp(im.get_pixel(x0, y0).r, im.get_pixel(x1, y0).r, tx)
			var bot = lerp(im.get_pixel(x0, y1).r, im.get_pixel(x1, y1).r, tx)
			height_img.set_pixel(x, y, Color(lerp(top, bot, ty), 0, 0, 1))
	height_img.unlock()
	im.unlock()
	set_restore_point()
	_h_dirty = true
	flush()
	bake_mesh()

func _resample(old: Image, new_res: int) -> Image:
	var ow = old.get_width()
	var img = Image.new()
	img.create(new_res, new_res, false, Image.FORMAT_RF)
	old.lock()
	img.lock()
	for y in range(new_res):
		var fy = float(y) / (new_res - 1) * (old.get_height() - 1)
		var y0 = int(fy)
		var y1 = int(min(y0 + 1, old.get_height() - 1))
		var ty = fy - y0
		for x in range(new_res):
			var fx = float(x) / (new_res - 1) * (ow - 1)
			var x0 = int(fx)
			var x1 = int(min(x0 + 1, ow - 1))
			var tx = fx - x0
			var top = lerp(old.get_pixel(x0, y0).r, old.get_pixel(x1, y0).r, tx)
			var bot = lerp(old.get_pixel(x0, y1).r, old.get_pixel(x1, y1).r, tx)
			img.set_pixel(x, y, Color(lerp(top, bot, ty), 0, 0, 1))
	old.unlock()
	img.unlock()
	return img

# Change the number of height samples (keeps the shape and the restore point).
func resize_heights(new_res: int) -> void:
	prepare_edit()
	if new_res == height_img.get_width():
		return
	if has_restore_point():
		base_img = _resample(base_img, new_res)
		_base_dirty = true
	height_img = _resample(height_img, new_res)
	if base_img == null or base_img.get_width() != new_res:
		set_restore_point()
	rebuild_textures()

# ------------------------------------------------------------------ editor preview

func set_brush(local_xz: Vector2, radius: float, col: Color) -> void:
	if _mat == null:
		return
	_mat.set_shader_param("brush_pos", Vector3(local_xz.x, 0.0, local_xz.y))
	_mat.set_shader_param("brush_radius", radius)
	_mat.set_shader_param("brush_color", col)

func hide_brush() -> void:
	if _mat != null:
		_mat.set_shader_param("brush_radius", 0.0)

# Fake sun shading while working in the Level Builder tab (so the relief is readable without lights).
func set_preview(on: bool) -> void:
	if _mat != null:
		_mat.set_shader_param("preview_light", 1.0 if on else 0.0)

# ------------------------------------------------------------------ grass layers

func get_grass_layers() -> Array:
	var out := []
	for c in get_children():
		if c.has_method("is_vegetation_grass"):
			out.append(c)
	return out

func add_grass_layer(scene_root) -> Node:
	var g = GrassScript.new()
	g.name = "Grass"
	add_child(g, true)
	if scene_root != null:
		g.owner = scene_root
	link_grass(g)
	return g

# Make a grass layer cover the terrain and sit on its height.
func link_grass(g) -> void:
	g.set("area_size", size)
	g.set("heightmap_size", size)
	g.set("height_scale", height_scale)
	g.set("height_offset", 0.0)
	g.set("y_offset", 0.0)
	g.set("snap_to_surface", false)
	g.set("heightmap", height_map)

func relink_all() -> void:
	for g in get_grass_layers():
		link_grass(g)
		g.rebuild()

func rebuild_grass() -> void:
	for g in get_grass_layers():
		g.rebuild()
