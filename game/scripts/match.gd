class_name Match
extends Node3D
## One match, following rulebook v0.1. On the host this runs the simulation; on the
## joining player it draws snapshots from the host. Both sides handle input, fog of war and visuals.

signal event_message(text: String, color: Color)
signal ended(winner: int)

enum Kind { QUEEN, BRIAR, LARVAE, WORKER, COCOON, EGG, CHRYSALIS, SAPLING, ROOT, SEED, THICKET }
const KIND_NAMES := ["The Carnivorous Queen", "Blooming Briar", "Larvae", "Worker Larvae", "Cocoon", "Egg",
	"Chrysalis", "Thorned Sapling", "Root Sapling", "Thorn Seed", "Prickly Thicket"]
const STAT_KEYS := ["queen", "briar", "larvae", "worker", "cocoon", "egg", "chrysalis", "sapling", "root", "seed", "thicket"]
const FACTION_NAMES := ["The Carnivorous Queen", "The Briared Flower"]
const FACTION_COLORS := [Color("d7c3ef"), Color("f08a52")]
const STAGE_NAMES := ["Lurker", "Stalker", "Cryptid Nightmare", "Apex Predator"]
enum Mode { COMMAND, DIG, PLACE, BUILD, SEED, TARGET }

enum Relic { HALBERD, SHIELD, HORN, WALL, RALLY, CHEST, STATUE, CHALICE }
const RELIC_NAMES := ["Iron Halberd", "Brass Shield", "War Horn", "Overgrown Wall", "Rally", "Locked Chest",
	"Statue of the Goddess", "Bejeweled Chalice"]
const RELIC_TEXT := ["Group deals +50% damage for 10 s", "Group takes 50% less damage for 10 s",
	"Group moves 50% faster for 15 s", "Raise a 5-block thorny wall at the cursor", "Reset your units' attack cooldowns",
	"Gain 2 Authority", "Group gets +1 Attack until the fight ends", "Gain 5 Gold and another relic"]

const MUTATIONS := ["Serrated Claws", "Membranous Wings", "Mandibles", "Abdomen", "Thoracic Hinges", "Scaphism", "Carapace"]
const MUTATION_TEXT := ["Kills give +2 Attack for 10 s, a speed burst and 1 Authority",
	"After a kill or Ensnare, leap up to 8 blocks (1 Voracity, +1 Authority)",
	"1 Voracity + 5 Gold (or 10 Wood/Stone): 10 damage to an adjacent enemy",
	"Ensnare cooldown drops to 3 s",
	"Break a relic: lay 2 Eggs and gain 1 Authority",
	"1 Voracity: eat a Larvae or cocoon for +1 Defense (20 s) and 1 Authority",
	"+10 max HP, heal 10, +2 Authority"]

const HATCH_NAMES := [["Larvae", "Worker Larvae", "Hold"], ["Thorned Sapling", "Root Sapling", "Hold"]]


class Ent:
	var id := 0
	var kind := 0
	var faction := 0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var hp := 10.0
	var maxhp := 10.0
	var radius := 0.45
	var goal := Vector2i(-1, -1)
	var flow: PackedInt32Array = PackedInt32Array()
	var target_id := -1
	var ordered_target := false
	var attack_cd := 0.0
	var moving := false
	var age := 0.0
	var timer := 0.0           # eggs/cocoons hatch, chrysalis/thicket produce, seeds bloom
	var owner_id := -1         # egg -> its chrysalis
	var orig_kind := -1        # cocoon -> what it was
	var orig_faction := -1
	var thorns := 0
	var thorn_buf := 0.0
	var cd := 0.0              # briar barrage ready time
	var buffs := {}            # name -> until time
	var killer := -1
	var drown_t := 0.0
	# miners
	var carry := [0, 0, 0]
	var job := Vector3i(-1, -1, -1)
	var task := ""             # "", "go", "dig", "return"
	var dig_t := 0.0
	var skip := {}             # mark -> until time
	var progress_t := 0.0
	var best_d := INF
	var burrowed := false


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
var players := [{}, {}]
var raining := false
var rain_until := 0.0
var next_rain_check := 0.0
var bridge_layers := 0
var ruins_built := false
var war_declared := false
var over := false
var blocked := PackedByteArray()
var creep := PackedByteArray()
var flow_cache := {}
var flow_cache_t := 0.0
var snapshot_t := 0.0
var creep_t := 0.0
var pollen_t := 0.0
var impacts := []            # pending barrage impacts {t, faction, pos, briar}
var water_queue := []
var water_t := 0.0
var creep_pending := PackedInt32Array()
var edits_pending := PackedInt32Array()

# ---- render state (both sides): id -> Dictionary
var state := {}
var views := {}              # id -> Node3D
var leader_id := [-1, -1]

# ---- local player
var mode := Mode.COMMAND
var build_kind := -1
var target_ability := ""
var selected := {}           # id -> true
var sel_building := -1
var vis := PackedByteArray()
var seen := {}               # enemy id -> true (in vision and line of sight)
var fog_t := 0.0
var night_amt := 0.0
var rain_amt := 0.0
var was_night := false
var drag_start := Vector2.ZERO
var dragging := false
var dig_hold := false
var dig_cd := 0.0
var last_click_t := 0.0
var last_click_kind := -1
var hover_box: MeshInstance3D
var marks_mm: MultiMeshInstance3D
var marks_sig := -1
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
	creep.resize(VoxelWorld.SX * VoxelWorld.SZ)
	_paint_start_creep()
	vis.resize(VoxelWorld.SX * VoxelWorld.SZ)
	terrain = Terrain.new()
	add_child(terrain)
	terrain.setup(world)
	_setup_environment()
	rts = RTSCamera.new()
	rts.world = world
	add_child(rts)
	var home: Vector2i = VoxelWorld.QUEEN_POS if faction == 0 else VoxelWorld.BRIAR_POS
	var home_v := Vector3(home.x + (4 if faction == 0 else -4), VoxelWorld.plateau_top(home.x, home.y) + 1, home.y)
	rts.look_at_point(home_v, faction == 0)
	rts.target_dist = 30.0
	_setup_cursor()

	for f in 2:
		players[f] = {
			"wood": Config.f("start_wood", 20), "stone": Config.f("start_stone", 10), "gold": Config.f("start_gold", 0),
			"authority": 0, "relics": [], "hatch": 0, "marks": [], "barrage_dmg": 0.0, "zones": 0,
		}
	players[0].merge({"voracity": Config.f("voracity_start", 6), "feeding": 0, "stage": 0, "mutations": [],
		"offers": [], "drafts": 0, "vor_t": 0.0, "cd_ensnare": 0.0, "cd_verdant": 0.0, "cd_law": 0.0,
		"cd_mandibles": 0.0, "leap_until": 0.0})
	next_rain_check = Config.f("rain_check_every_seconds", 300)
	if is_host:
		_spawn_start()
	_build_state_from_ents()


func _spawn_start() -> void:
	var q := VoxelWorld.QUEEN_POS
	leader_id[0] = _spawn(Kind.QUEEN, 0, _c(q.x, q.y))
	var ch := _spawn(Kind.CHRYSALIS, 0, _c(q.x + 4, q.y))
	var egg := _spawn(Kind.EGG, 0, _c(q.x + 4, q.y + 2))
	ents[egg].owner_id = ch
	_spawn(Kind.LARVAE, 0, _c(q.x + 2, q.y - 2))
	_spawn(Kind.WORKER, 0, _c(q.x + 2, q.y + 2))
	_spawn(Kind.WORKER, 0, _c(q.x + 1, q.y + 3))
	var b := VoxelWorld.BRIAR_POS
	leader_id[1] = _spawn(Kind.BRIAR, 1, _c(b.x, b.y))
	ents[leader_id[1]].thorns = int(Config.f("thorns_start", 6))
	_spawn(Kind.THICKET, 1, _c(b.x - 4, b.y))
	_spawn(Kind.SAPLING, 1, _c(b.x - 2, b.y - 3))
	_spawn(Kind.SAPLING, 1, _c(b.x - 2, b.y + 3))
	_spawn(Kind.ROOT, 1, _c(b.x - 1, b.y - 2))
	_spawn(Kind.ROOT, 1, _c(b.x - 1, b.y + 2))


func _c(x: int, z: int) -> Vector3:
	return Vector3(x + 0.5, 0, z + 0.5)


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
	rain_fx.amount = 1500
	rain_fx.lifetime = 1.2
	rain_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_fx.emission_box_extents = Vector3(30, 1, 30)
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
	marks_mm = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var mb := BoxMesh.new()
	mb.size = Vector3(1.06, 1.06, 1.06)
	mm.mesh = mb
	marks_mm.multimesh = mm
	var mmat := StandardMaterial3D.new()
	mmat.albedo_color = Color(1.0, 0.85, 0.3, 0.28)
	mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marks_mm.material_override = mmat
	add_child(marks_mm)


func is_night_at(t: float) -> bool:
	var every := Config.f("night_every_seconds", 600)
	return t >= every and fmod(t, every) < Config.f("night_duration_seconds", 180)


func grace_left() -> float:
	return maxf(0.0, Config.f("grace_seconds", 300) - time)


func in_grace() -> bool:
	return time < Config.f("grace_seconds", 300)


func growth_mult() -> float:
	return Config.f("rain_growth_multiplier", 1.5) if raining else 1.0


# ================================================================= kinds

static func is_leader_kind(k: int) -> bool:
	return k == Kind.QUEEN or k == Kind.BRIAR


static func is_building_kind(k: int) -> bool:
	return k == Kind.CHRYSALIS or k == Kind.THICKET


static func is_mobile_kind(k: int) -> bool:
	return k == Kind.QUEEN or k == Kind.BRIAR or k == Kind.LARVAE or k == Kind.WORKER \
		or k == Kind.SAPLING or k == Kind.ROOT or k == Kind.SEED


static func is_basic_kind(k: int) -> bool:
	return k == Kind.LARVAE or k == Kind.WORKER or k == Kind.SAPLING or k == Kind.ROOT or k == Kind.SEED


static func is_miner_kind(k: int) -> bool:
	return k == Kind.WORKER or k == Kind.ROOT


static func is_larvae_kind(k: int) -> bool:
	return k == Kind.LARVAE or k == Kind.WORKER


## Briar units can only move onto dirt (and jungle creep).
static func dirt_bound(k: int) -> bool:
	return k == Kind.BRIAR or k == Kind.SAPLING or k == Kind.ROOT or k == Kind.SEED


func base_stats(k: int) -> Array:
	if k == Kind.QUEEN:
		var st: int = players[0].get("stage", 0)
		return [Config.ai("queen_stage_attack", st, 2), Config.ai("queen_stage_defense", st, 1), Config.ai("queen_stage_hp", st, 30)]
	if k == Kind.BRIAR:
		return [Config.f("briar_attack", 6), 0.0, Config.f("briar_hp", 10)]
	var t: Dictionary = Config.values.get("unit_stats", {})
	var v = t.get(STAT_KEYS[k], [0, 0, 10])
	return [float(v[0]), float(v[1]), float(v[2])]


func attack_of(e: Ent) -> float:
	var a: float = base_stats(e.kind)[0]
	if e.kind == Kind.BRIAR:
		if e.thorns > 0:
			return 0.0
		a += Config.f("frenzy_attack_bonus", 3)
	if a <= 0.0:
		return 0.0
	if _buff(e, "statue"):
		a += 1.0
	if _buff(e, "claws"):
		a += 2.0
	return a


func defense_of(e: Ent) -> float:
	var d: float = base_stats(e.kind)[1]
	if _buff(e, "scaphism"):
		d += 1.0
	return d


func _buff(e: Ent, name: String) -> bool:
	return e.buffs.get(name, -1.0) > time


func pop_of(f: int) -> int:
	var n := 0
	for e: Ent in ents.values():
		if e.faction == f and is_mobile_kind(e.kind):
			n += 1
	return n


func has_mutation(m: String) -> bool:
	return m in players[0].get("mutations", [])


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
		_update_marks()
	_update_input(delta)


# ================================================================= host simulation

func _sim(dt: float) -> void:
	time += dt
	_sim_world(dt)
	_sim_players(dt)
	_sim_production(dt)

	flow_cache_t -= dt
	if flow_cache_t <= 0.0:
		flow_cache.clear()
		flow_cache_t = 1.5

	for e: Ent in ents.values():
		e.age += dt
		if is_mobile_kind(e.kind):
			_sim_mobile(e, dt)

	for imp in impacts.duplicate():
		if time >= imp.t:
			impacts.erase(imp)
			_barrage_impact(imp)

	var dead := []
	for e: Ent in ents.values():
		if e.hp <= 0.0:
			dead.append(e)
	for e: Ent in dead:
		_kill(e)
	_flush_edits()
	_check_win()


