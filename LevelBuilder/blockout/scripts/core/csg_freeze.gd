tool
class_name LbBlockoutFreeze
extends Reference
## Freeze: replaces a CSG tree with a plain MeshInstance (+ trimesh collision) next to it.
## The CSG stays in the scene, hidden, so Unfreeze brings it straight back.

const META_OF: String = "csg_blockout_frozen_of"

static func csg_roots(nodes: Array) -> Array:
	var out: Array = []
	for n in nodes:
		var r = LbBlockoutShapeInfo.csg_root_of(n)
		if r != null and not (r in out):
			out.append(r)
	return out

static func frozen_for(root: CSGShape) -> Node:
	var p: Node = root.get_parent()
	if p == null:
		return null
	for c in p.get_children():
		if c.has_meta(META_OF) and str(c.get_meta(META_OF)) == str(root.name):
			return c
	return null

static func freeze_selection() -> int:
	var root: Node = LbBlockoutSceneOps.edited_root()
	var ur: UndoRedo = LbBlockoutCompat.undo()
	var count: int = 0
	if root == null or ur == null:
		return 0
	var plugin = LbBlockoutCompat.store_get("plugin")
	ur.create_action("CSG Blockout: Freeze")
	for r in csg_roots(LbBlockoutSceneOps.selected_nodes()):
		var csg: CSGShape = r
		if frozen_for(csg) != null:
			continue
		var meshes: Array = csg.get_meshes()
		if meshes.size() < 2 or not (meshes[1] is Mesh):
			continue
		var mi: MeshInstance = MeshInstance.new()
		mi.name = str(csg.name) + "_Frozen"
		mi.mesh = (meshes[1] as Mesh).duplicate()
		mi.transform = csg.transform
		mi.set_meta(META_OF, str(csg.name))
		mi.set_meta("csg_blockout_use_collision", csg.use_collision)
		if csg.use_collision:
			var body: StaticBody = StaticBody.new()
			body.name = "Body"
			var col: CollisionShape = CollisionShape.new()
			col.name = "Shape"
			col.shape = mi.mesh.create_trimesh_shape()
			body.add_child(col)
			mi.add_child(body)
		var parent: Node = csg.get_parent()
		ur.add_do_method(parent, "add_child_below_node", csg, mi)
		ur.add_do_method(plugin, "_own", mi, root)
		ur.add_do_reference(mi)
		ur.add_do_property(csg, "visible", false)
		ur.add_do_property(csg, "use_collision", false)
		ur.add_undo_method(parent, "remove_child", mi)
		ur.add_undo_property(csg, "visible", csg.visible)
		ur.add_undo_property(csg, "use_collision", csg.use_collision)
		count += 1
	ur.commit_action()
	return count

static func unfreeze_selection() -> int:
	var ur: UndoRedo = LbBlockoutCompat.undo()
	var count: int = 0
	if ur == null:
		return 0
	var targets: Array = []
	for n in LbBlockoutSceneOps.selected_nodes():
		var cur: Node = n
		while cur != null and not cur.has_meta(META_OF):
			cur = cur.get_parent()
		if cur != null and not (cur in targets):
			targets.append(cur)
		elif cur == null and n is CSGShape:
			var f = frozen_for(LbBlockoutShapeInfo.csg_root_of(n))
			if f != null and not (f in targets):
				targets.append(f)
	ur.create_action("CSG Blockout: Unfreeze")
	for f in targets:
		var parent: Node = f.get_parent()
		var src: Node = parent.get_node_or_null(NodePath(str(f.get_meta(META_OF))))
		if src == null:
			continue
		ur.add_do_property(src, "visible", true)
		ur.add_do_property(src, "use_collision", bool(f.get_meta("csg_blockout_use_collision", false)))
		ur.add_do_method(parent, "remove_child", f)
		ur.add_undo_method(parent, "add_child_below_node", src, f)
		ur.add_undo_reference(f)
		ur.add_undo_property(src, "visible", false)
		ur.add_undo_property(src, "use_collision", false)
		count += 1
	ur.commit_action()
	return count
