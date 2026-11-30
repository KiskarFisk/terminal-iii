class_name Sign
extends RefCounted
## Signs and painted lettering, drawn with the IBM VGA font ROM used by the terminals
## (design specification section 3.4), so that the building's lettering and its screens
## share one typeface and no external art is needed.
##
## make() returns a flat panel facing local +Z: the text in the given colour on a
## transparent ground (painted straight onto a wall), or on a plate of a background colour.

const FONT_ROM := "res://data/fonts/font_rom_vga_8x16.png"
const GLYPH := Vector2i(8, 16)

static var _font: Image = null
## Lettering already drawn, by text and colours: the same sign is not drawn twice.
static var _textures := {}
## Glyph images in one ink, by ink and character code: lit pixels in the ink, the rest clear.
static var _glyphs := {}


## `glyph_height` is the height of one line of lettering in metres. Lines are separated by "\n".
static func make(text: String, glyph_height: float, ink: Color, background := Color(0, 0, 0, 0)) -> MeshInstance3D:
	var key := "%s|%s|%s" % [text, ink, background]
	if not _textures.has(key):
		_textures[key] = ImageTexture.create_from_image(render(text, ink, background))
	var texture: ImageTexture = _textures[key]
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.roughness = 0.9
	if background.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.5
	var quad := QuadMesh.new()
	var lines := text.split("\n")
	var scale := glyph_height / GLYPH.y
	quad.size = Vector2(texture.get_width(), texture.get_height()) * scale
	quad.material = material
	var panel := MeshInstance3D.new()
	panel.mesh = quad
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return panel


## The lettering as an image, one font ROM pixel per image pixel; each line centred.
static func render(text: String, ink: Color, background := Color(0, 0, 0, 0)) -> Image:
	if _font == null:
		_font = load(FONT_ROM).get_image()
		_font.decompress()
	var lines := text.split("\n")
	var columns := 0
	for line in lines:
		columns = maxi(columns, line.length())
	var image := Image.create_empty(columns * GLYPH.x, lines.size() * GLYPH.y, false, Image.FORMAT_RGBA8)
	image.fill(background)
	for row in lines.size():
		var line: String = lines[row]
		var start := (columns - line.length()) / 2
		for index in line.length():
			var glyph := _glyph(TextBuffer.to_code(line[index]), ink)
			image.blend_rect(glyph, Rect2i(Vector2i.ZERO, GLYPH), Vector2i((start + index) * GLYPH.x, row * GLYPH.y))
	return image


static func _glyph(code: int, ink: Color) -> Image:
	var key := "%s|%d" % [ink, code]
	if not _glyphs.has(key):
		var glyph := Image.create_empty(GLYPH.x, GLYPH.y, false, Image.FORMAT_RGBA8)
		var source := Vector2i((code % 16) * GLYPH.x, (code / 16) * GLYPH.y)
		for y in GLYPH.y:
			for x in GLYPH.x:
				if _font.get_pixel(source.x + x, source.y + y).r > 0.5:
					glyph.set_pixel(x, y, ink)
		_glyphs[key] = glyph
	return _glyphs[key]
