class_name HUD
extends CanvasLayer
## In-match interface.

signal leave_pressed

var m: Match
var top: Label
var res_label: Label
var mode_buttons := {}
var hatch_button: Button
var ability_row: HBoxContainer
var ability_sig := ""
var side_panel: VBoxContainer
var side_sig := ""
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
	_place(bar, 0.5, 0, -380, 8)
	bar.custom_minimum_size = Vector2(760, 0)
	add_child(bar)
	top = Label.new()
	top.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_theme_font_size_override("font_size", 19)
	bar.add_child(top)

	var left := PanelContainer.new()
	left.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.82)))
	left.position = Vector2(10, 10)
	add_child(left)
	var lcol := VBoxContainer.new()
	left.add_child(lcol)
	res_label = Label.new()
	lcol.add_child(res_label)
	side_panel = VBoxContainer.new()
	lcol.add_child(side_panel)

	var bottom := PanelContainer.new()
	bottom.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.88)))
	_place(bottom, 0.5, 1, -470, -112)
	bottom.custom_minimum_size = Vector2(940, 100)
	add_child(bottom)
	var bcol := VBoxContainer.new()
	bottom.add_child(bcol)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bcol.add_child(row)
	_mode_button(row, "Esc  Command", Match.Mode.COMMAND)
	_mode_button(row, "Z  Dig / Mine", Match.Mode.DIG)
	_mode_button(row, "X  Place block", Match.Mode.PLACE)
	_mode_button(row, "B  Build %s" % ("Chrysalis" if m.my_faction == 0 else "Thicket"), Match.Mode.BUILD)
	if m.my_faction == 1:
		_mode_button(row, "V  Thorn Seed", Match.Mode.SEED)
	hatch_button = Button.new()
	hatch_button.focus_mode = Control.FOCUS_NONE
	hatch_button.custom_minimum_size = Vector2(0, 38)
	hatch_button.pressed.connect(func(): Net.send_command("hatch", [(int(m.players[m.my_faction].hatch) + 1) % 3]))
	row.add_child(hatch_button)
	ability_row = HBoxContainer.new()
	ability_row.add_theme_constant_override("separation", 6)
	ability_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bcol.add_child(ability_row)

	info = Label.new()
	_place(info, 0, 1, 12, -190)
	info.add_theme_color_override("font_color", Color("cfc6da"))
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	info.add_theme_constant_override("outline_size", 4)
	add_child(info)

	feed = VBoxContainer.new()
	_place(feed, 1, 0, -470, 60)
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
	help.add_theme_stylebox_override("panel", _box(Color(0.08, 0.07, 0.11, 0.95)))
	_place(help, 0.5, 0.5, -360, -300)
	help.custom_minimum_size = Vector2(720, 0)
	help.visible = false
	add_child(help)
	var ht := Label.new()
	ht.autowrap_mode = TextServer.AUTOWRAP_WORD
	ht.text = _help_text()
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


