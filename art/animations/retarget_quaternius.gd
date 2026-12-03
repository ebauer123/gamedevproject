extends SceneTree
# Bake the two CC0 Standard GLBs onto the runner. Run headless after importing the project.

const TURN := Basis(Vector3.UP, PI)
const LOCOMOTION_CLIPS := {
    &"idle": &"Idle_Loop", &"walk": &"Walk_Loop", &"run": &"Jog_Fwd_Loop",
    &"sprint": &"Sprint_Loop", &"roll": &"Roll",
}
const SLIDE_CLIPS := {&"slide": &"Slide_Start", &"slide_loop": &"Slide_Loop"}

func _initialize() -> void:
    run.call_deferred()

func read_glb(path: String) -> Node3D:
    var doc := GLTFDocument.new()
    var state := GLTFState.new()
    if doc.append_from_file(path, state) != OK:
        return null
    return doc.generate_scene(state) as Node3D

func rig_of(model: Node3D) -> Skeleton3D:
    return model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

func player_of(model: Node3D) -> AnimationPlayer:
    return model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer

func source_map(pack: int) -> Dictionary:
    var mapping := {}
    var first := pack == 1
    mapping["Hips"] = "DEF-hips" if first else "pelvis"
    mapping["Spine"] = "DEF-spine.001" if first else "spine_01"
    mapping["Chest"] = "DEF-spine.003" if first else "spine_03"
    mapping["Neck"] = "DEF-neck" if first else "neck_01"
    mapping["Head"] = "DEF-head" if first else "Head"
    var limbs := {
        "Collar": ["shoulder", "clavicle"], "UpperArm": ["upper_arm", "upperarm"],
        "Forearm": ["forearm", "lowerarm"], "Hand": ["hand", "hand"],
        "Thigh": ["thigh", "thigh"], "Shin": ["shin", "calf"],
        "Foot": ["foot", "foot"], "Toes": ["toe", "ball"],
    }
    var fingers := {"Index": "index", "Middle": "middle", "Ring": "ring", "Little": "pinky", "Thumb": "thumb"}
    for side: String in ["L", "R"]:
        for name: String in limbs:
            mapping[name + "." + side] = "DEF-%s.%s" % [limbs[name][0], side] if first \
                else "%s_%s" % [limbs[name][1], side.to_lower()]
        for name: String in fingers:
            for digit in [1, 2, 3]:
                var prefix := "DEF-" if name == "Thumb" else "DEF-f_"
                mapping["%s%d.%s" % [name, digit, side]] = "%s%s.%02d.%s" % [prefix, fingers[name], digit, side] if first \
                    else "%s_%02d_%s" % [fingers[name], digit, side.to_lower()]
    return mapping

func segment_child(name: String) -> String:
    var part := name.get_slice(".", 0)
    var side := name.get_slice(".", 1)
    var segments := {
        "UpperArm": "Forearm", "Forearm": "Hand", "Hand": "Middle1",
        "Thigh": "Shin", "Shin": "Foot", "Foot": "Toes",
    }
    if segments.has(part):
        return segments[part] + "." + side
    if part.length() > 1 and part[-1] in ["1", "2"]:
        return "%s%d.%s" % [part.left(-1), int(part[-1]) + 1, side]
    return ""

