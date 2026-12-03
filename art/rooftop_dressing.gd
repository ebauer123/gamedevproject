extends Node3D
## Scene-only scenery at the edge of the existing roof collision shapes.

const PANEL_SHADER := preload("res://art/shaders/panel_finish.gdshader")
const PLANTER := preload("res://art/models/planter.glb")
const SERVICE_SPINE := preload("res://art/models/service_spine.glb")
const RELAY_TOWER := preload("res://art/models/relay_tower.glb")
const ROOFS := [
    [&"Rooftop1", "01", 2.86],
    [&"Rooftop2", "02", 5.0],
    [&"UpperDeck2", "03", 4.3],
    [&"Rooftop3", "04", 5.0],
    [&"HighDropLedge", "05", 3.75],
    [&"Rooftop4Low", "06", 5.0],
    [&"SummitRooftop", "07", 5.4],
]

var level: Node3D
var deck: ShaderMaterial
var skyline: Array[ShaderMaterial] = []
var graphite: StandardMaterial3D
var ceramic: StandardMaterial3D
var teal: StandardMaterial3D
var rose: StandardMaterial3D
var stenciled: StandardMaterial3D
var cold_light: StandardMaterial3D
var ice_light: StandardMaterial3D
var hot_light: StandardMaterial3D
var gate_metal: StandardMaterial3D
var night_tile: ShaderMaterial

func configure(world: Node3D) -> void:
    level = world
    deck = _panel(Color("#d9dfe3"), Color("#617481"), false)
    skyline = [
        _panel(Color("#b7bbba"), Color("#394e5c"), true, Vector2(2.30, 3.14)),
        _panel(Color("#939fa3"), Color("#304552"), true, Vector2(1.95, 3.30)),
        _panel(Color("#c0bdb3"), Color("#4a6472"), true, Vector2(2.68, 3.60)),
    ]
    graphite = _material(Color("#262f38"), 0.52)
    ceramic = _material(Color("#e2e7e9"), 0.48)
    teal = _material(Color("#22bbc7"), 0.43, 0.43)
    rose = _material(Color("#ad2a5a"), 0.46, 0.06)
    stenciled = _material(Color("#587783"), 0.67)
    cold_light = _material(Color("#20d6f8"), 0.31, 2.8)
    ice_light = _material(Color("#a2f5ff"), 0.33, 1.4)
    hot_light = _material(Color("#ff295e"), 0.31, 3.4)
    gate_metal = _material(Color("#343d4a"), 0.41)
    gate_metal.metallic = 0.45
    night_tile = _panel(Color("#697786"), Color("#253444"), false, Vector2(2.30, 2.05))
    night_tile.set_shader_parameter("tile_size", Vector2(0.91, 1.64))
    night_tile.set_shader_parameter("tile_roughness", 0.28)
    _light_rooftops()
    _build_skyline()
    _dress_decks()
    _launch_frame()
    _slide_lighting()
    _wallrun_gap()
    _boost_structure()
    _extraction_terminal()

func _panel(main_tone: Color, inset: Color, glass: bool, size := Vector2(2.5, 3.1)) -> ShaderMaterial:
    var mat := ShaderMaterial.new()
    mat.shader = PANEL_SHADER
    mat.set_shader_parameter("base_tone", main_tone)
    mat.set_shader_parameter("inset_tone", inset)
    mat.set_shader_parameter("glass_facade", glass)
    mat.set_shader_parameter("module_size", size)
    return mat

func _material(color: Color, roughness: float, emission := 0.0) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.roughness = roughness
    if emission > 0.0:
        mat.emission_enabled = true
        mat.emission = color
        mat.emission_energy_multiplier = emission
    return mat