func _help_text() -> String:
	var need := int(Config.f("authority_to_win", 30))
	var t := """HOW TO PLAY  (you are %s)

Win by destroying the enemy leader, or by reaching %d Authority. For the first %d minutes nobody can cross the stream; the land bridge rises in the second half, with six ruins on it. Deep water drowns units, and falls of %d blocks or more hurt.

Camera: W A S D or arrows, Q / E or middle mouse to rotate, wheel to zoom, Shift to go faster.
Select: click or drag. Double-click selects every unit of that type on screen.
Orders: right-click ground to move, an enemy to attack. With miners selected, right-click a block to mine it.
Z  Dig / Mine: with miners selected, hold left click to mark blocks for them. Without miners, dig by hand within %d blocks (only wood can be gathered by hand).
X  Place blocks (1 Wood each) within %d blocks of your things.   B  Build.   H  Change what hatches.
1-6  Abilities of the selected leader or units. Esc cancels.
Wood comes from tree trunks, Stone from stone, Gold from gold ore. Miners carry 5 and walk home to drop it off. Ruin stone gives relics or Gold.
""" % [Match.FACTION_NAMES[m.my_faction], need, int(Config.f("grace_seconds", 300) / 60.0),
		int(Config.f("fall_damage_from_blocks", 5)), int(Config.f("edit_range_from_own_things", 3)), int(Config.f("edit_range_from_own_things", 3))]
	if m.my_faction == 0:
		t += """
THE CARNIVOROUS QUEEN: she does the fighting and evolves by feeding (2, 4 and 7 Feeding). Chrysalises (20 Wood, 10 Stone) lay Eggs that hatch into Larvae (weak fighters, food) or Worker Larvae (miners, drop off at a Chrysalis).
1 Ensnare: cocoon a nearby enemy unit; it hatches as your Larvae.  2 Verdant Voracity: teleport to the Larvae nearest the cursor and eat it.  3 Law of Nature: eat a nearby Larvae to heal.
She moves faster at night, in rain, and alone on forest ground. She can't use relics: Nest them into Eggs or break them for resources."""
	else:
		t += """
THE BRIARED FLOWER: Blooming Briars crawl on dirt and creep and fire Thistle Barrages. Thorns are ammo and armor; at 0 Thorns a Briar turns Frenzied and lashes in melee. Briar units can only move on dirt, jungle ground and creep, which Thorned Saplings spread.
Prickly Thickets (20 Wood, on creep next to a Sapling or Briar) grow Thorned Saplings or Root Saplings (miners). V plants a Thorn Seed (10 Wood): your soldiers. Two idle Seeds side by side bloom into a second Briar.
1 Barrage  2 Clear Structures  3 Sun Eater  4 Consume Thicket.  Saplings: 1 Burst next to an enemy.
Pollination: Saplings in 4+ zones give 1 Authority a minute, 7+ give 2. Rain regrows Thorns."""
	return t


func _mode_button(row: HBoxContainer, text: String, mode: int) -> void:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 38)
	b.pressed.connect(func(): m.set_mode(mode))
	row.add_child(b)
	mode_buttons[mode] = b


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
	var f := m.my_faction
	var p: Dictionary = m.players[f]
	var e: Dictionary = m.players[1 - f]
	if p.is_empty():
		return
	var phase := ""
	if m.in_grace():
		var left := m.grace_left()
		phase = "GRACE  %d:%02d" % [int(left) / 60, int(left) % 60]
	else:
		phase = "WAR"
	var clock := "%d:%02d" % [int(m.time) / 60, int(m.time) % 60]
	var weather := "Rain" if m.raining else "Clear"
	var day := "Night" if m.is_night_at(m.time) else "Day"
	var need := int(Config.f("authority_to_win", 30))
	top.text = "%s  ·  %s  ·  %s, %s  ·  Authority: you %d, enemy %d (of %d)" % [phase, clock, day, weather, int(p.authority), int(e.get("authority", 0)), need]

	var pop := 0
	for s in m.state.values():
		if s.faction == f and Match.is_mobile_kind(s.kind):
			pop += 1
	var txt := "%s\nWood %d   Stone %d   Gold %d\nPopulation %d / %d" % [Match.FACTION_NAMES[f], int(p.wood), int(p.stone), int(p.gold), pop, int(Config.f("population_cap", 30))]
	if f == 0:
		var th := Config.a("feeding_thresholds", [2, 4, 7])
		txt += "\nStage %d: %s\nVoracity %d / %d\nFeeding %d / %d" % [int(p.stage) + 1, Match.STAGE_NAMES[int(p.stage)], int(p.voracity), int(Config.f("voracity_max", 15)), int(p.feeding), int(th[th.size() - 1])]
		if not p.mutations.is_empty():
			txt += "\nMutations: " + ", ".join(p.mutations)
		var lid: int = m.leader_id[0]
		if m.state.has(lid):
			txt += "\nQueen HP %d / %d" % [int(m.state[lid].hp), int(m.state[lid].maxhp)]
	else:
		var briars := []
		for s in m.state.values():
			if s.kind == Match.Kind.BRIAR:
				briars.append("%d Thorns, %d HP" % [int(s.extra), int(s.hp)] if s.extra > 0 else "Frenzied, %d HP" % int(s.hp))
		txt += "\nBriars: " + ("; ".join(briars) if not briars.is_empty() else "none")
		txt += "\nPollination: Saplings in %d zones" % int(p.get("zones", 0))
	res_label.text = txt
	hatch_button.text = "H  Hatch: %s" % Match.HATCH_NAMES[f][int(p.hatch)]
	for k in mode_buttons:
		mode_buttons[k].button_pressed = m.mode == k

	_update_side(p)
	_update_abilities()

	var lines := []
	if not m.selected.is_empty():
		var counts := {}
		for id in m.selected:
			if m.state.has(id):
				var n: String = Match.KIND_NAMES[m.state[id].kind]
				counts[n] = counts.get(n, 0) + 1
		var parts := []
		for n in counts:
			parts.append("%d %s" % [counts[n], n])
		lines.append("Selected: " + ", ".join(parts))
	if m.state.has(m.sel_building):
		var b: Dictionary = m.state[m.sel_building]
		lines.append("%s  %d / %d HP  ·  next %s in %d%%" % [Match.KIND_NAMES[b.kind], int(b.hp), int(b.maxhp), "Egg" if b.kind == Match.Kind.CHRYSALIS else "Sapling", int(b.extra * 100)])
	if m.mode == Match.Mode.BUILD or m.mode == Match.Mode.SEED:
		var err: String = m.get_meta("hover_error", "")
		if err != "":
			lines.append(err)
	if m.solo:
		lines.append("Solo test: the other side has no player.")
	info.text = "\n".join(lines)