func _sim_world(dt: float) -> void:
	# Land bridge rises during the second half of the grace period.
	var grace := Config.f("grace_seconds", 300)
	var start := grace * Config.f("bridge_starts_at_grace_fraction", 0.5)
	var progress := clampf((time - start) / maxf(grace - start, 1.0), 0.0, 1.0)
	var want := int(floor(progress * world.bridge_layer_count()))
	while bridge_layers < want:
		Net.broadcast_bridge(bridge_layers)
		bridge_layers += 1
	if not ruins_built and bridge_layers >= world.bridge_layer_count():
		ruins_built = true
		for site in VoxelWorld.ruin_sites():
			for p: Vector3i in world.ruin_blocks(site):
				_edit(p, Blocks.RUIN)
		Net.broadcast_event("Ancient ruins stand on the land bridge. Mine them for relics.", -1)
	if not war_declared and time >= grace:
		war_declared = true
		Net.broadcast_event("War has been declared! The land bridge is open.", -1)

	# Weather.
	if time >= next_rain_check:
		next_rain_check += Config.f("rain_check_every_seconds", 300)
		if randf() < Config.f("rain_chance", 0.2):
			raining = true
			rain_until = time + Config.f("rain_duration_seconds", 120)
			Net.broadcast_event("Rain rolls in. Vision is reduced and plants grow faster.", -1)
	if raining and time >= rain_until:
		raining = false
		Net.broadcast_event("The rain clears.", -1)

	# Water flows into dug holes below sea level.
	water_t -= dt
	if water_t <= 0.0 and not water_queue.is_empty():
		water_t = 0.25
		_flow_water()

	# Jungle creep spreads from Thorned Saplings.
	creep_t -= dt * growth_mult()
	if creep_t <= 0.0:
		creep_t = Config.f("creep_tick_seconds", 1.2)
		var r := Config.f("creep_radius", 3)
		for e: Ent in ents.values():
			if e.kind == Kind.SAPLING:
				for attempt in 3:
					var ang := randf() * TAU
					var d := sqrt(randf()) * r
					var c := Vector2i(int(floor(e.pos.x + cos(ang) * d)), int(floor(e.pos.z + sin(ang) * d)))
					if _in_map(c) and not creep[c.y * VoxelWorld.SX + c.x]:
						_set_creep(c)
						break
	if not creep_pending.is_empty():
		Net.broadcast_creep(creep_pending)
		creep_pending = PackedInt32Array()


func _sim_players(dt: float) -> void:
	var q: Dictionary = players[0]
	q.vor_t += dt
	var regen := Config.f("voracity_regen_seconds", 60)
	if regen > 0.0 and q.vor_t >= regen:
		q.vor_t = 0.0
		q.voracity = minf(q.voracity + 1, Config.f("voracity_max", 15))
	# Pollination.
	pollen_t += dt
	var zs := int(Config.f("zone_size", 16))
	var zones := {}
	for e: Ent in ents.values():
		if e.kind == Kind.SAPLING:
			zones[Vector2i(int(e.pos.x) / zs, int(e.pos.z) / zs)] = true
	players[1].zones = zones.size()
	if pollen_t >= Config.f("pollination_seconds", 60):
		pollen_t = 0.0
		var gain := 0
		if zones.size() >= Config.f("pollination_zones_high", 7):
			gain = 2
		elif zones.size() >= Config.f("pollination_zones_low", 4):
			gain = 1
		if gain > 0:
			_add_authority(1, gain, "Pollination across %d zones" % zones.size())
	# Rain Bloom.
	for e: Ent in ents.values():
		if e.kind == Kind.BRIAR:
			if raining:
				e.timer += dt
				if e.timer >= Config.f("rain_thorn_seconds", 30):
					e.timer = 0.0
					e.thorns = mini(e.thorns + 1, int(Config.f("thorns_max", 10)))
			else:
				e.timer = 0.0


func _sim_production(dt: float) -> void:
	var cap := int(Config.f("population_cap", 30))
	var pops := [pop_of(0), pop_of(1)]
	var egg_count := {}
	for e: Ent in ents.values():
		if e.kind == Kind.EGG:
			egg_count[e.owner_id] = egg_count.get(e.owner_id, 0) + 1
	var spawns := []
	var removes := []
	var seeds := []
	for e: Ent in ents.values():
		match e.kind:
			Kind.CHRYSALIS:
				if egg_count.get(e.id, 0) < int(Config.f("chrysalis_max_eggs", 3)):
					e.timer += dt
					if e.timer >= Config.f("chrysalis_egg_seconds", 30):
						e.timer = 0.0
						spawns.append([Kind.EGG, 0, _free_spot_near(e.pos, e.radius + 1.0, false), e.id])
			Kind.EGG:
				var hatch: int = players[0].hatch
				if hatch != 2 and pops[0] < cap:
					e.timer += dt
					if e.timer >= Config.f("egg_hatch_seconds", 20):
						removes.append(e)
						pops[0] += 1
						spawns.append([Kind.LARVAE if hatch == 0 else Kind.WORKER, 0, e.pos, -1])
			Kind.COCOON:
				if pops[0] < cap:
					e.timer += dt
					if e.timer >= Config.f("cocoon_hatch_seconds", 20):
						removes.append(e)
						pops[0] += 1
						spawns.append([Kind.LARVAE, 0, e.pos, -1])
			Kind.THICKET:
				var grow: int = players[1].hatch
				if grow != 2 and pops[1] < cap:
					e.timer += dt * growth_mult()
					if e.timer >= Config.f("thicket_sapling_seconds", 30):
						e.timer = 0.0
						pops[1] += 1
						spawns.append([Kind.SAPLING if grow == 0 else Kind.ROOT, 1, _free_spot_near(e.pos, e.radius + 1.0, true), -1])
			Kind.SEED:
				seeds.append(e)
	for e: Ent in removes:
		ents.erase(e.id)
	for s in spawns:
		if s[2] != null:
			var id := _spawn(s[0], s[1], s[2])
			ents[id].owner_id = s[3]
	# Bloom Forth: two idle Thorn Seeds within 2 blocks of each other grow into a Briar.
	var briars := 0
	for e: Ent in ents.values():
		if e.kind == Kind.BRIAR:
			briars += 1
	var paired := {}
	for a: Ent in seeds:
		if paired.has(a.id) or a.moving:
			continue
		var partner: Ent = null
		for b: Ent in seeds:
			if b != a and not paired.has(b.id) and not b.moving and _flat_dist(a.pos, b.pos) <= 2.0:
				partner = b
				break
		if partner == null or briars >= int(Config.f("max_briars", 2)):
			a.timer = 0.0
			continue
		paired[a.id] = true
		paired[partner.id] = true
		a.timer += dt
		partner.timer = a.timer
		if a.timer >= Config.f("bloom_seconds", 30):
			var mid := (a.pos + partner.pos) * 0.5
			ents.erase(a.id)
			ents.erase(partner.id)
			var nb := _spawn(Kind.BRIAR, 1, mid)
			ents[nb].thorns = 3
			_paint_creep(Vector2i(int(mid.x), int(mid.z)), 3.0)
			briars += 1
			Net.broadcast_event("Two Thorn Seeds bloom into a new Blooming Briar!", 1)
	for s: Ent in seeds:
		if not paired.has(s.id):
			s.timer = 0.0


# ---------------------------------------------------------------- mobile units

func _speed_of(e: Ent) -> float:
	var s := Config.f("unit_speed", 4.5)
	match e.kind:
		Kind.BRIAR:
			s = Config.f("briar_speed", 0.34)
		Kind.SAPLING, Kind.SEED, Kind.ROOT:
			s = Config.f("sapling_speed", 3.5)
		Kind.QUEEN:
			s = Config.f("queen_speed", 5.0)
			if is_night_at(time) or raining:
				s *= 1.0 + Config.f("queen_night_speed_bonus", 0.25)
			if Blocks.is_forest_ground(world.ground_block(int(e.pos.x), int(e.pos.z))):
				var escorted := false
				for o: Ent in ents.values():
					if o.faction == 0 and is_larvae_kind(o.kind) and _flat_dist(o.pos, e.pos) < 5.0:
						escorted = true
						break
				if not escorted:
					s *= 1.0 + Config.f("queen_stalker_bonus", 0.5)
			if _buff(e, "burst"):
				s *= 1.5
	if _buff(e, "horn"):
		s *= 1.5
	return s


func _sim_mobile(e: Ent, dt: float) -> void:
	var war := not in_grace()
	if e.target_id != -1 and (not ents.has(e.target_id) or not _targetable(ents[e.target_id], e.faction)):
		e.target_id = -1
		e.ordered_target = false
	var atk := attack_of(e)
	e.attack_cd -= dt
	var desired := Vector3.ZERO

	if is_miner_kind(e.kind):
		desired = _sim_miner(e, dt)
	elif atk > 0.0 and war:
		# Look for enemies when idle.
		if e.target_id == -1 and e.flow.is_empty():
			var look := 6.0 if e.kind != Kind.BRIAR else 2.5
			var best_d := look
			for o: Ent in ents.values():
				if o.faction != e.faction and _targetable(o, e.faction):
					var d := _flat_dist(e.pos, o.pos) - o.radius - e.radius
					if d < best_d:
						best_d = d
						e.target_id = o.id
		if e.target_id != -1:
			var t: Ent = ents[e.target_id]
			var d := _flat_dist(e.pos, t.pos)
			var reach := t.radius + e.radius + (2.0 if e.kind == Kind.BRIAR else 0.9)
			if d <= reach:
				e.flow = PackedInt32Array()
				e.yaw = atan2(t.pos.x - e.pos.x, t.pos.z - e.pos.z)
				if e.attack_cd <= 0.0:
					e.attack_cd = Config.f("attack_interval", 1.5)
					var dmg: float = maxf(Config.f("min_damage", 2), (atk - maxf(defense_of(t) - (1.0 if e.kind == Kind.BRIAR else 0.0), 0.0)) * Config.f("damage_per_attack_point", 5))
					if _buff(e, "halberd"):
						dmg *= 1.5
					if _buff(e, "statue"):
						e.buffs["statue_hit"] = time + 9999.0
					_damage(t, dmg, e.faction, "melee", e)
			elif d < 6.0:
				desired = Vector3(t.pos.x - e.pos.x, 0, t.pos.z - e.pos.z).normalized()
			else:
				if not e.ordered_target and d > 12.0:
					e.target_id = -1
				else:
					var cell := Vector2i(int(t.pos.x), int(t.pos.z))
					e.flow = _flow_for(e, cell)
					e.goal = cell
					desired = _flow_dir(e)
		elif not e.flow.is_empty():
			desired = _flow_dir(e)
			if desired == Vector3.ZERO:
				e.flow = PackedInt32Array()
	elif not e.flow.is_empty():
		desired = _flow_dir(e)
		if desired == Vector3.ZERO:
			e.flow = PackedInt32Array()
	if e.target_id == -1 and e.buffs.has("statue_hit"):
		e.buffs.erase("statue")  # the Statue's bonus lasts until the fight ends
		e.buffs.erase("statue_hit")

	# Separation from friends.
	var push := Vector3.ZERO
	if e.kind != Kind.BRIAR:
		for o: Ent in ents.values():
			if o == e or not is_mobile_kind(o.kind) or o.kind == Kind.BRIAR:
				continue
			var dx := e.pos.x - o.pos.x
			var dz := e.pos.z - o.pos.z
			var dd := dx * dx + dz * dz
			if dd < 0.81 and dd > 0.0001:
				push += Vector3(dx, 0, dz) / sqrt(dd) * (0.9 - sqrt(dd))
	var vel := desired * _speed_of(e) + push * 3.0
	e.moving = desired != Vector3.ZERO
	if e.moving:
		e.yaw = lerp_angle(e.yaw, atan2(desired.x, desired.z), clampf(dt * 10.0, 0.0, 1.0))
	if vel.length_squared() > 0.0001:
		_try_move(e, vel * dt)
	e.burrowed = e.kind == Kind.ROOT and e.moving and _on_creep(e.pos)
	# Ground, falls and drowning.
	var gy := world.ground_y_at(e.pos)
	var drop := e.pos.y - gy
	if drop > Config.f("fall_damage_from_blocks", 5) - 0.5:
		var dmg: float = (floor(drop) - (Config.f("fall_damage_from_blocks", 5) - 1.0)) * Config.f("fall_damage_per_block", 5)
		if dmg > 0.0:
			_damage(e, dmg, -1, "fall", null)
	e.pos.y = lerpf(e.pos.y, gy, clampf(dt * 12.0, 0.0, 1.0)) if absf(e.pos.y - gy) < 4.0 else gy
	if world.water_at(e.pos):
		e.drown_t += dt
		if e.drown_t >= Config.f("drown_seconds", 3):
			e.hp = 0.0
			e.killer = -1
			Net.broadcast_event("A %s drowned." % KIND_NAMES[e.kind], e.faction)
	else:
		e.drown_t = 0.0


