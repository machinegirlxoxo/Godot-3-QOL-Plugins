tool
extends VBoxContainer
# The Level Builder main-screen tab (sits next to 2D / 3D / Script).
# It has its own 3D viewport onto the edited scene, a fly camera, sculpt / texture / grass brushes and the settings panels.
#
# Camera: hold Right Mouse + W A S D (Q / E down / up, Shift = faster) to fly, Middle Mouse = pan,
#         Mouse Wheel = move forward / back, MMB = orbit, Shift+MMB = pan, Shift + Wheel = brush size.
# Brush:  Left Mouse paints. Shift inverts (Raise <-> Lower, Grass <-> Erase grass). Ctrl+Z undoes a whole stroke.

const TerrainScript = preload("res://addons/LevelBuilder/terrain/level_terrain.gd")
const Mask = preload("res://addons/LevelBuilder/common/painter_mask.gd")

enum T { NAV, RAISE, LOWER, SMOOTH, FLATTEN, RESTORE, TEXTURE, GRASS, GRASS_ERASE }
enum Mode { TERRAIN, TEXTURE, VEGETATION, BLOCKOUT }

# Editor theme icons for the top bar (first name the editor has wins; a button keeps its text when none exists).
const TOOL_ICONS := {
	T.NAV: ["Camera", "ToolSelect"],
	T.RAISE: ["MoveUp", "ArrowUp", "Up"],
	T.LOWER: ["MoveDown", "ArrowDown", "Down"],
	T.SMOOTH: ["CurveSmoothIn", "Curve", "SphereMesh"],
	T.FLATTEN: ["PlaneMesh", "Panel", "Rect"],
	T.RESTORE: ["UndoRedo", "Undo", "Reload"],
	T.TEXTURE: ["Image", "Texture", "ImageTexture"],
	T.GRASS: ["Add", "Plus"],
	T.GRASS_ERASE: ["Remove", "Eraser", "Close"],
}

const RES_OPTIONS := [65, 129, 257, 513]
const HEIGHT_RATE := 14.0          # metres per second at strength 1

var plugin

var terrain = null
var terrains := []
var tool_id: int = T.NAV
var radius := 8.0
var strength := 0.5
var hardness := 0.5
var grass_density := 1.0
var layer_idx := 0

# viewport / camera
var vpc: ViewportContainer
var vp: Viewport
var cam: Camera
var yaw := 0.0
var pitch := -0.45
var cam_pos := Vector3(0, 40, 80)
var cam_speed := 25.0
var _look := false
var _pan := false                  # a middle-mouse camera drag is running (orbit or pan)
var _orbit := false                # ... and it orbits (no Shift); with Shift it pans
var _orbit_pivot := Vector3()
var _orbit_dist := 25.0
var active := false

# stroke state
var painting := false
var _kind := ""
var _before = null                # PoolByteArray (height / grass) or Array of two (splat) taken when a stroke starts
var _last_hit = null
var _flatten_target := 0.0
var _stroke_grass = null
var _stroke_mask = null
var _grass_needs := false
var _gtimer := 0.0
var _masks := {}                   # grass instance id -> Mask

# widgets
var mode: int = Mode.TERRAIN
var host                           # blockout host (draw tool + toolbar)
var bo_mouse := Vector2()          # last mouse position over the viewport (blockout shapes are placed there)
var bo_has_mouse := false
var _bo_press := Vector2()
var Resize = null                   # csg_resize.gd (loaded in setup(), only when Blockout is available)
var resize_both := false            # resize both faces at once (Shift / Ctrl while dragging does the same)
var _rs_hover := {}                 # handle under the mouse
var _rs_drag := {}                  # drag state while a handle is held
var _rs_text := ""
var _rmb_press := Vector2()
var _rmb_cam := Vector3()
var _rmb_yaw := 0.0
var _rmb_pitch := 0.0
var _ctx_menu: PopupMenu
var _ctx_room = null
var _ctx_hit_pos := Vector3()
var _ctx_hit_normal := Vector3.UP
var _ur_version := -1
var _gi_notify := 0.0
var _overlay: Control
var _mode_opt: OptionButton
var _new_btn: Button
var _tools_terrain: Control
var _tools_tex: Control
var _tools_veg: Control
var _tex_panel: Control
var _block_bar: ScrollContainer
var _brush_box: Control
var _terrain_tabs: Control
var _veg_panel: Control
var _block_panel: Control
var _view_btns := []
var status: Label
var _msg_label: Label
var _tool_group: ButtonGroup
var _layer_group: ButtonGroup
var _sliders := {}                 # key -> [HSlider, Label]
var _size_x: SpinBox
var _size_z: SpinBox
var _hscale: SpinBox
var _res_opt: OptionButton
var _n_seed: SpinBox
var _bk_cell: SpinBox
var _bk_radius: SpinBox
var _bk_height: SpinBox
var _bk_climb: SpinBox
var _bk_slope: SpinBox
var _bk_auto: CheckBox
var _n_feat: SpinBox
var _n_amp: SpinBox
var _n_base: SpinBox
var _layer_tex_btns := []
var _layer_colors := []
var _layer_tiles := []
var _layer_boxes := []
var _layer_paint_btns := []
var _add_tex_btn: Button
var _layers_lbl: Label
var _multi_dlg: EditorFileDialog
var _default_env: Environment      # neutral look, used when the scene has no WorldEnvironment
var _env_cb: Button
var _icon_targets := []             # [Button, [editor icon names to try]]; filled while building, applied in setup()
var use_scene_env := true          # show the scene's sky / environment / lights in this view
var _fake_sun := true              # editor-only sun on the terrain, switched off when the scene has real lights
var _env_timer := 0.0
var _grass_opt: OptionButton
var _grass_col_base: ColorPickerButton
var _grass_col_tip: ColorPickerButton
var _grass_preset: OptionButton
var _syncing := false
var _new_dlg: ConfirmationDialog
var _nd_name: LineEdit
var _nd_x: SpinBox
var _nd_z: SpinBox
var _nd_h: SpinBox
var _nd_res: OptionButton
var _nd_noise: CheckBox
var _tex_dlg: EditorFileDialog
var _hm_dlg: EditorFileDialog
var _tex_target := 0

func _init() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	_build_ui()
	set_process(false)
	set_process_input(false)

# ------------------------------------------------------------------ UI construction

func _lbl(text: String) -> Label:
	var l = Label.new()
	l.text = text
	return l

# Label that wraps, so long text never forces the properties panel to a minimum width.
func _wrap(text: String) -> Label:
	var l = _lbl(text)
	l.autowrap = true
	l.rect_min_size = Vector2(1, 0)
	return l

func _btn(text: String, cb: String, tip := "") -> Button:
	var b = Button.new()
	b.text = text
	b.hint_tooltip = tip
	b.connect("pressed", self, cb)
	return b

func _spin(parent: Control, text: String, lo: float, hi: float, step: float, val: float) -> SpinBox:
	var h = HBoxContainer.new()
	parent.add_child(h)
	var l = _lbl(text)
	l.rect_min_size = Vector2(100, 0)
	h.add_child(l)
	var s = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	h.add_child(s)
	return s

func _fmt(v: float) -> String:
	return str(stepify(v, 0.01))

func _slider_row(parent: Control, text: String, key: String, lo: float, hi: float, step: float, val: float) -> void:
	var h = HBoxContainer.new()
	parent.add_child(h)
	var l = _lbl(text)
	l.rect_min_size = Vector2(96, 0)
	h.add_child(l)
	var s = HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = val
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(s)
	var v = _lbl(_fmt(val))
	v.rect_min_size = Vector2(46, 0)
	v.align = Label.ALIGN_RIGHT
	h.add_child(v)
	s.connect("value_changed", self, "_on_slider", [key])
	_sliders[key] = [s, v]

func _set_slider(key: String, value: float) -> void:
	if not _sliders.has(key):
		return
	var s: HSlider = _sliders[key][0]
	s.set_block_signals(true)
	s.value = value
	s.set_block_signals(false)
	_sliders[key][1].text = _fmt(s.value)

func _section(parent: Control, text: String) -> void:
	var l = _lbl(text)
	l.add_color_override("font_color", Color(0.65, 0.8, 1.0))
	parent.add_child(HSeparator.new())
	parent.add_child(l)

