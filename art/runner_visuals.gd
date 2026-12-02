extends Node3D

const RUNNER := preload("res://art/models/vector_runner.glb")
const QUATERNIUS_ANIMATIONS := preload("res://art/animations/quaternius_runner.res")
const RIGHT_HAND := preload("res://art/models/right_gauntlet.glb")
const LEFT_HAND := preload("res://art/models/left_glove.glb")

const Player := preload("res://scripts/player.gd")

const LOOPING := [&"idle", &"walk", &"run", &"sprint", &"fall", &"wall_run_left", &"wall_run_right"]
const RIGHT_REST := Vector3(0.245, -0.25, -0.52)
const LEFT_REST := Vector3(-0.245, -0.285, -0.45)
const FIRST_PERSON_BODY_BACK := 0.27
const FIRST_PERSON_SLIDE_BODY_Z := 0.10
const BACK_REVIEW := Vector3(-1.55, 1.54, 3.0)
const FRONT_REVIEW := Vector3(-1.17, 1.39, -2.6)
const SOFT_LANDING_TIME := 0.28
const CAST_DURATION := 0.42
const CAST_FLASH_PHASE := 0.29
const HAND_WALL_MARGIN := 0.08
const ROLL_EYE_OFFSET := Vector3(0.0, 0.07, -0.12)
const ROLL_CAMERA_RADIUS := 0.13
const GAIT_SPEEDS := {&"walk": 3.5, &"run": 5.7, &"sprint": 9.5}

var player: Player
var first_person_camera: Camera3D
var orbit_camera: Camera3D
var review_fill: OmniLight3D
var body: Node3D
var body_meshes: Array[Node] = []
var body_skeleton: Skeleton3D
var head_bone: int
var full_pose: AnimationPlayer
var right: Node3D
var left: Node3D
var right_skeleton: Skeleton3D
var left_skeleton: Skeleton3D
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
var slide_legs_visible := false
var gait_reversed := false
var slide_direction := Vector3.FORWARD
var roll_camera_query := PhysicsShapeQueryParameters3D.new()

func configure(character: Player, camera: Camera3D, effects: Node3D) -> void:
    player = character
    first_person_camera = camera
    fx = effects
    var camera_sphere := SphereShape3D.new()
    camera_sphere.radius = ROLL_CAMERA_RADIUS
    roll_camera_query.shape = camera_sphere
    roll_camera_query.collision_mask = 1
    roll_camera_query.exclude = [player.get_rid()]
    body = RUNNER.instantiate() as Node3D
    body.name = "VectorRunner"
    add_child(body)
    body_meshes = body.find_children("*", "MeshInstance3D", true, false)
    body_skeleton = body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
    head_bone = body_skeleton.find_bone(&"Head")
    full_pose = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
    _install_runner_animations()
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
    right_skeleton = right.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
    var muzzle_attachment := BoneAttachment3D.new()
    muzzle_attachment.name = "EmitterMuzzle"
    muzzle_attachment.bone_name = &"Muzzle"
    right_skeleton.add_child(muzzle_attachment)
    cast_muzzle = muzzle_attachment
    projector_pose.get_animation(&"relaxed").loop_mode = Animation.LOOP_LINEAR
    projector_pose.play(&"relaxed")
    left = LEFT_HAND.instantiate() as Node3D
    left.name = "FirstPersonGlove"
    first_person_camera.add_child(left)
    _disable_viewmodel_shadows(left)
    left.position = LEFT_REST
    left.rotation_degrees.y = -12.0
    left_skeleton = left.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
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


func _install_runner_animations() -> void:
    var library := full_pose.get_animation_library(&"").duplicate() as AnimationLibrary
    for clip in QUATERNIUS_ANIMATIONS.get_animation_list():
        if library.has_animation(clip):
            library.remove_animation(clip)
        library.add_animation(clip, QUATERNIUS_ANIMATIONS.get_animation(clip))
    full_pose.remove_animation_library(&"")
    full_pose.add_animation_library(&"", library)


