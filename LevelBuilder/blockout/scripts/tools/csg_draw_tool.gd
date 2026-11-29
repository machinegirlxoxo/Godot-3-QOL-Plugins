tool
class_name LbBlockoutDrawTool
extends Reference
## Click-click (or click-drag) drawing of boxes, rooms and cuts on any surface:
## 1) press for the first base corner, 2) release/click the opposite corner,
## 3) move for the height and click to place. Esc cancels, Esc again leaves the tool.

enum Mode { BOX, ROOM, CUT }

const DRAG_PIXELS: float = 6.0

var mode: int = Mode.BOX
var active: bool = false
var phase: int = 0  # 0 idle, 1 base rectangle, 2 height
var base_y: float = 0.0
var p0: Vector3 = Vector3.ZERO
var p1: Vector3 = Vector3.ZERO
var height: float = 0.0
var hover: Vector3 = Vector3.ZERO
var has_hover: bool = false
var collider: Spatial = null
var _press_pos: Vector2 = Vector2.ZERO
var _fresh_press: bool = false
var _warning: String = ""

func activate(p_mode: int) -> void:
	mode = p_mode
	active = true
	_reset()

func deactivate() -> void:
	active = false
	_reset()

func _reset() -> void:
	phase = 0
	height = 0.0
	collider = null
	_warning = ""

func _grid():
	return LbBlockoutGrid.get_grid()

func status() -> String:
	var names: Array = ["Box", "Room", "Cut"]
	var s: String = "%s tool   grid %s%s   " % [names[mode], str(_grid().size), "" if _grid().snap_enabled else " (snap off)"]
	match phase:
		0: s += "Press on a surface to start. Esc to exit."
		1: s += "Click the opposite corner. Esc to cancel."
		2: s += "Move for height (%s m), click to place." % str(stepify(height, 0.001))
	if _warning != "":
		s += "   ! " + _warning
	return s

## Returns true when the event was consumed.
func handle_input(camera: Camera, event: InputEvent) -> bool:
	if not active:
		return false
	if event is InputEventKey and event.pressed and not event.echo and event.scancode == KEY_ESCAPE:
		if phase == 0:
			deactivate()
			var pl = LbBlockoutCompat.store_get("plugin")
			if pl != null:
				pl.on_tool_exited()
		else:
			_reset()
		_redraw()
		return true
	if event is InputEventMouseMotion:
		_motion(camera, event.position)
		return false
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT:
		if event.pressed:
			return _press(camera, event.position)
		return _release(camera, event.position)
	return false

func _redraw() -> void:
	var pl = LbBlockoutCompat.store_get("plugin")
	if pl != null:
		pl.update_overlays()

func _plane_point(camera: Camera, pos: Vector2, y: float) -> Vector3:
	var o: Vector3 = camera.project_ray_origin(pos)
	var d: Vector3 = camera.project_ray_normal(pos)
	if abs(d.y) < 0.0001:
		return Vector3.INF
	var t: float = (y - o.y) / d.y
	if t < 0.0 or t > 4000.0:
		return Vector3.INF
	return o + d * t

func _motion(camera: Camera, pos: Vector2) -> void:
	match phase:
		0:
			var hit = LbBlockoutRaycast.cast(camera, pos, [], true, 0.0)
			has_hover = hit.is_valid()
			if has_hover:
				hover = _grid().snap_vec(hit.position)
		1:
			var pt: Vector3 = _plane_point(camera, pos, base_y)
			if pt != Vector3.INF:
				p1 = Vector3(_grid().snap(pt.x), base_y, _grid().snap(pt.z))
		2:
			var o: Vector3 = camera.project_ray_origin(pos)
			var d: Vector3 = camera.project_ray_normal(pos)
			var n: Vector3 = camera.global_transform.origin - p1
			n.y = 0.0
			if n.length() < 0.001:
				n = camera.global_transform.basis.z
				n.y = 0.0
			n = n.normalized()
			var denom: float = d.dot(n)
			if abs(denom) > 0.0001:
				var t: float = (p1 - o).dot(n) / denom
				if t > 0.0:
					height = _grid().snap((o + d * t).y - base_y)
	_redraw()

func _press(camera: Camera, pos: Vector2) -> bool:
	_warning = ""
	match phase:
		0:
			var hit = LbBlockoutRaycast.cast(camera, pos, [], true, 0.0)
			if not hit.is_valid():
				return true
			collider = hit.collider
			base_y = _grid().snap(hit.position.y) if hit.normal.y > 0.7 or hit.on_plane else _grid().snap(hit.position.y)
			p0 = Vector3(_grid().snap(hit.position.x), base_y, _grid().snap(hit.position.z))
			p1 = p0
			phase = 1
			_press_pos = pos
			_fresh_press = true
		1:
			_motion(camera, pos)
			if abs(p1.x - p0.x) < 0.001 or abs(p1.z - p0.z) < 0.001:
				_warning = "Pick a different corner."
			else:
				phase = 2
				height = 0.0
		2:
			_commit()
	_redraw()
	return true

func _release(camera: Camera, pos: Vector2) -> bool:
	if phase == 1 and _fresh_press:
		_fresh_press = false
		if pos.distance_to(_press_pos) > DRAG_PIXELS:
			_motion(camera, pos)
			if abs(p1.x - p0.x) > 0.001 and abs(p1.z - p0.z) > 0.001:
				phase = 2
				height = 0.0
		_redraw()
		return true
	return phase != 0