## Miner behaviour. Returns the direction to move this frame.
func _sim_miner(e: Ent, dt: float) -> Vector3:
	var carry_max := int(Config.f("miner_carry", 5))
	var load: int = e.carry[0] + e.carry[1] + e.carry[2]
	var marks: Array = players[e.faction].marks
	if e.task == "go" or e.task == "dig":
		if not marks.has(e.job):
			e.task = ""
	if load >= carry_max or (e.task == "" and load > 0 and not _pick_job(e)):
		if e.task != "return":
			e.task = "return"
			e.progress_t = 0.0
	if e.task == "":
		if not _pick_job(e):
			if not e.flow.is_empty():
				var d := _flow_dir(e)
				if d == Vector3.ZERO:
					e.flow = PackedInt32Array()
				return d
			return Vector3.ZERO
	if e.task == "return":
		var drop := _nearest_drop(e)
		if drop == null:
			return Vector3.ZERO
		if _flat_dist(e.pos, drop.pos) <= drop.radius + e.radius + 1.0:
			var p: Dictionary = players[e.faction]
			p.wood += e.carry[0]
			p.stone += e.carry[1]
			p.gold += e.carry[2]
			e.carry = [0, 0, 0]
			e.task = ""
			e.flow = PackedInt32Array()
			return Vector3.ZERO
		var cell := Vector2i(int(drop.pos.x), int(drop.pos.z))
		if e.goal != cell or e.flow.is_empty():
			e.goal = cell
			e.flow = _flow_for(e, cell)
		return _flow_dir(e)
	# Going to or digging a marked block.
	var b := e.job
	var id := world.get_block(b.x, b.y, b.z)
	if id == Blocks.AIR or Blocks.is_water(id) or Blocks.indestructible(id, Config.b("bridge_destructible", false)):
		_unmark(e.faction, b)
		e.task = ""
		return Vector3.ZERO
	var flat := Vector2(e.pos.x - b.x - 0.5, e.pos.z - b.z - 0.5).length()
	var dy := b.y - e.pos.y
	if flat <= 1.9 and dy >= -4.0 and dy <= 7.0:
		e.task = "dig"
		e.flow = PackedInt32Array()
		e.yaw = atan2(b.x + 0.5 - e.pos.x, b.z + 0.5 - e.pos.z)
		# Trees are felled from the top down so no trunk floats.
		var dig_at := b
		if Blocks.is_trunk(id):
			while Blocks.is_trunk(world.get_block(dig_at.x, dig_at.y + 1, dig_at.z)):
				dig_at.y += 1
		var dig_id := world.get_block(dig_at.x, dig_at.y, dig_at.z)
		var speed := 1.0
		if e.kind == Kind.WORKER and Blocks.resource_of(dig_id) == Blocks.RES_GOLD:
			speed = Config.f("worker_gold_speed", 0.5)
		e.dig_t += dt * speed
		if e.dig_t >= Blocks.mine_seconds(dig_id):
			e.dig_t = 0.0
			_mine_block(e, dig_at, dig_id)
			if dig_at == b:
				_unmark(e.faction, b)
				e.task = ""
		return Vector3.ZERO
	e.task = "go"
	e.dig_t = 0.0
	var cell := Vector2i(b.x, b.z)
	if e.goal != cell or e.flow.is_empty():
		e.goal = cell
		e.flow = _flow_for(e, cell)
		e.best_d = INF
		e.progress_t = 0.0
	# Give up on marks the miner can't reach.
	if flat < e.best_d - 0.3:
		e.best_d = flat
		e.progress_t = 0.0
	else:
		e.progress_t += dt
		if e.progress_t > 6.0:
			e.skip[b] = time + 30.0
			e.task = ""
			return Vector3.ZERO
	var d := _flow_dir(e)
	return d


func _pick_job(e: Ent) -> bool:
	var marks: Array = players[e.faction].marks
	var best = null
	var best_d := INF
	for m: Vector3i in marks:
		if e.skip.get(m, -1.0) > time:
			continue
		if e.kind == Kind.ROOT and not _creep_near(Vector2i(m.x, m.z)):
			continue
		var d := Vector2(e.pos.x - m.x, e.pos.z - m.z).length() + absf(e.pos.y - m.y) * 0.5
		if d < best_d:
			best_d = d
			best = m
	if best == null:
		return false
	e.job = best
	e.task = "go"
	e.goal = Vector2i(-1, -1)
	e.flow = PackedInt32Array()
	return true


func _nearest_drop(e: Ent) -> Ent:
	var best: Ent = null
	var best_d := INF
	for o: Ent in ents.values():
		if o.faction != e.faction:
			continue
		var ok := o.kind == Kind.CHRYSALIS if e.faction == 0 else (o.kind == Kind.THICKET or o.kind == Kind.BRIAR)
		if ok:
			var d := _flat_dist(e.pos, o.pos)
			if d < best_d:
				best_d = d
				best = o
	return best


func _mine_block(e: Ent, p: Vector3i, id: int) -> void:
	var res := Blocks.resource_of(id)
	if res == Blocks.RES_RUIN:
		if randf() < Config.f("ruin_dig_relic_chance", 0.5):
			_give_relic(e.faction, -1)
		else:
			e.carry[Blocks.RES_GOLD] += 1
	elif res >= 0:
		e.carry[res] += 1
	_edit(p, Blocks.AIR)
	# Clear the canopy once the last trunk block of a tree is gone.
	if Blocks.is_trunk(id) and not Blocks.is_trunk(world.get_block(p.x, p.y - 1, p.z)) and not Blocks.is_trunk(world.get_block(p.x, p.y + 1, p.z)):
		for dy in range(0, 9):
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					var q := Vector3i(p.x + dx, p.y + dy, p.z + dz)
					if Blocks.is_leaf(world.get_block(q.x, q.y, q.z)):
						_edit(q, Blocks.AIR)


func _unmark(f: int, b: Vector3i) -> void:
	players[f].marks.erase(b)


func _try_move(e: Ent, step: Vector3) -> void:
	var from := Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var nx := e.pos.x + step.x
	if _can_step(e, from, Vector2i(int(floor(nx)), from.y)):
		e.pos.x = nx
	from = Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var nz := e.pos.z + step.z
	if _can_step(e, from, Vector2i(from.x, int(floor(nz)))):
		e.pos.z = nz


