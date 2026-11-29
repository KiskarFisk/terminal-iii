// Phosphor persistence. Stored intensity decays exponentially between frames; newly
// excited phosphor takes the larger of its excitation and its decayed afterglow.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D current_frame : filter_nearest;
uniform sampler2D previous_frame : filter_nearest;
// exp(-frame_time / time_constant); 0 disables persistence.
uniform float decay = 0.0;

void fragment() {
	float excited = texture(current_frame, UV).r;
	float afterglow = texture(previous_frame, UV).r * decay;
	COLOR = vec4(vec3(max(excited, afterglow)), 1.0);
}
