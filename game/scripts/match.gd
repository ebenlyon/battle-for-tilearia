class_name Match
extends Node3D
## One match. On the host this runs the simulation; on the joining player it
## draws snapshots from the host. Both sides handle input, fog of war and visuals.

signal event_message(text: String, color: Color)
signal ended(winner: int)

enum Kind { DRONE, BRIARLING, QUEEN, BRIAR, POD }
const KIND_NAMES := ["Lavender Drone", "Briarling", "The Lavender Queen", "The Briar Flower", "Seed Pod"]
const FACTION_NAMES := ["The Lavender Queen", "The Briared Flowers"]
const FACTION_COLORS := [Color("d7c3ef"), Color("f08a52")]
enum Mode { COMMAND, DIG, BUILD, PLANT }

class Ent:
	var id := 0
	var kind := 0
	var faction := 0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var hp := 100.0
	var maxhp := 100.0
	var radius := 0.5
	var goal := Vector2i(-1, -1)
	var flow: PackedInt32Array = PackedInt32Array()
	var target_id := -1
	var ordered_target := false
	var attack_cd := 0.0
	var moving := false
	var age := 0.0
	var stuck_t := 0.0

var world: VoxelWorld
var terrain: Terrain
var rts: RTSCamera
var is_host := true
var my_faction := 0
var solo := false

# ---- simulation state (authoritative on the host, mirrored on the client)
var ents := {}               # host only: id -> Ent
var next_id := 1
var time := 0.0
var resources := [0.0, 0.0]
var queue := [0, 0]
var queue_t := [0.0, 0.0]
var spawn_point := [-1, -1]
var leader_id := [-1, -1]
var raining := false
var rain_until := 0.0
var next_rain_check := 0.0
var bridge_layers := 0
var war_declared := false
var over := false
var blocked := PackedByteArray()
var flow_cache := {}
var flow_cache_t := 0.0
var snapshot_t := 0.0

# ---- render state (both sides): id -> Dictionary
var state := {}
var views := {}              # id -> Node3D

# ---- local player
var mode := Mode.COMMAND
var selected := {}           # id -> true
var vis := PackedByteArray()
var fog_t := 0.0
var night_amt := 0.0
var rain_amt := 0.0
var was_night := false
var drag_start := Vector2.ZERO
var dragging := false
var dig_hold := false
var dig_cd := 0.0
var hover_box: MeshInstance3D
var sun: DirectionalLight3D
var env: Environment
var rain_fx: CPUParticles3D
var select_rect: ColorRect


func setup(faction: int, host: bool, solo_mode: bool) -> void:
	add_to_group("match")
	my_faction = faction
	is_host = host
	solo = solo_mode
	world = VoxelWorld.new()
	world.generate()
	blocked.resize(VoxelWorld.SX * VoxelWorld.SZ)
	vis.resize(VoxelWorld.SX * VoxelWorld.SZ)
	terrain = Terrain.new()
	add_child(terrain)
	terrain.setup(world)
	_setup_environment()
	rts = RTSCamera.new()
	rts.world = world
	add_child(rts)
	var home: Vector2i = VoxelWorld.QUEEN_POS if faction == 0 else VoxelWorld.BRIAR_POS
	var home_v := Vector3(home.x + (14 if faction == 0 else -14), VoxelWorld.GROUND + 1, home.y)
	rts.look_at_point(home_v, faction == 0)
	_setup_cursor()

	resources = [Config.f("start_resources", 100), Config.f("start_resources", 100)]
	next_rain_check = Config.f("rain_check_every_seconds", 300)
	if is_host:
		leader_id[0] = _spawn(Kind.QUEEN, 0, Vector3(VoxelWorld.QUEEN_POS.x + 0.5, 0, VoxelWorld.QUEEN_POS.y + 0.5))
		leader_id[1] = _spawn(Kind.BRIAR, 1, Vector3(VoxelWorld.BRIAR_POS.x + 0.5, 0, VoxelWorld.BRIAR_POS.y + 0.5))
		spawn_point = leader_id.duplicate()
		for f in 2:
			for i in 3:
				_spawn_unit_at_point(f)
	_build_state_from_ents()


# ================================================================= environment

func _setup_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	add_child(sun)
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("6fa8e8")
	sm.sky_horizon_color = Color("c4dcf2")
	sm.ground_horizon_color = Color("c4dcf2")
	sm.ground_bottom_color = Color("3a3550")
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_density = 0.002
	env.fog_light_color = Color("c4dcf2")
	we.environment = env
	add_child(we)
	rain_fx = CPUParticles3D.new()
	rain_fx.amount = 2500
	rain_fx.lifetime = 1.2
	rain_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_fx.emission_box_extents = Vector3(45, 1, 45)
	rain_fx.direction = Vector3(0.1, -1, 0)
	rain_fx.spread = 2.0
	rain_fx.initial_velocity_min = 28.0
	rain_fx.initial_velocity_max = 34.0
	rain_fx.gravity = Vector3(0, -10, 0)
	var drop := BoxMesh.new()
	drop.size = Vector3(0.03, 0.7, 0.03)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.75, 0.85, 1.0, 0.55)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = dm
	rain_fx.mesh = drop
	rain_fx.emitting = false
	add_child(rain_fx)