func _in_map(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < VoxelWorld.SX and c.y < VoxelWorld.SZ


func _on_creep(p: Vector3) -> bool:
	var c := Vector2i(int(floor(p.x)), int(floor(p.z)))
	return _in_map(c) and _dirt_ok(c)


## Can a Briar unit stand in this column? Dirt, jungle ground or creep.
func _dirt_ok(c: Vector2i) -> bool:
	if creep[c.y * VoxelWorld.SX + c.x]:
		return true
	var g := world.ground_block(c.x, c.y)
	return g == Blocks.DIRT or g == Blocks.GRASS_JUNGLE or g == Blocks.CREEP or g == Blocks.SOIL_FOREST


func _creep_near(c: Vector2i) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := Vector2i(c.x + dx, c.y + dz)
			if _in_map(n) and _dirt_ok(n):
				return true
	return false


func _can_step(e: Ent, a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	if not _in_map(b):
		return false
	var hb := world.walk_height(b.x, b.y)
	if hb < 0 or blocked[b.y * VoxelWorld.SX + b.x]:
		return false
	if in_grace() and VoxelWorld.side_of(b.x + 0.5, b.y + 0.5) != e.faction:
		return false
	if dirt_bound(e.kind) and not _dirt_ok(b):
		return false
	var ha := world.walk_height(a.x, a.y)
	if ha < 0:
		return true  # let stuck units escape
	return hb - ha <= 1


func _flow_dir(e: Ent) -> Vector3:
	var c := Vector2i(int(floor(e.pos.x)), int(floor(e.pos.z)))
	var sx := VoxelWorld.SX
	if not _in_map(c) or e.flow.is_empty():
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
			if not _in_map(n):
				continue
			var nd := float(e.flow[n.y * sx + n.x])
			if nd < 0.0:
				continue
			if dx != 0 and dz != 0:
				if e.flow[c.y * sx + n.x] < 0 or e.flow[n.y * sx + c.x] < 0:
					continue
				nd -= 0.5
			if nd < best_d:
				best_d = nd
				best = n
	if best == c:
		return Vector3.ZERO
	return Vector3(best.x + 0.5 - e.pos.x, 0, best.y + 0.5 - e.pos.z).normalized()


## Breadth-first distance field toward a goal cell, shared by units of the same movement class.
func _flow_for(e: Ent, goal: Vector2i) -> PackedInt32Array:
	var dirt := dirt_bound(e.kind)
	var key := Vector4i(e.faction, 1 if dirt else 0, goal.x, goal.y)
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
	if world.walk_h[gi] >= 0 and not blocked[gi] and (not dirt or _dirt_ok(goal)):
		dist[gi] = 0
		q.append(gi)
	else:
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var c := Vector2i(goal.x + dx, goal.y + dz)
				if not _in_map(c):
					continue
				var i := c.y * sx + c.x
				if world.walk_h[i] >= 0 and not blocked[i] and (not dirt or _dirt_ok(c)):
					dist[i] = 0
					q.append(i)
	var grace := in_grace()
	var max_drop := int(Config.f("fall_damage_from_blocks", 5)) - 1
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
			# A unit walks from a to b: it can step up 1, and won't path off drops that hurt.
			if ha < 0 or hb - ha > 1 or ha - hb > max_drop:
				continue
			if grace and VoxelWorld.side_of(ax + 0.5, az + 0.5) != e.faction:
				continue
			if dirt and not _dirt_ok(Vector2i(ax, az)):
				continue
			dist[a] = db + 1
			q.append(a)
	flow_cache[key] = dist
	return dist


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ---------------------------------------------------------------- spawning, damage, death

func _spawn(kind: int, faction: int, pos: Vector3) -> int:
	var e := Ent.new()
	e.id = next_id
	next_id += 1
	e.kind = kind
	e.faction = faction
	e.pos = pos
	e.pos.y = world.ground_y_at(pos)
	e.yaw = PI * 0.5 if faction == 0 else -PI * 0.5
	var st := base_stats(kind)
	e.maxhp = st[2]
	if kind == Kind.QUEEN and has_mutation("Carapace"):
		e.maxhp += 10.0
	match kind:
		Kind.QUEEN:
			e.radius = 0.9
		Kind.BRIAR:
			e.radius = 1.2
		Kind.CHRYSALIS, Kind.THICKET:
			e.radius = 1.3
		Kind.EGG, Kind.COCOON:
			e.radius = 0.4
		_:
			e.radius = 0.4
	e.hp = e.maxhp
	ents[e.id] = e
	if is_building_kind(kind):
		_rebuild_blocked()
	if kind == Kind.QUEEN:
		leader_id[0] = e.id
	elif kind == Kind.BRIAR and (leader_id[1] == -1 or not ents.has(leader_id[1])):
		leader_id[1] = e.id
	return e.id


func _free_spot_near(p: Vector3, r: float, dirt: bool):
	for attempt in 30:
		var ang := randf() * TAU
		var rr := r + attempt * 0.08
		var q := p + Vector3(cos(ang) * rr, 0, sin(ang) * rr)
		var c := Vector2i(int(floor(q.x)), int(floor(q.z)))
		if _in_map(c) and world.walk_height(c.x, c.y) >= 0 and not blocked[c.y * VoxelWorld.SX + c.x] and (not dirt or _dirt_ok(c)):
			return q
	return null


## Can units of faction f hit this entity?
func _targetable(t: Ent, f: int) -> bool:
	if t.faction == f:
		return false
	if t.kind == Kind.ROOT and t.burrowed:
		return false
	if is_building_kind(t.kind):
		return _undefended(t)
	return true


## Buildings can only be attacked when none of their owner's units are close.
func _undefended(b: Ent) -> bool:
	var r := Config.f("building_defended_radius", 2)
	for o: Ent in ents.values():
		if o.faction == b.faction and is_mobile_kind(o.kind) and _flat_dist(o.pos, b.pos) - b.radius <= r:
			return false
	return true


func _damage(t: Ent, amount: float, from_faction: int, source: String, attacker: Ent) -> float:
	if t.hp <= 0.0:
		return 0.0
	if t.kind == Kind.COCOON and from_faction == t.orig_faction:
		# Rescued before it hatched.
		var k := t.orig_kind
		var f := t.orig_faction
		var p := t.pos
		ents.erase(t.id)
		_spawn(k, f, p)
		Net.broadcast_event("A cocooned unit was freed!", f)
		return 0.0
	if _buff(t, "shield"):
		amount *= 0.5
	if t.kind == Kind.BRIAR and t.thorns > 0 and source != "fall":
		t.thorn_buf += amount
		var armor := Config.f("thorn_armor", 10)
		while t.thorn_buf >= armor and t.thorns > 0:
			t.thorn_buf -= armor
			t.thorns -= 1
		if t.thorns == 0:
			Net.broadcast_event("A Blooming Briar has lost its last Thorn and is Frenzied!", 1)
		return amount
	var dealt := minf(amount, t.hp)
	if OS.has_feature("editor") or "--solo-test" in OS.get_cmdline_user_args():
		if is_leader_kind(t.kind):
			print("  dmg %s %.0f from %d via %s" % [KIND_NAMES[t.kind], amount, from_faction, source])
	t.hp -= amount
	if from_faction != -1:
		t.killer = from_faction
	if t.hp <= 0.0 and attacker != null:
		_on_kill_by(attacker, t, source)
	return dealt


func _on_kill_by(a: Ent, t: Ent, source: String) -> void:
	if a.kind == Kind.QUEEN:
		if has_mutation("Serrated Claws"):
			a.buffs["claws"] = time + 10.0
			a.buffs["burst"] = time + 3.0
			_add_authority(0, 1, "Serrated Claws")
		if has_mutation("Membranous Wings"):
			players[0].leap_until = time + Config.f("leap_window_seconds", 6)
	if a.kind == Kind.BRIAR and source == "melee":
		_add_authority(1, 1, "Furious Lashing")
	if source == "burst":
		_add_authority(1, 1, "Bursting Into Bloom")


func _kill(e: Ent) -> void:
	if not ents.has(e.id):
		return
	ents.erase(e.id)
	if is_building_kind(e.kind):
		_rebuild_blocked()
	var k := e.killer
	if k != -1 and k != e.faction:
		if is_building_kind(e.kind):
			_add_authority(k, int(Config.f("authority_building", 1)), "Destroyed a %s" % KIND_NAMES[e.kind])
		elif e.kind == Kind.EGG or e.kind == Kind.SEED:
			_add_authority(k, int(Config.f("authority_token", 1)), "Destroyed a %s" % KIND_NAMES[e.kind])
		elif is_leader_kind(e.kind):
			_add_authority(k, int(Config.f("authority_leader", 2)), "Killed a leader")
		if k == 0:
			if is_basic_kind(e.kind):
				_feed(1)
			elif is_leader_kind(e.kind):
				_feed(2)
	if e.kind == Kind.BRIAR and e.thorns == 0:
		# Last Gasp.
		for o: Ent in ents.values():
			if o.faction != 1 and _flat_dist(o.pos, e.pos) <= 3.0:
				_damage(o, 10.0, 1, "gasp", null)
		var p = _free_spot_near(e.pos, 0.5, false)
		if p != null:
			_spawn(Kind.SAPLING, 1, p)
	if e.kind == Kind.BRIAR and leader_id[1] == e.id:
		for o: Ent in ents.values():
			if o.kind == Kind.BRIAR:
				leader_id[1] = o.id
				break
	if e.kind == Kind.QUEEN:
		Net.broadcast_event("The Carnivorous Queen has fallen!", 0)
	elif e.kind == Kind.BRIAR:
		Net.broadcast_event("A Blooming Briar has been destroyed!", 1)
	elif is_building_kind(e.kind):
		Net.broadcast_event("A %s was destroyed." % KIND_NAMES[e.kind], e.faction)


func _rebuild_blocked() -> void:
	blocked.fill(0)
	for e: Ent in ents.values():
		if is_building_kind(e.kind):
			var r := e.radius - 0.2
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					var c := Vector2i(int(floor(e.pos.x)) + dx, int(floor(e.pos.z)) + dz)
					if _in_map(c) and Vector2(c.x + 0.5 - e.pos.x, c.y + 0.5 - e.pos.z).length() <= r:
						blocked[c.y * VoxelWorld.SX + c.x] = 1
	flow_cache.clear()


func _add_authority(f: int, n: int, why: String) -> void:
	if n <= 0:
		return
	players[f].authority += n
	Net.broadcast_event("+%d Authority: %s" % [n, why], f)


func _feed(n: int) -> void:
	var q: Dictionary = players[0]
	var th := Config.a("feeding_thresholds", [2, 4, 7])
	var before: int = q.feeding
	q.feeding = mini(q.feeding + n, int(th[th.size() - 1]))
	for t in th:
		if before < int(t) and q.feeding >= int(t) and q.stage < 3:
			_evolve()


func _evolve() -> void:
	var q: Dictionary = players[0]
	q.stage += 1
	q.voracity = minf(q.voracity + 5, Config.f("voracity_max", 15))
	_add_authority(0, 2, "Survival of the Fittest")
	if ents.has(leader_id[0]):
		var qe: Ent = ents[leader_id[0]]
		var old := qe.maxhp
		qe.maxhp = base_stats(Kind.QUEEN)[2] + (10.0 if has_mutation("Carapace") else 0.0)
		qe.hp += maxf(0.0, qe.maxhp - old)
	Net.broadcast_event("The Queen evolves into the %s!" % STAGE_NAMES[q.stage], 0)
	if q.offers.is_empty():
		_offer_mutations()
	else:
		q.drafts += 1


func _offer_mutations() -> void:
	var q: Dictionary = players[0]
	var pool := []
	for m in MUTATIONS:
		if not m in q.mutations:
			pool.append(m)
	pool.shuffle()
	q.offers = pool.slice(0, 3)


func _check_win() -> void:
	if over:
		return
	var alive := [false, false]
	for e: Ent in ents.values():
		if is_leader_kind(e.kind):
			alive[e.faction] = true
	var need := int(Config.f("authority_to_win", 30))
	var winner := -2
	if not alive[0] and not alive[1]:
		winner = -1
	elif not alive[0]:
		winner = 1
	elif not alive[1]:
		winner = 0
	elif players[0].authority >= need and players[0].authority >= players[1].authority:
		winner = 0
	elif players[1].authority >= need:
		winner = 1
	else:
		var limit := Config.f("time_limit_seconds", 0)
		if limit > 0.0 and time >= limit:
			winner = 0 if players[0].authority > players[1].authority else (1 if players[1].authority > players[0].authority else -1)
	if winner != -2:
		Net.broadcast_game_over(winner)


# ---------------------------------------------------------------- creep & water

func _set_creep(c: Vector2i) -> void:
	var i := c.y * VoxelWorld.SX + c.x
	if creep[i]:
		return
	creep[i] = 1
	creep_pending.append(i)
	var tb := world.top_block(c.x, c.y)
	if Blocks.creepable(tb.x) and world.walk_height(c.x, c.y) == tb.y + 1:
		_edit(Vector3i(c.x, tb.y, c.y), Blocks.CREEP)


## The Briar's starting patch, painted the same way on both computers before the terrain is drawn.
func _paint_start_creep() -> void:
	var b := VoxelWorld.BRIAR_POS
	for dz in range(-6, 7):
		for dx in range(-6, 7):
			var c := Vector2i(b.x - 2 + dx, b.y + dz)
			if _in_map(c) and Vector2(dx, dz).length() <= 6.0 and not VoxelWorld.is_wall(c.x, c.y):
				creep[c.y * VoxelWorld.SX + c.x] = 1
				var tb := world.top_block(c.x, c.y)
				if Blocks.creepable(tb.x):
					world.set_block(c.x, tb.y, c.y, Blocks.CREEP)


func _paint_creep(center: Vector2i, r: float) -> void:
	var ri := int(ceil(r))
	for dz in range(-ri, ri + 1):
		for dx in range(-ri, ri + 1):
			var c := Vector2i(center.x + dx, center.y + dz)
			if _in_map(c) and Vector2(dx, dz).length() <= r and not VoxelWorld.is_wall(c.x, c.y):
				_set_creep(c)


func apply_creep(cells: PackedInt32Array) -> void:
	for i in cells:
		creep[i] = 1
	if is_host:
		flow_cache.clear()


func _edit(p: Vector3i, id: int) -> void:
	edits_pending.append_array([p.x, p.y, p.z, id])
	world.set_block(p.x, p.y, p.z, id)  # apply right away on the host so the sim sees it
	if id == Blocks.AIR and p.y <= VoxelWorld.WATER_TOP:
		water_queue.append(p)


func _flush_edits() -> void:
	if edits_pending.is_empty():
		return
	Net.broadcast_edits(edits_pending)
	edits_pending = PackedInt32Array()


func _flow_water() -> void:
	var n := 0
	var next := []
	var dirs := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0)]
	while not water_queue.is_empty() and n < 80:
		var p: Vector3i = water_queue.pop_front()
		n += 1
		if world.get_block(p.x, p.y, p.z) != Blocks.AIR or p.y > VoxelWorld.WATER_TOP:
			continue
		var wet := false
		for d: Vector3i in dirs:
			if Blocks.is_water(world.get_block(p.x + d.x, p.y + d.y, p.z + d.z)):
				wet = true
				break
		if not wet:
			continue
		_edit(p, Blocks.WATER_SHALLOW)
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, -1, 0)]:
			var q: Vector3i = p + d
			if world.get_block(q.x, q.y, q.z) == Blocks.AIR:
				next.append(q)
	water_queue.append_array(next)
	flow_cache.clear()


# ================================================================= commands (host)

func handle_command(faction: int, kind: String, args: Array) -> void:
	if over:
		return
	match kind:
		"move":
			var cell := Vector2i(int(args[1]), int(args[2]))
			for id in args[0]:
				if ents.has(id) and ents[id].faction == faction and is_mobile_kind(ents[id].kind):
					var e: Ent = ents[id]
					e.flow = _flow_for(e, cell)
					e.goal = cell
					e.target_id = -1
					e.ordered_target = false
					if is_miner_kind(e.kind):
						e.task = ""
						for m in players[faction].marks:
							e.skip[m] = time + 4.0
		"attack":
			var tid := int(args[1])
			if not ents.has(tid) or ents[tid].faction == faction:
				return
			for id in args[0]:
				if ents.has(id) and ents[id].faction == faction and is_mobile_kind(ents[id].kind):
					ents[id].target_id = tid
					ents[id].ordered_target = true
					ents[id].flow = PackedInt32Array()
		"mark":
			_cmd_mark(faction, Vector3i(args[0], args[1], args[2]), args[3] if args.size() > 3 else [])
		"unmark":
			_unmark(faction, Vector3i(args[0], args[1], args[2]))
		"dig":
			_cmd_dig(faction, Vector3i(args[0], args[1], args[2]))
		"place":
			_cmd_place(faction, Vector3i(args[0], args[1], args[2]))
		"build":
			_cmd_build(faction, int(args[0]), Vector2i(args[1], args[2]))
		"seed":
			_cmd_propagate(faction, Vector2i(args[0], args[1]))
		"hatch":
			players[faction].hatch = clampi(int(args[0]), 0, 2)
		"ability":
			_cmd_ability(faction, str(args[0]), args.slice(1))
		"relic":
			_cmd_relic(faction, int(args[0]), str(args[1]), args.slice(2))
		"mutation":
			_cmd_pick_mutation(faction, int(args[0]))


func can_edit_at(faction: int, p: Vector3i, placing: bool) -> String:
	if p.y < 1 or not world.in_bounds(p.x, p.y, p.z):
		return "Out of bounds."
	if in_grace():
		if VoxelWorld.side_of(p.x + 0.5, p.z + 0.5) != faction:
			return "You can't reach across the stream during the grace period."
		if placing and VoxelWorld.in_stream_zone(p.x + 0.5, p.z + 0.5) and p.y <= VoxelWorld.WATER_TOP + 1:
			return "You can't build over the stream during the grace period."
	if not near_own(faction, Vector3(p.x + 0.5, p.y, p.z + 0.5), Config.f("edit_range_from_own_things", 3)):
		return "Too far from your units and buildings."
	return ""