func _light_rooftops() -> void:
    var sun := level.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
    if sun != null:
        sun.rotation_degrees = Vector3(-49.0, -54.0, 0.0)
        sun.light_color = Color("#fff4e8")
        sun.light_energy = 1.62
        sun.light_angular_distance = 0.48
        sun.directional_shadow_max_distance = 78.0
        sun.shadow_opacity = 0.82
    var world := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
    if world == null or world.environment == null:
        return
    var air := world.environment.duplicate() as Environment
    world.environment = air
    air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    air.ambient_light_color = Color("#c2dbf4")
    air.ambient_light_energy = 0.39
    air.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
    air.fog_enabled = true
    air.fog_light_color = Color("#a8c6e0")
    air.fog_density = 0.0045
    air.fog_sky_affect = 0.34
    air.glow_enabled = true
    air.glow_intensity = 0.54
    air.glow_hdr_threshold = 1.18
    air.ssao_enabled = true
    air.ssao_radius = 1.45
    air.ssao_intensity = 1.7
    air.tonemap_mode = Environment.TONE_MAPPER_AGX
    air.tonemap_exposure = 1.16
    if air.sky != null and air.sky.sky_material is ProceduralSkyMaterial:
        air.sky = air.sky.duplicate() as Sky
        air.sky.sky_material = air.sky.sky_material.duplicate()
        var sky := air.sky.sky_material as ProceduralSkyMaterial
        sky.sky_top_color = Color("#498bc2")
        sky.sky_horizon_color = Color("#cadde8")
        sky.ground_horizon_color = Color("#99adb9")

func _block(parent: Node3D, label_text: String, at: Vector3, size: Vector3, mat: Material,
        shadows := true) -> MeshInstance3D:
    var geometry := MeshInstance3D.new()
    var cube := BoxMesh.new()
    cube.size = size
    cube.material = mat
    geometry.mesh = cube
    geometry.name = label_text
    geometry.position = at
    if not shadows:
        geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(geometry, true)
    return geometry

func _instance(scene: PackedScene, parent: Node3D, label_text: String, at: Vector3, spin := 0.0) -> Node3D:
    var visual := scene.instantiate() as Node3D
    visual.name = label_text
    parent.add_child(visual, true)
    visual.position = at
    visual.rotation_degrees.y = spin
    return visual

func _build_skyline() -> void:
    var i := 0
    for node in level.get_children():
        if node is MeshInstance3D and String(node.name).begins_with("SkylineBldg"):
            node.set_surface_override_material(0, skyline[i % skyline.size()])
            i += 1
    var city := Node3D.new()
    city.name = "Skyline"
    add_child(city)
    var towers := [
        [Vector3(-29, -8, -20), Vector3(13.5, 36.0, 11.5), 0],
        [Vector3(28, -10, -27), Vector3(15.8, 39.0, 12.4), 1],
        [Vector3(-41, -10, -39), Vector3(11.8, 46.0, 16.8), 2],
        [Vector3(-21, -6, -56), Vector3(10.0, 43.0, 12.5), 1],
        [Vector3(43, -9, -40), Vector3(17.5, 46.0, 13.4), 0],
        [Vector3(38, -5, -81), Vector3(15.0, 39.0, 16.0), 2],
        [Vector3(18, -13, -92), Vector3(12.0, 32.0, 13.5), 1],
        [Vector3(-24, -12, -105), Vector3(13.0, 36.0, 17.0), 0],
        [Vector3(-48, -9, -129), Vector3(18.0, 42.0, 14.0), 1],
        [Vector3(36, -10, -159), Vector3(19.0, 49.0, 19.0), 1],
        [Vector3(-22, -12, -146), Vector3(14.0, 37.0, 13.6), 0],
        [Vector3(-5, -14, -157), Vector3(12.0, 39.0, 13.0), 2],
        [Vector3(11, -15, -146), Vector3(13.2, 35.0, 12.0), 1],
        [Vector3(24, -14, -177), Vector3(13.8, 43.0, 16.8), 0],
        [Vector3(-17, -3.5, 34), Vector3(13.5, 29.0, 15.0), 0],
        [Vector3(-4, -5, 45), Vector3(12.0, 33.0, 13.0), 2],
        [Vector3(12, -5, 41), Vector3(12.8, 38.5, 11.0), 1],
        [Vector3(26, -5, 54), Vector3(15.0, 28.0, 14.0), 0],
    ]
    for n in towers.size():
        var data: Array = towers[n]
        var center: Vector3 = data[0]
        var dims: Vector3 = data[1]
        var mat: ShaderMaterial = skyline[data[2]]
        _block(city, "Tower", center, dims, mat, false)
        _block(city, "Crown slab", center + Vector3(0, dims.y / 2.0 - 0.09, 0),
            Vector3(dims.x * 1.035, 0.44, dims.z * 1.031), ceramic, false)
        _block(city, "Top mechanical room", center + Vector3(dims.x * 0.14, dims.y * 0.5 + 1.06, -dims.z * 0.12),
            Vector3(dims.x * 0.56, 2.25, dims.z * 0.57), mat, false)
        if n % 3 == 0:
            _block(city, "Recessed equipment story", center + Vector3(0, dims.y * 0.23, 0),
                Vector3(dims.x * 1.016, 1.20, dims.z * 1.014), graphite, false)
    _instance(RELAY_TOWER, city, "Relay Tower East", Vector3(19.0, -12.4, -44.0), -14.0)
    _instance(RELAY_TOWER, city, "Relay Tower West", Vector3(-21.8, -17.0, -78.0), 16.0)
    _instance(RELAY_TOWER, city, "Northern Relay Tower", Vector3(9.2, -14.6, 29.0), 174.0)
    _instance(RELAY_TOWER, city, "South Relay Tower", Vector3(-12.6, -18.0, -170.0), 5.0)

