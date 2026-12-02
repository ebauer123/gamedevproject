extends Node3D

# Parkour Level Master Script
# Initializes level metrics, counts checkpoints and collectibles, and manages world setup.

func _ready() -> void:
	var gm = get_node_or_null("/root/GameManager")
	if gm:
		gm.reset_state()
		gm.total_checkpoints = get_tree().get_node_count_in_group("checkpoints")
		gm.total_coins = get_tree().get_node_count_in_group("collectibles")
