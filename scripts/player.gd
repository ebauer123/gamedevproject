extends CharacterBody3D

signal soft_landed(impact_speed: float)

# Grounded First-Person Parkour Controller (Mirror's Edge Style)
# Momentum, slides, automatic vaults, wall jumps, wallruns, and landing rolls.

enum State {
	GROUND,
	AIR,
	SLIDING,
	WALLRUN_HORIZONTAL,
	WALL_JUMP,
	VAULTING,
	ROLLING,
	HARD_LANDING
}

var current_state: State = State.GROUND

# Movement Speeds & Momentum
@export var walk_speed: float = 4.8
@export var jog_speed: float = 6.2
@export var max_sprint_speed: float = 10.2
@export var slide_speed: float = 11.5
@export var jump_velocity: float = 6.5
@export var gravity: float = 20.0
@export var mouse_sensitivity: float = 0.0022

var momentum: float = 0.0 # 0.0 to 1.0 (builds while running forward)
var current_speed: float = 5.0
var preserve_air_speed := false
var sprint_enabled := false

# Node References
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var ray_wall_left: RayCast3D = $RayWallLeft
@onready var ray_wall_right: RayCast3D = $RayWallRight
@onready var ray_wall_front: RayCast3D = $RayWallFront
@onready var ray_vault_front: RayCast3D = $RayVaultFront

# Timers & States
var slide_timer: float = 0.0
var wallrun_timer: float = 0.0
var wallrun_side: float = 0.0 # -1 left, 1 right
var wallrun_normal := Vector3.ZERO
var wallrun_contact_plane := Plane()
var wallrun_direction := Vector3.ZERO
var wallrun_speed := 0.0
var wallrun_surface := RID()
var wall_jump_surface := RID()
var wall_jump_normal := Vector3.ZERO
var wall_jump_contact_plane := Plane()
var wall_jump_timer := 0.0
var wall_kick_available := false
var wall_kick_view_offset := 0.0
var wall_kick_turn_remaining := 0.0
var wall_boost_timer := 0.0
var wall_boost_bonus := Vector3.ZERO

const WALL_LOOK_LIMIT := deg_to_rad(110.0)
const WALL_KICK_TURN_DURATION := 0.30
const WALL_BOOST_DURATION := 0.2
const WALL_BOOST_SPEED := 2.5
const WALL_JUMP_DURATION := 0.45
const HARD_LANDING_DURATION := 0.65

var vault_start := Vector3.ZERO
var vault_end := Vector3.ZERO
var vault_direction := Vector3.ZERO
var vault_speed := 0.0
var vault_progress := 0.0
var vault_duration := 0.26

var roll_timer: float = 0.0
var roll_duration: float = 0.55
var roll_buffer_timer: float = 0.0
var recovery_eye_height := -1.0
var roll_view_recovering := false

var hard_landing_timer: float = 0.0
var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var fall_distance: float = 0.0
var apex_y: float = 0.0
var previous_y_velocity: float = 0.0

# Footsteps & Head Bob
var step_distance_accum: float = 0.0
var bob_cycle: float = 0.0
var base_head_y: float = 1.55
const STANDING_HEIGHT := 1.8
const CROUCH_HEIGHT := 0.8
const CROUCH_EYE_HEIGHT := 0.55
const LOW_MOVE_SPEED := 2.5

# View limits and dynamic FOV
const MAX_LOOK_PITCH := deg_to_rad(85.0)
const BASE_FOV: float = 75.0
const SPRINT_FOV: float = 88.0
const SLIDE_FOV: float = 93.0
var target_fov: float = 75.0

func _ready() -> void:
	_setup_input_actions()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.player = self
		gm.current_spawn_pos = global_position
		gm.current_spawn_rot_y = rotation.y