func _dress_decks() -> void:
    for entry in ROOFS:
        var roof := level.get_node_or_null(NodePath(entry[0])) as Node3D
        if roof == null:
            continue
        var surface := roof.get_node_or_null("Mesh") as MeshInstance3D
        if surface == null or not surface.mesh is BoxMesh:
            continue
        var size: Vector3 = surface.mesh.size
        var height := size.y * 0.5
        var collision := roof.get_node_or_null("Collision") as CollisionShape3D
        if collision != null and collision.shape is BoxShape3D:
            var collision_top := collision.position.y + (collision.shape as BoxShape3D).size.y * 0.5
            if not is_equal_approx(surface.position.y + height, collision_top):
                var base := surface.position.y - height
                var facade := (surface.mesh as BoxMesh).duplicate() as BoxMesh
                facade.size.y = collision_top - base
                surface.mesh = facade
                surface.position.y = (collision_top + base) * 0.5
            height = collision_top
        surface.set_surface_override_material(0, deck)
        var exit_z := -size.z * 0.5 + 0.23
        var lane_edge := float(entry[2])
        _block(roof, "Landing fascia", Vector3(0, height - 0.29, exit_z - 0.21),
            Vector3(size.x - 0.10, 0.52, 0.09), graphite)
        if roof.name != &"Rooftop1":
            var approach_z := size.z * 0.5 + 0.026
            _block(roof, "Approach soffit", Vector3(0, height - 0.29, approach_z),
                Vector3(size.x - 0.18, 0.42, 0.057), ceramic, false)
            var ribbon_height := clampf(size.y * 0.15, 2.50, 4.80)
            for fraction in [-0.43, 0.40]:
                _block(roof, "Facade joint rib", Vector3(size.x * float(fraction),
                    height - ribbon_height * 0.5 - 0.53, approach_z),
                    Vector3(0.30, ribbon_height, 0.060), graphite, false)
            _block(roof, "Magenta facade marker", Vector3(size.x * 0.344, height - 1.39,
                approach_z + 0.01), Vector3(0.38, 1.92, 0.048), rose, false)
        var is_summit := roof.name == &"SummitRooftop"
        if not is_summit:
            _block(roof, "Launch edge inlay", Vector3(0, height + 0.012, exit_z),
                Vector3(size.x - 0.39, 0.018, 0.078), teal, false)
        var number_z := size.z * 0.5 - 1.65 if is_summit else exit_z + 0.95
        var number := _sign(roof, str(entry[1]), Vector3(-size.x * 0.335, height + 0.020, number_z),
            0.013, Color("#546775"))
        number.rotation_degrees.x = -90.0
        for side in [-1.0, 1.0]:
            var side_x := float(side)
            _block(roof, "Outer edge kerb", Vector3(side_x * (size.x * 0.5 - 0.09), height - 0.11, 0),
                Vector3(0.145, 0.21, size.z - 0.27), ceramic)
            _block(roof, "Flush course border", Vector3(side_x * lane_edge, height + 0.008, 0),
                Vector3(0.047, 0.012, size.z - 0.57), stenciled, false)
            if not is_summit:
                for place in [0.0, 1.0, 2.0]:
                    _block(roof, "Short route light", Vector3(side_x * lane_edge, height + 0.012,
                        exit_z + 0.86 + float(place) * 0.48), Vector3(0.083, 0.017, 0.29), teal, false)
        if is_summit:
            _mark_extraction(roof, height)
        else:
            for step in [0.0, 0.65, 1.30]:
                _chevron(roof, height + 0.015, exit_z + 1.30 + float(step), 0.85, teal)

    var launch := level.get_node_or_null("Rooftop1") as Node3D
    if launch != null:
        _facade_fixture(launch, PLANTER, -1, -3.75, 0.04, "West route planter")
        _facade_fixture(launch, PLANTER, 1, -3.75, 0.04, "East route planter")
        _facade_fixture(launch, SERVICE_SPINE, -1, -7.55, -1.26, "West service wall")
        _facade_fixture(launch, SERVICE_SPINE, 1, -7.55, -1.26, "East service wall")
    for decor in [
        [&"Rooftop2", PLANTER, -1, -0.25, -0.82, "Transfer terrace"],
        [&"UpperDeck2", SERVICE_SPINE, -1, -1.05, -2.18, "Upper landing service"],
        [&"Rooftop3", PLANTER, 1, 3.61, -0.82, "Rail terrace"],
        [&"Rooftop4Low", PLANTER, -1, 5.35, -0.82, "Lower terrace"],
        [&"SummitRooftop", PLANTER, 1, -3.42, -0.82, "Summit terrace"],
    ]:
        var target := level.get_node_or_null(NodePath(decor[0])) as Node3D
        if target != null:
            _facade_fixture(target, decor[1], decor[2], decor[3], decor[4], decor[5])

    for path in [&"ParapetL1", &"ParapetR1"]:
        var wall := level.get_node_or_null(NodePath(path)) as Node3D
        if wall != null:
            (wall.get_node("Mesh") as MeshInstance3D).set_surface_override_material(0, deck)
            _block(wall, "Graphite coping", Vector3(0, 0.538, 0), Vector3(0.399, 0.038, 17.98), graphite)
            for index in 7:
                _block(wall, "Coping light", Vector3(0, 0.565, -7.45 + index * 2.40),
                    Vector3(0.071, 0.014, 0.47), teal, false)
    var climb := level.get_node_or_null("TicTacWall") as Node3D
    if climb != null:
        (climb.get_node("Mesh") as MeshInstance3D).set_surface_override_material(0, deck)
        _block(climb, "Vault wall accent", Vector3(0, 0.96, 0.405), Vector3(11.94, 0.27, 0.013), rose)
        for x in [-3.3, 0.0, 3.3]:
            _sign(climb, "↑", Vector3(x, 0.54, 0.417), 0.018, Color("#af2d60"))