func _build_ui() -> void:
	# ---- top bar
	var top = HBoxContainer.new()
	add_child(top)
	top.add_child(_lbl("  Mode:"))
	_mode_opt = OptionButton.new()
	_mode_opt.rect_min_size = Vector2(130, 0)
	for mn in ["Terrain", "Texture", "Vegetation", "Blockout"]:
		_mode_opt.add_item(mn)
	_mode_opt.connect("item_selected", self, "_on_mode_selected")
	top.add_child(_mode_opt)
	_new_btn = _btn("New Terrain", "_on_new_terrain", "New Terrain: create the terrain of this scene (a scene holds one terrain)")
	_icon_targets.append([_new_btn, ["New", "Add", "Load"]])
	top.add_child(_new_btn)
	top.add_child(VSeparator.new())
	_tools_terrain = _tool_row(top, [
		["View", T.NAV, "Camera only, nothing is edited"],
		["Raise", T.RAISE, "Raise the terrain (Shift = lower)"],
		["Lower", T.LOWER, "Lower the terrain (Shift = raise)"],
		["Smooth", T.SMOOTH, "Smooth bumps"],
		["Flatten", T.FLATTEN, "Flatten to the height where you start the stroke"],
		["Restore", T.RESTORE, "Paint the terrain back to how it was at the restore point (the original shape unless you set a new restore point). Strength = speed"],
	])
	_tools_tex = _tool_row(top, [
		["View", T.NAV, "Camera only, nothing is edited"],
		["Texture", T.TEXTURE, "Paint the selected texture layer"],
	])
	_tools_veg = _tool_row(top, [
		["View", T.NAV, "Camera only, nothing is edited"],
		["Grass +", T.GRASS, "Paint grass (Shift = erase)"],
		["Grass -", T.GRASS_ERASE, "Erase grass"],
	])
	top.add_child(VSeparator.new())
	var frame_btn = _btn("Frame", "_on_frame", "Frame: move the camera to see the whole terrain")
	_icon_targets.append([frame_btn, ["Zoom", "Focus", "Search"]])
	top.add_child(frame_btn)
	var refresh_btn = _btn("Refresh", "_on_refresh", "Refresh: re-scan the scene for the terrain")
	_icon_targets.append([refresh_btn, ["Reload"]])
	top.add_child(refresh_btn)
	_env_cb = Button.new()
	_env_cb.toggle_mode = true
	_env_cb.text = "Scene environment"
	_icon_targets.append([_env_cb, ["Environment", "WorldEnvironment", "Sky"]])
	_env_cb.pressed = true
	_env_cb.hint_tooltip = "Scene environment: show the sky, lighting and shading of the scene (WorldEnvironment and lights). Off = neutral editor look."
	_env_cb.connect("toggled", self, "_on_env_toggled")
	top.add_child(_env_cb)

	# second row, Blockout mode only: the CSG blockout toolbar (filled in setup())
	_block_bar = ScrollContainer.new()
	_block_bar.scroll_vertical_enabled = false
	_block_bar.rect_min_size = Vector2(0, 48)
	_block_bar.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_block_bar)

	# ---- body
	var body = HSplitContainer.new()      # drag the divider to resize the properties panel
	body.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(body)

	vpc = ViewportContainer.new()
	vpc.stretch = true
	vpc.size_flags_horizontal = SIZE_EXPAND_FILL
	vpc.size_flags_vertical = SIZE_EXPAND_FILL
	vpc.rect_min_size = Vector2(120, 200)     # small, so the properties panel can be dragged very wide
	vpc.mouse_filter = Control.MOUSE_FILTER_STOP
	vpc.connect("gui_input", self, "_on_vp_input")
	body.add_child(vpc)
	vp = Viewport.new()
	vp.usage = Viewport.USAGE_3D
	vp.msaa = Viewport.MSAA_4X
	vp.shadow_atlas_size = 4096               # omni / spot light shadows of the scene
	vp.render_target_update_mode = Viewport.UPDATE_DISABLED
	vpc.add_child(vp)
	cam = Camera.new()
	cam.far = 3000.0
	cam.fov = 70.0
	_default_env = Environment.new()
	_default_env.background_mode = Environment.BG_COLOR
	_default_env.background_color = Color(0.5, 0.66, 0.85)
	_default_env.ambient_light_color = Color(0.85, 0.9, 1.0)
	_default_env.ambient_light_energy = 0.8
	cam.environment = _default_env
	vp.add_child(cam)

	_msg_label = Label.new()
	_msg_label.autowrap = true
	_msg_label.align = Label.ALIGN_CENTER
	_msg_label.valign = Label.VALIGN_CENTER
	_msg_label.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_msg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vpc.add_child(_msg_label)
	_overlay = Control.new()
	_overlay.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.connect("draw", self, "_draw_overlay")
	vpc.add_child(_overlay)

	var scroll = ScrollContainer.new()
	scroll.rect_min_size = Vector2(120, 0)
	scroll.size_flags_horizontal = SIZE_FILL
	scroll.scroll_horizontal_enabled = false
	body.add_child(scroll)
	body.add_constant_override("separation", 10)     # wider grab area for the divider
	body.split_offset = -110
	var side = VBoxContainer.new()
	side.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(side)

	_brush_box = VBoxContainer.new()
	side.add_child(_brush_box)
	_section(_brush_box, "Brush")
	_slider_row(_brush_box, "Size (m)", "radius", 0.5, 80.0, 0.5, radius)
	_slider_row(_brush_box, "Strength", "strength", 0.05, 1.0, 0.05, strength)
	_slider_row(_brush_box, "Hardness", "hardness", 0.0, 1.0, 0.05, hardness)

	_terrain_tabs = _build_terrain_tab()
	side.add_child(_terrain_tabs)
	_tex_panel = _build_texture_tab()
	side.add_child(_tex_panel)
	_veg_panel = _build_veg_tab()
	side.add_child(_veg_panel)
	_block_panel = _build_block_panel()
	side.add_child(_block_panel)
	_apply_mode_visibility()

	status = _lbl("")
	status.autowrap = true
	add_child(status)

	_build_dialogs()

func _tool_row(parent: Control, tools: Array) -> Control:
	var row = HBoxContainer.new()
	parent.add_child(row)
	var group = ButtonGroup.new()
	for t in tools:
		var b = Button.new()
		b.text = t[0]
		b.hint_tooltip = t[0] + ": " + t[2]
		_icon_targets.append([b, TOOL_ICONS.get(t[1], [])])
		b.toggle_mode = true
		b.group = group
		b.connect("pressed", self, "_on_tool", [t[1]])
		row.add_child(b)
		if t[1] == T.NAV:
			b.pressed = true
			_view_btns.append(b)
	return row

func _build_block_panel() -> Control:
	var v = VBoxContainer.new()
	v.name = "Blockout"
	_section(v, "Blockout")
	var l = _lbl("Block out rooms and shapes with CSG nodes.\n\n" +
		"Box / Room / Cut (top row): press on a surface (terrain too) for the first corner, click the opposite corner, move the mouse for the height and click to place. Esc cancels, Esc again leaves the tool.\n\n" +
		"Shapes: adds stairs, wedges, arches, curved walls, repeaters... where the cursor was last over the view.\n\n" +
		"Click an object in the view to select it, then use Union / Subtract / Intersect, Material + Apply, Snap Sel. or Freeze. Use the Scene dock and Inspector for exact values.\n\n" +
		"Everything is regular Godot CSG nodes saved in your scene.")
	l.autowrap = true
	v.add_child(l)
	_section(v, "Resize")
	var rb = CheckBox.new()
	rb.text = "Resize both sides at once"
	rb.hint_tooltip = "Off: dragging a handle moves only that face. On: the opposite face moves too (same as holding Shift or Ctrl)."
	rb.connect("toggled", self, "_on_resize_both")
	v.add_child(rb)
	v.add_child(_wrap("Select a shape: it gets a square handle on each of its 6 faces. Drag a handle to resize from that side (hold Shift or Ctrl = both sides at once, Esc cancels). Ctrl+Z undoes it.\n\nRight-click a room to add a Door, Window or Ceiling."))
	return v

func _on_resize_both(on: bool) -> void:
	resize_both = on

