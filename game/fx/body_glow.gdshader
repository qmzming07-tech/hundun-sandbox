shader_type canvas_item;
// 人物描边：临近门槛与突破前后身上的余光。只在贴图轮廓外补一圈不透明像素，弱的时候断成点。
uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform bool flash = false;
uniform vec4 moon : source_color = vec4(0.910, 0.867, 0.800, 1.0);
uniform vec4 glow : source_color = vec4(0.549, 0.878, 0.784, 1.0);
uniform vec4 ink : source_color = vec4(0.055, 0.043, 0.039, 1.0);
uniform vec4 teal : source_color = vec4(0.247, 0.647, 0.588, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 px = TEXTURE_PIXEL_SIZE;
	if (c.a > 0.5) {
		COLOR = flash ? ink : c;
	} else {
		float n = max(max(texture(TEXTURE, UV + vec2(px.x, 0.0)).a, texture(TEXTURE, UV - vec2(px.x, 0.0)).a),
			max(texture(TEXTURE, UV + vec2(0.0, px.y)).a, texture(TEXTURE, UV - vec2(0.0, px.y)).a));
		float h = hash(floor(UV / px) + floor(TIME * 7.0));
		if (n > 0.5 && h < strength * 1.15) {
			COLOR = strength > 0.8 ? moon : (strength > 0.45 ? glow : teal);
		} else {
			COLOR = c;
		}
	}
}
