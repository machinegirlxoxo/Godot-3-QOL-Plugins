tool
extends Reference
# Stand-in for the old CSG Blockout EditorPlugin: it now runs inside the Level Builder tab (Blockout mode).
# The draw tool, scene ops and freeze helpers talk to this object through LbBlockoutCompat.store_get("plugin").

var plugin            # the Level Builder EditorPlugin
var ui                # the Level Builder tab
var draw_tool
var toolbar
var message := ""
var message_until := 0

func _init(p_plugin, p_ui) -> void:
	plugin = p_plugin
	ui = p_ui
	LbBlockoutCompat.store_set("plugin", self)
	draw_tool = LbBlockoutDrawTool.new()
	toolbar = LbBlockoutToolbar.new(self)
	if LbBlockoutGrid.get_grid().is_connected("changed", self, "_on_grid_changed") == false:
		LbBlockoutGrid.get_grid().connect("changed", self, "_on_grid_changed")

func teardown() -> void:
	if draw_tool != null:
		draw_tool.deactivate()
	var grid = LbBlockoutCompat.store_get("grid")
	if grid != null and grid.is_connected("changed", self, "_on_grid_changed"):
		grid.disconnect("changed", self, "_on_grid_changed")
	if LbBlockoutCompat.store_get("plugin") == self:
		LbBlockoutCompat.store_clear("plugin")
	if toolbar != null and is_instance_valid(toolbar):
		toolbar.queue_free()
	toolbar = null

func _on_grid_changed() -> void:
	if toolbar != null and is_instance_valid(toolbar):
		toolbar.refresh_grid()
	update_overlays()

# --- helpers the undo system and toolbar call --------------------------------

func _own(node: Node, root: Node) -> void:
	LbBlockoutSceneOps.own_subtree(node, root)

func _select(node: Node) -> void:
	var sel: EditorSelection = plugin.get_editor_interface().get_selection()
	sel.clear()
	if node != null:
		sel.add_node(node)

func notify(text: String) -> void:
	message = text
	message_until = OS.get_ticks_msec() + 3500
	update_overlays()

func update_overlays() -> void:
	if ui != null:
		ui.update_blockout_overlay()

func set_draw_mode(mode: int) -> void:
	if mode < 0:
		draw_tool.deactivate()
	else:
		draw_tool.activate(mode)
	if toolbar != null and is_instance_valid(toolbar):
		toolbar.set_active_tool(mode)
	update_overlays()

func on_tool_exited() -> void:
	if toolbar != null and is_instance_valid(toolbar):
		toolbar.set_active_tool(-1)

## Select the object under the cursor (nothing = clear the selection).
func click_select(cam, pos: Vector2) -> void:
	var hit = LbBlockoutRaycast.cast(cam, pos, [], false, 0.0)
	if hit.is_valid() and hit.collider != null:
		_select(hit.collider)
		notify("Selected " + str(hit.collider.name))
	else:
		_select(null)

## Creates a shape on the surface under the last cursor position over the viewport (or at the origin).
func create_shape(type_name: String) -> void:
	var root: Node = plugin.get_editor_interface().get_edited_scene_root()
	if root == null or not (root is Spatial):
		notify("Open or create a 3D scene first.")
		return
	var node: Node = LbBlockoutNodeFactory.create(type_name)
	if node == null:
		notify("Could not create " + type_name)
		return
	var pos: Vector3 = Vector3.ZERO
	if ui.cam != null and ui.bo_has_mouse:
		var hit = LbBlockoutRaycast.cast(ui.cam, ui.bo_mouse, [], true, 0.0)
		if hit.is_valid():
			pos = LbBlockoutGrid.get_grid().snap_vec(hit.position)
			if hit.normal.y > 0.7:
				pos.y += LbBlockoutNodeFactory.rest_offset(node)
	else:
		pos.y = LbBlockoutNodeFactory.rest_offset(node)
	LbBlockoutSceneOps.add_node("Blockout: Add " + type_name, root, node, Transform(Basis(), pos))