func _setup_input_actions() -> void:
	_add_action_key("move_forward", KEY_W)
	_add_action_key("move_forward", KEY_UP)
	_add_action_key("move_back", KEY_S)
	_add_action_key("move_back", KEY_DOWN)
	_add_action_key("move_left", KEY_A)
	_add_action_key("move_left", KEY_LEFT)
	_add_action_key("move_right", KEY_D)
	_add_action_key("move_right", KEY_RIGHT)
	_add_action_key("jump", KEY_SPACE)
	_add_action_key("sprint", KEY_SHIFT)
	_add_action_key("crouch", KEY_CTRL)
	_add_action_key("crouch", KEY_C)
	_add_action_key("respawn", KEY_R)

func _add_action_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev = InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("sprint"):
		sprint_enabled = not sprint_enabled
		get_viewport().set_input_as_handled()
		return

	var motion := event as InputEventMouseMotion
	if motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and current_state != State.ROLLING:
		_look(motion.relative)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _look(relative: Vector2) -> void:
	var look_yaw := -relative.x * mouse_sensitivity
	if current_state == State.WALLRUN_HORIZONTAL:
		# A backward entry can start outside the usual arc. Let the player turn
		# back into it without pulling the camera away from their current view.
		var minimum_yaw := minf(-WALL_LOOK_LIMIT, head.rotation.y)
		var maximum_yaw := maxf(WALL_LOOK_LIMIT, head.rotation.y)
		head.rotation.y = clampf(head.rotation.y + look_yaw, minimum_yaw, maximum_yaw)
	else:
		rotate_y(look_yaw)
	head.rotation.x = clampf(head.rotation.x - relative.y * mouse_sensitivity, -MAX_LOOK_PITCH, MAX_LOOK_PITCH)


func _physics_process(delta: float) -> void:
	# Fall void check
	if global_position.y < -15.0:
		var gm = get_node_or_null("/root/GameManager")
		var sm = get_node_or_null("/root/SoundManager")
		if sm:
			sm.play("land_hard")
		if gm:
			gm.respawn_player()
		else:
			teleport_to(Vector3(0.0, 2.0, 0.0), 0.0)
		return

	# Decrement buffers
	jump_buffer_timer = maxf(0.0, jump_buffer_timer - delta)
	roll_buffer_timer = maxf(0.0, roll_buffer_timer - delta)
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = 0.16
	if Input.is_action_just_pressed("crouch"):
		roll_buffer_timer = 0.32

	if current_state != State.AIR:
		preserve_air_speed = false

	match current_state:
		State.GROUND:
			_state_ground(delta)
		State.AIR:
			_state_air(delta)
		State.SLIDING:
			_state_sliding(delta)
		State.WALLRUN_HORIZONTAL:
			_state_wallrun_horizontal(delta)
		State.WALL_JUMP:
			_state_wall_jump(delta)
		State.VAULTING:
			_state_vaulting(delta)
		State.ROLLING:
			_state_rolling(delta)
		State.HARD_LANDING:
			_state_hard_landing(delta)

	previous_y_velocity = velocity.y

func _process(delta: float) -> void:
	_update_camera(delta)

# --- STATE: GROUND ---
func _state_ground(delta: float) -> void:
	_set_crouch_height(false)

	if not is_on_floor():
		current_state = State.AIR
		apex_y = global_position.y
		coyote_timer = 0.15
		return

	coyote_timer = 0.15
	var input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var is_moving_forward = input_vec.y < -0.3

	# Momentum build-up (Flow)
	if is_moving_forward:
		var build_rate = 0.6 if sprint_enabled else 0.4
		momentum = minf(1.0, momentum + delta * build_rate)
	else:
		momentum = maxf(0.0, momentum - delta * 1.5)

	# Calculate current target speed
	var target_max = max_sprint_speed if sprint_enabled else jog_speed
	current_speed = lerpf(walk_speed, target_max, momentum)

	if is_moving_forward and _try_auto_vault(1.3):
		return
	if jump_buffer_timer > 0.0:
		_execute_jump()
		return

	# Slide initiation
	if Input.is_action_just_pressed("crouch") and momentum > 0.3:
		_start_slide()
		return

	# Ground movement & acceleration
	var move_dir = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	if move_dir.length() > 0.1:
		var target_vel = move_dir * current_speed
		velocity.x = move_toward(velocity.x, target_vel.x, 38.0 * delta)
		velocity.z = move_toward(velocity.z, target_vel.z, 38.0 * delta)
		_process_footsteps(delta, current_speed)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 32.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 32.0 * delta)

	velocity.y = -0.5 # keep grounded
	move_and_slide()

