tool
class_name LbBlockoutNodeFactory
extends Reference
## Creates the nodes the toolbar offers, with the active material applied.

const SCRIPTS: Dictionary = {
	"CSGStairs": "res://addons/LevelBuilder/blockout/scripts/csg_stairs_3d.gd",
	"CSGWedge": "res://addons/LevelBuilder/blockout/scripts/shapes/csg_wedge_3d.gd",
	"CSGArch": "res://addons/LevelBuilder/blockout/scripts/shapes/csg_arch_3d.gd",
	"CSGCurvedWall": "res://addons/LevelBuilder/blockout/scripts/shapes/csg_curved_wall_3d.gd",
	"CSGSpiralStairs": "res://addons/LevelBuilder/blockout/scripts/shapes/csg_spiral_stairs_3d.gd",
	"CSGRepeater": "res://addons/LevelBuilder/blockout/scripts/csg_repeater_3d.gd",
	"CSGSpreader": "res://addons/LevelBuilder/blockout/scripts/csg_spreader_3d.gd",
	"CSGRuler": "res://addons/LevelBuilder/blockout/scripts/csg_ruler_3d.gd",
	"CSGPlayerReference": "res://addons/LevelBuilder/blockout/scripts/metrics/csg_player_reference_3d.gd",
}

static func create(type_name: String) -> Node:
	var n: Node = null
	if SCRIPTS.has(type_name):
		n = load(SCRIPTS[type_name]).new()
	elif ClassDB.class_exists(type_name):
		n = ClassDB.instance(type_name)
	if n == null:
		return null
	n.name = type_name.trim_prefix("CSG")
	if n is CSGMesh:
		(n as CSGMesh).mesh = CubeMesh.new()
	apply_material(n)
	return n

static func apply_material(n: Node) -> void:
	if not (n is CSGShape) or n is CSGCombiner:
		return
	if (n as CSGShape).operation == CSGShape.OPERATION_SUBTRACTION:
		return
	var mat: Material = LbBlockoutConfig.get_config().get_active_material()
	if mat != null and "material" in n:
		n.set("material", mat)

## Distance to lift a centred shape so it rests on the surface it is placed on.
static func rest_offset(n: Node) -> float:
	if n is Spatial:
		return LbBlockoutShapeInfo.bottom_offset(n as Spatial)
	return 0.0

static func make_box(size: Vector3, operation: int = CSGShape.OPERATION_UNION) -> CSGBox:
	var b: CSGBox = CSGBox.new()
	b.width = size.x
	b.height = size.y
	b.depth = size.z
	b.operation = operation
	if operation != CSGShape.OPERATION_SUBTRACTION:
		apply_material(b)
	return b

## A hollow room: an outer box with the inside subtracted. Origin at the floor centre.
static func make_room(size: Vector3, foundation: float = 0.0) -> CSGCombiner:
	var cfg = LbBlockoutConfig.get_config()
	var wall: float = cfg.get_room_wall_thickness()
	var floor_t: float = cfg.get_room_floor_thickness()
	var room: CSGCombiner = CSGCombiner.new()
	room.name = "Room"
	# `foundation` extends the shell below the floor so it is buried in sloped ground (no gaps = no light leaks)
	var outer: CSGBox = make_box(Vector3(size.x, size.y + foundation, size.z))
	outer.name = "Shell"
	outer.translation = Vector3(0, (size.y - foundation) * 0.5, 0)
	room.add_child(outer)
	var inner_h: float = size.y - floor_t + (1.0 if cfg.get_room_open_top() else -wall)
	var inner: CSGBox = make_box(Vector3(max(size.x - wall * 2.0, 0.01), max(inner_h, 0.01), max(size.z - wall * 2.0, 0.01)), CSGShape.OPERATION_SUBTRACTION)
	inner.name = "Interior"
	inner.translation = Vector3(0, floor_t + inner.height * 0.5, 0)
	room.add_child(inner)
	return room
