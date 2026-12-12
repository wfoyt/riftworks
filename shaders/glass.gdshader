shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;

#include "res://shaders/common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(0.80, 0.92, 0.95);
uniform float refraction = 0.012;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	vec3 T;
	vec3 B;
	int axis;
	vec2 uv = box_uv(wpos, wnrm, T, B, axis);
	// faint warping of the pane and fine scratches
	float n1 = fbm3(uv * 0.8);
	float n2 = fbm3(uv * 0.8 + 4.0);
	vec3 nw = normalize(wnrm + (n1 - 0.5) * 0.03 * T + (n2 - 0.5) * 0.03 * B);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	vec2 off = (n1 - 0.5) * refraction * vec2(1.0, 0.6);
	vec3 bg = textureLod(screen_tex, SCREEN_UV + off, 0.0).rgb;
	float smudge = fbm(uv * 3.0 + 8.0);
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 5.0);
	ALBEDO = vec3(0.0);
	EMISSION = bg * tint * (1.0 - fres * 0.6);
	ROUGHNESS = 0.03 + 0.12 * smoothstep(0.55, 0.8, smudge);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	ALPHA = 1.0;
}
