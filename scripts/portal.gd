class_name Portal
extends Area3D

# Portal-style linked teleport volume.
#
# Portals work as a pair: PortalGun anchors the cyan shot portal wherever the
# player casts it, and the level holds one fixed magenta receiving portal. A
# CharacterBody3D that walks into either opening comes out of the other one with
# its velocity rotated, so it leaves through the far wall instead of doubling back.
# Matching the brief, the player may only hold one shot portal, so the pair is
# always exactly one shot portal and one fixed portal.
#
# The portal art faces local +Z (see portal_cyan.glb), so the root's +Z is the
# direction the opening looks out of.

const MODEL_CYAN := preload("res://art/models/portal_cyan.glb")
const MODEL_MAGENTA := preload("res://art/models/portal_magenta.glb")
const MOUNT_MODEL := preload("res://art/models/portal_mount.glb")
const FIELD_SHADER := preload("res://art/shaders/portal_field.gdshader")

# The art assembles the standing portal with the opening 1.40 m above the mount's
# base and 0.202 m out of its front face, so the mount is offset by that much.
const MOUNT_OPENING_HEIGHT := 1.40
const MOUNT_OPENING_FORWARD := 0.202

# A traveller is set down this far in front of the exit opening and this far below
# its centre (half a standing capsule), so they clear the mouth on the way out.
const EXIT_PUSH := 1.15
const EXIT_DROP := 0.90
# A traveller never leaves the exit opening slower than this.
const MIN_EXIT_SPEED := 1.5

const FIELD_COLOR_CYAN := Color("#34dbff")
const FIELD_COLOR_MAGENTA := Color("#ff43b4")

# Half extents of the finished portal frame (CyanFrame / MagentaFrame in the art),
# rounded out a few millimetres. PortalGun samples these against the wall it just
# hit so a portal is only ever anchored where the whole frame fits.
const FIT_HALF_WIDTH := 0.90
const FIT_HALF_HEIGHT := 1.365

# Shared by both ends so a body cannot bounce straight back through the pair.
static var _last_teleport_msec: int = -100000

## True on the level's receiving portal, false on the portal the gun anchors.
@export var is_fixed: bool = false
## Adds the standing surround prop beneath the opening.
@export var with_mount: bool = false
## Tint of the energy field. Left transparent it follows the art palette: cyan for
## the shot portal and magenta for the receiving one. Set it to override either.
@export var field_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Travel is ignored for this long after a teleport, so the pair cannot ping-pong.
@export var cooldown_msec: int = 250


func _ready() -> void:
	add_to_group("portals")
	add_to_group("fixed_portal" if is_fixed else "shot_portal")
	build_visual()
	body_entered.connect(_on_body_entered)


## Instances the portal art and tints the field surface. Public so tests can
## assemble a portal without adding it to the scene tree.
func build_visual() -> void:
	if with_mount:
		var mount := MOUNT_MODEL.instantiate() as Node3D
		mount.name = "Mount"
		mount.position = Vector3(0.0, -MOUNT_OPENING_HEIGHT, -MOUNT_OPENING_FORWARD)
		add_child(mount)
	var model := (MODEL_MAGENTA if is_fixed else MODEL_CYAN).instantiate() as Node3D
	model.name = "Field"
	add_child(model)
	var surface := _field_surface(model)
	if surface == null:
		push_warning("Portal: no PortalSurface mesh found in the portal model")
		return
	var field := ShaderMaterial.new()
	field.shader = FIELD_SHADER
	field.set_shader_parameter("field_color", resolved_field_color())
	field.set_shader_parameter("phase_offset", 1.25 if is_fixed else 0.0)
	surface.material_override = field


## The tint actually handed to the shader: the explicit override, else the art
## palette for this end of the pair.
func resolved_field_color() -> Color:
	if field_color.a > 0.0:
		return field_color
	return FIELD_COLOR_MAGENTA if is_fixed else FIELD_COLOR_CYAN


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
func place_on_wall(point: Vector3, normal: Vector3) -> void:
	var facing := normal.normalized()
	var up := Vector3.UP if absf(facing.y) < 0.98 else Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(-facing, up), point + facing * 0.05)


## The portal at the other end of the link, or null while the other end is absent.
func partner() -> Portal:
	var tree := get_tree()
	if tree == null:
		return null
	var group := "shot_portal" if is_fixed else "fixed_portal"
	for node in tree.get_nodes_in_group(group):
		var candidate := node as Portal
		if candidate != null and candidate != self:
			return candidate
	return null


## Yaw that makes a body face along `direction` (Godot's forward axis is -Z).
static func facing_yaw(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


## Velocity a traveller leaves the exit opening with, given the velocity they
## entered at and the wall normal they came through. Entering along
## -entry_normal leaves along +exit_normal at the same speed, which is what makes
## the pair read as one continuous corridor.
static func exit_velocity(velocity: Vector3, entry_normal: Vector3, exit_normal: Vector3) -> Vector3:
	var yaw_delta := facing_yaw(-exit_normal) - facing_yaw(entry_normal)
	var out := velocity.rotated(Vector3.UP, yaw_delta)
	var outward := out.dot(exit_normal)
	if outward < MIN_EXIT_SPEED:
		out += exit_normal * (MIN_EXIT_SPEED - outward)
	return out


func _on_body_entered(body: Node3D) -> void:
	if not body is CharacterBody3D:
		return
	var now := Time.get_ticks_msec()
	if now - _last_teleport_msec < cooldown_msec:
		return
	var exit_portal := partner()
	if exit_portal == null:
		return
	_last_teleport_msec = now
	_travel(body as CharacterBody3D, exit_portal)


func _travel(body: CharacterBody3D, exit_portal: Portal) -> void:
	var exit_normal := exit_portal.outward_normal()
	var out_velocity := exit_velocity(body.velocity, outward_normal(), exit_normal)
	var arrival := exit_portal.global_position + exit_normal * EXIT_PUSH - Vector3.UP * EXIT_DROP
	var facing := facing_yaw(exit_normal)
	if body.has_method("portal_exit"):
		body.call("portal_exit", arrival, facing, out_velocity)
	else:
		body.global_position = arrival
		body.rotation.y = facing
		body.velocity = out_velocity
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("boost", 1.15, -3.0)
