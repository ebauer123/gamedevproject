class_name PortalGun
extends Node3D

# The runner's single-portal device.
#
# Casting (left mouse or Q) raycasts the surface under the crosshair and anchors
# the cyan portal flush to it. Casting again moves the same portal, so the player
# only ever holds one, and that one links to the level's fixed receiving portal.
# The gauntlet's own "portal_cast" animation plays on every attempt, matching the
# art layer's first-person view model.

const PORTAL_SCENE := preload("res://scenes/portal.tscn")
const INPUT_ACTION := &"portal_shoot"

## How far the cast reaches.
@export var cast_range: float = 60.0
## Surfaces closer than this are ignored so the portal never lands on the player.
@export var min_cast_distance: float = 1.2
## Minimum time between casts, matched to the gauntlet's cast animation.
@export var cast_cooldown: float = 0.45
## Surfaces steeper than this (floors and ceilings) are not portal surfaces.
@export var max_surface_slope: float = 0.4
## How far off the aim surface a fitted corner may land before the wall counts as
## too short or too broken up to hold a portal.
@export var fit_plane_tolerance: float = 0.2

var player: CharacterBody3D
var camera: Camera3D
## The single shot portal, created on the first successful cast.
var portal: Portal
var view_model: Node

var _cooldown_left: float = 0.0


func _ready() -> void:
	player = get_parent() as CharacterBody3D
	if player != null:
		camera = player.get_node_or_null("Head/Camera3D") as Camera3D


func _physics_process(delta: float) -> void:
	_cooldown_left = maxf(0.0, _cooldown_left - delta)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(INPUT_ACTION):
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if cast() and is_inside_tree():
		get_viewport().set_input_as_handled()


## Fires the portal at the surface under the crosshair. Returns true when it was
## anchored to a wall.
func cast() -> bool:
	if player == null or camera == null or _cooldown_left > 0.0:
		return false
	_cooldown_left = cast_cooldown
	play_cast_animation()
	var hit := _cast_ray()
	if hit.is_empty():
		return false
	var point := hit.position as Vector3
	var normal := hit.normal as Vector3
	if not _surface_fits(point, normal):
		_play_refused()
		return false
	_anchor_portal(point, normal)
	return true


## True once the player has a portal anchored somewhere in the level.
func has_portal() -> bool:
	return portal != null and is_instance_valid(portal)


## Where the shot portal currently is, or Vector3.ZERO when it is unplaced.
func portal_position() -> Vector3:
	return portal.global_position if has_portal() else Vector3.ZERO


## Plays the view model's cast clip and its muzzle flash, when the art layer is
## present. Safe to call before (or without) the art layer.
func play_cast_animation() -> void:
	if view_model == null or not is_instance_valid(view_model):
		view_model = player.get_node_or_null("RunnerVisuals") if player != null else null
	if view_model != null and view_model.has_method("play_cast_preview"):
		view_model.call("play_cast_preview")


func _cast_ray() -> Dictionary:
	var from := camera.global_position
	var to := from - camera.global_basis.z * cast_range
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	query.collide_with_areas = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	# Floors and ceilings have no portal surface to anchor to.
	if absf((hit.normal as Vector3).y) > max_surface_slope:
		return {}
	if from.distance_to(hit.position as Vector3) < min_cast_distance:
		return {}
	return hit


## True when a complete portal frame can lie flat on the surface under the
## crosshair. Short surfaces - parapets, vent ducts, AC units - fail here, so the
## portal can never hang off the top (or side) of a wall it does not fit on.
func _surface_fits(point: Vector3, normal: Vector3) -> bool:
	# Same orientation the portal will be anchored with, so the samples land
	# exactly on the frame's corners and edges.
	var frame_basis := Basis.looking_at(-normal, Vector3.UP)
	var space := get_world_3d().direct_space_state
	for side: float in [-1.0, 0.0, 1.0]:
		for rise: float in [-1.0, 0.0, 1.0]:
			if is_zero_approx(side) and is_zero_approx(rise):
				continue  # The aim point is already known to be on this surface.
			var corner := point + frame_basis.x * (side * Portal.FIT_HALF_WIDTH) \
				+ frame_basis.y * (rise * Portal.FIT_HALF_HEIGHT)
			var query := PhysicsRayQueryParameters3D.create(
				corner + normal * 0.4, corner - normal * 0.6, 1, [player.get_rid()])
			query.collide_with_areas = false
			var probe := space.intersect_ray(query)
			if probe.is_empty():
				return false  # Nothing there: the frame would stick off the wall.
			if absf(((probe.position as Vector3) - point).dot(normal)) > fit_plane_tolerance:
				return false  # A different, deeper surface: not one flat wall.
	return true


## Tells the player the cast was refused because nothing under the crosshair is
## big enough to hold a portal, so the rule reads as deliberate.
func _play_refused() -> void:
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("boost", 0.55, -7.0)


func _anchor_portal(point: Vector3, normal: Vector3) -> void:
	if not has_portal():
		portal = PORTAL_SCENE.instantiate() as Portal
		portal.name = "PlayerPortal"
		_anchor_parent().add_child(portal)
	portal.place_on_wall(point, normal)
	var sm := get_node_or_null("/root/SoundManager")
	if sm:
		sm.play("boost", 1.4, -5.0)


func _anchor_parent() -> Node:
	if player != null and player.get_parent() != null:
		return player.get_parent()
	var scene := get_tree().current_scene if get_tree() != null else null
	return scene if scene != null else self
