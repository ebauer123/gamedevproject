extends Node3D

const RUNNER := preload("res://art/models/vector_runner.glb")
const RIGHT_HAND := preload("res://art/models/right_gauntlet.glb")
const LEFT_HAND := preload("res://art/models/left_glove.glb")

const Player := preload("res://scripts/player.gd")

const LOOPING := [&"idle", &"walk", &"run", &"sprint", &"fall", &"wall_run_left", &"wall_run_right"]
const RIGHT_REST := Vector3(0.245, -0.25, -0.52)
const LEFT_REST := Vector3(-0.245, -0.285, -0.45)
const FIRST_PERSON_BODY_BACK := 0.27
const BACK_REVIEW := Vector3(-1.55, 1.54, 3.0)
const FRONT_REVIEW := Vector3(-1.17, 1.39, -2.6)
const SOFT_LANDING_TIME := 0.28
const CAST_DURATION := 0.42
const CAST_FLASH_PHASE := 0.29
const GAIT_SPEEDS := {&"walk": 3.5, &"run": 5.7, &"sprint": 9.5}

var player: Player
var first_person_camera: Camera3D
var orbit_camera: Camera3D
var review_fill: OmniLight3D
var body: Node3D
var body_meshes: Array[Node] = []
var full_pose: AnimationPlayer
var right: Node3D
var left: Node3D
var projector_pose: AnimationPlayer
var left_pose: AnimationPlayer
var cast_muzzle: Node3D
var fx: Node3D
var full_body_view := false
var inspect_from_front := false
var preview_cast_remaining := 0.0
var cast_flash_pending := false
var cast_color := Color("#34dbff")
var landing_time := 0.0
var landing_strength := 0.0
var active_clip: StringName = &"idle"
var first_person_active := false
var body_shadow_only := false

func configure(character: Player, camera: Camera3D, effects: Node3D) -> void:
    player = character
    first_person_camera = camera
    fx = effects
    body = RUNNER.instantiate() as Node3D
    body.name = "VectorRunner"
    add_child(body)
    body_meshes = body.find_children("*", "MeshInstance3D", true, false)
    full_pose = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
    for clip in LOOPING:
        full_pose.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
    full_pose.play(&"idle")
    right = RIGHT_HAND.instantiate() as Node3D
    right.name = "FirstPersonGauntlet"
    first_person_camera.add_child(right)
    _disable_viewmodel_shadows(right)
    right.position = RIGHT_REST
    right.rotation_degrees.y = 12.0
    projector_pose = right.find_child("AnimationPlayer", true, false) as AnimationPlayer
    var skeleton := right.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
    var muzzle_attachment := BoneAttachment3D.new()
    muzzle_attachment.name = "EmitterMuzzle"
    muzzle_attachment.bone_name = &"Muzzle"
    skeleton.add_child(muzzle_attachment)
    cast_muzzle = muzzle_attachment
    projector_pose.get_animation(&"relaxed").loop_mode = Animation.LOOP_LINEAR
    projector_pose.play(&"relaxed")
    left = LEFT_HAND.instantiate() as Node3D
    left.name = "FirstPersonGlove"
    first_person_camera.add_child(left)
    _disable_viewmodel_shadows(left)
    left.position = LEFT_REST
    left.rotation_degrees.y = -12.0
    left_pose = left.find_child("AnimationPlayer", true, false) as AnimationPlayer
    left_pose.get_animation(&"left_relaxed").loop_mode = Animation.LOOP_LINEAR
    left_pose.play(&"left_relaxed")
    orbit_camera = Camera3D.new()
    orbit_camera.name = "RunnerReviewCamera"
    add_child(orbit_camera)
    orbit_camera.fov = 55.0
    review_fill = OmniLight3D.new()
    review_fill.light_color = Color("#fff4e5")
    review_fill.light_energy = 0.50
    review_fill.omni_range = 4.8
    orbit_camera.add_child(review_fill)
    player.soft_landed.connect(_on_soft_landing)
    _sync_camera_presentation(true)

