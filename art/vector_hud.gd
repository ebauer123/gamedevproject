extends Control

const CYAN := Color("#3ee8fa")
const LIGHT := Color("#e7fdff")
const SHADOW := Color("#14232d")
var flow := 0.0
var speed := 0.0

func _ready() -> void:
    custom_minimum_size = Vector2(249.0, 73.0)
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func set_values(velocity: float, momentum: float) -> void:
    var next_speed := maxf(0.0, snappedf(velocity, 0.1))
    var next_flow := clampf(momentum, 0.0, 1.0)
    if next_speed != speed or absf(next_flow - flow) > 0.003:
        speed = next_speed
        flow = next_flow
        queue_redraw()

func _legend(font: Font, where: Vector2, text: String, scale: int, color: Color) -> void:
    draw_string(font, where + Vector2(1, 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, scale, SHADOW)
    draw_string(font, where, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, scale, color)

func _draw() -> void:
    var font := ThemeDB.fallback_font
    _legend(font, Vector2(0.0, 12.0), "SPD", 12, CYAN)
    var value := "%.1f" % speed
    _legend(font, Vector2(-1.0, 49.0), value, 38, LIGHT)
    var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
    _legend(font, Vector2(width + 6.0, 49.0), "m/s", 13, LIGHT)
    _legend(font, Vector2(163.0, 49.0), "FLOW  %02d%%" % int(flow * 100.0), 11, CYAN)

    const STEPS := 20
    const GAP := 3.2
    const RUN := 241.0
    var notch_width := (RUN - (STEPS - 1.0) * GAP) / STEPS
    for i in STEPS:
        var x := i * (notch_width + GAP)
        var filled := clampf(flow * STEPS - i, 0.0, 1.0)
        var lit := CYAN.lerp(LIGHT, pow(float(i) / STEPS, 2.0))
        var points := PackedVector2Array([
            Vector2(x + 4.0, 57.0), Vector2(x + notch_width, 57.0),
            Vector2(x + notch_width - 4.0, 69.0), Vector2(x, 69.0),
        ])
        draw_colored_polygon(points, Color("#41525c").lerp(lit, filled))
