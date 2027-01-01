shader_type canvas_item;
uniform vec4 silhouette_tint : source_color = vec4(0.15, 0.20, 0.16, 1.0);
void fragment() {
	COLOR = vec4(silhouette_tint.rgb, COLOR.a * silhouette_tint.a);
}
