shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 field_color : source_color = vec4(0.204, 0.859, 1.0, 1.0);
uniform float phase_offset = 0.0;
uniform bool link_active = true;

float n2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    vec4 v = fract(sin(vec4(dot(i, vec2(41.1, 28.7)),
        dot(i + vec2(1.0, 0.0), vec2(41.1, 28.7)),
        dot(i + vec2(0.0, 1.0), vec2(41.1, 28.7)),
        dot(i + 1.0, vec2(41.1, 28.7)))) * 23738.417);
    return mix(mix(v.x, v.y, f.x), mix(v.z, v.w, f.x), f.y);
}

void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float t = TIME * 0.67 + phase_offset;
    vec2 warped = p + (1.0 - smoothstep(0.7, 1.0, length(p)))
        * vec2(0.060 * sin(p.y * 3.0 + t), 0.075 * sin(p.x * 4.0 - t));
    float radius = length(warped);
    float angle = atan(warped.y, warped.x + 0.00001);
    float dispersion = 0.48 * n2(warped * vec2(4.2, 1.75) + vec2(t * 0.3, -t * 0.56))
        + 0.32 * n2(warped * vec2(11.0, 3.9) - vec2(t * 0.3, t * 0.73));
    float current = 0.5 + 0.5 * sin(36.0 * radius - 3.0 * angle + dispersion * 9.0 - t * 3.4);
    float ribbons = smoothstep(0.42, 0.88, current) * (0.18 + 0.32 * dispersion);
    float filament = pow(current, 8.0) * 0.20;
    float rim_distance = max(0.0, 1.0 - length(p));
    float roll = 0.72 + 0.20 * sin(5.0 * angle + t * 4.7) + 0.12 * sin(9.0 * angle - t * 3.1);
    float boundary = roll * exp(-18.0 * rim_distance) + 2.25 * exp(-66.0 * rim_distance);
    float inner = 0.07 + 0.21 * dispersion + (ribbons + filament) * smoothstep(0.06, 0.34, radius);
    float standby = 0.065 + 0.62 * exp(-32.0 * rim_distance);

    ALBEDO = vec3(0.006, 0.011, 0.024) + field_color.rgb * (link_active ? boundary + inner : standby);
}