func baked_clip(source: Skeleton3D, source_player: AnimationPlayer, target: Skeleton3D, rig_path: NodePath,
        map: Dictionary, clip: StringName, seconds: float, clip_loop: bool) -> Animation:
    var animation := Animation.new()
    animation.resource_name = clip
    animation.length = seconds
    animation.loop_mode = Animation.LOOP_LINEAR if clip_loop else Animation.LOOP_NONE
    var joint_count := target.get_bone_count()
    var source_joints: Array[int] = []
    var offsets: Array[Basis] = []
    var tracks: Array[int] = []
    for joint in joint_count:
        var name := String(target.get_bone_name(joint))
        var source_joint := source.find_bone(map[name]) if map.has(name) else -1
        source_joints.append(source_joint)
        var track := animation.add_track(Animation.TYPE_ROTATION_3D)
        animation.track_set_path(track, NodePath("%s:%s" % [rig_path, name]))
        tracks.append(track)
        var base := target.get_bone_global_rest(joint).basis.orthonormalized()
        if source_joint == -1:
            offsets.append(base)
            continue
        # Align the reference limb segments before transferring the source's animated joint rotations.
        var source_rest := source.get_bone_global_rest(source_joint)
        var child_name := segment_child(name)
        if map.has(child_name):
            var from := target.get_bone_global_rest(target.find_bone(child_name)).origin - target.get_bone_global_rest(joint).origin
            var to := TURN * (source.get_bone_global_rest(source.find_bone(map[child_name])).origin - source_rest.origin)
            base = Basis(Quaternion(from.normalized(), to.normalized())) * base
        offsets.append((TURN * source_rest.basis.orthonormalized()).inverse() * base)

    var hips := target.find_bone(&"Hips")
    var source_hips := source_joints[hips]
    var target_hip_rest := target.get_bone_global_rest(hips).origin
    var source_hip_rest := source.get_bone_global_rest(source_hips).origin
    var height_scale := target_hip_rest.y / source_hip_rest.y
    var hips_track := animation.add_track(Animation.TYPE_POSITION_3D)
    animation.track_set_path(hips_track, NodePath("%s:Hips" % rig_path))
    source_player.play(clip, 0)
    var source_seconds := source_player.get_animation(clip).length
    var frame_count := int(ceil(source_seconds * 30.0))
    for frame in frame_count + 1:
        var phase := float(frame) / float(frame_count)
        source_player.seek(source_seconds * phase, true, true)
        var poses: Array[Transform3D] = []
        for joint in joint_count:
            var parent := target.get_bone_parent(joint)
            var parent_pose := poses[parent] if parent >= 0 else Transform3D.IDENTITY
            var local := target.get_bone_rest(joint)
            var source_joint := source_joints[joint]
            if source_joint >= 0:
                var source_pose := source.get_bone_global_pose(source_joint)
                var world_rotation := TURN * source_pose.basis.orthonormalized() * offsets[joint]
                local.basis = (parent_pose.basis.inverse() * world_rotation).orthonormalized()
                if joint == hips:
                    var displacement := TURN * (source_pose.origin - source_hip_rest) * height_scale
                    var target_position := target_hip_rest + displacement
                    if clip in [&"Slide_Start", &"Slide_Loop"]:
                        # The runner has a longer reach than the source. Keep its low pose clear of the roof.
                        target_position.y += 0.065 * (1.0 - smoothstep(0.12, 0.42, source_pose.origin.y))
                    local.origin = parent_pose.affine_inverse() * target_position
            poses.append(parent_pose * local)
            animation.rotation_track_insert_key(tracks[joint], phase * seconds, local.basis.get_rotation_quaternion())
            if joint == hips:
                animation.position_track_insert_key(hips_track, phase * seconds, local.origin)
    return animation

func run() -> void:
    var args := OS.get_cmdline_user_args()
    if args.size() != 3:
        push_error("Provide Library 1 GLB, Library 2 GLB and output AnimationLibrary path.")
        quit(1)
        return
    var target_model := (load("res://art/models/vector_runner.glb") as PackedScene).instantiate() as Node3D
    root.add_child(target_model)
    var target := rig_of(target_model)
    var player := player_of(target_model)
    var animation_root := player.get_node(player.root_node)
    var path := animation_root.get_path_to(target)
    var library := AnimationLibrary.new()
    for i in [0, 1]:
        var source_model := read_glb(args[i])
        if source_model == null:
            push_error("Cannot read " + args[i])
            quit(1)
            return
        root.add_child(source_model)
        var source := rig_of(source_model)
        var source_player := player_of(source_model)
        var clips := LOCOMOTION_CLIPS if i == 0 else SLIDE_CLIPS
        var mapping := source_map(i + 1)
        for bone: String in mapping.values():
            if source.find_bone(bone) == -1:
                push_error("Missing bone %s in %s" % [bone, args[i]])
                quit(1)
                return
        for name: StringName in clips:
            var clip: StringName = clips[name]
            if not source_player.has_animation(clip):
                push_error("Missing animation %s in %s" % [clip, args[i]])
                quit(1)
                return
            var duration := source_player.get_animation(clip).length
            if name == &"slide":
                duration = 0.26
            var loop := name not in [&"slide", &"roll"]
            var animation := baked_clip(source, source_player, target, path, mapping, clip, duration, loop)
            library.add_animation(name, animation)
            print("BAKED ", name, " from ", clip, " at ", duration, " seconds")
        source_model.free()
    var result := ResourceSaver.save(library, args[2], ResourceSaver.FLAG_COMPRESS)
    if result != OK:
        push_error("Cannot save " + args[2])
    quit(result)
