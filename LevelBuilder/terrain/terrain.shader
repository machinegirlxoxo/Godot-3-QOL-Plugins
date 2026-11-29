shader_type spatial;
// Level Builder terrain: a flat grid displaced on the GPU by a float heightmap, textured by a 4-layer splat map.
// Sculpting only re-uploads the heightmap texture, so no mesh is rebuilt while you work.

uniform sampler2D height_tex;
uniform sampler2D splat_tex;
uniform sampler2D splat2_tex;      // weights of layers 5-8
uniform sampler2D tex0 : hint_albedo;
uniform sampler2D tex1 : hint_albedo;
uniform sampler2D tex2 : hint_albedo;
uniform sampler2D tex3 : hint_albedo;
uniform sampler2D tex4 : hint_albedo;
uniform sampler2D tex5 : hint_albedo;
uniform sampler2D tex6 : hint_albedo;
uniform sampler2D tex7 : hint_albedo;
uniform vec4 color0 : hint_color = vec4(0.28, 0.45, 0.16, 1.0);
uniform vec4 color1 : hint_color = vec4(0.45, 0.33, 0.2, 1.0);
uniform vec4 color2 : hint_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform vec4 color3 : hint_color = vec4(0.78, 0.72, 0.5, 1.0);
uniform vec4 color4 : hint_color = vec4(0.9, 0.9, 0.9, 1.0);
uniform vec4 color5 : hint_color = vec4(0.55, 0.62, 0.7, 1.0);
uniform vec4 color6 : hint_color = vec4(0.6, 0.25, 0.2, 1.0);
uniform vec4 color7 : hint_color = vec4(0.25, 0.25, 0.28, 1.0);
// repeats per metre
uniform float tile0 = 0.25;
uniform float tile1 = 0.25;
uniform float tile2 = 0.25;
uniform float tile3 = 0.25;
uniform float tile4 = 0.25;
uniform float tile5 = 0.25;
uniform float tile6 = 0.25;
uniform float tile7 = 0.25;

uniform vec2 terrain_size = vec2(128.0, 128.0);
uniform float height_scale = 40.0;
uniform vec2 tex_res = vec2(129.0, 129.0);

// editor only
uniform float preview_light = 0.0;
uniform vec3 sun_dir = vec3(0.45, 0.8, 0.35);
uniform vec3 brush_pos = vec3(0.0);
uniform float brush_radius = 0.0;
uniform vec4 brush_color : hint_color = vec4(0.4, 1.0, 0.3, 0.9);


// RTGI (ray-traced GI addon): fed automatically by the RTGI node because the code contains the atlas uniform below.
// Without these the terrain gets no bounce / sky light, and since RTGI switches the Environment ambient off,
// every part of the ground in direct shadow rendered pitch black.
uniform sampler2D rtgi_atlas : hint_black;
uniform vec3 rtgi_origin = vec3(0.0);
uniform vec3 rtgi_size = vec3(16.0, 8.0, 16.0);
uniform vec3 rtgi_counts = vec3(16.0, 8.0, 16.0);
uniform float rtgi_intensity = 1.0;
uniform float rtgi_normal_bias = 0.5;
uniform float rtgi_enabled = 0.0;   // set to 1 by the RTGI node; 0 = no GI term (no RTGI in the scene)
uniform float rtgi_env_ambient = 0.0;

varying vec2 v_uv;
varying vec2 v_local;
varying vec3 v_n;

float hsample(vec2 uv) {
	vec2 t = (uv * (tex_res - 1.0) + 0.5) / tex_res;
	return textureLod(height_tex, t, 0.0).r * height_scale;
}

vec4 rtgi_fetch(int face, float z, vec2 xy) {
	vec2 atlas = vec2(rtgi_counts.x * rtgi_counts.z, rtgi_counts.y * 6.0);
	vec2 uv = vec2(z * rtgi_counts.x + xy.x + 0.5, float(face) * rtgi_counts.y + xy.y + 0.5) / atlas;
	return textureLod(rtgi_atlas, uv, 0.0);
}

vec4 rtgi_face(int face, vec3 p) {
	float z0 = floor(p.z);
	float z1 = min(z0 + 1.0, rtgi_counts.z - 1.0);
	return mix(rtgi_fetch(face, z0, p.xy), rtgi_fetch(face, z1, p.xy), p.z - z0);
}

vec3 rtgi_unpack(vec4 c) {
	return c.rgb / max(c.a, 0.001);
}

vec3 rtgi_gi(vec3 wpos, vec3 wn) {
	vec3 cell = rtgi_size / rtgi_counts;
	float bias = min(rtgi_normal_bias, 0.7 * min(cell.x, min(cell.y, cell.z)));
	vec3 p = (wpos + wn * bias - rtgi_origin) / rtgi_size * rtgi_counts - 0.5;
	p = clamp(p, vec3(0.0), rtgi_counts - 1.0);
	vec3 w = wn * wn;
	int fx = wn.x > 0.0 ? 0 : 1;
	int fy = wn.y > 0.0 ? 2 : 3;
	int fz = wn.z > 0.0 ? 4 : 5;
	return rtgi_unpack(rtgi_face(fx, p)) * w.x + rtgi_unpack(rtgi_face(fy, p)) * w.y + rtgi_unpack(rtgi_face(fz, p)) * w.z;
}