func _mark_extraction(roof: Node3D, height: float) -> void:
    var door := level.get_node_or_null("ExtractionDoor") as Node3D
    if door == null:
        return
    var door_at := roof.to_local(door.global_position)
    for side in [-1.0, 1.0]:
        var x := door_at.x + float(side) * 1.47
        _block(roof, "Extraction approach strip", Vector3(x, height + 0.012, door_at.z + 1.80),
            Vector3(0.055, 0.017, 3.78), cold_light, false)
    for offset in [1.46, 2.39, 3.32]:
        _chevron(roof, height + 0.015, door_at.z + float(offset), 1.26, ice_light)

func _launch_frame() -> void:
    var roof := level.get_node_or_null("Rooftop1") as Node3D
    if roof == null:
        return
    var frame := _set_piece(roof, "Launch architecture", Vector3(0, 10, 0))
    for side in [-1.0, 1.0]:
        var edge := float(side)
        for z in [3.35, -2.08, -8.9]:
            var foot := Vector3(edge * 7.78, -1.65, z)
            var crown := Vector3(edge * 8.42, 8.2, z - 1.23)
            _beam(frame, "Graphite structural core", foot, crown, Vector2(1.13, 1.02), graphite)
            _beam(frame, "Angled ceramic pier", foot + Vector3(-edge * 0.25, 0, 0.12),
                crown + Vector3(-edge * 0.25, 0, 0.12), Vector2(0.82, 0.79), ceramic)
            _beam(frame, "Pier light seam", foot.lerp(crown, 0.22) + Vector3(-edge * 0.49, 0, 0.47),
                foot.lerp(crown, 0.83) + Vector3(-edge * 0.49, 0, 0.47), Vector2(0.062, 0.041), ice_light, false)
        _block(frame, "Exterior eave", Vector3(edge * 6.93, 7.48, -2.51), Vector3(2.83, 0.36, 12.17), ceramic)
        _block(frame, "Eave reveal", Vector3(edge * 6.14, 7.267, -2.55), Vector3(0.42, 0.08, 11.9), graphite)
        _block(frame, "Eave light", Vector3(edge * 6.14, 7.219, -2.55), Vector3(0.08, 0.017, 11.72), ice_light, false)
    _arrow(frame, Vector3(0, 0.025, 3.03), 1.76, cold_light)
    _chevron(frame, 0.021, 1.6, 1.11, ice_light)
    _arrow(frame, Vector3(0, 0.024, -6.92), 0.91, ice_light)

