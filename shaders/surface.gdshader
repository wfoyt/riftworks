shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/common.gdshaderinc"

// 0 ceramic wall (rift-capable), 1 ceramic floor (rift-capable), 2 brushed metal,
// 3 polished terrazzo floor, 4 ceiling coffers, 5 glossy trim, 6 raw concrete
uniform int style = 0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float rough_mul = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 panel_hgrad(vec2 uv, vec2 size, float seam, float bevel) {
	vec2 f = fract(uv / size) * size;
	vec2 d = min(f, size - f);
	vec2 s = vec2(f.x < size.x * 0.5 ? 1.0 : -1.0, f.y < size.y * 0.5 ? 1.0 : -1.0);
	float a = seam * 0.5;
	float e;
	vec2 ge;
	if (d.x < d.y) {
		e = d.x;
		ge = vec2(s.x, 0.0);
	} else {
		e = d.y;
		ge = vec2(0.0, s.y);
	}
	float t = clamp((e - a) / bevel, 0.0, 1.0);
	float h = t * t * (3.0 - 2.0 * t);
	float dh = 6.0 * t * (1.0 - t) / bevel;
	return vec3(h, dh * ge);
}

// Small round bolt heads near the corners of a panel.
vec3 bolts(vec2 uv, vec2 size, float inset, float radius) {
	vec2 f = fract(uv / size) * size;
	vec2 c = vec2(f.x < size.x * 0.5 ? inset : size.x - inset, f.y < size.y * 0.5 ? inset : size.y - inset);
	vec2 r = f - c;
	float d = length(r);
	float t = clamp(1.0 - d / radius, 0.0, 1.0);
	float h = sqrt(t);
	vec2 g = d > 1e-4 ? -r / (d * radius) * (0.5 / max(sqrt(t), 0.05)) : vec2(0.0);
	return vec3(h, g * step(0.001, t));
}

