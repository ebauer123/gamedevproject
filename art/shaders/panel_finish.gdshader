shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 base_tone : source_color = vec4(0.87, 0.87, 0.84, 1.0);
uniform vec4 inset_tone : source_color = vec4(0.27, 0.37, 0.42, 1.0);
uniform bool glass_facade = false;
uniform bool portal_panels = false;
uniform vec2 module_size = vec2(2.5, 3.1);
uniform vec2 tile_size = vec2(2.7, 2.7);
uniform float tile_roughness : hint_range(0.0, 1.0) = 0.39;

varying vec3 position_world;
varying vec3 normal_world;

float hash2(vec2 cell) {
    vec3 p = fract(vec3(cell.xyx) * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float grain(vec2 uv) {
    vec2 cell = floor(uv);
    vec2 f = fract(uv);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(cell), hash2(cell + vec2(1.0, 0.0)), f.x),
        mix(hash2(cell + vec2(0.0, 1.0)), hash2(cell + 1.0), f.x), f.y);
}

float joints(vec2 p, float width) {
    vec2 edge = abs(fract(p + 0.5) - 0.5);
    vec2 aa = clamp(fwidth(p) * 0.48, vec2(0.0001), vec2(0.025));
    vec2 line = 1.0 - smoothstep(vec2(width), vec2(width) + aa, edge);
    return max(line.x, line.y);
}

void vertex() {
    position_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    normal_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
    vec3 facing = abs(normalize(normal_world));
    bool is_deck = facing.y > 0.72;
    vec2 coord = is_deck ? position_world.xz
        : vec2(facing.x > facing.z ? position_world.z : position_world.x, position_world.y);
    vec2 uv = coord / (is_deck ? tile_size : module_size);
    vec2 cell = floor(uv);
    vec3 stone = base_tone.rgb * mix(0.966, 1.022, hash2(cell));
    float softened_grain = (grain(coord * 16.0) - 0.5) * (1.0 - smoothstep(0.12, 1.0, length(fwidth(coord))));

    if (glass_facade && !is_deck) {
        vec2 p = fract(uv);
        float pane = smoothstep(0.08, 0.094, p.x) * (1.0 - smoothstep(0.909, 0.924, p.x))
            * smoothstep(0.22, 0.235, p.y) * (1.0 - smoothstep(0.83, 0.845, p.y));
        float reflect_band = smoothstep(0.23, 0.82, p.y);
        float mullion = 1.0 - smoothstep(0.012, 0.027, abs(p.x - 0.55));
        float dark_top = 0.88 + 0.14 * clamp(position_world.y / 35.0, 0.0, 1.0);
        float tint = mix(0.87, 1.13, hash2(cell + vec2(27.0, 10.0)));
        vec3 glass = mix(inset_tone.rgb * 0.62, inset_tone.rgb * 1.25, reflect_band) * tint * dark_top;
        glass = mix(glass, stone * 0.67, mullion * 0.5);
        ALBEDO = mix(stone * (1.0 - 0.09 * joints(uv, 0.0025)), glass, pane);
        ROUGHNESS = mix(0.66, 0.23, pane);
        METALLIC = 0.22 * pane;
        SPECULAR = mix(0.29, 0.54, pane);
    } else {
        float scored = joints(uv, is_deck ? 0.0017 : 0.0029);
        float shell_edge = joints(uv - vec2(0.0045, 0.0045), 0.0014);
        ALBEDO = stone * (1.0 + softened_grain * 0.075 - scored * 0.21 + shell_edge * 0.055);
        ROUGHNESS = (is_deck ? tile_roughness : 0.60) + softened_grain * 0.16;
        SPECULAR = is_deck ? 0.46 : 0.34;
        METALLIC = 0.04;
        if (portal_panels && !is_deck) {
            vec2 from_center = abs(fract(uv) - 0.5);
            float edge = 0.5 - max(from_center.x, from_center.y);
            float aa = clamp(length(fwidth(uv)) * 0.6, 0.001, 0.04);
            float outline = smoothstep(0.034 - aa, 0.034 + aa, edge)
                * (1.0 - smoothstep(0.058 - aa, 0.058 + aa, edge));
            float corner = smoothstep(0.25, 0.29, min(from_center.x, from_center.y));
            float marking = outline * corner;
            ALBEDO = mix(ALBEDO * (0.76 + 0.24 * smoothstep(0.03, 0.10, edge)), inset_tone.rgb, marking);
            EMISSION = inset_tone.rgb * marking * 0.16;
        }
    }
}
