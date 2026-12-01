extends Node3D

## Short-lived visual effect. Positions, timing, and palette are supplied by gameplay.

func pulse(world_point: Vector3, facing: Vector3, tint: Color, radius: float = 0.65) -> void:
    var pulse_mesh := MeshInstance3D.new()
    var ring := TorusMesh.new()
    ring.inner_radius = 0.82
    ring.outer_radius = 1.0
    ring.rings = 24
    ring.ring_segments = 8
    pulse_mesh.mesh = ring
    var mat := StandardMaterial3D.new()
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_color = tint
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    pulse_mesh.material_override = mat
    pulse_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(pulse_mesh)
    pulse_mesh.global_position = world_point
    if not facing.is_zero_approx():
        pulse_mesh.global_basis = Basis(Quaternion(Vector3.UP, facing.normalized()))
    pulse_mesh.scale = Vector3.ONE * radius * 0.18
    var motion := create_tween().set_parallel()
    motion.tween_property(pulse_mesh, "scale", Vector3.ONE * radius, 0.34).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
    motion.tween_property(mat, "albedo_color:a", 0.0, 0.36)
    motion.chain().tween_callback(pulse_mesh.queue_free)

func burst(world_point: Vector3, facing: Vector3, tint: Color) -> void:
    var parent := Node3D.new()
    add_child(parent)
    parent.global_position = world_point
    var mat := StandardMaterial3D.new()
    mat.albedo_color = tint
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    var chip := BoxMesh.new()
    chip.size = Vector3(0.028, 0.028, 0.09)
    chip.material = mat
    var motion := create_tween().set_parallel()
    for i in 9:
        var spark := MeshInstance3D.new()
        spark.mesh = chip
        spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        parent.add_child(spark)
        var angle := TAU * float(i) / 9.0
        var spread := Vector3(cos(angle), sin(angle), sin(angle * 1.7)) * (0.36 + 0.07 * (i % 3))
        var offset := facing.normalized() * 0.26 + spread
        spark.quaternion = Quaternion(Vector3.BACK, offset.normalized())
        motion.tween_property(spark, "position", offset, 0.29).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        motion.tween_property(spark, "scale", Vector3.ZERO, 0.28)
    motion.chain().tween_callback(parent.queue_free)
