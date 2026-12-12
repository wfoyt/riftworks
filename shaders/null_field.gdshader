shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://shaders/common.gdshaderinc"

// Shimmering null field sheet. UV spans the sheet; size is in metres.
uniform vec3 color = vec3(0.55, 0.7, 1.0);
uniform vec2 size = vec2(4.0, 3.0);
uniform float energy = 1.0;
uniform float pulse = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	vec2 p = UV * size;
	float t = TIME;
	// fine vertical scan lines drifting upward
	float lines = pow(0.5 + 0.5 * sin(p.y * 38.0 - t * 6.0 + fbm3(p * 0.8 + t * 0.2) * 6.0), 18.0);
	// large slow interference bands
	float bands = fbm(vec2(p.x * 0.35 + t * 0.12, p.y * 0.9 - t * 0.35));
	float sparkle = step(0.985, hash12(floor(p * 40.0) + floor(t * 12.0)));
	// bright edges where the sheet meets its emitters
	vec2 e = min(UV, 1.0 - UV) * size;
	float edge = exp(-e.x * 9.0) + exp(-e.y * 14.0) * 0.4;
	// fade toward grazing angles so it reads as a thin sheet of energy
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float a = (0.05 + 0.25 * pow(bands, 2.0) + 0.5 * lines * bands + 0.9 * sparkle) * mix(0.35, 1.0, facing);
	a += edge * 1.2;
	ALBEDO = color * a * energy * (1.0 + pulse * 3.0);
	ALPHA = 1.0;
}