func _build_terrain_tab() -> Control:
	var v = VBoxContainer.new()
	v.name = "Terrain"
	_section(v, "Shape")
	_size_x = _spin(v, "Size X (m)", 4, 4000, 1, 128)
	_size_z = _spin(v, "Size Z (m)", 4, 4000, 1, 128)
	_hscale = _spin(v, "Max height (m)", 1, 600, 1, 40)
	var rh = HBoxContainer.new()
	v.add_child(rh)
	var rl = _lbl("Resolution")
	rl.rect_min_size = Vector2(100, 0)
	rh.add_child(rl)
	_res_opt = OptionButton.new()
	_res_opt.size_flags_horizontal = SIZE_EXPAND_FILL
	for r in RES_OPTIONS:
		_res_opt.add_item("%d x %d" % [r, r])
	_res_opt.select(1)
	rh.add_child(_res_opt)
	v.add_child(_btn("Apply size / resolution", "_on_apply_terrain", "Resizes the terrain. Not undoable."))
	_section(v, "Generate")
	_n_seed = _spin(v, "Seed", 0, 99999, 1, 1)
	_n_feat = _spin(v, "Hills across", 1, 40, 0.5, 4)
	_n_amp = _spin(v, "Amplitude", 0, 1, 0.05, 0.25)
	_n_base = _spin(v, "Base level", 0, 1, 0.05, 0.3)
	v.add_child(_btn("Generate noise terrain", "_on_noise", "Replaces the current heights with noise"))
	v.add_child(_btn("Make flat", "_on_flat", "Sets every height to the base level"))
	v.add_child(_btn("Import heightmap image...", "_on_import_hm", "Uses the red channel of an image"))
	_section(v, "Restore")
	var rl2 = _lbl("The Restore brush (top bar) paints the terrain back to the restore point: the shape it had before you sculpted it. Generate / Make flat / Import set a new restore point.")
	rl2.autowrap = true
	v.add_child(rl2)
	v.add_child(_btn("Restore whole terrain", "_on_restore_all", "Put every height back to the restore point (undoable)"))
	v.add_child(_btn("Set restore point here", "_on_set_restore_point", "Remember the current shape as the one the Restore brush paints back to. Not undoable."))
	_section(v, "Bake")
	v.add_child(_btn("Bake collision", "_on_bake_collision", "Adds a StaticBody + HeightMapShape under the terrain, saved with the scene"))
	_bk_auto = CheckBox.new()
	_bk_auto.text = "Re-bake collision after each sculpt"
	v.add_child(_bk_auto)
	_bk_cell = _spin(v, "Nav cell size", 0.1, 4, 0.05, 0.5)
	_bk_radius = _spin(v, "Agent radius", 0.1, 5, 0.1, 0.5)
	_bk_height = _spin(v, "Agent height", 0.5, 10, 0.1, 1.8)
	_bk_climb = _spin(v, "Max climb", 0, 5, 0.1, 0.5)
	_bk_slope = _spin(v, "Max slope (deg)", 0, 85, 1, 45)
	v.add_child(_btn("Bake navigation region", "_on_bake_nav", "Adds Navigation + NavigationMeshInstance under the terrain and bakes it. Big terrains need a larger cell size."))
	v.add_child(_btn("Remove baked collision / navigation", "_on_clear_baked", ""))
	return v

func _build_texture_tab() -> Control:
	var v = VBoxContainer.new()
	v.name = "Textures"
	v.add_child(_wrap("Pick a layer, choose the Texture tool and paint."))
	_layer_group = ButtonGroup.new()
	for i in range(TerrainScript.LAYERS):
		var box = VBoxContainer.new()
		v.add_child(box)
		_layer_boxes.append(box)
		_section(box, "Layer %d" % (i + 1))
		var h = HBoxContainer.new()
		box.add_child(h)
		var rb = Button.new()
		rb.text = "Paint"
		rb.toggle_mode = true
		rb.group = _layer_group
		rb.pressed = (i == 0)
		rb.hint_tooltip = "Make this the layer the Texture tool paints"
		rb.connect("pressed", self, "_on_layer_selected", [i])
		h.add_child(rb)
		_layer_paint_btns.append(rb)
		var tb = Button.new()
		tb.text = "Load"
		tb.rect_min_size = Vector2(64, 64)
		tb.expand_icon = true
		tb.hint_tooltip = "Choose a texture for this layer"
		tb.connect("pressed", self, "_on_layer_tex", [i])
		h.add_child(tb)
		_layer_tex_btns.append(tb)
		var cp = ColorPickerButton.new()
		cp.rect_min_size = Vector2(44, 0)
		cp.hint_tooltip = "Tint (also the colour when no texture is set)"
		cp.connect("color_changed", self, "_on_layer_color", [i])
		h.add_child(cp)
		_layer_colors.append(cp)
		var xb = Button.new()
		xb.text = "X"
		xb.hint_tooltip = "Remove the texture"
		xb.connect("pressed", self, "_clear_layer_tex", [i])
		h.add_child(xb)
		var tl = _spin(box, "Tile (m)", 0.25, 200, 0.25, 4)
		tl.connect("value_changed", self, "_on_layer_tile", [i])
		_layer_tiles.append(tl)
	v.add_child(HSeparator.new())
	_add_tex_btn = _btn("Add textures...", "_on_add_textures", "Pick one or more images: each one becomes a new texture layer (up to %d layers)" % TerrainScript.LAYERS)
	v.add_child(_add_tex_btn)
	_layers_lbl = _lbl("")
	v.add_child(_layers_lbl)
	v.add_child(_btn("Fill terrain with selected layer", "_on_fill_layer"))
	return v

func _build_veg_tab() -> Control:
	var v = VBoxContainer.new()
	v.name = "Vegetation"
	v.add_child(_wrap("Grass layers sit on the terrain. Use Grass + / Grass - to paint."))
	var h = HBoxContainer.new()
	v.add_child(h)
	_grass_opt = OptionButton.new()
	_grass_opt.size_flags_horizontal = SIZE_EXPAND_FILL
	_grass_opt.connect("item_selected", self, "_on_grass_selected")
	h.add_child(_grass_opt)
	h.add_child(_btn("Add", "_on_add_grass", "Add a grass layer to this terrain"))
	h.add_child(_btn("Remove", "_on_remove_grass", "Delete the selected layer. Not undoable."))
	_slider_row(v, "Paint density", "grass_density", 0.05, 1.0, 0.05, grass_density)
	_section(v, "Selected layer")
	var ph = HBoxContainer.new()
	v.add_child(ph)
	var pl = _lbl("Quality")
	pl.rect_min_size = Vector2(96, 0)
	ph.add_child(pl)
	_grass_preset = OptionButton.new()
	_grass_preset.size_flags_horizontal = SIZE_EXPAND_FILL
	for n in ["Low", "Medium", "High", "Ultra"]:
		_grass_preset.add_item(n)
	_grass_preset.select(2)
	_grass_preset.connect("item_selected", self, "_on_grass_preset")
	ph.add_child(_grass_preset)
	_slider_row(v, "Density", "g:density", 0.5, 100.0, 0.5, 6.0)
	_slider_row(v, "Density scale", "g:global_density_scale", 0.05, 5.0, 0.05, 1.0)
	_slider_row(v, "Max grass (M)", "g:max_instances_m", 1.0, 30.0, 1.0, 4.0)
	_slider_row(v, "Blade height", "g:blade_height", 0.05, 3.0, 0.05, 0.6)
	_slider_row(v, "Blade width", "g:blade_width", 0.01, 0.3, 0.01, 0.05)
	_slider_row(v, "Wind", "g:wind_strength", 0.0, 2.0, 0.05, 0.35)
	_slider_row(v, "View distance", "g:view_distance", 20.0, 400.0, 5.0, 120.0)
	_slider_row(v, "Max slope", "g:max_slope_deg", 0.0, 90.0, 1.0, 50.0)
	var ch = HBoxContainer.new()
	v.add_child(ch)
	var cl1 = _lbl("Base colour")
	cl1.rect_min_size = Vector2(96, 0)
	ch.add_child(cl1)
	_grass_col_base = ColorPickerButton.new()
	_grass_col_base.size_flags_horizontal = SIZE_EXPAND_FILL
	_grass_col_base.connect("color_changed", self, "_on_grass_color", ["color_base"])
	ch.add_child(_grass_col_base)
	var ch2 = HBoxContainer.new()
	v.add_child(ch2)
	var cl2 = _lbl("Tip colour")
	cl2.rect_min_size = Vector2(96, 0)
	ch2.add_child(cl2)
	_grass_col_tip = ColorPickerButton.new()
	_grass_col_tip.size_flags_horizontal = SIZE_EXPAND_FILL
	_grass_col_tip.connect("color_changed", self, "_on_grass_color", ["color_tip"])
	ch2.add_child(_grass_col_tip)
	v.add_child(_btn("Reset colours to default", "_on_reset_grass_colors", "Base / tip colour, colour variation, translucency colour, brightness and saturation of the selected layer go back to the normal grass look"))
	v.add_child(_btn("Clear all grass in this layer", "_on_clear_grass"))
	v.add_child(_wrap("More options (collision, wind direction, mesh mode...) are in the Inspector when you select the Grass node."))
	return v

