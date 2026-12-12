shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, shadows_disabled;

#include "res://shaders/common.gdshaderinc"

uniform sampler2D view0 : filter_linear, repeat_disable;
uniform sampler2D view1 : filter_linear, repeat_disable;
uniform sampler2D view2 : filter_linear, repeat_disable;
uniform vec3 cam0 = vec3(1e6);
uniform vec3 cam1 = vec3(1e6);
uniform vec3 cam2 = vec3(1e6);
uniform int levels = 0;
// uv rects (xy = origin, zw = size, in main-screen uv) covered by view0..view2
uniform vec4 rect1 = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 rect2 = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 rect3 = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 rift_color = vec3(0.13, 0.85, 1.0);
uniform float open_amount = 1.0;
uniform vec2 half_size = vec2(0.66, 1.12);
uniform float linked = 0.0;
uniform float flash = 0.0;

varying vec3 lpos;
varying vec3 wpos;

void vertex() {
	lpos = VERTEX;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float squircle(vec2 p) {
	vec2 q = abs(p);
	q = q * q;
	q = q * q;
	return pow(q.x + q.y, 0.25);
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	// A camera behind the rift plane is a virtual camera looking out of this rift.
	vec3 rift_n = normalize(MODEL_MATRIX[2].xyz);
	if (dot(CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz, rift_n) < 0.0) {
		discard;
	}
	bool front = lpos.z > -0.002;
	float oa = max(open_amount, 0.001);
	vec2 hs = half_size * oa;
	vec2 q = lpos.xy / hs;
	float r = squircle(q);
	if (front && r > 1.0) {
		discard;
	}
	float t = TIME;
	float ang = atan(q.y, q.x);
	float n = fbm3(vec2(ang * 2.5 + 10.0, t * 1.7));
	float n2 = fbm3(vec2(ang * 6.0 - 4.0, t * 3.1));

	int lvl = -1;
	vec3 cp = CAMERA_POSITION_WORLD;
	if (distance(cp, cam0) < 0.003) {
		lvl = 0;
	} else if (distance(cp, cam1) < 0.003) {
		lvl = 1;
	} else if (distance(cp, cam2) < 0.003) {
		lvl = 2;
	}

	float rim_zone = front ? smoothstep(0.62, 1.0, r) : 0.0;
	vec2 suv = SCREEN_UV + (vec2(n, n2) - 0.5) * 0.006 * rim_zone * rim_zone;
	bool has_view = linked > 0.5 && lvl >= 0 && lvl < levels;

	// energy membrane (unlinked rift, or beyond the recursion limit)
	float rr = length(q * vec2(1.0, 0.62));
	float swirl = fbm(vec2(ang * 1.5 + rr * 5.0 - t * 1.3, rr * 2.5 - t * 0.7));
	float swirl2 = fbm3(vec2(ang * 3.0 - rr * 3.0 + t * 0.9, rr * 4.0 + t * 0.4));
	vec3 membrane = rift_color * (0.18 + 2.2 * pow(swirl, 3.0) + 0.6 * swirl2 * smoothstep(0.2, 1.0, rr));
	membrane += vec3(1.0) * pow(swirl, 6.0) * 1.5;

	vec3 col = membrane;
	if (has_view) {
		// screen uv of this fragment in main-screen space, then into the target view's rect
		vec4 rsrc = lvl == 0 ? vec4(0.0, 0.0, 1.0, 1.0) : (lvl == 1 ? rect1 : rect2);
		vec4 rdst = lvl == 0 ? rect1 : (lvl == 1 ? rect2 : rect3);
		vec2 muv = rsrc.xy + suv * rsrc.zw;
		vec2 vuv = (muv - rdst.xy) / rdst.zw;
		vec3 v;
		if (lvl == 0) {
			v = textureLod(view0, vuv, 0.0).rgb;
		} else if (lvl == 1) {
			v = textureLod(view1, vuv, 0.0).rgb;
		} else {
			v = textureLod(view2, vuv, 0.0).rgb;
		}
		float reveal = smoothstep(0.55, 1.0, open_amount);
		col = mix(membrane, v, reveal);
	} else if (linked > 0.5) {
		col = membrane * 0.55;
	}

	if (front) {
		float edge_r = 0.93 + 0.05 * (n - 0.5);
		float rim = smoothstep(edge_r - 0.09, edge_r, r);
		float inner = smoothstep(0.7, 1.0, r);
		vec3 hot = mix(rift_color, vec3(1.0), 0.35);
		col = mix(col, hot * (2.2 + 1.6 * n2), rim);
		col += rift_color * inner * inner * inner * (0.35 + 0.3 * n);
	}
	col += rift_color * flash * 4.0;
	ALBEDO = col;
}