# --- STATE: AIR ---
func _state_air(delta: float) -> void:
	_set_crouch_height(false)
	coyote_timer = maxf(0.0, coyote_timer - delta)
	apex_y = maxf(apex_y, global_position.y)

	if wall_boost_timer > 0.0:
		_update_wall_boost(delta)
	else:
		if _try_air_traversal():
			return
		_steer_in_air(delta)

	velocity.y -= gravity * delta
	move_and_slide()

	if is_on_floor():
		preserve_air_speed = false
		_handle_landing()


func _try_air_traversal() -> bool:
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		_execute_jump()
		return true

	if wall_jump_surface.is_valid() and not _has_wall_contact(wall_jump_surface, wall_jump_normal):
		wall_jump_surface = RID()
		wall_kick_available = false

	var side_wall := _find_side_wall()
	if jump_buffer_timer > 0.0:
		if wall_kick_available:
			_wall_turn_kick()
			return true
		if side_wall and velocity.dot(side_wall.get_collision_normal()) < -0.1:
			_start_wall_boost(side_wall.get_collision_normal(), side_wall.get_collider_rid())
			return true
		if _try_wall_jump():
			return true

	var approaching_ledge := velocity.dot(-global_basis.z) > 0.2 \
		or Input.get_axis("move_back", "move_forward") > 0.3
	if approaching_ledge and _try_auto_vault(1.75):
		return true
	if momentum < 0.3 or not side_wall:
		return false

	var tangent := side_wall.get_collision_normal().cross(Vector3.UP).normalized()
	var along_wall := velocity.dot(tangent)
	if absf(along_wall) < 1.0:
		return false
	_start_wallrun(side_wall, tangent if along_wall > 0.0 else -tangent)
	return true


func _steer_in_air(delta: float) -> void:
	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_vec.length() <= 0.1:
		return
	var air_dir := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
	var horizontal_speed := velocity.slide(Vector3.UP).length()
	var steer_speed := maxf(current_speed, horizontal_speed) if preserve_air_speed else current_speed
	velocity.x = move_toward(velocity.x, air_dir.x * steer_speed, 14.0 * delta)
	velocity.z = move_toward(velocity.z, air_dir.z * steer_speed, 14.0 * delta)


# --- STATE: SLIDING ---
func _state_sliding(delta: float) -> void:
	slide_timer -= delta
	_set_crouch_height(true)

	var horizontal := Vector2(velocity.x, velocity.z).move_toward(Vector2.ZERO, 15.0 * delta)
	if slide_timer <= 0.0 and horizontal.length() < LOW_MOVE_SPEED and not _can_stand():
		# Let the player crawl out if the slide ran out of speed under a duct.
		var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var direction := transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)
		horizontal = Vector2(direction.x, direction.z) * LOW_MOVE_SPEED
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	velocity.y = -0.5 if is_on_floor() else velocity.y - gravity * delta
	move_and_slide()

	if not is_on_floor():
		current_state = State.AIR
		return
	if not _can_stand():
		return
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		_execute_jump()
	elif slide_timer <= 0.0 or horizontal.length() < 3.0:
		current_state = State.GROUND