func _build_dialogs() -> void:
	_ctx_menu = PopupMenu.new()
	_ctx_menu.add_item("Add Door", 0)
	_ctx_menu.add_item("Add Window", 1)
	_ctx_menu.add_item("Add Ceiling", 2)
	_ctx_menu.connect("id_pressed", self, "_on_ctx_menu")
	add_child(_ctx_menu)
	_new_dlg = ConfirmationDialog.new()
	_new_dlg.window_title = "New Terrain"
	_new_dlg.connect("confirmed", self, "_create_terrain")
	var v = VBoxContainer.new()
	_new_dlg.add_child(v)
	var nh = HBoxContainer.new()
	v.add_child(nh)
	var nl = _lbl("Name")
	nl.rect_min_size = Vector2(100, 0)
	nh.add_child(nl)
	_nd_name = LineEdit.new()
	_nd_name.text = "Terrain"
	_nd_name.size_flags_horizontal = SIZE_EXPAND_FILL
	nh.add_child(_nd_name)
	_nd_x = _spin(v, "Size X (m)", 4, 4000, 1, 128)
	_nd_z = _spin(v, "Size Z (m)", 4, 4000, 1, 128)
	_nd_h = _spin(v, "Max height (m)", 1, 600, 1, 40)
	var rh = HBoxContainer.new()
	v.add_child(rh)
	var rl = _lbl("Resolution")
	rl.rect_min_size = Vector2(100, 0)
	rh.add_child(rl)
	_nd_res = OptionButton.new()
	_nd_res.size_flags_horizontal = SIZE_EXPAND_FILL
	for r in RES_OPTIONS:
		_nd_res.add_item("%d x %d" % [r, r])
	_nd_res.select(1)
	rh.add_child(_nd_res)
	_nd_noise = CheckBox.new()
	_nd_noise.text = "Start with hills (noise)"
	_nd_noise.pressed = true
	v.add_child(_nd_noise)
	add_child(_new_dlg)

	_tex_dlg = EditorFileDialog.new()
	_tex_dlg.mode = EditorFileDialog.MODE_OPEN_FILE
	_tex_dlg.access = EditorFileDialog.ACCESS_RESOURCES
	for f in ["*.png ; PNG", "*.jpg,*.jpeg ; JPEG", "*.webp ; WebP", "*.tga ; TGA", "*.exr ; EXR"]:
		_tex_dlg.add_filter(f)
	_tex_dlg.connect("file_selected", self, "_on_tex_chosen")
	add_child(_tex_dlg)

	_multi_dlg = EditorFileDialog.new()
	_multi_dlg.mode = EditorFileDialog.MODE_OPEN_FILES
	_multi_dlg.access = EditorFileDialog.ACCESS_RESOURCES
	for f3 in ["*.png ; PNG", "*.jpg,*.jpeg ; JPEG", "*.webp ; WebP", "*.tga ; TGA", "*.exr ; EXR"]:
		_multi_dlg.add_filter(f3)
	_multi_dlg.connect("files_selected", self, "_on_textures_chosen")
	add_child(_multi_dlg)

	_hm_dlg = EditorFileDialog.new()
	_hm_dlg.mode = EditorFileDialog.MODE_OPEN_FILE
	_hm_dlg.access = EditorFileDialog.ACCESS_RESOURCES
	for f2 in ["*.png ; PNG", "*.jpg,*.jpeg ; JPEG", "*.exr ; EXR", "*.tga ; TGA", "*.bmp ; BMP"]:
		_hm_dlg.add_filter(f2)
	_hm_dlg.connect("file_selected", self, "_on_hm_chosen")
	add_child(_hm_dlg)

# ------------------------------------------------------------------ plugin hooks

func _apply_icons() -> void:
	var base: Control = plugin.get_editor_interface().get_base_control()
	for e in _icon_targets:
		var b: Button = e[0]
		for n in e[1]:
			if base.has_icon(n, "EditorIcons"):
				b.icon = base.get_icon(n, "EditorIcons")
				b.text = ""
				break

func setup() -> void:
	call_deferred("_apply_icons")
	var hs = load("res://addons/LevelBuilder/blockout/blockout_host.gd")
	if hs != null and hs.can_instance():
		host = hs.new(plugin, self)
	if host != null and host.toolbar != null:
		_block_bar.add_child(host.toolbar)
		Resize = load("res://addons/LevelBuilder/blockout/scripts/core/csg_resize.gd")
	else:
		host = null
		_block_bar.add_child(_lbl("  Blockout is unavailable: close and reopen the project so Godot registers the new script classes (see the Output panel for errors)."))

func cleanup() -> void:
	_set_preview_all(false)
	_masks.clear()
	if host != null:
		host.teardown()
		host = null

func set_active(on: bool) -> void:
	active = on
	set_process(true)     # always on: edits made in the 3D tab must reach RTGI listeners too
	set_process_input(on)
	vp.render_target_update_mode = Viewport.UPDATE_ALWAYS if on else Viewport.UPDATE_DISABLED
	if on:
		_bind_world()
		_refresh_terrains()
		_sync_environment(true)
	else:
		_end_stroke()
		_look = false
		_pan = false
		_set_preview_all(false)
		for t in terrains:
			if is_instance_valid(t):
				t.hide_brush()

func on_scene_changed() -> void:
	_masks.clear()
	terrain = null
	if active:
		_bind_world()
		_refresh_terrains()

func save_all() -> void:
	var root = _root()
	_refresh_list_only()
	for t in terrains:
		if is_instance_valid(t):
			t.save_data()
			for g in t.get_grass_layers():
				var id = g.get_instance_id()
				if _masks.has(id) and _masks[id].has_map():
					_masks[id].save_res(g, root)

func _root():
	return plugin.get_editor_interface().get_edited_scene_root()

func _bind_world() -> void:
	var root = _root()
	if root != null and root is Spatial:
		vp.world = root.get_world()
	_update_msg()
	_sync_environment(true)

func _update_msg() -> void:
	var r = _root()
	if r == null or not (r is Spatial):
		_msg_label.text = "Open or create a 3D scene (a Spatial root) to use Level Builder."
	elif terrain == null and mode != Mode.BLOCKOUT:
		_msg_label.text = "No terrain in this scene yet.\nClick New Terrain to create one."
	else:
		_msg_label.text = ""

# ------------------------------------------------------------------ modes

func _apply_mode_visibility() -> void:
	_tools_terrain.visible = mode == Mode.TERRAIN
	_tools_tex.visible = mode == Mode.TEXTURE
	_tex_panel.visible = mode == Mode.TEXTURE
	_tools_veg.visible = mode == Mode.VEGETATION
	_block_bar.visible = mode == Mode.BLOCKOUT
	_brush_box.visible = mode != Mode.BLOCKOUT
	_terrain_tabs.visible = mode == Mode.TERRAIN
	_veg_panel.visible = mode == Mode.VEGETATION
	_block_panel.visible = mode == Mode.BLOCKOUT

func _on_mode_selected(i: int) -> void:
	_set_mode(i)

func _set_mode(m: int) -> void:
	_end_stroke()
	if not _rs_drag.empty() and Resize != null:
		Resize.cancel(_rs_drag)
	_rs_drag = {}
	_rs_hover = {}
	if host != null:
		host.set_draw_mode(-1)
	mode = m
	tool_id = T.NAV
	if m == Mode.TERRAIN:
		_view_btns[0].pressed = true
	elif m == Mode.TEXTURE:
		_view_btns[1].pressed = true
	elif m == Mode.VEGETATION:
		_view_btns[2].pressed = true
	if _mode_opt.selected != m:
		_mode_opt.select(m)
	_apply_mode_visibility()
	_update_msg()
	if terrain != null:
		terrain.hide_brush()
	update_blockout_overlay()

func update_blockout_overlay() -> void:
	if _overlay != null:
		_overlay.update()

func _draw_overlay() -> void:
	if mode != Mode.BLOCKOUT or host == null or cam == null:
		return
	var text := ""
	if host.draw_tool.active:
		host.draw_tool.draw(_overlay, cam)
		text = host.draw_tool.status()
	elif Resize != null:
		Resize.draw_handles(_overlay, cam, _resize_targets(), _rs_hover, _rs_drag)
		if not _rs_drag.empty():
			text = _rs_text
	if host.message != "" and OS.get_ticks_msec() < host.message_until:
		text = host.message
	if text != "":
		var font: Font = _overlay.get_font("font", "Label")
		var sz: Vector2 = font.get_string_size(text) + Vector2(16, 10)
		var pos := Vector2((_overlay.rect_size.x - sz.x) * 0.5, 8)
		_overlay.draw_rect(Rect2(pos, sz), Color(0.1, 0.11, 0.14, 0.92))
		_overlay.draw_string(font, pos + Vector2(8, font.get_ascent() + 5), text, Color(0.93, 0.94, 0.97))

func _set_preview_all(on: bool) -> void:
	for t in terrains:
		if is_instance_valid(t):
			t.set_preview(on and _fake_sun)

