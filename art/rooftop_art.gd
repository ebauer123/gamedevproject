extends Node3D
## Art overlay for the prototype's main scene. Existing gameplay nodes own all collision and triggers.

const RUNNER_VISUALS := preload("res://art/runner_visuals.gd")
const FX := preload("res://art/vector_fx.gd")
const FLOW_METER := preload("res://art/vector_hud.gd")
const DRESSING := preload("res://art/rooftop_dressing.gd")
const PORTAL_SHADER := preload("res://art/shaders/portal_field.gdshader")
const PORTAL_CYAN := preload("res://art/models/portal_cyan.glb")
const PORTAL_MAGENTA := preload("res://art/models/portal_magenta.glb")
const PORTAL_WALL := preload("res://art/models/portal_mount.glb")
const GUARD := preload("res://art/models/korsa_interceptor.glb")
const VAULT_UNIT := preload("res://art/models/vault_unit.glb")
const SPRINGBOARD := preload("res://art/models/springboard.glb")
const SLIDE_GATE := preload("res://art/models/slide_gate.glb")
const WALL_RUN := preload("res://art/models/wallrun_surface.glb")
const BALANCE_RAIL := preload("res://art/models/balance_rail.glb")
const CHECKPOINT := preload("res://art/models/checkpoint_base.glb")
const BAG := preload("res://art/models/runner_bag.glb")
const EXTRACTION := preload("res://art/models/extraction_door.glb")
const BOOST_LANE := preload("res://art/models/boost_lane.glb")
const JUMP_PAD := preload("res://art/models/jump_pad.glb")

const GUARD_DEMOS := [&"enemy_patrol", &"enemy_chase", &"enemy_aim",
    &"enemy_fire", &"enemy_hit", &"enemy_defeat", &"enemy_idle"]

@export var review_helpers := false
var level: Node3D
var player: CharacterBody3D
var runner: RUNNER_VISUALS
var effects: FX
var flow_meter: FLOW_METER
var runner_view_button: Button
var crosshair: Control
var guard: Node3D
var guard_pose: AnimationPlayer
var guard_demo_index := -1
var sign_back: StandardMaterial3D
var prior_player_state: int = 0
var fx_triggered_nodes: Dictionary = {}

func _ready() -> void:
    _install.call_deferred()

func _install() -> void:
    level = get_parent() as Node3D
    player = level.get_node_or_null("Player") as CharacterBody3D
    if player == null:
        return
    effects = FX.new()
    effects.name = "VectorEffects"
    add_child(effects)
    runner = RUNNER_VISUALS.new()
    runner.name = "RunnerVisuals"
    player.add_child(runner)
    runner.configure(player, player.get_node("Head/Camera3D") as Camera3D, effects)
    sign_back = _solid(Color("#202936"))
    var dressing := DRESSING.new()
    dressing.name = "Architecture"
    add_child(dressing)
    _replace_props()
    dressing.configure(level)
    _style_hud()
    if review_helpers:
        _add_portal_and_guard_stations()

func _process(delta: float) -> void:
    if not is_instance_valid(runner):
        return
    runner.update_art(delta)
    var current_player_state: int = int(player.get("current_state"))
    if current_player_state == RUNNER_VISUALS.Movement.HARD_LANDING and prior_player_state != RUNNER_VISUALS.Movement.HARD_LANDING:
        effects.pulse(player.global_position + Vector3.UP * 0.04, Vector3.UP, Color("#ff3b5c"), 1.2)
    prior_player_state = current_player_state
    if is_instance_valid(crosshair):
        crosshair.visible = runner.first_person_active
    if is_instance_valid(flow_meter):
        flow_meter.set_values(Vector2(player.velocity.x, player.velocity.z).length(),
            float(player.get("momentum")))

func _unhandled_key_input(event: InputEvent) -> void:
    if not review_helpers or not is_instance_valid(runner):
        return
    var key := event as InputEventKey
    if key == null or not key.pressed or key.echo:
        return
    match key.physical_keycode:
        KEY_F:
            runner.play_cast_preview()
        KEY_V:
            runner.toggle_review_camera()
            _sync_runner_view_button()
        KEY_G:
            _advance_guard_pose()

func _solid(color: Color, emits: bool = false) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.roughness = 0.68
    if emits:
        mat.emission_enabled = true
        mat.emission = color
        mat.emission_energy_multiplier = 0.58
    return mat