func _disable_viewmodel_shadows(model: Node3D) -> void:
    for geometry in model.find_children("*", "GeometryInstance3D", true, false):
        (geometry as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _sync_camera_presentation(force := false) -> void:
    var active_camera := get_viewport().get_camera_3d()
    var in_first_person := active_camera == first_person_camera
    review_fill.visible = active_camera == orbit_camera and inspect_from_front
    # The third-person rig can cross the first-person near plane in low poses.
    var low_posture := player.current_state in [Player.State.SLIDING, Player.State.ROLLING] \
        or active_clip in [&"slide", &"roll"]
    var hide_full_body := in_first_person and (low_posture or player.head.position.y < 0.97)
    if in_first_person == first_person_active and hide_full_body == body_shadow_only and not force:
        return
    first_person_active = in_first_person
    body_shadow_only = hide_full_body
    body.position.z = FIRST_PERSON_BODY_BACK if in_first_person else 0.0
    for node in body_meshes:
        var mesh := node as MeshInstance3D
        var upper_body := String(mesh.name).begins_with("RunnerArms") \
            or mesh.name in [&"RunnerBody_Hood", &"RunnerBody_Visor"]
        mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
            if hide_full_body or (in_first_person and upper_body) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    right.visible = in_first_person
    left.visible = in_first_person


func toggle_review_camera(front_view: bool = false) -> void:
    if full_body_view and front_view != inspect_from_front:
        inspect_from_front = front_view
    else:
        full_body_view = not full_body_view
        inspect_from_front = front_view if full_body_view else false
    if full_body_view:
        _frame_runner()
        orbit_camera.make_current()
    else:
        first_person_camera.make_current()
    _sync_camera_presentation()

func _frame_runner() -> void:
    var target := to_global(Vector3(0.0, 0.91, 0.0))
    var offset := FRONT_REVIEW if inspect_from_front else BACK_REVIEW
    var candidate := to_global(offset)
    var obstruction := _camera_hit(target, candidate)
    if not obstruction.is_empty():
        var hit_point: Vector3 = obstruction.position
        if hit_point.distance_to(target) < 1.75:
            var alternate := to_global(Vector3(-offset.x, offset.y, offset.z))
            var alternate_hit := _camera_hit(target, alternate)
            if alternate_hit.is_empty():
                candidate = alternate
            else:
                candidate = hit_point.move_toward(target, 0.14)
        else:
            candidate = hit_point.move_toward(target, 0.14)
    if candidate.distance_to(target) > 0.20:
        orbit_camera.global_position = candidate
        orbit_camera.look_at(target, Vector3.UP)

func _camera_hit(origin: Vector3, target: Vector3) -> Dictionary:
    var ray := PhysicsRayQueryParameters3D.create(origin, target, 1, [player.get_rid()])
    return get_world_3d().direct_space_state.intersect_ray(ray)

func play_cast_preview(color: Color = Color("#34dbff")) -> void:
    cast_color = color
    preview_cast_remaining = CAST_DURATION
    var playback_rate := projector_pose.get_animation(&"portal_cast").length / CAST_DURATION
    projector_pose.play(&"portal_cast", 0.035, playback_rate)
    projector_pose.seek(0.0, true)
    cast_flash_pending = true


func reset_after_respawn() -> void:
    preview_cast_remaining = 0.0
    cast_flash_pending = false
    landing_time = 0.0
    landing_strength = 0.0
    right.position = RIGHT_REST
    left.position = LEFT_REST
    right.rotation_degrees = Vector3(1.0, 12.0, -9.0)
    left.rotation_degrees = Vector3(4.0, -15.0, 11.0)
    _play_viewmodel_grips(Player.State.GROUND, 0.0)
    _update_body_pose(&"idle", 0.0)


func _on_soft_landing(impact_speed: float) -> void:
    if impact_speed > 3.2:
        landing_time = SOFT_LANDING_TIME
        landing_strength = lerpf(0.45, 1.0, clampf(inverse_lerp(3.2, 9.0, impact_speed), 0.0, 1.0))


func _cast_flash() -> void:
    var direction := -right.global_basis.z.normalized()
    fx.pulse(cast_muzzle.global_position, direction, cast_color, 0.15)
    fx.burst(cast_muzzle.global_position, direction, cast_color.lightened(0.5))


func update_art(delta: float) -> void:
    _sync_camera_presentation()
    var state := player.current_state
    var speed := player.velocity.slide(Vector3.UP).length()
    preview_cast_remaining = maxf(0.0, preview_cast_remaining - delta)
    landing_time = maxf(0.0, landing_time - delta) if state == Player.State.GROUND else 0.0
    _update_body_pose(_character_clip(state, speed), speed)

    if get_viewport().get_camera_3d() == orbit_camera:
        _frame_runner()
    if first_person_active:
        var wall_reach := _wall_reach_weight() if state == Player.State.WALLRUN_HORIZONTAL else 0.0
        _play_viewmodel_grips(state, wall_reach)
        _update_first_person(delta, state, speed, wall_reach)
    if cast_flash_pending and _cast_phase() >= CAST_FLASH_PHASE:
        cast_flash_pending = false
        _cast_flash()


func _update_body_pose(clip: StringName, speed: float) -> void:
    if active_clip != clip:
        var phase := _clip_start_phase(clip)
        if GAIT_SPEEDS.has(clip) and GAIT_SPEEDS.has(active_clip):
            phase = _body_phase()
        active_clip = clip
        var blend := 0.11 if GAIT_SPEEDS.has(clip) else 0.075
        if clip in [&"land", &"hard_land", &"vault", &"roll", &"jump"]:
            blend = 0.055
        full_pose.play(clip, blend)
        if phase > 0.0:
            full_pose.seek(phase * full_pose.get_animation(clip).length)
    full_pose.speed_scale = _clip_speed(clip, speed)


func _body_phase() -> float:
    return full_pose.current_animation_position / full_pose.current_animation_length \
        if full_pose.is_playing() else 0.0


func _clip_start_phase(clip: StringName) -> float:
    match clip:
        &"vault":
            return player.vault_progress
        &"roll":
            return clampf(player.roll_timer / player.roll_duration, 0.0, 1.0)
        &"hard_land":
            return 1.0 - clampf(player.hard_landing_timer / Player.HARD_LANDING_DURATION, 0.0, 1.0)
        &"wall_climb":
            return 1.0 - clampf(player.wall_jump_timer / Player.WALL_JUMP_DURATION, 0.0, 1.0)
        &"land":
            return 1.0 - landing_time / SOFT_LANDING_TIME
        &"portal_cast":
            return _cast_phase()
        &"jump":
            return 0.12
    return 0.0


func _clip_speed(clip: StringName, speed: float) -> float:
    if GAIT_SPEEDS.has(clip):
        return clampf(speed / float(GAIT_SPEEDS[clip]), 0.15, 1.45)
    var duration := 0.0
    match clip:
        &"land":
            duration = SOFT_LANDING_TIME
        &"hard_land":
            duration = Player.HARD_LANDING_DURATION
        &"vault":
            duration = player.vault_duration
        &"roll":
            duration = player.roll_duration
        &"wall_climb":
            duration = Player.WALL_JUMP_DURATION
        &"portal_cast":
            duration = CAST_DURATION
        &"jump":
            duration = 0.46
    return full_pose.get_animation(clip).length / duration if duration > 0.0 else 1.0


func _character_clip(state: Player.State, speed: float) -> StringName:
    match state:
        Player.State.GROUND:
            if landing_time > 0.0:
                return &"land"
            if preview_cast_remaining > 0.0 and speed < 1.0:
                return &"portal_cast"
            return _ground_clip(speed)
        Player.State.AIR:
            return &"jump" if player.wall_boost_timer > 0.0 or player.velocity.y > 0.8 else &"fall"
        Player.State.SLIDING:
            return &"slide"
        Player.State.WALLRUN_HORIZONTAL:
            return &"wall_run_left" if player.wallrun_side < 0.0 else &"wall_run_right"
        Player.State.WALL_JUMP:
            return &"wall_climb"
        Player.State.VAULTING:
            return &"vault"
        Player.State.ROLLING:
            return &"roll"
        Player.State.HARD_LANDING:
            return &"hard_land"
    return &"idle"


func _ground_clip(speed: float) -> StringName:
    if speed > (6.65 if active_clip == &"sprint" else 7.0):
        return &"sprint"
    if speed > (4.10 if active_clip == &"run" else 4.45):
        return &"run"
    return &"walk" if speed > (0.25 if active_clip == &"walk" else 0.42) else &"idle"


func _wall_reach_weight() -> float:
    var wall_side_in_view := first_person_camera.global_basis.x.dot(-player.wallrun_normal) * player.wallrun_side
    return smoothstep(0.08, 0.80, wall_side_in_view)


func _play_viewmodel_grips(state: Player.State, wall_reach: float) -> void:
    var left_grip: StringName = &"left_relaxed"
    var right_grip: StringName = &"relaxed"
    match state:
        Player.State.GROUND:
            if landing_time > 0.07:
                left_grip = &"left_brace"
                right_grip = &"brace"
        Player.State.WALLRUN_HORIZONTAL:
            var already_reaching := left_pose.assigned_animation == &"left_reach" or projector_pose.assigned_animation == &"reach"
            if wall_reach > (0.25 if already_reaching else 0.38):
                if player.wallrun_side < 0.0:
                    left_grip = &"left_reach"
                else:
                    right_grip = &"reach"
        Player.State.WALL_JUMP:
            left_grip = &"left_reach"
            right_grip = &"reach"
        Player.State.VAULTING:
            if player.vault_progress < 0.74:
                left_grip = &"left_reach"
        Player.State.SLIDING, Player.State.ROLLING, Player.State.HARD_LANDING:
            left_grip = &"left_brace"
            right_grip = &"brace"
    if left_pose.assigned_animation != left_grip:
        left_pose.play(left_grip, 0.085)
    if preview_cast_remaining <= 0.0 and projector_pose.assigned_animation != right_grip:
        projector_pose.play(right_grip, 0.085)


func _update_first_person(delta: float, state: Player.State, speed: float, wall_reach: float) -> void:
    var drive := clampf(speed / 10.2, 0.0, 1.0)
    var swing := sin(_body_phase() * TAU) * drive if GAIT_SPEEDS.has(active_clip) else 0.0
    var right_target := RIGHT_REST + Vector3(0.012, 0.048, 0.07) * swing
    var left_target := LEFT_REST - Vector3(0.012, 0.062, 0.07) * swing
    var right_rotation := Vector3(1.0 + 10.0 * swing, 12.0, -9.0)
    var left_rotation := Vector3(4.0 - 12.0 * swing, -15.0, 11.0)
    var brace := 0.0

    match state:
        Player.State.GROUND:
            if landing_time > 0.0:
                brace = landing_strength * _pose_envelope(1.0 - landing_time / SOFT_LANDING_TIME, 0.18, 0.28)
        Player.State.SLIDING:
            right_target += Vector3(0.09, -0.07, -0.04)
            left_target += Vector3(-0.09, -0.035, -0.06)
            left_rotation = Vector3(13.0, -42.0, 18.0)
        Player.State.ROLLING:
            brace = _pose_envelope(clampf(player.roll_timer / player.roll_duration, 0.0, 1.0), 0.16, 0.58)
        Player.State.HARD_LANDING:
            brace = smoothstep(0.0, 0.68, player.hard_landing_timer / Player.HARD_LANDING_DURATION)
        Player.State.WALLRUN_HORIZONTAL:
            if player.wallrun_side < 0.0:
                left_target = left_target.lerp(Vector3(-0.43, -0.19, -0.54), wall_reach)
                left_rotation = left_rotation.lerp(Vector3(15.0, 24.0, -34.0), wall_reach)
            else:
                right_target = right_target.lerp(Vector3(0.44, -0.22, -0.52), wall_reach)
                right_rotation = right_rotation.lerp(Vector3(14.0, -28.0, 32.0), wall_reach)
        Player.State.WALL_JUMP:
            var climb := smoothstep(0.0, 0.18, 1.0 - player.wall_jump_timer / Player.WALL_JUMP_DURATION)
            left_target = left_target.lerp(Vector3(-0.25, -0.22, -0.55), climb)
            right_target = right_target.lerp(Vector3(0.26, -0.23, -0.55), climb)
            left_rotation = left_rotation.lerp(Vector3(22.0, -18.0, 20.0), climb)
            right_rotation = right_rotation.lerp(Vector3(18.0, 16.0, -15.0), climb)
        Player.State.VAULTING:
            var plant := _pose_envelope(player.vault_progress, 0.40, 0.58)
            left_target = left_target.lerp(Vector3(-0.18, -0.16, -0.60), plant)
            left_rotation = left_rotation.lerp(Vector3(24.0, -16.0, 20.0), plant)
            right_target.y -= 0.07 * plant
        Player.State.AIR:
            var fall := smoothstep(0.0, 9.0, -player.velocity.y)
            var push := smoothstep(0.0, Player.WALL_BOOST_DURATION, player.wall_boost_timer)
            left_target += Vector3(-0.065 * fall, 0.07 * fall, -0.07 * push)
            right_target += Vector3(0.045 * fall, 0.03 * fall, -0.07 * push)
            left_rotation.x += 12.0 * fall
            right_rotation.x += 10.0 * fall

    right_target = right_target.lerp(Vector3(0.30, -0.40, -0.50), brace)
    left_target = left_target.lerp(Vector3(-0.30, -0.38, -0.49), brace)
    right_rotation.x = lerpf(right_rotation.x, -10.0, brace)
    left_rotation.x = lerpf(left_rotation.x, -8.0, brace)
    var looking_down := smoothstep(0.64, 0.97, first_person_camera.global_basis.z.y)
    left_target += Vector3(-0.10, -0.26, 0.02) * looking_down
    right_target += Vector3(0.10, -0.25, 0.02) * looking_down

    if preview_cast_remaining > 0.0:
        var phase := _cast_phase()
        var aim := _pose_envelope(phase, 0.23, 0.46)
        var recoil := smoothstep(0.27, 0.36, phase) * (1.0 - smoothstep(0.36, 0.68, phase))
        right_target = right_target.lerp(Vector3(0.23, -0.19, -0.58), aim) + Vector3(0.0, 0.022, 0.080) * recoil
        right_rotation = right_rotation.lerp(Vector3(2.0, 11.0, -6.0), aim) + Vector3(15.0, 0.0, 3.0) * recoil

    var weight := 1.0 - exp(-delta * 17.0)
    right.position = right.position.lerp(right_target, weight)
    left.position = left.position.lerp(left_target, weight)
    right.rotation_degrees = right.rotation_degrees.lerp(right_rotation, weight)
    left.rotation_degrees = left.rotation_degrees.lerp(left_rotation, weight)


func _cast_phase() -> float:
    return 1.0 - preview_cast_remaining / CAST_DURATION


func _pose_envelope(progress: float, rise_end: float, fall_start: float) -> float:
    return smoothstep(0.0, rise_end, progress) * (1.0 - smoothstep(fall_start, 1.0, progress))