func _update_side(p: Dictionary) -> void:
	var sig := str(p.relics) + str(p.get("offers", []))
	if sig == side_sig:
		return
	side_sig = sig
	for c in side_panel.get_children():
		c.queue_free()
	var offers: Array = p.get("offers", [])
	if not offers.is_empty():
		var l := Label.new()
		l.text = "Choose a Mutation:"
		l.add_theme_color_override("font_color", Color("f0c987"))
		side_panel.add_child(l)
		for i in offers.size():
			var b := Button.new()
			var mi := Match.MUTATIONS.find(offers[i])
			b.text = offers[i]
			b.tooltip_text = Match.MUTATION_TEXT[mi] if mi >= 0 else ""
			b.focus_mode = Control.FOCUS_NONE
			var idx := i
			b.pressed.connect(func(): Net.send_command("mutation", [idx]))
			side_panel.add_child(b)
	var relics: Array = p.relics
	if not relics.is_empty():
		var l := Label.new()
		l.text = "Relics:"
		l.add_theme_color_override("font_color", Color("f0c987"))
		side_panel.add_child(l)
		for i in relics.size():
			var r: int = relics[i]
			var row := HBoxContainer.new()
			side_panel.add_child(row)
			var name := Label.new()
			name.text = Match.RELIC_NAMES[r]
			name.tooltip_text = Match.RELIC_TEXT[r]
			name.mouse_filter = Control.MOUSE_FILTER_STOP
			name.custom_minimum_size = Vector2(150, 0)
			row.add_child(name)
			var acts := []
			if m.my_faction == 1:
				acts.append(["Use", "use"])
			else:
				acts.append(["Nest", "nest"])
				if "Thoracic Hinges" in p.mutations:
					acts.append(["Hinges", "hinges"])
			acts.append(["Break", "break"])
			for a in acts:
				var b := Button.new()
				b.text = a[0]
				b.focus_mode = Control.FOCUS_NONE
				var idx := i
				var act: String = a[1]
				b.pressed.connect(func(): m.use_relic(idx, act))
				row.add_child(b)


func _update_abilities() -> void:
	var abl := m.selection_abilities()
	var sig := ""
	for a in abl:
		sig += a.name + str(a.ready) + "|"
	if sig == ability_sig:
		return
	ability_sig = sig
	for c in ability_row.get_children():
		c.queue_free()
	for i in abl.size():
		var a: Dictionary = abl[i]
		var b := Button.new()
		b.text = "%d  %s  (%s)" % [i + 1, a.name, a.cost]
		b.disabled = not a.ready
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 36)
		b.pressed.connect(func(): m.use_ability(a))
		ability_row.add_child(b)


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
	while feed.get_child_count() > 7:
		var old := feed.get_child(0)
		feed.remove_child(old)
		old.queue_free()
	var tw := l.create_tween()
	tw.tween_interval(8.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.5)
	tw.tween_callback(l.queue_free)


func _on_ended(winner: int) -> void:
	over_panel.visible = true
	if winner == -1:
		over_label.text = "Draw."
	elif winner == m.my_faction:
		over_label.text = "Victory!\n%s wins." % Match.FACTION_NAMES[winner]
	else:
		over_label.text = "Defeat.\n%s wins." % Match.FACTION_NAMES[winner]
