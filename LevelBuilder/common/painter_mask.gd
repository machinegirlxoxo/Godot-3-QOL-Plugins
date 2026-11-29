tool
extends Reference
# The paint data: a single-channel (L8) Image covering the field's area_size, centred on the node.
# Pixel mapping matches the native field: u = x / area_size.x + 0.5, px = u * (w - 1).

enum { PAINT, ERASE, SMOOTH }

var img: Image
var tex: ImageTexture

func has_map() -> bool:
	return img != null and not img.is_empty()

# Pick up the field's existing density_map (or none).
func attach(field) -> void:
	img = null
	tex = null
	var t = field.get("density_map")
	if t == null:
		return
	var src = t.get_data()
	if src == null or src.is_empty():
		return
	if src.is_compressed():
		src.decompress()
	img = Image.new()
	img.copy_from(src)
	img.convert(Image.FORMAT_L8)
	if t is ImageTexture:
		tex = t

func create(field, res: int, fill: float) -> void:
	img = Image.new()
	img.create(res, res, false, Image.FORMAT_L8)
	img.fill(Color(fill, fill, fill, 1.0))
	tex = null

func fill(value: float) -> void:
	img.fill(Color(value, value, value, 1.0))

func snapshot() -> PoolByteArray:
	return img.get_data()

func restore(bytes: PoolByteArray) -> void:
	img.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_L8, bytes)

# Push the image into the field's density_map texture (does not rebuild).
func apply_to(field) -> void:
	if tex == null:
		tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	field.density_map = tex

# Persist as a .res texture next to the scene (no import step) so the scene references a file instead of embedding pixels.
func save_res(field, scene_root) -> void:
	if not has_map():
		return
	if tex == null:
		tex = ImageTexture.new()
		tex.create_from_image(img, 0)
	var path = _res_path(field, scene_root)
	var d = Directory.new()
	if not d.dir_exists(path.get_base_dir()):
		d.make_dir_recursive(path.get_base_dir())
	if ResourceSaver.save(path, tex) != OK:
		push_warning("Level Builder: could not save " + path)
		return
	if tex.resource_path != path:
		tex.take_over_path(path)

func _res_path(field, scene_root) -> String:
	var cur = field.get("density_map")
	if cur != null:
		var existing = cur.resource_path
		if existing.begins_with("res://") and existing.get_extension().to_lower() == "res":
			return existing
	var base = "res://level_builder"
	var stem = str(field.name)
	var parent = field.get_parent()
	if parent != null:
		stem = str(parent.name) + "_" + stem
	if scene_root != null and scene_root.filename != "":
		base = scene_root.filename.get_base_dir().trim_suffix("/") + "/level_builder"
		stem = scene_root.filename.get_file().get_basename() + "_" + stem
	return base + "/" + stem + "_grass.res"

# ---------------------------------------------------------------- brush

# centre in the field's local XZ metres.
func brush(centre: Vector2, radius: float, hardness: float, target: float, mode: int, flow: float, area: Vector2) -> void:
	var w = img.get_width()
	var h = img.get_height()
	var cx = (centre.x / area.x + 0.5) * (w - 1)
	var cy = (centre.y / area.y + 0.5) * (h - 1)
	var rx = radius / area.x * (w - 1)
	var ry = radius / area.y * (h - 1)
	var x0 = int(max(0, floor(cx - rx)))
	var x1 = int(min(w - 1, ceil(cx + rx)))
	var y0 = int(max(0, floor(cy - ry)))
	var y1 = int(min(h - 1, ceil(cy + ry)))
	if x0 > x1 or y0 > y1:
		return
	img.lock()
	var copy: Image = null
	if mode == SMOOTH:
		copy = Image.new()
		copy.copy_from(img)
		copy.lock()
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx = (x - cx) / max(rx, 0.0001)
			var dy = (y - cy) / max(ry, 0.0001)
			var d = sqrt(dx * dx + dy * dy)
			if d > 1.0:
				continue
			var fall = 1.0
			if hardness < 1.0:
				fall = clamp((1.0 - d) / max(1.0 - hardness, 0.001), 0.0, 1.0)
				fall = fall * fall * (3.0 - 2.0 * fall)
			var a = fall * flow
			var cur = img.get_pixel(x, y).r
			var nv = cur
			match mode:
				PAINT:
					nv = lerp(cur, target, a) if target >= cur else cur
				ERASE:
					nv = lerp(cur, 0.0, a)
				SMOOTH:
					var sum = 0.0
					var n = 0
					for oy in range(-1, 2):
						for ox in range(-1, 2):
							var px = int(clamp(x + ox, 0, w - 1))
							var py = int(clamp(y + oy, 0, h - 1))
							sum += copy.get_pixel(px, py).r
							n += 1
					nv = lerp(cur, sum / n, a)
			img.set_pixel(x, y, Color(nv, nv, nv, 1.0))
	if copy:
		copy.unlock()
	img.unlock()
