shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

#include "res://shaders/common.gdshaderinc"

uniform vec3 rift_color = vec3(0.13, 0.85, 1.0);
uniform float open_amount = 1.0;
uniform vec2 half_size = vec2(0.66, 1.12);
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
	vec2 hs = half_size * max(open_amount, 0.001);
	float r = squircle(lpos.xy / hs);
	float ang = atan(lpos.y / hs.y, lpos.x / hs.x);
	float n = fbm3(vec2(ang * 4.0, TIME * 2.0));
	float g = r > 0.985 ? exp(-(r - 0.985) * (11.0 - 4.0 * n)) : 0.0;
	ALBEDO = rift_color * g * (0.9 + 2.5 * flash) * open_amount;
	ALPHA = 1.0;
}
