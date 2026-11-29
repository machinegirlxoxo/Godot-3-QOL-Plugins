tool
class_name LbBlockoutToolbar
extends HBoxContainer
## The CSG Blockout toolbar, shown in the 3D editor's top menu bar.

var plugin
var _tool_buttons: Array = []
var _grid_option: OptionButton
var _snap_check: Button
var _material_option: OptionButton

const ICON_DIR: String = "res://addons/LevelBuilder/blockout/res/icons/"

const SHAPES: Array = [
	["Box", "CSGBox", "box.svg"], ["Cylinder", "CSGCylinder", "cyliner.svg"], ["Sphere", "CSGSphere", "sphere.svg"],
	["Torus", "CSGTorus", "torus.svg"], ["Polygon", "CSGPolygon", "polygon.svg"], ["Mesh", "CSGMesh", "mesh.svg"],
	["Stairs", "CSGStairs", "stairs.svg"], ["Wedge / Ramp", "CSGWedge", "wedge.svg"], ["Arch", "CSGArch", "arch.svg"],
	["Curved Wall", "CSGCurvedWall", "curved_wall.svg"], ["Spiral Stairs", "CSGSpiralStairs", "spiral_stairs.svg"],
	["Combiner", "CSGCombiner", ""], ["Repeater", "CSGRepeater", ""], ["Spreader", "CSGSpreader", ""],
	["Ruler", "CSGRuler", "ruler.svg"], ["Player Reference", "CSGPlayerReference", ""],
]

## Icon from the editor theme: the first of `names` the editor has, or null.
static func editor_icon(names: Array) -> Texture:
	var ed = LbBlockoutCompat.editor()
	if ed == null:
		return null
	var base: Control = ed.get_base_control()
	for n in names:
		if base.has_icon(n, "EditorIcons"):
			return base.get_icon(n, "EditorIcons")
	return null

## Icon-only button: shows `ic`, keeps `fallback_text` when there is no icon.
static func _icon_only(b: Button, ic: Texture, fallback_text: String) -> void:
	b.icon = ic
	b.text = "" if ic != null else fallback_text

static func icon(file_name: String) -> Texture:
	if file_name == "":
		return null
	var p: String = ICON_DIR + file_name
	return load(p) as Texture if ResourceLoader.exists(p) else null

func _init(p_plugin) -> void:
	plugin = p_plugin
	add_constant_override("separation", 4)
	# Draw tools
	for entry in [["Box", "box.svg", 0, "Draw a box on a surface (click, click, move, click)"],
			["Room", "room.svg", 1, "Draw a hollow room"],
			["Cut", "cut.svg", 2, "Draw a subtracting box into the CSG shape under the cursor"]]:
		var b: Button = Button.new()
		_icon_only(b, icon(entry[1]), entry[0])
		b.toggle_mode = true
		b.flat = true
		b.hint_tooltip = entry[0] + ": " + entry[3]
		b.connect("pressed", self, "_on_tool_pressed", [entry[2]])
		add_child(b)
		_tool_buttons.append(b)
	add_child(VSeparator.new())
	# Shapes menu
	var shapes: MenuButton = MenuButton.new()
	shapes.icon = editor_icon(["CSGShape", "CSGCombiner", "MeshInstance"])
	shapes.text = "" if shapes.icon != null else "Shapes"
	shapes.flat = true
	shapes.hint_tooltip = "Shapes: add a shape on the surface under the cursor (or at the origin)"
	var pop: PopupMenu = shapes.get_popup()
	for i in SHAPES.size():
		var ic: Texture = icon(SHAPES[i][2])
		if ic != null:
			pop.add_icon_item(ic, SHAPES[i][0], i)
		else:
			pop.add_item(SHAPES[i][0], i)
	pop.connect("id_pressed", self, "_on_shape_pressed")
	add_child(shapes)
	add_child(VSeparator.new())
	# Operation
	for entry in [["Union", "op_union.svg", CSGShape.OPERATION_UNION], ["Subtract", "op_subtract.svg", CSGShape.OPERATION_SUBTRACTION], ["Intersect", "op_intersect.svg", CSGShape.OPERATION_INTERSECTION]]:
		var b2: Button = Button.new()
		b2.icon = icon(entry[1])
		b2.text = "" if b2.icon != null else entry[0]
		b2.flat = true
		b2.hint_tooltip = entry[0] + ": set the selected CSG shapes to " + entry[0]
		b2.connect("pressed", self, "_on_op_pressed", [entry[2]])
		add_child(b2)
	add_child(VSeparator.new())
	# Material
	_material_option = OptionButton.new()
	for n in ["No Material", "Grid Light", "Grid Dark", "Grid Orange"]:
		_material_option.add_item(n)
	_material_option.selected = clamp(LbBlockoutConfig.get_config().get_material_preset(), 0, 3)
	_material_option.hint_tooltip = "Material for newly created shapes"
	_material_option.connect("item_selected", self, "_on_material_selected")
	add_child(_material_option)
	var apply: Button = Button.new()
	_icon_only(apply, icon("apply_material.svg"), "Apply")
	apply.flat = true
	apply.hint_tooltip = "Apply: apply this material to the selected CSG shapes"
	apply.connect("pressed", self, "_on_apply_material")
	add_child(apply)
	add_child(VSeparator.new())
	# Grid
	var grid = LbBlockoutGrid.get_grid()
	_grid_option = OptionButton.new()
	for i in LbBlockoutGrid.SIZES.size():
		_grid_option.add_item("Grid " + str(LbBlockoutGrid.SIZES[i]))
		if is_equal_approx(LbBlockoutGrid.SIZES[i], grid.size):
			_grid_option.selected = i
	_grid_option.hint_tooltip = "Grid size (meters) used by the draw tools"
	_grid_option.connect("item_selected", self, "_on_grid_selected")
	add_child(_grid_option)
	_snap_check = Button.new()
	_snap_check.toggle_mode = true
	_snap_check.flat = true
	_icon_only(_snap_check, editor_icon(["SnapGrid", "Grid", "Snap"]), "Snap")
	_snap_check.hint_tooltip = "Snap: snap the draw tools and resize handles to the grid"
	_snap_check.pressed = grid.snap_enabled
	_snap_check.connect("toggled", self, "_on_snap_toggled")
	add_child(_snap_check)
	var bury: Button = Button.new()
	bury.toggle_mode = true
	bury.flat = true
	_icon_only(bury, editor_icon(["ArrowDown", "MoveDown", "Down"]), "Bury")
	bury.pressed = LbBlockoutCompat.store_get("foundation", true)
	bury.hint_tooltip = "Bury: boxes / rooms drawn on sloped ground extend down into it, so there are no gaps under the walls (prevents light leaks)"
	bury.connect("toggled", self, "_on_bury_toggled")
	add_child(bury)
	var snap_sel: Button = Button.new()
	_icon_only(snap_sel, editor_icon(["ToolMove", "Move"]), "Snap Sel.")
	snap_sel.flat = true
	snap_sel.hint_tooltip = "Snap Sel.: snap the selected nodes' positions to the grid"
	snap_sel.connect("pressed", self, "_on_snap_selection")
	add_child(snap_sel)
	add_child(VSeparator.new())
	# Freeze
	var fr: Button = Button.new()
	_icon_only(fr, icon("freeze.svg"), "Freeze")
	fr.flat = true
	fr.hint_tooltip = "Freeze: replace the selected CSG tree with a mesh (+ collision). The CSG stays hidden next to it."
	fr.connect("pressed", self, "_on_freeze")
	add_child(fr)
	var uf: Button = Button.new()
	_icon_only(uf, icon("unfreeze.svg"), "Unfreeze")
	uf.flat = true
	uf.hint_tooltip = "Unfreeze: remove the frozen mesh and show the CSG again"
	uf.connect("pressed", self, "_on_unfreeze")
	add_child(uf)