func near_own(faction: int, p: Vector3, r: float) -> bool:
	for s in state.values():
		if s.faction == faction and (is_mobile_kind(s.kind) or is_building_kind(s.kind)):
			var rr: float = r + (1.3 if is_building_kind(s.kind) or is_leader_kind(s.kind) else 0.0)
			if Vector2(s.pos.x - p.x, s.pos.z - p.z).length() <= rr:
				return true
	return false


func _cmd_mark(faction: int, p: Vector3i, ids: Array) -> void:
	var id := world.get_block(p.x, p.y, p.z)
	if id == Blocks.AIR or Blocks.is_water(id) or Blocks.indestructible(id, Config.b("bridge_destructible", false)):
		return
	var marks: Array = players[faction].marks
	if Blocks.is_trunk(id):
		while Blocks.is_trunk(world.get_block(p.x, p.y - 1, p.z)):
			p.y -= 1  # mark the base; miners fell trees from the top
	if not marks.has(p) and marks.size() < 300:
		marks.append(p)
	for uid in ids:
		if ents.has(uid) and ents[uid].faction == faction and is_miner_kind(ents[uid].kind):
			var e: Ent = ents[uid]
			e.job = p
			e.task = "go"
			e.skip.erase(p)
			e.goal = Vector2i(-1, -1)
			e.flow = PackedInt32Array()


func _cmd_dig(faction: int, p: Vector3i) -> void:
	var id := world.get_block(p.x, p.y, p.z)
	if id == Blocks.AIR or Blocks.is_water(id) or Blocks.indestructible(id, Config.b("bridge_destructible", false)):
		return
	if can_edit_at(faction, p, false) != "":
		return
	# Hand digging: only wood can be harvested this way. Stone and gold need miners.
	if Blocks.resource_of(id) == Blocks.RES_WOOD:
		players[faction].wood += 1
	elif Blocks.resource_of(id) == Blocks.RES_RUIN:
		return  # ruins must be excavated by miners
	_edit(p, Blocks.AIR)
	_flush_edits()


func _cmd_place(faction: int, p: Vector3i) -> void:
	var here := world.get_block(p.x, p.y, p.z)
	if here != Blocks.AIR and not Blocks.is_water(here):
		return
	var cost := Config.f("block_place_cost_wood", 1)
	if players[faction].wood < cost or can_edit_at(faction, p, true) != "":
		return
	var col := p.z * VoxelWorld.SX + p.x
	if blocked[col]:
		return
	for e: Ent in ents.values():
		if is_mobile_kind(e.kind) and int(floor(e.pos.x)) == p.x and int(floor(e.pos.z)) == p.z and absf(e.pos.y - p.y) < 2.0:
			return
	players[faction].wood -= cost
	_edit(p, Blocks.BUILT_QUEEN if faction == 0 else Blocks.BUILT_BRIAR)
	_flush_edits()


func build_error(faction: int, kind: int, c: Vector2i) -> String:
	if not _in_map(c) or world.walk_height(c.x, c.y) < 0:
		return "Can't build there."
	var p: Dictionary = players[faction]
	var pos := Vector3(c.x + 0.5, world.walk_height(c.x, c.y), c.y + 0.5)
	if in_grace() and VoxelWorld.side_of(pos.x, pos.z) != faction:
		return "You can't build across the stream during the grace period."
	if not near_own(faction, pos, Config.f("edit_range_from_own_things", 3) + 1.5):
		return "Too far from your units and buildings."
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := Vector2i(c.x + dx, c.y + dz)
			if not _in_map(n) or blocked[n.y * VoxelWorld.SX + n.x] or absi(world.walk_height(n.x, n.y) - world.walk_height(c.x, c.y)) > 1:
				return "Needs flat, open ground."
	for s in state.values():
		if (is_building_kind(s.kind) or s.kind == Kind.EGG) and Vector2(s.pos.x - pos.x, s.pos.z - pos.z).length() < 3.0:
			return "Too close to another building."
	if kind == Kind.CHRYSALIS:
		if faction != 0:
			return "Only the Queen builds Chrysalises."
		if p.wood < Config.f("chrysalis_wood", 20) or p.stone < Config.f("chrysalis_stone", 10):
			return "Needs %d Wood and %d Stone." % [Config.f("chrysalis_wood", 20), Config.f("chrysalis_stone", 10)]
		var n := 0
		for s in state.values():
			if s.kind == Kind.CHRYSALIS and s.faction == 0:
				n += 1
		if n >= int(Config.f("chrysalis_max", 3)):
			return "You already have the most Chrysalises."
	elif kind == Kind.THICKET:
		if faction != 1:
			return "Only the Briar grows Thickets."
		if p.wood < Config.f("thicket_wood", 20):
			return "Needs %d Wood." % Config.f("thicket_wood", 20)
		if not creep[c.y * VoxelWorld.SX + c.x]:
			return "Thickets must grow on jungle creep."
		var near := false
		for s in state.values():
			if s.faction == 1 and (s.kind == Kind.SAPLING or s.kind == Kind.BRIAR) and Vector2(s.pos.x - pos.x, s.pos.z - pos.z).length() <= 3.5:
				near = true
		if not near:
			return "Thickets must grow next to a Sapling or Briar."
	else:
		return "Unknown building."
	return ""


func _cmd_build(faction: int, kind: int, c: Vector2i) -> void:
	if build_error(faction, kind, c) != "":
		return
	var p: Dictionary = players[faction]
	if kind == Kind.CHRYSALIS:
		p.wood -= Config.f("chrysalis_wood", 20)
		p.stone -= Config.f("chrysalis_stone", 10)
	else:
		p.wood -= Config.f("thicket_wood", 20)
	_spawn(kind, faction, _c(c.x, c.y))
	Net.broadcast_event("A %s takes shape." % KIND_NAMES[kind], faction)


func seed_error(faction: int, c: Vector2i) -> String:
	if faction != 1:
		return "Only the Briar can plant Thorn Seeds."
	if not _in_map(c) or world.walk_height(c.x, c.y) < 0 or blocked[c.y * VoxelWorld.SX + c.x]:
		return "Can't plant there."
	if not _dirt_ok(c):
		return "Thorn Seeds must be planted on jungle creep or dirt."
	if players[1].wood < Config.f("propagation_wood", 10):
		return "Needs %d Wood." % Config.f("propagation_wood", 10)
	var ok := false
	for s in state.values():
		if s.kind == Kind.BRIAR and s.faction == 1 and Vector2(s.pos.x - c.x - 0.5, s.pos.z - c.y - 0.5).length() <= Config.f("propagation_range", 16):
			ok = true
	if not ok:
		return "Must be within %d blocks of a Briar." % Config.f("propagation_range", 16)
	if in_grace() and VoxelWorld.side_of(c.x + 0.5, c.y + 0.5) != 1:
		return "Not across the stream during the grace period."
	if pop_of(1) >= int(Config.f("population_cap", 30)):
		return "Population cap reached."
	return ""


func _cmd_propagate(faction: int, c: Vector2i) -> void:
	if seed_error(faction, c) != "":
		return
	players[1].wood -= Config.f("propagation_wood", 10)
	_spawn(Kind.SEED, 1, _c(c.x, c.y))


# ---------------------------------------------------------------- abilities

func _spend_resources(f: int, n: float) -> bool:
	var p: Dictionary = players[f]
	if p.wood + p.stone + p.gold < n:
		return false
	for k in ["wood", "stone", "gold"]:
		var take := minf(p[k], n)
		p[k] -= take
		n -= take
	return true


func _queen() -> Ent:
	return ents.get(leader_id[0])


func _cmd_ability(faction: int, name: String, args: Array) -> void:
	var q: Dictionary = players[0]
	if faction == 0:
		var qe := _queen()
		if qe == null or in_grace() and name in ["ensnare", "mandibles"]:
			return
		match name:
			"ensnare":
				var cd := Config.f("ensnare_cooldown_abdomen", 3) if has_mutation("Abdomen") else Config.f("ensnare_cooldown", 8)
				if time < q.cd_ensnare or q.voracity < 1:
					return
				var t := _nearest(qe, func(o: Ent): return o.faction == 1 and is_basic_kind(o.kind) and _targetable(o, 0), Config.f("ensnare_range", 2))
				if t == null:
					return
				q.voracity -= 1
				q.cd_ensnare = time + cd
				var p := t.pos
				var k := t.kind
				ents.erase(t.id)
				var cid := _spawn(Kind.COCOON, 0, p)
				ents[cid].orig_kind = k
				ents[cid].orig_faction = 1
				_add_authority(0, 1, "Ensnare")
				_feed(1)
				if has_mutation("Membranous Wings"):
					q.leap_until = time + Config.f("leap_window_seconds", 6)
			"verdant":
				if time < q.cd_verdant or q.voracity < 2:
					return
				var at := Vector3(float(args[0]) + 0.5, 0, float(args[1]) + 0.5)
				var best: Ent = null
				var bd := INF
				for o: Ent in ents.values():
					if o.faction == 0 and is_larvae_kind(o.kind):
						var d := _flat_dist(o.pos, at)
						if d < bd:
							bd = d
							best = o
				if best == null:
					return
				q.voracity -= 2
				q.cd_verdant = time + Config.f("verdant_cooldown", 20)
				qe.pos = best.pos
				qe.flow = PackedInt32Array()
				ents.erase(best.id)
			"law":
				if time < q.cd_law:
					return
				var t := _nearest(qe, func(o: Ent): return o.faction == 0 and is_larvae_kind(o.kind), 2.0)
				if t == null:
					return
				ents.erase(t.id)
				q.cd_law = time + Config.f("law_cooldown", 30)
				qe.hp = minf(qe.maxhp, qe.hp + Config.f("law_heal", 10))
				q.voracity = minf(q.voracity + 1, Config.f("voracity_max", 15))
				_feed(1)
			"leap":
				if not has_mutation("Membranous Wings") or time > q.leap_until or q.voracity < 1:
					return
				var c := Vector2i(int(args[0]), int(args[1]))
				if not _in_map(c) or world.walk_height(c.x, c.y) < 0 or blocked[c.y * VoxelWorld.SX + c.x]:
					return
				if Vector2(c.x + 0.5 - qe.pos.x, c.y + 0.5 - qe.pos.z).length() > Config.f("leap_range", 8) + 0.5:
					return
				if in_grace() and VoxelWorld.side_of(c.x + 0.5, c.y + 0.5) != 0:
					return
				q.voracity -= 1
				q.leap_until = 0.0
				qe.pos = Vector3(c.x + 0.5, world.walk_height(c.x, c.y), c.y + 0.5)
				qe.flow = PackedInt32Array()
				_add_authority(0, 1, "Membranous Wings")
			"mandibles":
				if not has_mutation("Mandibles") or time < q.cd_mandibles or q.voracity < 1:
					return
				var t := _nearest(qe, func(o: Ent): return _targetable(o, 0), 1.5)
				if t == null:
					return
				var pl: Dictionary = players[0]
				if pl.gold >= 5:
					pl.gold -= 5
				elif pl.wood + pl.stone >= 10:
					var w := minf(pl.wood, 10.0)
					pl.wood -= w
					pl.stone -= 10.0 - w
				else:
					return
				q.voracity -= 1
				q.cd_mandibles = time + Config.f("mandibles_cooldown", 15)
				_damage(t, Config.f("mandibles_damage", 10), 0, "mandibles", qe)
			"scaphism":
				if not has_mutation("Scaphism") or q.voracity < 1:
					return
				var t := _nearest(qe, func(o: Ent): return o.faction == 0 and (is_larvae_kind(o.kind) or o.kind == Kind.COCOON), 2.0)
				if t == null:
					return
				ents.erase(t.id)
				q.voracity -= 1
				qe.buffs["scaphism"] = time + Config.f("scaphism_seconds", 20)
				_add_authority(0, 1, "Scaphism")
		return

	# Briar abilities. Most act through a chosen Briar.
	if name == "burst":
		for id in args[0]:
			if not ents.has(id) or ents[id].kind != Kind.SAPLING or ents[id].faction != 1:
				continue
			var s: Ent = ents[id]
			var t := _nearest(s, func(o: Ent): return _targetable(o, 1), 1.5)
			if t == null:
				continue
			ents.erase(s.id)
			_damage(t, Config.f("burst_damage", 10), 1, "burst", s)
		return
	var bid := int(args[0])
	if not ents.has(bid) or ents[bid].kind != Kind.BRIAR or ents[bid].faction != 1:
		return
	var b: Ent = ents[bid]
	match name:
		"barrage":
			var c := Vector2i(int(args[1]), int(args[2]))
			if barrage_error(b.pos, b.thorns, b.cd, c) != "":
				return
			if not _spend_resources(1, Config.f("barrage_cost_resources", 5)):
				return
			b.thorns -= 1
			b.cd = time + Config.f("barrage_cooldown", 6)
			var to := Vector3(c.x + 0.5, world.walk_height(c.x, c.y), c.y + 0.5)
			var from := b.pos + Vector3(0, 4, 0)
			var flight := 0.4 + _flat_dist(from, to) * 0.04
			impacts.append({"t": time + flight, "pos": to, "briar": b.id})
			Net.broadcast_fx("barrage", from, to, flight)
		"clear":
			if b.thorns < 1:
				return
			var tid := int(args[1])
			if not ents.has(tid):
				return
			var t: Ent = ents[tid]
			if t.faction == 1 or not (is_building_kind(t.kind) or t.kind == Kind.EGG):
				return
			if not _undefended(t) or _flat_dist(b.pos, t.pos) > barrage_range(b.pos):
				return
			if in_grace() and VoxelWorld.side_of(t.pos.x, t.pos.z) != 1:
				return
			b.thorns -= 1
			t.killer = 1
			t.hp = 0.0
			Net.broadcast_fx("barrage", b.pos + Vector3(0, 4, 0), t.pos, 0.6)
		"suneater":
			var near := []
			for o: Ent in ents.values():
				if o.faction == 1 and o.kind == Kind.SAPLING and _flat_dist(o.pos, b.pos) <= 4.0 + b.radius:
					near.append(o)
			if near.size() < 2 or b.thorns >= int(Config.f("thorns_max", 10)):
				return
			if not _spend_resources(1, Config.f("sun_eater_resources", 15)):
				return
			ents.erase(near[0].id)
			ents.erase(near[1].id)
			b.thorns = mini(b.thorns + 2, int(Config.f("thorns_max", 10)))
		"consume":
			var t := _nearest(b, func(o: Ent): return o.faction == 1 and o.kind == Kind.THICKET, 3.0)
			if t == null:
				return
			ents.erase(t.id)
			_rebuild_blocked()
			b.thorns = mini(b.thorns + 1, int(Config.f("thorns_max", 10)))


