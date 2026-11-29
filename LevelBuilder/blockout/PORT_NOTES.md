# CSG Blockout - Godot 3.5 port

Port of CSG Blockout 3.1.0 (Godot 4.6) to Godot 3.5 (tested with 3.5.3, GLES3).

## Install
Copy `addons/csg_blockout` into your project, then Project > Project Settings > Plugins > enable "CSG_Blockout".
A toolbar appears in the 3D editor's top menu bar.

## Toolbar
- **Box / Room / Cut**: draw tools. Press on a surface for the first corner, click (or drag-release) the opposite
  corner, move the mouse for the height, click to place. Esc cancels, Esc again leaves the tool.
  Cut needs a CSG shape under the cursor (or selected) and creates a subtracting box inside it.
- **Shapes**: Box, Cylinder, Sphere, Torus, Polygon, Mesh, Stairs, Wedge/Ramp, Arch, Curved Wall, Spiral Stairs,
  Combiner, Repeater, Spreader, Ruler, Player Reference. Placed on the surface under the last cursor position.
- **Union / Subtract / Intersect**: set the operation of the selected CSG shapes.
- **Material** + **Apply**: grid materials for new shapes / the selection.
- **Grid / Snap / Snap Sel.**: grid size and snapping for the draw tools; snap selected nodes' positions.
- **Freeze / Unfreeze**: replace a CSG tree with a MeshInstance (+ trimesh collision) next to it; the CSG stays hidden.

## Differences from the Godot 4 version
- Node names drop the `3D` suffix (CSGStairs, CSGWedge, CSGArch, CSGCurvedWall, CSGSpiralStairs, CSGRepeater,
  CSGSpreader, CSGRuler, CSGPlayerReference), matching Godot 3's CSG naming. Scenes cannot be shared between 3 and 4.
- Godot 3 CSGBox uses width/height/depth instead of `size`.
- Repeater/Spreader templates are chosen with a NodePath (`template_node_path`).
- Noise pattern uses OpenSimplexNoise (noise/fractal type options are kept but ignored).
- Custom polygon shapes show Godot's polygon properties (Godot 3 cannot hide them).
- Not ported yet: pie menu, outliner dock, face drag handles, openings (door/window) and array tools, measure
  overlay, validator, glTF round-trip, MeshLibrary export, Play Here, demo scene.