func _mark_dirty() -> void:
	var ei = plugin.get_editor_interface()
	if ei.has_method("mark_scene_as_unsaved"):
		ei.mark_scene_as_unsaved()

# ------------------------------------------------------------------ terrain list

func _collect(n: Node) -> void:
	if n.has_method("is_level_terrain"):
		terrains.append(n)
	for c in n.get_children():
		_collect(c)

func _refresh_list_only() -> void:
	terrains.clear()
	var root = _root()
	if root != null:
		_collect(root)

# A scene holds ONE terrain: the first LevelTerrain found is the one that is edited.
func _refresh_terrains(select = null) -> void:
	_refresh_list_only()
	if not terrains.empty():
		var t = terrains[0]
		_set_terrain(t, select != null or terrain == null)
		if terrains.size() > 1:
			push_warning("Level Builder: a scene holds one terrain, only '%s' is edited (others are ignored)." % str(t.name))
	else:
		terrain = null
	_new_btn.disabled = not terrains.empty()
	_update_msg()
	_set_preview_all(active)

func _set_terrain(t, frame: bool) -> void:
	var changed = t != terrain
	terrain = t
	terrain.prepare_edit()
	_update_msg()
	_sync_terrain_ui()
	_refresh_grass_list()
	if changed and frame:
		_frame()

func _on_refresh() -> void:
	_bind_world()
	_refresh_terrains()

func _sync_terrain_ui() -> void:
	if terrain == null:
		return
	_syncing = true
	_size_x.value = terrain.size.x
	_size_z.value = terrain.size.y
	_hscale.value = terrain.height_scale
	var r = terrain.height_img.get_width() if terrain.height_img != null else 129
	var ri = RES_OPTIONS.find(r)
	_res_opt.select(ri if ri >= 0 else 1)
	for i in range(TerrainScript.LAYERS):
		_layer_colors[i].color = terrain.layer_color[i]
		_layer_tiles[i].value = terrain.layer_tile[i]
		_update_layer_button(i)
	_syncing = false
	_update_layer_visibility()

func _update_layer_button(i: int) -> void:
	var tb: Button = _layer_tex_btns[i]
	var tex = terrain.layer_tex[i]
	tb.icon = tex
	tb.text = "" if tex != null else "Load"

# ------------------------------------------------------------------ creating terrain

func _on_new_terrain() -> void:
	var root = _root()
	if root == null or not (root is Spatial):
		_msg_label.text = "Open or create a 3D scene (a Spatial root) first."
		return
	_refresh_list_only()
	if not terrains.empty():
		status.text = "This scene already has a terrain (one terrain per scene)."
		return
	_new_dlg.popup_centered(Vector2(380, 280))

func _create_terrain() -> void:
	var root = _root()
	if root == null or not (root is Spatial):
		return
	_refresh_list_only()
	if not terrains.empty():
		return
	var t = TerrainScript.new()
	t.name = _nd_name.text.strip_edges() if _nd_name.text.strip_edges() != "" else "Terrain"
	t.size = Vector2(_nd_x.value, _nd_z.value)
	t.height_scale = _nd_h.value
	t.create_flat(RES_OPTIONS[_nd_res.selected], 0.3)
	t.create_splat(512)
	if _nd_noise.pressed:
		t.generate_noise(randi() % 9999, 4.0, 0.22, 0.3)
	var ur = plugin.get_undo_redo()
	ur.create_action("Add terrain")
	ur.add_do_method(root, "add_child", t)
	ur.add_do_method(t, "set_owner", root)
	ur.add_do_reference(t)
	ur.add_undo_method(root, "remove_child", t)
	ur.commit_action()
	t.save_data()
	_refresh_terrains(t)
	_bind_world()

# ------------------------------------------------------------------ camera

func _frame() -> void:
	if terrain == null or not is_instance_valid(terrain):
		yaw = 0.0
		pitch = -0.45
		cam_pos = Vector3(0, 14, 28)
		cam_speed = 10.0
		_apply_cam()
		return
	var m = max(terrain.size.x, terrain.size.y)
	var center = terrain.global_transform.origin + Vector3(0, terrain.height_scale * 0.3, 0)
	yaw = 0.0
	pitch = -0.5
	cam_pos = center + Vector3(0, terrain.height_scale * 0.8 + m * 0.35, m * 0.65)
	cam_speed = max(10.0, m * 0.25)
	_apply_cam()

func _on_frame() -> void:
	_frame()

# Orbit pivot: the surface under the cursor when there is one, else a point in front of the camera.
func _begin_orbit(pos: Vector2) -> void:
	var fwd: Vector3 = -cam.global_transform.basis.z
	_orbit_dist = 25.0
	var hit = LbBlockoutRaycast.cast(cam, pos, [], false, 0.0) if host != null else null
	if hit != null and hit.is_valid():
		_orbit_dist = clamp(hit.distance, 2.0, 400.0)
	elif terrain != null and is_instance_valid(terrain) and terrain.height_img != null:
		var t = terrain.raycast(cam.project_ray_origin(pos), cam.project_ray_normal(pos))
		if t != null:
			_orbit_dist = clamp(cam_pos.distance_to(terrain.global_transform.xform(t)), 2.0, 400.0)
	_orbit_pivot = cam_pos + fwd * _orbit_dist

func _apply_cam() -> void:
	cam.transform = Transform(Basis(Vector3(pitch, yaw, 0)), cam_pos)

func _move_camera(delta: float) -> void:
	if not _look:
		return
	var b = cam.transform.basis
	var dir = Vector3()
	if Input.is_key_pressed(KEY_W):
		dir -= b.z
	if Input.is_key_pressed(KEY_S):
		dir += b.z
	if Input.is_key_pressed(KEY_A):
		dir -= b.x
	if Input.is_key_pressed(KEY_D):
		dir += b.x
	if Input.is_key_pressed(KEY_E):
		dir += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		dir -= Vector3.UP
	if dir != Vector3.ZERO:
		var boost = 3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		cam_pos += dir.normalized() * cam_speed * boost * delta
		_apply_cam()

# ------------------------------------------------------------------ viewport input

# Tells GI / RTGI nodes that the scene geometry (CSG, terrain...) changed. Any node in the group
# "level_terrain_listeners" with an `on_level_geometry_changed()` method is called shortly after every edit
# (CSG rebuilds its mesh a frame later, hence the small delay).
func _poll_geometry_changes(delta: float) -> void:
	var ur = plugin.get_undo_redo() if plugin != null else null
	if ur != null and ur.has_method("get_version"):
		var v = ur.get_version()
		if v != _ur_version:
			_ur_version = v
			_gi_notify = 0.3
	if _gi_notify > 0.0:
		_gi_notify -= delta
		if _gi_notify <= 0.0:
			get_tree().call_group(TerrainScript.LISTENER_GROUP, "on_level_geometry_changed")

func _resize_targets() -> Array:
	var out := []
	if host == null or Resize == null:
		return out
	for n in plugin.get_editor_interface().get_selection().get_selected_nodes():
		if Resize.resizable(n):
			out.append(n)
			if out.size() >= 8:
				break
	return out

func _blockout_input(ev: InputEvent) -> bool:
	if host == null:
		return false
	if ev is InputEventMouseMotion or ev is InputEventMouseButton:
		bo_mouse = ev.position
		bo_has_mouse = true
	var tool_on: bool = host.draw_tool.active
	# ---- resize handles
	if Resize != null and not tool_on:
		if ev is InputEventMouseMotion:
			if not _rs_drag.empty():
				var both: bool = resize_both or ev.shift or ev.control
				var sz: float = Resize.drag(_rs_drag, cam, ev.position, both)
				var ax: String = ["X", "Y", "Z"][_rs_drag["axis"]]
				_rs_text = "Resize %s: %.2f m   (%s)" % [ax, sz, "both sides" if both else "one side, Shift / Ctrl = both sides"]
				_mark_dirty()
				return true
			_rs_hover = Resize.handle_at(_resize_targets(), cam, ev.position)
		elif ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT and not (ev.alt or ev.meta):
			if ev.pressed:
				var h: Dictionary = Resize.handle_at(_resize_targets(), cam, ev.position)
				if not h.empty():
					_rs_drag = Resize.begin(h, cam, ev.position)
					_rs_text = ""
					return true
			elif not _rs_drag.empty():
				Resize.commit(_rs_drag)
				_rs_drag = {}
				_rs_hover = {}
				return true
	if ev is InputEventMouseButton and ev.button_index == BUTTON_LEFT:
		if ev.alt or ev.control or ev.meta:
			return false
		if host.draw_tool.active:
			host.draw_tool.handle_input(cam, ev)
		elif ev.pressed:
			_bo_press = ev.position
		elif ev.position.distance_to(_bo_press) < 5.0:
			_bo_click_select(ev.position)
		return true
	if ev is InputEventMouseMotion and host.draw_tool.active:
		host.draw_tool.handle_input(cam, ev)
	return false

