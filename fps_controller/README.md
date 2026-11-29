# FPS Controller (Godot 3.x)

1. Copy `addons/fps_controller` into your project's `addons/` folder.
2. Project Settings > Plugins > enable "FPS Controller".
3. Add an `FPSController` node to a scene (it appears under KinematicBody) and run.
   (Or just run `addons/fps_controller/demo/demo.tscn`.)

Default keys (auto-created if missing): WASD, Space, Shift sprint, C crouch, E interact, Esc release mouse.

Weapon: assign `weapon_scene`, or add your model under `Head/WeaponHolder` (`player.weapon_holder`).
Interact: give any body an `interact(player)` method. Use `get_look_target()`, `get_look_point()`, `cast_ray()` for aiming/shooting.
Everything (bob, sway, tilt, sprint pose, FOV, landing dip) is tweakable from the inspector.
