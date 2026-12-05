class_name PortalGun
extends Node3D

const PORTAL_SCENE := preload("res://scenes/portal.tscn")
const CYAN_ACTION := &"portal_shoot"
const MAGENTA_ACTION := &"portal_shoot_magenta"
const SURFACE_GROUP := &"portal_surface"

@export var cast_range: float = 60.0
@export var min_cast_distance: float = 1.2
@export var cast_cooldown: float = 0.45
## Minimum wall steepness expressed as the largest allowed vertical normal component.
@export var max_surface_slope: float = 0.4
@export var fit_plane_tolerance: float = 0.05

var player: CharacterBody3D
var camera: Camera3D
var cyan_portal: Portal
var magenta_portal: Portal

var _directional_walls: Dictionary[Portal, DirectionalPortalWall] = {}
var _queued_color: Portal.EndColor
var _cast_queued := false
var _cooldown_left: float = 0.0


func _ready() -> void:
	player = get_parent() as CharacterBody3D
	camera = player.get_node("Head/Camera3D") as Camera3D


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not camera.current:
		return
	if event.is_action_pressed(CYAN_ACTION):
		_queued_color = Portal.EndColor.CYAN
	elif event.is_action_pressed(MAGENTA_ACTION):
		_queued_color = Portal.EndColor.MAGENTA
	else:
		return
	_cast_queued = true
	get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if _cast_queued:
		_cast_queued = false
		cast(_queued_color)


func cancel_queued_cast() -> void:
	_cast_queued = false


## Casts from the crosshair. Physics queries run during the physics tick.
func cast(color: Portal.EndColor = Portal.EndColor.CYAN) -> bool:
	if not camera.current or _cooldown_left > 0.0:
		return false
	var origin := camera.global_position
	var direction := -camera.global_basis.z
	var hit := _ray(origin, origin + direction * cast_range)
	var other := magenta_portal if color == Portal.EndColor.CYAN else cyan_portal
	if _directly_targets_opening(origin, direction, hit, other):
		var target_wall := _directional_walls.get(other) as DirectionalPortalWall
		return _finish_cast(_swap_colors(color, other), target_wall)
	if hit.is_empty():
		return false

	var distance := origin.distance_to(hit.position)
	var surface := hit.collider as Node
	var wall := surface as DirectionalPortalWall
	if wall != null:
		hit.position = wall.opening.global_position
		hit.normal = wall.opening.global_basis.z.normalized()

	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var overlaps_other := _overlaps_portal(point, normal, other)
	var change_color: bool = wall != null and overlaps_other and other.support_rid == hit.rid \
		and _inside_opening(other.to_local(point))
	if distance < min_cast_distance \
			or absf(normal.y) > max_surface_slope \
			or surface == null or not surface.is_in_group(SURFACE_GROUP) \
			or (not change_color and (overlaps_other or not _surface_fits(hit, wall != null))):
		var sm := get_node_or_null("/root/SoundManager")
		if sm:
			#sm.play("boost", 0.55, -7.0)
			sm.play("portal_invalid", 1.0, -12.0)
		_cooldown_left = cast_cooldown
		return false

	var portal: Portal
	if change_color:
		portal = _swap_colors(color, other)
	else:
		portal = _anchor_portal(point, normal, hit.rid, color, other)
	return _finish_cast(portal, wall)


func _finish_cast(portal: Portal, wall: DirectionalPortalWall) -> bool:
	_update_wall_cue(wall, portal)
	var view_model := player.get_node_or_null("RunnerVisuals")
	if view_model != null:
		view_model.play_cast_preview(portal.resolved_field_color())
	var sfx := "portal_cyan" if portal.end_color == Portal.EndColor.CYAN else "portal_magenta"
	_play_sound(sfx, 1.0, -12.0)
	_cooldown_left = cast_cooldown
	return true


func _ray(origin: Vector3, destination: Vector3, hit_from_inside := false) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, destination, 1, [player.get_rid()])
	query.hit_from_inside = hit_from_inside
	return get_world_3d().direct_space_state.intersect_ray(query)