func _setup_cursor() -> void:
	hover_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.04, 1.04, 1.04)
	hover_box.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1, 1, 1, 0.25)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover_box.material_override = m
	hover_box.visible = false
	add_child(hover_box)


func is_night_at(t: float) -> bool:
	var every := Config.f("night_every_seconds", 600)
	return t >= every and fmod(t, every) < Config.f("night_duration_seconds", 180)


func grace_left() -> float:
	return maxf(0.0, Config.f("grace_seconds", 300) - time)


func in_grace() -> bool:
	return time < Config.f("grace_seconds", 300)


# ================================================================= main loop

func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	if is_host and not over:
		_sim(delta)
		_build_state_from_ents()
		snapshot_t -= delta
		if snapshot_t <= 0.0:
			snapshot_t = 0.1
			_send_snapshot()
	elif not is_host and not over:
		time += delta
	_update_views(delta)
	_update_atmosphere(delta)
	fog_t -= delta
	if fog_t <= 0.0:
		fog_t = 0.2
		_update_fog()
	_update_input(delta)


# ================================================================= host simulation

func _sim(dt: float) -> void:
	time += dt
	var income := Config.f("passive_income_per_second", 1) * dt
	resources[0] += income
	resources[1] += income

	# Land bridge rises during the end of the grace period.
	var grace := Config.f("grace_seconds", 300)
	var start := grace * Config.f("bridge_starts_at_grace_fraction", 0.5)
	var progress := clampf((time - start) / maxf(grace - start, 1.0), 0.0, 1.0)
	var want := int(floor(progress * world.bridge_layer_count()))
	while bridge_layers < want:
		Net.broadcast_bridge(bridge_layers)
		bridge_layers += 1
	if not war_declared and time >= grace:
		war_declared = true
		Net.broadcast_event("War has been declared! The land bridge is open.", -1)

	# Weather.
	if time >= next_rain_check:
		next_rain_check += Config.f("rain_check_every_seconds", 300)
		if randf() < Config.f("rain_chance", 0.5):
			raining = true
			rain_until = time + Config.f("rain_duration_seconds", 120)
			Net.broadcast_event("Rain rolls in. Vision is reduced.", -1)
	if raining and time >= rain_until:
		raining = false
		Net.broadcast_event("The rain clears.", -1)

	# Breeding.
	var breed_t := Config.f("unit_breed_seconds", 4)
	for f in 2:
		if queue[f] > 0:
			queue_t[f] += dt
			if queue_t[f] >= breed_t:
				queue_t[f] = 0.0
				queue[f] -= 1
				_spawn_unit_at_point(f)

	flow_cache_t -= dt
	if flow_cache_t <= 0.0:
		flow_cache.clear()
		flow_cache_t = 1.5

	var dead := []
	for e: Ent in ents.values():
		e.age += dt
		match e.kind:
			Kind.DRONE, Kind.BRIARLING:
				_sim_unit(e, dt)
			Kind.QUEEN, Kind.BRIAR:
				_sim_leader(e, dt)
		if e.hp <= 0.0:
			dead.append(e)
	for e: Ent in dead:
		_kill(e)


func _sim_leader(e: Ent, dt: float) -> void:
	if in_grace():
		return
	e.attack_cd -= dt
	var best: Ent = null
	var best_d := 6.0
	for o: Ent in ents.values():
		if o.faction != e.faction and (o.kind == Kind.DRONE or o.kind == Kind.BRIARLING):
			var d := _flat_dist(e.pos, o.pos)
			if d < best_d:
				best_d = d
				best = o
	if best:
		best.hp -= Config.f("leader_damage_per_second", 25) * dt