# ------------------------------------------------------------------ right-click menu on rooms

func _rmb_down(pos: Vector2) -> void:
	_rmb_press = pos
	_rmb_cam = cam_pos
	_rmb_yaw = yaw
	_rmb_pitch = pitch

# A right click that did not move the mouse or the camera (not a fly / look gesture).
func _rmb_up(pos: Vector2) -> void:
	if host == null or Resize == null or host.draw_tool.active or not _rs_drag.empty():
		return
	if pos.distance_to(_rmb_press) > 4.0 or cam_pos.distance_to(_rmb_cam) > 0.01 or abs(yaw - _rmb_yaw) > 0.001 or abs(pitch - _rmb_pitch) > 0.001:
		return
	var hit = LbBlockoutRaycast.cast(cam, pos, [], false, 0.0)
	if not hit.is_valid() or hit.collider == null:
		return
	var room = Resize.room_at(hit.collider, hit.position)
	if room == null:
		return
	_ctx_room = room
	_ctx_hit_pos = hit.position
	_ctx_hit_normal = hit.normal
	host._select(room)
	_ctx_menu.rect_size = Vector2.ZERO
	var at: Vector2 = get_global_mouse_position()
	_ctx_menu.popup(Rect2(at, _ctx_menu.get_combined_minimum_size()))

func _on_ctx_menu(id: int) -> void:
	if _ctx_room == null or not is_instance_valid(_ctx_room) or Resize == null:
		return
	var err := ""
	match id:
		0:
			err = Resize.add_opening(_ctx_room, "Door", _ctx_hit_pos, _ctx_hit_normal)
		1:
			err = Resize.add_opening(_ctx_room, "Window", _ctx_hit_pos, _ctx_hit_normal)
		2:
			err = Resize.add_ceiling(_ctx_room)
	if err != "":
		host.notify(err)
	else:
		_mark_dirty()

func _bo_click_select(pos: Vector2) -> void:
	host.click_select(cam, pos)

func _input(ev: InputEvent) -> void:
	if active and mode == Mode.BLOCKOUT and not _rs_drag.empty() and ev is InputEventKey and ev.pressed and not ev.echo and ev.scancode == KEY_ESCAPE:
		Resize.cancel(_rs_drag)
		_rs_drag = {}
		get_tree().set_input_as_handled()
		return
	if not active or mode != Mode.BLOCKOUT or host == null or not host.draw_tool.active:
		return
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.scancode == KEY_ESCAPE:
		if vpc.get_global_rect().has_point(get_global_mouse_position()):
			host.draw_tool.handle_input(cam, ev)
			get_tree().set_input_as_handled()

func _on_vp_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and plugin != null:
		plugin.note_viewport_click()      # lets the plugin keep this tab open if the editor tries to jump to 3D
	if mode == Mode.BLOCKOUT and not _look and not _pan and _blockout_input(ev):
		return
	if ev is InputEventMouseButton:
		match ev.button_index:
			BUTTON_RIGHT:
				if mode == Mode.BLOCKOUT:
					if ev.pressed:
						_rmb_down(ev.position)
					else:
						_rmb_up(ev.position)
				_look = ev.pressed
			BUTTON_MIDDLE:
				_pan = ev.pressed
				if ev.pressed:
					_orbit = not ev.shift
					if _orbit:
						_begin_orbit(ev.position)
			BUTTON_LEFT:
				if ev.pressed:
					_begin_stroke()
				else:
					_end_stroke()
			BUTTON_WHEEL_UP:
				if ev.pressed:
					_wheel(1.0, ev.shift)
			BUTTON_WHEEL_DOWN:
				if ev.pressed:
					_wheel(-1.0, ev.shift)
	elif ev is InputEventMouseMotion:
		if _look:
			yaw -= ev.relative.x * 0.004
			pitch = clamp(pitch - ev.relative.y * 0.004, -1.55, 1.55)
			_apply_cam()
		elif _pan and _orbit:
			yaw -= ev.relative.x * 0.005
			pitch = clamp(pitch - ev.relative.y * 0.005, -1.55, 1.55)
			var fwd: Vector3 = -Basis(Vector3(pitch, yaw, 0)).z
			cam_pos = _orbit_pivot - fwd * _orbit_dist
			_apply_cam()
		elif _pan:
			var b = cam.transform.basis
			var k = max(0.02, cam_speed * 0.004)
			cam_pos += (-b.x * ev.relative.x + b.y * ev.relative.y) * k
			_apply_cam()

func _wheel(dir: float, shift: bool) -> void:
	if shift:
		var v = clamp(radius + dir * max(0.5, radius * 0.1), 0.5, 80.0)
		_set_slider("radius", v)
		radius = v
	else:
		cam_pos += -cam.transform.basis.z * dir * max(1.0, cam_speed * 0.25)
		_apply_cam()

func _pick():
	if terrain == null or not is_instance_valid(terrain) or terrain.height_img == null:
		return null
	var mp = vpc.get_local_mouse_position()
	return terrain.raycast(cam.project_ray_origin(mp), cam.project_ray_normal(mp))

# ------------------------------------------------------------------ strokes

func _on_tool(id: int) -> void:
	_end_stroke()
	tool_id = id

func _active_grass(create: bool):
	if terrain == null:
		return null
	var layers = terrain.get_grass_layers()
	if layers.empty():
		if not create:
			return null
		var g = terrain.add_grass_layer(_root())
		_refresh_grass_list()
		return g
	var i = clamp(_grass_opt.selected, 0, layers.size() - 1)
	return layers[i]

func _mask_for(g):
	var id = g.get_instance_id()
	if not _masks.has(id):
		var m = Mask.new()
		m.attach(g)
		_masks[id] = m
	var mask = _masks[id]
	if not mask.has_map():
		var a: Vector2 = g.get("area_size")
		var res = int(clamp(nearest_po2(int(max(a.x, a.y) / 0.15)), 256, 2048))
		mask.create(g, res, 0.0)
		mask.apply_to(g)
	return mask

func _begin_stroke() -> void:
	if tool_id == T.NAV or terrain == null or _look or _pan or painting:
		return
	var hit = _pick()
	if hit == null:
		return
	_kind = ""
	match tool_id:
		T.RAISE, T.LOWER, T.SMOOTH, T.FLATTEN, T.RESTORE:
			_kind = "height"
			_before = terrain.height_img.get_data()
			if tool_id == T.FLATTEN:
				_flatten_target = terrain.height_at_local(hit.x, hit.z) / terrain.height_scale
		T.TEXTURE:
			_kind = "splat"
			_before = terrain.splat_snapshot()
		T.GRASS, T.GRASS_ERASE:
			var g = _active_grass(true)
			if g == null:
				return
			_stroke_grass = g
			_stroke_mask = _mask_for(g)
			_kind = "grass"
			_before = _stroke_mask.snapshot()
	if _kind == "":
		return
	painting = true
	_last_hit = null

func _end_stroke() -> void:
	if not painting:
		return
	painting = false
	_last_hit = null
	var ur = plugin.get_undo_redo()
	var root = _root()
	match _kind:
		"height":
			var after = terrain.height_img.get_data()
			ur.create_action("Sculpt terrain")
			ur.add_do_method(self, "_restore_height", terrain, after)
			ur.add_undo_method(self, "_restore_height", terrain, _before)
			ur.commit_action()
			terrain.bake_mesh()
			if _bk_auto != null and _bk_auto.pressed and terrain.has_baked_collision():
				terrain.bake_collision(_root())
			terrain.save_data()
		"splat":
			var after2 = terrain.splat_snapshot()
			ur.create_action("Paint terrain texture")
			ur.add_do_method(self, "_restore_splat", terrain, after2)
			ur.add_undo_method(self, "_restore_splat", terrain, _before)
			ur.commit_action()
			terrain.save_data()
		"grass":
			if _stroke_grass != null and is_instance_valid(_stroke_grass):
				var after3 = _stroke_mask.snapshot()
				ur.create_action("Paint grass")
				ur.add_do_method(self, "_restore_mask", _stroke_grass, after3)
				ur.add_undo_method(self, "_restore_mask", _stroke_grass, _before)
				ur.commit_action()
				_stroke_mask.save_res(_stroke_grass, root)
	_kind = ""
	_stroke_grass = null
	_stroke_mask = null
	_mark_dirty()

func _restore_height(t, bytes) -> void:
	if t == null or not is_instance_valid(t):
		return
	t.restore_height(bytes)
	t.rebuild_grass()

