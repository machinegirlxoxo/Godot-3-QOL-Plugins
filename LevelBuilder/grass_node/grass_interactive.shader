shader_type spatial;
// Realistic low-roughness grass for VegetationField (Godot 3.5, GLES3).
//
//  * waxy cuticle: low roughness GGX highlight + Schlick Fresnel (F0 ~ 4 %)
//  * curved blade cross-section normals (blades catch light as a gradient, not flat cards)
//  * normals partly blended toward the ground normal so a field shades coherently
//  * translucency: low sun behind a blade makes it glow yellow-green (thin tips glow most)
//  * specular anti-aliasing so thin glossy blades do not sparkle/shimmer
//  * works with sun shadows, omni/spot lights and the environment reflections
//
// Used automatically by the VegetationGrass node (collision uses the `interactors` texture).
render_mode cull_disabled, depth_draw_opaque;

uniform vec4 color_base : hint_color = vec4(0.07, 0.22, 0.04, 1.0);
uniform vec4 color_tip : hint_color = vec4(0.42, 0.62, 0.14, 1.0);
uniform float color_variation = 0.25;
uniform float roughness : hint_range(0.0, 1.0) = 0.3;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform float translucency : hint_range(0.0, 2.0) = 0.8;
uniform vec4 translucency_color : hint_color = vec4(0.62, 0.85, 0.12, 1.0);
uniform float normal_up_blend : hint_range(0.0, 1.0) = 0.35;
uniform float blade_curvature : hint_range(0.0, 1.5) = 0.9;
uniform float wind_strength = 0.35;
uniform float wind_speed = 1.2;
uniform float wind_scale = 0.08;
uniform vec2 wind_dir = vec2(1.0, 0.3);
uniform float fade_start = 90.0;
uniform float fade_end = 120.0;
uniform float widen_start = 30.0;
// Colliders that push the grass, filled by the VegetationGrass node every frame.
// texel (i,0) = centre x, base y, centre z, radius | texel (i,1) = base y, height, strength, sink | texel (0,2).x = count.
uniform sampler2D interactors;

varying float v_h;
varying float v_rand;
varying float v_u;
varying vec3 v_nw;   // un-flipped blade face normal, world space

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec3 wo = WORLD_MATRIX[3].xyz;
	float r = hash12(wo.xz);
	v_rand = r;
	v_h = UV.y;
	v_u = UV.x * 2.0 - 1.0;
	v_nw = normalize((WORLD_MATRIX * vec4(NORMAL, 0.0)).xyz);

	float dist = length(wo - CAMERA_MATRIX[3].xyz);
	float f = 1.0 - smoothstep(fade_start, fade_end, dist);
	float widen = 1.0 + smoothstep(widen_start, fade_end, dist) * 1.5;
	VERTEX.xz *= widen;
	VERTEX *= f;

	vec2 wd = normalize(wind_dir);
	float t = TIME * wind_speed;
	float n = sin(dot(wo.xz, wd) * wind_scale * 6.2831 + t) * 0.6
			+ sin(dot(wo.xz, vec2(-wd.y, wd.x)) * wind_scale * 13.0 + t * 1.7 + r * 6.28) * 0.4;
	float bend = UV.y * UV.y;
	vec3 off = vec3(wd.x, 0.0, wd.y) * n * wind_strength * bend;

	int n_int = (f > 0.001) ? int(texelFetch(interactors, ivec2(0, 2), 0).x + 0.5) : 0;
	for (int i = 0; i < 16; i++) {
		if (i >= n_int) break;
		vec4 a = texelFetch(interactors, ivec2(i, 0), 0);
		vec4 b = texelFetch(interactors, ivec2(i, 1), 0);
		vec3 d = wo - a.xyz;
		// only blades that stand inside the collider's vertical range are touched
		float vy = smoothstep(b.x - 0.4, b.x + 0.1, wo.y) * (1.0 - smoothstep(b.x + b.y - 0.1, b.x + b.y + 0.5, wo.y));
		d.y = 0.0;
		float dl = length(d);
		float push = (1.0 - smoothstep(0.0, a.w, dl)) * vy * b.z;
		off.xz += d.xz / (dl + 0.001) * push * bend * 1.2;
		off.y -= push * bend * b.w;
	}
	off *= f;

	vec3 b0 = WORLD_MATRIX[0].xyz;
	vec3 b1 = WORLD_MATRIX[1].xyz;
	vec3 b2 = WORLD_MATRIX[2].xyz;
	VERTEX += vec3(dot(off, b0) / dot(b0, b0), dot(off, b1) / dot(b1, b1), dot(off, b2) / dot(b2, b2));
}

