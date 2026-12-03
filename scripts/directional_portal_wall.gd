class_name DirectionalPortalWall
extends StaticBody3D
## The entire wall is a target. The marked face owns the opening and its outward normal.

@onready var opening: Marker3D = $Opening