# --- STATE: WALLRUN HORIZONTAL ---
func _state_wallrun_horizontal(delta: float) -> void:
	wallrun_timer -= delta
	if jump_buffer_timer > 0.0:
		_start_wall_boost(wallrun_normal, wallrun_surface)
		return

	var vertical_speed := maxf(velocity.y - gravity * 0.22 * delta, -2.5)
	velocity = wallrun_direction * wallrun_speed + Vector3.UP * vertical_speed
	move_and_slide()
	_process_wallrun_footsteps(delta, wallrun_speed, "wallrun_step")

	if is_on_floor():
		_end_wallrun()
		_handle_landing()
	elif wallrun_timer <= 0.0 or not _has_wall_contact(wallrun_surface, wallrun_normal):
		_end_wallrun()


func _end_wallrun() -> void:
	# Hand the free-look yaw back to the body without moving the view.
	global_rotation.y += head.rotation.y
	head.rotation.y = 0.0
	current_state = State.AIR


func _state_wall_jump(delta: float) -> void:
	if jump_buffer_timer > 0.0 and wall_kick_available and _has_wall_contact(wall_jump_surface, wall_jump_normal):
		_wall_turn_kick()
		return

	wall_jump_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
	velocity.y -= gravity * 0.6 * delta
	move_and_slide()

	if absf(velocity.y) > 0.5:
		_process_footsteps(delta, absf(velocity.y), "wallrun_step")
	if _try_auto_vault(1.75):
		return
	if is_on_floor():
		_handle_landing()
	elif wall_jump_timer <= 0.0:
		current_state = State.AIR


func _state_vaulting(delta: float) -> void:
	vault_progress = minf(vault_progress + delta / vault_duration, 1.0)
	var above_start := Vector3(vault_start.x, vault_end.y, vault_start.z)
	var next_pos := vault_start.lerp(above_start, smoothstep(0.0, 0.60, vault_progress))
	next_pos = next_pos.lerp(vault_end, smoothstep(0.60, 1.0, vault_progress))
	if test_move(global_transform, next_pos - global_position):
		current_state = State.AIR
		return
	global_position = next_pos
	if vault_progress >= 1.0:
		current_state = State.AIR
		velocity = vault_direction * vault_speed


# --- STATE: ROLLING ---
func _state_rolling(delta: float) -> void:
	roll_timer += delta
	_set_crouch_height(true)

	# Forward roll momentum
	var forward = -transform.basis.z
	velocity.x = forward.x * max_sprint_speed
	velocity.z = forward.z * max_sprint_speed
	velocity.y = -0.5
	move_and_slide()

	if not is_on_floor():
		current_state = State.AIR
	elif roll_timer >= roll_duration * 0.83:
		var can_stand := _can_stand()
		# Meet the animated eye at the standing height during the handoff back to normal aim.
		var rise := smoothstep(0.73, 1.0, roll_timer / roll_duration) if can_stand else 0.0
		head.position.y = lerpf(CROUCH_EYE_HEIGHT, base_head_y, rise)
		if roll_timer >= roll_duration:
			current_state = State.GROUND if can_stand else State.SLIDING
			slide_timer = 0.0
			momentum = 0.85 # Reward successful roll with high momentum!

# --- STATE: HARD LANDING ---
func _state_hard_landing(delta: float) -> void:
	hard_landing_timer -= delta
	velocity = Vector3.ZERO

	if hard_landing_timer <= 0.0:
		current_state = State.GROUND
		momentum = 0.0

# --- HELPER FUNCTIONS ---

func _execute_jump() -> void:
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	velocity.y = jump_velocity
	current_state = State.AIR
	apex_y = global_position.y
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("jump", randf_range(0.95, 1.05))

func _start_slide() -> void:
	current_state = State.SLIDING
	slide_timer = 0.75
	var forward = -transform.basis.z
	velocity.x = forward.x * slide_speed
	velocity.z = forward.z * slide_speed
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("slide", 1.0)

