tool
class_name LbBlockoutSceneOps
extends Reference
## Undoable scene edits shared by the toolbar and the viewport tools.

static func edited_root() -> Node:
	var ed = LbBlockoutCompat.editor()
	return ed.get_edited_scene_root() if ed != null else null

static func unique_child_name(parent: Node, base: String) -> String:
	if parent == null or not parent.has_node(NodePath(base)):
		return base
	var i: int = 2
	while parent.has_node(NodePath("%s_%02d" % [base, i])):
		i += 1
	return "%s_%02d" % [base, i]

static func own_subtree(node: Node, scene_owner: Node) -> void:
	if node != scene_owner:
		node.owner = scene_owner
	for child in node.get_children():
		own_subtree(child, scene_owner)

## Adds `node` under `parent` with a world transform, as one undo step, and selects it.
static func add_node(label: String, parent: Node, node: Node, world_xform: Transform, select: bool = true) -> void:
	var root: Node = edited_root()
	var ur: UndoRedo = LbBlockoutCompat.undo()
	if root == null or ur == null:
		return
	if parent == null:
		parent = root
	node.name = unique_child_name(parent, str(node.name))
	if node is Spatial and parent is Spatial:
		node.transform = (parent as Spatial).global_transform.affine_inverse() * world_xform
	var helper = LbBlockoutCompat.store_get("plugin")
	ur.create_action(label)
	ur.add_do_method(parent, "add_child", node)
	ur.add_do_method(helper, "_own", node, root)
	ur.add_do_reference(node)
	if select:
		ur.add_do_method(helper, "_select", node)
	ur.add_undo_method(parent, "remove_child", node)
	ur.commit_action()

## Sets the CSG operation of every selected CSG shape (undoable).
static func set_operation(nodes: Array, op: int) -> void:
	var ur: UndoRedo = LbBlockoutCompat.undo()
	if ur == null:
		return
	ur.create_action("CSG Blockout: Set Operation")
	for n in nodes:
		if n is CSGShape:
			ur.add_do_property(n, "operation", op)
			ur.add_undo_property(n, "operation", (n as CSGShape).operation)
	ur.commit_action()

static func selected_nodes() -> Array:
	var ed = LbBlockoutCompat.editor()
	return ed.get_selection().get_selected_nodes() if ed != null else []
