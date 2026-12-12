#[compute]
#version 450

// Keeps the opaque-only depth (before glass and other transparent surfaces) for the
// ray traced reflection pass that runs after the transparent pass.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D depth_tex;
layout(set = 0, binding = 1, r32f) uniform restrict writeonly image2D out_img;

layout(push_constant, std430) uniform Push {
	vec2 size;
	vec2 pad;
} pc;

void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= int(pc.size.x) || p.y >= int(pc.size.y)) {
		return;
	}
	imageStore(out_img, p, vec4(texelFetch(depth_tex, p, 0).r));
}