func _find_side_wall() -> RayCast3D:
	ray_wall_left.force_raycast_update()
	ray_wall_right.force_raycast_update()
	if _can_wallrun_on(ray_wall_left):
		return ray_wall_left
	if _can_wallrun_on(ray_wall_right):
		return ray_wall_right
	return null


func _can_wallrun_on(ray: RayCast3D) -> bool:
	if not ray.is_colliding() or ray.get_collider_rid() == wallrun_surface:
		return false
	var normal := ray.get_collision_normal()
	return absf(normal.y) < 0.25 and velocity.dot(normal) <= 0.5


func _start_wallrun(ray: RayCast3D, direction: Vector3) -> void:
	current_state = State.WALLRUN_HORIZONTAL
	wallrun_timer = 1.3
	wallrun_contact_plane = Plane(ray.get_collision_normal(), ray.get_collision_point())
	wallrun_normal = wallrun_contact_plane.normal.slide(Vector3.UP).normalized()
	wallrun_surface = ray.get_collider_rid()
	wallrun_direction = direction
	wallrun_speed = maxf(velocity.slide(Vector3.UP).length(), max_sprint_speed * 1.05)
	var look_yaw := global_rotation.y + head.rotation.y
	global_rotation.y = _facing_yaw(wallrun_direction)
	wallrun_side = -1.0 if global_basis.x.dot(wallrun_normal) > 0.0 else 1.0
	wall_kick_turn_remaining = 0.0
	head.rotation.y = wrapf(look_yaw - global_rotation.y, -PI, PI)
	step_distance_accum = 0.0
	velocity.y = maxf(velocity.y, 1.5)
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit", 1.2)


func _start_wall_boost(normal: Vector3, surface: RID) -> void:
	var direction := -camera.global_basis.z
	var outward := normal.slide(Vector3.UP).normalized()
	if direction.dot(outward) < 0.25:
		# Make room for the capsule when the player aims along or into the wall.
		var tangent := direction.slide(outward).limit_length(sqrt(1.0 - 0.25 * 0.25))
		direction = (tangent + outward * 0.25).normalized()

	var speed := maxf(velocity.slide(Vector3.UP).length(), current_speed)
	if current_state == State.WALLRUN_HORIZONTAL:
		speed = maxf(speed, wallrun_speed)
		_end_wallrun()
	wall_boost_bonus = direction * WALL_BOOST_SPEED
	wall_boost_timer = WALL_BOOST_DURATION
	preserve_air_speed = true
	wallrun_surface = surface
	jump_buffer_timer = 0.0
	var lift := 2.0 * (1.0 - absf(direction.y))
	velocity = direction * speed + wall_boost_bonus + Vector3.UP * lift
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit", 1.1)


func _update_wall_boost(delta: float) -> void:
	# A collision already removes the portion of the bonus aimed into it.
	for index in get_slide_collision_count():
		var normal := get_slide_collision(index).get_normal()
		if wall_boost_bonus.dot(normal) < 0.0:
			wall_boost_bonus = wall_boost_bonus.slide(normal)

	var fade_rate := 2.0 / WALL_BOOST_DURATION
	var previous_fraction := minf(1.0, wall_boost_timer * fade_rate)
	wall_boost_timer = maxf(0.0, wall_boost_timer - delta)
	var current_fraction := minf(1.0, wall_boost_timer * fade_rate)
	velocity -= wall_boost_bonus * (previous_fraction - current_fraction)


func _try_wall_jump() -> bool:
	ray_wall_front.force_raycast_update()
	if not ray_wall_front.is_colliding():
		return false
	var surface := ray_wall_front.get_collider_rid()
	if surface == wall_jump_surface:
		return false
	var normal := ray_wall_front.get_collision_normal()
	if absf(normal.y) >= 0.25:
		return false

	current_state = State.WALL_JUMP
	wall_jump_surface = surface
	wall_kick_available = true
	wall_jump_contact_plane = Plane(normal, ray_wall_front.get_collision_point())
	wall_jump_normal = normal.slide(Vector3.UP).normalized()
	wall_jump_timer = WALL_JUMP_DURATION
	jump_buffer_timer = 0.0
	step_distance_accum = 0.0
	velocity.y = 6.2
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit", 0.95)
	return true


