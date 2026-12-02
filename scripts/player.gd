extends CharacterBody3D

# Grounded First-Person Parkour Controller (Mirror's Edge Style)
# Features: Momentum build-up, Ledge Grab & Hanging, Mantling,
# Skill Roll on landing, Hard Landing Stumble, Speed Vaulting,
# Horizontal Wallrun, Vertical Wall Climb (Tic-Tac), and Realistic Footstep Cadence.

enum State {
	GROUND,
	AIR,
	SLIDING,
	WALLRUN_HORIZONTAL,
	WALLRUN_VERTICAL,
	HANGING,
	MANTLING,
	SPEED_VAULT,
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
var portal_airborne := false

# Node References
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var ray_wall_left: RayCast3D = $RayWallLeft
@onready var ray_wall_right: RayCast3D = $RayWallRight
@onready var ray_wall_front: RayCast3D = $RayWallFront
@onready var ray_chest: RayCast3D = $RayChest
@onready var ray_head_clear: RayCast3D = $RayHeadClear
@onready var ray_vault_down: RayCast3D = $RayVaultDown

# Timers & States
var slide_timer: float = 0.0
var wallrun_timer: float = 0.0
var wallrun_side: float = 0.0 # -1 left, 1 right
var wallrun_normal: Vector3 = Vector3.ZERO
var wallrun_surface := RID()

var mantle_start_pos: Vector3 = Vector3.ZERO
var mantle_target_pos: Vector3 = Vector3.ZERO
var mantle_progress: float = 0.0
var mantle_duration: float = 0.35
var ledge_regrab_timer := 0.0
var mantle_forward_armed := true

var roll_timer: float = 0.0
var roll_duration: float = 0.55
var roll_buffer_timer: float = 0.0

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
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if current_state != State.ROLLING:
			rotate_y(-event.relative.x * mouse_sensitivity)
			head.rotate_x(-event.relative.y * mouse_sensitivity)
			head.rotation.x = clampf(head.rotation.x, -MAX_LOOK_PITCH, MAX_LOOK_PITCH)
	
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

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
	ledge_regrab_timer = maxf(0.0, ledge_regrab_timer - delta)
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = 0.16
	if Input.is_action_just_pressed("crouch"):
		roll_buffer_timer = 0.32

	if current_state != State.AIR:
		portal_airborne = false

	match current_state:
		State.GROUND:
			_state_ground(delta)
		State.AIR:
			_state_air(delta)
		State.SLIDING:
			_state_sliding(delta)
		State.WALLRUN_HORIZONTAL:
			_state_wallrun_horizontal(delta)
		State.WALLRUN_VERTICAL:
			_state_wallrun_vertical(delta)
		State.HANGING:
			_state_hanging(delta)
		State.MANTLING:
			_state_mantling(delta)
		State.SPEED_VAULT:
			_state_speed_vault(delta)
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
	var is_sprinting = Input.is_action_pressed("sprint")
	var is_moving_forward = input_vec.y < -0.3

	# Momentum build-up (Flow)
	if is_moving_forward:
		var build_rate = 0.6 if is_sprinting else 0.4
		momentum = minf(1.0, momentum + delta * build_rate)
	else:
		momentum = maxf(0.0, momentum - delta * 1.5)

	# Calculate current target speed
	var target_max = max_sprint_speed if is_sprinting else jog_speed
	current_speed = lerpf(walk_speed, target_max, momentum)

	# Jump execution
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		# Check for low obstacle speed vault
		if _can_speed_vault():
			_start_speed_vault()
			return
		_execute_jump()
		return

	# Slide initiation
	if Input.is_action_just_pressed("crouch") or (Input.is_action_pressed("crouch") and momentum > 0.4):
		if momentum > 0.3:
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

	# Jump during coyote time
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		jump_buffer_timer = 0.0
		coyote_timer = 0.0
		_execute_jump()
		return

	# Check for Ledge Grab / Hang while airborne & falling
	if velocity.y < 1.0 and _check_ledge_grab():
		return

	# Check for Vertical Wall Climb (Tic-Tac) when facing wall & jumping
	if jump_buffer_timer > 0.0 and ray_wall_front and ray_wall_front.is_colliding():
		jump_buffer_timer = 0.0
		_start_vertical_wallrun()
		return

