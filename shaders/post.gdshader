shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float vignette = 0.32;
uniform float grain = 0.025;
uniform float aberration = 0.0012;
uniform float damage = 0.0;
uniform vec3 tint = vec3(1.0);

float rnd(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233)) + TIME * 13.17) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float r2 = dot(c, c);
	vec2 off = c * r2 * aberration * 12.0;
	vec3 col;
	col.r = textureLod(screen_tex, uv + off, 0.0).r;
	col.g = textureLod(screen_tex, uv, 0.0).g;
	col.b = textureLod(screen_tex, uv - off, 0.0).b;
	float v = smoothstep(0.95, 0.15, length(c * vec2(1.0, 0.85)));
	col *= mix(1.0 - vignette, 1.0, v);
	col += (rnd(uv * 1000.0) - 0.5) * grain;
	col = mix(col, vec3(0.6, 0.05, 0.02) + col * 0.3, damage * (1.0 - v * 0.6));
	COLOR = vec4(col * tint, 1.0);
}
