#[compute]
#version 450

// Edge-aware, roughness-scaled gather of the ray traced reflection buffer, added to the
// resolved frame after the transparent pass. Pixels where a transparent surface wrote
// depth after the trace (glass) are left alone.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, rgba16f) uniform restrict image2D color_img;
layout(set = 0, binding = 1) uniform sampler2D refl_tex;
layout(set = 0, binding = 2) uniform sampler2D tdepth_tex;
layout(set = 0, binding = 3) uniform sampler2D nr_tex;
layout(set = 0, binding = 4) uniform sampler2D depth_tex;

layout(push_constant, std430) uniform Push {
	vec2 size;
	float radius;
	float debug;
} pc;

const vec2 TAPS[12] = vec2[](
	vec2(-0.326, -0.406), vec2(-0.840, -0.074), vec2(-0.696, 0.457),
	vec2(-0.203, 0.621), vec2(0.962, -0.195), vec2(0.473, -0.480),
	vec2(0.519, 0.767), vec2(0.185, -0.893), vec2(0.507, 0.064),
	vec2(0.896, 0.412), vec2(-0.322, -0.933), vec2(-0.792, -0.598)
);

float decode_rough(float w) {
	if (w > 0.5) {
		w = 1.0 - w;
	}
	return w / (127.0 / 255.0);
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(pc.size);
	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	vec4 c = imageLoad(color_img, px);
	vec4 r0 = texelFetch(refl_tex, px, 0);
	if (pc.debug > 0.5) {
		imageStore(color_img, px, vec4(r0.rgb, c.a));
		return;
	}
	if (r0.a <= 0.0001) {
		return;
	}
	float d0 = texelFetch(tdepth_tex, px, 0).r;
	float dnow = texelFetch(depth_tex, px, 0).r;
	if (abs(dnow - d0) > max(d0 * 0.001, 1e-7)) {
		return;
	}
	vec4 nr0 = texelFetch(nr_tex, px, 0);
	vec3 n0 = nr0.xyz * 2.0 - 1.0;
	float rough = decode_rough(nr0.w);
	float rad = 1.5 + rough * pc.radius;
	vec3 sum = r0.rgb;
	float wsum = 1.0;
	float rot = fract(sin(dot(vec2(px), vec2(12.9898, 78.233))) * 43758.5453) * 6.2831;
	mat2 rm = mat2(cos(rot), -sin(rot), sin(rot), cos(rot));
	for (int i = 0; i < 12; i++) {
		vec2 o = rm * TAPS[i] * rad;
		ivec2 q = clamp(px + ivec2(round(o)), ivec2(0), sz - 1);
		vec4 rq = texelFetch(refl_tex, q, 0);
		vec3 nq = texelFetch(nr_tex, q, 0).xyz * 2.0 - 1.0;
		float dq = texelFetch(tdepth_tex, q, 0).r;
		float wn = pow(max(dot(n0, nq), 0.0), 32.0);
		// reversed-z depth: relative difference of 1/z
		float wd = exp(-abs(dq - d0) / max(d0 * 0.015, 1e-7));
		float w = wn * wd * step(0.0001, rq.a);
		sum += rq.rgb * w;
		wsum += w;
	}
	vec3 refl = sum / wsum;
	imageStore(color_img, px, vec4(c.rgb + refl, c.a));
}