	# Check for Horizontal Wallrun
	if _check_horizontal_wallrun():
		return

	# Apply realistic gravity
	velocity.y -= gravity * delta

	# Controlled air-strafe preserving forward momentum
	var input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_vec.length() > 0.1:
		var air_dir := (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y)).normalized()
		var horizontal_speed := Vector2(velocity.x, velocity.z).length()
		var steer_speed := maxf(current_speed, horizontal_speed) if portal_airborne else current_speed
		velocity.x = move_toward(velocity.x, air_dir.x * steer_speed, 14.0 * delta)
		velocity.z = move_toward(velocity.z, air_dir.z * steer_speed, 14.0 * delta)

	move_and_slide()

	# Landing detection
	if is_on_floor():
		portal_airborne = false
		_handle_landing()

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

	if not _can_stand():
		return
	if jump_buffer_timer > 0.0 and is_on_floor():
		jump_buffer_timer = 0.0
		_execute_jump()
	elif slide_timer <= 0.0 or horizontal.length() < 3.0:
		current_state = State.GROUND if is_on_floor() else State.AIR

# --- STATE: WALLRUN HORIZONTAL ---
func _state_wallrun_horizontal(delta: float) -> void:
	wallrun_timer -= delta

	# Low wall gravity
	velocity.y = maxf(velocity.y - (gravity * 0.22) * delta, -2.5)

	# Wall tangent direction
	var wall_forward = wallrun_normal.cross(Vector3.UP)
	if wall_forward.dot(-transform.basis.z) < 0.0:
		wall_forward = -wall_forward

	velocity.x = wall_forward.x * (max_sprint_speed * 1.05)
	velocity.z = wall_forward.z * (max_sprint_speed * 1.05)

	move_and_slide()
	
	var wallrun_speed := max_sprint_speed * 1.05
	_process_footsteps(delta, wallrun_speed, "wallrun_step")

	# Wall jump off
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		var kick_dir = (wallrun_normal * 6.5 + wall_forward * 4.0 + Vector3.UP * 6.8).normalized()
		velocity = kick_dir * 9.0
		var sm = get_node_or_null("/root/SoundManager")
		if sm:
			sm.play("wall_hit", 1.1)
		current_state = State.AIR
		return

	# End of wall or timer expired
	var active_wall := ray_wall_left if wallrun_side < 0.0 else ray_wall_right
	active_wall.force_raycast_update()
	if wallrun_timer <= 0.0 or active_wall.get_collider_rid() != wallrun_surface or is_on_floor():
		current_state = State.AIR

# --- STATE: WALLRUN VERTICAL (TIC-TAC) ---
func _state_wallrun_vertical(delta: float) -> void:
	wallrun_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
	velocity.y -= gravity * 0.6 * delta

	move_and_slide()
	
	var climb_speed := absf(velocity.y)
	if climb_speed > 0.5:
		_process_footsteps(delta, climb_speed, "wallrun_step")

	# Check if we can grab a ledge at the top
	if _check_ledge_grab():
		return

	# Wall kick-off
	if jump_buffer_timer > 0.0 and wallrun_timer < 0.3:
		jump_buffer_timer = 0.0
		var kick = transform.basis.z * 6.0 + Vector3.UP * 5.5
		velocity = kick
		var sm = get_node_or_null("/root/SoundManager")
		if sm:
			sm.play("wall_hit")
		current_state = State.AIR
		return

	if wallrun_timer <= 0.0:
		current_state = State.AIR

# --- STATE: HANGING ---
func _state_hanging(_delta: float) -> void:
	velocity = Vector3.ZERO
	if not Input.is_action_pressed("move_forward"):
		mantle_forward_armed = true
	if Input.is_action_just_pressed("jump") or (mantle_forward_armed and Input.is_action_just_pressed("move_forward")):
		jump_buffer_timer = 0.0
		_start_mantle()
		return
	# Drop down
	if Input.is_action_just_pressed("crouch") or Input.is_action_pressed("move_back"):
		current_state = State.AIR
		ledge_regrab_timer = 0.25
		velocity = (global_position - mantle_target_pos).slide(Vector3.UP).normalized() * 1.5 + Vector3.DOWN

