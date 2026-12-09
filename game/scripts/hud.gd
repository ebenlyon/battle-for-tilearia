class_name HUD
extends CanvasLayer
## In-match interface.

signal leave_pressed

var m: Match
var top: Label
var res_label: Label
var mode_buttons := []
var plant_button: Button
var breed_button: Button
var feed: VBoxContainer
var help: PanelContainer
var over_panel: PanelContainer
var over_label: Label
var info: Label


func setup(match_node: Match) -> void:
	m = match_node
	m.event_message.connect(add_event)
	m.ended.connect(_on_ended)

	var rect := ColorRect.new()
	rect.color = Color(0.85, 0.8, 1.0, 0.18)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.visible = false
	add_child(rect)
	m.select_rect = rect

	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.82)))
	_place(bar, 0.5, 0, -330, 8)
	bar.custom_minimum_size = Vector2(660, 0)
	add_child(bar)
	top = Label.new()
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_theme_font_size_override("font_size", 20)
	bar.add_child(top)

	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.82)))
	left.position = Vector2(10, 10)
	add_child(left)
	res_label = Label.new()
	left.add_child(res_label)

	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.88)))
	_place(bottom, 0.5, 1, -380, -70)
	bottom.custom_minimum_size = Vector2(760, 58)
	add_child(bottom)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_child(row)
	var names := ["1  Command", "2  Dig", "3  Build"]
	for i in names.size():
		var b := Button.new()
		b.text = names[i]
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(110, 40)
		b.focus_mode = Control.FOCUS_NONE
		var idx := i
		b.pressed.connect(func(): m.set_mode(idx))
		row.add_child(b)
		mode_buttons.append(b)
	plant_button = Button.new()
	plant_button.text = "4  Plant seed pod"
	plant_button.toggle_mode = true
	plant_button.focus_mode = Control.FOCUS_NONE
	plant_button.custom_minimum_size = Vector2(150, 40)
	plant_button.pressed.connect(func(): m.set_mode(Match.Mode.PLANT))
	plant_button.visible = m.my_faction == 1
	row.add_child(plant_button)
	mode_buttons.append(plant_button)
	breed_button = Button.new()
	breed_button.focus_mode = Control.FOCUS_NONE
	breed_button.custom_minimum_size = Vector2(190, 40)
	breed_button.pressed.connect(func(): Net.send_command("breed", []))
	row.add_child(breed_button)

	info = Label.new()
	_place(info, 0, 1, 12, -100)
	info.add_theme_color_override("font_color", Color("cfc6da"))
	add_child(info)

	feed = VBoxContainer.new()
	_place(feed, 1, 0, -470, 12)
	feed.custom_minimum_size = Vector2(460, 0)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(feed)

	var helpb := Button.new()
	helpb.text = "F1 Help"
	helpb.focus_mode = Control.FOCUS_NONE
	_place(helpb, 1, 1, -180, -50)
	helpb.pressed.connect(func(): help.visible = not help.visible)
	add_child(helpb)
	var leave := Button.new()
	leave.text = "Leave"
	leave.focus_mode = Control.FOCUS_NONE
	_place(leave, 1, 1, -90, -50)
	leave.pressed.connect(func(): leave_pressed.emit())
	add_child(leave)

	help = PanelContainer.new()
	help.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.94)))
	_place(help, 0.5, 0.5, -300, -220)
	help.custom_minimum_size = Vector2(600, 0)
	help.visible = false
	add_child(help)
	var ht := Label.new()
	ht.autowrap_mode = TextServer.AUTOWRAP_WORD
	ht.text = """HOW TO PLAY

Destroy the enemy leader to win. You play %s.

For the first %d minutes nobody can cross the stream. Gather, build and breed. Near the end of the grace period the land bridge rises out of the water.

Camera: W A S D or arrows to move, Q and E or middle mouse to rotate, mouse wheel to zoom, Shift to move faster.
Command (1): left click or drag to select, right click ground to move, right click an enemy to attack.
Dig (2): hold left click on blocks to dig them for resources. Water, the mountain wall, bedrock and the land bridge can't be dug.
Build (3): hold left click to place walls. Each block costs %d.
Space: breed a new creature (costs %d).
%s
You can only dig and build near your own creatures.

Night falls every %d minutes and rain can roll in every %d minutes. Both shrink how far you can see.""" % [
		Match.FACTION_NAMES[m.my_faction], int(Config.f("grace_seconds", 300) / 60.0),
		int(Config.f("block_place_cost", 1)), int(Config.f("unit_cost", 20)),
		"Plant (4): click your half of the map to plant a seed pod (costs %d). Once it has grown, click it to make new Briarlings grow there instead of at the Briar Flower." % int(Config.f("seed_pod_cost", 50)) if m.my_faction == 1 else "New Lavender Drones are bred at the Queen.",
		int(Config.f("night_every_seconds", 600) / 60.0), int(Config.f("rain_check_every_seconds", 300) / 60.0)]
	help.add_child(ht)

	over_panel = PanelContainer.new()
	over_panel.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.95)))
	_place(over_panel, 0.5, 0.5, -260, -90)
	over_panel.custom_minimum_size = Vector2(520, 180)
	over_panel.visible = false
	add_child(over_panel)
	var ov := VBoxContainer.new()
	ov.alignment = BoxContainer.ALIGNMENT_CENTER
	over_panel.add_child(ov)
	over_label = Label.new()
	over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	over_label.add_theme_font_size_override("font_size", 30)
	ov.add_child(over_label)
	var back := Button.new()
	back.text = "Back to menu"
	back.pressed.connect(func(): leave_pressed.emit())
	ov.add_child(back)

	add_event("You lead %s. Press F1 for help." % Match.FACTION_NAMES[m.my_faction], Match.FACTION_COLORS[m.my_faction])


