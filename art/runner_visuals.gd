extends Node3D

const RUNNER := preload("res://art/models/vector_runner.glb")
const RIGHT_HAND := preload("res://art/models/right_gauntlet.glb")
const LEFT_HAND := preload("res://art/models/left_glove.glb")
const FX_SCRIPT := preload("res://art/vector_fx.gd")

enum Movement { GROUND, AIR, SLIDING, WALLRUN_HORIZONTAL, WALLRUN_VERTICAL, HANGING, MANTLING, SPEED_VAULT, ROLLING, HARD_LANDING }

const LOOPING := [&"idle", &"walk", &"run", &"sprint", &"fall", &"wall_run_left", &"wall_run_right", &"ledge_hang"]
const RIGHT_REST := Vector3(0.245, -0.25, -0.52)
const LEFT_REST := Vector3(-0.245, -0.285, -0.45)
const FIRST_PERSON_BODY_BACK := 0.27
const BACK_REVIEW := Vector3(-1.55, 1.54, 3.0)
const FRONT_REVIEW := Vector3(-1.17, 1.39, -2.6)
const SOFT_LANDING_TIME := 0.28
const SPEED_VAULT_TIME := 0.26 # The vault window in the prototype controller.

var player: CharacterBody3D
var first_person_camera: Camera3D
var orbit_camera: Camera3D
var review_fill: OmniLight3D
var body: Node3D
var legs: MeshInstance3D
var body_modules: Array[Node] = []
var arm_modules: Array[Node] = []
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
var step_phase := 0.0
var prior_state := Movement.GROUND
var prior_fall_speed := 0.0
var landing_time := 0.0
var active_clip: StringName = &"idle"
var first_person_active := false

func configure(character: CharacterBody3D, camera: Camera3D, effects: Node3D) -> void:
    player = character
    first_person_camera = camera
    fx = effects
    body = RUNNER.instantiate() as Node3D
    body.name = "VectorRunner"
    add_child(body)
    legs = body.find_child("RunnerLegs", true, false) as MeshInstance3D
    body_modules = body.find_children("RunnerBody*", "MeshInstance3D", true, false)
    arm_modules = body.find_children("RunnerArms*", "MeshInstance3D", true, false)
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
    _sync_camera_presentation(true)

