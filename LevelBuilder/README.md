# Level Builder (Godot 3.5, GLES3)

A **Level Builder** tab next to 2D / 3D / Script with four modes (top-left **Mode** menu): **Terrain** (sculpt), **Texture** (paint layers), **Vegetation** (grass painting) and **Blockout** (CSG level blockout). A scene holds **one terrain**.
Enable it in Project > Project Settings > Plugins ("Level Builder"), open a 3D scene and click the **Level Builder** tab.

## Workflow
1. **New Terrain** (top bar): name, size, max height, resolution, optional starting hills.
2. **Raise / Lower / Smooth / Flatten / Restore**: sculpt. Shift inverts Raise/Lower. **Restore** paints the ground back to the *restore point* (the shape before you sculpted it; Strength = speed, Size/Hardness as usual).
3. **Texture**: pick a layer in the *Textures* panel (4 layers to start, **Add textures...** adds one layer per image you pick, up to 8), load a texture (and tile size / tint), paint with the Texture tool.
4. **Grass + / Grass -**: paint grass. The first grass stroke creates a Grass layer under the terrain automatically. The *Vegetation* panel has density, blade size, wind, colours, quality preset, and more layers (Add).
5. Save the scene. Data is written next to it in `level_builder/` (`*_height.res`, `*_splat.res`, `*_grass.res`); the scene only stores references.

## Controls (in the tab's viewport)
* Right mouse + W A S D (Q / E = down / up, Shift = faster): fly. Middle mouse: orbit around the point under the cursor, Shift + middle mouse: pan. Mouse wheel: move. Shift + wheel: brush size.
* Left mouse: paint. Ctrl+Z undoes a whole stroke.

## Notes
* Terrain is a `LevelTerrain` node (a Spatial); grass layers are `VegetationGrass` children. Both work at runtime; the terrain builds a HeightMapShape collider at runtime (`generate_collision`).
* Terrain height is drawn on the GPU (vertex displacement), so sculpting never rebuilds a mesh. The mesh is one grid of `resolution x resolution` vertices (65 / 129 / 257 / 513).
* In the Level Builder tab terrains get a fake sun for readable relief; real lights in your scene still apply.
* *Apply size / resolution*, removing a grass layer and adding a grass layer are not undoable. Everything painted or generated is.
* The old node-based painter (select a VegetationGrass node, paint on any mesh) was removed: painting now happens in the tab, on terrains.
* `vegetation/` holds the native grass library (Linux x86_64 and Windows x86_64 only), unchanged.
* The terrain also keeps a **real displaced mesh** (rebuilt at the end of every stroke, undo/redo, generate/import and on load) so GI / RTGI plugins that read mesh data see the sculpted ground. Hook in with the `terrain_changed` signal, or give a node a method `on_terrain_changed(terrain)` and add it to the group `level_terrain_listeners`. Resolutions above 129 only rebuild at stroke end (building 257 / 513 grids takes a moment).
* **Bake** (Terrain tab): *Bake collision* adds a `TerrainCollision` StaticBody + HeightMapShape under the terrain (shape saved to `level_builder/*_collision.res`; when present, the runtime collider is skipped). *Bake navigation region* adds `TerrainNavigation` (Navigation) > `NavigationMeshInstance` and bakes it from the real terrain mesh (navmesh saved to `*_navmesh.res`). Baking is not undoable and does not follow later sculpting automatically: re-bake after editing (the checkbox re-bakes collision after each sculpt once one exists). Use a larger cell size on big terrains.

## Modes
* **Terrain**: New Terrain (disabled once the scene has one), Raise / Lower / Smooth / Flatten, generate / import, bake collision / navigation.
* **Texture**: the Texture brush and the 4 texture layers (load, tint, tile size, fill).
* **Vegetation**: Grass + / Grass - and the grass layer settings.
* **Blockout** (the former *CSG Blockout* plugin, Godot 3 port, now built in): a second toolbar row with Box / Room / Cut draw tools (they work on the terrain too), a Shapes menu (stairs, wedge, arch, curved wall, spiral stairs, repeater, spreader, ruler, player reference...), Union / Subtract / Intersect, grid materials, grid size + snap, Freeze / Unfreeze. Left-click an object in the view to select it. Everything is plain CSG nodes in the scene. See `blockout/PORT_NOTES.md`.
* Disable and delete the standalone `addons/csg_blockout` plugin: Level Builder includes the same node types (CSGStairs, CSGWedge...), and having both enabled registers them twice.

## GI / RTGI and light leaks
* The terrain is a **closed volume**: side walls and a bottom cap (`skirt_depth` in the Inspector, default 2 m, 0 = open sheet) so GI cannot leak in under or through the edge.
* Blockout toolbar **Bury** (on by default): boxes and rooms drawn on sloped ground extend down into it, so there is no gap under the walls.
* After any scene edit (CSG, terrain, undo/redo) every node in the group `level_terrain_listeners` that has `on_level_geometry_changed()` is called (0.3 s later, once CSG has rebuilt). `on_terrain_changed(terrain)` is still called after terrain mesh rebuilds.
* CSG shapes are not MeshInstances. If your GI only reads MeshInstances, use **Freeze** on finished CSG (it creates a MeshInstance + collision and keeps the CSG hidden for Unfreeze).

## Restore brush, more textures, environment (v2.1)
* **Restore point**: stored in `level_builder/*_base.res`. It is the shape the terrain had when it was first edited; *Generate noise*, *Make flat*, *Import heightmap* and a new terrain set a fresh one. *Terrain tab > Restore*: **Set restore point here** remembers the current shape, **Restore whole terrain** goes back to it (undoable). Changing the resolution keeps the restore point.
* **Texture layers**: up to 8 (second splat map saved to `*_splat2.res`). Old scenes keep working. The terrain shader samples 8 textures + 3 data textures, which is fine on desktop GPUs.
* **Scene environment** (top bar checkbox, on by default): the view uses the scene's WorldEnvironment (sky, ambient, fog, glow...) and its lights/shadows. Without a WorldEnvironment a neutral sky is used. The editor-only fake sun on the terrain switches itself off while the scene has a light of its own.
* The properties panel divider can be dragged much further (the viewport's minimum width was lowered).

## Resize handles, room menu, grass reset (v2.2)
* **Blockout resize**: a selected CSG shape shows a square handle on each of its 6 faces. Drag one to move only that face (the opposite face stays). Hold **Shift or Ctrl** (or tick *Resize both sides at once* in the Blockout panel) to move both faces at once. Esc cancels, Ctrl+Z undoes. Boxes change width / height / depth; rooms keep their wall thickness and doors / windows follow their wall; every other shape is scaled along that axis.
* **Right-click a room** (without moving the mouse): *Add Door*, *Add Window*, *Add Ceiling*. Door / Window are subtracting boxes cut into the wall nearest to the click (the window uses the click height); the ceiling is added to open-top rooms.
* **Vegetation > Reset colours to default** puts base / tip colour, colour variation, translucency colour, brightness and saturation of the selected grass layer back to the normal look.