func _wall_turn_kick() -> void:
	jump_buffer_timer = 0.0
	wall_kick_available = false
	wallrun_surface = wall_jump_surface
	current_state = State.AIR
	var view_yaw := global_rotation.y + head.rotation.y
	global_rotation.y = _facing_yaw(wall_jump_normal)
	# Launch immediately, keeping the visible yaw continuous as the head catches up.
	wall_kick_view_offset = wrapf(view_yaw - global_rotation.y, -PI, PI)
	head.rotation.y = wall_kick_view_offset
	wall_kick_turn_remaining = WALL_KICK_TURN_DURATION
	velocity = wall_jump_normal * 6.0 + Vector3.UP * 5.5
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit")


func _has_wall_contact(surface: RID, normal: Vector3) -> bool:
	var collision := KinematicCollision3D.new()
	return test_move(global_transform, -normal * 0.5, collision) and collision.get_collider_rid() == surface


func _world_ray(start: Vector3, end: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query)


func _facing_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


func _try_auto_vault(max_height: float) -> bool:
	ray_vault_front.force_raycast_update()
	if not ray_vault_front.is_colliding() or absf(ray_vault_front.get_collision_normal().y) >= 0.25:
		return false

	var forward := -global_basis.z
	var top_probe := ray_vault_front.get_collision_point() + forward * 0.55
	top_probe.y = global_position.y + max_height + 0.08
	var top := _world_ray(top_probe, top_probe - Vector3.UP * max_height)
	if top.is_empty() or (top.normal as Vector3).y < 0.7:
		return false
	var ledge_top: Vector3 = top.position
	var rise := ledge_top.y - global_position.y
	if rise < 0.30 or rise > max_height:
		return false

	var target := ledge_top + Vector3.UP * 0.04
	var above_start := Vector3(global_position.x, target.y, global_position.z)
	if test_move(global_transform, above_start - global_position) \
			or test_move(Transform3D(global_basis, above_start), target - above_start) \
			or test_move(Transform3D(global_basis, target), Vector3.ZERO, null, safe_margin, true):
		return false

	vault_start = global_position
	vault_end = target
	vault_direction = (target - above_start).normalized()
	vault_speed = maxf(current_speed, velocity.slide(Vector3.UP).length())
	vault_duration = 0.26 if rise <= 1.3 else 0.35
	vault_progress = 0.0
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	current_state = State.VAULTING
	velocity = Vector3.ZERO
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("mantle", 1.2)
	return true


func _handle_landing() -> void:
	wallrun_surface = RID()
	wall_jump_surface = RID()
	wall_kick_available = false
	wall_boost_timer = 0.0
	var impact = absf(previous_y_velocity)
	var sm = get_node_or_null("/root/SoundManager")

	# High drop impact (needs roll)
	if impact > 9.0:
		var wants_roll = roll_buffer_timer > 0.0 or Input.is_action_pressed("crouch")
		if wants_roll:
			# Skill Roll!
			current_state = State.ROLLING
			roll_timer = 0.0
			roll_buffer_timer = 0.0
			if sm:
				sm.play("roll", 1.0)
			return
		else:
			# Hard landing stumble
			current_state = State.HARD_LANDING
			hard_landing_timer = HARD_LANDING_DURATION
			if sm:
				sm.play("land_hard", 1.0)
			return

	# Normal landing
	current_state = State.GROUND
	soft_landed.emit(impact)
	if impact > 3.0 and sm:
		sm.play("land_soft", randf_range(0.95, 1.05))

