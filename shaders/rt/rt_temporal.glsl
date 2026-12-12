#[compute]
#version 450

// Temporal accumulation of the ray traced reflections. History is reprojected with the
// surface motion computed by the trace pass and clamped to the current 3x3
// neighbourhood, so glossy reflections converge without smearing when things move.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D raw_tex;    // this frame's single sample
layout(set = 0, binding = 1) uniform sampler2D mv_tex;     // xy: previous uv, z: blend, w: history valid
layout(set = 0, binding = 2) uniform sampler2D hist_tex;   // previous accumulated (linear)
layout(set = 0, binding = 3, rgba16f) uniform restrict writeonly image2D out_img;

layout(push_constant, std430) uniform Push {
	vec2 size;
	vec2 pad;
} pc;

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(pc.size);
	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	vec4 raw = texelFetch(raw_tex, px, 0);
	vec4 mv = texelFetch(mv_tex, px, 0);
	if (mv.w < 0.5 || mv.z >= 0.999) {
		imageStore(out_img, px, raw);
		return;
	}
	vec4 mn = raw;
	vec4 mx = raw;
	vec4 m1 = vec4(0.0);
	vec4 m2 = vec4(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec4 c = texelFetch(raw_tex, clamp(px + ivec2(x, y), ivec2(0), sz - 1), 0);
			mn = min(mn, c);
			mx = max(mx, c);
			m1 += c;
			m2 += c * c;
		}
	}
	// variance box, never tighter than min/max of the neighbourhood (sparse hits on thin
	// bright things must survive)
	m1 /= 9.0;
	vec4 sd = sqrt(max(m2 / 9.0 - m1 * m1, vec4(0.0)));
	vec4 lo = min(mn, m1 - sd * 1.5);
	vec4 hi = max(mx, m1 + sd * 1.5);
	vec4 h = textureLod(hist_tex, mv.xy, 0.0);
	h = clamp(h, lo, hi);
	imageStore(out_img, px, mix(h, raw, mv.z));
}