## The frame must fit the wall, including the center when the aim can come from behind.
func _surface_fits(hit: Dictionary, check_cover: bool) -> bool:
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var frame := Basis.looking_at(-normal, Vector3.UP)
	for side: float in [-1.0, 0.0, 1.0]:
		for rise: float in [-1.0, 0.0, 1.0]:
			if not check_cover and side == 0.0 and rise == 0.0:
				continue
			var sample := point + frame.x * (side * Portal.FIT_HALF_WIDTH) \
				+ frame.y * (rise * Portal.FIT_HALF_HEIGHT)
			var probe := _ray(sample + normal * 0.4, sample - normal * 0.6, check_cover)
			if probe.is_empty() or probe.rid != hit.rid:
				return false
			if absf(((probe.position as Vector3) - point).dot(normal)) > fit_plane_tolerance \
					or (probe.normal as Vector3).dot(normal) < 0.98:
				return false
	return true


func _overlaps_portal(point: Vector3, normal: Vector3, other: Portal) -> bool:
	if not is_instance_valid(other) or other.global_basis.z.dot(normal) < 0.98:
		return false
	var offset := other.to_local(point)
	return absf(offset.z) < 0.15 \
		and absf(offset.x) < 2.0 * Portal.FIT_HALF_WIDTH \
		and absf(offset.y) < 2.0 * Portal.FIT_HALF_HEIGHT


## Aim at the visible field. At a shallow angle the wall hit can lie beside it.
func _directly_targets_opening(origin: Vector3, direction: Vector3, hit: Dictionary, portal: Portal) -> bool:
	if not is_instance_valid(portal) or direction.dot(portal.global_basis.z) >= 0.0:
		return false
	var field := Plane(portal.global_basis.z, portal.to_global(Vector3(0, 0, Portal.FIELD_FORWARD)))
	var target: Variant = field.intersects_ray(origin, direction)
	if target == null:
		return false
	var distance := origin.distance_to(target)
	if distance < min_cast_distance or distance > cast_range:
		return false
	if not hit.is_empty() and origin.distance_squared_to(hit.position) < distance * distance:
		return false
	return _inside_opening(portal.to_local(target))


func _inside_opening(offset: Vector3) -> bool:
	var aperture := Vector2(offset.x / Portal.FIT_HALF_WIDTH, offset.y / Portal.FIT_HALF_HEIGHT)
	return aperture.length_squared() <= 1.0


func _anchor_portal(point: Vector3, normal: Vector3, support: RID,
		color: Portal.EndColor, other: Portal) -> Portal:
	var portal := cyan_portal if color == Portal.EndColor.CYAN else magenta_portal
	if not is_instance_valid(portal):
		portal = PORTAL_SCENE.instantiate() as Portal
		portal.end_color = color
		_store_portal(color, portal)
		player.get_parent().add_child(portal)
	portal.place_on_wall(point, normal, support)
	if is_instance_valid(other):
		portal.linked_portal = other
		other.linked_portal = portal
	return portal


## Keep the linked openings and their collision areas in place while exchanging colors.
func _swap_colors(color: Portal.EndColor, target: Portal) -> Portal:
	var previous_color := target.end_color
	var previous := cyan_portal if color == Portal.EndColor.CYAN else magenta_portal
	# Free the target's color-based node name before assigning it to the other end.
	target.name = &"Portal"
	if not is_instance_valid(previous):
		previous = null
	if previous != null:
		previous.end_color = previous_color
		var previous_wall := _directional_walls.get(previous) as DirectionalPortalWall
		_update_wall_cue(previous_wall, previous)
	_store_portal(previous_color, previous)
	target.end_color = color
	_store_portal(color, target)
	return target


func _store_portal(color: Portal.EndColor, portal: Portal) -> void:
	if color == Portal.EndColor.CYAN:
		cyan_portal = portal
	else:
		magenta_portal = portal
	if portal != null:
		portal.name = &"CyanPortal" if color == Portal.EndColor.CYAN else &"MagentaPortal"


func _update_wall_cue(wall: DirectionalPortalWall, portal: Portal) -> void:
	var previous := _directional_walls.get(portal) as DirectionalPortalWall
	if is_instance_valid(previous) and previous != wall:
		previous.show_portal(null)
	if wall != null:
		wall.show_portal(portal)
		_directional_walls[portal] = wall
	else:
		_directional_walls.erase(portal)


func _play_sound(sound_name: String, pitch: float, volume: float) -> void:
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play(sound_name, pitch, volume)