func _slide_lighting() -> void:
    for path in [&"VentDuctSlide1", &"VentDuctSlide2"]:
        var gate := level.get_node_or_null(NodePath(path)) as Node3D
        if gate == null:
            continue
        _replace_finish(gate, {"Safety pink optics": hot_light, "Safety magenta": gate_metal,
            "Warm ceramic cladding": gate_metal, "Brushed aluminium": graphite})
        var duct := gate.get_node_or_null("DuctCollision") as CollisionShape3D
        if duct == null or not duct.shape is BoxShape3D:
            continue
        var half_size := (duct.shape as BoxShape3D).size * 0.5
        var throat := duct.position.y - half_size.y
        var frame := _set_piece(gate, "Slide gate optics", Vector3(duct.position.x, throat, duct.position.z))
        _block(frame, "Recessed lamp housing", Vector3(0, 0.149, half_size.z + 0.019),
            Vector3(half_size.x * 1.92, 0.238, 0.112), graphite)
        _block(frame, "Continuous warning lamp", Vector3(0, 0.145, half_size.z + 0.082),
            Vector3(half_size.x * 1.86, 0.074, 0.019), hot_light, false)
        for x in [-1.84, 0.0, 1.84]:
            _spill(frame, Vector3(x, 0.154, half_size.z + 0.13), Vector3(x, -0.97, 1.48),
                Color("#ff2659"), 1.9, 2.7, 61.0)
        _block(gate, "Approach deck inset", Vector3(0, 0.007, 1.47), Vector3(5.0, 0.010, 2.54), night_tile, false)
        for x in [-1.88, 1.88]:
            _block(gate, "Clearance guide", Vector3(x, 0.016, 1.48), Vector3(0.052, 0.018, 2.47), rose, false)

func _wallrun_gap() -> void:
    var wall := level.get_node_or_null("WallrunPanelRight") as Node3D
    if wall == null:
        return
    _replace_finish(wall, {"Safety pink optics": cold_light, "Safety magenta": gate_metal,
        "Warm ceramic cladding": ceramic, "Tread rubber": night_tile})
    var collision := wall.get_node_or_null("CollisionShape3D") as CollisionShape3D
    if collision == null or not collision.shape is BoxShape3D:
        return
    var half_size := (collision.shape as BoxShape3D).size * 0.5
    var x := collision.position.x - half_size.x - 0.018
    var length := half_size.z * 2.0
    for y in [0.53, 2.02, 3.79]:
        _block(wall, "Wall-run light track", Vector3(x, y, 0), Vector3(0.040, 0.061, length - 0.24), cold_light, false)
    for z in [-4.75, -2.38, 0.0, 2.38, 4.75]:
        _block(wall, "Backed porcelain segment", Vector3(x + 0.024, 2.25, z),
            Vector3(0.039, 1.39, 2.20), ceramic)
    for z in [-5.25, 0.0, 5.25]:
        _beam(wall, "Gap support strut", Vector3(2.95, -0.53, z), Vector3(0.26, 4.95, z),
            Vector2(0.72, 0.67), ceramic)
    _block(wall, "Support spine", Vector3(2.92, -0.54, 0), Vector3(0.72, 0.64, length), graphite)
    for z in [-4.88, 3.34]:
        _block(wall, "High façade wings", Vector3(4.66, 2.0, z), Vector3(2.59, 14.0, 2.36), deck)