## How far below `base_y` the lowest ground (terrain or other geometry) lies under the footprint, plus a small margin.
## Buried foundations close the gaps that cause light leaks when a box / room is drawn on a slope.
func _foundation(lo_x: float, hi_x: float, lo_z: float, hi_z: float) -> float:
	if not LbBlockoutCompat.store_get("foundation", true):
		return 0.0
	var lowest: float = base_y
	var found: bool = false
	for i in 5:
		for j in 5:
			var x: float = lerp(lo_x, hi_x, i / 4.0)
			var z: float = lerp(lo_z, hi_z, j / 4.0)
			var hit = LbBlockoutRaycast.cast_ray(Vector3(x, base_y + 500.0, z), Vector3.DOWN, [], false, 0.0)
			if hit.is_valid():
				found = true
				lowest = min(lowest, hit.position.y)
	var depth: float = base_y - lowest
	if not found or depth < 0.01:
		return 0.0
	return min(depth + 0.25, 60.0)

func _commit() -> void:
	var size_x: float = abs(p1.x - p0.x)
	var size_z: float = abs(p1.z - p0.z)
	var h: float = height
	if abs(h) < 0.001:
		h = _grid().size
	var cx: float = (p0.x + p1.x) * 0.5
	var cz: float = (p0.z + p1.z) * 0.5
	match mode:
		Mode.BOX:
			var fb: float = _foundation(min(p0.x, p1.x), max(p0.x, p1.x), min(p0.z, p1.z), max(p0.z, p1.z)) if h > 0.0 else 0.0
			var b: CSGBox = LbBlockoutNodeFactory.make_box(Vector3(size_x, abs(h) + fb, size_z))
			b.name = "Box"
			var xf: Transform = Transform(Basis(), Vector3(cx, base_y + (h - fb) * 0.5, cz))
			LbBlockoutSceneOps.add_node("CSG Blockout: Draw Box", _csg_parent(false), b, xf)
		Mode.ROOM:
			var fr: float = _foundation(min(p0.x, p1.x), max(p0.x, p1.x), min(p0.z, p1.z), max(p0.z, p1.z)) if h > 0.0 else 0.0
			var room: CSGCombiner = LbBlockoutNodeFactory.make_room(Vector3(size_x, abs(h), size_z), fr)
			var y0: float = base_y if h >= 0.0 else base_y + h
			LbBlockoutSceneOps.add_node("CSG Blockout: Draw Room", _csg_parent(false), room, Transform(Basis(), Vector3(cx, y0, cz)))
		Mode.CUT:
			var parent: Node = _csg_parent(true)
			if parent == null:
				_warning = "Hit or select a CSG shape to cut."
				_reset()
				return
			var c: CSGBox = LbBlockoutNodeFactory.make_box(Vector3(size_x, abs(h), size_z), CSGShape.OPERATION_SUBTRACTION)
			c.name = "Cut"
			LbBlockoutSceneOps.add_node("CSG Blockout: Draw Cut", parent, c, Transform(Basis(), Vector3(cx, base_y + h * 0.5, cz)))
	_reset()

## Where the new node goes: under the CSG shape that was hit/selected (so it combines
## with it), or the scene root.
func _csg_parent(required: bool) -> Node:
	var target: Node = null
	if collider != null and is_instance_valid(collider) and collider is CSGShape:
		target = collider
	else:
		for n in LbBlockoutSceneOps.selected_nodes():
			if n is CSGShape:
				target = n
				break
	if target != null:
		return target
	return null if required else LbBlockoutSceneOps.edited_root()

func draw(overlay: Control, camera: Camera) -> void:
	if not active or camera == null:
		return
	var font: Font = overlay.get_font("font", "Label") if overlay.has_font("font", "Label") else null
	var col: Color = [Color(0.45, 0.75, 1.0), Color(1.0, 0.75, 0.35), Color(1.0, 0.4, 0.4)][mode]
	if phase == 0 and has_hover:
		_cross(overlay, camera, hover, col)
	elif phase >= 1:
		var h: float = height if phase == 2 else 0.0
		var lo: Vector3 = Vector3(min(p0.x, p1.x), base_y + min(0.0, h), min(p0.z, p1.z))
		var hi: Vector3 = Vector3(max(p0.x, p1.x), base_y + max(0.0, h), max(p0.z, p1.z))
		_wire(overlay, camera, lo, hi, col)
		if font != null:
			var label: String = "%s x %s" % [str(stepify(hi.x - lo.x, 0.001)), str(stepify(hi.z - lo.z, 0.001))]
			if phase == 2:
				label += " x %s" % str(stepify(abs(h), 0.001))
			var c: Vector3 = (lo + hi) * 0.5
			if not camera.is_position_behind(c):
				overlay.draw_string(font, camera.unproject_position(c) + Vector2(8, -8), label, Color.white)

func _cross(overlay: Control, camera: Camera, p: Vector3, col: Color) -> void:
	if camera.is_position_behind(p):
		return
	var s: Vector2 = camera.unproject_position(p)
	overlay.draw_line(s + Vector2(-8, 0), s + Vector2(8, 0), col, 2.0)
	overlay.draw_line(s + Vector2(0, -8), s + Vector2(0, 8), col, 2.0)

func _wire(overlay: Control, camera: Camera, lo: Vector3, hi: Vector3, col: Color) -> void:
	var c: Array = []
	for i in 8:
		c.append(Vector3(hi.x if i & 1 else lo.x, hi.y if i & 2 else lo.y, hi.z if i & 4 else lo.z))
	for pair in [[0,1],[2,3],[4,5],[6,7],[0,2],[1,3],[4,6],[5,7],[0,4],[1,5],[2,6],[3,7]]:
		var a: Vector3 = c[pair[0]]
		var b: Vector3 = c[pair[1]]
		if camera.is_position_behind(a) or camera.is_position_behind(b):
			continue
		overlay.draw_line(camera.unproject_position(a), camera.unproject_position(b), col, 2.0)