func _place(prefab: PackedScene, parent: Node3D, label_text: StringName, at: Vector3 = Vector3.ZERO) -> Node3D:
    var instance := prefab.instantiate() as Node3D
    instance.name = label_text
    parent.add_child(instance)
    instance.position = at
    return instance

func _box(parent: Node3D, label_text: String, at: Vector3, dimensions: Vector3, mat: Material) -> MeshInstance3D:
    var obj := MeshInstance3D.new()
    var cube := BoxMesh.new()
    cube.size = dimensions
    cube.material = mat
    obj.mesh = cube
    obj.name = label_text
    obj.position = at
    parent.add_child(obj, true)
    return obj

func _label(parent: Node3D, copy: String, at: Vector3, pixel_scale: float, light: Color = Color("#effbff")) -> Label3D:
    var text_node := Label3D.new()
    text_node.text = copy
    text_node.modulate = light
    text_node.outline_modulate = Color("#111927")
    text_node.outline_size = 4
    text_node.font_size = 58
    text_node.pixel_size = pixel_scale
    text_node.position = at
    text_node.no_depth_test = false
    text_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(text_node)
    return text_node

func _replace(parent: Node3D, art_scene: PackedScene, previous_meshes: Array[StringName]) -> void:
    for node_name in previous_meshes:
        var item := parent.get_node_or_null(NodePath(node_name)) as GeometryInstance3D
        if item != null:
            item.visible = false
    _place(art_scene, parent, &"ArtModel")

func _replace_props() -> void:
    for node in level.get_children():
        if not node is Node3D:
            continue
        var name_text: String = node.name
        if name_text == "ACUnitVault":
            _replace(node, VAULT_UNIT, [&"BodyMesh", &"PadMesh"])
        elif name_text.begins_with("Springboard"):
            _replace(node, SPRINGBOARD, [&"BodyMesh", &"PadMesh"])
            var trigger := node.get_node_or_null("TriggerArea") as Area3D
            if trigger != null:
                trigger.body_entered.connect(_on_pad_fx.bind(node, Vector3(0, 1.15, 0), Color("#32efff"), 1.15))
        elif name_text.begins_with("BoostPad"):
            _replace(node, BOOST_LANE, [&"BaseMesh", &"ChevronMesh"])
            if node is Area3D:
                (node as Area3D).body_entered.connect(_on_pad_fx.bind(node, Vector3(0, 0.2, 0), Color("#32efff"), 1.25))
        elif name_text.begins_with("JumpPad"):
            _replace(node, JUMP_PAD, [&"BaseMesh", &"PadMesh"])
            if node is Area3D:
                (node as Area3D).body_entered.connect(_on_pad_fx.bind(node, Vector3(0, 0.25, 0), Color("#ffc933"), 1.25))
        elif name_text.begins_with("VentDuctSlide"):
            _replace(node, SLIDE_GATE, [&"DuctMesh", &"StripeMesh", &"LeftPillarMesh", &"RightPillarMesh"])
            _label(node, "SLIDE", Vector3(0, 1.83, 0.667), 0.0045)
        elif name_text == "WallrunPanelRight":
            _replace(node, WALL_RUN, [&"FrameMesh", &"PanelMesh"])
        elif name_text == "BalancePipe1":
            _replace(node, BALANCE_RAIL, [&"PipeMesh", &"MountStart", &"MountEnd"])
        elif name_text.begins_with("Bag"):
            _replace(node, BAG, [&"MeshInstance3D"])
            if node is Area3D:
                (node as Area3D).body_entered.connect(_on_once_fx.bind(node, Color("#ffc933"), 0.75, true))
        elif name_text.begins_with("Checkpoint"):
            _replace(node, CHECKPOINT, [&"BaseMesh"])
            var indicator := node.get_node_or_null("IndicatorMesh") as MeshInstance3D
            if indicator != null:
                var beacon := PrismMesh.new()
                beacon.size = Vector3(0.42, 0.55, 0.42)
                indicator.mesh = beacon
            if node is Area3D:
                (node as Area3D).body_entered.connect(_on_once_fx.bind(node, Color("#32efff"), 1.45, false))
        elif name_text == "ExtractionDoor":
            _replace(node, EXTRACTION, [&"FrameMesh", &"DoorMesh", &"ExitSign"])
            _label(node, "EXTRACTION", Vector3(0, 2.98, 0.332), 0.0037)
            if node is Area3D:
                (node as Area3D).body_entered.connect(_on_once_fx.bind(node, Color("#52ebf9"), 1.6, true))

