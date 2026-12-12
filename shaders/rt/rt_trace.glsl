#[compute]
#version 460
#extension GL_EXT_ray_query : require

// Hardware ray traced reflections (ray queries against the chamber TLAS).
// Every chamber box / prop is an instance of one unit-cube BLAS; the instance custom
// index is the material id and the primitive index gives the cube face.
// Hits that are visible on screen reuse the fully lit frame, off-screen hits are shaded
// from the material/light tables with ray traced shadows.

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;    // resolved frame (after transparents)
layout(set = 0, binding = 1) uniform sampler2D depth_tex;    // opaque-only depth (copied at POST_SKY)
layout(set = 0, binding = 2) uniform sampler2D nr_tex;
layout(set = 0, binding = 3) uniform accelerationStructureEXT tlas;
layout(set = 0, binding = 4, std430) restrict readonly buffer Mats { vec4 mats[]; };
layout(set = 0, binding = 5, std430) restrict readonly buffer Lights { vec4 lights[]; };
layout(set = 0, binding = 6, rgba16f) uniform restrict writeonly image2D refl_img;   // raw sample (this frame)
layout(set = 0, binding = 7, rgba32f) uniform restrict writeonly image2D mv_img;     // reprojection for the temporal pass
layout(set = 0, binding = 10) uniform sampler2D hdepth_tex;  // depth (previous frame)
layout(set = 0, binding = 8, std140) uniform Params {
	mat4 inv_proj;
	mat4 inv_view;   // camera -> world
	mat4 view;       // world -> camera
	mat4 proj;
	vec4 cam_pos;     // w: frame index
	vec4 sun_dir;     // xyz: direction the light travels, w: enabled
	vec4 sun_color;   // rgb premultiplied by energy
	vec4 ambient;     // rgb
	vec4 size;        // xy: pixels, z: light count, w: max roughness
	vec4 misc;        // x: strength, y: y flip, z: debug mode, w: area light scale
	mat4 prev_vp;     // previous frame view-projection (zero = no history)
	mat4 rift_xf0;    // space in front of rift 0 -> space out of rift 1
	mat4 rift_xf1;
	vec4 rift_plane0; // exit plane for rays entering rift 0 (normal, d)
	vec4 rift_plane1;
	vec4 rift_info;   // x/y: material id of rift 0/1, z: linked, w: debug temporal alpha
} P;

const vec3 FACE_N[6] = vec3[](vec3(1, 0, 0), vec3(-1, 0, 0), vec3(0, 1, 0), vec3(0, -1, 0), vec3(0, 0, 1), vec3(0, 0, -1));

