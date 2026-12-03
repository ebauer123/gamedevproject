extends AnimatableBody3D

# Moving Platform for Godot 4 (AnimatableBody3D ensures physics sync)
# Moves along a vector with sinusoidal easing and optional dock pauses.

@export var move_offset: Vector3 = Vector3(8.0, 0.0, 0.0)
@export var cycle_duration: float = 4.0
@export var phase_offset: float = 0.0
@export_range(0.0, 5.0, 0.1) var dock_pause: float = 0.0

var start_pos: Vector3
var time_accum: float = 0.0

func _ready() -> void:
	start_pos = position
	time_accum = phase_offset

func _physics_process(delta: float) -> void:
	if cycle_duration <= 0.0:
		return
	time_accum += delta
	var half_cycle := cycle_duration * 0.5
	var pause := clampf(dock_pause, 0.0, half_cycle * 0.5)
	var cycle_time := fposmod(time_accum, cycle_duration)
	var leg_time := fposmod(cycle_time, half_cycle)
	var travel := clampf((leg_time - pause) / (half_cycle - pause), 0.0, 1.0)
	var progress := (1.0 - cos(travel * PI)) * 0.5
	if cycle_time >= half_cycle:
		progress = 1.0 - progress
	position = start_pos + move_offset * progress
