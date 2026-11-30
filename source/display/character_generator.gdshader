// Character generator. Produces one raster frame of single-channel intensity from
// video text memory (cell_codes, cell_attributes) and a font ROM image, as text-mode display hardware did.
shader_type canvas_item;
render_mode unshaded;

// 64 x 32 texels each: the code page 437 character code, and the attribute bits.
uniform sampler2D cell_codes : filter_nearest;
uniform sampler2D cell_attributes : filter_nearest;
// 16 x 16 glyphs, 8 pixels wide, cell_size.y pixels tall, code page 437 order.
uniform sampler2D font_rom : filter_nearest;
uniform ivec2 cell_size = ivec2(8, 16);
uniform ivec2 grid_size = ivec2(64, 32);
// MDA: the ninth pixel column repeats the eighth for codes 0xC0-0xDF, else it is blank.
uniform bool ninth_column_repeat = false;
uniform ivec2 cursor_cell = ivec2(0, 0);
uniform bool cursor_lit = true;
uniform bool blink_lit = true;
uniform float normal_level = 0.70;
uniform float intense_level = 1.0;

bool glyph_bit(int code, int column, int row) {
	ivec2 texel = ivec2((code % 16) * 8 + column, (code / 16) * cell_size.y + row);
	return texelFetch(font_rom, texel, 0).r > 0.5;
}

void fragment() {
	vec2 raster = vec2(cell_size * grid_size);
	ivec2 pixel = ivec2(floor(UV * raster));
	ivec2 cell = pixel / cell_size;
	ivec2 local = pixel - cell * cell_size;
	int code = int(round(texelFetch(cell_codes, cell, 0).r * 255.0));
	int attribute = int(round(texelFetch(cell_attributes, cell, 0).r * 255.0));

	bool lit = false;
	if (local.x < 8) {
		lit = glyph_bit(code, local.x, local.y);
	} else if (ninth_column_repeat && code >= 192 && code <= 223) {
		lit = glyph_bit(code, 7, local.y);
	}
	if ((attribute & 4) != 0 && local.y == cell_size.y - 2) {
		lit = true;
	}
	if ((attribute & 8) != 0 && !blink_lit) {
		lit = false;
	}
	if ((attribute & 2) != 0) {
		lit = !lit;
	}
	if (cursor_lit && cell == cursor_cell && local.y >= cell_size.y - 3 && local.y <= cell_size.y - 2) {
		lit = !lit;
	}
	float level = (attribute & 1) != 0 ? intense_level : normal_level;
	COLOR = vec4(vec3(lit ? level : 0.0), 1.0);
}