func set_active_tool(mode: int) -> void:
	for i in _tool_buttons.size():
		(_tool_buttons[i] as Button).pressed = (i == mode)

func refresh_grid() -> void:
	var grid = LbBlockoutGrid.get_grid()
	for i in LbBlockoutGrid.SIZES.size():
		if is_equal_approx(LbBlockoutGrid.SIZES[i], grid.size):
			_grid_option.selected = i
	_snap_check.pressed = grid.snap_enabled

func _on_tool_pressed(mode: int) -> void:
	if (_tool_buttons[mode] as Button).pressed:
		plugin.set_draw_mode(mode)
	else:
		plugin.set_draw_mode(-1)

func _on_shape_pressed(id: int) -> void:
	plugin.create_shape(SHAPES[id][1])

func _on_op_pressed(op: int) -> void:
	LbBlockoutSceneOps.set_operation(LbBlockoutSceneOps.selected_nodes(), op)

func _on_material_selected(idx: int) -> void:
	var cfg = LbBlockoutConfig.get_config()
	cfg.set_material_preset(idx)
	cfg.save_config()

func _on_apply_material() -> void:
	var mat: Material = LbBlockoutConfig.get_config().get_active_material()
	var ur: UndoRedo = LbBlockoutCompat.undo()
	ur.create_action("CSG Blockout: Apply Material")
	for n in LbBlockoutSceneOps.selected_nodes():
		if n is CSGShape and not (n is CSGCombiner) and "material" in n:
			ur.add_do_property(n, "material", mat)
			ur.add_undo_property(n, "material", n.get("material"))
	ur.commit_action()

func _on_grid_selected(idx: int) -> void:
	LbBlockoutGrid.get_grid().set_size(LbBlockoutGrid.SIZES[idx])
	plugin.update_overlays()

func _on_bury_toggled(v: bool) -> void:
	LbBlockoutCompat.store_set("foundation", v)

func _on_snap_toggled(v: bool) -> void:
	LbBlockoutGrid.get_grid().set_snap_enabled(v)
	plugin.update_overlays()

func _on_snap_selection() -> void:
	var grid = LbBlockoutGrid.get_grid()
	var ur: UndoRedo = LbBlockoutCompat.undo()
	ur.create_action("CSG Blockout: Snap To Grid")
	for n in LbBlockoutSceneOps.selected_nodes():
		if n is Spatial:
			var t: Transform = (n as Spatial).transform
			var o: Vector3 = t.origin
			t.origin = Vector3(stepify(o.x, grid.size), stepify(o.y, grid.size), stepify(o.z, grid.size))
			ur.add_do_property(n, "transform", t)
			ur.add_undo_property(n, "transform", (n as Spatial).transform)
	ur.commit_action()

func _on_freeze() -> void:
	if LbBlockoutFreeze.freeze_selection() == 0:
		plugin.notify("Select a CSG shape to freeze.")

func _on_unfreeze() -> void:
	if LbBlockoutFreeze.unfreeze_selection() == 0:
		plugin.notify("Select a frozen mesh (or its CSG) to unfreeze.")
