extends CharacterBody3D

const PLAYER_COLORS: Array[Color] = [
	Color(0.95, 0.2, 0.2),  # Player 1 (index 0): Red
	Color(0.2, 0.45, 0.95), # Player 2 (index 1): Blue
	Color(0.2, 0.85, 0.3),  # Player 3 (index 2): Green
	Color(0.95, 0.85, 0.15) # Player 4 (index 3): Yellow
]

const SPECIAL_NAME_COLORS: Dictionary = {
	"miku": Color(0.22, 0.77, 0.73), # Vocaloid Teal (#39C5BB)
	"shadow": Color(0.15, 0.15, 0.18),
	"gold": Color(1.0, 0.84, 0.0)
}

@export var translation_speed: float = 5.0
@export var strafe_speed: float = 5.0
@export var jump_force: float = 10.0

@export_group("Dodge Settings")
@export var dodge_speed: float = 18.0
@export var dodge_duration: float = 0.25
@export var dodge_cooldown: float = 0.6

@export_group("Attack Settings")
@export var attack_damage: int = 1
@export var attack_duration: float = 0.35
@export var attack_cooldown: float = 0.5
@export_range(0.1, 1.0) var attack_trigger_threshold: float = 0.5

@export_group("Multiplayer Sync Settings")
@export var lerp_speed: float = 25.0

# Synced properties for smooth remote interpolation, elimination, rider hop, and floating nametag
@export var sync_position: Vector3
@export var sync_velocity: Vector3
@export var sync_visual_rotation: Vector3
@export var sync_rider_y: float = 0.0
@export var is_dead: bool = false
@export var player_name: String = ""

@onready var visuals: Node3D = $CollisionShape3D/MeshInstance3D
@onready var attack_area: Area3D = $AttackArea
@onready var camera: Camera3D = $CameraYaw/SpringArm3D/Camera3D
@onready var name_label: Label3D = find_child("NameLabel", true, false)
@onready var rider: Node3D = find_child("Rider", true, false)

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var is_dodging: bool = false
var can_dodge: bool = true
var dodge_direction: float = 0.0

var is_attacking: bool = false
var can_attack: bool = true
var attack_trigger_held: bool = false
var hit_targets: Array[Node] = []
var _applied_name: String = ""

func _enter_tree() -> void:
	if get_parent() and get_parent().name.is_valid_int():
		set_multiplayer_authority(get_parent().name.to_int())

	var config := SceneReplicationConfig.new()
	config.add_property(".:sync_position")
	config.add_property(".:sync_velocity")
	config.add_property(".:sync_visual_rotation")
	config.add_property(".:sync_rider_y")
	config.add_property(".:is_attacking")
	config.add_property(".:is_dead")
	config.add_property(".:player_name")

	for prop in config.get_properties():
		config.property_set_replication_mode(prop, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)

	$MultiplayerSynchronizer.replication_config = config

func _ready() -> void:
	add_to_group("player")
	attack_area.monitoring = false
	sync_position = position
	if rider:
		sync_rider_y = rider.position.y

	if is_multiplayer_authority():
		camera.current = true
		attack_area.body_entered.connect(_on_attack_hit)
		attack_area.area_entered.connect(_on_attack_hit)

		var level := get_tree().current_scene
		if level and level.has_method("get_chosen_player_name"):
			player_name = level.get_chosen_player_name()
		else:
			player_name = "Player %d" % get_multiplayer_authority()

		if name_label:
			name_label.text = player_name
			name_label.visible = false
	else:
		camera.current = false
		if name_label:
			name_label.text = player_name
			name_label.visible = not is_dead
		set_physics_process(false)
		collision_layer = 0
		collision_mask = 0
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	if get_parent() and get_parent().get_parent():
		_applied_name = player_name
		apply_player_color(get_parent().get_index())

func apply_player_color(player_index: int) -> void:
	var clean_name: String = player_name.strip_edges().to_lower()
	var color: Color

	if SPECIAL_NAME_COLORS.has(clean_name):
		color = SPECIAL_NAME_COLORS[clean_name]
	else:
		color = PLAYER_COLORS[clampi(player_index, 0, PLAYER_COLORS.size() - 1)]

	if visuals is MeshInstance3D:
		var board_mat := StandardMaterial3D.new()
		board_mat.albedo_color = color
		visuals.material_override = board_mat

	var child_meshes := find_children("*", "MeshInstance3D", true)
	for m in child_meshes:
		if m != visuals:
			var rider_mat := StandardMaterial3D.new()
			rider_mat.albedo_color = color
			m.material_override = rider_mat

func _process(delta: float) -> void:
	if is_multiplayer_authority():
		sync_position = position
		sync_velocity = velocity
		sync_visual_rotation = visuals.rotation
		if rider:
			sync_rider_y = rider.position.y

		if is_dead:
			_spectate_alive_player()
	else:
		if name_label:
			name_label.text = player_name
			name_label.visible = not is_dead

		if player_name != _applied_name and get_parent():
			_applied_name = player_name
			apply_player_color(get_parent().get_index())

		if is_dead:
			return

		sync_position += sync_velocity * delta
		if position.distance_to(sync_position) > 8.0:
			position = sync_position
		else:
			position = position.lerp(sync_position, clampf(lerp_speed * delta, 0.0, 1.0))

		visuals.rotation = visuals.rotation.lerp(sync_visual_rotation, clampf(lerp_speed * delta, 0.0, 1.0))
		if rider:
			rider.position.y = lerpf(rider.position.y, sync_rider_y, clampf(lerp_speed * delta, 0.0, 1.0))