func _disable_viewmodel_shadows(model: Node3D) -> void:
    for geometry in model.find_children("*", "GeometryInstance3D", true, false):
        (geometry as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _sync_camera_presentation(force := false) -> void:
    var active_camera := get_viewport().get_camera_3d()
    var in_first_person := active_camera == first_person_camera
    review_fill.visible = active_camera == orbit_camera and inspect_from_front
    if in_first_person == first_person_active and not force:
        return
    first_person_active = in_first_person
    body.position.z = FIRST_PERSON_BODY_BACK if in_first_person else 0.0
    var upper_cast_mode := (GeometryInstance3D.SHADOW_CASTING_SETTING_ON
        if not in_first_person else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
    for node in body_modules:
        var geometry := node as MeshInstance3D
        var concealed := node.name in [&"RunnerBody_Hood", &"RunnerBody_Visor"]
        geometry.cast_shadow = upper_cast_mode if concealed else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
    for node in arm_modules:
        (node as MeshInstance3D).cast_shadow = upper_cast_mode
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
    preview_cast_remaining = projector_pose.get_animation(&"portal_cast").length
    projector_pose.play(&"portal_cast")
    projector_pose.seek(0.0, true)
    cast_flash_pending = true

func reset_after_respawn() -> void:
    preview_cast_remaining = 0.0
    cast_flash_pending = false
    landing_time = 0.0
    prior_state = Movement.GROUND
    prior_fall_speed = 0.0
    _play_viewmodel_grips(Movement.GROUND)

func _cast_flash() -> void:
    var direction := -right.global_basis.z.normalized()
    fx.pulse(cast_muzzle.global_position, direction, cast_color, 0.15)
    fx.burst(cast_muzzle.global_position, direction, cast_color.lightened(0.5))

func update_art(delta: float) -> void:
    _sync_camera_presentation()
    var state: int = player.get("current_state")
    var speed := Vector2(player.velocity.x, player.velocity.z).length()
    if preview_cast_remaining > 0.0:
        preview_cast_remaining = maxf(0.0, preview_cast_remaining - delta)
    if cast_flash_pending and projector_pose.current_animation_position >= 0.28:
        cast_flash_pending = false
        _cast_flash()
    if state == Movement.GROUND and prior_state == Movement.AIR and prior_fall_speed < -3.2:
        landing_time = SOFT_LANDING_TIME
    else:
        landing_time = maxf(0.0, landing_time - delta)
    var clip := _character_clip(state, speed)
    if active_clip != clip:
        active_clip = clip
        full_pose.speed_scale = _clip_speed(clip, speed)
        full_pose.play(clip, 0.045 if clip in [&"land", &"vault", &"mantle", &"roll"] else 0.085)
    elif clip in [&"walk", &"run", &"sprint"]:
        full_pose.speed_scale = _clip_speed(clip, speed)
    if get_viewport().get_camera_3d() == orbit_camera:
        _frame_runner()
    if first_person_active:
        _play_viewmodel_grips(state)
        _update_first_person(delta, state, speed)
    prior_state = state
    prior_fall_speed = player.velocity.y

func _clip_speed(clip: StringName, speed: float) -> float:
    var duration := 0.0
    match clip:
        &"walk", &"run", &"sprint":
            return clampf(speed / 6.5, 0.85, 1.55)
        &"land":
            duration = SOFT_LANDING_TIME
        &"hard_land":
            duration = float(player.get("hard_landing_timer"))
        &"vault":
            duration = SPEED_VAULT_TIME
        &"mantle":
            duration = float(player.get("mantle_duration"))
        &"roll":
            duration = float(player.get("roll_duration"))
    return full_pose.get_animation(clip).length / duration if duration > 0.0 else 1.0

func _character_clip(state: int, speed: float) -> StringName:
    if preview_cast_remaining > 0.0 and state == Movement.GROUND and speed < 1.0:
        return &"portal_cast"
    match state:
        Movement.GROUND:
            if landing_time > 0.0:
                return &"land"
            if speed > 7.0:
                return &"sprint"
            if speed > 4.45:
                return &"run"
            return &"walk" if speed > 0.38 else &"idle"
        Movement.AIR:
            return &"jump" if player.velocity.y > 0.8 else &"fall"
        Movement.SLIDING:
            return &"slide"
        Movement.WALLRUN_HORIZONTAL:
            return &"wall_run_left" if float(player.get("wallrun_side")) < 0.0 else &"wall_run_right"
        Movement.WALLRUN_VERTICAL:
            return &"wall_climb"
        Movement.HANGING:
            return &"ledge_hang"
        Movement.MANTLING:
            return &"mantle"
        Movement.SPEED_VAULT:
            return &"vault"
        Movement.ROLLING:
            return &"roll"
        Movement.HARD_LANDING:
            return &"hard_land"
    return &"idle"

func _play_viewmodel_grips(state: int) -> void:
    var left_grip: StringName = &"left_relaxed"
    var right_grip: StringName = &"relaxed"
    match state:
        Movement.WALLRUN_HORIZONTAL:
            if float(player.get("wallrun_side")) < 0.0:
                left_grip = &"left_reach"
            else:
                right_grip = &"reach"
        Movement.WALLRUN_VERTICAL, Movement.HANGING, Movement.MANTLING:
            left_grip = &"left_reach"
            right_grip = &"reach"
        Movement.SPEED_VAULT:
            left_grip = &"left_reach"
        Movement.SLIDING, Movement.ROLLING, Movement.HARD_LANDING:
            left_grip = &"left_brace"
            right_grip = &"brace"
    if left_pose.assigned_animation != left_grip:
        left_pose.play(left_grip, 0.11)
    if preview_cast_remaining <= 0.0 and projector_pose.assigned_animation != right_grip:
        projector_pose.play(right_grip, 0.11)

func _update_first_person(delta: float, state: int, speed: float) -> void:
    step_phase = fmod(step_phase + delta * (4.4 + minf(speed, 16.0) * 0.73), TAU)
    var drive := clampf(speed / 11.5, 0.0, 1.0)
    var swing := sin(step_phase) * drive if state == Movement.GROUND else 0.0
    var right_target := RIGHT_REST + Vector3(0.014 * swing, 0.044 * swing, 0.05 * swing)
    var left_target := LEFT_REST - Vector3(0.016 * swing, 0.063 * swing, 0.05 * swing)
    var right_rotation := Vector3(1.0 + 9.0 * swing, 12.0, -9.0)
    var left_rotation := Vector3(4.0 - 12.0 * swing, -15.0, 11.0)
    match state:
        Movement.SLIDING:
            right_target += Vector3(0.10, -0.08, -0.05)
            left_target += Vector3(-0.11, -0.04, -0.05)
            left_rotation = Vector3(13.0, -45.0, 18.0)
        Movement.ROLLING, Movement.HARD_LANDING:
            right_target = Vector3(0.225, -0.20, -0.48)
            left_target = Vector3(-0.225, -0.19, -0.48)
            right_rotation.x = -38.0
            left_rotation.x = -34.0
        Movement.WALLRUN_HORIZONTAL:
            if float(player.get("wallrun_side")) < 0.0:
                left_target = Vector3(-0.43, -0.19, -0.54)
                left_rotation = Vector3(15.0, 24.0, -34.0)
            else:
                right_target = Vector3(0.44, -0.22, -0.52)
                right_rotation = Vector3(14.0, -28.0, 32.0)
        Movement.WALLRUN_VERTICAL, Movement.HANGING, Movement.MANTLING:
            left_target = Vector3(-0.25, -0.23, -0.55)
            left_rotation = Vector3(22.0, -18.0, 20.0)
            right_target = Vector3(0.26, -0.24, -0.55)
            right_rotation = Vector3(18.0, 16.0, -15.0)
        Movement.SPEED_VAULT:
            left_target = Vector3(-0.17, -0.15, -0.59)
            left_rotation = Vector3(22.0, -18.0, 20.0)
            right_target.y -= 0.04
        Movement.AIR:
            left_target.y += 0.055
            right_target.y -= 0.025
    if preview_cast_remaining > 0.0:
        right_target = Vector3(0.19, -0.145, -0.56)
        right_rotation = Vector3(2.0, 13.0, -6.0)
    else:
        var looking_down := smoothstep(0.64, 0.97, first_person_camera.global_basis.z.y)
        right_target += Vector3(0.12, -0.29, 0.02) * looking_down
        left_target += Vector3(-0.12, -0.30, 0.02) * looking_down
    var weight := 1.0 - exp(-delta * 15.0)
    right.position = right.position.lerp(right_target, weight)
    left.position = left.position.lerp(left_target, weight)
    right.rotation_degrees = right.rotation_degrees.lerp(right_rotation, weight)
    left.rotation_degrees = left.rotation_degrees.lerp(left_rotation, weight)
