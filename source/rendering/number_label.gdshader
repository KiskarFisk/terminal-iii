// Number labels drawn as one instanced mesh: each instance's number (INSTANCE_CUSTOM.r) is
// lettered in the VGA font ROM, as Sign draws a label, so hundreds of labels are one draw.
shader_type spatial;

// 16 x 16 glyphs of 8 x 16 pixels, code page 437 order.
uniform sampler2D font_rom : filter_nearest;
uniform vec3 ink : source_color;
uniform vec3 background : source_color;
uniform int digits = 4;

varying flat int number;

void vertex() {
	number = int(round(INSTANCE_CUSTOM.r));
}

void fragment() {
	int column = min(int(UV.x * float(digits)), digits - 1);
	int place = 1;
	for (int i = column + 1; i < digits; i++) {
		place *= 10;
	}
	int code = 48 + (number / place) % 10;
	ivec2 local = ivec2(int(fract(UV.x * float(digits)) * 8.0), int(UV.y * 16.0));
	ivec2 texel = ivec2((code % 16) * 8 + local.x, (code / 16) * 16 + local.y);
	bool lit = texelFetch(font_rom, texel, 0).r > 0.5;
	ALBEDO = lit ? ink : background;
	ROUGHNESS = 0.9;
}