func _physics_process(delta: float) -> void:
	if is_dead:
		return

	if not is_on_floor():
		velocity.y -= gravity * delta
	if not is_on_floor() and position.y <= -10:
		respawn()

	if can_dodge and not is_attacking:
		if Input.is_action_just_pressed("left_dodge"):
			_start_dodge(1.0)
		elif Input.is_action_just_pressed("right_dodge"):
			_start_dodge(-1.0)

	var attack_pressed: bool = Input.get_action_strength("attack") >= attack_trigger_threshold
	if attack_pressed and not attack_trigger_held:
		attack_trigger_held = true
		if can_attack and not is_dodging:
			_start_attack()
	elif not attack_pressed:
		attack_trigger_held = false

	if is_dodging:
		velocity.x = dodge_direction * dodge_speed
	else:
		var strafe_input: float = Input.get_axis("Right", "Left")
		velocity.x = strafe_input * strafe_speed

	velocity.z = translation_speed

	if Input.is_action_just_pressed("Jump") and is_on_floor():
		velocity.y = jump_force

	move_and_slide()

func _start_dodge(dir: float) -> void:
	is_dodging = true
	can_dodge = false
	dodge_direction = sign(dir)

	var spin_tween := create_tween()
	var target_angle: float = visuals.rotation.z + (TAU * dodge_direction)
	spin_tween.tween_property(visuals, "rotation:z", target_angle, dodge_duration)\
		.set_trans(Tween.TRANS_QUAD)\
		.set_ease(Tween.EASE_OUT)

	await get_tree().create_timer(dodge_duration).timeout
	is_dodging = false
	visuals.rotation.z = 0.0

	var remaining_cooldown: float = maxf(dodge_cooldown - dodge_duration, 0.0)
	await get_tree().create_timer(remaining_cooldown).timeout
	can_dodge = true

func _start_attack() -> void:
	is_attacking = true
	can_attack = false
	hit_targets.clear()
	attack_area.monitoring = true

	var attack_tween := create_tween()
	var target_angle: float = visuals.rotation.y + TAU
	attack_tween.tween_property(visuals, "rotation:y", target_angle, attack_duration)\
		.set_trans(Tween.TRANS_QUAD)\
		.set_ease(Tween.EASE_OUT)

	await get_tree().create_timer(attack_duration).timeout
	attack_area.monitoring = false
	is_attacking = false
	visuals.rotation.y = 0.0

	var remaining_cooldown: float = maxf(attack_cooldown - attack_duration, 0.0)
	await get_tree().create_timer(remaining_cooldown).timeout
	can_attack = true

func _on_attack_hit(target: Node) -> void:
	if not is_attacking or is_dead:
		return

	var target_board: Node = target
	if not ("is_attacking" in target_board) and target_board.get_parent():
		target_board = target_board.get_parent()

	if target_board == self or target_board in hit_targets:
		return

	hit_targets.append(target_board)

	if target_board.has_method("take_damage"):
		target_board.take_damage(attack_damage)
	elif "is_attacking" in target_board and not target_board.is_attacking and not target_board.is_dead:
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
			target_board.rpc_id(target_board.get_multiplayer_authority(), "on_hit_by_player")
		elif target_board.has_method("respawn"):
			target_board.respawn()

@rpc("any_peer", "call_local", "reliable")
func on_hit_by_player() -> void:
	if not is_multiplayer_authority():
		return
	respawn()

func respawn() -> void:
	if is_dead:
		return

	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_set_dead_state.rpc(true)

		var level := get_tree().current_scene
		if level and level.has_method("check_all_players_dead"):
			if multiplayer.is_server():
				level.check_all_players_dead()
			else:
				level.rpc_id(1, "check_all_players_dead")
	else:
		get_tree().call_deferred("reload_current_scene")

@rpc("any_peer", "call_local", "reliable")
func _set_dead_state(dead: bool) -> void:
	is_dead = dead
	visible = not dead
	is_attacking = false
	is_dodging = false
	attack_area.set_deferred("monitoring", false)

	if is_multiplayer_authority():
		$CollisionShape3D.set_deferred("disabled", dead)
		if dead:
			camera.current = false
			_spectate_alive_player()
		else:
			camera.current = true
	elif name_label:
		name_label.visible = not dead

func _spectate_alive_player() -> void:
	for p in get_tree().get_nodes_in_group("player"):
		if p != self and not p.is_dead:
			var other_cam := p.get_node_or_null("CameraYaw/SpringArm3D/Camera3D") as Camera3D
			if other_cam and not other_cam.current:
				other_cam.current = true
			return

func revive_at(spawn_pos: Vector3) -> void:
	_set_dead_state(false)
	if is_multiplayer_authority():
		position = spawn_pos
		velocity = Vector3.ZERO
		visuals.rotation = Vector3.ZERO
		sync_position = spawn_pos
		sync_velocity = Vector3.ZERO
		sync_visual_rotation = Vector3.ZERO
