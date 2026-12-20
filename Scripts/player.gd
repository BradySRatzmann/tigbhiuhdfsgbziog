extends CharacterBody3D

@export var translation_speed: float = 5.0
@export var rotation_speed: float = 1.5
@export var jump_force: float = 10.0

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

func _physics_process(delta: float) -> void:
	# 1. Subtract gravity so it pulls downward
	if not is_on_floor():
		velocity.y -= gravity * delta
	if not is_on_floor() and position.y <=-10:
		position = Vector3(0,1,0)

	# 2. Rotate left / right
	if Input.is_action_pressed("Left"):
		rotate_y(rotation_speed * delta)
	elif Input.is_action_pressed("Right"):
		rotate_y(-rotation_speed * delta)

	# 3. Move forward / backward using velocity instead of position
	var move_dir := Vector3.ZERO
	if Input.is_action_pressed("Forward"):
		move_dir += global_transform.basis.z
	elif Input.is_action_pressed("Backward"):
		move_dir -= global_transform.basis.z

	velocity.x = move_dir.x * translation_speed
	velocity.z = move_dir.z * translation_speed

	# 4. Jump when on the floor (just_pressed prevents auto-bouncing while held)
	if Input.is_action_just_pressed("Jump") and is_on_floor():
		velocity.y = jump_force

	# 5. Apply velocity and update is_on_floor()
	move_and_slide()
