extends Node

# Deterministic portal checks: the traversal maths that decides where a body
# leaves the pair, and the art wiring of scenes/portal.tscn.
#
# The tree-dependent half (an opening physically moving a body somewhere else)
# needs a physics world, so the live playtest in scenes/main.tscn covers it.

const PORTAL_SCENE := preload("res://scenes/portal.tscn")
const FIELD_SHADER := preload("res://art/shaders/portal_field.gdshader")
const PLAYER_SCENE := preload("res://scenes/player.tscn")
const PLAYER_SCRIPT := preload("res://scripts/player.gd")
const PORTAL_MODEL := preload("res://art/models/portal_cyan.glb")
const BULKHEAD_SCENE := preload("res://scenes/rooftop_bulkhead.tscn")
const LEVEL_SCENE := preload("res://scenes/main.tscn")

const WALL_EAST := Vector3(-1.0, 0.0, 0.0)


# --- the traversal maths -----------------------------------------------------

func test_facing_yaw_points_the_body_out_of_the_wall() -> void:
	for direction in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		var yaw := Portal.facing_yaw(direction)
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		assert(forward.distance_to(direction) < 0.0001,
			"facing_yaw(%s) produced forward %s" % [direction, forward])


func test_travel_keeps_speed_and_leaves_through_the_exit() -> void:
	# A wall facing +Z, entered by walking along -Z.
	var incoming := -Vector3.BACK * 7.5
	var out := Portal.exit_velocity(incoming, Vector3.BACK, WALL_EAST)
	assert(out.distance_to(WALL_EAST * 7.5) < 0.001,
		"walking into a +Z wall should leave along the exit wall's normal at the same speed, got %s" % out)


func test_travel_keeps_vertical_momentum() -> void:
	var out := Portal.exit_velocity(Vector3(0.0, -9.0, -4.0), Vector3.BACK, WALL_EAST)
	assert(is_equal_approx(out.y, -9.0), "falling speed should survive the pair, got %s" % out)
	assert(out.dot(WALL_EAST) > 3.0, "the traveller should be pushed out of the exit wall, got %s" % out)


func test_travel_always_clears_the_exit_mouth() -> void:
	var out := Portal.exit_velocity(Vector3.ZERO, Vector3.BACK, Vector3.FORWARD)
	assert(out.dot(Vector3.FORWARD) >= Portal.MIN_EXIT_SPEED - 0.0001,
		"an idle traveller must still be pushed clear of the opening, got %s" % out)


# --- scenes/portal.tscn ------------------------------------------------------

func test_portal_scene_watches_the_players_collision_layer() -> void:
	var portal := PORTAL_SCENE.instantiate() as Area3D
	var mask := portal.collision_mask
	var opening := portal.get_node_or_null("Opening") as CollisionShape3D
	var has_opening := opening != null
	var has_box := has_opening and opening.shape is BoxShape3D
	var box_size := (opening.shape as BoxShape3D).size if has_box else Vector3.ZERO
	var trigger_depth := opening.position.z if has_opening else 0.0
	portal.free()
	assert(mask == 2, "the opening must watch the player's collision layer, got %d" % mask)
	assert(has_opening, "the portal needs an Opening CollisionShape3D")
	assert(has_box, "Opening should use a BoxShape3D")
	assert(box_size.y > box_size.x and box_size.x > box_size.z,
		"the opening should be tall, narrow and thin, got %s" % box_size)
	assert(trigger_depth > box_size.z * 0.5,
		"the opening must trigger before a runner collides with the wall")


func test_shot_portal_uses_the_cyan_art_and_field_shader() -> void:
	var portal := PORTAL_SCENE.instantiate() as Portal
	portal.build_visual()
	var surface := portal.find_child("PortalSurfaceCyan", true, false) as MeshInstance3D
	var has_surface := surface != null
	var field := (surface.material_override as ShaderMaterial) if has_surface else null
	var has_field := field != null
	var shader := field.shader if has_field else null
	var tint: Variant = field.get_shader_parameter("field_color") if has_field else null
	portal.free()
	assert(has_surface, "portal_cyan.glb should provide PortalSurfaceCyan")
	assert(has_field, "the field surface should carry a shader material")
	assert(shader == FIELD_SHADER, "the field should use portal_field.gdshader")
	assert(tint == Portal.FIELD_COLOR_CYAN, "the shot portal should be cyan, got %s" % tint)


func test_magenta_portal_can_use_the_mount_and_magenta_art() -> void:
	var portal := PORTAL_SCENE.instantiate() as Portal
	portal.end_color = Portal.EndColor.MAGENTA
	portal.with_mount = true
	portal.build_visual()
	var has_mount := portal.get_node_or_null("Mount") != null
	var surface := portal.find_child("PortalSurfaceMagenta", true, false) as MeshInstance3D
	var has_surface := surface != null
	var field := (surface.material_override as ShaderMaterial) if has_surface else null
	var has_field := field != null
	var tint: Variant = field.get_shader_parameter("field_color") if has_field else null
	portal.free()
	assert(has_mount, "the magenta portal should stand in its mount")
	assert(has_surface, "the magenta portal should use the magenta art")
	assert(has_field, "the field surface should carry a shader material")
	assert(tint == Portal.FIELD_COLOR_MAGENTA, "the magenta portal should be magenta, got %s" % tint)


# --- the player wiring -------------------------------------------------------

