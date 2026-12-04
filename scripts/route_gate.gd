extends StaticBody3D

@export var required_checkpoints: Array[NodePath] = []

@onready var panel: MeshInstance3D = $Mesh
@onready var status: Label3D = $Status
@onready var collision: CollisionShape3D = $Collision

var opened := false

func _ready() -> void:
	for checkpoint_path in required_checkpoints:
		var checkpoint := get_node(checkpoint_path) as Area3D
		checkpoint.body_entered.connect(_on_checkpoint_entered)

func _on_checkpoint_entered(body: Node3D) -> void:
	if not opened and body is CharacterBody3D:
		_open_if_ready.call_deferred()

func _open_if_ready() -> void:
	if opened:
		return
	for checkpoint_path in required_checkpoints:
		if not get_node(checkpoint_path).is_active:
			return

	opened = true
	status.text = "OPEN"
	var lift := create_tween().set_parallel()
	lift.tween_property(panel, "position:y", 6.2, 0.55).set_trans(Tween.TRANS_CUBIC)
	lift.tween_property(status, "position:y", status.position.y + 6.2, 0.55)
	lift.chain().tween_callback(collision.set_deferred.bind("disabled", true))