func _boost_structure() -> void:
    var pad := level.get_node_or_null("SpringboardFinal") as Node3D
    var roof := level.get_node_or_null("Rooftop4Low") as Node3D
    if pad == null or roof == null:
        return
    var lane := _set_piece(roof, "Accelerator lane", roof.to_local(pad.global_position))
    var fascia := _panel(Color("#a1b3c1"), Color("#3c5366"), false, Vector2(2.0, 1.6))
    _block(lane, "Runway tile insert", Vector3(0, 0.008, 5.37), Vector3(2.68, 0.012, 9.05), night_tile, false)
    for side in [-1.0, 1.0]:
        var x := float(side) * 1.26
        _block(lane, "Runway light recess", Vector3(x, 0.017, 5.37), Vector3(0.22, 0.014, 9.05), graphite, false)
        _block(lane, "Runway strip", Vector3(x, 0.026, 5.37), Vector3(0.067, 0.015, 8.92), cold_light, false)
    for z in [1.32, 2.54, 3.83, 5.12, 6.42, 7.72, 9.0]:
        _chevron(lane, 0.029, z, 1.14, ice_light)
    var shape := roof.get_node_or_null("Collision") as CollisionShape3D
    if shape == null or not shape.shape is BoxShape3D:
        return
    var edge := (shape.shape as BoxShape3D).size.x * 0.5
    var lane_x := lane.position.x
    for z in [0.12, 4.67, 9.74]:
        for side in [-1.0, 1.0]:
            var x := float(side) * (edge + 0.79) + shape.position.x - lane_x
            _beam(lane, "External canopy pier", Vector3(x, -1.98, z),
                Vector3(x + side * 0.37, 5.08, z), Vector2(0.90, 0.80), ceramic)
        _beam(lane, "Canopy crossmember", Vector3(-edge - 1.16 - lane_x, 4.93, z),
            Vector3(edge + 1.16 - lane_x, 4.93, z), Vector2(0.53, 0.52), ceramic)
    _block(lane, "Acoustic canopy", Vector3(0, 5.13, 4.71), Vector3(7.5, 0.36, 10.44), fascia)
    for x in [-3.51, 0.0, 3.51]:
        _block(lane, "Overhead graphite channel", Vector3(x, 4.846, 4.71),
            Vector3(0.29, 0.21, 10.41), graphite)
        _block(lane, "Overhead channel light", Vector3(x, 4.732, 4.71),
            Vector3(0.083, 0.027, 10.27), ice_light, false)
    for z in [3.0, 6.7, 9.04]:
        _spill(lane, Vector3(0, 4.68, z), Vector3(0, 0, z - 0.27), Color("#53c8ff"), 3.5, 6.25, 49.0)

func _extraction_terminal() -> void:
    var exit := level.get_node_or_null("ExtractionDoor") as Node3D
    if exit == null:
        return
    var terminal := _set_piece(exit, "Extraction terminal", Vector3.ZERO)
    _block(terminal, "Terminal backplate", Vector3(0, 2.0, -0.51), Vector3(2.33, 4.0, 0.55), graphite)
    _block(terminal, "Elevator tower", Vector3(0, 1.38, -6.59), Vector3(8.56, 13.97, 2.97), deck)
    _block(terminal, "Glazed tower reveal", Vector3(0, 5.51, -5.06), Vector3(4.42, 5.32, 0.18), gate_metal)
    _block(terminal, "Terminal cantilever", Vector3(0, 4.44, -2.79), Vector3(5.3, 0.57, 5.48), ceramic)
    _block(terminal, "Cantilever undertray", Vector3(0, 4.099, -2.21), Vector3(4.43, 0.16, 4.24), graphite)
    for side in [-1.0, 1.0]:
        var x := float(side)
        _beam(terminal, "Vector terminal emblem", Vector3(x * 0.89, 6.74, -4.944),
            Vector3(0, 7.62, -4.944), Vector2(0.25, 0.09), ceramic, false)
        _beam(terminal, "Raked extraction pier", Vector3(x * 3.71, -1.45, -5.67),
            Vector3(x * 2.97, 8.82, -5.67), Vector2(1.05, 1.28), ceramic)
        _beam(terminal, "Extraction vertical lamp", Vector3(x * 2.79, 3.27, -4.96),
            Vector3(x * 2.47, 7.96, -4.96), Vector2(0.124, 0.084), cold_light, false)
        _block(terminal, "Elevator canopy light", Vector3(x * 1.53, 4.006, -2.13),
            Vector3(0.093, 0.027, 3.96), ice_light, false)
        _block(terminal, "Terminal planter support", Vector3(x * 4.62, 0.05, -5.71),
            Vector3(2.43, 0.24, 1.24), graphite)
        _instance(PLANTER, terminal, "Terminal planter", Vector3(x * 4.64, 0.17, -5.71))
    _spill(terminal, Vector3(0, 4.01, 0), Vector3(0, 1.30, 0.36), Color("#6defff"), 2.7, 5.8, 55.0)
    _replace_finish(exit, {"Active turquoise optics": cold_light})