void fragment() {
	vec3 c = mix(color_base.rgb, color_tip.rgb, v_h);
	c *= 1.0 + (v_rand - 0.5) * color_variation * 2.0;
	ALBEDO = c;

	// --- normal: curved cross-section, blended toward ground normal ---
	vec3 up_v = normalize((INV_CAMERA_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 n0 = normalize((INV_CAMERA_MATRIX * vec4(v_nw, 0.0)).xyz);
	vec3 across = normalize(cross(up_v, n0) + vec3(1e-5));
	float th = v_u * blade_curvature;
	vec3 nb = normalize(n0 * cos(th) + across * sin(th));
	if (!FRONT_FACING) nb = -nb;
	// the underside of a leaf faces the ground; the topside faces the sky
	NORMAL = normalize(mix(nb, up_v, normal_up_blend));

	// specular anti-aliasing: widen the lobe where the normal changes quickly per pixel
	float nv = length(fwidth(NORMAL));
	float rough = clamp(sqrt(roughness * roughness + nv * nv * 0.5), 0.04, 1.0);
	ROUGHNESS = rough;
	SPECULAR = specular;
	// fake contact shadowing at the root, applied to ambient light here and to direct light in light()
	AO = mix(0.35, 1.0, v_h);
	AO_LIGHT_AFFECT = 0.6;
	// thin tips transmit more light than the thicker base
	TRANSMISSION = translucency_color.rgb * translucency * mix(0.35, 1.0, v_h);
}

float d_ggx(float nh, float a) {
	float a2 = a * a;
	float d = nh * nh * (a2 - 1.0) + 1.0;
	return a2 / (3.14159265 * d * d + 1e-5);
}

void light() {
	vec3 N = NORMAL;
	vec3 L = LIGHT;
	vec3 V = VIEW;
	float nl = dot(N, L);
	vec3 lit = LIGHT_COLOR * ATTENUATION;
	float root_occ = mix(0.45, 1.0, v_h);   // dark root, bright tip

	// soft wrapped diffuse: grass is a dense, rough-ish volume, not a hard Lambert surface
	float wrap = 0.25;
	float diff = clamp((nl + wrap) / (1.0 + wrap), 0.0, 1.0);
	DIFFUSE_LIGHT += lit * diff * root_occ * ALBEDO / 3.14159265;

	// glossy cuticle: GGX + Schlick fresnel
	float a = ROUGHNESS * ROUGHNESS;
	vec3 H = normalize(L + V);
	float nh = clamp(dot(N, H), 0.0, 1.0);
	float nv = clamp(dot(N, V), 0.0, 1.0);
	float vh = clamp(dot(V, H), 0.0, 1.0);
	float F0 = 0.08 * specular;
	float F = F0 + (1.0 - F0) * pow(1.0 - vh, 5.0);
	float k = (ROUGHNESS + 1.0);
	k = k * k * 0.125;
	float G = (clamp(nl, 0.0, 1.0) / (clamp(nl, 0.0, 1.0) * (1.0 - k) + k)) * (nv / (nv * (1.0 - k) + k));
	float spec = d_ggx(nh, a) * F * G / (4.0 * max(nv, 0.05) * max(nl, 0.05));
	SPECULAR_LIGHT += lit * spec * clamp(nl, 0.0, 1.0) * mix(0.5, 1.0, v_h);

	// translucency: light shining through the blade toward the eye
	vec3 Ht = normalize(L + N * 0.35);
	float tr = pow(clamp(dot(V, -Ht), 0.0, 1.0), 4.0);
	float side = clamp(0.35 - nl * 0.65, 0.0, 1.0);   // strongest when the lit side faces away
	DIFFUSE_LIGHT += lit * TRANSMISSION * tr * (0.35 + side) * 1.5;
}