func _sim_unit(e: Ent, dt: float) -> void:
	var speed := Config.f("unit_speed", 4.5)
	var war := not in_grace()
	# Drop dead or invisible targets.
	if e.target_id != -1 and not ents.has(e.target_id):
		e.target_id = -1
		e.ordered_target = false
	# Look for enemies when idle.
	if war and e.target_id == -1 and e.flow.is_empty():
		var best_d := 9.0
		for o: Ent in ents.values():
			if o.faction != e.faction:
				var d := _flat_dist(e.pos, o.pos) - o.radius
				if d < best_d:
					best_d = d
					e.target_id = o.id
	var desired := Vector3.ZERO
	e.attack_cd -= dt
	if e.target_id != -1 and war:
		var t: Ent = ents[e.target_id]
		var d := _flat_dist(e.pos, t.pos)
		var reach := t.radius + e.radius + 0.9
		if d <= reach:
			e.flow = PackedInt32Array()
			e.yaw = atan2(t.pos.x - e.pos.x, t.pos.z - e.pos.z)
			t.hp -= Config.f("unit_damage_per_second", 12) * dt
		elif d < 7.0:
			desired = Vector3(t.pos.x - e.pos.x, 0, t.pos.z - e.pos.z).normalized()
		else:
			if not e.ordered_target and d > 14.0:
				e.target_id = -1
			else:
				var cell := Vector2i(int(t.pos.x), int(t.pos.z))
				e.flow = _flow_for(e.faction, cell)
				e.goal = cell
				desired = _flow_dir(e)
	elif not e.flow.is_empty():
		desired = _flow_dir(e)
		if desired == Vector3.ZERO:
			e.flow = PackedInt32Array()
	# Separation from friends.
	var push := Vector3.ZERO
	for o: Ent in ents.values():
		if o == e or (o.kind != Kind.DRONE and o.kind != Kind.BRIARLING):
			continue
		var dx := e.pos.x - o.pos.x
		var dz := e.pos.z - o.pos.z
		var dd := dx * dx + dz * dz
		if dd < 0.81 and dd > 0.0001:
			push += Vector3(dx, 0, dz) / sqrt(dd) * (0.9 - sqrt(dd))
	var vel := desired * speed + push * 3.0
	e.moving = desired != Vector3.ZERO
	if e.moving:
		e.yaw = lerp_angle(e.yaw, atan2(desired.x, desired.z), clampf(dt * 10.0, 0.0, 1.0))
	if vel.length_squared() > 0.0001:
		_try_move(e, vel * dt)
	var gy := world.ground_y_at(e.pos)
	e.pos.y = lerpf(e.pos.y, gy, clampf(dt * 12.0, 0.0, 1.0)) if absf(e.pos.y - gy) < 4.0 else gy


func _try_move(e: Ent, step: Vector3) -> void:
	var from := Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var nx := e.pos.x + step.x
	if _can_step(e.faction, from, Vector2i(int(floor(nx)), from.y)):
		e.pos.x = nx
	from = Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var nz := e.pos.z + step.z
	if _can_step(e.faction, from, Vector2i(from.x, int(floor(nz)))):
		e.pos.z = nz


