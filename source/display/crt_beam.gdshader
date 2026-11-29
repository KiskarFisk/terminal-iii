// Beam and glass. Models the electron beam's vertical profile across each scan line,
// the limited video bandwidth along the line, the curvature of the tube face and the
// fall-off of brightness toward the corners, then applies the phosphor emission colour.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D raster : filter_nearest;
uniform vec2 raster_size = vec2(512.0, 512.0);
uniform vec2 rect_size = vec2(1024.0, 1024.0);
// Linear-light emission colour of the phosphor (data/display/phosphor.json).
uniform vec3 phosphor = vec3(0.0, 1.0, 0.23);
uniform bool scan_lines = true;
// Beam standard deviation in scan-line heights, at zero and at full intensity.
uniform float beam_width_dim = 0.20;
uniform float beam_width_bright = 0.34;
// Unlit border between the raster and the edge of the tube face, as a fraction of the face.
uniform float overscan = 0.035;
uniform float curvature = 0.035;
uniform float corner_falloff = 0.22;

float sample_line(float line, float x) {
	float position = x - 0.5;
	float left = floor(position);
	float blend = clamp((fract(position) - 0.25) * 2.0, 0.0, 1.0);
	float a = texture(raster, (vec2(clamp(left, 0.0, raster_size.x - 1.0), line) + 0.5) / raster_size).r;
	float b = texture(raster, (vec2(clamp(left + 1.0, 0.0, raster_size.x - 1.0), line) + 0.5) / raster_size).r;
	return mix(a, b, blend);
}

vec3 encode_srgb(vec3 linear) {
	vec3 clamped = clamp(linear, 0.0, 1.0);
	vec3 low = clamped * 12.92;
	vec3 high = 1.055 * pow(clamped, vec3(1.0 / 2.4)) - 0.055;
	return mix(low, high, step(vec3(0.0031308), clamped));
}

void fragment() {
	float side = min(rect_size.x, rect_size.y);
	vec2 offset = (rect_size - vec2(side)) * 0.5;
	vec2 face = (UV * rect_size - offset) / side;
	vec2 centred = face * 2.0 - 1.0;
	centred *= (1.0 + curvature * dot(centred, centred)) / (1.0 + curvature);
	vec2 uv = (centred * 0.5 + 0.5 - vec2(overscan)) / (1.0 - 2.0 * overscan);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		float x = uv.x * raster_size.x;
		float y = uv.y * raster_size.y;
		float line = floor(y);
		float value = 0.0;
		if (scan_lines) {
			for (int offset_line = -1; offset_line <= 1; offset_line++) {
				float candidate = line + float(offset_line);
				if (candidate < 0.0 || candidate >= raster_size.y) {
					continue;
				}
				float intensity = sample_line(candidate, x);
				float sigma = mix(beam_width_dim, beam_width_bright, intensity);
				float distance_to_line = y - (candidate + 0.5);
				float profile = exp(-(distance_to_line * distance_to_line) / (2.0 * sigma * sigma)) / (sigma * 2.5066283);
				value += intensity * profile;
			}
		} else {
			value = sample_line(clamp(line, 0.0, raster_size.y - 1.0), x);
		}
		float radius = length(centred) / 1.41421356;
		value *= 1.0 - corner_falloff * pow(radius, 4.0);
		COLOR = vec4(encode_srgb(phosphor * value), 1.0);
	}
}
