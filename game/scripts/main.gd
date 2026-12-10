extends Node
## Main menu and match setup.

const VERSION_FILE := "res://version.txt"

var menu: Control
var status: Label
var faction_pick: OptionButton
var ip_edit: LineEdit
var match_node: Match
var hud: HUD
var loading: Label


func _ready() -> void:
	Net.status_changed.connect(func(t): status.text = t)
	Net.match_start.connect(_on_match_start)
	Net.opponent_left.connect(_on_opponent_left)
	_build_menu()
	# Automated smoke test: --solo-test runs a short solo match and quits.
	var args := OS.get_cmdline_user_args()
	if "--solo-test" in args:
		Net.start_solo(1)
	elif "--screenshot" in args:
		Net.start_solo(0)
	elif "--host-test" in args:
		Net.host(0, int(Config.f("port", 7777)))
	elif "--join-test" in args:
		Net.join("127.0.0.1", int(Config.f("port", 7777)))


func _build_menu() -> void:
	menu = Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(menu)
	var bg := ColorRect.new()
	bg.color = Color("15121b")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(bg)
	var stripe_l := ColorRect.new()
	stripe_l.color = Color(0.77, 0.69, 0.85, 0.12)
	stripe_l.anchor_right = 0.5
	stripe_l.anchor_bottom = 1.0
	menu.add_child(stripe_l)
	var stripe_r := ColorRect.new()
	stripe_r.color = Color(0.37, 0.66, 0.24, 0.12)
	stripe_r.anchor_left = 0.5
	stripe_r.anchor_right = 1.0
	stripe_r.anchor_bottom = 1.0
	menu.add_child(stripe_r)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(520, 0)
	col.add_theme_constant_override("separation", 12)
	center.add_child(col)

	var title := Label.new()
	title.text = "BATTLE FOR TILEARIA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color("e7d6f7"))
	col.add_child(title)
	var ver := Label.new()
	var v := FileAccess.get_file_as_string(VERSION_FILE).strip_edges()
	ver.text = "Prototype %s" % (v if v != "" else "dev")
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ver.add_theme_color_override("font_color", Color("8e849c"))
	col.add_child(ver)

	col.add_child(_label("Your faction (the host picks; the other player gets the other side)"))
	faction_pick = OptionButton.new()
	faction_pick.add_item("The Carnivorous Queen  (forest, west)", 0)
	faction_pick.add_item("The Briared Flower  (jungle, east)", 1)
	col.add_child(faction_pick)

	var host_b := Button.new()
	host_b.text = "Host a game"
	host_b.custom_minimum_size = Vector2(0, 44)
	host_b.pressed.connect(func(): Net.host(faction_pick.get_selected_id(), int(Config.f("port", 7777))))
	col.add_child(host_b)

	col.add_child(_label("Join a game: enter the host's IP address"))
	var row := HBoxContainer.new()
	col.add_child(row)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "e.g. 192.168.1.20 or a Tailscale IP"
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_edit.text = "127.0.0.1"
	row.add_child(ip_edit)
	var join_b := Button.new()
	join_b.text = "Join"
	join_b.custom_minimum_size = Vector2(100, 0)
	join_b.pressed.connect(func(): Net.join(ip_edit.text.strip_edges(), int(Config.f("port", 7777))))
	row.add_child(join_b)

	var solo_b := Button.new()
	solo_b.text = "Solo test (no opponent)"
	solo_b.pressed.connect(func(): Net.start_solo(faction_pick.get_selected_id()))
	col.add_child(solo_b)

	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD
	status.add_theme_color_override("font_color", Color("f0c987"))
	col.add_child(status)

	var quit_b := Button.new()
	quit_b.text = "Quit"
	quit_b.pressed.connect(func(): get_tree().quit())
	col.add_child(quit_b)

	loading = Label.new()
	loading.text = "Shaping the land…"
	loading.add_theme_font_size_override("font_size", 28)
	loading.set_anchors_preset(Control.PRESET_CENTER)
	loading.visible = false
	add_child(loading)