func _can_step(faction: int, a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	var hb := world.walk_height(b.x, b.y)
	if hb < 0 or blocked[b.y * VoxelWorld.SX + b.x]:
		return false
	if in_grace() and VoxelWorld.side_of(b.x + 0.5, b.y + 0.5) != faction:
		return false
	var ha := world.walk_height(a.x, a.y)
	if ha < 0:
		return true  # let stuck units escape
	return hb - ha <= 1 and ha - hb <= 3


func _flow_dir(e: Ent) -> Vector3:
	var c := Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var sx := VoxelWorld.SX
	if c.x < 0 or c.y < 0 or c.x >= sx or c.y >= VoxelWorld.SZ:
		return Vector3.ZERO
	var here := e.flow[c.y * sx + c.x]
	if here == 0:
		var to_goal := Vector3(e.goal.x + 0.5 - e.pos.x, 0, e.goal.y + 0.5 - e.pos.z)
		if to_goal.length() < 0.35 or e.goal == Vector2i(-1, -1):
			return Vector3.ZERO
		return to_goal.normalized()
	if here < 0:
		return Vector3.ZERO
	var best := c
	var best_d := float(here)
	for dz in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dz == 0:
				continue
			var n := Vector2i(c.x + dx, c.y + dz)
			if n.x < 0 or n.y < 0 or n.x >= sx or n.y >= VoxelWorld.SZ:
				continue
			var nd := float(e.flow[n.y * sx + n.x])
			if nd < 0.0:
				continue
			if dx != 0 and dz != 0:
				if e.flow[c.y * sx + n.x] < 0 or e.flow[n.y * sx + c.x] < 0:
					continue
				nd -= 0.5  # prefer diagonals on ties so paths look smoother
			if nd < best_d:
				best_d = nd
				best = n
	if best == c:
		return Vector3.ZERO
	return Vector3(best.x + 0.5 - e.pos.x, 0, best.y + 0.5 - e.pos.z).normalized()


## Breadth-first distance field toward a goal cell, shared by units with the same goal.
func _flow_for(faction: int, goal: Vector2i) -> PackedInt32Array:
	var key := Vector3i(faction, goal.x, goal.y)
	if flow_cache.has(key):
		return flow_cache[key]
	var sx := VoxelWorld.SX
	var sz := VoxelWorld.SZ
	var dist := PackedInt32Array()
	dist.resize(sx * sz)
	dist.fill(-1)
	var q := PackedInt32Array()
	goal.x = clampi(goal.x, 0, sx - 1)
	goal.y = clampi(goal.y, 0, sz - 1)
	var gi := goal.y * sx + goal.x
	if world.walk_h[gi] >= 0 and not blocked[gi]:
		dist[gi] = 0
		q.append(gi)
	else:
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var x := goal.x + dx
				var z := goal.y + dz
				if x < 0 or z < 0 or x >= sx or z >= sz:
					continue
				var i := z * sx + x
				if world.walk_h[i] >= 0 and not blocked[i]:
					dist[i] = 0
					q.append(i)
	var grace := in_grace()
	var head := 0
	var wh := world.walk_h
	while head < q.size():
		var b := q[head]
		head += 1
		var bx := b % sx
		var bz := b / sx
		var hb := wh[b]
		var db := dist[b]
		for k in 4:
			var ax := bx
			var az := bz
			if k == 0: ax -= 1
			elif k == 1: ax += 1
			elif k == 2: az -= 1
			else: az += 1
			if ax < 0 or az < 0 or ax >= sx or az >= sz:
				continue
			var a := az * sx + ax
			if dist[a] != -1 or blocked[a]:
				continue
			var ha := wh[a]
			if ha < 0 or hb - ha > 1 or ha - hb > 3:
				continue
			if grace and VoxelWorld.side_of(ax + 0.5, az + 0.5) != faction:
				continue
			dist[a] = db + 1
			q.append(a)
	flow_cache[key] = dist
	return dist


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _spawn(kind: int, faction: int, pos: Vector3) -> int:
	var e := Ent.new()
	e.id = next_id
	next_id += 1
	e.kind = kind
	e.faction = faction
	e.pos = pos
	e.pos.y = world.ground_y_at(pos)
	e.yaw = PI * 0.5 if faction == 0 else -PI * 0.5
	match kind:
		Kind.QUEEN, Kind.BRIAR:
			e.maxhp = Config.f("leader_hp", 1500)
			e.radius = 2.5
		Kind.POD:
			e.maxhp = Config.f("seed_pod_hp", 200)
			e.radius = 0.8
		_:
			e.maxhp = Config.f("unit_hp", 100)
			e.radius = 0.45
	e.hp = e.maxhp
	ents[e.id] = e
	if kind == Kind.QUEEN or kind == Kind.BRIAR or kind == Kind.POD:
		_rebuild_blocked()
	return e.id


func _spawn_unit_at_point(f: int) -> void:
	var sp: int = spawn_point[f]
	if not ents.has(sp):
		sp = leader_id[f]
		spawn_point[f] = sp
	if not ents.has(sp):
		return
	var src: Ent = ents[sp]
	var kind := Kind.DRONE if f == 0 else Kind.BRIARLING
	var toward := 1.0 if f == 0 else -1.0
	for attempt in 24:
		var ang := randf_range(-1.2, 1.2) + (0.0 if attempt < 12 else randf() * TAU)
		var r := src.radius + 1.2 + attempt * 0.15
		var p := src.pos + Vector3(cos(ang) * r * toward, 0, sin(ang) * r)
		var c := Vector2i(int(floor(p.x)), int(floor(p.z)))
		if world.walk_height(c.x, c.y) >= 0 and not blocked[c.y * VoxelWorld.SX + c.x]:
			_spawn(kind, f, p)
			return


func _kill(e: Ent) -> void:
	ents.erase(e.id)
	if e.kind == Kind.POD or e.kind == Kind.QUEEN or e.kind == Kind.BRIAR:
		_rebuild_blocked()
	if e.kind == Kind.POD:
		Net.broadcast_event("A Briar seed pod was destroyed.", e.faction)
	if (e.kind == Kind.QUEEN or e.kind == Kind.BRIAR) and not over:
		Net.broadcast_game_over(1 - e.faction)


func _rebuild_blocked() -> void:
	blocked.fill(0)
	for e: Ent in ents.values():
		if e.kind == Kind.QUEEN or e.kind == Kind.BRIAR or e.kind == Kind.POD:
			var r := e.radius - 0.3
			for dz in range(-3, 4):
				for dx in range(-3, 4):
					var x := int(floor(e.pos.x)) + dx
					var z := int(floor(e.pos.z)) + dz
					if x >= 0 and z >= 0 and x < VoxelWorld.SX and z < VoxelWorld.SZ:
						if Vector2(x + 0.5 - e.pos.x, z + 0.5 - e.pos.z).length() <= r:
							blocked[z * VoxelWorld.SX + x] = 1


# ================================================================= commands (host)

func handle_command(faction: int, kind: String, args: Array) -> void:
	if over:
		return
	match kind:
		"move":
			var cell := Vector2i(int(args[1]), int(args[2]))
			var flow := _flow_for(faction, cell)
			for id in args[0]:
				if ents.has(id) and ents[id].faction == faction and _is_unit(ents[id]):
					var e: Ent = ents[id]
					e.flow = flow
					e.goal = cell
					e.target_id = -1
					e.ordered_target = false
		"attack":
			var tid := int(args[1])
			if not ents.has(tid) or ents[tid].faction == faction:
				return
			for id in args[0]:
				if ents.has(id) and ents[id].faction == faction and _is_unit(ents[id]):
					ents[id].target_id = tid
					ents[id].ordered_target = true
					ents[id].flow = PackedInt32Array()
		"breed":
			var cost := Config.f("unit_cost", 20)
			if resources[faction] >= cost:
				resources[faction] -= cost
				queue[faction] += 1
		"dig":
			_cmd_dig(faction, Vector3i(args[0], args[1], args[2]))
		"place":
			_cmd_place(faction, Vector3i(args[0], args[1], args[2]))
		"plant":
			_cmd_plant(faction, Vector2i(args[0], args[1]))
		"spawnpoint":
			var id := int(args[0])
			if ents.has(id) and ents[id].faction == faction and (ents[id].kind == Kind.POD or id == leader_id[faction]):
				spawn_point[faction] = id


func _is_unit(e: Ent) -> bool:
	return e.kind == Kind.DRONE or e.kind == Kind.BRIARLING


func can_edit_at(faction: int, p: Vector3i, placing: bool) -> String:
	if p.y < 1 or not world.in_bounds(p.x, p.y, p.z):
		return "Out of bounds."
	if in_grace():
		if VoxelWorld.side_of(p.x + 0.5, p.z + 0.5) != faction:
			return "You can't reach across the stream during the grace period."
		if placing and VoxelWorld.in_stream_zone(p.x + 0.5, p.z + 0.5):
			return "You can't build into the stream during the grace period."
	var range_ok := false
	var r := Config.f("edit_range_from_own_things", 12)
	for s in state.values():
		if s.faction == faction and Vector2(s.pos.x - p.x - 0.5, s.pos.z - p.z - 0.5).length() <= r + (3.0 if s.kind == Kind.QUEEN or s.kind == Kind.BRIAR else 0.0):
			range_ok = true
			break
	if not range_ok:
		return "Too far from your creatures."
	return ""


func _cmd_dig(faction: int, p: Vector3i) -> void:
	var id := world.get_block(p.x, p.y, p.z)
	if Blocks.indestructible(id, Config.b("bridge_destructible", false)):
		return
	if can_edit_at(faction, p, false) != "":
		return
	resources[faction] += Blocks.YIELD[id]
	Net.broadcast_edits(PackedInt32Array([p.x, p.y, p.z, Blocks.AIR]))


func _cmd_place(faction: int, p: Vector3i) -> void:
	if world.get_block(p.x, p.y, p.z) != Blocks.AIR:
		return
	var cost := Config.f("block_place_cost", 1)
	if resources[faction] < cost or can_edit_at(faction, p, true) != "":
		return
	var col := p.z * VoxelWorld.SX + p.x
	if blocked[col]:
		return
	resources[faction] -= cost
	Net.broadcast_edits(PackedInt32Array([p.x, p.y, p.z, Blocks.BUILT_QUEEN if faction == 0 else Blocks.BUILT_BRIAR]))


func _cmd_plant(faction: int, c: Vector2i) -> void:
	if faction != 1:
		return
	var cost := Config.f("seed_pod_cost", 50)
	if resources[faction] < cost:
		return
	if world.walk_height(c.x, c.y) < 0 or VoxelWorld.side_of(c.x + 0.5, c.y + 0.5) != faction:
		return
	for e: Ent in ents.values():
		if _flat_dist(e.pos, Vector3(c.x + 0.5, 0, c.y + 0.5)) < e.radius + 1.5 and not _is_unit(e):
			return
	resources[faction] -= cost
	_spawn(Kind.POD, faction, Vector3(c.x + 0.5, 0, c.y + 0.5))
	Net.broadcast_event("A seed pod has been planted.", faction)


# ================================================================= edits & events (both sides)

func apply_edits(edits: PackedInt32Array) -> void:
	for i in range(0, edits.size(), 4):
		world.set_block(edits[i], edits[i + 1], edits[i + 2], edits[i + 3])
		terrain.mark_dirty(edits[i], edits[i + 2])
	if is_host:
		flow_cache.clear()


func apply_bridge_layer(layer: int) -> void:
	var changed := world.raise_bridge_layer(layer)
	for c: Vector3i in changed:
		terrain.mark_dirty(c.x, c.z)
	if is_host:
		flow_cache.clear()
		bridge_layers = maxi(bridge_layers, layer + 1)
	if layer == 0:
		show_event("The land bridge begins to rise from the stream.", -1)


func show_event(text: String, faction: int) -> void:
	if faction != -1 and faction != my_faction and text.begins_with("A seed pod has been planted"):
		return  # don't reveal enemy plantings
	var col: Color = Color.WHITE if faction == -1 else FACTION_COLORS[faction]
	event_message.emit(text, col)


func game_over(winner: int) -> void:
	if over:
		return
	over = true
	ended.emit(winner)


# ================================================================= snapshots

func _build_state_from_ents() -> void:
	var seen := {}
	for e: Ent in ents.values():
		seen[e.id] = true
		var flags := 0
		if e.moving:
			flags |= 1
		if e.kind == Kind.POD and e.age >= Config.f("seed_pod_grow_seconds", 15):
			flags |= 2
		var s: Dictionary = state.get(e.id, {})
		s["kind"] = e.kind
		s["faction"] = e.faction
		s["pos"] = e.pos
		s["target"] = e.pos
		s["yaw"] = e.yaw
		s["hp"] = e.hp
		s["maxhp"] = e.maxhp
		s["flags"] = flags
		state[e.id] = s
	for id in state.keys():
		if not seen.has(id):
			state.erase(id)


func _send_snapshot() -> void:
	var header := PackedFloat32Array([time, resources[0], resources[1], 1.0 if raining else 0.0,
		queue[0], queue[1], spawn_point[0], spawn_point[1], bridge_layers])
	var arr := PackedFloat32Array()
	for e: Ent in ents.values():
		var s: Dictionary = state[e.id]
		arr.append_array([e.id, e.kind, e.faction, e.pos.x, e.pos.y, e.pos.z, e.yaw, e.hp, e.maxhp, s.flags])
	Net.send_snapshot(header, arr)


func apply_snapshot(header: PackedFloat32Array, arr: PackedFloat32Array) -> void:
	if is_host:
		return
	time = header[0]
	resources = [header[1], header[2]]
	raining = header[3] > 0.5
	queue = [int(header[4]), int(header[5])]
	spawn_point = [int(header[6]), int(header[7])]
	var seen := {}
	for i in range(0, arr.size(), 10):
		var id := int(arr[i])
		seen[id] = true
		var s: Dictionary = state.get(id, {})
		var p := Vector3(arr[i + 3], arr[i + 4], arr[i + 5])
		if not s.has("pos"):
			s["pos"] = p
		s["target"] = p
		s["kind"] = int(arr[i + 1])
		s["faction"] = int(arr[i + 2])
		s["yaw"] = arr[i + 6]
		s["hp"] = arr[i + 7]
		s["maxhp"] = arr[i + 8]
		s["flags"] = int(arr[i + 9])
		state[id] = s
		if s.kind == Kind.QUEEN or s.kind == Kind.BRIAR:
			leader_id[s.faction] = id
	for id in state.keys():
		if not seen.has(id):
			state.erase(id)


# ================================================================= views

func _update_views(delta: float) -> void:
	for id in views.keys():
		if not state.has(id):
			views[id].queue_free()
			views.erase(id)
			selected.erase(id)
	for id in state:
		var s: Dictionary = state[id]
		if not is_host:
			s.pos = s.pos.lerp(s.target, clampf(delta * 12.0, 0.0, 1.0))
		var v: Node3D = views.get(id)
		if v == null:
			v = _make_view(s)
			views[id] = v
			add_child(v)
		v.position = s.pos
		var model: Node3D = v.get_node("Model")
		model.rotation.y = lerp_angle(model.rotation.y, s.yaw, clampf(delta * 10.0, 0.0, 1.0))
		if s.flags & 1:
			model.position.y = absf(sin(time * 9.0 + id)) * 0.12
		else:
			model.position.y = 0.0
		if s.kind == Kind.POD:
			var grow := 1.0 if s.flags & 2 else 0.5
			model.scale = model.scale.lerp(Vector3.ONE * grow, delta * 2.0)
		# Hide enemies outside your vision.
		var visible_now := true
		if s.faction != my_faction:
			var cx := clampi(int(s.pos.x), 0, VoxelWorld.SX - 1)
			var cz := clampi(int(s.pos.z), 0, VoxelWorld.SZ - 1)
			visible_now = vis[cz * VoxelWorld.SX + cx] == 1
		v.visible = visible_now
		v.get_node("Ring").visible = selected.has(id) or (s.kind != Kind.DRONE and s.kind != Kind.BRIARLING and id == spawn_point[my_faction])
		var bar: Node3D = v.get_node("Bar")
		var frac := clampf(s.hp / maxf(s.maxhp, 1.0), 0.0, 1.0)
		bar.visible = frac < 0.999 or selected.has(id)
		bar.get_node("Fill").scale.x = maxf(frac, 0.001)
		bar.get_node("Fill").position.x = -(1.0 - frac) * 0.5 * bar.get_meta("w")


func _make_view(s: Dictionary) -> Node3D:
	var v := Node3D.new()
	var model := Node3D.new()
	model.name = "Model"
	v.add_child(model)
	var height := 2.2
	var ring_r := 0.6
	match s.kind:
		Kind.DRONE:
			Models.lavender_drone(model)
		Kind.BRIARLING:
			Models.briarling(model)
		Kind.QUEEN:
			Models.lavender_queen(model)
			height = 8.5
			ring_r = 3.0
		Kind.BRIAR:
			Models.briar_mother(model)
			height = 10.5
			ring_r = 3.0
		Kind.POD:
			Models.seed_pod(model)
			height = 2.0
			ring_r = 1.1
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = ring_r - 0.08
	tm.outer_radius = ring_r
	ring.mesh = tm
	ring.material_override = Models.mat(FACTION_COLORS[s.faction], 2.0)
	ring.position.y = 0.08
	ring.visible = false
	v.add_child(ring)
	var w := 1.0 if height < 3.0 else 3.0
	var bar := Node3D.new()
	bar.name = "Bar"
	bar.set_meta("w", w)
	bar.position.y = height
	v.add_child(bar)
	var bg := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, 0.12)
	bg.mesh = qm
	var bgm := StandardMaterial3D.new()
	bgm.albedo_color = Color(0.1, 0.1, 0.1)
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	bg.material_override = bgm
	bar.add_child(bg)
	var fill := MeshInstance3D.new()
	fill.name = "Fill"
	var qf := QuadMesh.new()
	qf.size = Vector2(w, 0.1)
	fill.mesh = qf
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("6fdc6f") if s.faction == my_faction else Color("e05050")
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.render_priority = 1
	fill.material_override = fm
	bar.add_child(fill)
	return v