func barrage_range(p: Vector3) -> float:
	var r := Config.f("barrage_range", 24)
	for s in state.values():
		if s.kind == Kind.THICKET and s.faction == 1 and Vector2(s.pos.x - p.x, s.pos.z - p.z).length() <= 3.0:
			return r + Config.f("thicket_range_bonus", 8)
	return r


func barrage_error(from: Vector3, thorns: int, cd: float, c: Vector2i) -> String:
	if thorns < 1:
		return "No Thorns left."
	if time < cd:
		return "Barrage is reloading."
	if not _in_map(c) or world.walk_height(c.x, c.y) < 0:
		return "Can't target that."
	if Vector2(c.x + 0.5 - from.x, c.y + 0.5 - from.z).length() > barrage_range(from):
		return "Out of range."
	if in_grace() and VoxelWorld.side_of(c.x + 0.5, c.y + 0.5) != 1:
		return "No Barrage across the stream during the grace period."
	var p: Dictionary = players[1]
	if p.wood + p.stone + p.gold < Config.f("barrage_cost_resources", 5):
		return "Needs %d resources." % Config.f("barrage_cost_resources", 5)
	return ""


func _barrage_impact(imp: Dictionary) -> void:
	var at: Vector3 = imp.pos
	var dealt := 0.0
	var rad := Config.f("barrage_radius", 3)
	var halberd := ents.has(imp.briar) and _buff(ents[imp.briar], "halberd")
	for o: Ent in ents.values().duplicate():
		if not ents.has(o.id):
			continue
		if o.kind == Kind.COCOON:
			if _flat_dist(o.pos, at) <= rad:
				_damage(o, 1.0, 1, "barrage", null)  # frees the Briar's ensnared unit
			continue
		if o.faction != 1 and _flat_dist(o.pos, at) <= rad + o.radius * 0.5 and absf(o.pos.y - at.y) < 6.0:
			if is_building_kind(o.kind) and not _undefended(o):
				continue
			dealt += _damage(o, Config.f("barrage_damage", 10) * (1.5 if halberd else 1.0), 1, "barrage", ents.get(imp.briar))
	# The crater breaks blocks (no resources).
	var cr := Config.f("barrage_crater_radius", 1.5)
	var ci := int(ceil(cr))
	var top := int(at.y) - 1
	for dy in range(-ci, ci + 1):
		for dz in range(-ci, ci + 1):
			for dx in range(-ci, ci + 1):
				if Vector3(dx, dy * 1.4, dz).length() > cr:
					continue
				var p := Vector3i(int(floor(at.x)) + dx, top + dy, int(floor(at.z)) + dz)
				var id := world.get_block(p.x, p.y, p.z)
				if id != Blocks.AIR and not Blocks.is_water(id) and not Blocks.indestructible(id, Config.b("bridge_destructible", false)) and id != Blocks.RUIN:
					_edit(p, Blocks.AIR)
	# Saplings sprout where it lands.
	if pop_of(1) < int(Config.f("population_cap", 30)):
		for i in randi_range(1, 2):
			var p = _free_spot_near(at, 0.6, false)
			if p != null:
				_spawn(Kind.SAPLING, 1, p)
	var p1: Dictionary = players[1]
	p1.barrage_dmg += dealt
	var per := Config.f("barrage_damage_per_authority", 20)
	while p1.barrage_dmg >= per:
		p1.barrage_dmg -= per
		_add_authority(1, 1, "Thistle Barrage damage")


func _nearest(e: Ent, pred: Callable, reach: float) -> Ent:
	var best: Ent = null
	var bd := INF
	for o: Ent in ents.values():
		if o == e or not pred.call(o):
			continue
		var d := _flat_dist(o.pos, e.pos) - o.radius - e.radius
		if d <= reach and d < bd:
			bd = d
			best = o
	return best


# ---------------------------------------------------------------- relics & mutations

func _give_relic(f: int, which: int) -> void:
	var r := which if which >= 0 else randi() % RELIC_NAMES.size()
	players[f].relics.append(r)
	Net.broadcast_event("Found a relic: %s" % RELIC_NAMES[r], f)


func _group(f: int, ids: Array) -> Array:
	var out := []
	for id in ids:
		if ents.has(id) and ents[id].faction == f and is_mobile_kind(ents[id].kind):
			out.append(ents[id])
	if out.is_empty():
		for e: Ent in ents.values():
			if e.faction == f and is_mobile_kind(e.kind):
				out.append(e)
	return out


func _cmd_relic(faction: int, index: int, action: String, args: Array) -> void:
	var relics: Array = players[faction].relics
	if index < 0 or index >= relics.size():
		return
	var r: int = relics[index]
	var p: Dictionary = players[faction]
	match action:
		"break":
			relics.remove_at(index)
			p.wood += 1
			p.stone += 1
			p.gold += 1
		"nest", "hinges":
			if faction != 0 or (action == "hinges" and not has_mutation("Thoracic Hinges")):
				return
			var chrys := []
			for e: Ent in ents.values():
				if e.kind == Kind.CHRYSALIS:
					chrys.append(e)
			if chrys.is_empty():
				return
			relics.remove_at(index)
			var n := 2 if action == "hinges" else 1
			for i in n:
				var ch: Ent = chrys[i % chrys.size()]
				var spot = _free_spot_near(ch.pos, ch.radius + 1.0, false)
				if spot != null:
					var eid := _spawn(Kind.EGG, 0, spot)
					ents[eid].owner_id = ch.id
			if action == "hinges":
				_add_authority(0, 1, "Thoracic Hinges")
		"use":
			if faction == 0:
				return  # Lack of Humanity: the Queen can't activate relics
			var ids: Array = args[0] if args.size() > 0 else []
			if r == Relic.WALL and args.size() < 3:
				return
			relics.remove_at(index)
			var until := time + Config.f("relic_buff_seconds", 10)
			match r:
				Relic.HALBERD:
					for e: Ent in _group(faction, ids):
						e.buffs["halberd"] = until
				Relic.SHIELD:
					for e: Ent in _group(faction, ids):
						e.buffs["shield"] = until
				Relic.HORN:
					for e: Ent in _group(faction, ids):
						e.buffs["horn"] = time + Config.f("war_horn_seconds", 15)
				Relic.STATUE:
					for e: Ent in _group(faction, ids):
						e.buffs["statue"] = time + Config.f("statue_seconds", 120)
				Relic.RALLY:
					for e: Ent in ents.values():
						if e.faction == faction:
							e.attack_cd = 0.0
							if e.kind == Kind.BRIAR:
								e.cd = 0.0
				Relic.CHEST:
					_add_authority(faction, 2, "Locked Chest")
				Relic.CHALICE:
					p.gold += 5
					_give_relic(faction, -1)
				Relic.WALL:
					var c := Vector2i(int(args[1]), int(args[2]))
					for dz in range(-2, 3):
						var col := Vector2i(c.x, c.y + dz)
						if not _in_map(col) or blocked[col.y * VoxelWorld.SX + col.x] or VoxelWorld.is_wall(col.x, col.y):
							continue
						var h := world.walk_height(col.x, col.y)
						if h < 0:
							continue
						for dy in 2:
							if world.get_block(col.x, h + dy, col.y) == Blocks.AIR:
								_edit(Vector3i(col.x, h + dy, col.y), Blocks.BUILT_BRIAR)
					_flush_edits()
			Net.broadcast_event("%s used." % RELIC_NAMES[r], faction)


func _cmd_pick_mutation(faction: int, i: int) -> void:
	var q: Dictionary = players[0]
	if faction != 0 or i < 0 or i >= q.offers.size():
		return
	var m: String = q.offers[i]
	q.mutations.append(m)
	q.offers = []
	Net.broadcast_event("Mutation: %s" % m, 0)
	if m == "Carapace" and ents.has(leader_id[0]):
		var qe: Ent = ents[leader_id[0]]
		qe.maxhp += 10.0
		qe.hp += 10.0
		_add_authority(0, 2, "Carapace")
	if q.drafts > 0:
		q.drafts -= 1
		_offer_mutations()


# ================================================================= edits & events (both sides)

func apply_edits(edits: PackedInt32Array) -> void:
	for i in range(0, edits.size(), 4):
		if not is_host:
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
	if faction != -1 and faction != my_faction and (text.begins_with("+") or text.begins_with("Found") or text.ends_with("used.") or text.begins_with("Mutation") or text.ends_with("takes shape.")):
		return  # don't reveal the enemy's private events
	var col: Color = Color.WHITE if faction == -1 else FACTION_COLORS[faction]
	event_message.emit(text, col)


func show_fx(kind: String, a: Vector3, b: Vector3, dur: float) -> void:
	if kind != "barrage":
		return
	var ball := MeshInstance3D.new()
	ball.mesh = Models.sphere(0.35)
	ball.material_override = Models.mat(Models.PETAL, 1.5)
	add_child(ball)
	ball.position = a
	var tw := create_tween()
	tw.tween_method(_fx_arc.bind(ball, a, b), 0.0, 1.0, dur)
	tw.tween_callback(_fx_burst.bind(ball, b))


func _fx_arc(t: float, ball: Node3D, a: Vector3, b: Vector3) -> void:
	ball.position = a.lerp(b, t) + Vector3(0, sin(t * PI) * (4.0 + a.distance_to(b) * 0.25), 0)


func _fx_burst(ball: Node3D, b: Vector3) -> void:
	ball.queue_free()
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.2
	tm.outer_radius = 0.5
	ring.mesh = tm
	ring.material_override = Models.mat(Models.PETAL, 2.0)
	ring.position = b + Vector3(0, 0.2, 0)
	add_child(ring)
	var t2 := ring.create_tween()
	t2.tween_property(ring, "scale", Vector3.ONE * Config.f("barrage_radius", 3) * 2.0, 0.35)
	t2.tween_callback(ring.queue_free)


func game_over(winner: int) -> void:
	if over:
		return
	over = true
	print("Game over at %.0f s, winner %d" % [time, winner])
	ended.emit(winner)


