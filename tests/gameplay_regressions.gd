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
	await _verify_wallrun(player)
	await _verify_launch_momentum(player)
	await _verify_buffered_wall_boost(player)
	await _verify_wall_jump(player)
	await _verify_auto_vault(player)
	await _verify_controls(player)
	await _verify_rolls(player)
	await _verify_body_animation(player)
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
		"Looking 100 degrees away and up keeps the wallrun movement and animation")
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


func _send_key(key: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _verify_rolls(player: Player) -> void:
	player.teleport_to(Vector3(3.8, 6.0, 6.0), 0.0)
	player.head.rotation.x = deg_to_rad(-80.0)
	Input.action_press("crouch")
	for tick in 120:
		await physics_frame
		if player.current_state == Player.State.ROLLING:
			break
	_expect(player.current_state == Player.State.ROLLING, "Landing the drop while crouching starts a roll")
	var camera_points_back := false
	var body_clears_view := false
	var visuals := player.get_node("RunnerVisuals")
	var runner_legs := visuals.body.find_child("RunnerLegs", true, false) as MeshInstance3D
	for tick in 34:
		await physics_frame
		camera_points_back = camera_points_back or player.camera.global_basis.z.z < -0.01
		if player.current_state == Player.State.ROLLING and player.roll_timer > 0.12:
			body_clears_view = visuals.right.visible and visuals.left.visible \
				and runner_legs.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_expect(body_clears_view, "The rolling rig clears the first-person view while hands remain visible")
	Input.action_release("crouch")
	_expect(not camera_points_back and is_equal_approx(player.head.rotation.x, deg_to_rad(-80.0)),
		"Rolling with the camera pointed down keeps the view facing forward")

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


func _verify_portals(player: Player) -> void:
	var gun := player.get_node("PortalGun") as PortalGun
	var hands := player.get_node("RunnerVisuals")
	var effects := current_scene.get_node("RooftopArt/VectorEffects")
	player.teleport_to(Vector3(3.8, 0.02, 4.0), 0.0)
	await _frames(7)
	_aim(player, Vector3(-3.9, 1.55, 0.1))
	_expect(gun.cast() and hands.cast_flash_pending, "A valid cyan shot starts its cast animation")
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