func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color("b3a9c0"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	return l


func _on_match_start(faction: int, solo: bool) -> void:
	menu.visible = false
	loading.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	match_node = Match.new()
	add_child(match_node)
	match_node.setup(faction, Net.is_host(), solo)
	print("World ready in %d ms" % (Time.get_ticks_msec() - t0))
	hud = HUD.new()
	add_child(hud)
	hud.setup(match_node)
	hud.leave_pressed.connect(_leave_match)
	loading.visible = false
	var args := OS.get_cmdline_user_args()
	if "--solo-test" in args:
		_run_smoke_test()
	elif "--host-test" in args or "--join-test" in args:
		_run_net_test()
	elif "--screenshot" in args:
		_run_screenshot()


func _on_opponent_left() -> void:
	if hud:
		hud.add_event("The other player disconnected.", Color("ff8a8a"))


func _leave_match() -> void:
	Net.leave()
	if hud:
		hud.queue_free()
		hud = null
	if match_node:
		match_node.queue_free()
		match_node = null
	menu.visible = true
	status.text = ""


## Saves a picture of the start of a solo match to user://screenshot.png (for checking the look).
func _run_screenshot() -> void:
	for i in 90:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://screenshot.png")
	match_node.rts.target_dist = 95.0
	match_node.rts.position = Vector3(50, 20, 50)
	match_node.fog_t = 999.0
	var all := PackedByteArray()
	all.resize(VoxelWorld.SX * VoxelWorld.SZ)
	all.fill(1)
	match_node.terrain.update_fog(all)
	for i in 60:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://screenshot_far.png")
	print("saved ", ProjectSettings.globalize_path("user://screenshot.png"))
	get_tree().quit()


## Two local copies (--host-test and --join-test) check that snapshots and edits reach the joining player.
func _run_net_test() -> void:
	var m := match_node
	for i in 450:
		await get_tree().process_frame
		if i == 60 and m.is_host:
			Net.send_command("dig", [VoxelWorld.QUEEN_POS.x + 1, VoxelWorld.FOREST_TOP, VoxelWorld.QUEEN_POS.y])
	print("net test host=%s faction=%d state=%d time=%.1f wood=%s creep=%d block=%d" % [str(m.is_host), m.my_faction, m.state.size(), m.time,
		str(m.players[0].get("wood")), m.creep.count(1), m.world.get_block(VoxelWorld.QUEEN_POS.x + 1, VoxelWorld.FOREST_TOP, VoxelWorld.QUEEN_POS.y)])
	get_tree().quit()


## Drives a solo match headlessly through both factions' rules to catch script errors.
func _run_smoke_test() -> void:
	var m := match_node
	var K := Match.Kind
	print("ents at start: ", m.ents.size())
	var q: Match.Ent = m.ents[m.leader_id[0]]
	var b: Match.Ent = m.ents[m.leader_id[1]]
	var workers := []
	var roots := []
	for e: Match.Ent in m.ents.values():
		if e.kind == K.WORKER:
			workers.append(e.id)
		elif e.kind == K.ROOT:
			roots.append(e.id)
	# Mark a tree and some stone for the Queen's workers, jungle trees for the roots.
	var marked := [0, 0]
	for z in range(4, VoxelWorld.SZ - 4):
		for x in range(2, VoxelWorld.SX - 2):
			var top := m.world.top_block(x, z)
			var side := VoxelWorld.side_of(x, z)
			if Blocks.is_trunk(m.world.get_block(x, VoxelWorld.plateau_top(x, z) + 1, z)) and marked[side] < 3:
				var near := (Vector2(x, z).distance_to(Vector2(VoxelWorld.QUEEN_POS)) < 14.0) if side == 0 else (Vector2(x, z).distance_to(Vector2(VoxelWorld.BRIAR_POS)) < 12.0)
				if near:
					m.handle_command(side, "mark", [x, VoxelWorld.plateau_top(x, z) + 1, z, workers if side == 0 else roots])
					marked[side] += 1
	print("marked trees: ", marked)
	m.handle_command(0, "hatch", [1])
	m.handle_command(1, "seed", [VoxelWorld.BRIAR_POS.x - 3, VoxelWorld.BRIAR_POS.y + 1])
	m.handle_command(1, "seed", [VoxelWorld.BRIAR_POS.x - 3, VoxelWorld.BRIAR_POS.y + 2])
	m.handle_command(0, "dig", [VoxelWorld.QUEEN_POS.x + 1, VoxelWorld.FOREST_TOP, VoxelWorld.QUEEN_POS.y])
	m.handle_command(0, "place", [VoxelWorld.QUEEN_POS.x - 1, VoxelWorld.FOREST_TOP + 1, VoxelWorld.QUEEN_POS.y])
	for i in 900:
		await get_tree().process_frame
	print("t=%.0f queen res W%d S%d G%d  briar res W%d S%d G%d  ents=%d" % [m.time, m.players[0].wood, m.players[0].stone, m.players[0].gold, m.players[1].wood, m.players[1].stone, m.players[1].gold, m.ents.size()])
	m.players[0].wood += 40
	m.players[0].stone += 20
	m.players[1].wood += 40
	m.handle_command(0, "build", [K.CHRYSALIS, VoxelWorld.QUEEN_POS.x + 3, VoxelWorld.QUEEN_POS.y - 4])
	var counts := {}
	for e: Match.Ent in m.ents.values():
		counts[Match.KIND_NAMES[e.kind]] = counts.get(Match.KIND_NAMES[e.kind], 0) + 1
	print("kinds: ", counts)
	# Skip to the end of grace and let the bridge and ruins appear.
	m.time = Config.f("grace_seconds", 300) - 3.0
	for i in 150:
		await get_tree().process_frame
	print("war at t=%.0f bridge=%d ruins=%s" % [m.time, m.bridge_layers, str(m.ruins_built)])
	# Barrage the Queen's side, then send the Queen at the Briar's saplings.
	m.players[1].wood += 30
	m.handle_command(1, "ability", ["barrage", b.id, VoxelWorld.QUEEN_POS.x + 4, VoxelWorld.QUEEN_POS.y + 6])
	m.handle_command(1, "ability", ["suneater", b.id])
	m.players[1].relics.append(Match.Relic.HALBERD)
	m.players[1].relics.append(Match.Relic.WALL)
	m.handle_command(1, "relic", [0, "use", []])
	m.handle_command(1, "relic", [0, "use", [], 34, 25])
	m.players[0].relics.append(Match.Relic.CHEST)
	m.handle_command(0, "relic", [0, "nest", []])
	for i in 60:
		await get_tree().process_frame
	var sap := -1
	for e: Match.Ent in m.ents.values():
		if e.kind == K.SAPLING and e.faction == 1:
			sap = e.id
	if sap != -1:
		q.pos = m.ents[sap].pos + Vector3(1.0, 0, 0)
		m.handle_command(0, "ability", ["ensnare"])
	m.handle_command(0, "ability", ["law"])
	m._feed(2)
	print("queen stage=%d feeding=%d vor=%d offers=%s auth=%d" % [m.players[0].stage, m.players[0].feeding, m.players[0].voracity, str(m.players[0].offers), m.players[0].authority])
	m.handle_command(0, "mutation", [0])
	m._feed(5)
	m.handle_command(0, "mutation", [0])
	print("mutations=%s stage=%d" % [str(m.players[0].mutations), m.players[0].stage])
	# Walk the Queen to the Briar and fight.
	if m.ents.has(m.leader_id[0]):
		m.handle_command(0, "attack", [[m.leader_id[0]], m.leader_id[1]])
	for i in 2400:
		await get_tree().process_frame
		if m.over:
			break
		if i % 300 == 0:
			var qq = m.ents.get(m.leader_id[0])
			var bb = m.ents.get(m.leader_id[1])
			print("t=%.0f queen %s briar %s auth %d/%d zones %d" % [m.time,
				("%.0f,%.0f hp%.0f" % [qq.pos.x, qq.pos.z, qq.hp]) if qq else "dead",
				("hp%.0f thorns %d" % [bb.hp, bb.thorns]) if bb else "dead",
				m.players[0].authority, m.players[1].authority, m.players[1].zones])
	print("ok; over=%s ents=%d" % [str(m.over), m.ents.size()])
	get_tree().quit()