func _restore_splat(t, bytes) -> void:
	if t == null or not is_instance_valid(t):
		return
	t.restore_splat(bytes)

func _restore_mask(g, bytes) -> void:
	if g == null or not is_instance_valid(g):
		return
	var m = _mask_for(g)
	m.restore(bytes)
	m.apply_to(g)
	g.rebuild()

func _tool_color() -> Color:
	var inv = Input.is_key_pressed(KEY_SHIFT)
	match tool_id:
		T.RAISE:
			return Color(1.0, 0.4, 0.3, 0.9) if inv else Color(0.4, 1.0, 0.3, 0.9)
		T.LOWER:
			return Color(0.4, 1.0, 0.3, 0.9) if inv else Color(1.0, 0.4, 0.3, 0.9)
		T.SMOOTH, T.FLATTEN:
			return Color(0.4, 0.8, 1.0, 0.9)
		T.RESTORE:
			return Color(0.8, 0.5, 1.0, 0.9)
		T.TEXTURE:
			return Color(1.0, 0.85, 0.3, 0.9)
		T.GRASS:
			return Color(1.0, 0.4, 0.3, 0.9) if inv else Color(0.55, 1.0, 0.25, 0.9)
		T.GRASS_ERASE:
			return Color(1.0, 0.4, 0.3, 0.9)
	return Color(1, 1, 1, 0.9)

func _dab(p: Vector3, k: float) -> void:
	var c = Vector2(p.x, p.z)
	var inv = Input.is_key_pressed(KEY_SHIFT)
	match tool_id:
		T.RAISE:
			var s = -1.0 if inv else 1.0
			terrain.dab_height(TerrainScript.H_RAISE, c, radius, hardness, s * strength * HEIGHT_RATE * k / terrain.height_scale)
		T.LOWER:
			var s2 = 1.0 if inv else -1.0
			terrain.dab_height(TerrainScript.H_RAISE, c, radius, hardness, s2 * strength * HEIGHT_RATE * k / terrain.height_scale)
		T.SMOOTH:
			terrain.dab_height(TerrainScript.H_SMOOTH, c, radius, hardness, clamp(strength * 8.0 * k, 0.0, 1.0))
		T.FLATTEN:
			terrain.dab_height(TerrainScript.H_FLATTEN, c, radius, hardness, clamp(strength * 8.0 * k, 0.0, 1.0), _flatten_target)
		T.RESTORE:
			terrain.dab_height(TerrainScript.H_RESTORE, c, radius, hardness, clamp(strength * 8.0 * k, 0.0, 1.0))
		T.TEXTURE:
			terrain.dab_splat(layer_idx, c, radius, hardness, clamp(strength * 5.0 * k, 0.0, 1.0))
		T.GRASS, T.GRASS_ERASE:
			if _stroke_mask == null or _stroke_grass == null:
				return
			var erase = tool_id == T.GRASS_ERASE or inv
			var mode = Mask.ERASE if erase else Mask.PAINT
			_stroke_mask.brush(c, radius, hardness, grass_density, mode, clamp(strength * 6.0 * k, 0.0, 1.0), _stroke_grass.get("area_size"))
			_grass_needs = true

func _stroke_path(hit: Vector3, dt: float) -> void:
	var pts := [hit]
	if _last_hit != null:
		var dist = Vector2(hit.x - _last_hit.x, hit.z - _last_hit.z).length()
		var step = max(radius * 0.3, 0.25)
		var n = int(min(dist / step, 8.0))
		if n > 0:
			pts = []
			for i in range(1, n + 1):
				pts.append(_last_hit.linear_interpolate(hit, float(i) / n))
	var k = dt / pts.size()
	for p in pts:
		_dab(p, k)
	_last_hit = hit

# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	_poll_geometry_changes(delta)
	if not active:
		return
	_env_timer += delta
	if _env_timer > 1.0:
		_env_timer = 0.0
		_sync_environment()
	if terrain != null and (not is_instance_valid(terrain) or not terrain.is_inside_tree()):
		terrain = null
		_refresh_terrains()
	_move_camera(delta)
	var hit = null
	if terrain != null and mode != Mode.BLOCKOUT and not _look and not _pan:
		var inside = vpc.get_global_rect().has_point(get_global_mouse_position())
		if inside or painting:
			hit = _pick()
	if mode == Mode.BLOCKOUT:
		if host != null and host.draw_tool.active:
			status.text = host.draw_tool.status()
		else:
			status.text = "Blockout: pick Box / Room / Cut or Shapes, or click an object to select it. Drag the square handles to resize (Shift = both sides), right-click a room for Door / Window / Ceiling.   RMB+WASD fly, MMB orbit, Shift+MMB pan, wheel move"
		_overlay.update()
		if terrain != null:
			terrain.hide_brush()
	elif terrain != null:
		if hit != null and tool_id != T.NAV:
			terrain.set_brush(Vector2(hit.x, hit.z), radius, _tool_color())
		else:
			terrain.hide_brush()
		if hit != null:
			status.text = "%s   |   x %.1f  z %.1f  height %.1f m   |   RMB+WASD fly, MMB orbit, Shift+MMB pan, wheel move, Shift+wheel brush size" % [terrain.name, hit.x, hit.z, hit.y]
		else:
			status.text = "RMB+WASD fly (Q/E down/up, Shift faster), MMB orbit, Shift+MMB pan, wheel move, Shift+wheel brush size. LMB paints, Shift inverts."
	if painting and hit != null:
		_stroke_path(hit, min(delta, 0.05))
		if _kind == "grass" and _stroke_mask != null and _stroke_grass != null:
			_stroke_mask.apply_to(_stroke_grass)
	if terrain != null:
		terrain.flush()
	if painting and _kind == "grass" and _grass_needs and _stroke_grass != null:
		_gtimer += delta
		if _gtimer > 0.2:
			_gtimer = 0.0
			_grass_needs = false
			_stroke_grass.rebuild()
	if painting and _kind == "height":
		_gtimer += delta
		if _gtimer > 0.4:
			_gtimer = 0.0
			terrain.rebuild_grass()
			terrain.bake_mesh_live()

# ------------------------------------------------------------------ terrain tab callbacks

func _on_slider(v: float, key: String) -> void:
	_sliders[key][1].text = _fmt(v)
	if _syncing:
		return
	match key:
		"radius":
			radius = v
		"strength":
			strength = v
		"hardness":
			hardness = v
		"grass_density":
			grass_density = v
		_:
			if key.begins_with("g:"):
				var g = _active_grass(false)
				if g != null:
					if key == "g:max_instances_m":
						g.set("max_instances", int(v * 1000000.0))
					else:
						g.set(key.substr(2), v)
					_mark_dirty()

func _on_apply_terrain() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	var new_res = RES_OPTIONS[_res_opt.selected]
	if new_res != terrain.height_img.get_width():
		terrain.resize_heights(new_res)
	terrain.size = Vector2(_size_x.value, _size_z.value)
	terrain.height_scale = _hscale.value
	terrain.relink_all()
	terrain.save_data()
	_mark_dirty()
	_frame()

# before/after bytes for operations that change the whole heightmap
func _height_op(label: String, kind: String) -> void:
	var ur = plugin.get_undo_redo()
	var after = terrain.height_img.get_data() if kind == "height" else terrain.splat_snapshot()
	ur.create_action(label)
	ur.add_do_method(self, "_restore_height" if kind == "height" else "_restore_splat", terrain, after)
	ur.add_undo_method(self, "_restore_height" if kind == "height" else "_restore_splat", terrain, _before)
	ur.commit_action()
	terrain.save_data()
	_mark_dirty()

func _on_bake_collision() -> void:
	if terrain == null:
		return
	if terrain.bake_collision(_root()):
		_mark_dirty()
		status.text = "Collision baked (TerrainCollision node under %s)." % terrain.name

func _on_bake_nav() -> void:
	if terrain == null:
		return
	status.text = "Baking navigation..."
	var n = terrain.bake_navigation(_root(), _bk_cell.value, _bk_radius.value, _bk_height.value, _bk_climb.value, _bk_slope.value)
	_mark_dirty()
	if n > 0:
		status.text = "Navigation baked: %d polygons (TerrainNavigation node under %s)." % [n, terrain.name]
	else:
		status.text = "Navigation bake produced no polygons: try a larger cell size, smaller agent radius or a higher max slope."

func _on_clear_baked() -> void:
	if terrain == null:
		return
	terrain.clear_baked()
	_mark_dirty()
	status.text = "Removed baked collision / navigation."

func _on_noise() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	_before = terrain.height_img.get_data()
	terrain.generate_noise(int(_n_seed.value), _n_feat.value, _n_amp.value, _n_base.value)
	_height_op("Generate terrain noise", "height")

