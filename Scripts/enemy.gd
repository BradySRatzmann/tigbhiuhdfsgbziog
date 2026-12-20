extends CharacterBody3D

@export var max_health: int = 2
@export var fall_gravity_multiplier: float = 1.5
@export var hit_flash_duration: float = 0.12

@onready var mesh: MeshInstance3D = $CollisionShape3D/MeshInstance3D
@onready var hurt_area: Area3D = $HurtArea

var health: int
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var spawn_transform: Transform3D
var is_defeated: bool = false

func _ready() -> void:
	spawn_transform = global_transform
	health = max_health
	add_to_group("enemy")
	hurt_area.body_entered.connect(_on_hurt_area_body_entered)

func _physics_process(delta: float) -> void:
	if is_defeated:
		return

	# Fall until touching the ground, then stay still
	if not is_on_floor():
		velocity.y -= gravity * fall_gravity_multiplier * delta
		move_and_slide()
	else:
		velocity = Vector3.ZERO

	# Hide/defeat if the enemy falls off the level
	if position.y <= -10.0:
		if not (multiplayer.multiplayer_peer is ENetMultiplayerPeer) or multiplayer.is_server():
			_set_defeated.rpc(true)

func _on_hurt_area_body_entered(body: Node3D) -> void:
	if is_defeated:
		return

	var player_board: Node = body
	if not ("is_attacking" in player_board) and player_board.get_parent():
		player_board = player_board.get_parent()

	if "is_attacking" in player_board:
		if not player_board.is_attacking and player_board.has_method("respawn"):
			player_board.respawn()

func take_damage(amount: int) -> void:
	if is_defeated:
		return

	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		if multiplayer.is_server():
			_server_apply_damage(amount)
		else:
			_server_apply_damage.rpc_id(1, amount)
	else:
		_server_apply_damage(amount)

@rpc("any_peer", "call_local", "reliable")
func _server_apply_damage(amount: int) -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer and not multiplayer.is_server():
		return
	if is_defeated:
		return

	health -= amount
	_flash_hit.rpc()

	if health <= 0:
		_set_defeated.rpc(true)

@rpc("authority", "call_local", "reliable")
func _flash_hit() -> void:
	if not mesh:
		return
	var tween := create_tween()
	mesh.scale = Vector3.ONE * 1.2
	tween.tween_property(mesh, "scale", Vector3.ONE, hit_flash_duration)

@rpc("authority", "call_local", "reliable")
func _set_defeated(defeated: bool) -> void:
	is_defeated = defeated
	visible = not defeated
	hurt_area.set_deferred("monitoring", not defeated)
	$CollisionShape3D.set_deferred("disabled", defeated)

func reset_enemy() -> void:
	global_transform = spawn_transform
	velocity = Vector3.ZERO
	health = max_health
	if mesh:
		mesh.scale = Vector3.ONE
	is_defeated = false
	visible = true
	hurt_area.monitoring = true
	$CollisionShape3D.disabled = false
