extends Node3D

@export var mouse_sensitivity: float = 0.005
@export var stick_sensitivity: float = 2.5
@export var min_pitch_deg: float = -75.0
@export var max_pitch_deg: float = 45.0

@onready var spring_arm: SpringArm3D = $SpringArm3D

var mouse_delta: Vector2 = Vector2.ZERO
var default_yaw_rotation: Vector3
var default_pitch_rotation: Vector3

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if get_parent() is CollisionObject3D:
		spring_arm.add_excluded_object(get_parent().get_rid())

	# Save the exact angles you configured in the Inspector
	default_yaw_rotation = rotation
	default_pitch_rotation = spring_arm.rotation

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_delta += event.relative

func _process(delta: float) -> void:
	# Snap back to your default (-25°, 180°, 0°) view
	if Input.is_action_just_pressed("cam_snap"):
		rotation = default_yaw_rotation
		spring_arm.rotation = default_pitch_rotation
		mouse_delta = Vector2.ZERO
		return

	var stick_input := Input.get_vector("cam_left", "cam_right", "cam_up", "cam_down")

	# Horizontal orbit (Yaw)
	rotate_y(-mouse_delta.x * mouse_sensitivity)
	rotate_y(-stick_input.x * stick_sensitivity * delta)

	# Vertical orbit (Pitch)
	spring_arm.rotate_x(-mouse_delta.y * mouse_sensitivity)
	spring_arm.rotate_x(-stick_input.y * stick_sensitivity * delta)
	spring_arm.rotation.x = clamp(
		spring_arm.rotation.x,
		deg_to_rad(min_pitch_deg),
		deg_to_rad(max_pitch_deg)
	)

	mouse_delta = Vector2.ZERO
