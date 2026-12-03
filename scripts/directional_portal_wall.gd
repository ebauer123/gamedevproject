class_name DirectionalPortalWall
extends StaticBody3D
## The entire wall is a target. The marked face owns the opening and its outward normal.

const AMBER := Color(0.99, 0.76, 0.39)

@onready var opening: Marker3D = $Opening
@onready var back_status: Label3D = $BackStatus
@onready var cues: Array[Label3D] = [back_status, $LeftArrow, $RightArrow, $LeftTop, $CenterTop, $RightTop]


func show_portal(portal: Portal) -> void:
	var color := AMBER
	back_status.text = "SHOOT FRAME"
	if portal != null:
		color = portal.resolved_field_color()
		back_status.text = "CYAN PLACED" if portal.end_color == Portal.EndColor.CYAN else "PURPLE PLACED"
	for cue in cues:
		cue.modulate = color
