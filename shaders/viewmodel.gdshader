shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

uniform vec3 albedo : source_color = vec3(0.1);
uniform float metallic = 0.5;
uniform float roughness = 0.4;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float brushed = 0.0;
uniform float clearcoat = 0.0;

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// compress depth toward the near plane so the projector never clips into walls
	POSITION.z = mix(POSITION.z, POSITION.w, 0.985);
}

float h(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// brushed metal: fine streaks running along the barrel, spun (radial) on end discs
	float ang = atan(lpos.y, lpos.x);
	float b = brushed > 0.0 ? h(vec2(floor(ang * 160.0), floor(lpos.z * 30.0))) : 0.5;
	ALBEDO = albedo * (0.92 + 0.16 * b * brushed + (1.0 - brushed) * 0.08);
	METALLIC = metallic;
	ROUGHNESS = clamp(roughness + (b - 0.5) * 0.12 * brushed, 0.02, 1.0);
	CLEARCOAT = clearcoat;
	CLEARCOAT_ROUGHNESS = 0.1;
	EMISSION = emission_color * emission_energy;
}
