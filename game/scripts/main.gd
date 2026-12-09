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
	if "--solo-test" in OS.get_cmdline_user_args():
		Net.start_solo(1)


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
	faction_pick.add_item("The Lavender Queen  (forest, west)", 0)
	faction_pick.add_item("The Briared Flowers  (jungle, east)", 1)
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
	if "--solo-test" in OS.get_cmdline_user_args():
		_run_smoke_test()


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


## Drives a short solo match headlessly to catch script errors.
func _run_smoke_test() -> void:
	var m := match_node
	var ids := []
	for id in m.state:
		if m.state[id].faction == 1 and m.state[id].kind == Match.Kind.BRIARLING:
			ids.append(id)
	print("units at start: ", m.state.size())
	Net.send_command("move", [ids, 120, 40])
	Net.send_command("breed", [])
	Net.send_command("plant", [130, 60])
	Net.send_command("dig", [130, VoxelWorld.GROUND, 52])
	Net.send_command("place", [131, VoxelWorld.GROUND + 1, 52])
	for i in 90:
		await get_tree().process_frame
	m.time = Config.f("grace_seconds", 300) - 5.0
	for i in 60:
		await get_tree().process_frame
	print("after: units=%d time=%.1f res=%s bridge=%d" % [m.state.size(), m.time, str(m.resources), m.bridge_layers])
	var pos = []
	for id in ids:
		if m.state.has(id):
			pos.append(m.state[id].pos)
	print("moved units: ", pos)
	# Push toward the enemy leader over the bridge.
	m.time = Config.f("grace_seconds", 300) + 1.0
	Net.send_command("attack", [ids, m.leader_id[0]])
	for i in 1800:
		await get_tree().process_frame
		if i % 300 == 0:
			var info := []
			for id in ids:
				if m.state.has(id):
					info.append("%.0f,%.0f hp%.0f" % [m.state[id].pos.x, m.state[id].pos.z, m.state[id].hp])
			var q = m.state.get(m.leader_id[0], {})
			print("t=%.0f units: %s queen hp: %s" % [m.time, str(info), str(q.get("hp", "dead"))])
	print("ok; block at dig site = %d, placed = %d" % [m.world.get_block(130, VoxelWorld.GROUND, 52), m.world.get_block(131, VoxelWorld.GROUND + 1, 52)])
	get_tree().quit()
