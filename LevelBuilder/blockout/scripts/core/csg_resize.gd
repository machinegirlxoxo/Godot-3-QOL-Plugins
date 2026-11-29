tool
extends Reference
## Face handles for resizing CSG shapes from every side, and the room helpers (door / window / ceiling).
##
## Resizing: every selected CSG shape gets six square handles (one per face of its local bounds).
## Dragging a handle moves that face only, the opposite face stays where it is. Hold Shift / Ctrl (or tick
## "Resize both sides") and both faces move at once.
##  - CSGBox: width / height / depth change.
##  - Plain CSGCombiner whose children are boxes (rooms): the children are stretched so walls keep their
##    thickness; doors and windows follow the wall they are cut into.
##  - Everything else: the node is scaled along that axis (the opposite face stays put).

const MIN_SIZE: float = 0.05
const HANDLE_PX: float = 11.0
const OPENING_META: String = "lb_opening"

# ------------------------------------------------------------------ which nodes get handles

static func resizable(n) -> bool:
	return n != null and is_instance_valid(n) and n is CSGShape and n.is_inside_tree() and (n as Spatial).visible

static func is_box_group(n: Node) -> bool:
	if not (n is CSGCombiner) or n.get_script() != null:
		return false
	var count: int = 0
	for c in n.get_children():
		if c is CSGShape:
			if not (c is CSGBox):
				return false
			count += 1
	return count > 0

static func is_opening(n: Node) -> bool:
	return n.has_meta(OPENING_META) or str(n.name).begins_with("Door") or str(n.name).begins_with("Window")

# ------------------------------------------------------------------ handles (screen space)

## Local-space centre of the face `axis` / `side` (side -1 = min, +1 = max).
static func face_center_local(box: AABB, axis: int, side: int) -> Vector3:
	var c: Vector3 = box.position + box.size * 0.5
	c[axis] = box.position[axis] if side < 0 else box.position[axis] + box.size[axis]
	return c

## All handles of the given nodes as [{node, axis, side, screen, world}], skipping the ones behind the camera.
static func handles_for(nodes: Array, cam: Camera) -> Array:
	var out: Array = []
	for n in nodes:
		if not resizable(n):
			continue
		var box: AABB = LbBlockoutShapeInfo.local_aabb(n)
		for axis in 3:
			for side in [-1, 1]:
				var w: Vector3 = n.global_transform * face_center_local(box, axis, side)
				if cam.is_position_behind(w):
					continue
				out.append({"node": n, "axis": axis, "side": side, "screen": cam.unproject_position(w), "world": w})
	return out