func _on_flat() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	_before = terrain.height_img.get_data()
	terrain.fill_height(_n_base.value)
	_height_op("Flatten terrain", "height")

func _on_import_hm() -> void:
	if terrain != null:
		_hm_dlg.popup_centered_ratio(0.6)

func _on_hm_chosen(path: String) -> void:
	if terrain == null:
		return
	var im = Image.new()
	if im.load(path) != OK:
		_msg_label.text = "Could not load " + path
		return
	terrain.prepare_edit()
	_before = terrain.height_img.get_data()
	terrain.import_heightmap(im)
	_height_op("Import heightmap", "height")

# ------------------------------------------------------------------ texture tab callbacks

func _on_layer_selected(i: int) -> void:
	layer_idx = i

# Only the layers the terrain uses are shown; "Add textures..." brings in more (up to TerrainScript.LAYERS).
func _update_layer_visibility() -> void:
	var n = terrain.layer_count if terrain != null else TerrainScript.MIN_LAYERS
	for i in range(_layer_boxes.size()):
		_layer_boxes[i].visible = i < n
	_add_tex_btn.disabled = terrain == null or n >= TerrainScript.LAYERS
	_layers_lbl.text = "%d / %d texture layers" % [n, TerrainScript.LAYERS]
	if layer_idx >= n:
		layer_idx = 0
		_layer_paint_btns[0].pressed = true

func _on_add_textures() -> void:
	if terrain == null:
		return
	if terrain.layer_count >= TerrainScript.LAYERS:
		status.text = "All %d texture layers are in use." % TerrainScript.LAYERS
		return
	_multi_dlg.popup_centered_ratio(0.6)

func _on_textures_chosen(paths) -> void:
	if terrain == null:
		return
	var added := 0
	var skipped := 0
	var last := -1
	for p in paths:
		if terrain.layer_count >= TerrainScript.LAYERS:
			skipped += 1
			continue
		var tex = load(p)
		if not (tex is Texture):
			continue
		var i = terrain.layer_count
		terrain.set_layer_count(i + 1)
		terrain.set_layer(i, "texture", tex)
		terrain.set_layer(i, "color", Color(1, 1, 1))      # no tint on a freshly added texture
		last = i
		added += 1
	_sync_terrain_ui()
	if last >= 0:
		layer_idx = last
		_layer_paint_btns[last].pressed = true
	_mark_dirty()
	status.text = "Added %d texture layer(s)." % added
	if skipped > 0:
		status.text += " %d image(s) skipped: the maximum is %d layers." % [skipped, TerrainScript.LAYERS]

# ------------------------------------------------------------------ restore brush buttons

func _on_restore_all() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	if not terrain.has_restore_point():
		status.text = "No restore point to go back to."
		return
	_before = terrain.height_img.get_data()
	terrain.restore_all_to_base()
	_height_op("Restore terrain", "height")
	terrain.bake_mesh()
	terrain.rebuild_grass()
	status.text = "Terrain restored to the restore point."

func _on_set_restore_point() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	terrain.set_restore_point()
	terrain.save_data()
	_mark_dirty()
	status.text = "Restore point set to the current shape."

# ------------------------------------------------------------------ scene environment

func _on_env_toggled(on: bool) -> void:
	use_scene_env = on
	_sync_environment(true)

func _scene_has_light(n: Node) -> bool:
	if n is Light and n.is_visible_in_tree() and n.light_energy > 0.0:
		return true
	if n.has_method("is_level_terrain"):
		return false
	for c in n.get_children():
		if _scene_has_light(c):
			return true
	return false

# Show the scene's own sky / ambient / fog (its WorldEnvironment) and lights in this view. Without a WorldEnvironment the
# neutral sky colour is used. The editor-only fake sun on the terrain is only used while the scene has no light of its own.
func _sync_environment(force := false) -> void:
	if cam == null:
		return
	var world_env = null
	var lit := false
	var root = _root()
	if use_scene_env and root != null and root is Spatial:
		if vp.world != null:
			world_env = vp.world.environment
		lit = _scene_has_light(root)
	if world_env != null:
		cam.environment = world_env
	else:
		_default_env.ambient_light_energy = 0.4 if lit else 0.8
		cam.environment = _default_env
	var fake = not lit
	if force or fake != _fake_sun:
		_fake_sun = fake
		_set_preview_all(active)

func _on_layer_tex(i: int) -> void:
	if terrain == null:
		return
	_tex_target = i
	_tex_dlg.popup_centered_ratio(0.6)

func _on_tex_chosen(path: String) -> void:
	if terrain == null:
		return
	var tex = load(path)
	if tex is Texture:
		terrain.set_layer(_tex_target, "texture", tex)
		_update_layer_button(_tex_target)
		_mark_dirty()

func _clear_layer_tex(i: int) -> void:
	if terrain == null:
		return
	terrain.set_layer(i, "texture", null)
	_update_layer_button(i)
	_mark_dirty()

func _on_layer_color(c: Color, i: int) -> void:
	if terrain != null and not _syncing:
		terrain.set_layer(i, "color", c)
		_mark_dirty()

func _on_layer_tile(v: float, i: int) -> void:
	if terrain != null and not _syncing:
		terrain.set_layer(i, "tile_size", v)
		_mark_dirty()

func _on_fill_layer() -> void:
	if terrain == null:
		return
	terrain.prepare_edit()
	_before = terrain.splat_snapshot()
	terrain.fill_splat(layer_idx)
	_height_op("Fill terrain texture", "splat")

# ------------------------------------------------------------------ vegetation tab callbacks

func _refresh_grass_list() -> void:
	_grass_opt.clear()
	if terrain == null:
		return
	for g in terrain.get_grass_layers():
		_grass_opt.add_item(str(g.name))
	if _grass_opt.get_item_count() > 0:
		_grass_opt.select(0)
	_sync_grass_ui()

func _sync_grass_ui() -> void:
	var g = _active_grass(false)
	if g == null:
		return
	_syncing = true
	var mi = g.get("max_instances")
	if mi != null:
		_set_slider("g:max_instances_m", float(mi) / 1000000.0)
	for key in ["density", "global_density_scale", "blade_height", "blade_width", "wind_strength", "view_distance", "max_slope_deg"]:
		var v = g.get(key)
		if v != null:
			_set_slider("g:" + key, float(v))
	_grass_col_base.color = g.get("color_base")
	_grass_col_tip.color = g.get("color_tip")
	_grass_preset.select(clamp(int(g.get("global_preset")), 0, 3))
	_syncing = false

func _on_grass_selected(_i: int) -> void:
	_sync_grass_ui()

func _on_add_grass() -> void:
	if terrain == null:
		return
	var g = terrain.add_grass_layer(_root())
	_refresh_grass_list()
	var layers = terrain.get_grass_layers()
	_grass_opt.select(layers.find(g))
	_sync_grass_ui()
	_mark_dirty()

func _on_remove_grass() -> void:
	var g = _active_grass(false)
	if g == null:
		return
	_masks.erase(g.get_instance_id())
	terrain.remove_child(g)
	g.queue_free()
	_refresh_grass_list()
	_mark_dirty()

func _on_grass_preset(i: int) -> void:
	var g = _active_grass(false)
	if g != null and not _syncing:
		g.set_preset(i)
		_mark_dirty()

func _on_grass_color(c: Color, prop: String) -> void:
	var g = _active_grass(false)
	if g != null and not _syncing:
		g.set(prop, c)
		_mark_dirty()

const GRASS_COLOR_DEFAULTS := {
	"color_base": Color(0.07, 0.22, 0.04, 1.0),
	"color_tip": Color(0.42, 0.62, 0.14, 1.0),
	"translucency_color": Color(0.62, 0.85, 0.12, 1.0),
	"color_variation": 0.25,
	"global_brightness": 1.0,
	"global_saturation": 1.0,
}

func _on_reset_grass_colors() -> void:
	var g = _active_grass(false)
	if g == null:
		return
	for k in GRASS_COLOR_DEFAULTS:
		g.set(k, GRASS_COLOR_DEFAULTS[k])
	_sync_grass_ui()
	_mark_dirty()

func _on_clear_grass() -> void:
	var g = _active_grass(false)
	if g == null:
		return
	var m = _mask_for(g)
	var before = m.snapshot()
	m.fill(0.0)
	var after = m.snapshot()
	var ur = plugin.get_undo_redo()
	ur.create_action("Clear grass")
	ur.add_do_method(self, "_restore_mask", g, after)
	ur.add_undo_method(self, "_restore_mask", g, before)
	ur.commit_action()
	m.save_res(g, _root())
	_mark_dirty()
