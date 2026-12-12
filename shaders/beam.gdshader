shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/common.gdshaderinc"

uniform vec3 color = vec3(1.0, 0.25, 0.15);
uniform float energy = 8.0;
uniform float fade = 1.0;

varying vec3 wpos;
varying vec3 lpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX;
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	float f = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float core = pow(f, 6.0);
	float glow = pow(f, 1.5);
	float flick = 0.9 + 0.1 * sin(TIME * 60.0 + lpos.y * 8.0);
	ALBEDO = (color * glow * 0.8 + mix(color, vec3(1.0), 0.6) * core * 1.5) * energy * fade * flick;
	ALPHA = 1.0;
}
