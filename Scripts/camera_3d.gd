extends Node3D

@export var mouse_sensitivity: float = 0.005
@export var stick_sensitivity: float = 2.5
@export var min_pitch_deg: float = -75.0
@export var max_pitch_deg: float = 45.0
@export var max_yaw_deg: float = 75.0 # Max degrees the camera can turn left or right
@export var return_speed: float = 3.0 # How fast the camera drifts back to center

@onready var spring_arm: SpringArm3D = $SpringArm3D

var mouse_delta: Vector2 = Vector2.ZERO
var default_yaw_rotation: Vector3
var default_pitch_rotation: Vector3
var yaw_offset: float = 0.0

func _ready() -> void:
	if not get_parent().is_multiplayer_authority():
		set_process(false)
		set_process_unhandled_input(false)
		return

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if get_parent() is CollisionObject3D:
		spring_arm.add_excluded_object(get_parent().get_rid())

	default_yaw_rotation = rotation
	default_pitch_rotation = spring_arm.rotation


func _unhandled_input(event: InputEvent) -> void:
	if not get_parent().is_multiplayer_authority():
		return
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_delta += event.relative

func _process(delta: float) -> void:
	if not get_parent().is_multiplayer_authority():
		return

	# Instant snap back to default view
	if Input.is_action_just_pressed("cam_snap"):
		yaw_offset = 0.0
		rotation = default_yaw_rotation
		spring_arm.rotation = default_pitch_rotation
		mouse_delta = Vector2.ZERO
		return

	var stick_input := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")
	var has_input := mouse_delta != Vector2.ZERO or stick_input != Vector2.ZERO

	if has_input:
		# Horizontal orbit (Yaw)
		yaw_offset -= mouse_delta.x * mouse_sensitivity
		yaw_offset -= stick_input.x * stick_sensitivity * delta
		yaw_offset = clamp(yaw_offset, deg_to_rad(-max_yaw_deg), deg_to_rad(max_yaw_deg))

		# Vertical orbit (Pitch)
		spring_arm.rotate_x(-mouse_delta.y * mouse_sensitivity)
		spring_arm.rotate_x(-stick_input.y * stick_sensitivity * delta)
		spring_arm.rotation.x = clamp(
			spring_arm.rotation.x,
			deg_to_rad(min_pitch_deg),
			deg_to_rad(max_pitch_deg)
		)
	else:
		# Smoothly drift back to default yaw and pitch when idle
		var weight := clampf(return_speed * delta, 0.0, 1.0)
		yaw_offset = lerp(yaw_offset, 0.0, weight)
		spring_arm.rotation.x = lerp_angle(spring_arm.rotation.x, default_pitch_rotation.x, weight)

	rotation.y = default_yaw_rotation.y + yaw_offset
	mouse_delta = Vector2.ZERO