func test_player_scene_carries_the_portal_gun() -> void:
	var player := PLAYER_SCENE.instantiate()
	var gun := player.get_node_or_null("PortalGun") as PortalGun
	var has_gun := gun != null
	player.free()
	assert(has_gun, "player.tscn should carry a PortalGun child")


func test_player_exposes_the_portal_exit_hook() -> void:
	var probe: Object = PLAYER_SCRIPT.new()
	var declared: Array[StringName] = []
	for method in probe.get_method_list():
		declared.append(method.name)
	probe.free()
	assert(declared.has(&"portal_exit"),
		"player.gd must expose portal_exit(arrival, yaw, velocity) for Portal._travel")
	assert(declared.has(&"teleport_to"), "player.gd should keep teleport_to for respawns")


# --- portal-sized walls ------------------------------------------------------

func test_fit_bounds_match_the_portal_frame() -> void:
	# The gun refuses a wall the frame would stick out of, so these bounds have to
	# track the art exactly: too small and portals still overhang, too large and
	# walls that could hold a portal are wrongly refused.
	var model := PORTAL_MODEL.instantiate() as Node3D
	var frame := model.find_child("CyanFrame", true, false) as MeshInstance3D
	var has_frame := frame != null
	var half_width := 0.0
	var half_height := 0.0
	if has_frame:
		var box := frame.get_aabb()
		half_width = maxf(absf(box.position.x), absf(box.end.x))
		half_height = maxf(absf(box.position.y), absf(box.end.y))
	model.free()
	assert(has_frame, "portal_cyan.glb should provide CyanFrame")
	assert(Portal.FIT_HALF_WIDTH >= half_width,
		"fit half width %f must cover the frame's %f" % [Portal.FIT_HALF_WIDTH, half_width])
	assert(Portal.FIT_HALF_HEIGHT >= half_height,
		"fit half height %f must cover the frame's %f" % [Portal.FIT_HALF_HEIGHT, half_height])
	assert(Portal.FIT_HALF_WIDTH <= half_width + 0.02,
		"fit half width %f is looser than the frame's %f" % [Portal.FIT_HALF_WIDTH, half_width])
	assert(Portal.FIT_HALF_HEIGHT <= half_height + 0.02,
		"fit half height %f is looser than the frame's %f" % [Portal.FIT_HALF_HEIGHT, half_height])


func test_bulkhead_faces_hold_a_portal() -> void:
	var block := BULKHEAD_SCENE.instantiate()
	var shape := block.get_node_or_null("BodyCollision") as CollisionShape3D
	var has_box := shape != null and shape.shape is BoxShape3D
	var can_hold_portals := block.is_in_group(PortalGun.SURFACE_GROUP)
	var size := (shape.shape as BoxShape3D).size if has_box else Vector3.ZERO
	block.free()
	assert(has_box, "the bulkhead needs a solid BoxShape3D body")
	assert(can_hold_portals, "the bulkhead must opt into portal placement")
	var need_width := 2.0 * Portal.FIT_HALF_WIDTH
	var need_height := 2.0 * Portal.FIT_HALF_HEIGHT
	assert(size.x >= need_width, "the wide face is %f across, a portal needs %f" % [size.x, need_width])
	assert(size.z >= need_width, "the flank face is %f across, a portal needs %f" % [size.z, need_width])
	assert(size.y >= need_height, "the wall is %f tall, a portal needs %f" % [size.y, need_height])


func test_level_seats_every_portal_wall_on_a_rooftop() -> void:
	var level := LEVEL_SCENE.instantiate() as Node3D
	var rooftops := _rooftop_bounds(level)
	var problems := PackedStringArray()
	var placed := 0
	for child in level.get_children():
		if not String(child.name).begins_with("RooftopBulkhead"):
			continue
		placed += 1
		var block := child as Node3D
		var shape := block.get_node_or_null("BodyCollision") as CollisionShape3D
		var box_size := (shape.shape as BoxShape3D).size
		# The instance sits directly under the level root, so its own transform is
		# already world space.
		var world: AABB = block.transform * shape.transform * AABB(-box_size * 0.5, box_size)
		var block_rect := Rect2(world.position.x, world.position.z, world.size.x, world.size.z).grow(-0.01)
		var seated := false
		for roof in rooftops:
			if absf(world.position.y - float(roof["top"])) > 0.02:
				continue
			if (roof["rect"] as Rect2).encloses(block_rect):
				seated = true
				break
		if not seated:
			problems.append("%s at %s" % [block.name, block.transform.origin])
	level.free()
	assert(placed > 0, "the level should place portal walls")
	assert(problems.is_empty(),
		"portal walls must sit flush inside a rooftop, these do not: %s" % "; ".join(problems))


## Every box collider on the level keyed by the top of its collider, used to check
## the portal walls are seated on a roof deck rather than floating or overhanging.
func _rooftop_bounds(level: Node3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for child in level.get_children():
		if not child is StaticBody3D:
			continue
		var shape := child.get_node_or_null("Collision") as CollisionShape3D
		if shape == null or not shape.shape is BoxShape3D:
			continue
		var box_size := (shape.shape as BoxShape3D).size
		var world: AABB = child.transform * shape.transform * AABB(-box_size * 0.5, box_size)
		out.append({
			"name": String(child.name),
			"top": world.position.y + world.size.y,
			"rect": Rect2(world.position.x, world.position.z, world.size.x, world.size.z),
		})
	return out
