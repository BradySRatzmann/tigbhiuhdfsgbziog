extends Node3D

const PLAYER_SCENE: PackedScene = preload("res://Scenes/player.tscn")
const PORT: int = 8910

@onready var players_container: Node3D = $Players

func host_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_server(PORT)
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_spawn_player)
	multiplayer.peer_disconnected.connect(_despawn_player)
	_spawn_player(1) # Host is always peer ID 1

func join_game(ip: String = "127.0.0.1") -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_client(ip, PORT)
	multiplayer.multiplayer_peer = peer

func _spawn_player(peer_id: int) -> void:
	if not multiplayer.is_server():
		return

	var player := PLAYER_SCENE.instantiate()
	player.name = str(peer_id)
	players_container.add_child(player)

	# When a new player joins (not the host starting), reset the round for everyone
	if peer_id != 1:
		reset_match.rpc()

@rpc("authority", "call_local", "reliable")
func reset_match() -> void:
	# 1. Reset every active player back to their starting lane position
	var index: int = 0
	for player in players_container.get_children():
		var board := player.get_node_or_null("Character") # Change "Character" if your board node is named "Board"
		if board and board.is_multiplayer_authority():
			var spawn_x: float = (index - 0.5) * 2.5
			board.position = Vector3(spawn_x, 1.5, 0.0)
			board.velocity = Vector3.ZERO
			board.is_dodging = false
			board.is_attacking = false
			board.visuals.rotation = Vector3.ZERO
		index += 1


func _despawn_player(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var player := players_container.get_node_or_null(str(peer_id))
	if player:
		player.queue_free()