# ================================================================= fog of war, night, rain

func vision_radius() -> float:
	var r := lerpf(Config.f("vision_day", 16), Config.f("vision_night", 8), night_amt)
	return r * lerpf(1.0, Config.f("vision_rain_multiplier", 0.8), rain_amt)


func _update_fog() -> void:
	vis.fill(0)
	var base := vision_radius()
	var sx := VoxelWorld.SX
	var sz := VoxelWorld.SZ
	for s in state.values():
		if s.faction != my_faction:
			continue
		var r := base
		if s.kind == Kind.QUEEN or s.kind == Kind.BRIAR:
			r += 6.0
		elif s.kind == Kind.POD:
			r *= 0.6
		var cx := int(s.pos.x)
		var cz := int(s.pos.z)
		var ri := int(ceil(r))
		var r2 := r * r
		for dz in range(-ri, ri + 1):
			var z := cz + dz
			if z < 0 or z >= sz:
				continue
			var row := z * sx
			for dx in range(-ri, ri + 1):
				var x := cx + dx
				if x >= 0 and x < sx and dx * dx + dz * dz <= r2:
					vis[row + x] = 1
	terrain.update_fog(vis)


func _update_atmosphere(delta: float) -> void:
	var night := is_night_at(time)
	if night != was_night:
		was_night = night
		event_message.emit("Night falls. Your creatures can see less." if night else "Dawn breaks.", Color("b7c4ff"))
	night_amt = move_toward(night_amt, 1.0 if night else 0.0, delta / 8.0)
	rain_amt = move_toward(rain_amt, 1.0 if raining else 0.0, delta / 5.0)
	terrain.set_darkness(night_amt, rain_amt)
	sun.light_energy = lerpf(1.1, 0.12, night_amt) * lerpf(1.0, 0.6, rain_amt)
	sun.light_color = Color("fff4e0").lerp(Color("8fa0ff"), night_amt)
	env.ambient_light_energy = lerpf(0.7, 0.25, night_amt)
	var sm: ProceduralSkyMaterial = env.sky.sky_material
	var day_top := Color("6fa8e8").lerp(Color("6c7688"), rain_amt)
	var day_hor := Color("c4dcf2").lerp(Color("9aa3ad"), rain_amt)
	sm.sky_top_color = day_top.lerp(Color("0b0f24"), night_amt)
	sm.sky_horizon_color = day_hor.lerp(Color("1d2340"), night_amt)
	sm.ground_horizon_color = sm.sky_horizon_color
	env.fog_light_color = sm.sky_horizon_color
	env.fog_density = 0.002 + 0.01 * rain_amt
	rain_fx.emitting = rain_amt > 0.3
	rain_fx.global_position = rts.global_position + Vector3(0, 32, 0)