static func handle_at(nodes: Array, cam: Camera, pos: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = HANDLE_PX * 1.4
	for h in handles_for(nodes, cam):
		var d: float = (h["screen"] as Vector2).distance_to(pos)
		if d < best_d:
			best_d = d
			best = h
	return best

static func draw_handles(overlay: Control, cam: Camera, nodes: Array, hover: Dictionary, active: Dictionary) -> void:
	for n in nodes:
		if not resizable(n):
			continue
		var box: AABB = LbBlockoutShapeInfo.local_aabb(n)
		_outline(overlay, cam, n, box)
	for h in handles_for(nodes, cam):
		var is_active: bool = not active.empty() and active["node"] == h["node"] and active["axis"] == h["axis"] and active["side"] == h["side"]
		var is_hover: bool = not hover.empty() and hover["node"] == h["node"] and hover["axis"] == h["axis"] and hover["side"] == h["side"]
		var col: Color = [Color(0.95, 0.35, 0.35), Color(0.4, 0.85, 0.4), Color(0.4, 0.6, 1.0)][h["axis"]]
		var r: Rect2 = Rect2(h["screen"] - Vector2.ONE * HANDLE_PX * 0.5, Vector2.ONE * HANDLE_PX)
		if is_active or is_hover:
			r = r.grow(2.0)
			col = col.lightened(0.45)
		overlay.draw_rect(r, col)
		overlay.draw_rect(r, Color(0, 0, 0, 0.85), false)

static func _outline(overlay: Control, cam: Camera, n: Spatial, box: AABB) -> void:
	var pts: Array = []
	for i in 8:
		var w: Vector3 = n.global_transform * box.get_endpoint(i)
		pts.append([cam.unproject_position(w), cam.is_position_behind(w)])
	# the 12 edges of the box: corner pairs that differ in exactly one bit of their index
	var edges: Array = [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]
	for e in edges:
		var a = pts[e[0]]
		var b = pts[e[1]]
		if a[1] or b[1]:
			continue
		overlay.draw_line(a[0], b[0], Color(1, 0.85, 0.3, 0.55), 1.0)

# ------------------------------------------------------------------ dragging

## Parameter t along the line (p + e * t) that is closest to the ray (o + d * s).
static func line_param(o: Vector3, d: Vector3, p: Vector3, e: Vector3, fallback: float) -> float:
	var w0: Vector3 = o - p
	var b: float = d.dot(e)
	var dd: float = d.dot(w0)
	var ee: float = e.dot(w0)
	var denom: float = 1.0 - b * b
	if abs(denom) < 0.00001:
		return fallback
	return (ee - b * dd) / denom

## Starts a drag. Returns the drag state (a Dictionary) the other functions work on.
static func begin(h: Dictionary, cam: Camera, pos: Vector2) -> Dictionary:
	var n: Spatial = h["node"]
	var axis: int = h["axis"]
	var side: int = h["side"]
	var col: Vector3 = n.global_transform.basis.get_axis(axis)
	var dir: Vector3 = col.normalized() * float(side)
	var st: Dictionary = {
		"node": n, "axis": axis, "side": side,
		"dir": dir, "p0": h["world"], "col_len": max(col.length(), 0.0001),
		"box": LbBlockoutShapeInfo.local_aabb(n),
		"before": snapshot(n),
		"origin_tf": n.transform,
		"delta_w": 0.0, "dmin": 0.0, "dmax": 0.0,
	}
	st["t0"] = line_param(cam.project_ray_origin(pos), cam.project_ray_normal(pos), st["p0"], dir, 0.0)
	# remember the starting values of every child for box groups
	var kids: Array = []
	if is_box_group(n):
		for c in n.get_children():
			if c is Spatial:
				var info: Dictionary = {"node": c, "tf": (c as Spatial).transform}
				if c is CSGBox:
					info["size"] = LbBlockoutCompat.box_size(c)
				kids.append(info)
	st["kids"] = kids
	return st

## Updates the shape while the mouse moves. Returns the new size along the axis (for the status line).
static func drag(st: Dictionary, cam: Camera, pos: Vector2, both_sides: bool) -> float:
	var n: Spatial = st["node"]
	if not is_instance_valid(n):
		return 0.0
	var axis: int = st["axis"]
	var box: AABB = st["box"]
	var t: float = line_param(cam.project_ray_origin(pos), cam.project_ray_normal(pos), st["p0"], st["dir"], st["t0"])
	var delta_w: float = t - float(st["t0"])
	var grid = LbBlockoutGrid.get_grid()
	delta_w = grid.snap(delta_w)
	var col_len: float = st["col_len"]
	var delta: float = delta_w / col_len                    # local units, positive = outward
	var size0: float = box.size[axis]
	var min_local: float = MIN_SIZE / col_len
	if both_sides:
		delta = max(delta, -(size0 - min_local) * 0.5)
	else:
		delta = max(delta, -(size0 - min_local))
	var dmin: float = 0.0
	var dmax: float = 0.0
	if both_sides:
		dmin = delta
		dmax = delta
	elif int(st["side"]) < 0:
		dmin = delta
	else:
		dmax = delta
	st["dmin"] = dmin
	st["dmax"] = dmax
	apply(st, dmin, dmax)
	return (size0 + dmin + dmax) * col_len

## Applies "min face moved outward by dmin, max face by dmax" (local units) starting from the begin() state.
static func apply(st: Dictionary, dmin: float, dmax: float) -> void:
	var n: Spatial = st["node"]
	var axis: int = st["axis"]
	var box: AABB = st["box"]
	var tf0: Transform = st["origin_tf"]
	var lo: float = box.position[axis]
	var hi: float = lo + box.size[axis]
	var axis_vec: Vector3 = tf0.basis.get_axis(axis)
	if n is CSGBox:
		var sz: Vector3 = LbBlockoutCompat.box_size(n)
		sz[axis] = max(box.size[axis] + dmin + dmax, 0.001)
		LbBlockoutCompat.set_box_size(n, sz)
		var o: Transform = tf0
		o.origin = tf0.origin + axis_vec * ((dmax - dmin) * 0.5)
		n.transform = o
		return
	if is_box_group(n):
		_apply_group(st, dmin, dmax)
		return
	# generic: scale along the axis, the opposite face stays where it was
	var size0: float = hi - lo
	if size0 < 0.0001:
		return
	var k: float = max((size0 + dmin + dmax) / size0, 0.001)
	var sv: Vector3 = Vector3.ONE
	sv[axis] = k
	var shift: float = lo - dmin - k * lo
	var nt: Transform = Transform(tf0.basis * Basis().scaled(sv), tf0.origin + axis_vec * shift)
	n.transform = nt

static func _apply_group(st: Dictionary, dmin: float, dmax: float) -> void:
	var axis: int = st["axis"]
	var box: AABB = st["box"]
	var mid: float = box.position[axis] + box.size[axis] * 0.5
	for info in st["kids"]:
		var c: Spatial = info["node"]
		if not is_instance_valid(c):
			continue
		var tf: Transform = info["tf"]
		var c0: float = tf.origin[axis]
		var out: Transform = tf
		var axis_aligned: bool = tf.basis.is_equal_approx(Basis())
		if c is CSGBox and axis_aligned and not is_opening(c):
			var sz: Vector3 = info["size"]
			var lo: float = c0 - sz[axis] * 0.5
			var hi: float = c0 + sz[axis] * 0.5
			var lo2: float = lo + (-dmin if lo < mid else dmax)
			var hi2: float = hi + (-dmin if hi < mid else dmax)
			if hi2 - lo2 < 0.001:
				hi2 = lo2 + 0.001
			sz[axis] = hi2 - lo2
			LbBlockoutCompat.set_box_size(c, sz)
			var o1: Vector3 = tf.origin
			o1[axis] = (lo2 + hi2) * 0.5
			out.origin = o1
		else:
			var o2: Vector3 = tf.origin
			o2[axis] = c0 + (-dmin if c0 < mid else dmax)
			out.origin = o2
		c.transform = out

# ------------------------------------------------------------------ undo support

## [[object, property, value], ...] for the node and (for box groups) its children.
static func snapshot(n: Spatial) -> Array:
	var out: Array = []
	_snap_one(n, out)
	if is_box_group(n):
		for c in n.get_children():
			if c is Spatial:
				_snap_one(c, out)
	return out

static func _snap_one(n: Spatial, out: Array) -> void:
	out.append([n, "transform", n.transform])
	if n is CSGBox:
		out.append([n, "width", (n as CSGBox).width])
		out.append([n, "height", (n as CSGBox).height])
		out.append([n, "depth", (n as CSGBox).depth])

## Commits the finished drag as one undo step.
static func commit(st: Dictionary) -> void:
	var n = st["node"]
	if not is_instance_valid(n):
		return
	var before: Array = st["before"]
	var after: Array = snapshot(n)
	var changed: bool = false
	for i in before.size():
		if before[i][2] != after[i][2]:
			changed = true
			break
	if not changed:
		return
	var ur: UndoRedo = LbBlockoutCompat.undo()
	if ur == null:
		return
	ur.create_action("CSG Blockout: Resize")
	for i in before.size():
		ur.add_do_property(after[i][0], after[i][1], after[i][2])
		ur.add_undo_property(before[i][0], before[i][1], before[i][2])
	ur.commit_action()

## Puts the shape back the way it was (right-click / Esc while dragging).
static func cancel(st: Dictionary) -> void:
	for e in st["before"]:
		if is_instance_valid(e[0]):
			e[0].set(e[1], e[2])

# ------------------------------------------------------------------ rooms

static func is_room(n) -> bool:
	return n != null and n is CSGCombiner and n.has_node("Shell") and n.has_node("Interior") and n.get_node("Shell") is CSGBox and n.get_node("Interior") is CSGBox

## The room that was hit: the node itself, an ancestor, or the descendant room that contains `world_pos`.
static func room_at(node: Node, world_pos: Vector3) -> CSGCombiner:
	var cur: Node = node
	while cur != null and cur is CSGShape:
		if is_room(cur):
			return cur as CSGCombiner
		cur = cur.get_parent()
	var found: Array = []
	_collect_rooms(node, found)
	var first: CSGCombiner = null
	for r in found:
		if first == null:
			first = r
		var p: Vector3 = (r as Spatial).global_transform.affine_inverse() * world_pos
		var shell: CSGBox = r.get_node("Shell")
		var half: Vector3 = LbBlockoutCompat.box_size(shell) * 0.5
		var d: Vector3 = (p - shell.translation).abs()
		if d.x <= half.x + 0.1 and d.y <= half.y + 0.1 and d.z <= half.z + 0.1:
			return r
	return first

static func _collect_rooms(n: Node, out: Array) -> void:
	if is_room(n):
		out.append(n)
	for c in n.get_children():
		if c is CSGShape:
			_collect_rooms(c, out)

## Geometry of a room in its own space: shell / interior boxes, wall thickness, floor and ceiling levels.
static func room_info(room: CSGCombiner) -> Dictionary:
	var shell: CSGBox = room.get_node("Shell")
	var inner: CSGBox = room.get_node("Interior")
	var sh: Vector3 = LbBlockoutCompat.box_size(shell) * 0.5
	var ih: Vector3 = LbBlockoutCompat.box_size(inner) * 0.5
	var sc: Vector3 = shell.translation
	var ic: Vector3 = inner.translation
	return {
		"shell": shell, "inner": inner, "sh": sh, "ih": ih, "sc": sc, "ic": ic,
		"floor_top": ic.y - ih.y,
		"inner_top": ic.y + ih.y,
		"shell_top": sc.y + sh.y,
	}

## Which wall of the room is `local_pos` closest to? {axis (0 = x, 2 = z), sign, plane (wall centre), thick}
static func nearest_wall(room: CSGCombiner, local_pos: Vector3) -> Dictionary:
	var info: Dictionary = room_info(room)
	var best: Dictionary = {}
	var best_d: float = INF
	for axis in [0, 2]:
		for sgn in [-1, 1]:
			var outer: float = info["sc"][axis] + float(sgn) * info["sh"][axis]
			var d: float = abs(local_pos[axis] - outer)
			if d < best_d:
				best_d = d
				var inner_face: float = info["ic"][axis] + float(sgn) * info["ih"][axis]
				var thick: float = abs(outer - inner_face)
				if thick < 0.02:
					thick = 0.2
				best = {"axis": axis, "sign": sgn, "plane": (outer + inner_face) * 0.5, "thick": thick}
	return best

## Adds a door or a window (a subtracting box) to the wall closest to `world_hit`. kind = "Door" or "Window".
static func add_opening(room: CSGCombiner, kind: String, world_hit: Vector3, world_normal: Vector3) -> String:
	var info: Dictionary = room_info(room)
	var local: Vector3 = room.global_transform.affine_inverse() * world_hit
	var wall: Dictionary = nearest_wall(room, local)
	var axis: int = wall["axis"]
	var tang: int = 2 if axis == 0 else 0
	var grid = LbBlockoutGrid.get_grid()
	var floor_top: float = info["floor_top"]
	var room_h: float = info["inner_top"] - floor_top
	if info["inner_top"] >= info["shell_top"] - 0.001:
		room_h = info["shell_top"] - floor_top      # open top room: use the wall height
	var w: float = 1.0 if kind == "Door" else 1.2
	var h: float = 2.1 if kind == "Door" else 1.2
	h = min(h, max(room_h - 0.1, 0.3))
	# the wall's usable length along the tangent axis
	var lo: float = info["sc"][tang] - info["sh"][tang] + wall["thick"]
	var hi: float = info["sc"][tang] + info["sh"][tang] - wall["thick"]
	w = min(w, max(hi - lo - 0.1, 0.2))
	var along: float = grid.snap(local[tang])
	if hi - lo > w:
		along = clamp(along, lo + w * 0.5, hi - w * 0.5)
	else:
		along = (lo + hi) * 0.5
	var y: float
	if kind == "Door":
		y = floor_top + h * 0.5
	else:
		var sill: float = floor_top + min(0.9, max(room_h - h - 0.2, 0.0))
		y = sill + h * 0.5
		# a click on the wall decides the height of the window
		if abs(world_normal.y) < 0.5:
			y = clamp(local.y, floor_top + 0.2 + h * 0.5, floor_top + room_h - 0.2 - h * 0.5)
			y = grid.snap(y - h * 0.5) + h * 0.5
	var size: Vector3 = Vector3.ZERO
	size[axis] = wall["thick"] + 0.2
	size[tang] = w
	size.y = h
	var pos: Vector3 = Vector3.ZERO
	pos[axis] = wall["plane"]
	pos[tang] = along
	pos.y = y
	var box: CSGBox = LbBlockoutNodeFactory.make_box(size, CSGShape.OPERATION_SUBTRACTION)
	box.name = kind
	box.set_meta(OPENING_META, true)
	LbBlockoutSceneOps.add_node("Blockout: Add " + kind, room, box, room.global_transform * Transform(Basis(), pos))
	return ""

## Adds a ceiling slab to an open-top room. Returns an error text, or "" when it worked.
static func add_ceiling(room: CSGCombiner) -> String:
	if room.has_node("Ceiling"):
		return "This room already has a ceiling."
	var info: Dictionary = room_info(room)
	if info["inner_top"] < info["shell_top"] - 0.001:
		return "This room already has a ceiling."
	var thick: float = LbBlockoutConfig.get_config().get_room_wall_thickness()
	thick = max(thick, 0.05)
	var sh: Vector3 = info["sh"]
	var size: Vector3 = Vector3(sh.x * 2.0, thick, sh.z * 2.0)
	var pos: Vector3 = Vector3(info["sc"].x, info["shell_top"] - thick * 0.5, info["sc"].z)
	var box: CSGBox = LbBlockoutNodeFactory.make_box(size, CSGShape.OPERATION_UNION)
	box.name = "Ceiling"
	var shell: CSGBox = info["shell"]
	if shell.material != null:
		box.material = shell.material
	LbBlockoutSceneOps.add_node("Blockout: Add Ceiling", room, box, room.global_transform * Transform(Basis(), pos))
	return ""