# --- STATE: MANTLING ---
func _state_mantling(delta: float) -> void:
	mantle_progress = minf(mantle_progress + delta / mantle_duration, 1.0)
	var above_start := Vector3(mantle_start_pos.x, mantle_target_pos.y, mantle_start_pos.z)
	var next_pos := mantle_start_pos.lerp(above_start, smoothstep(0.0, 0.65, mantle_progress))
	next_pos = next_pos.lerp(mantle_target_pos, smoothstep(0.65, 1.0, mantle_progress))
	if test_move(global_transform, next_pos - global_position):
		current_state = State.AIR
		return
	global_position = next_pos

	if mantle_progress >= 1.0:
		current_state = State.AIR
		momentum = 0.6
		velocity = (mantle_target_pos - above_start).normalized() * jog_speed

# --- STATE: SPEED VAULT ---
func _state_speed_vault(delta: float) -> void:
	mantle_progress += delta / 0.26
	global_position = mantle_start_pos.lerp(mantle_target_pos, minf(mantle_progress, 1.0))

	if mantle_progress >= 1.0:
		current_state = State.GROUND
		velocity = -transform.basis.z * current_speed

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
	elif roll_timer >= roll_duration:
		current_state = State.GROUND if _can_stand() else State.SLIDING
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

func _check_horizontal_wallrun() -> bool:
	if momentum < 0.3:
		return false
	ray_wall_left.force_raycast_update()
	ray_wall_right.force_raycast_update()
	var ray := ray_wall_left if _can_wallrun_on(ray_wall_left) else ray_wall_right
	if not _can_wallrun_on(ray):
		return false

	current_state = State.WALLRUN_HORIZONTAL
	wallrun_timer = 1.3
	wallrun_normal = ray.get_collision_normal()
	wallrun_surface = ray.get_collider_rid()
	wallrun_side = -1.0 if ray == ray_wall_left else 1.0
	step_distance_accum = 0.0
	velocity.y = maxf(velocity.y, 1.5)
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit", 1.2)
	return true


func _can_wallrun_on(ray: RayCast3D) -> bool:
	# A kick or an expired timer must move the player away from this wall.
	return ray.is_colliding() and ray.get_collider_rid() != wallrun_surface \
		and absf(ray.get_collision_normal().y) < 0.25


func _start_vertical_wallrun() -> void:
	current_state = State.WALLRUN_VERTICAL
	wallrun_timer = 0.45
	step_distance_accum = 0.0 # Prevents immediate overlap with wall_hit
	velocity.y = 6.2
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("wall_hit", 0.95)

func _check_ledge_grab() -> bool:
	if ledge_regrab_timer > 0.0:
		return false
	ray_chest.force_raycast_update()
	ray_head_clear.force_raycast_update()
	if not ray_chest.is_colliding() or ray_head_clear.is_colliding():
		return false
	ray_vault_down.force_raycast_update()
	if not ray_vault_down.is_colliding() or ray_vault_down.get_collision_normal().y < 0.7:
		return false

	var ledge_top := ray_vault_down.get_collision_point()
	var ledge_height := ledge_top.y - global_position.y
	if ledge_height <= 0.8 or ledge_height >= 2.3:
		return false

	var target := ledge_top - global_basis.z * 0.45 + Vector3.UP * 0.04
	if test_move(Transform3D(global_basis, target), Vector3.ZERO, null, safe_margin, true):
		return false
	mantle_target_pos = target
	mantle_forward_armed = not Input.is_action_pressed("move_forward")
	current_state = State.HANGING
	velocity = Vector3.ZERO
	global_position.y = ledge_top.y - 1.45
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("grab", randf_range(0.95, 1.05))
	return true

func _can_speed_vault() -> bool:
	if momentum < 0.4:
		return false
	if ray_chest and ray_chest.is_colliding() and not ray_head_clear.is_colliding():
		ray_vault_down.force_raycast_update()
		if ray_vault_down.is_colliding():
			var hit_pt = ray_vault_down.get_collision_point()
			var h_diff = hit_pt.y - global_position.y
			return h_diff > 0.4 and h_diff < 1.3
	return false

func _start_speed_vault() -> void:
	current_state = State.SPEED_VAULT
	mantle_start_pos = global_position
	var hit_pt = ray_vault_down.get_collision_point()
	mantle_target_pos = hit_pt + Vector3(0.0, 1.0, 0.0) + (-transform.basis.z * 1.0)
	mantle_progress = 0.0
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("mantle", 1.2)