func _set_piece(parent: Node3D, title: String, at: Vector3) -> Node3D:
    var piece := Node3D.new()
    piece.name = title
    piece.position = at
    parent.add_child(piece)
    return piece

func _replace_finish(prop: Node3D, finishes: Dictionary) -> void:
    var model := prop.get_node_or_null("ArtModel")
    if model == null:
        return
    for child in model.find_children("*", "MeshInstance3D", true, false):
        var part := child as MeshInstance3D
        for surface in part.mesh.get_surface_count():
            var material := part.mesh.surface_get_material(surface)
            if material != null and finishes.has(material.resource_name):
                part.set_surface_override_material(surface, finishes[material.resource_name])

func _beam(parent: Node3D, title: String, from: Vector3, to: Vector3, cross: Vector2,
        finish: Material, shadow := true) -> void:
    var beam := _block(parent, title, (from + to) * 0.5,
        Vector3(cross.x, cross.y, from.distance_to(to)), finish, shadow)
    var direction := to - from
    var up := Vector3.FORWARD if absf(direction.normalized().dot(Vector3.UP)) > 0.94 else Vector3.UP
    beam.basis = Basis.looking_at(direction, up)

func _spill(parent: Node3D, at: Vector3, aim: Vector3, color: Color, energy: float, reach: float, cone: float) -> void:
    var lamp := SpotLight3D.new()
    lamp.light_color = color
    lamp.light_energy = energy
    lamp.spot_range = reach
    lamp.spot_angle = cone
    lamp.position = at
    var direction := aim - at
    lamp.basis = Basis.looking_at(direction, Vector3.FORWARD)
    parent.add_child(lamp)

func _arrow(parent: Node3D, at: Vector3, size: float, finish: Material) -> void:
    var blade := SurfaceTool.new()
    blade.begin(Mesh.PRIMITIVE_TRIANGLES)
    var points := [Vector2(-0.14, 0.56), Vector2(0.14, 0.56), Vector2(-0.14, -0.10),
        Vector2(0.14, -0.10), Vector2(-0.32, -0.10), Vector2(0.32, -0.10), Vector2(0, -0.58)]
    for index in [0, 2, 1, 1, 2, 3, 4, 6, 5]:
        var point: Vector2 = points[index]
        blade.set_normal(Vector3.UP)
        blade.add_vertex(Vector3(point.x, 0, point.y) * size)
    var mark := MeshInstance3D.new()
    mark.name = "Launch arrow"
    mark.mesh = blade.commit()
    mark.material_override = finish
    mark.position = at
    mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(mark, true)

func _facade_fixture(roof: Node3D, model: PackedScene, side: int, z: float, drop: float, group_name: String) -> void:
    var surface := roof.get_node_or_null("Mesh") as MeshInstance3D
    if surface == null or not surface.mesh is BoxMesh:
        return
    var size := (surface.mesh as BoxMesh).size
    var edge := size.x * 0.5
    var position_on_wall := Vector3(side * (edge + 0.62), surface.position.y + size.y * 0.5 + drop, z)
    _instance(model, roof, group_name, position_on_wall, 90.0 * side)
    _block(roof, group_name + " shelf", position_on_wall - Vector3.UP * 0.11, Vector3(1.34, 0.22, 2.55), graphite)
    for tab in [-0.78, 0.78]:
        var bracket := _block(roof, "Facade bracket", position_on_wall + Vector3(-side * 0.26, -0.48, tab),
            Vector3(1.12, 0.20, 0.25), ceramic)
        bracket.rotation_degrees.z = 42.0 * side

func _chevron(roof: Node3D, y: float, z: float, width: float, mat: Material) -> void:
    for side in [-1.0, 1.0]:
        var sign_x := float(side)
        var piece := _block(roof, "Route chevron", Vector3(sign_x * width * 0.18, y, z),
            Vector3(width * 0.48, 0.012, width * 0.070), mat, false)
        piece.rotation_degrees.y = -41.0 * sign_x

func _sign(parent: Node3D, caption: String, at: Vector3, type_scale: float, ink: Color) -> Label3D:
    var plate := Label3D.new()
    plate.text = caption
    plate.font_size = 58
    plate.pixel_size = type_scale
    plate.modulate = ink
    plate.outline_size = 0
    plate.shaded = true
    plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    plate.position = at
    parent.add_child(plate)
    return plate
