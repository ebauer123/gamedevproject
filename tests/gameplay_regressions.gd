extends SceneTree
# Run after import: godot --headless --path . --script res://tests/gameplay_regressions.gd

const LEVEL := preload("res://scenes/main.tscn")
const Player := preload("res://scripts/player.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level := LEVEL.instantiate()
	root.add_child(level)
	current_scene = level
	var player := level.get_node("Player") as Player
	await _frames(35)
	# These cases supply their own look input. Ignore hardware mouse movement.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _verify_wallrun(player)
	await _verify_wall_hand_clearance(player)
	await _verify_launch_momentum(player)
	await _verify_buffered_wall_boost(player)
	await _verify_wall_jump(player)
	await _verify_auto_vault(player)
	await _verify_controls(player)
	await _verify_rolls(player)
	await _verify_body_animation(player)
	await _verify_directional_animation(player)
	await _verify_slide_animation(player)
	await _verify_slide_turn_and_edge(player)
	await _verify_portals(player)
	current_scene = null
	level.queue_free()
	for sound in root.get_node("SoundManager").get_children():
		if sound is AudioStreamPlayer:
			sound.stop()
	await _frames(8)
	quit(0 if failures == 0 else 1)


func _verify_wallrun(player: Player) -> void:
	await _start_wallrun(player)
	_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL, "The billboard starts a wallrun")
	var right_roll := rad_to_deg(player.camera.rotation.z)
	_expect(player.wallrun_side == 1.0 and right_roll > 8.0,
		"The right wall uses the original positive camera roll (%.1f degrees)" % right_roll)
	player._look(Vector2(-100.0, -20.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	await _frames(10)
	var visuals := player.get_node("RunnerVisuals")
	_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL and player.velocity.z < -8.0
		and player.head.rotation.y > deg_to_rad(95.0) and is_zero_approx(player.head.rotation.z)
		and is_equal_approx(player.head.rotation.x, deg_to_rad(20.0))
		and visuals.active_clip == &"wall_run_right",
		"Looking 100 degrees away and up keeps the wallrun movement and animation (state %s, look %s, clip %s)"
		% [player.current_state, player.head.rotation_degrees, visuals.active_clip])
	_expect(visuals.projector_pose.assigned_animation == &"relaxed",
		"The wall hand relaxes when the player looks away")
	player._look(Vector2(55.0, 20.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	var aim := (-player.camera.global_basis.z).slide(Vector3.UP).normalized()
	var run_speed := player.velocity.slide(Vector3.UP).length()
	var wall_x := player.position.x
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var launch := player.velocity.slide(Vector3.UP)
	_expect(player.current_state == Player.State.AIR and launch.normalized().dot(aim) > 0.98
		and launch.length() > run_speed + 1.5,
		"Wall-boost launches toward the view and adds speed")
	await _frames(15)
	_expect(wall_x - player.position.x > 0.7 and player.wall_boost_timer <= 0.0
		and absf(player.velocity.slide(Vector3.UP).length() - run_speed) < 0.08,
		"Wall-boost clears the wall and tapers back to wallrun speed")

	await _start_wallrun(player)
	_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL, "Respawning clears the previous wall")
	player.wallrun_timer = 0.025
	await _frames(15)
	_expect(player.current_state == Player.State.AIR, "An expired wallrun cannot renew itself on the same wall")

	await _start_wallrun(player, 3.5)
	var left_roll := rad_to_deg(player.camera.rotation.z)
	_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL
		and player.wallrun_side == -1.0 and left_roll < -8.0,
		"The left wall uses the original negative camera roll (%.1f degrees)" % left_roll)

	await _start_wallrun(player)
	player._look(Vector2(-45.0, 35.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	_expect(player.wall_boost_timer > 0.0 and player.velocity.y < -2.0,
		"Wall-boost follows a downward aim")

	player.teleport_to(Vector3(2.1, 4.65, -45.0), 0.0)
	player.current_state = Player.State.AIR
	player.momentum = 1.0
	player.velocity = Vector3(0, 0, 8.0)
	var view_before := player.camera.global_basis.z.normalized()
	await _frames(2)
	var view_after := player.camera.global_basis.z.normalized()
	_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL and view_before.dot(view_after) > 0.999,
		"Entering a wallrun while moving backward preserves the camera view")


func _verify_wall_hand_clearance(player: Player) -> void:
	await _start_wallrun(player)
	var visuals := player.get_node("RunnerVisuals")
	var previous_yaw := 0.0
	for yaw in [20.0, 45.0, 70.0, 90.0, 100.0]:
		player._look(Vector2(yaw - previous_yaw, 0.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
		previous_yaw = yaw
		await _frames(5)
		var normal := player.wallrun_normal
		var origin := player.camera.global_position
		var wall := player._world_ray(origin, origin - normal)
		_expect(player.current_state == Player.State.WALLRUN_HORIZONTAL and not wall.is_empty()
			and _hands_clear_wall(visuals, wall, normal),
			"The hands and gauntlet clear the wall at %.0f degrees of free look" % yaw)


func _hands_clear_wall(visuals: Node3D, wall: Dictionary, normal: Vector3) -> bool:
	var contact: Vector3 = wall.position
	for hand: Node3D in [visuals.left, visuals.right]:
		var skeleton := hand.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		for index in skeleton.get_bone_count():
			var joint := skeleton.to_global(skeleton.get_bone_global_pose(index).origin)
			if (joint - contact).dot(normal) < -0.005:
				return false
	return true


func _verify_launch_momentum(player: Player) -> void:
	await _start_wallrun(player)
	player._look(Vector2(-45.0, -55.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var initial_lift := player.velocity.y
	var elapsed_frames := 15
	await _frames(elapsed_frames)
	var lift_without_gravity := player.velocity.y + player.gravity * elapsed_frames / Engine.physics_ticks_per_second
	_expect(initial_lift - lift_without_gravity > 1.5 and player.wall_boost_timer <= 0.0,
		"An upward wall-boost sheds its vertical bonus when the timer expires")

	await _start_wallrun(player)
	player.current_speed = 6.2
	var wall_speed := player.velocity.slide(Vector3.UP).length()
	player._look(Vector2(-35.0, -15.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	Input.action_press("move_forward")
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	await _frames(25)
	Input.action_release("move_forward")
	_expect(player.current_state == Player.State.AIR
		and player.velocity.slide(Vector3.UP).length() > wall_speed * 0.93,
		"Holding forward in the launch direction keeps wallrun momentum after the burst")


func _start_wallrun(player: Player, start_x: float = 2.1) -> void:
	player.teleport_to(Vector3(start_x, 4.65, -41.0), 0.0)
	player.current_state = Player.State.AIR
	player.momentum = 1.0
	player.velocity = Vector3(0, 0, -8.0)
	await _frames(12)


func _verify_buffered_wall_boost(player: Player) -> void:
	player.teleport_to(Vector3(1.5, 4.65, -41.0), 0.0)
	player.current_state = Player.State.AIR
	player.momentum = 0.8
	player.velocity = Vector3(5.0, 1.0, -7.0)
	player.ray_wall_right.force_raycast_update()
	_expect(not player.ray_wall_right.is_colliding(), "The approach starts outside wallrun range")
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var entered_wallrun := false
	for tick in 8:
		await physics_frame
		entered_wallrun = entered_wallrun or player.current_state == Player.State.WALLRUN_HORIZONTAL
	_expect(not entered_wallrun and player.wall_boost_timer > 0.0 and player.velocity.x < 0.0,
		"A Space press before side contact triggers wall-boost directly")

	player.teleport_to(Vector3(2.1, 6.5, -45.0), 0.0)
	player.current_state = Player.State.AIR
	player.momentum = 0.8
	player.velocity = Vector3.DOWN * 4.0
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	_expect(player.current_state == Player.State.AIR and player.wall_boost_timer == 0.0
		and player.velocity.y < -4.0,
		"Falling straight down beside a wall cannot boost even with flow remaining")


func _verify_wall_jump(player: Player) -> void:
	player.teleport_to(Vector3(0, 1.8, -28.49), 0.0)
	player.current_state = Player.State.AIR
	player.velocity = Vector3(0, 0, -0.5)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	_expect(player.current_state == Player.State.WALL_JUMP and player.velocity.y > 5.5,
		"The first Space against the wall starts a vertical wall jump")
	await _frames(2)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	_expect(player.current_state == Player.State.AIR and player.velocity.z > 5.0
		and player.global_basis.z.z < -0.95,
		"The next Space on the same contact turns and kicks away immediately")

	player.teleport_to(Vector3(0, 2.10, -28.793), 0.0)
	player.current_state = Player.State.AIR
	player.velocity = Vector3(0, 0, -0.5)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	player._look(Vector2(-90.0, 0.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	await _frames(14)
	var near_top := player.current_state == Player.State.WALL_JUMP and player.global_position.y > 3.0
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	_expect(near_top and player.current_state == Player.State.AIR and player.velocity.z > 5.0,
		"Space still kicks off near the top while the lower capsule touches the wall")


func _verify_auto_vault(player: Player) -> void:
	player.teleport_to(Vector3(0, 0.02, 2.2), 0.0)
	await _frames(10)
	Input.action_press("move_forward")
	var vaulted := false
	for tick in 42:
		await physics_frame
		vaulted = vaulted or player.current_state == Player.State.VAULTING
		if vaulted and player.current_state != Player.State.VAULTING:
			break
	Input.action_release("move_forward")
	_expect(vaulted and player.global_position.y > 1.08 and player.global_position.z < 0.4,
		"Moving into the AC crate vaults automatically without a jump or springboard launch")

	player.teleport_to(Vector3(0, 0.02, -6.9), 0.0)
	await _frames(12)
	Input.action_press("move_forward")
	var launched := false
	for tick in 32:
		await physics_frame
		if player.current_state == Player.State.AIR and player.velocity.y > 6.0:
			launched = true
			break
	Input.action_release("move_forward")
	_expect(launched, "The separate springboard still launches the runner")

	player.teleport_to(Vector3(0, 4.02, -96.55), 0.0)
	await _frames(12)
	Input.action_press("move_forward")
	var reached_summit := false
	for tick in 78:
		await physics_frame
		if player.is_on_floor() and player.global_position.y > 5.9 and player.global_position.z < -104.55:
			reached_summit = true
			break
	Input.action_release("move_forward")
	_expect(reached_summit, "The final springboard reaches the summit while holding forward")


	player.teleport_to(Vector3(0, 2.88, -28.72), 0.0)
	player.current_state = Player.State.AIR
	player.velocity = Vector3(0, 0, -4.0)
	Input.action_press("move_forward")
	await _frames(24)
	Input.action_release("move_forward")
	_expect(player.global_position.y >= 4.19 and player.global_position.z < -29.45,
		"Approaching the Tic-Tac ledge in the air vaults onto the roof automatically")

	player.teleport_to(Vector3(0, 1.02, -27.8), 0.0)
	await _frames(12)
	Input.action_press("move_forward")
	await _frames(8)
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	var near_wall := false
	for tick in 24:
		await physics_frame
		player.ray_wall_front.force_raycast_update()
		if player.ray_wall_front.is_colliding() and player.global_position.y > 1.70:
			near_wall = true
			break
	if near_wall:
		Input.action_press("jump")
		await _frames(2)
		Input.action_release("jump")
	await _frames(45)
	Input.action_release("move_forward")
	_expect(near_wall and player.global_position.y >= 4.19 and player.global_position.z < -29.45,
		"A normal jump, wall jump, and automatic vault climb the full Tic-Tac wall")


func _verify_controls(player: Player) -> void:
	player.teleport_to(Vector3(3.8, 0.02, 6.0), 0.0)
	await _frames(12)
	player.momentum = 1.0
	Input.action_press("move_forward")
	_send_key(KEY_SHIFT, true)
	await _frames(2)
	_send_key(KEY_SHIFT, true, true)
	_send_key(KEY_SHIFT, false)
	await _frames(6)
	_expect(player.sprint_enabled and player.current_speed >= 10.0,
		"Shift toggles sprint on and releasing it keeps sprint active")
	_send_key(KEY_SHIFT, true)
	await _frames(2)
	_send_key(KEY_SHIFT, false)
	Input.action_release("move_forward")
	_expect(not player.sprint_enabled and player.current_speed < 6.5,
		"Pressing Shift again returns to jogging")

	var hud := current_scene.get_node("HUD")
	var panel := hud.get_node("PausePanel") as Control
	_send_key(KEY_ESCAPE, true)
	await process_frame
	var offset := panel.get_global_rect().get_center() - root.get_visible_rect().get_center()
	_expect(paused and panel.visible and offset.length() <= 2.0,
		"Pressing Escape opens a centered pause menu (offset %s)" % offset)
	_send_key(KEY_ESCAPE, true, true)
	_send_key(KEY_SHIFT, true)
	await process_frame
	_expect(paused and panel.visible and not player.sprint_enabled,
		"Holding Escape keeps the pause menu open and blocks sprint input")
	_send_key(KEY_SHIFT, false)
	_send_key(KEY_ESCAPE, false)
	_send_key(KEY_ESCAPE, true)
	await process_frame
	_send_key(KEY_ESCAPE, false)
	_expect(not paused and not panel.visible, "A fresh Escape press resumes play")
	if paused:
		hud._on_resume_pressed()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _send_key(key: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _start_landing_roll(player: Player, look_pitch: float, start := Vector3(3.8, 6.0, 6.0)) -> void:
	player.teleport_to(start, 0.0)
	player.head.rotation.x = look_pitch
	Input.action_press("crouch")
	for tick in 120:
		await physics_frame
		if player.current_state == Player.State.ROLLING:
			break
	Input.action_release("crouch")


func _verify_rolls(player: Player) -> void:
	await _start_landing_roll(player, 0.0)
	_expect(player.current_state == Player.State.ROLLING, "Landing the drop while crouching starts a roll")
	var saw_inversion := false
	var no_arms := true
	var samples := 0
	var rotation_error := 0.0
	var position_error := 0.0
	var phase_error := 0.0
	var last_eye_height := 0.0
	var rig := player.get_node("RunnerVisuals")
	var skeleton: Skeleton3D = rig.body_skeleton
	for tick in 36:
		await physics_frame
		await create_timer(0.0).timeout
		if player.current_state != Player.State.ROLLING:
			break
		var phase := player.roll_timer / player.roll_duration
		last_eye_height = player.camera.global_position.y - player.global_position.y
		no_arms = no_arms and not rig.left.visible and not rig.right.visible
		if phase > 0.04:
			phase_error = maxf(phase_error, absf(phase - float(rig._body_phase())))
		if phase >= 0.15 and phase <= 0.8:
			var animated_head := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head"))
			var eye := animated_head * Vector3(0, 0.07, -0.12)
			var wanted := animated_head.basis.orthonormalized().get_rotation_quaternion()
			var actual := player.camera.global_basis.orthonormalized().get_rotation_quaternion()
			rotation_error = maxf(rotation_error, wanted.angle_to(actual))
			position_error = maxf(position_error, eye.distance_to(player.camera.global_position))
			saw_inversion = saw_inversion or player.camera.global_basis.y.y < -0.7
			samples += 1
	_expect(phase_error < 0.05, "The rendered roll stays on the gameplay clock (phase error %.3f)" % phase_error)
	_expect(samples >= 3 and saw_inversion and rotation_error < 0.02 and position_error < 0.02,
		"The camera follows the animated eye position and rotation through the somersault (%.3f m, %.2f degrees)"
		% [position_error, rad_to_deg(rotation_error)])
	_expect(no_arms and rig.left.visible and rig.right.visible,
		"Both first-person arms disappear throughout the roll and return on landing")
	var smooth_standing := player.current_state == Player.State.GROUND
	var largest_eye_step := 0.0
	for frame in 10:
		var eye_height := player.camera.global_position.y - player.global_position.y
		var eye_step := eye_height - last_eye_height
		largest_eye_step = maxf(largest_eye_step, eye_step)
		smooth_standing = smooth_standing and eye_step < maxf(0.20, 7.0 * player.get_process_delta_time())
		last_eye_height = eye_height
		await create_timer(0.0).timeout
	_expect(smooth_standing, "The eye rises smoothly when standing after a roll (largest step %.3f m)" % largest_eye_step)
	await _frames(42)
	_expect(absf(player.camera.rotation_degrees.x) < 1.0 and absf(player.camera.position.y) < 0.01,
		"The roll camera settles back into the player's aim (pitch %.2f, height offset %.3f)"
		% [player.camera.rotation_degrees.x, player.camera.position.y])

	await _start_landing_roll(player, deg_to_rad(-80.0))
	await _frames(59)
	_expect(player.camera.global_basis.z.dot(player.head.global_basis.z) > 0.999
		and is_equal_approx(player.head.rotation.x, deg_to_rad(-80.0)),
		"Finishing a roll restores steep downward aim")

	await _start_landing_roll(player, 0.0, Vector3(2.0, 6.0, 0.6))
	var duct := current_scene.get_node("VentDuctSlide1/DuctCollision") as CollisionShape3D
	var half_size := (duct.shape as BoxShape3D).size * 0.5
	var saw_duct := false
	var highest_eye := -INF
	for tick in 38:
		await physics_frame
		await create_timer(0.0).timeout
		var eye := duct.to_local(player.camera.global_position)
		if absf(eye.x) < half_size.x and absf(eye.z) < half_size.z:
			saw_duct = true
			highest_eye = maxf(highest_eye, eye.y)
	_expect(saw_duct and highest_eye < -half_size.y - 0.08 and player.current_state == Player.State.SLIDING,
		"Rolling into the duct keeps the eye below its underside and resumes a slide")

	player.teleport_to(Vector3(0, 3.2, 8.4), PI)
	player.current_state = Player.State.AIR
	Input.action_press("crouch")
	var rolled := false
	var airborne_roll := false
	for tick in 100:
		await physics_frame
		if player.current_state == Player.State.ROLLING:
			rolled = true
			airborne_roll = airborne_roll or not player.is_on_floor()
		elif rolled:
			break
	Input.action_release("crouch")
	_expect(rolled and not airborne_roll and player.current_state == Player.State.AIR,
		"Rolling off the rooftop edge switches to falling")


func _verify_body_animation(player: Player) -> void:
	var visuals := player.get_node("RunnerVisuals")
	_expect(visuals.full_pose.get_animation(&"run").resource_name == "Jog_Fwd_Loop"
		and visuals.full_pose.get_animation(&"roll").resource_name == "Roll"
		and visuals.full_pose.get_animation(&"slide_loop").resource_name == "Slide_Loop",
		"The live runner uses the retargeted Quaternius clips from both packs")
	player.teleport_to(Vector3(3.8, 1.0, 4.0), 0.0)
	var saw_soft_landing := false
	for tick in 40:
		await physics_frame
		if visuals.active_clip == &"land" and visuals.projector_pose.assigned_animation == &"brace":
			saw_soft_landing = true
			break
	_expect(saw_soft_landing, "A real soft landing triggers the body clip and first-person brace")
	await _frames(20)
	var runner_legs := visuals.body.find_child("RunnerLegs", true, false) as MeshInstance3D
	_expect(runner_legs.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"The runner's legs render again at standing height")

	visuals._update_body_pose(&"walk", 3.0)
	visuals.full_pose.seek(visuals.full_pose.current_animation_length * 0.37, true)
	visuals._update_body_pose(&"run", 5.5)
	_expect(absf(visuals._body_phase() - 0.37) < 0.02,
		"The walk-to-run transition keeps its stride phase")

	visuals.toggle_review_camera()
	visuals.play_cast_preview()
	await _frames(13)
	var first_cast_phase: float = visuals._body_phase()
	visuals.play_cast_preview()
	await _frames(3)
	var replay_phase: float = visuals._body_phase()
	_expect(visuals.active_clip == &"portal_cast" and first_cast_phase > 0.35 and replay_phase < 0.23,
		"Replaying the cast starts the full-body animation from the beginning")
	visuals.toggle_review_camera()
	visuals.reset_after_respawn()


func _verify_directional_animation(player: Player) -> void:
	var visuals := player.get_node("RunnerVisuals")
	player.teleport_to(Vector3(0, 0.02, 4), 0)
	await _frames(12)
	Input.action_press("move_back")
	await _frames(25)
	Input.action_release("move_back")
	_expect(player.velocity.z > 3.0 and visuals.full_pose.speed_scale < 0.0,
		"Moving backward reverses the gait playback")

	player.teleport_to(Vector3(0, 0.02, 4), 0)
	await _frames(12)
	Input.action_press("move_right")
	await _frames(25)
	Input.action_release("move_right")
	var strafe_forward: Vector3 = -visuals.body.global_basis.z
	_expect(player.velocity.x > 3.0 and strafe_forward.dot(Vector3.RIGHT) > 0.92,
		"The runner rig faces sideways travel instead of running forward in place")

	player.teleport_to(Vector3(3.8, 0.02, 4), 0)
	await _frames(12)
	var resting_hand: Vector3 = visuals.left.position
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	await _frames(9)
	_expect(player.current_state == Player.State.AIR and player.velocity.y > 1.0
		and resting_hand.distance_to(visuals.left.position) > 0.04,
		"A normal jump swings the left arm during takeoff")

	await _start_vault_probe(player)
	player._look(Vector2(150.0, 0.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	await _frames(4)
	var vault_forward: Vector3 = -visuals.body.global_basis.z
	_expect(player.current_state == Player.State.VAULTING
		and vault_forward.dot(player.vault_direction) > 0.95
		and visuals.left_pose.assigned_animation == &"left_relaxed",
		"Turning away mid-vault relaxes the glove without turning the runner rig")

	await _start_vault_probe(player)
	player._look(Vector2(0.0, -84.0) * deg_to_rad(1.0) / player.mouse_sensitivity)
	await _frames(4)
	_expect(player.current_state == Player.State.VAULTING
		and visuals.left_pose.assigned_animation == &"left_relaxed",
		"Looking up at the sky during a vault relaxes the reaching glove")


func _start_vault_probe(player: Player) -> void:
	player.teleport_to(Vector3(0, 0.02, 2.2), 0)
	await _frames(12)
	Input.action_press("move_forward")
	for tick in 46:
		await physics_frame
		if player.current_state == Player.State.VAULTING and player.vault_progress >= 0.10:
			break
	Input.action_release("move_forward")


func _verify_slide_animation(player: Player) -> void:
	player.teleport_to(Vector3(2.0, 0.02, -0.74), 0.0)
	await _frames(12)
	player.momentum = 1.0
	Input.action_press("crouch")
	await _frames(2)
	Input.action_release("crouch")
	await _frames(75)
	var visuals := player.get_node("RunnerVisuals")
	var skeleton := visuals.body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var head_bone := skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin
	_expect(player.current_state == Player.State.SLIDING and player.slide_timer < 0.0
		and visuals.active_clip == &"slide" and skeleton.to_global(head_bone).y < 0.83,
		"The runner holds the crouched slide pose while stalled beneath a duct")
	var slide_time: float = visuals.full_pose.current_animation_position
	await _frames(12)
	_expect(visuals.full_pose.assigned_animation == &"slide_loop"
		and absf(visuals.full_pose.current_animation_position - slide_time) > 0.10,
		"The imported slide loop keeps playing while the runner waits under the duct")
	var left_boot := visuals.body.find_child("RunnerLegs_ShoeL", true, false) as MeshInstance3D
	var right_boot := visuals.body.find_child("RunnerLegs_ShoeR", true, false) as MeshInstance3D
	var jacket := visuals.body.find_child("RunnerBody", true, false) as MeshInstance3D
	var left_toe := skeleton.get_bone_global_pose(skeleton.find_bone("Toes.L")).origin
	var right_toe := skeleton.get_bone_global_pose(skeleton.find_bone("Toes.R")).origin
	_expect(left_boot.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		and right_boot.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		and player.camera.is_position_in_frustum(skeleton.to_global(left_toe))
		and player.camera.is_position_in_frustum(skeleton.to_global(right_toe))
		and jacket.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		"Both extended boots enter the first-person slide view while the torso stays out of it")
	Input.action_press("move_forward")
	for tick in 65:
		await physics_frame
		if player.current_state != Player.State.SLIDING:
			break
	Input.action_release("move_forward")
	await _frames(24)
	var capsule := player.collision_shape.shape as CapsuleShape3D
	_expect(player.current_state == Player.State.GROUND and visuals.body.scale.y > 0.995
		and visuals.active_clip != &"slide" and is_equal_approx(capsule.height, Player.STANDING_HEIGHT),
		"Crawling past the duct restores standing height and releases the slide pose (state %s, position %s, height %.2f, scale %.3f, clip %s)"
		% [player.current_state, player.position, capsule.height, visuals.body.scale.y, visuals.active_clip])


func _verify_slide_turn_and_edge(player: Player) -> void:
	player.teleport_to(Vector3(3.8, 0.02, 5.2), 0.0)
	await _frames(12)
	player.momentum = 1.0
	Input.action_press("crouch")
	await _frames(2)
	Input.action_release("crouch")
	await _frames(14)
	player._look(Vector2(deg_to_rad(100.0) / player.mouse_sensitivity, 0.0))
	await _frames(4)
	var visuals := player.get_node("RunnerVisuals")
	var direction := player.velocity.slide(Vector3.UP).normalized()
	var rig_forward: Vector3 = -visuals.body.global_basis.z
	_expect(player.current_state == Player.State.SLIDING and direction.dot(rig_forward) > 0.98,
		"Looking sideways mid-slide keeps the legs aligned with travel")

	player.teleport_to(Vector3(0, 0.02, 8.4), PI)
	await _frames(12)
	player.momentum = 1.0
	Input.action_press("crouch")
	await _frames(2)
	Input.action_release("crouch")
	for tick in 20:
		await physics_frame
		if not player.is_on_floor():
			break
	_expect(player.current_state == Player.State.AIR and not player.is_on_floor() and player.velocity.z > 7.0,
		"A slide off the roof enters the fall immediately and carries its speed")

	player.teleport_to(Vector3(4.5, 0.02, 8.8), 0.0)
	await _frames(12)
	var was_sprinting := player.sprint_enabled
	player.sprint_enabled = true
	Input.action_press("move_forward")
	await _frames(75)
	Input.action_release("move_forward")
	Input.action_press("crouch")
	var slide_count := 0
	var was_sliding := false
	for tick in 80:
		await physics_frame
		var sliding := player.current_state == Player.State.SLIDING
		if sliding and not was_sliding:
			slide_count += 1
		was_sliding = sliding
	Input.action_release("crouch")
	player.sprint_enabled = was_sprinting
	_expect(slide_count == 1, "Holding crouch starts only one slide (started %d)" % slide_count)


func _verify_portals(player: Player) -> void:
	var gun := player.get_node("PortalGun") as PortalGun
	var hands := player.get_node("RunnerVisuals")
	var effects := current_scene.get_node("RooftopArt/VectorEffects")
	player.teleport_to(Vector3(3.8, 0.02, 4.0), 0.0)
	await _frames(7)
	_aim(player, Vector3(-3.9, 1.55, 0.1))
	_expect(gun.cast() and hands.cast_flash_pending, "A valid cyan shot starts its cast animation")
	var cyan_surface := gun.cyan_portal.find_child("PortalSurfaceCyan", true, false) as MeshInstance3D
	var cyan_field := cyan_surface.material_override as ShaderMaterial
	_expect(cyan_field.get_shader_parameter("link_active") == false,
		"A lone portal shows the standby field")
	root.get_node("GameManager").respawn_player()
	await _frames(23)
	_expect(not hands.cast_flash_pending and hands.preview_cast_remaining <= 0.0
		and effects.get_child_count() == 0, "Respawning cancels the cast and its flash")

	player.teleport_to(Vector3(3.8, 0.02, 4.0), 0.0)
	await _frames(12)
	_aim(player, Vector3(3.9, 2.55, -22.8))
	var linked := gun.cast(Portal.EndColor.MAGENTA) and is_instance_valid(gun.cyan_portal)
	_expect(linked, "Both ends can be placed across the first rooftop gap")
	if not linked:
		return
	await _frames(12)
	var magenta_surface := gun.magenta_portal.find_child("PortalSurfaceMagenta", true, false) as MeshInstance3D
	var magenta_field := magenta_surface.material_override as ShaderMaterial
	_expect(cyan_field.get_shader_parameter("link_active") == true
		and magenta_field.get_shader_parameter("link_active") == true,
		"Placing the matching portal lights both fields")
	_expect(not hands.cast_flash_pending and effects.get_child_count() > 0,
		"A successful cast shows its muzzle effect early in the gesture")
	await _frames(20)
	_expect(hands.preview_cast_remaining <= 0.0 and hands.projector_pose.assigned_animation == &"relaxed",
		"The gauntlet returns to its relaxed pose within half a second")

	var entry := gun.cyan_portal.global_position
	var exit := gun.magenta_portal.global_position
	player.teleport_to(entry + Vector3(1.45, -1.0, 0.55), 0.0)
	player.current_state = Player.State.AIR
	player.velocity = Vector3(-5.0, 0.0, 0.0)
	await _frames(18)
	_expect(player.global_position.distance_to(entry) < 3.0, "Running beside the portal stays on the same roof")
	Input.action_press("move_forward")
	await _frames(16)
	Input.action_release("move_forward")
	_expect(player.global_position.distance_to(exit) < 3.0, "Turning inward from beside the portal still crosses")

	var blocker := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5.0, 3.0, 0.10)
	shape.shape = box
	blocker.add_child(shape)
	current_scene.add_child(blocker)
	blocker.global_position = exit + Vector3(0.0, -0.2, 0.55)
	await _frames(30)
	player.teleport_to(entry + Vector3(0.0, -0.9, 1.4), 0.0)
	player.current_state = Player.State.AIR
	player.velocity = Vector3(0.0, 1.0, -9.0)
	var crossed_blocker := false
	for tick in 30:
		await physics_frame
		crossed_blocker = crossed_blocker or player.global_position.distance_to(exit) < 3.0
	_expect(not crossed_blocker, "A thin wall across the exit prevents traversal")
	blocker.queue_free()
	gun.magenta_portal.queue_free()
	await _frames(4)
	_expect(cyan_field.get_shader_parameter("link_active") == false,
		"The remaining portal returns to standby when its partner is removed")


func _aim(player: Player, at: Vector3) -> void:
	player.head.rotation.x = 0.0
	player.camera.position = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	var offset := at - player.camera.global_position
	player.global_rotation.y = Portal.facing_yaw(offset)
	player.head.rotation.x = atan2(offset.y, Vector2(offset.x, offset.z).length())


func _frames(count: int) -> void:
	for tick in count:
		await physics_frame


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("PASS ", message)
	else:
		push_error(message)
		failures += 1