func _start_mantle() -> void:
	current_state = State.MANTLING
	mantle_start_pos = global_position
	mantle_progress = 0.0
	var sm = get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("mantle", 1.0)

func _handle_landing() -> void:
	wallrun_surface = RID()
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
			hard_landing_timer = 0.65
			if sm:
				sm.play("land_hard", 1.0)
			return

	# Normal landing
	current_state = State.GROUND
	if impact > 3.0 and sm:
		sm.play("land_soft", randf_range(0.95, 1.05))

func _process_footsteps(delta: float, speed: float, sound_override: String = "") -> void:
	step_distance_accum += speed * delta
	var step_interval := 1.8 if speed > jog_speed else 1.3
	if step_distance_accum >= step_interval:
		step_distance_accum = 0.0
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
	var target_head_y := 0.55 if stay_low else base_head_y
	var capsule := collision_shape.shape as CapsuleShape3D
	capsule.height = move_toward(lerpf(capsule.height, target_height, 0.3), target_height, 0.005)
	collision_shape.position.y = capsule.height * 0.5
	head.position.y = move_toward(lerpf(head.position.y, target_head_y, 0.3), target_head_y, 0.005)


func _update_camera(delta: float) -> void:
	var camera_blend := 1.0 - exp(-delta * 12.0)
	var bob := Vector3.ZERO
	var horiz_vel := Vector2(velocity.x, velocity.z).length()
	if current_state == State.GROUND and horiz_vel > 1.0:
		bob_cycle += delta * horiz_vel * 1.5
		bob.x = sin(bob_cycle * 0.5) * 0.04
		bob.y = absf(sin(bob_cycle)) * 0.04
	camera.position = camera.position.lerp(bob, camera_blend)

	var target_pitch := 0.0
	var target_roll := 0.0
	match current_state:
		State.WALLRUN_HORIZONTAL:
			target_roll = -wallrun_side * deg_to_rad(14.0)
		State.ROLLING:
			var progress := clampf(roll_timer / roll_duration, 0.0, 1.0)
			target_pitch = -sin(progress * PI) * deg_to_rad(45.0)
			target_roll = sin(progress * TAU) * deg_to_rad(15.0)
		State.HARD_LANDING:
			target_pitch = -deg_to_rad(18.0) * (hard_landing_timer / 0.65)
	var camera_pitch := lerpf(camera.rotation.x, target_pitch, camera_blend)
	camera.rotation.x = clampf(
		camera_pitch, -MAX_LOOK_PITCH - head.rotation.x, MAX_LOOK_PITCH - head.rotation.x
	)
	camera.rotation.z = lerpf(camera.rotation.z, target_roll, camera_blend)

	# Dynamic FOV
	if current_state == State.SLIDING or current_state == State.ROLLING:
		target_fov = SLIDE_FOV
	elif momentum > 0.6:
		target_fov = lerpf(BASE_FOV, SPRINT_FOV, momentum)
	else:
		target_fov = BASE_FOV

	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-delta * 6.0))

# Springboard integration (e.g. stepping on an AC unit or vault box)
func springboard_launch(horizontal_boost: float, vertical_lift: float) -> void:
	var forward = -transform.basis.z
	velocity.x = forward.x * horizontal_boost
	velocity.z = forward.z * horizontal_boost
	velocity.y = vertical_lift
	current_state = State.AIR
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
	portal_airborne = false
	head.rotation.x = 0.0
	_reset_after_teleport()
	var gun := get_node_or_null("PortalGun") as PortalGun
	if gun:
		gun.cancel_queued_cast()
	var visuals := get_node_or_null("RunnerVisuals")
	if visuals:
		visuals.reset_after_respawn()


func portal_exit(at_position: Vector3, yaw: float, out_velocity: Vector3) -> void:
	global_position = at_position
	global_rotation.y = yaw
	current_state = State.AIR
	velocity = out_velocity
	portal_airborne = true
	_reset_after_teleport()


func _reset_after_teleport() -> void:
	jump_buffer_timer = 0.0
	roll_buffer_timer = 0.0
	coyote_timer = 0.0
	previous_y_velocity = velocity.y
	apex_y = global_position.y
	step_distance_accum = 0.0
	wallrun_surface = RID()
	ledge_regrab_timer = 0.0
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	reset_physics_interpolation()