func _process_footsteps(delta: float, speed: float, sound_override: String = "") -> void:
	step_distance_accum += speed * delta
	var step_interval := 3.25 if speed > jog_speed else 2.7
	if step_distance_accum >= step_interval:
		step_distance_accum -= step_interval
		var sm = get_node_or_null("/root/SoundManager")
		if sm:
			# Walking uses the gentle footstep bank, running uses the harder-hitting one.
			var bank := sound_override if not sound_override.is_empty() else ("run_step" if speed > jog_speed else "step")
			sm.play(bank, randf_range(0.95, 1.05), -4.0)
			
func _process_wallrun_footsteps(delta: float, speed: float, sound_override: String = "") -> void:
	step_distance_accum += speed * delta
	var step_interval := 1.8 if speed > jog_speed else 1.3
	if step_distance_accum >= step_interval:
		step_distance_accum -= step_interval
		var sm = get_node_or_null("/root/SoundManager")
		if sm:
			# Walking uses the gentle footstep bank, running uses the harder-hitting one.
			var bank := sound_override if not sound_override.is_empty() else ("run_step" if speed > jog_speed else "step")
			sm.play(bank, randf_range(0.95, 1.05), -4.0)

func _can_stand() -> bool:
	var capsule := collision_shape.shape as CapsuleShape3D
	var remaining_height := STANDING_HEIGHT - capsule.height
	return remaining_height <= 0.0 or not test_move(global_transform, Vector3.UP * remaining_height)


func _set_crouch_height(crouching: bool) -> void:
	var stay_low := crouching or not _can_stand()
	var target_height := CROUCH_HEIGHT if stay_low else STANDING_HEIGHT
	var target_head_y := CROUCH_EYE_HEIGHT if stay_low else base_head_y
	var capsule := collision_shape.shape as CapsuleShape3D
	capsule.height = move_toward(lerpf(capsule.height, target_height, 0.3), target_height, 0.005)
	collision_shape.position.y = capsule.height * 0.5
	head.position.y = move_toward(lerpf(head.position.y, target_head_y, 0.3), target_head_y, 0.005)


func _update_camera(delta: float) -> void:
	if wall_kick_turn_remaining > 0.0:
		wall_kick_turn_remaining = maxf(0.0, wall_kick_turn_remaining - delta)
		var offset_weight := smoothstep(0.0, WALL_KICK_TURN_DURATION, wall_kick_turn_remaining)
		head.rotation.y = wall_kick_view_offset * offset_weight

	if current_state == State.ROLLING and has_node("RunnerVisuals"):
		var phase := clampf(roll_timer / roll_duration, 0.0, 1.0)
		var visuals := get_node("RunnerVisuals")
		camera.global_transform = visuals.sample_roll_eye(phase, head.global_transform)
		recovery_eye_height = to_local(camera.global_position).y
		roll_view_recovering = true
	else:
		_update_camera_sway(delta)

	if current_state == State.SLIDING or current_state == State.ROLLING:
		target_fov = SLIDE_FOV
	elif momentum > 0.6:
		target_fov = lerpf(BASE_FOV, SPRINT_FOV, momentum)
	else:
		target_fov = BASE_FOV
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-delta * 6.0))