# ================================================================= snapshots

func _build_state_from_ents() -> void:
	var seen_ids := {}
	for e: Ent in ents.values():
		seen_ids[e.id] = true
		var s: Dictionary = state.get(e.id, {})
		s["kind"] = e.kind
		s["faction"] = e.faction
		s["pos"] = e.pos
		s["target"] = e.pos
		s["yaw"] = e.yaw
		s["hp"] = e.hp
		s["maxhp"] = e.maxhp
		s["flags"] = _flags(e)
		s["extra"] = _extra(e)
		s["cd"] = e.cd
		state[e.id] = s
	for id in state.keys():
		if not seen_ids.has(id):
			state.erase(id)


func _flags(e: Ent) -> int:
	var f := 0
	if e.moving:
		f |= 1
	if e.burrowed:
		f |= 2
	if e.kind == Kind.BRIAR and e.thorns == 0:
		f |= 4
	if e.carry[0] + e.carry[1] + e.carry[2] > 0:
		f |= 8
	if e.kind == Kind.SEED and e.timer > 0.0:
		f |= 16
	if not e.buffs.is_empty():
		for k in e.buffs:
			if e.buffs[k] > time:
				f |= 32
				break
	return f


func _extra(e: Ent) -> float:
	match e.kind:
		Kind.BRIAR:
			return e.thorns
		Kind.EGG:
			return e.timer / maxf(Config.f("egg_hatch_seconds", 20), 0.1)
		Kind.COCOON:
			return e.timer / maxf(Config.f("cocoon_hatch_seconds", 20), 0.1)
		Kind.SEED:
			return e.timer / maxf(Config.f("bloom_seconds", 30), 0.1)
		Kind.CHRYSALIS:
			return e.timer / maxf(Config.f("chrysalis_egg_seconds", 30), 0.1)
		Kind.THICKET:
			return e.timer / maxf(Config.f("thicket_sapling_seconds", 30), 0.1)
	return 0.0


func _send_snapshot() -> void:
	var header := {"time": time, "raining": raining, "players": players, "leaders": leader_id}
	var arr := PackedFloat32Array()
	for e: Ent in ents.values():
		var s: Dictionary = state[e.id]
		arr.append_array([e.id, e.kind, e.faction, e.pos.x, e.pos.y, e.pos.z, e.yaw, e.hp, e.maxhp, s.flags, s.extra, e.cd])
	Net.send_snapshot(header, arr)


func apply_snapshot(header: Dictionary, arr: PackedFloat32Array) -> void:
	if is_host:
		return
	time = header.time
	raining = header.raining
	players = header.players
	leader_id = header.leaders
	var seen_ids := {}
	for i in range(0, arr.size(), 12):
		var id := int(arr[i])
		seen_ids[id] = true
		var s: Dictionary = state.get(id, {})
		var p := Vector3(arr[i + 3], arr[i + 4], arr[i + 5])
		if not s.has("pos") or s.pos.distance_to(p) > 4.0:
			s["pos"] = p
		s["target"] = p
		s["kind"] = int(arr[i + 1])
		s["faction"] = int(arr[i + 2])
		s["yaw"] = arr[i + 6]
		s["hp"] = arr[i + 7]
		s["maxhp"] = arr[i + 8]
		s["flags"] = int(arr[i + 9])
		s["extra"] = arr[i + 10]
		s["cd"] = arr[i + 11]
		state[id] = s
	for id in state.keys():
		if not seen_ids.has(id):
			state.erase(id)


# ================================================================= views

func _update_views(delta: float) -> void:
	for id in views.keys():
		if not state.has(id) or views[id].get_meta("kind") != state[id].kind:
			views[id].queue_free()
			views.erase(id)
			if not state.has(id):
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
		var bob := 0.0
		if s.flags & 1 and s.kind != Kind.BRIAR:
			bob = absf(sin(time * 9.0 + id)) * 0.1
		if s.flags & 2:
			bob = -0.9  # burrowed Root Sapling
		model.position.y = bob
		if s.kind == Kind.QUEEN:
			var st: int = players[0].get("stage", 0)
			model.scale = model.scale.lerp(Vector3.ONE * (0.42 + 0.1 * st), delta * 2.0)
		elif s.kind == Kind.SEED and s.flags & 16:
			model.scale = Vector3.ONE * (1.0 + 0.1 * sin(time * 6.0))
		# Hide enemies outside your vision or line of sight.
		var visible_now := true
		if s.faction != my_faction:
			visible_now = seen.has(id) and not (s.flags & 2)
		v.visible = visible_now
		v.get_node("Ring").visible = selected.has(id) or id == sel_building
		var bar: Node3D = v.get_node("Bar")
		var frac := clampf(s.hp / maxf(s.maxhp, 1.0), 0.0, 1.0)
		bar.visible = frac < 0.999 or selected.has(id)
		bar.get_node("Fill").scale.x = maxf(frac, 0.001)
		bar.get_node("Fill").position.x = -(1.0 - frac) * 0.5 * bar.get_meta("w")
		var lab: Label3D = v.get_node("Label")
		lab.visible = false
		if s.kind == Kind.BRIAR:
			lab.visible = visible_now
			lab.text = "Thorns %d" % int(s.extra) if s.extra > 0 else "FRENZIED"
		elif (s.kind == Kind.EGG or s.kind == Kind.COCOON or s.kind == Kind.SEED) and s.extra > 0.0 and s.faction == my_faction:
			lab.visible = true
			lab.text = "%d%%" % int(s.extra * 100)


func _make_view(s: Dictionary) -> Node3D:
	var v := Node3D.new()
	v.set_meta("kind", s.kind)
	var model := Node3D.new()
	model.name = "Model"
	v.add_child(model)
	var height := 1.8
	var ring_r := 0.5
	match s.kind:
		Kind.QUEEN:
			Models.lavender_queen(model)
			model.scale = Vector3.ONE * 0.42
			height = 4.2
			ring_r = 1.2
		Kind.BRIAR:
			Models.briar_mother(model)
			model.scale = Vector3.ONE * 0.45
			height = 5.0
			ring_r = 1.5
		Kind.LARVAE:
			Models.lavender_drone(model, 0.6)
			height = 1.4
		Kind.WORKER:
			Models.worker_larvae(model)
			height = 1.4
		Kind.COCOON:
			Models.cocoon(model)
			height = 1.4
		Kind.EGG:
			Models.egg(model)
			height = 1.0
		Kind.CHRYSALIS:
			Models.chrysalis(model)
			height = 3.6
			ring_r = 1.6
		Kind.SAPLING:
			Models.briarling(model)
			model.scale = Vector3.ONE * 0.6
			height = 1.4
		Kind.ROOT:
			Models.root_sapling(model)
			height = 1.2
		Kind.SEED:
			Models.seed_pod(model)
			model.scale = Vector3.ONE * 0.7
			height = 1.5
		Kind.THICKET:
			Models.thicket(model)
			height = 2.8
			ring_r = 1.6
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = ring_r - 0.07
	tm.outer_radius = ring_r
	ring.mesh = tm
	ring.material_override = Models.mat(FACTION_COLORS[s.faction], 2.0)
	ring.position.y = 0.08
	ring.visible = false
	v.add_child(ring)
	var w := 0.8 if height < 3.0 else 2.0
	var bar := Node3D.new()
	bar.name = "Bar"
	bar.set_meta("w", w)
	bar.position.y = height
	v.add_child(bar)
	var bg := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, 0.1)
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
	qf.size = Vector2(w, 0.08)
	fill.mesh = qf
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color("6fdc6f") if s.faction == my_faction else Color("e05050")
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.render_priority = 1
	fill.material_override = fm
	bar.add_child(fill)
	var lab := Label3D.new()
	lab.name = "Label"
	lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lab.position.y = height + 0.35
	lab.font_size = 40
	lab.pixel_size = 0.006
	lab.outline_size = 8
	lab.no_depth_test = true
	lab.visible = false
	v.add_child(lab)
	return v


func _update_marks() -> void:
	var marks: Array = players[my_faction].get("marks", [])
	var sig := marks.size() * 7919
	for m in marks:
		sig = (sig * 31 + m.x * 7 + m.y * 13 + m.z * 17) & 0xffffff
	if sig == marks_sig:
		return
	marks_sig = sig
	var mm := marks_mm.multimesh
	mm.instance_count = marks.size()
	for i in marks.size():
		var m: Vector3i = marks[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(m) + Vector3(0.5, 0.5, 0.5)))


# ================================================================= fog of war, night, rain

func vision_radius() -> float:
	var r := lerpf(Config.f("vision_day", 16), Config.f("vision_night", 8), night_amt)
	return r * lerpf(1.0, Config.f("vision_rain_multiplier", 0.75), rain_amt)


func _update_fog() -> void:
	vis.fill(0)
	var base := vision_radius()
	var sx := VoxelWorld.SX
	var sz := VoxelWorld.SZ
	var eyes := []
	for s in state.values():
		if s.faction != my_faction:
			continue
		var r := base
		if s.kind == Kind.EGG or s.kind == Kind.COCOON:
			r *= 0.3
		eyes.append([s.pos + Vector3(0, 1.2, 0), r])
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
	# Terrain blocks vision: enemies need a clear line of sight from one of your units.
	seen.clear()
	for id in state:
		var s: Dictionary = state[id]
		if s.faction == my_faction:
			continue
		var cx := clampi(int(s.pos.x), 0, sx - 1)
		var cz := clampi(int(s.pos.z), 0, sz - 1)
		if vis[cz * sx + cx] != 1:
			continue
		var tgt: Vector3 = s.pos + Vector3(0, 1.0 if not is_building_kind(s.kind) else 2.0, 0)
		for eye in eyes:
			if Vector2(eye[0].x - tgt.x, eye[0].z - tgt.z).length() <= eye[1] and world.line_of_sight(eye[0], tgt):
				seen[id] = true
				break


func _update_atmosphere(delta: float) -> void:
	var night := is_night_at(time)
	if night != was_night:
		was_night = night
		event_message.emit("Night falls. Your creatures can see less." if night else "Dawn breaks.", Color("b7c4ff"))
	night_amt = move_toward(night_amt, 1.0 if night else 0.0, delta / 8.0)
	rain_amt = move_toward(rain_amt, 1.0 if raining else 0.0, delta / 5.0)
	terrain.set_darkness(night_amt, rain_amt)
	sun.light_energy = lerpf(0.9, 0.12, night_amt) * lerpf(1.0, 0.6, rain_amt)
	sun.light_color = Color("fff4e0").lerp(Color("8fa0ff"), night_amt)
	env.ambient_light_energy = lerpf(0.55, 0.25, night_amt)
	var sm: ProceduralSkyMaterial = env.sky.sky_material
	var day_top := Color("6fa8e8").lerp(Color("6c7688"), rain_amt)
	var day_hor := Color("c4dcf2").lerp(Color("9aa3ad"), rain_amt)
	sm.sky_top_color = day_top.lerp(Color("0b0f24"), night_amt)
	sm.sky_horizon_color = day_hor.lerp(Color("1d2340"), night_amt)
	sm.ground_horizon_color = sm.sky_horizon_color
	env.fog_light_color = sm.sky_horizon_color
	env.fog_density = 0.002 + 0.01 * rain_amt
	rain_fx.emitting = rain_amt > 0.3
	rain_fx.global_position = rts.global_position + Vector3(0, 28, 0)


# ================================================================= abilities shown to the player

