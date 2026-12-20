extends CharacterBody3D

@export var jump_force: float = 10.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var start_y: float
var vertical_speed: float = 0.0
var is_jumping: bool = false

func _ready() -> void:
	start_y = position.y

	# Disable local input/physics on remote players' riders
	if get_parent() and not get_parent().is_multiplayer_authority():
		set_physics_process(false)

func _physics_process(delta: float) -> void:
	if (Input.is_action_just_pressed("left_dodge") or Input.is_action_just_pressed("right_dodge")) and not is_jumping:
		vertical_speed = jump_force
		is_jumping = true

	if is_jumping:
		vertical_speed -= gravity * delta
		position.y += vertical_speed * delta

		if position.y <= start_y:
			position.y = start_y
			vertical_speed = 0.0
			is_jumping = false