# ================================================================= input

func _update_input(delta: float) -> void:
	dig_cd -= delta
	hover_box.visible = false
	if over or _mouse_over_ui():
		return
	var hit := _ray_hit()
	if mode == Mode.DIG or mode == Mode.BUILD:
		if not hit.is_empty():
			var p: Vector3i = hit.pos
			if mode == Mode.BUILD:
				p += hit.normal
			hover_box.visible = true
			hover_box.position = Vector3(p) + Vector3(0.5, 0.5, 0.5)
			var ok := can_edit_at(my_faction, p, mode == Mode.BUILD) == ""
			if mode == Mode.DIG and Blocks.indestructible(hit.id, Config.b("bridge_destructible", false)):
				ok = false
			(hover_box.material_override as StandardMaterial3D).albedo_color = Color(0.4, 1, 0.5, 0.3) if ok else Color(1, 0.3, 0.3, 0.3)
			if dig_hold and dig_cd <= 0.0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				dig_cd = 0.12
				Net.send_command("dig" if mode == Mode.DIG else "place", [p.x, p.y, p.z])
	elif mode == Mode.PLANT and not hit.is_empty():
		hover_box.visible = true
		hover_box.position = Vector3(hit.pos) + Vector3(0.5, 1.5, 0.5)


func _mouse_over_ui() -> bool:
	return get_viewport().gui_get_hovered_control() != null


