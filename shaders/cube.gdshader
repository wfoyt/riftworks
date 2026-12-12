shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

#include "res://shaders/common.gdshaderinc"

uniform vec3 glow_color : source_color = vec3(0.55, 0.9, 1.0);
uniform float glow = 1.0;
uniform float dissolve = 0.0;
uniform float half_extent = 0.3;
uniform float lens = 0.0;
uniform float lit = 0.0;

varying vec3 lpos;
varying vec3 lnrm;
varying vec3 wpos;

void vertex() {
	lpos = VERTEX;
	lnrm = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	vec3 an = abs(lnrm);
	vec2 f;
	if (an.x > an.y && an.x > an.z) {
		f = lpos.zy;
	} else if (an.y > an.z) {
		f = lpos.xz;
	} else {
		f = lpos.xy;
	}
	f /= half_extent;
	vec2 af = abs(f);
	float box_d = max(af.x, af.y);
	// recessed glowing frame + center ring
	float frame = smoothstep(0.035, 0.0, abs(box_d - 0.7));
	float ring = smoothstep(0.03, 0.0, abs(length(f) - 0.32));
	float dot_c = smoothstep(0.12, 0.08, length(f));
	float diag = smoothstep(0.025, 0.0, abs(af.x - af.y)) * step(0.36, box_d) * step(box_d, 0.68);
	float lines = max(max(frame, ring), max(dot_c, diag * 0.6));
	float plate = step(box_d, 0.7);
	float n = fbm3(f * 3.0 + lnrm.xy * 7.0);
	vec3 body = mix(vec3(0.07, 0.075, 0.085), vec3(0.16, 0.165, 0.18), plate * 0.6) * (0.9 + 0.2 * n);
	float edge = smoothstep(0.86, 1.0, box_d);
	ALBEDO = mix(body, vec3(0.55, 0.56, 0.58), edge * 0.7);
	METALLIC = mix(0.6, 0.9, edge);
	ROUGHNESS = mix(0.38 + 0.15 * n, 0.22, edge);
	float pulse = 0.85 + 0.15 * sin(TIME * 2.2);
	EMISSION = glow_color * lines * 5.0 * glow * pulse;
	if (lens > 0.5) {
		// faceted lens aperture on the front (-Z) face, glowing when a beam passes
		float front = step(0.5, -lnrm.z);
		float back = step(0.5, lnrm.z);
		float r = length(f);
		float disc = smoothstep(0.5, 0.46, r);
		float facets = 0.6 + 0.4 * abs(sin(atan(f.y, f.x) * 3.0));
		vec3 lc = mix(vec3(1.0, 0.45, 0.15), vec3(1.0, 0.8, 0.55), lit);
		EMISSION += lc * disc * (front + back * 0.4) * facets * mix(1.2, 14.0, lit);
		ALBEDO = mix(ALBEDO, vec3(0.02), disc * (front + back));
		ROUGHNESS = mix(ROUGHNESS, 0.05, disc * (front + back));
	}
	if (dissolve > 0.0) {
		float dn = fbm(wpos.xz * 9.0 + wpos.y * 5.0);
		if (dn < dissolve) {
			discard;
		}
		EMISSION += glow_color * 12.0 * smoothstep(dissolve + 0.08, dissolve, dn);
	}
}