func _style_hud() -> void:
    var hud := level.get_node_or_null("HUD")
    if hud == null:
        return
    for label_node in hud.find_children("*", "Label", true, false):
        var display := label_node as Label
        if display.label_settings != null:
            display.label_settings = display.label_settings.duplicate() as LabelSettings
        else:
            display.label_settings = LabelSettings.new()
        var settings := display.label_settings
        settings.font_color = Color("#edfaff")
        settings.outline_color = Color("#141c25")
        settings.outline_size = 3
        settings.shadow_size = 1
        settings.shadow_offset = Vector2(0.0, 2.0)
        settings.shadow_color = Color("#121924")
        if display.name == &"SpeedLabel":
            display.hide()
        if display.name == &"HelpLabel":
            settings.font_size = 12
            display.text = "WASD Move   Shift Sprint   Space Jump   Ctrl Slide / Roll   LMB Portal   R Restart"
            if review_helpers:
                display.text += "\nF Cast FX   V Full body   G Guard animation"
        if display.name == &"Title":
            settings.font_color = Color("#52ebf9")
    for panel_name in [&"PausePanel", &"VictoryPanel"]:
        var panel := hud.get_node_or_null(NodePath(panel_name)) as PanelContainer
        if panel == null:
            continue
        var panel_theme := StyleBoxFlat.new()
        panel_theme.bg_color = Color("#1b2835ef")
        panel_theme.border_color = Color("#39cbd9")
        panel_theme.set_border_width_all(1)
        panel_theme.border_width_top = 4
        panel_theme.set_corner_radius_all(6)
        panel_theme.content_margin_left = 34
        panel_theme.content_margin_right = 34
        panel_theme.content_margin_top = 24
        panel_theme.content_margin_bottom = 24
        panel.add_theme_stylebox_override("panel", panel_theme)
        if panel_name == &"PausePanel":
            _position_pause_panel(panel)
    var bottom := hud.get_node_or_null("BottomBar/VBox") as VBoxContainer
    if bottom != null:
        flow_meter = FLOW_METER.new()
        flow_meter.name = "VectorFlowMeter"
        bottom.add_child(flow_meter)
        bottom.move_child(flow_meter, 0)
    crosshair = hud.get_node_or_null("Crosshair") as Control
    var center_dot := hud.get_node_or_null("Crosshair/RunnerDot") as ColorRect
    if center_dot != null:
        center_dot.color = Color("#e3fdff")

func _position_pause_panel(panel: PanelContainer) -> void:
    panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
    panel.offset_left = -294.0
    panel.offset_right = -30.0
    panel.offset_top = -126.0
    panel.offset_bottom = 126.0
    panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    panel.grow_vertical = Control.GROW_DIRECTION_BOTH
    if review_helpers:
        runner_view_button = Button.new()
        runner_view_button.name = "RunnerViewButton"
        runner_view_button.custom_minimum_size = Vector2(165.0, 36.0)
        runner_view_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
        runner_view_button.pressed.connect(_toggle_runner_inspection)
        panel.visibility_changed.connect(_leave_pause_inspection.bind(panel))
        var menu := panel.get_node("VBox") as VBoxContainer
        menu.add_child(runner_view_button)
        menu.move_child(runner_view_button, 2)
        _sync_runner_view_button()

func _toggle_runner_inspection() -> void:
    runner.toggle_review_camera(true)
    _sync_runner_view_button()

func _leave_pause_inspection(panel: PanelContainer) -> void:
    if not panel.visible and is_instance_valid(runner) and runner.inspect_from_front:
        runner.toggle_review_camera(true)
        _sync_runner_view_button()

func _sync_runner_view_button() -> void:
    var inspecting := runner.full_body_view and runner.inspect_from_front
    if is_instance_valid(runner_view_button):
        runner_view_button.text = "FIRST-PERSON VIEW" if inspecting else "VIEW RUNNER"
    var hud := level.get_node_or_null("HUD")
    if hud != null:
        (hud.get_node("TopBar") as Control).visible = not inspecting
        (hud.get_node("BottomBar") as Control).visible = not inspecting
        (hud.get_node("Crosshair") as Control).visible = runner.first_person_active

