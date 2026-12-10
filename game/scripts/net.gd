extends Node
## Online play. The host runs the match; the other player sends commands and
## receives snapshots. Solo test mode runs the match with no opponent connected.

signal status_changed(text: String)
signal match_start(my_faction: int, solo: bool)
signal opponent_left

var peer: ENetMultiplayerPeer
var my_faction := 0
var faction_of_peer := {}  # peer id -> faction
var in_match := false
var solo := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func(): status_changed.emit("Connected. Waiting for the host…"))
	multiplayer.connection_failed.connect(func(): status_changed.emit("Couldn't connect to the host."); leave())
	multiplayer.server_disconnected.connect(_on_server_gone)


func host(faction: int, port: int) -> void:
	leave()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, 1)
	if err != OK:
		status_changed.emit("Couldn't host on port %d (error %d). Is it already in use?" % [port, err])
		peer = null
		return
	multiplayer.multiplayer_peer = peer
	my_faction = faction
	faction_of_peer = {1: faction}
	solo = false
	status_changed.emit("Hosting on port %d. Waiting for the other player to join…" % port)


func join(address: String, port: int) -> void:
	leave()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		status_changed.emit("Couldn't start connecting (error %d)." % err)
		peer = null
		return
	multiplayer.multiplayer_peer = peer
	solo = false
	status_changed.emit("Connecting to %s:%d…" % [address, port])


func start_solo(faction: int) -> void:
	leave()
	my_faction = faction
	faction_of_peer = {1: faction}
	solo = true
	in_match = true
	match_start.emit(faction, true)


func leave() -> void:
	in_match = false
	if peer != null:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func is_host() -> bool:
	return multiplayer.is_server()


func _on_peer_connected(id: int) -> void:
	if not multiplayer.is_server() or in_match:
		return
	var other := 1 - my_faction
	faction_of_peer[id] = other
	_rpc_start.rpc_id(id, other)
	in_match = true
	match_start.emit(my_faction, false)


@rpc("authority", "reliable")
func _rpc_start(your_faction: int) -> void:
	my_faction = your_faction
	in_match = true
	match_start.emit(your_faction, false)


func _on_peer_disconnected(_id: int) -> void:
	if in_match:
		opponent_left.emit()


func _on_server_gone() -> void:
	if in_match:
		opponent_left.emit()
	else:
		status_changed.emit("The host closed the game.")
	leave()


# ---------------------------------------------------------------- match traffic
# These forward to the match node so both sides share one node path for RPCs.

func _match() -> Node:
	return get_tree().get_first_node_in_group("match")


## Send a command to the host. On the host it runs directly.
func send_command(kind: String, args: Array) -> void:
	if multiplayer.is_server():
		var m := _match()
		if m:
			m.handle_command(my_faction, kind, args)
	else:
		_rpc_command.rpc_id(1, kind, args)


@rpc("any_peer", "reliable")
func _rpc_command(kind: String, args: Array) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not faction_of_peer.has(sender):
		return
	var m := _match()
	if m:
		m.handle_command(faction_of_peer[sender], kind, args)


func broadcast_edits(edits: PackedInt32Array) -> void:
	_rpc_edits.rpc(edits)


@rpc("authority", "call_local", "reliable")
func _rpc_edits(edits: PackedInt32Array) -> void:
	var m := _match()
	if m:
		m.apply_edits(edits)


func broadcast_bridge(layer: int) -> void:
	_rpc_bridge.rpc(layer)


@rpc("authority", "call_local", "reliable")
func _rpc_bridge(layer: int) -> void:
	var m := _match()
	if m:
		m.apply_bridge_layer(layer)


func broadcast_event(text: String, faction: int) -> void:
	_rpc_event.rpc(text, faction)


@rpc("authority", "call_local", "reliable")
func _rpc_event(text: String, faction: int) -> void:
	var m := _match()
	if m:
		m.show_event(text, faction)


func broadcast_game_over(winner: int) -> void:
	_rpc_game_over.rpc(winner)


@rpc("authority", "call_local", "reliable")
func _rpc_game_over(winner: int) -> void:
	var m := _match()
	if m:
		m.game_over(winner)


func broadcast_creep(cells: PackedInt32Array) -> void:
	_rpc_creep.rpc(cells)


@rpc("authority", "call_local", "reliable")
func _rpc_creep(cells: PackedInt32Array) -> void:
	var m := _match()
	if m:
		m.apply_creep(cells)


func broadcast_fx(kind: String, a: Vector3, b: Vector3, dur: float) -> void:
	_rpc_fx.rpc(kind, a, b, dur)


@rpc("authority", "call_local", "reliable")
func _rpc_fx(kind: String, a: Vector3, b: Vector3, dur: float) -> void:
	var m := _match()
	if m:
		m.show_fx(kind, a, b, dur)


func send_snapshot(header: Dictionary, ents: PackedFloat32Array) -> void:
	if solo or peer == null:
		return
	_rpc_snapshot.rpc(header, ents)


@rpc("authority", "call_remote", "reliable", 1)
func _rpc_snapshot(header: Dictionary, ents: PackedFloat32Array) -> void:
	var m := _match()
	if m:
		m.apply_snapshot(header, ents)
