// Shared helpers for every world material.
// Rift (portal) virtual cameras sit "behind" the exit rift's wall. Every world
// material discards fragments behind the exit plane when it is being rendered by
// one of those cameras, which acts like an oblique near plane.

global uniform vec4 portal_clip_a;
global uniform vec4 portal_clip_b;
global uniform vec3 portal_cam_a1;
global uniform vec3 portal_cam_a2;
global uniform vec3 portal_cam_a3;
global uniform vec3 portal_cam_b1;
global uniform vec3 portal_cam_b2;
global uniform vec3 portal_cam_b3;

bool portal_should_clip(vec3 wp, vec3 cam) {
	const float EPS = 0.003;
	float da = min(min(distance(cam, portal_cam_a1), distance(cam, portal_cam_a2)), distance(cam, portal_cam_a3));
	if (da < EPS && dot(portal_clip_a.xyz, wp) < portal_clip_a.w) {
		return true;
	}
	float db = min(min(distance(cam, portal_cam_b1), distance(cam, portal_cam_b2)), distance(cam, portal_cam_b3));
	if (db < EPS && dot(portal_clip_b.xyz, wp) < portal_clip_b.w) {
		return true;
	}
	return false;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.13, 9.71);
		a *= 0.5;
	}
	return v;
}

float fbm3(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.07 + vec2(5.3, 11.9);
		a *= 0.5;
	}
	return v;
}

// Voronoi distance to nearest feature point (cells of size 1).
float voronoi(vec2 p, out vec2 cell_id) {
	vec2 n = floor(p);
	vec2 f = fract(p);
	float md = 8.0;
	cell_id = n;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash22(n + g);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				cell_id = n + g;
			}
		}
	}
	return sqrt(md);
}

// Box-face planar mapping for axis aligned geometry.
// Returns uv (meters) and the world tangent / bitangent along +u / +v.
vec2 box_uv(vec3 wp, vec3 wn, out vec3 T, out vec3 B, out int axis) {
	vec3 an = abs(wn);
	if (an.x >= an.y && an.x >= an.z) {
		axis = 0;
		float s = wn.x >= 0.0 ? -1.0 : 1.0;
		T = vec3(0.0, 0.0, s);
		B = vec3(0.0, 1.0, 0.0);
		return vec2(wp.z * s, wp.y);
	} else if (an.y >= an.z) {
		axis = 1;
		T = vec3(1.0, 0.0, 0.0);
		B = vec3(0.0, 0.0, 1.0);
		return vec2(wp.x, wp.z);
	} else {
		axis = 2;
		float s = wn.z >= 0.0 ? 1.0 : -1.0;
		T = vec3(s, 0.0, 0.0);
		B = vec3(0.0, 1.0, 0.0);
		return vec2(wp.x * s, wp.y);
	}
}

// Height profile of a grid of panels: 1 on the panel face, 0 inside the seam.
float panel_profile(vec2 uv, vec2 size, float seam, float bevel) {
	vec2 f = fract(uv / size) * size;
	vec2 d = min(f, size - f);
	float e = min(d.x, d.y);
	return smoothstep(seam * 0.5, seam * 0.5 + bevel, e);
}
