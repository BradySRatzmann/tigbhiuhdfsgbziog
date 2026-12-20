extends Node3D

const PLAYER_SCENE: PackedScene = preload("res://Scenes/player.tscn")
const DEFAULT_PORT: int = 8910
const MAX_CLIENTS: int = 3 # 1 host + 3 clients = 4 players total

@onready var players_container: Node3D = $Players
@onready var menu_box: Control = $MultiplayerUI/MenuBox
@onready var name_input: LineEdit = $MultiplayerUI/MenuBox/NameInput
@onready var ip_input: LineEdit = $MultiplayerUI/MenuBox/IpInput
@onready var host_button: Button = $MultiplayerUI/MenuBox/HostButton
@onready var join_button: Button = $MultiplayerUI/MenuBox/JoinButton
@onready var status_label: Label = $MultiplayerUI/MenuBox/StatusLabel

var is_resetting: bool = false

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)

	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func get_chosen_player_name() -> String:
	var entered: String = name_input.text.strip_edges()
	if entered.is_empty():
		return "Player %d" % multiplayer.get_unique_id()
	return entered

func _on_host_pressed() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_server(DEFAULT_PORT, MAX_CLIENTS)
	if error != OK:
		status_label.text = "Failed to host (Error %d)" % error
		return

	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_spawn_player)
	multiplayer.peer_disconnected.connect(_despawn_player)

	menu_box.hide()
	_spawn_player(1)

func _on_join_pressed() -> void:
	var ip: String = ip_input.text.strip_edges()
	if ip.is_empty():
		ip = "127.0.0.1"

	var peer := ENetMultiplayerPeer.new()
	var error: Error = peer.create_client(ip, DEFAULT_PORT)
	if error != OK:
		status_label.text = "Invalid IP or connection error (%d)" % error
		return

	multiplayer.multiplayer_peer = peer
	host_button.disabled = true
	join_button.disabled = true
	status_label.text = "Connecting to %s..." % ip

func _on_connected_to_server() -> void:
	menu_box.hide()

func _on_connection_failed() -> void:
	multiplayer.multiplayer_peer = null
	host_button.disabled = false
	join_button.disabled = false
	status_label.text = "Connection failed. Check IP and try again."

func _on_server_disconnected() -> void:
	multiplayer.multiplayer_peer = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	host_button.disabled = false
	join_button.disabled = false
	status_label.text = "Disconnected from host."
	menu_box.show()

func _spawn_player(peer_id: int) -> void:
	if not multiplayer.is_server():
		return

	if players_container.get_child_count() >= 4:
		multiplayer.disconnect_peer(peer_id)
		return

	var player := PLAYER_SCENE.instantiate()
	player.name = str(peer_id)
	players_container.add_child(player)

	# Wait one frame so MultiplayerSpawner finishes spawning the player on the client before resetting
	if peer_id != 1:
		await get_tree().process_frame
		request_match_reset()

func _despawn_player(peer_id: int) -> void:
	if not multiplayer.is_server():
		return

	var player := players_container.get_node_or_null(str(peer_id))
	if player:
		player.queue_free()
		await get_tree().process_frame
		check_all_players_dead()

@rpc("any_peer", "call_local", "reliable")
func check_all_players_dead() -> void:
	if not multiplayer.is_server() or is_resetting:
		return

	# Wait one frame so _set_dead_state RPC finishes updating on the host
	await get_tree().process_frame

	var boards := get_tree().get_nodes_in_group("player")
	if boards.is_empty():
		return

	for board in boards:
		if not board.is_dead:
			return

	# Every active player is eliminated — reset the round for everyone
	request_match_reset()

@rpc("any_peer", "call_local", "reliable")
func request_match_reset() -> void:
	if not multiplayer.is_server() or is_resetting:
		return
	is_resetting = true
	reset_match.rpc()
	await get_tree().create_timer(0.2).timeout
	is_resetting = false

@rpc("authority", "call_local", "reliable")
func reset_match() -> void:
	# 1. Restore all enemies in the level
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if enemy.has_method("reset_enemy"):
			enemy.reset_enemy()

	# 2. Revive and reset every player back to their lane with their slot color
	var index: int = 0
	for player in players_container.get_children():
		var bodies := player.find_children("*", "CharacterBody3D", false)
		var board: CharacterBody3D = bodies[0] if bodies.size() > 0 else null

		if board:
			if board.has_method("apply_player_color"):
				board.apply_player_color(index)

			var spawn_pos := Vector3((index - 1.5) * 2.5, 1.5, 0.0)
			if board.has_method("revive_at"):
				board.revive_at(spawn_pos)
		index += 1
