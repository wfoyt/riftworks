shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

#include "res://shaders/common.gdshaderinc"

uniform vec3 color : source_color = vec3(1.0, 0.97, 0.92);
uniform float energy = 6.0;
uniform float flicker = 0.0;
// 0 = flat light panel with diffuser grid, 1 = plain strip
uniform int pattern = 0;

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
	float e = energy;
	if (pattern == 0) {
		// subtle diffuser cells
		vec2 g = abs(fract(UV * vec2(6.0, 6.0)) - 0.5);
		float cell = smoothstep(0.5, 0.42, max(g.x, g.y));
		e *= mix(0.82, 1.0, cell);
	}
	if (flicker > 0.0) {
		float t = TIME * 23.0;
		e *= 1.0 - flicker * step(0.93, fract(sin(floor(t)) * 43758.5453));
	}
	ALBEDO = color * e;
}
