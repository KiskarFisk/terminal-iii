shader_type spatial;
// Procedural surface for walls, floors and ceilings. No textures: patterns
// are computed from world position, so generated geometry needs no UVs.

uniform vec3 base_colour : source_color = vec3(0.78, 0.77, 0.72);
uniform int surface_kind = 0; // 0 wall, 1 floor, 2 ceiling
uniform float tile_size = 0.6;
uniform float surface_roughness = 0.85;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float grid_line(vec2 plane, float size, float width) {
	vec2 distance_to_line = abs(fract(plane / size - 0.5) - 0.5) * size;
	return 1.0 - smoothstep(width * 0.5, width, min(distance_to_line.x, distance_to_line.y));
}

void fragment() {
	vec3 colour = base_colour;
	vec2 plane;
	if (surface_kind == 0) {
		plane = abs(world_normal.x) > 0.5 ? world_position.zy : world_position.xy;
	} else {
		plane = world_position.xz;
	}
	float noise = value_noise(plane * 3.0) * 0.5 + value_noise(plane * 17.0) * 0.5;
	colour *= 0.92 + 0.08 * noise;

	if (surface_kind == 0) {
		// Grime collecting toward the floor, and a dark skirting band.
		float grime = 1.0 - smoothstep(0.0, 0.6, world_position.y);
		colour *= 1.0 - 0.3 * grime * (0.6 + 0.4 * noise);
		if (world_position.y < 0.12) {
			colour *= 0.45;
		}
	} else if (surface_kind == 1) {
		colour *= 0.9 + 0.1 * hash(floor(plane / tile_size));
		colour *= 1.0 - 0.35 * grid_line(plane, tile_size, 0.012);
	} else {
		colour *= 1.0 - 0.45 * grid_line(plane, tile_size, 0.02);
	}

	ALBEDO = colour;
	ROUGHNESS = surface_roughness;
}