func _update_camera_sway(delta: float) -> void:
	var camera_blend := 1.0 - exp(-delta * 12.0)
	var bob := Vector3.ZERO
	var horiz_vel := Vector2(velocity.x, velocity.z).length()
	if current_state == State.GROUND and horiz_vel > 1.0:
		bob_cycle += delta * horiz_vel * 1.5
		bob.x = sin(bob_cycle * 0.5) * 0.04
		bob.y = absf(sin(bob_cycle)) * 0.04

	var target_pitch := 0.0
	var target_roll := 0.0
	match current_state:
		State.WALLRUN_HORIZONTAL:
			target_roll = wallrun_side * deg_to_rad(14.0)
		State.SLIDING:
			recovery_eye_height = head.position.y
		State.HARD_LANDING:
			target_pitch = -deg_to_rad(18.0) * (hard_landing_timer / HARD_LANDING_DURATION)
	if recovery_eye_height >= 0.0 and current_state != State.SLIDING:
		# Ease back up after a low pose while respecting the collision-driven head height.
		recovery_eye_height = minf(head.position.y, lerpf(recovery_eye_height, head.position.y, camera_blend))
		if head.position.y >= base_head_y - 0.005 and head.position.y - recovery_eye_height < 0.005:
			recovery_eye_height = -1.0
	if recovery_eye_height >= 0.0:
		var height_offset := recovery_eye_height - head.position.y
		if roll_view_recovering:
			var residual := (head.basis * (camera.position - bob)).slide(Vector3.UP)
			bob += head.basis.inverse() * residual * (1.0 - camera_blend)
		camera.position = bob + head.basis.inverse() * Vector3.UP * height_offset
	else:
		camera.position = camera.position.lerp(bob, camera_blend)
	var minimum_pitch := -MAX_LOOK_PITCH - head.rotation.x
	var maximum_pitch := MAX_LOOK_PITCH - head.rotation.x
	if roll_view_recovering:
		var aim := Basis.from_euler(Vector3(clampf(target_pitch, minimum_pitch, maximum_pitch), 0.0, target_roll))
		camera.basis = camera.basis.slerp(aim, 1.0 - exp(-delta * 22.0))
		if camera.basis.get_rotation_quaternion().angle_to(aim.get_rotation_quaternion()) < 0.002:
			camera.basis = aim
			roll_view_recovering = false
	else:
		var camera_pitch := lerpf(camera.rotation.x, target_pitch, camera_blend)
		camera.rotation.x = clampf(camera_pitch, minimum_pitch, maximum_pitch)
		camera.rotation.z = lerpf(camera.rotation.z, target_roll, camera_blend)

# Springboard integration (e.g. stepping on an AC unit or vault box)
func springboard_launch(horizontal_boost: float, vertical_lift: float) -> void:
	if current_state == State.WALLRUN_HORIZONTAL:
		_end_wallrun()
	var forward = -transform.basis.z
	velocity.x = forward.x * horizontal_boost
	velocity.z = forward.z * horizontal_boost
	velocity.y = vertical_lift
	current_state = State.AIR
	preserve_air_speed = true
	wall_boost_timer = 0.0
	coyote_timer = 0.0
	momentum = 1.0
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("springboard", 1.05)

func teleport_to(pos: Vector3, rot_y: float) -> void:
	global_position = pos
	global_rotation.y = rot_y
	current_state = State.GROUND
	velocity = Vector3.ZERO
	momentum = 0.0
	preserve_air_speed = false
	head.rotation = Vector3.ZERO
	_reset_after_teleport()
	var gun := get_node_or_null("PortalGun") as PortalGun
	if gun:
		gun.cancel_queued_cast()
	var visuals := get_node_or_null("RunnerVisuals")
	if visuals:
		visuals.reset_after_respawn()


func portal_exit(at_position: Vector3, yaw: float, out_velocity: Vector3) -> void:
	global_position = at_position
	global_rotation.y = yaw + head.rotation.y
	head.rotation.y = 0.0
	current_state = State.AIR
	velocity = out_velocity
	preserve_air_speed = true
	_reset_after_teleport()


func _reset_after_teleport() -> void:
	jump_buffer_timer = 0.0
	roll_buffer_timer = 0.0
	recovery_eye_height = -1.0
	roll_view_recovering = false
	coyote_timer = 0.0
	previous_y_velocity = velocity.y
	apex_y = global_position.y
	step_distance_accum = 0.0
	wallrun_surface = RID()
	wall_jump_surface = RID()
	wall_kick_available = false
	wall_kick_turn_remaining = 0.0
	wall_boost_timer = 0.0
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	reset_physics_interpolation()
