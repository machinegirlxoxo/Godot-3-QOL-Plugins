tool
extends EditorPlugin
# Level Builder: a main-screen tab (next to 2D / 3D / Script) for building terrain, painting textures and grass.

# Custom CSG shapes of the Blockout mode: [type name, base class, script, icon]
const BLOCKOUT_TYPES: Array = [
	["CSGStairs", "CSGPolygon", "res://addons/LevelBuilder/blockout/scripts/csg_stairs_3d.gd", "stairs.svg"],
	["CSGWedge", "CSGPolygon", "res://addons/LevelBuilder/blockout/scripts/shapes/csg_wedge_3d.gd", "wedge.svg"],
	["CSGArch", "CSGPolygon", "res://addons/LevelBuilder/blockout/scripts/shapes/csg_arch_3d.gd", "arch.svg"],
	["CSGCurvedWall", "CSGPolygon", "res://addons/LevelBuilder/blockout/scripts/shapes/csg_curved_wall_3d.gd", "curved_wall.svg"],
	["CSGSpiralStairs", "CSGMesh", "res://addons/LevelBuilder/blockout/scripts/shapes/csg_spiral_stairs_3d.gd", "spiral_stairs.svg"],
	["CSGRepeater", "CSGCombiner", "res://addons/LevelBuilder/blockout/scripts/csg_repeater_3d.gd", ""],
	["CSGSpreader", "CSGCombiner", "res://addons/LevelBuilder/blockout/scripts/csg_spreader_3d.gd", ""],
	["CSGRuler", "Spatial", "res://addons/LevelBuilder/blockout/scripts/csg_ruler_3d.gd", "ruler.svg"],
	["CSGPlayerReference", "Spatial", "res://addons/LevelBuilder/blockout/scripts/metrics/csg_player_reference_3d.gd", ""],
]
const BLOCKOUT_GIZMOS: Array = [
	"res://addons/LevelBuilder/blockout/scripts/csg_ruler_gizmo_plugin.gd",
	"res://addons/LevelBuilder/blockout/scripts/metrics/csg_player_reference_gizmo.gd",
]

var ui
var _gizmos: Array = []

const STORE := "lb_blockout/"
const ICON_DIR := "res://addons/LevelBuilder/blockout/res/icons/"
var _types_added: Array = []

# NOTE: nothing in this file names a blockout class directly. Godot only learns new `class_name` scripts after it has
# scanned the project, so referring to them here could stop the whole plugin from loading right after an install.
# Everything blockout related is loaded at runtime and skipped (with a message) when it is not ready yet.
func _enter_tree() -> void:
	# Blockout mode shares its state with the CSG helper scripts through Engine metadata
	Engine.set_meta(STORE + "editor_interface", get_editor_interface())
	Engine.set_meta(STORE + "undo", get_undo_redo())
	Engine.set_meta(STORE + "plugin_path", "res://addons/LevelBuilder/blockout")
	for k in ["grid", "config", "plugin"]:
		if Engine.has_meta(STORE + k):
			Engine.remove_meta(STORE + k)
	var blockout_ok := true
	for t in BLOCKOUT_TYPES:
		var sc = load(t[2])
		if sc == null or not sc.can_instance() or not sc.has_method("new"):
			blockout_ok = false
			continue
		var ic = load(ICON_DIR + t[3]) if t[3] != "" else null
		add_custom_type(t[0], t[1], sc, ic)
		_types_added.append(t[0])
	for gp in BLOCKOUT_GIZMOS:
		var gs = load(gp)
		if gs == null or not gs.can_instance() or not gs.has_method("new"):
			blockout_ok = false
			continue
		var g = gs.new()
		_gizmos.append(g)
		add_spatial_gizmo_plugin(g)
	if not blockout_ok:
		push_warning("Level Builder: the Blockout scripts did not compile (Godot may not have registered the new script classes yet). Close and reopen the project; if it persists, check the errors above in the Output panel.")
	var ui_script = load("res://addons/LevelBuilder/ui/level_builder_ui.gd")
	if ui_script == null or not ui_script.can_instance():
		push_error("Level Builder: the UI script failed to compile, see the errors above in the Output panel.")
		return
	ui = ui_script.new()
	ui.plugin = self
	get_editor_interface().get_editor_viewport().add_child(ui)
	ui.setup()
	make_visible(false)
	connect("scene_changed", self, "_on_scene_changed")
	call_deferred("_place_tab")

func _exit_tree() -> void:
	if ui != null:
		ui.cleanup()
		ui.queue_free()
		ui = null
	for t in _types_added:
		remove_custom_type(t)
	_types_added.clear()
	for g in _gizmos:
		remove_spatial_gizmo_plugin(g)
	_gizmos.clear()
	for k in ["plugin", "undo", "editor_interface", "grid", "config"]:
		if Engine.has_meta(STORE + k):
			Engine.remove_meta(STORE + k)

func has_main_screen() -> bool:
	return true

func get_plugin_name() -> String:
	return "Level Builder"

func get_plugin_icon():
	return get_editor_interface().get_base_control().get_icon("GridMap", "EditorIcons")

# While the Level Builder tab is open it claims 3D nodes, so selecting something (a new CSG box, a click in the
# Level Builder viewport...) does not make the editor jump to the 3D tab.
func handles(object) -> bool:
	return ui != null and ui.visible and object is Spatial

func edit(_object) -> void:
	pass

# The editor can jump to the 3D tab when something gets selected from our viewport. The viewport tells us about every
# click; if this tab gets hidden right after one, we switch straight back.
var _last_click := -100000

func note_viewport_click() -> void:
	_last_click = OS.get_ticks_msec()

func make_visible(visible: bool) -> void:
	if ui != null:
		ui.visible = visible
		ui.set_active(visible)
	if not visible and OS.get_ticks_msec() - _last_click < 700:
		_last_click = -100000
		call_deferred("_return_to_tab")

func _return_to_tab() -> void:
	if ui != null and not ui.visible:
		get_editor_interface().set_main_screen_editor(get_plugin_name())

func _on_scene_changed(_root) -> void:
	if ui != null:
		ui.on_scene_changed()

# Called by the editor when the scene is saved: write terrain / grass data next to the scene.
func save_external_data() -> void:
	if ui != null:
		ui.save_all()

func apply_changes() -> void:
	if ui != null:
		ui.save_all()

# Godot appends main-screen tabs at the end; move ours right after "3D".
func _place_tab() -> void:
	var bar = _find_tab_bar(get_editor_interface().get_base_control())
	if bar == null:
		return
	var mine = null
	var three_d = null
	for c in bar.get_children():
		if c is Button:
			if c.text == "Level Builder":
				mine = c
			elif c.text == "3D":
				three_d = c
	if mine != null and three_d != null:
		bar.move_child(mine, three_d.get_index() + 1)

func _find_tab_bar(n: Node):
	if n is HBoxContainer:
		var names := []
		for c in n.get_children():
			if c is Button:
				names.append(c.text)
		if names.has("2D") and names.has("3D") and names.has("Level Builder"):
			return n
	for c in n.get_children():
		var r = _find_tab_bar(c)
		if r != null:
			return r
	return null