func _ray_hit() -> Dictionary:
	var mp := get_viewport().get_mouse_position()
	var cam := rts.cam
	return world.raycast(cam.project_ray_origin(mp), cam.project_ray_normal(mp))


func _unhandled_input(event: InputEvent) -> void:
	if over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1: set_mode(Mode.COMMAND)
			KEY_2: set_mode(Mode.DIG)
			KEY_3: set_mode(Mode.BUILD)
			KEY_4: set_mode(Mode.PLANT)
			KEY_SPACE: Net.send_command("breed", [])
			KEY_ESCAPE:
				if mode != Mode.COMMAND:
					set_mode(Mode.COMMAND)
				else:
					selected.clear()
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if mode == Mode.COMMAND:
					dragging = true
					drag_start = event.position
				elif mode == Mode.DIG or mode == Mode.BUILD:
					dig_hold = true
					dig_cd = 0.0
				elif mode == Mode.PLANT:
					var hit := _ray_hit()
					if not hit.is_empty():
						Net.send_command("plant", [hit.pos.x, hit.pos.z])
			else:
				dig_hold = false
				if dragging:
					dragging = false
					_finish_selection(drag_start, event.position, event.shift_pressed)
				if select_rect:
					select_rect.visible = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_order(event.position)
	elif event is InputEventMouseMotion and dragging and select_rect:
		var a: Vector2 = drag_start
		var b: Vector2 = event.position
		select_rect.position = Vector2(minf(a.x, b.x), minf(a.y, b.y))
		select_rect.size = (a - b).abs()
		select_rect.visible = select_rect.size.length() > 6.0