func _disable_viewmodel_shadows(model: Node3D) -> void:
    for geometry in model.find_children("*", "GeometryInstance3D", true, false):
        (geometry as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _sync_camera_presentation(force := false) -> void:
    var active_camera := get_viewport().get_camera_3d()
    var in_first_person := active_camera == first_person_camera
    var rolling := player.current_state == Player.State.ROLLING
    review_fill.visible = active_camera == orbit_camera and inspect_from_front
    right.visible = in_first_person and not rolling
    left.visible = right.visible
    # The third-person rig can cross the first-person near plane in low poses.
    var low_posture := player.current_state in [Player.State.SLIDING, Player.State.ROLLING] \
        or active_clip in [&"slide", &"roll"]
    var eye_height := player.to_local(first_person_camera.global_position).y
    var hide_full_body := in_first_person and (low_posture or eye_height < 0.97)
    var show_slide_legs := in_first_person and player.current_state == Player.State.SLIDING
    if not force and in_first_person == first_person_active and hide_full_body == body_shadow_only \
        and show_slide_legs == slide_legs_visible:
        return
    if force or in_first_person != first_person_active:
        body.position = Vector3.BACK * FIRST_PERSON_BODY_BACK if in_first_person and not rolling else Vector3.ZERO
    first_person_active = in_first_person
    body_shadow_only = hide_full_body
    slide_legs_visible = show_slide_legs
    for node in body_meshes:
        var mesh := node as MeshInstance3D
        var rig_part := String(mesh.name)
        var hidden_in_first_person := rig_part.begins_with("RunnerArms") \
            or mesh.name in [&"RunnerBody_Hood", &"RunnerBody_Visor"]
        var hidden := in_first_person and (hidden_in_first_person or hide_full_body)
        if show_slide_legs and rig_part.begins_with("RunnerLegs"):
            hidden = false
        mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if hidden \
            else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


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
    if active_clip == &"portal_cast":
        full_pose.play(&"portal_cast")
        full_pose.seek(0.0, true)
    cast_flash_pending = true


func reset_after_respawn() -> void:
    preview_cast_remaining = 0.0
    cast_flash_pending = false
    landing_time = 0.0
    landing_strength = 0.0
    gait_reversed = false
    body.rotation.y = 0.0
    body.position = Vector3.BACK * FIRST_PERSON_BODY_BACK if first_person_active else Vector3.ZERO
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
    var travel := player.velocity.slide(Vector3.UP)
    var speed := travel.length()
    preview_cast_remaining = maxf(0.0, preview_cast_remaining - delta)
    landing_time = maxf(0.0, landing_time - delta) if state == Player.State.GROUND else 0.0
    var clip := _character_clip(state, speed)
    _update_body_facing(delta, state, clip, travel)
    if first_person_active and state != Player.State.ROLLING:
        var offset := body.basis.z * FIRST_PERSON_SLIDE_BODY_Z if slide_legs_visible \
            else Vector3.BACK * FIRST_PERSON_BODY_BACK
        body.position = body.position.lerp(offset, 1.0 - exp(-delta * 22.0))
    _update_body_pose(clip, speed)

    if get_viewport().get_camera_3d() == orbit_camera:
        _frame_runner()
    if first_person_active:
        var reach := _reach_weight(state)
        _play_viewmodel_grips(state, reach)
        _update_first_person(delta, state, speed, reach)
    if cast_flash_pending and _cast_phase() >= CAST_FLASH_PHASE:
        cast_flash_pending = false
        _cast_flash()


func sample_roll_eye(phase: float, normal_view: Transform3D) -> Transform3D:
    # Sample the head on the same frame and from the same rig that draws the roll.
    body.position = Vector3.ZERO
    body.rotation.y = 0.0
    _update_body_pose(&"roll", 0.0)
    full_pose.seek(phase * full_pose.current_animation_length, true, true)
    var eye := body_skeleton.global_transform * body_skeleton.get_bone_global_pose(head_bone)
    eye.basis = eye.basis.orthonormalized()
    eye.origin += eye.basis * ROLL_EYE_OFFSET
    var blend := smoothstep(0.0, 0.13, phase) * (1.0 - smoothstep(0.83, 1.0, phase))
    var view := normal_view.interpolate_with(eye, blend)

    # The animated head can pass close to the roof or duct while the player capsule stays upright.
    var anchor := player.global_position + Vector3.UP * 0.43
    roll_camera_query.transform = Transform3D(Basis.IDENTITY, anchor)
    roll_camera_query.motion = view.origin - anchor
    var clearance := get_world_3d().direct_space_state.cast_motion(roll_camera_query)[0]
    view.origin = anchor + roll_camera_query.motion * clearance
    return view


func _update_body_facing(delta: float, state: Player.State, clip: StringName, travel: Vector3) -> void:
    if state == Player.State.VAULTING:
        # The vault path is committed, even when the player turns their view.
        gait_reversed = false
        body.rotation.y = _local_travel_yaw(player.vault_direction)
        return
    if state == Player.State.SLIDING:
        gait_reversed = false
        if travel.length_squared() > 0.0625:
            slide_direction = travel
        elif active_clip != &"slide":
            slide_direction = -player.global_basis.z
        body.rotation.y = _local_travel_yaw(slide_direction)
        return

    var target_yaw := 0.0
    if GAIT_SPEEDS.has(clip):
        target_yaw = _local_travel_yaw(travel)
        var reverse_angle := deg_to_rad(85.0 if gait_reversed else 100.0)
        gait_reversed = absf(target_yaw) > reverse_angle
        if gait_reversed:
            target_yaw = wrapf(target_yaw + PI, -PI, PI)
    else:
        gait_reversed = false
    body.rotation.y = lerp_angle(body.rotation.y, target_yaw, 1.0 - exp(-delta * 13.0))


func _local_travel_yaw(travel: Vector3) -> float:
    var direction := player.global_basis.inverse() * travel
    return atan2(-direction.x, -direction.z)


func _update_body_pose(clip: StringName, speed: float) -> void:
    if active_clip != clip:
        var phase := _clip_start_phase(clip)
        if GAIT_SPEEDS.has(clip) and GAIT_SPEEDS.has(active_clip):
            phase = _body_phase()
        active_clip = clip
        var blend := 0.11 if GAIT_SPEEDS.has(clip) else 0.075
        if clip in [&"land", &"hard_land", &"vault", &"jump"]:
            blend = 0.055
        if clip == &"roll":
            # The gameplay clock seeks this clip directly, so an idle-driven blend cannot finish.
            blend = 0.0
        full_pose.play(clip, blend)
        if phase > 0.0:
            full_pose.seek(phase * full_pose.get_animation(clip).length)
    if clip == &"slide" and full_pose.assigned_animation == &"slide" \
        and (not full_pose.is_playing() or _body_phase() >= 0.9):
        full_pose.play(&"slide_loop", 0.04)
    full_pose.speed_scale = 0.0 if clip == &"roll" else _clip_speed(clip, speed)


func _body_phase() -> float:
    return full_pose.current_animation_position / full_pose.current_animation_length \
        if full_pose.is_playing() else 0.0


func _clip_start_phase(clip: StringName) -> float:
    match clip:
        &"vault":
            return player.vault_progress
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
        var rate := clampf(speed / float(GAIT_SPEEDS[clip]), 0.15, 1.45)
        return -rate if gait_reversed else rate
    var duration := 0.0
    match clip:
        &"land":
            duration = SOFT_LANDING_TIME
        &"hard_land":
            duration = Player.HARD_LANDING_DURATION
        &"vault":
            duration = player.vault_duration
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


func _reach_weight(state: Player.State) -> float:
    if state == Player.State.WALLRUN_HORIZONTAL:
        var toward_wall := -player.wallrun_normal
        var wall_side_in_view := first_person_camera.global_basis.x.dot(toward_wall) * player.wallrun_side
        var looking_into_wall := (-first_person_camera.global_basis.z).dot(toward_wall)
        return smoothstep(0.08, 0.80, wall_side_in_view) * (1.0 - smoothstep(0.28, 0.80, looking_into_wall))

    var gaze := -first_person_camera.global_basis.z
    if state == Player.State.WALL_JUMP:
        return smoothstep(0.10, 0.80, gaze.dot(-player.wall_jump_normal))
    if state == Player.State.VAULTING:
        var toward_lip := first_person_camera.global_position.direction_to(_vault_lip())
        return smoothstep(0.10, 0.75, gaze.dot(toward_lip))
    return 0.0


func _vault_lip() -> Vector3:
    return player.vault_end - Vector3.UP * 0.04 - player.vault_direction * 0.28


func _play_viewmodel_grips(state: Player.State, reach: float) -> void:
    var left_grip: StringName = &"left_relaxed"
    var right_grip: StringName = &"relaxed"
    match state:
        Player.State.GROUND:
            if landing_time > 0.07:
                left_grip = &"left_brace"
                right_grip = &"brace"
        Player.State.WALLRUN_HORIZONTAL:
            var already_reaching := left_pose.assigned_animation == &"left_reach" or projector_pose.assigned_animation == &"reach"
            if reach > (0.25 if already_reaching else 0.38):
                if player.wallrun_side < 0.0:
                    left_grip = &"left_reach"
                else:
                    right_grip = &"reach"
        Player.State.WALL_JUMP:
            if reach > 0.32:
                left_grip = &"left_reach"
                right_grip = &"reach"
        Player.State.VAULTING:
            if reach > 0.32 and player.vault_progress < 0.68:
                left_grip = &"left_reach"
        Player.State.SLIDING, Player.State.HARD_LANDING:
            left_grip = &"left_brace"
            right_grip = &"brace"
    if left_pose.assigned_animation != left_grip:
        left_pose.play(left_grip, 0.085)
    if preview_cast_remaining <= 0.0 and projector_pose.assigned_animation != right_grip:
        projector_pose.play(right_grip, 0.085)


func _update_first_person(delta: float, state: Player.State, speed: float, reach: float) -> void:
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
            left_target += Vector3(-0.15, -0.065, -0.06)
            left_rotation = Vector3(13.0, -42.0, 18.0)
        Player.State.HARD_LANDING:
            brace = smoothstep(0.0, 0.68, player.hard_landing_timer / Player.HARD_LANDING_DURATION)
        Player.State.WALLRUN_HORIZONTAL:
            if player.wallrun_side < 0.0:
                left_target = left_target.lerp(Vector3(-0.43, -0.19, -0.54), reach)
                left_rotation = left_rotation.lerp(Vector3(15.0, 24.0, -34.0), reach)
            else:
                right_target = right_target.lerp(Vector3(0.44, -0.22, -0.52), reach)
                right_rotation = right_rotation.lerp(Vector3(14.0, -28.0, 32.0), reach)
        Player.State.WALL_JUMP:
            var climb := smoothstep(0.0, 0.18, 1.0 - player.wall_jump_timer / Player.WALL_JUMP_DURATION) * reach
            left_target = left_target.lerp(Vector3(-0.25, -0.22, -0.55), climb)
            right_target = right_target.lerp(Vector3(0.26, -0.23, -0.55), climb)
            left_rotation = left_rotation.lerp(Vector3(22.0, -18.0, 20.0), climb)
            right_rotation = right_rotation.lerp(Vector3(18.0, 16.0, -15.0), climb)
        Player.State.VAULTING:
            var plant := _pose_envelope(player.vault_progress, 0.28, 0.50) * reach
            var lip_in_view := first_person_camera.to_local(_vault_lip())
            var hand_height := clampf(lip_in_view.y * 0.38, -0.36, -0.15)
            left_target = left_target.lerp(Vector3(-0.18, hand_height, -0.60), plant)
            left_rotation = left_rotation.lerp(Vector3(20.0, -16.0, 20.0), plant)
            right_target.y -= 0.07 * plant
        Player.State.AIR:
            var rise := smoothstep(0.0, player.jump_velocity, player.velocity.y)
            var fall := smoothstep(0.0, 9.0, -player.velocity.y)
            var push := smoothstep(0.0, Player.WALL_BOOST_DURATION, player.wall_boost_timer)
            left_target += Vector3(-0.065 * fall, 0.12 * rise + 0.07 * fall, -0.065 * rise - 0.07 * push)
            right_target += Vector3(0.045 * fall, 0.03 * fall - 0.04 * rise, 0.02 * rise - 0.07 * push)
            left_rotation.x += 14.0 * rise + 12.0 * fall
            right_rotation.x += 10.0 * fall - 8.0 * rise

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

    if state in [Player.State.WALLRUN_HORIZONTAL, Player.State.WALL_JUMP]:
        var wall := player.wallrun_contact_plane if state == Player.State.WALLRUN_HORIZONTAL else player.wall_jump_contact_plane
        _clear_hand_from_wall(right, right_skeleton, wall)
        _clear_hand_from_wall(left, left_skeleton, wall)


func _clear_hand_from_wall(hand: Node3D, rig: Skeleton3D, wall: Plane) -> void:
    var correction := 0.0
    for index in rig.get_bone_count():
        var joint := rig.to_global(rig.get_bone_global_pose(index).origin)
        correction = maxf(correction, HAND_WALL_MARGIN - wall.distance_to(joint))
    if correction > 0.0:
        hand.global_position += wall.normal * correction


func _cast_phase() -> float:
    return 1.0 - preview_cast_remaining / CAST_DURATION


func _pose_envelope(progress: float, rise_end: float, fall_start: float) -> float:
    return smoothstep(0.0, rise_end, progress) * (1.0 - smoothstep(fall_start, 1.0, progress))