func _add_portal_and_guard_stations() -> void:
    var launch := level.get_node_or_null("Rooftop1") as Node3D
    if launch == null:
        return
    var roof_collision := launch.get_node_or_null("Collision") as CollisionShape3D
    if roof_collision == null or not roof_collision.shape is BoxShape3D:
        return
    var roof_half := (roof_collision.shape as BoxShape3D).size * 0.5
    var podium_y := roof_half.y - 0.24
    for item in [
        [PORTAL_CYAN, "PortalSurfaceCyan", -1, Color("#34dbff"), 0.0],
        [PORTAL_MAGENTA, "PortalSurfaceMagenta", 1, Color("#ff43b4"), 1.25],
    ]:
        var side := float(item[2])
        var station_y := podium_y + (1.26 if side > 0.0 else 0.0)
        var pos := Vector3(side * (roof_half.x + 1.44), station_y, -roof_half.z + 2.63)
        var station := _place(PORTAL_WALL, launch, &"PortalDisplay", pos)
        station.rotation_degrees.y = -side * 30.0
        _box(launch, "Portal service ledge", Vector3(side * (roof_half.x + 1.30), station_y - 0.14, pos.z),
            Vector3(2.70, 0.28, 2.16), sign_back)
        for tab in [-0.69, 0.69]:
            var support := _box(launch, "Portal ledge bracket", Vector3(side * (roof_half.x + 0.92),
                station_y - 0.66, pos.z + float(tab)), Vector3(2.28, 0.23, 0.27), sign_back)
            support.rotation_degrees.z = side * 37.0
        var view := _place(item[0], station, &"PortalVisual", Vector3(0, 1.40, 0.202))
        var surface := view.find_child(item[1], true, false) as MeshInstance3D
        var field := ShaderMaterial.new()
        field.shader = PORTAL_SHADER
        field.set_shader_parameter("field_color", item[3])
        field.set_shader_parameter("phase_offset", item[4])
        surface.material_override = field
        if side < 0.0:
            var board := _box(station, "Roof identification", Vector3(0, 3.14, 0.048),
                Vector3(2.28, 0.28, 0.10), sign_back)
            _label(board, "VECTOR  /  RELAY", Vector3(0, 0.0, 0.056), 0.0036, Color("#d3fcff"))
    var guard_at := Vector3(roof_half.x + 1.21, podium_y, -1.94)
    _box(launch, "Guard maintenance perch", Vector3(roof_half.x + 1.01, podium_y - 0.12, guard_at.z),
        Vector3(2.08, 0.24, 2.48), sign_back)
    for tab in [-0.76, 0.76]:
        var support := _box(launch, "Perch bracket", Vector3(roof_half.x + 0.72, podium_y - 0.54,
            guard_at.z + float(tab)), Vector3(1.78, 0.19, 0.26), sign_back)
        support.rotation_degrees.z = 35.0
    guard = _place(GUARD, launch, &"KorsaReview", guard_at)
    guard.rotation_degrees.y = 139.0
    guard_pose = guard.find_child("AnimationPlayer", true, false) as AnimationPlayer
    for clip in [&"enemy_idle", &"enemy_patrol", &"enemy_chase", &"enemy_aim"]:
        guard_pose.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
    guard_pose.play(&"enemy_idle")

func _advance_guard_pose() -> void:
    if not is_instance_valid(guard_pose):
        return
    guard_demo_index = (guard_demo_index + 1) % GUARD_DEMOS.size()
    var clip: StringName = GUARD_DEMOS[guard_demo_index]
    guard_pose.play(clip, 0.11)
    if clip in [&"enemy_fire", &"enemy_hit", &"enemy_defeat"]:
        var local_origin := Vector3(0, 1.28, -0.24)
        effects.burst(guard.to_global(local_origin), -guard.global_basis.z, Color("#ff692e"))
        effects.pulse(guard.global_position + Vector3.UP * 0.02, Vector3.UP, Color("#ff884d"), 0.58)

func _on_pad_fx(body: Node3D, pad: Node3D, local_offset: Vector3, tint: Color, radius: float) -> void:
    if body == player and is_instance_valid(effects):
        effects.pulse(pad.to_global(local_offset), Vector3.UP, tint, radius)

func _on_once_fx(body: Node3D, target: Node3D, tint: Color, radius: float, with_burst: bool) -> void:
    if body != player or not is_instance_valid(effects):
        return
    var id := target.get_instance_id()
    if fx_triggered_nodes.has(id):
        return
    fx_triggered_nodes[id] = true
    var origin := target.global_position + Vector3.UP * 0.15
    effects.pulse(origin, Vector3.UP, tint, radius)
    if with_burst:
        effects.burst(origin, Vector3.UP, tint)
