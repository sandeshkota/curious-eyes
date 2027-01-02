shader_type canvas_item;
// Expand the draw quad to leave room for the outside-alpha silhouette outline.
// Sampling remains in the original texture; transparent pixels stay transparent.
uniform vec4 outline_color : source_color = vec4(1.0, 0.96, 0.81, 1.0);
uniform vec4 shadow_color : source_color = vec4(0.29, 0.39, 0.29, 1.0);
uniform float outline_px = 6.0;
varying vec4 vertex_tint;
void vertex() {
	vertex_tint = COLOR;
	VERTEX *= vec2(1.0) + TEXTURE_PIXEL_SIZE * outline_px * 3.0;
}
void fragment() {
	vec2 uv = (UV - vec2(0.5)) * (vec2(1.0) + TEXTURE_PIXEL_SIZE * outline_px * 3.0) + vec2(0.5);
	vec4 base = vec4(0.0);
	if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
		base = texture(TEXTURE, uv);
	}
	float outer = 0.0;
	float inner = 0.0;
	for (int i = 0; i < 12; i++) {
		float a = float(i) * 6.2831853 / 12.0;
		vec2 d = vec2(cos(a), sin(a)) * TEXTURE_PIXEL_SIZE * outline_px;
		vec2 p = uv + d;
		if (all(greaterThanEqual(p, vec2(0.0))) && all(lessThanEqual(p, vec2(1.0)))) {
			inner = max(inner, texture(TEXTURE, p).a);
		}
		p = uv + d * 1.45;
		if (all(greaterThanEqual(p, vec2(0.0))) && all(lessThanEqual(p, vec2(1.0)))) {
			outer = max(outer, texture(TEXTURE, p).a);
		}
	}
	float border = max(inner, base.a);
	float a = max(outer, border);
	// Alpha composite from shadow, cream edge, then original art.
	vec3 rgb = mix(shadow_color.rgb, outline_color.rgb, clamp(border / max(a, 0.001), 0.0, 1.0));
	rgb = mix(rgb, base.rgb, clamp(base.a / max(a, 0.001), 0.0, 1.0));
	COLOR = vec4(rgb, a) * vertex_tint;
}
