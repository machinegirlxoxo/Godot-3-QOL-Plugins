tool
class_name LbBlockoutRaycast
extends Reference
## Mouse picking against the edited scene without physics: every visible CSG root and
## MeshInstance is tested triangle by triangle (Moller-Trumbore) in its local space.

const RAY_LENGTH: float = 4000.0

class Hit:
	extends Reference
	var position: Vector3 = Vector3.ZERO
	var normal: Vector3 = Vector3.UP
	var distance: float = INF
	var collider: Spatial
	var on_plane: bool = false
	func is_valid() -> bool:
		return distance < INF

static func cast(camera: Camera, screen_pos: Vector2, exclude: Array = [], use_plane: bool = true, plane_height: float = 0.0) -> Hit:
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	return cast_ray(origin, dir, exclude, use_plane, plane_height)

static func cast_ray(origin: Vector3, dir: Vector3, exclude: Array = [], use_plane: bool = true, plane_height: float = 0.0) -> Hit:
	var best: Hit = Hit.new()
	var root: Node = LbBlockoutCompat.editor().get_edited_scene_root() if LbBlockoutCompat.editor() != null else null
	if root != null:
		var nodes: Array = []
		_collect(root, nodes, exclude)
		for node in nodes:
			_test_node(node, origin, dir, best)
		var terrains: Array = []
		_find_terrains(root, terrains)
		for t in terrains:
			_test_terrain(t, origin, dir, best)
	if best.is_valid():
		return best
	if use_plane and abs(dir.y) > 0.0001:
		var t: float = (plane_height - origin.y) / dir.y
		if t > 0.0 and t < RAY_LENGTH:
			best.position = origin + dir * t
			best.normal = Vector3.UP
			best.distance = t
			best.on_plane = true
	return best

static func _collect(n: Node, out: Array, exclude: Array) -> void:
	if n in exclude:
		return
	if n is Spatial and not (n as Spatial).visible:
		return
	if n is CSGShape:
		if (n as CSGShape).is_root_shape():
			out.append(n)
		return
	if n is MeshInstance and (n as MeshInstance).mesh != null:
		# Level Builder terrain meshes are huge: they are picked with the terrain's own heightfield raycast
		if n.get_parent() != null and n.get_parent().has_method("is_level_terrain"):
			return
		out.append(n)
	for c in n.get_children():
		_collect(c, out, exclude)

static func _test_node(node: Spatial, origin: Vector3, dir: Vector3, best: Hit) -> void:
	var mesh: Mesh = null
	if node is CSGShape:
		var m: Array = (node as CSGShape).get_meshes()
		if m.size() >= 2 and m[1] is Mesh:
			mesh = m[1]
	else:
		mesh = (node as MeshInstance).mesh
	if mesh == null:
		return
	var inv: Transform = node.global_transform.affine_inverse()
	var o: Vector3 = inv * origin
	var d: Vector3 = inv.basis * dir
	# Cheap AABB reject first.
	var box: AABB = mesh.get_aabb().grow(0.01)
	if not box.intersects_segment(o, o + d * 4000.0):
		return
	var faces: PoolVector3Array = mesh.get_faces()
	var best_t: float = INF
	var best_n: Vector3 = Vector3.UP
	var i: int = 0
	while i + 2 < faces.size():
		var a: Vector3 = faces[i]
		var b: Vector3 = faces[i + 1]
		var c: Vector3 = faces[i + 2]
		i += 3
		var e1: Vector3 = b - a
		var e2: Vector3 = c - a
		var p: Vector3 = d.cross(e2)
		var det: float = e1.dot(p)
		if abs(det) < 0.0000001:
			continue
		var inv_det: float = 1.0 / det
		var tv: Vector3 = o - a
		var u: float = tv.dot(p) * inv_det
		if u < 0.0 or u > 1.0:
			continue
		var q: Vector3 = tv.cross(e1)
		var v: float = d.dot(q) * inv_det
		if v < 0.0 or u + v > 1.0:
			continue
		var t: float = e2.dot(q) * inv_det
		if t > 0.0001 and t < best_t:
			best_t = t
			best_n = e1.cross(e2)
	if best_t == INF:
		return
	var local_pos: Vector3 = o + d * best_t
	var world_pos: Vector3 = node.global_transform * local_pos
	var dist: float = origin.distance_to(world_pos)
	if dist >= best.distance:
		return
	var n: Vector3 = (node.global_transform.basis.inverse().transposed() * best_n).normalized()
	if n.dot(dir) > 0.0:
		n = -n
	best.position = world_pos
	best.normal = n
	best.distance = dist
	best.collider = node

static func _find_terrains(n: Node, out: Array) -> void:
	if n.has_method("is_level_terrain"):
		if not (n is Spatial) or (n as Spatial).visible:
			out.append(n)
		return
	for c in n.get_children():
		_find_terrains(c, out)

static func _test_terrain(t: Spatial, origin: Vector3, dir: Vector3, best: Hit) -> void:
	var p = t.raycast(origin, dir)
	if p == null:
		return
	var wp: Vector3 = t.global_transform.xform(p)
	var dist: float = origin.distance_to(wp)
	if dist >= best.distance:
		return
	best.position = wp
	best.normal = (t.global_transform.basis * t.normal_at_local(p.x, p.z)).normalized()
	best.distance = dist
	best.collider = t
