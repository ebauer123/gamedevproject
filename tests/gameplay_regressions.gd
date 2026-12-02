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
	await _verify_rolls(player)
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
	var wall_x := player.position.x
	Input.action_press("jump")
	await _frames(2)
	Input.action_release("jump")
	await _frames(12)
	_expect(player.current_state == Player.State.AIR and wall_x - player.position.x > 0.7,
		"A wall kick separates the runner from the billboard")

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


func _start_wallrun(player: Player, start_x: float = 2.1) -> void:
	player.teleport_to(Vector3(start_x, 4.65, -41.0), 0.0)
	player.current_state = Player.State.AIR
	player.momentum = 1.0
	player.velocity = Vector3(0, 0, -8.0)
	await _frames(12)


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
	for tick in 34:
		await physics_frame
		camera_points_back = camera_points_back or player.camera.global_basis.z.z < -0.01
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
