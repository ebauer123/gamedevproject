class_name Portal
extends Area3D

enum EndColor { CYAN, MAGENTA }

# The portal art faces local +Z, the direction the opening looks out of.
const MODEL_CYAN := preload("res://art/models/portal_cyan.glb")
const MODEL_MAGENTA := preload("res://art/models/portal_magenta.glb")
const MOUNT_MODEL := preload("res://art/models/portal_mount.glb")
const FIELD_SHADER := preload("res://art/shaders/portal_field.gdshader")

# The art assembles the standing portal with the opening 1.40 m above the mount's
# base and 0.202 m out of its front face, so the mount is offset by that much.
const MOUNT_OPENING_HEIGHT := 1.40
const MOUNT_OPENING_FORWARD := 0.202

# Stand clear of the exit trigger and the wall behind it.
const EXIT_PUSH := 1.1
const MIN_EXIT_SPEED := 1.5
const TRAVEL_COOLDOWN := &"_portal_travel_until"

const FIELD_COLOR_CYAN := Color("#34dbff")
const FIELD_COLOR_MAGENTA := Color("#ff43b4")

# Half extents of the finished portal frame (CyanFrame / MagentaFrame in the art),
# rounded out a few millimetres. PortalGun samples these against the wall it just
# hit so a portal is only ever anchored where the whole frame fits.
const FIT_HALF_WIDTH := 0.90
const FIT_HALF_HEIGHT := 1.365

# Both portal models draw the field on this local +Z plane.
const FIELD_FORWARD := 0.044

@export var end_color: EndColor = EndColor.CYAN:
	set(value):
		if end_color == value:
			return
		end_color = value
		if is_node_ready():
			_build_field_visual()
## Adds the standing surround prop beneath the opening.
@export var with_mount: bool = false
## Tint of the energy field. Left transparent it follows the art palette: cyan for
## the left-click portal and magenta for the right-click portal.
@export var field_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Travel is ignored for this long after a teleport, so the pair cannot ping-pong.
@export var cooldown_msec: int = 250


var linked_portal: Portal
var support_rid: RID
var field_material: ShaderMaterial
var field_link_active := false


func _ready() -> void:
	build_visual()


## Instances the portal art and tints the field surface. Public so tests can
## assemble a portal without adding it to the scene tree.
func build_visual() -> void:
	if with_mount:
		var mount := MOUNT_MODEL.instantiate() as Node3D
		mount.name = "Mount"
		mount.position = Vector3(0.0, -MOUNT_OPENING_HEIGHT, -MOUNT_OPENING_FORWARD)
		add_child(mount)
	_build_field_visual()


func _build_field_visual() -> void:
	var previous := get_node_or_null("Field")
	if previous != null:
		remove_child(previous)
		previous.queue_free()
	field_material = null
	var model := (MODEL_MAGENTA if end_color == EndColor.MAGENTA else MODEL_CYAN).instantiate() as Node3D
	model.name = "Field"
	add_child(model)
	var surface := _field_surface(model)
	if surface == null:
		push_warning("Portal: no PortalSurface mesh found in the portal model")
		return
	field_material = ShaderMaterial.new()
	field_material.shader = FIELD_SHADER
	field_material.set_shader_parameter("field_color", resolved_field_color())
	field_material.set_shader_parameter("phase_offset", 1.25 if end_color == EndColor.MAGENTA else 0.0)
	field_link_active = is_instance_valid(linked_portal)
	field_material.set_shader_parameter("link_active", field_link_active)
	surface.material_override = field_material


## The tint actually handed to the shader: the explicit override, else the art
## palette for this end of the pair.
func resolved_field_color() -> Color:
	if field_color.a > 0.0:
		return field_color
	return FIELD_COLOR_MAGENTA if end_color == EndColor.MAGENTA else FIELD_COLOR_CYAN


func _field_surface(model: Node3D) -> MeshInstance3D:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		if String(node.name).begins_with("PortalSurface"):
			return node as MeshInstance3D
	return null


## Unit horizontal direction the opening looks out of.
func outward_normal() -> Vector3:
	var normal := global_transform.basis.z
	normal.y = 0.0
	if normal.length_squared() < 0.0001:
		return Vector3.FORWARD
	return normal.normalized()