float lod_of(vec2 uv, vec2 ts) {
	vec2 dx = dFdx(uv) * ts;
	vec2 dy = dFdy(uv) * ts;
	return max(0.0, 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 0.0001)));
}

void vertex() {
	vec2 uv = VERTEX.xz / terrain_size + 0.5;
	vec2 d = 1.0 / (tex_res - 1.0);
	float h = hsample(uv);
	float hl = hsample(uv - vec2(d.x, 0.0));
	float hr = hsample(uv + vec2(d.x, 0.0));
	float hd = hsample(uv - vec2(0.0, d.y));
	float hu = hsample(uv + vec2(0.0, d.y));
	vec2 stp = terrain_size * d;
	// COLOR.r = 1: bottom of the skirt (keeps its baked height); COLOR.g = 1: skirt / cap (keeps its baked normal)
	VERTEX.y = mix(h, VERTEX.y, COLOR.r);
	vec3 n = normalize(vec3((hl - hr) / (2.0 * stp.x), 1.0, (hd - hu) / (2.0 * stp.y)));
	NORMAL = mix(n, NORMAL, COLOR.g);
	v_n = NORMAL;
	v_uv = uv;
	v_local = VERTEX.xz;
}

void fragment() {
	vec4 w = texture(splat_tex, v_uv);
	vec4 w2 = texture(splat2_tex, v_uv);
	float tot = max(w.r + w.g + w.b + w.a + w2.r + w2.g + w2.b + w2.a, 0.0001);
	w /= tot;
	w2 /= tot;

	// tiled with fract(); the mip level is picked by hand so there are no seams at the tile borders
	vec2 u0 = v_local * tile0;
	vec2 u1 = v_local * tile1;
	vec2 u2 = v_local * tile2;
	vec2 u3 = v_local * tile3;
	vec2 u4 = v_local * tile4;
	vec2 u5 = v_local * tile5;
	vec2 u6 = v_local * tile6;
	vec2 u7 = v_local * tile7;

	vec3 s0 = textureLod(tex0, fract(u0), lod_of(u0, vec2(textureSize(tex0, 0)))).rgb * color0.rgb;
	vec3 s1 = textureLod(tex1, fract(u1), lod_of(u1, vec2(textureSize(tex1, 0)))).rgb * color1.rgb;
	vec3 s2 = textureLod(tex2, fract(u2), lod_of(u2, vec2(textureSize(tex2, 0)))).rgb * color2.rgb;
	vec3 s3 = textureLod(tex3, fract(u3), lod_of(u3, vec2(textureSize(tex3, 0)))).rgb * color3.rgb;
	vec3 s4 = textureLod(tex4, fract(u4), lod_of(u4, vec2(textureSize(tex4, 0)))).rgb * color4.rgb;
	vec3 s5 = textureLod(tex5, fract(u5), lod_of(u5, vec2(textureSize(tex5, 0)))).rgb * color5.rgb;
	vec3 s6 = textureLod(tex6, fract(u6), lod_of(u6, vec2(textureSize(tex6, 0)))).rgb * color6.rgb;
	vec3 s7 = textureLod(tex7, fract(u7), lod_of(u7, vec2(textureSize(tex7, 0)))).rgb * color7.rgb;
	vec3 col = s0 * w.r + s1 * w.g + s2 * w.b + s3 * w.a + s4 * w2.r + s5 * w2.g + s6 * w2.b + s7 * w2.a;

	float l = clamp(dot(normalize(v_n), normalize(sun_dir)), 0.0, 1.0);
	col *= mix(1.0, 0.35 + 0.9 * l, preview_light);

	float ring = 0.0;
	float fill = 0.0;
	if (brush_radius > 0.0) {
		float dist = distance(v_local, brush_pos.xz);
		float wd = max(0.12, brush_radius * 0.02);
		ring = 1.0 - smoothstep(0.0, wd, abs(dist - brush_radius));
		fill = step(dist, brush_radius) * 0.12;
	}
	float m = clamp(ring + fill, 0.0, 1.0) * brush_color.a;
	vec3 alb = mix(col, brush_color.rgb, m);
	ALBEDO = alb;
	vec3 gi = vec3(0.0);
	if (rtgi_enabled > 0.5) {
		AO = rtgi_env_ambient;   // RTGI replaces the Environment ambient (same as the RTGI surface shader)
		AO_LIGHT_AFFECT = 0.0;
		vec3 wpos = (CAMERA_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 wn = normalize((CAMERA_MATRIX * vec4(NORMAL, 0.0)).xyz);
		gi = alb * rtgi_gi(wpos, wn) * rtgi_intensity;
	}
	EMISSION = brush_color.rgb * ring * 0.5 + gi;
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