func set_mode(m: int) -> void:
	if m == Mode.PLANT and my_faction != 1:
		event_message.emit("Only the Briared Flowers can plant seed pods.", Color.GRAY)
		return
	mode = m


func _screen_pos(s: Dictionary) -> Vector2:
	var p: Vector3 = s.pos + Vector3(0, 1.0, 0)
	if rts.cam.is_position_behind(p):
		return Vector2(-9999, -9999)
	return rts.cam.unproject_position(p)


func _entity_at_screen(p: Vector2) -> int:
	var best := -1
	var best_d := 28.0
	for id in state:
		var s: Dictionary = state[id]
		if not views.has(id) or not views[id].visible:
			continue
		var big: bool = s.kind == Kind.QUEEN or s.kind == Kind.BRIAR
		var sp := _screen_pos(s)
		if big:
			sp = rts.cam.unproject_position(s.pos + Vector3(0, 4.0, 0))
		var d := sp.distance_to(p)
		var lim := 70.0 if big else 28.0
		if d < lim and d < best_d + (40.0 if big else 0.0):
			best_d = d
			best = id
	return best


func _finish_selection(a: Vector2, b: Vector2, add: bool) -> void:
	if not add:
		selected.clear()
	if a.distance_to(b) < 6.0:
		var id := _entity_at_screen(b)
		if id != -1 and state[id].faction == my_faction:
			var s: Dictionary = state[id]
			if s.kind == Kind.DRONE or s.kind == Kind.BRIARLING:
				selected[id] = true
			elif s.kind == Kind.POD or s.kind == Kind.BRIAR or s.kind == Kind.QUEEN:
				Net.send_command("spawnpoint", [id])
				if s.kind == Kind.POD:
					event_message.emit("New Briarlings will now grow from this seed pod.", FACTION_COLORS[1])
		return
	var r := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (a - b).abs())
	for id in state:
		var s: Dictionary = state[id]
		if s.faction == my_faction and (s.kind == Kind.DRONE or s.kind == Kind.BRIARLING):
			if r.has_point(_screen_pos(s)):
				selected[id] = true


func _order(p: Vector2) -> void:
	if selected.is_empty():
		return
	var ids := selected.keys()
	var target := _entity_at_screen(p)
	if target != -1 and state[target].faction != my_faction:
		Net.send_command("attack", [ids, target])
		return
	var hit := _ray_hit()
	if hit.is_empty():
		return
	Net.send_command("move", [ids, hit.pos.x, hit.pos.z])