## Flattens the opening against a wall so its +Z points along `normal`.
func place_on_wall(point: Vector3, normal: Vector3, support := RID()) -> void:
	support_rid = support
	var facing := normal.normalized()
	var up := Vector3.UP if absf(facing.y) < 0.98 else Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(-facing, up), point + facing * 0.05)


## Yaw that makes a body face along `direction` (Godot's forward axis is -Z).
static func facing_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


## The velocity that the player leaves the exit opening with, given the velocity they
## entered at and the wall normal they came through. Entering along
## -entry_normal leaves along +exit_normal at the same speed, which is what makes
## the portal pair read as one continuous corridor.
static func exit_velocity(velocity: Vector3, entry_normal: Vector3, exit_normal: Vector3) -> Vector3:
	var out := velocity.rotated(Vector3.UP, travel_yaw(entry_normal, exit_normal))
	var outward := out.dot(exit_normal)
	return out + exit_normal * maxf(0.0, MIN_EXIT_SPEED - outward)


static func travel_yaw(entry_normal: Vector3, exit_normal: Vector3) -> float:
	return facing_yaw(-exit_normal) - facing_yaw(entry_normal)


func _physics_process(_delta: float) -> void:
	var connected := is_instance_valid(linked_portal)
	if field_material and field_link_active != connected:
		field_link_active = connected
		field_material.set_shader_parameter("link_active", connected)
	if not connected:
		return
	# Keep checking overlaps so a runner can turn into the portal after coming
	# alongside it. This runs before the player can hit the supporting wall.
	for body in get_overlapping_bodies():
		if body is CharacterBody3D:
			_travel(body)


func _travel(body: CharacterBody3D) -> void:
	var now := Time.get_ticks_msec()
	if now < int(body.get_meta(TRAVEL_COOLDOWN, 0)):
		return

	var entry_normal := outward_normal()
	var inward_speed := -body.velocity.dot(entry_normal)
	if inward_speed <= 0.05 or (body.global_position - global_position).dot(entry_normal) < 0.0:
		return
	var exit_normal := linked_portal.outward_normal()
	var yaw_delta := travel_yaw(entry_normal, exit_normal)
	var yaw := body.global_rotation.y + yaw_delta
	var feet_offset := body.global_position.y - global_position.y
	var arrival := linked_portal.global_position + exit_normal * EXIT_PUSH + Vector3.UP * feet_offset
	var arrival_transform := Transform3D(Basis(Vector3.UP, yaw), arrival)
	if not linked_portal._exit_is_clear(body, arrival_transform, exit_normal):
		# A lower exit can put the matching entry height below its roof.
		arrival.y = linked_portal.global_position.y - 0.9
		arrival_transform.origin = arrival
		if not linked_portal._exit_is_clear(body, arrival_transform, exit_normal):
			return

	body.set_meta(TRAVEL_COOLDOWN, now + cooldown_msec)
	var out_velocity := exit_velocity(body.velocity, entry_normal, exit_normal)
	if body.has_method("portal_exit"):
		body.call("portal_exit", arrival, yaw, out_velocity)
	else:
		body.global_position = arrival
		body.global_rotation.y = yaw
		body.velocity = out_velocity
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("portal_exit", 1.0, -12.0)


func _exit_is_clear(body: CharacterBody3D, arrival: Transform3D, normal: Vector3) -> bool:
	var mouth_distance := 0.45
	var collider := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider and collider.shape is CapsuleShape3D:
		var capsule := collider.shape as CapsuleShape3D
		var wall_normal := global_basis.z.normalized()
		var outward_projection := wall_normal.dot(normal)
		if outward_projection <= 0.001:
			return false
		# Project the upright capsule onto the actual wall normal for sloping walls.
		var reach := capsule.radius + (capsule.height * 0.5 - capsule.radius) * absf(wall_normal.y)
		var centre_height := arrival.origin.y - global_position.y + collider.position.y
		var clearance := reach - centre_height * wall_normal.y + body.safe_margin * 2.0
		mouth_distance = maxf(0.0, clearance / outward_projection)
	if mouth_distance > EXIT_PUSH:
		return false

	var motion := normal * (EXIT_PUSH - mouth_distance)
	var mouth := arrival
	mouth.origin -= motion
	return not body.test_move(mouth, motion, null, body.safe_margin, true)