vec3 fetch_color(ivec2 p) {
	return texelFetch(color_tex, p, 0).rgb;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 to_ndc(vec2 uv) {
	vec2 n = uv * 2.0 - 1.0;
	if (P.misc.y > 0.5) {
		n.y = -n.y;
	}
	return n;
}

vec3 view_from_depth(vec2 uv, float depth) {
	vec4 v = P.inv_proj * vec4(to_ndc(uv), depth, 1.0);
	return v.xyz / v.w;
}

bool trace_hit(vec3 o, vec3 d, float tmin, out vec3 hp, out vec3 hn, out int mid) {
	rayQueryEXT rq;
	rayQueryInitializeEXT(rq, tlas, gl_RayFlagsOpaqueEXT, 0xFF, o, tmin, d, 200.0);
	while (rayQueryProceedEXT(rq)) {
	}
	if (rayQueryGetIntersectionTypeEXT(rq, true) != gl_RayQueryCommittedIntersectionTriangleEXT) {
		hp = o + d * 200.0;
		hn = -d;
		mid = -1;
		return false;
	}
	float t = rayQueryGetIntersectionTEXT(rq, true);
	int prim = rayQueryGetIntersectionPrimitiveIndexEXT(rq, true);
	mid = rayQueryGetIntersectionInstanceCustomIndexEXT(rq, true);
	mat4x3 o2w = rayQueryGetIntersectionObjectToWorldEXT(rq, true);
	hn = normalize(o2w * vec4(FACE_N[clamp(prim / 2, 0, 5)], 0.0));
	if (dot(hn, d) > 0.0) {
		hn = -hn;
	}
	hp = o + d * t;
	return true;
}

bool unoccluded(vec3 p, vec3 dir, float tmax) {
	rayQueryEXT q;
	rayQueryInitializeEXT(q, tlas, gl_RayFlagsTerminateOnFirstHitEXT | gl_RayFlagsOpaqueEXT, 0xFF, p, 0.001, dir, tmax);
	while (rayQueryProceedEXT(q)) {
	}
	return rayQueryGetIntersectionTypeEXT(q, true) == gl_RayQueryCommittedIntersectionNoneEXT;
}

// lights: 5 x vec4 per area light
//   [0] centre.xyz, energy   [1] half-u.xyz, normal.x   [2] half-v.xyz, normal.y
//   [3] colour.rgb, normal.z [4] range, attenuation exponent
// Matches Godot's falloff: pow(d, -attenuation) with a smooth range window.
float g_amb = 1.0;

vec3 shade(vec3 p, vec3 n, int mid) {
	vec4 a = mats[mid * 2];
	vec4 e = mats[mid * 2 + 1];
	vec3 irr = P.ambient.rgb * g_amb;
	int lc = int(P.size.z);
	vec3 po = p + n * 0.02;
	for (int i = 0; i < lc; i++) {
		vec4 c0 = lights[i * 5];
		vec4 c1 = lights[i * 5 + 1];
		vec4 c2 = lights[i * 5 + 2];
		vec4 c3 = lights[i * 5 + 3];
		vec4 c4 = lights[i * 5 + 4];
		vec3 ln = vec3(c1.w, c2.w, c3.w);
		vec3 d = p - c0.xyz;
		if (dot(d, ln) <= 0.0) {
			continue;
		}
		float uu = dot(c1.xyz, c1.xyz);
		float vv = dot(c2.xyz, c2.xyz);
		float su = clamp(dot(d, c1.xyz) / max(uu, 1e-6), -1.0, 1.0);
		float sv = clamp(dot(d, c2.xyz) / max(vv, 1e-6), -1.0, 1.0);
		vec3 q = c0.xyz + c1.xyz * su + c2.xyz * sv;
		vec3 L = q - p;
		float dist2 = max(dot(L, L), 1e-4);
		L *= inversesqrt(dist2);
		float ndl = dot(n, L);
		if (ndl <= 0.0) {
			continue;
		}
		float dist = sqrt(dist2);
		float lnl = max(dot(ln, -L), 0.0);
		float win = clamp(1.0 - pow(dist / max(c4.x, 0.1), 4.0), 0.0, 1.0);
		float atten = pow(max(dist, 0.25), -c4.y) * win * win;
		vec3 contrib = c3.rgb * c0.w * ndl * lnl * atten;
		if (dot(contrib, vec3(0.33)) > 0.002 && !unoccluded(po, L, dist - 0.08)) {
			continue;
		}
		irr += contrib * P.misc.w;
	}
	if (P.sun_dir.w > 0.5) {
		float ndl = max(dot(n, -P.sun_dir.xyz), 0.0);
		if (ndl > 0.0 && unoccluded(po, -P.sun_dir.xyz, 400.0)) {
			irr += P.sun_color.rgb * ndl;
		}
	}
	return e.rgb + a.rgb * irr;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(P.size.xy);
	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	vec2 uv = (vec2(px) + 0.5) / vec2(sz);
	float depth = texelFetch(depth_tex, px, 0).r;
	if (int(P.misc.z + 0.5) != 0 || depth <= 0.0000001) {
		imageStore(mv_img, px, vec4(0.0, 0.0, 1.0, 0.0));
	}
	vec4 nr = texelFetch(nr_tex, px, 0);
	float rough = nr.w;
	if (rough > 0.5) {
		rough = 1.0 - rough;
	}
	rough /= (127.0 / 255.0);
	vec3 vpos = view_from_depth(uv, depth);
	vec3 wp = (P.inv_view * vec4(vpos, 1.0)).xyz;
	int dbg = int(P.misc.z + 0.5);
	if (dbg == 5) {
		imageStore(refl_img, px, vec4(fract(depth * 200.0), nr.x, nr.w, 1.0));
		return;
	}
	if (dbg == 6) {
		imageStore(refl_img, px, vec4(fetch_color(px), 1.0));
		return;
	}
	if (dbg == 7) {
		imageStore(refl_img, px, vec4(fract(abs(vpos) * 0.25), 1.0));
		return;
	}
	if (dbg == 1) {
		// world position check: coordinates as colour bands (2 m period)
		vec3 c = fract(wp * 0.5 + 0.25);
		c = c * c * 0.6;
		float line = 0.0;
		imageStore(refl_img, px, vec4(c + vec3(line * 2.0), 1.0));
		return;
	}
	if (depth <= 0.0000001 || rough > P.size.w || -vpos.z > 250.0) {
		imageStore(refl_img, px, vec4(0.0));
		imageStore(mv_img, px, vec4(0.0, 0.0, 1.0, 0.0));
		return;
	}
	vec3 vn = normalize(nr.xyz * 2.0 - 1.0);
	vec3 wn = normalize(mat3(P.inv_view) * vn);
	vec3 V = normalize(wp - P.cam_pos.xyz);
	if (dot(wn, -V) < 0.0) {
		wn = -wn;
	}
	// The chambers are axis-aligned: pull micro-normal detail (terrazzo chips, brushed
	// metal) most of the way back to the face normal so thin bright things (lasers,
	// light blades) reflect as clean streaks instead of speckle.
	vec3 an = abs(wn);
	vec3 axis = an.x > an.y && an.x > an.z ? vec3(sign(wn.x), 0, 0) : (an.y > an.z ? vec3(0, sign(wn.y), 0) : vec3(0, 0, sign(wn.z)));
	float close = smoothstep(0.94, 0.995, dot(wn, axis));
	wn = normalize(mix(wn, axis, 0.75 * close));
	vec3 R = reflect(V, wn);
	// glossy lobe: per-pixel jitter, smoothed by the composite pass
	vec2 seed = vec2(px) + vec2(7.13, 3.71) * P.cam_pos.w;
	float r1 = hash12(seed);
	float r2 = hash12(seed + 17.31);
	float r3 = hash12(seed + 41.7);
	vec3 jit = normalize(vec3(r1, r2, r3) * 2.0 - 1.0 + 1e-4);
	R = normalize(R + jit * rough * rough * 0.9);
	if (dot(R, wn) < 0.02) {
		R = normalize(R + wn * (0.02 - dot(R, wn)));
	}
	float NdotV = clamp(dot(wn, -V), 0.0, 1.0);
	float F = 0.04 + 0.96 * pow(1.0 - NdotV, 5.0);
	// rough surfaces fade out, grazing fresnel is softened by roughness (energy loss)
	F *= mix(1.0, 0.35, rough);
	float w = F * (1.0 - smoothstep(P.size.w * 0.5, P.size.w, rough));

	vec3 origin = wp + wn * (0.004 + 0.0015 * -vpos.z);
	vec3 hp, hn;
	int mid;
	bool hit = trace_hit(origin, R, 0.002, hp, hn, mid);
	// rays that enter a linked rift continue out of the other one
	for (int hop = 0; hop < 2 && hit && P.rift_info.z > 0.5 && (mid == int(P.rift_info.x) || mid == int(P.rift_info.y)); hop++) {
		bool first = mid == int(P.rift_info.x);
		mat4 T = first ? P.rift_xf0 : P.rift_xf1;
		vec4 pl = first ? P.rift_plane0 : P.rift_plane1;
		vec3 o2 = (T * vec4(hp, 1.0)).xyz;
		vec3 d2 = normalize(mat3(T) * R);
		float dn = dot(d2, pl.xyz);
		float sd = dot(pl.xyz, o2) - pl.w;
		o2 += d2 * max(0.0, (0.04 - sd) / max(dn, 0.05));
		R = d2;
		hit = trace_hit(o2, R, 0.0, hp, hn, mid);
	}
	vec3 col = vec3(0.0);
	if (hit) {
		if (dbg == 2) {
			col = hn * 0.5 + 0.5;
			imageStore(refl_img, px, vec4(col, 1.0));
			return;
		}
		bool on_screen = false;
		if (dbg != 3) {
			vec4 hv = P.view * vec4(hp, 1.0);
			vec4 clip = P.proj * vec4(hv.xyz, 1.0);
			if (clip.w > 0.0 && hv.z < -0.05) {
				vec2 ndc = clip.xy / clip.w;
				if (P.misc.y > 0.5) {
					ndc.y = -ndc.y;
				}
				vec2 suv = ndc * 0.5 + 0.5;
				if (all(greaterThan(suv, vec2(0.002))) && all(lessThan(suv, vec2(0.998)))) {
					float sd = textureLod(depth_tex, suv, 0.0).r;
					vec3 sv = view_from_depth(suv, sd);
					if (abs(sv.z - hv.z) < 0.05 + 0.012 * abs(hv.z)) {
						col = fetch_color(clamp(ivec2(suv * vec2(sz)), ivec2(0), sz - 1));
						on_screen = true;
					}
				}
			}
		}
		if (dbg == 9) {
			// calibration: screen vs analytic luminance of the same hit
			g_amb = 0.0;
			vec3 an = shade(hp, hn, mid);
			const vec3 LW = vec3(0.2126, 0.7152, 0.0722);
			imageStore(refl_img, px, vec4(dot(col, LW), dot(an, LW), float(mid), on_screen ? 1.0 : 0.0));
			return;
		}
		if (!on_screen) {
			col = shade(hp, hn, mid);
		}
		col *= mats[mid * 2 + 1].w;
		if (dbg == 4) {
			col = on_screen ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			imageStore(refl_img, px, vec4(col, 1.0));
			return;
		}
	} else {
		col = P.ambient.rgb * 0.5;
		if (dbg == 9) {
			imageStore(refl_img, px, vec4(0.0));
			return;
		}
	}
	if (dbg >= 2 && dbg != 9) {
		imageStore(refl_img, px, vec4(col, 1.0));
		return;
	}
	// firefly suppression: one ray per pixel on a wide lobe must not spike
	float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
	float maxl = mix(40.0, 2.5, smoothstep(0.06, 0.4, rough));
	col *= min(1.0, maxl / max(lum, 1e-4));
	vec4 cur = vec4(col * w * P.misc.x, w);

	// reprojection for the temporal pass (glossy only; mirror-like surfaces use the fresh sample)
	float alpha = rough < 0.03 ? 1.0 : mix(0.14, 0.04, smoothstep(0.03, 0.25, rough));
	if (P.rift_info.w > 0.0) {
		alpha = P.rift_info.w;
	}
	vec4 mv = vec4(0.0, 0.0, 1.0, 0.0);
	if (alpha < 1.0) {
		vec4 pc = P.prev_vp * vec4(wp, 1.0);
		if (pc.w > 0.0) {
			vec3 pn = pc.xyz / pc.w;
			vec2 puv = pn.xy * 0.5 + 0.5;
			if (all(greaterThan(puv, vec2(0.0))) && all(lessThan(puv, vec2(1.0)))) {
				float hd = textureLod(hdepth_tex, puv, 0.0).r;
				if (abs(hd - pn.z) < 0.03 * pn.z) {
					mv = vec4(puv, alpha, 1.0);
				}
			}
		}
	}
	imageStore(mv_img, px, mv);
	imageStore(refl_img, px, cur);
}
