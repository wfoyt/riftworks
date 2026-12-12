shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

#include "res://shaders/common.gdshaderinc"

uniform float heat = 1.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * 0.12;
	float w = sin(wpos.x * 0.9 + t * 7.0) * cos(wpos.z * 0.7 - t * 5.0) * 0.04;
	VERTEX.y += w;
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	float t = TIME * 0.05;
	vec2 uv = wpos.xz * 0.35;
	vec2 flow = vec2(fbm3(uv * 0.5 + t), fbm3(uv * 0.5 - t + 3.0)) - 0.5;
	vec2 cid;
	float v = voronoi(uv + flow * 1.6 + vec2(t * 0.7, -t * 0.4), cid);
	vec2 cid2;
	float v2 = voronoi(uv * 2.3 - flow * 2.0 + vec2(-t, t * 0.6) + 9.0, cid2);
	float cracks = 1.0 - smoothstep(0.0, 0.05, abs(v - 0.55));
	float crust = smoothstep(0.35, 0.6, fbm(uv * 1.4 + flow * 3.0 + t));
	float glow = clamp(cracks * 1.1 * (0.4 + 0.6 * crust) + (1.0 - crust) * 0.75 + (1.0 - smoothstep(0.0, 0.25, v2)) * 0.2 * (1.0 - crust), 0.0, 1.6);
	float pulse = 0.85 + 0.15 * sin(TIME * 0.7 + fbm3(uv * 0.3) * 6.0);
	vec3 hot = mix(vec3(1.0, 0.22, 0.02), vec3(1.0, 0.62, 0.18), smoothstep(0.6, 1.3, glow));
	ALBEDO = mix(vec3(0.05, 0.035, 0.03), vec3(0.02), glow);
	ROUGHNESS = mix(0.55, 0.12, glow * 0.6);
	METALLIC = 0.0;
	SPECULAR = 0.4;
	EMISSION = hot * pow(glow, 2.6) * 7.0 * heat * pulse;
	// bumpy crust normal
	float e = 0.02;
	float h0 = fbm3(uv * 3.0 + flow);
	float hx = fbm3((uv + vec2(e, 0.0)) * 3.0 + flow);
	float hz = fbm3((uv + vec2(0.0, e)) * 3.0 + flow);
	vec3 nw = normalize(vec3(-(hx - h0) / e * 0.08 * crust, 1.0, -(hz - h0) / e * 0.08 * crust));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