## The abilities the current selection can use, for the HUD and hotkeys 1-6.
## Each: {id, name, cost, ready (bool), why (String), target ("" | "ground" | "entity")}
func selection_abilities() -> Array:
	var out := []
	var sel := selected.keys().filter(func(i): return state.has(i))
	if sel.is_empty():
		return out
	var p: Dictionary = players[my_faction]
	var lid: int = leader_id[my_faction]
	if my_faction == 0 and lid in sel:
		var vor: float = p.voracity
		var ecd := Config.f("ensnare_cooldown_abdomen", 3) if "Abdomen" in p.mutations else Config.f("ensnare_cooldown", 8)
		out.append(_ab("ensnare", "Ensnare", "1 Voracity, %ds" % ecd, vor >= 1 and time >= p.cd_ensnare, ""))
		out.append(_ab("verdant", "Verdant Voracity", "2 Voracity", vor >= 2 and time >= p.cd_verdant, "ground"))
		out.append(_ab("law", "Law of Nature", "eat a Larvae", time >= p.cd_law, ""))
		if "Membranous Wings" in p.mutations:
			out.append(_ab("leap", "Leap", "1 Voracity", vor >= 1 and time <= p.leap_until, "ground"))
		if "Mandibles" in p.mutations:
			out.append(_ab("mandibles", "Mandibles", "1 Vor + 5 Gold", vor >= 1 and time >= p.cd_mandibles, ""))
		if "Scaphism" in p.mutations:
			out.append(_ab("scaphism", "Scaphism", "1 Voracity", vor >= 1, ""))
		for a in out:
			var cdk: String = "cd_" + a.id
			if p.has(cdk) and p[cdk] > time:
				a.name += " (%ds)" % ceili(p[cdk] - time)
		return out
	if my_faction == 1:
		var briar := -1
		for i in sel:
			if state[i].kind == Kind.BRIAR:
				briar = i
				break
		if briar != -1:
			var b: Dictionary = state[briar]
			var thorns := int(b.extra)
			var rel := ""
			if time < b.cd:
				rel = " (%ds)" % ceili(b.cd - time)
			out.append(_ab("barrage", "Thistle Barrage" + rel, "1 Thorn + 5 res", thorns >= 1 and time >= b.cd, "ground"))
			out.append(_ab("clear", "Clear Structures", "1 Thorn", thorns >= 1, "entity"))
			out.append(_ab("suneater", "Sun Eater", "2 Saplings + 15 res", thorns < Config.f("thorns_max", 10), ""))
			out.append(_ab("consume", "Consume Thicket", "a Thicket", true, ""))
			for a in out:
				a["briar"] = briar
			return out
		for i in sel:
			if state[i].kind == Kind.SAPLING:
				out.append(_ab("burst", "Bursting Into Bloom", "the Saplings", true, ""))
				break
	return out


func _ab(id: String, name: String, cost: String, ready: bool, target: String) -> Dictionary:
	return {"id": id, "name": name, "cost": cost, "ready": ready, "target": target}


func use_ability(a: Dictionary) -> void:
	if a.target != "":
		target_ability = a.id
		set_meta("target_briar", a.get("briar", -1))
		mode = Mode.TARGET
		event_message.emit("Choose a target for %s (Esc to cancel)." % a.name, Color.GRAY)
		return
	var sel := selected.keys().filter(func(i): return state.has(i))
	match a.id:
		"burst":
			Net.send_command("ability", ["burst", sel])
		"suneater", "consume":
			Net.send_command("ability", [a.id, a.briar])
		_:
			Net.send_command("ability", [a.id])


func use_relic(index: int, action: String) -> void:
	var r: int = players[my_faction].relics[index]
	if action == "use" and r == Relic.WALL:
		target_ability = "wall:%d" % index
		mode = Mode.TARGET
		event_message.emit("Click where the Overgrown Wall should rise.", Color.GRAY)
		return
	Net.send_command("relic", [index, action, selected.keys()])


func _fire_target(hit: Dictionary, screen: Vector2) -> void:
	var t := target_ability
	target_ability = ""
	mode = Mode.COMMAND
	if t.begins_with("wall:"):
		if not hit.is_empty():
			Net.send_command("relic", [int(t.substr(5)), "use", selected.keys(), hit.pos.x, hit.pos.z])
		return
	match t:
		"verdant", "leap":
			if not hit.is_empty():
				Net.send_command("ability", [t, hit.pos.x, hit.pos.z])
		"barrage":
			if not hit.is_empty():
				var bid: int = get_meta("target_briar", -1)
				if state.has(bid):
					var err := barrage_error(state[bid].pos, int(state[bid].extra), state[bid].cd, Vector2i(hit.pos.x, hit.pos.z))
					if err != "":
						event_message.emit(err, Color("ff9a7a"))
						return
				Net.send_command("ability", ["barrage", bid, hit.pos.x, hit.pos.z])
		"clear":
			var id := _entity_at_screen(screen)
			if id != -1 and state[id].faction != my_faction:
				Net.send_command("ability", ["clear", get_meta("target_briar", -1), id])


# ================================================================= input

func _update_input(delta: float) -> void:
	dig_cd -= delta
	hover_box.visible = false
	if over or _mouse_over_ui():
		return
	var hit := _ray_hit()
	var mat := hover_box.material_override as StandardMaterial3D
	if mode == Mode.DIG or mode == Mode.PLACE:
		if not hit.is_empty():
			var p: Vector3i = hit.pos
			if mode == Mode.PLACE:
				p += hit.normal
			hover_box.visible = true
			hover_box.scale = Vector3.ONE
			hover_box.position = Vector3(p) + Vector3(0.5, 0.5, 0.5)
			var miners := _selected_miners()
			var ok := true
			if mode == Mode.DIG:
				ok = not Blocks.indestructible(hit.id, Config.b("bridge_destructible", false)) and not Blocks.is_water(hit.id)
				if miners.is_empty():
					ok = ok and can_edit_at(my_faction, p, false) == ""
			else:
				ok = can_edit_at(my_faction, p, true) == ""
			mat.albedo_color = (Color(1.0, 0.85, 0.3, 0.35) if not miners.is_empty() and mode == Mode.DIG else Color(0.4, 1, 0.5, 0.3)) if ok else Color(1, 0.3, 0.3, 0.3)
			if dig_hold and dig_cd <= 0.0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				dig_cd = 0.12
				if mode == Mode.PLACE:
					Net.send_command("place", [p.x, p.y, p.z])
				elif not miners.is_empty():
					Net.send_command("mark", [p.x, p.y, p.z, miners])
				else:
					Net.send_command("dig", [p.x, p.y, p.z])
	elif (mode == Mode.BUILD or mode == Mode.SEED) and not hit.is_empty():
		var c := Vector2i(hit.pos.x, hit.pos.z)
		var err := build_error(my_faction, build_kind, c) if mode == Mode.BUILD else seed_error(my_faction, c)
		hover_box.visible = true
		var h := world.walk_height(c.x, c.y)
		if mode == Mode.BUILD:
			hover_box.scale = Vector3(3, 2, 3)
			hover_box.position = Vector3(c.x + 0.5, h + 1.0, c.y + 0.5)
		else:
			hover_box.scale = Vector3.ONE
			hover_box.position = Vector3(c.x + 0.5, h + 0.5, c.y + 0.5)
		mat.albedo_color = Color(0.4, 1, 0.5, 0.3) if err == "" else Color(1, 0.3, 0.3, 0.3)
		set_meta("hover_error", err)
	elif mode == Mode.TARGET and not hit.is_empty():
		hover_box.visible = true
		var r := Config.f("barrage_radius", 3) * 2.0 if target_ability == "barrage" else 1.0
		hover_box.scale = Vector3(r, 0.3, r)
		hover_box.position = Vector3(hit.pos.x + 0.5, hit.pos.y + 1.1, hit.pos.z + 0.5)
		mat.albedo_color = Color(1, 0.6, 0.3, 0.35)


func _selected_miners() -> Array:
	var out := []
	for id in selected:
		if state.has(id) and is_miner_kind(state[id].kind):
			out.append(id)
	return out


func _mouse_over_ui() -> bool:
	return get_viewport().gui_get_hovered_control() != null


func _ray_hit() -> Dictionary:
	var mp := get_viewport().get_mouse_position()
	var cam := rts.cam
	return world.raycast(cam.project_ray_origin(mp), cam.project_ray_normal(mp))


func set_mode(m: int, kind: int = -1) -> void:
	if m == Mode.SEED and my_faction != 1:
		return
	mode = m
	build_kind = kind
	if m == Mode.BUILD and kind == -1:
		build_kind = Kind.CHRYSALIS if my_faction == 0 else Kind.THICKET


func _unhandled_input(event: InputEvent) -> void:
	if over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Z: set_mode(Mode.DIG)
			KEY_X: set_mode(Mode.PLACE)
			KEY_B: set_mode(Mode.BUILD)
			KEY_V: set_mode(Mode.SEED)
			KEY_H: Net.send_command("hatch", [(int(players[my_faction].hatch) + 1) % 3])
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
				var abl := selection_abilities()
				var i: int = event.keycode - KEY_1
				if i < abl.size():
					use_ability(abl[i])
			KEY_ESCAPE:
				if mode != Mode.COMMAND:
					set_mode(Mode.COMMAND)
					target_ability = ""
				else:
					selected.clear()
					sel_building = -1
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				match mode:
					Mode.COMMAND:
						dragging = true
						drag_start = event.position
					Mode.DIG, Mode.PLACE:
						dig_hold = true
						dig_cd = 0.0
					Mode.BUILD, Mode.SEED:
						var hit := _ray_hit()
						if not hit.is_empty():
							var err: String = get_meta("hover_error", "")
							if err != "":
								event_message.emit(err, Color("ff9a7a"))
							elif mode == Mode.BUILD:
								Net.send_command("build", [build_kind, hit.pos.x, hit.pos.z])
								set_mode(Mode.COMMAND)
							else:
								Net.send_command("seed", [hit.pos.x, hit.pos.z])
					Mode.TARGET:
						_fire_target(_ray_hit(), event.position)
			else:
				dig_hold = false
				if dragging:
					dragging = false
					_finish_selection(drag_start, event.position, event.shift_pressed)
				if select_rect:
					select_rect.visible = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if mode != Mode.COMMAND:
				set_mode(Mode.COMMAND)
				target_ability = ""
			else:
				_order(event.position)
	elif event is InputEventMouseMotion and dragging and select_rect:
		var a: Vector2 = drag_start
		var b: Vector2 = event.position
		select_rect.position = Vector2(minf(a.x, b.x), minf(a.y, b.y))
		select_rect.size = (a - b).abs()
		select_rect.visible = select_rect.size.length() > 6.0


func _screen_pos(s: Dictionary) -> Vector2:
	var p: Vector3 = s.pos + Vector3(0, 0.8, 0)
	if rts.cam.is_position_behind(p):
		return Vector2(-9999, -9999)
	return rts.cam.unproject_position(p)


func _entity_at_screen(p: Vector2) -> int:
	var best := -1
	var best_d := 30.0
	for id in state:
		var s: Dictionary = state[id]
		if not views.has(id) or not views[id].visible:
			continue
		var big: bool = is_leader_kind(s.kind) or is_building_kind(s.kind)
		var sp := _screen_pos(s)
		if big:
			sp = rts.cam.unproject_position(s.pos + Vector3(0, 1.8, 0))
		var d := sp.distance_to(p)
		var lim := 60.0 if big else 30.0
		if d < lim and d < best_d + (30.0 if big else 0.0):
			best_d = d
			best = id
	return best


func _finish_selection(a: Vector2, b: Vector2, add: bool) -> void:
	if not add:
		selected.clear()
		sel_building = -1
	if a.distance_to(b) < 6.0:
		var id := _entity_at_screen(b)
		if id != -1 and state[id].faction == my_faction:
			var s: Dictionary = state[id]
			if is_mobile_kind(s.kind):
				var now := Time.get_ticks_msec() / 1000.0
				if now - last_click_t < 0.35 and last_click_kind == s.kind:
					# Double-click: everything of that type on screen.
					var vp := get_viewport().get_visible_rect()
					for oid in state:
						var o: Dictionary = state[oid]
						if o.faction == my_faction and o.kind == s.kind and vp.has_point(_screen_pos(o)):
							selected[oid] = true
				selected[id] = true
				last_click_t = now
				last_click_kind = s.kind
			else:
				sel_building = id
		return
	var r := Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (a - b).abs())
	for id in state:
		var s: Dictionary = state[id]
		if s.faction == my_faction and is_mobile_kind(s.kind) and r.has_point(_screen_pos(s)):
			selected[id] = true


func _order(p: Vector2) -> void:
	var ids := selected.keys().filter(func(i): return state.has(i))
	if ids.is_empty():
		return
	var target := _entity_at_screen(p)
	if target != -1 and state[target].faction != my_faction:
		Net.send_command("attack", [ids, target])
		return
	var hit := _ray_hit()
	if hit.is_empty():
		return
	var miners := _selected_miners()
	var hid: int = hit.id
	if not miners.is_empty() and miners.size() == ids.size() and Blocks.is_solid(hid) \
			and not Blocks.indestructible(hid, Config.b("bridge_destructible", false)) \
			and (Blocks.resource_of(hid) != Blocks.RES_NONE or hit.normal.y == 0):
		Net.send_command("mark", [hit.pos.x, hit.pos.y, hit.pos.z, miners])
		return
	Net.send_command("move", [ids, hit.pos.x, hit.pos.z])