func _place(c: Control, ax: float, ay: float, ox: float, oy: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ox
	c.offset_top = oy
	c.offset_right = ox + c.custom_minimum_size.x
	c.offset_bottom = oy + c.custom_minimum_size.y


func _box(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F1:
		help.visible = not help.visible


func _process(_delta: float) -> void:
	if m == null:
		return
	var phase := ""
	if m.in_grace():
		var left := m.grace_left()
		phase = "GRACE PERIOD  %d:%02d" % [int(left) / 60, int(left) % 60]
	else:
		phase = "WAR"
	var clock := "%d:%02d" % [int(m.time) / 60, int(m.time) % 60]
	var weather := "Rain" if m.raining else "Clear"
	var day := "Night" if m.is_night_at(m.time) else "Day"
	top.text = "%s     ·     %s     ·     %s, %s" % [phase, clock, day, weather]
	var f := m.my_faction
	var mine := 0
	var enemy_leader_hp := ""
	for s in m.state.values():
		if s.faction == f and (s.kind == Match.Kind.DRONE or s.kind == Match.Kind.BRIARLING):
			mine += 1
	var lid: int = m.leader_id[f]
	var lhp := 0.0
	if m.state.has(lid):
		lhp = m.state[lid].hp
	res_label.text = "%s\nResources: %d\nCreatures: %d   (breeding: %d)\nLeader health: %d" % [
		Match.FACTION_NAMES[f], int(m.resources[f]), mine, m.queue[f], int(lhp)]
	breed_button.text = "Space  Breed (%d)" % int(Config.f("unit_cost", 20))
	for i in mode_buttons.size():
		mode_buttons[i].button_pressed = m.mode == i
	info.text = "Selected: %d" % m.selected.size() if not m.selected.is_empty() else ""
	if m.solo:
		info.text += ("\n" if info.text != "" else "") + "Solo test: the other side has no player."


func add_event(text: String, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.add_child(l)
	while feed.get_child_count() > 6:
		var old := feed.get_child(0)
		feed.remove_child(old)
		old.queue_free()
	var tw := l.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)
	tw.tween_callback(l.queue_free)


func _on_ended(winner: int) -> void:
	over_panel.visible = true
	if winner == m.my_faction:
		over_label.text = "Victory!\n%s wins." % Match.FACTION_NAMES[winner]
	else:
		over_label.text = "Defeat.\n%s wins." % Match.FACTION_NAMES[winner]