void fragment() {
	if (portal_should_clip(wpos, CAMERA_POSITION_WORLD)) {
		discard;
	}
	vec3 T;
	vec3 Bt;
	int axis;
	vec3 N = normalize(wnrm);
	vec2 uv = box_uv(wpos, N, T, Bt, axis);
	float plane_c = dot(wpos, abs(N));
	float fw = max(length(dFdx(uv)), length(dFdy(uv)));
	float detail = 1.0 - smoothstep(0.004, 0.03, fw);

	vec3 alb = vec3(0.8);
	float rough = 0.5;
	float metal = 0.0;
	float spec = 0.5;
	float ao = 1.0;
	float cc = 0.0;
	float ccr = 0.3;
	vec2 grad = vec2(0.0);
	float depth = 0.0;

	if (style == 0 || style == 1) {
		bool fl = style == 1;
		vec2 psize = fl ? vec2(1.0, 1.0) : vec2(1.0, 1.0);
		// stagger every other row on walls a little for a hand-laid look
		vec2 puv = uv;
		float bevel = max(0.010, fw * 1.5);
		vec3 hg = panel_hgrad(puv, psize, 0.010, bevel);
		vec2 pid = floor(puv / psize);
		float r = hash12(pid + vec2(float(axis) * 31.0, floor(plane_c * 2.0) * 7.0));
		float r2 = hash12(pid * 1.7 + 3.1);
		float speck = vnoise(uv * 180.0) * detail;
		float cloud = fbm3(uv * 1.3 + r * 10.0);
		vec3 base = fl ? vec3(0.60, 0.60, 0.585) : vec3(0.83, 0.82, 0.79);
		alb = base * (0.95 + 0.07 * r) * (0.96 + 0.06 * cloud) * (0.985 + 0.03 * speck);
		// faint grime collecting toward panel edges
		vec2 f = fract(puv / psize) * psize;
		vec2 dd = min(f, psize - f);
		float edge = 1.0 - smoothstep(0.0, 0.12, min(dd.x, dd.y));
		alb *= 1.0 - 0.06 * edge * fbm3(uv * 9.0 + r2 * 5.0);
		ao = mix(0.25, 1.0, hg.x);
		rough = (fl ? 0.42 : 0.34) + 0.08 * (r2 - 0.5) + 0.12 * (fbm3(uv * 6.0 + 7.0) - 0.5) * detail;
		rough = mix(0.85, rough, hg.x);
		cc = fl ? 0.12 : 0.35;
		ccr = 0.12 + 0.1 * r2;
		grad = hg.yz;
		depth = 0.004;
	} else if (style == 2) {
		vec2 psize = vec2(2.4, 1.2);
		vec2 puv = uv;
		float bevel = max(0.006, fw * 1.5);
		vec3 hg = panel_hgrad(puv, psize, 0.014, bevel);
		vec3 bt = bolts(puv, psize, 0.07, 0.018);
		vec2 pid = floor(puv / psize);
		float r = hash12(pid + vec2(float(axis) * 13.0, floor(plane_c * 2.0) * 5.0));
		float brushed = mix(0.5, vnoise(vec2(uv.x * 3.0, uv.y * 420.0) + r * 50.0), detail);
		float smudge = fbm(uv * 1.7 + r * 20.0);
		alb = vec3(0.085, 0.09, 0.10) * (0.85 + 0.3 * r) * (0.9 + 0.2 * brushed);
		metal = 0.7;
		rough = 0.30 + 0.18 * smudge + 0.08 * (brushed - 0.5) + 0.08 * r;
		ao = mix(0.2, 1.0, hg.x);
		rough = mix(0.8, rough, hg.x);
		grad = hg.yz + bt.yz * 0.004 / 0.003;
		depth = 0.003;
		alb = mix(alb, vec3(0.35, 0.34, 0.32), bt.x * 0.6);
	} else if (style == 3) {
		vec2 psize = vec2(2.0, 2.0);
		float bevel = max(0.004, fw * 1.5);
		vec3 hg = panel_hgrad(uv, psize, 0.006, bevel);
		vec2 cid;
		float vd = voronoi(uv * 55.0, cid);
		float chip = (1.0 - smoothstep(0.12, 0.2, vd)) * step(0.55, hash12(cid));
		float ct = hash12(cid + 5.3);
		vec2 cid2;
		float vd2 = voronoi(uv * 9.0 + 3.7, cid2);
		float chip2 = (1.0 - smoothstep(0.08, 0.13, vd2)) * step(0.85, hash12(cid2));
		float mott = fbm(uv * 0.6);
		vec3 base = vec3(0.055, 0.057, 0.062) * (0.78 + 0.45 * mott);
		vec3 chipc = mix(vec3(0.55, 0.55, 0.53), vec3(0.78, 0.74, 0.66), ct);
		alb = mix(base, chipc, chip * 0.35 * detail + chip2 * 0.45);
		float wet = smoothstep(0.42, 0.62, fbm(uv * 0.35 + 11.0));
		float smear = fbm(uv * 3.5 + 2.0);
		rough = mix(0.11 + 0.1 * smear, 0.03, wet);
		ao = mix(0.35, 1.0, hg.x);
		rough = mix(0.7, rough, hg.x);
		grad = hg.yz;
		depth = 0.002;
		spec = 0.55;
	} else if (style == 4) {
		vec2 psize = vec2(1.5, 1.5);
		float bevel = max(0.05, fw * 1.5);
		vec3 hg = panel_hgrad(uv, psize, 0.08, bevel);
		float n = fbm3(uv * 2.0);
		alb = vec3(0.045, 0.047, 0.052) * (0.85 + 0.3 * n);
		rough = 0.55 + 0.15 * n;
		ao = mix(0.1, 1.0, hg.x);
		grad = hg.yz;
		depth = 0.02;
		metal = 0.2;
	} else if (style == 5) {
		alb = vec3(0.035, 0.036, 0.04);
		rough = 0.16 + 0.1 * fbm3(uv * 4.0);
		metal = 0.4;
		cc = 0.6;
		ccr = 0.05;
	} else {
		vec2 tsize = vec2(1.2, 0.6);
		vec2 f = fract(uv / tsize) * tsize - tsize * 0.5;
		float hole = 1.0 - smoothstep(0.012, 0.022, length(f));
		vec3 hg = panel_hgrad(uv, vec2(2.4, 1.2), 0.008, max(0.006, fw * 1.5));
		float n = fbm(uv * 0.9);
		float stain = fbm(vec2(uv.x * 2.0, uv.y * 0.25) + 3.0);
		alb = vec3(0.26, 0.255, 0.245) * (0.75 + 0.4 * n) * (1.0 - 0.18 * stain);
		alb *= 1.0 - 0.6 * hole * detail;
		rough = 0.78 + 0.15 * n;
		ao = mix(0.5, 1.0, hg.x) * (1.0 - 0.5 * hole * detail);
		grad = hg.yz;
		depth = 0.003;
	}

	vec3 nw = normalize(N - depth * detail * (grad.x * T + grad.y * Bt));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = alb * tint;
	ROUGHNESS = clamp(rough * rough_mul, 0.02, 1.0);
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	CLEARCOAT = cc;
	CLEARCOAT_ROUGHNESS = ccr;
}
