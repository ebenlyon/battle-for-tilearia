class_name VoxelWorld
extends RefCounted
## Block data for the fixed 100 x 100 map, plus terrain queries used by units and the camera.
## X runs west (forest) to east (jungle). Z runs north to south. A mountain wall surrounds the map.

const SX := 100
const SZ := 100
const SY := 32
const WATER_TOP := 8          # sea level: top water block
const FOREST_TOP := 18        # forest plateau, 10 blocks (about 30 ft) above the water
const JUNGLE_TOP := 21        # jungle plateau, 13 blocks (about 40 ft) above the water
const GROUND := FOREST_TOP    # kept for older callers
const BRIDGE_Z0 := 43
const BRIDGE_Z1 := 57         # exclusive
const BRIDGE_FIRST_LAYER := 3
const STREAM_HALF := 14.0     # distance from the stream center to the plateau edge
const QUEEN_POS := Vector2i(12, 50)
const BRIAR_POS := Vector2i(88, 50)

var data := PackedByteArray()
## Height a unit stands at in each column, or -1 when the column can't be walked on.
var walk_h := PackedInt32Array()


func _init() -> void:
	data.resize(SX * SY * SZ)
	walk_h.resize(SX * SZ)


static func idx(x: int, y: int, z: int) -> int:
	return (y * SZ + z) * SX + x


func in_bounds(x: int, y: int, z: int) -> bool:
	return x >= 0 and x < SX and y >= 0 and y < SY and z >= 0 and z < SZ


func get_block(x: int, y: int, z: int) -> int:
	if x < 0 or x >= SX or z < 0 or z >= SZ or y < 0:
		return Blocks.MOUNTAIN
	if y >= SY:
		return Blocks.AIR
	return data[(y * SZ + z) * SX + x]


func set_block(x: int, y: int, z: int, id: int) -> void:
	if in_bounds(x, y, z):
		data[idx(x, y, z)] = id
		_update_walk(x, z)


## Top block of a column (ignoring leaves), and its y. Returns Vector2i(id, y).
func top_block(x: int, z: int) -> Vector2i:
	for y in range(SY - 1, -1, -1):
		var id := get_block(x, y, z)
		if id != Blocks.AIR and not Blocks.is_leaf(id):
			return Vector2i(id, y)
	return Vector2i(Blocks.AIR, -1)


# ---------------------------------------------------------------- map shape

static func stream_center(z: float) -> float:
	return 50.0 + 2.5 * sin(z * 0.1 + 0.4)


static func is_wall(x: int, z: int) -> bool:
	return x < 1 or z < 1 or x >= SX - 1 or z >= SZ - 1 or z < 3 + int(1.5 * sin(x * 0.2))


## 0 = Carnivorous Queen (west), 1 = Briared Flower (east).
static func side_of(x: float, z: float) -> int:
	return 0 if x < stream_center(z) else 1


static func in_stream_zone(x: float, z: float) -> bool:
	return absf(x - stream_center(z)) < STREAM_HALF


static func plateau_top(x: float, z: float) -> int:
	return FOREST_TOP if side_of(x, z) == 0 else JUNGLE_TOP


static func _hash(x: int, z: int, salt: int) -> float:
	var h := (x * 374761393 + z * 668265263 + salt * 982451653) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h % 100000) / 100000.0


## Height of the stream bed or bank at distance d from the stream center.
func _stream_top(d: float, plateau: int) -> int:
	if d < 5.5:
		return 2
	if d < 8.0:
		return 6
	if d < 10.0:
		return WATER_TOP + 1
	if d < STREAM_HALF:
		return WATER_TOP + 1 + int(round((d - 10.0) / (STREAM_HALF - 10.0) * float(plateau - WATER_TOP - 1)))
	return 999


func generate() -> void:
	data.fill(Blocks.AIR)
	for z in SZ:
		var cx := stream_center(z)
		for x in SX:
			if is_wall(x, z):
				var wall_top := 27 + int(2.0 * sin(x * 0.3) + 1.5 * sin(z * 0.37))
				for y in range(0, mini(wall_top, SY - 1) + 1):
					data[idx(x, y, z)] = Blocks.BEDROCK if y == 0 else Blocks.MOUNTAIN
				continue
			var d := absf(x - cx)
			var forest := x < cx
			var plateau := FOREST_TOP if forest else JUNGLE_TOP
			var top := plateau
			var near_leader := Vector2(x, z).distance_to(Vector2(QUEEN_POS)) < 6.0 \
					or Vector2(x, z).distance_to(Vector2(BRIAR_POS)) < 6.0
			var bump := 0.8 * sin(x * 0.5) * cos(z * 0.43) + 0.7 * sin((x + z) * 0.31)
			if bump > 0.75 and not near_leader:
				top += 1
			var st := _stream_top(d, plateau)
			var water := false
			var water_id := Blocks.WATER_DEEP if d < 8.0 else Blocks.WATER_SHALLOW
			if st < top:
				top = st
				water = st < WATER_TOP
			var bank := d < STREAM_HALF
			for y in range(0, top + 1):
				var id := Blocks.STONE
				if y == 0:
					id = Blocks.BEDROCK
				elif y == top:
					if d < 10.0:
						id = Blocks.SAND
					elif bank:
						id = Blocks.DIRT
					else:
						id = Blocks.GRASS_FOREST if forest else Blocks.GRASS_JUNGLE
				elif y >= top - 2:
					if d < 10.0:
						id = Blocks.SAND
					elif bank and _hash(x + y, z, 9) < 0.18:
						id = Blocks.ORE  # gold veins near the bridge
					else:
						id = Blocks.SOIL_FOREST if forest else Blocks.DIRT
				elif _hash(x * 3 + y, z, 11) < 0.03:
					id = Blocks.ORE   # rare deep veins
				data[idx(x, y, z)] = id
			if water:
				for y in range(top + 1, WATER_TOP + 1):
					data[idx(x, y, z)] = water_id
	_plant_trees()
	for z in SZ:
		for x in SX:
			_update_walk(x, z)


func _plant_trees() -> void:
	for z in range(3, SZ - 3):
		for x in range(3, SX - 3):
			if is_wall(x, z) or is_wall(x, z - 2):
				continue
			var cx := stream_center(z)
			if absf(x - cx) < STREAM_HALF + 2.0:
				continue
			var p := Vector2(x, z)
			if p.distance_to(Vector2(QUEEN_POS)) < 8.0 or p.distance_to(Vector2(BRIAR_POS)) < 8.0:
				continue
			var forest := x < cx
			var chance := 0.03 if forest else 0.045
			if _hash(x, z, 3) > chance:
				continue
			var base := plateau_top(x, z)
			while get_block(x, base + 1, z) != Blocks.AIR:
				base += 1
			var trunk_h := (3 + int(_hash(x, z, 5) * 3.0)) if forest else (4 + int(_hash(x, z, 5) * 3.0))
			var wood := Blocks.WOOD_FOREST if forest else Blocks.WOOD_JUNGLE
			var leaf := Blocks.LEAF_FOREST if forest else Blocks.LEAF_JUNGLE
			var r := 2
			var cy := base + trunk_h
			for dy in range(-r, r + 1):
				for dz in range(-r, r + 1):
					for dx in range(-r, r + 1):
						if dx * dx + dy * dy * 2 + dz * dz <= r * r + 1:
							var lx := x + dx
							var ly := cy + dy
							var lz := z + dz
							if in_bounds(lx, ly, lz) and data[idx(lx, ly, lz)] == Blocks.AIR:
								data[idx(lx, ly, lz)] = leaf
			for y in range(base + 1, base + trunk_h + 1):
				data[idx(x, y, z)] = wood


# ---------------------------------------------------------------- land bridge

## Walk height the bridge reaches at x: it ramps from the forest plateau to the jungle plateau.
static func bridge_top(x: float, z: float) -> int:
	var cx := stream_center(z)
	var t := clampf((x - (cx - STREAM_HALF)) / (STREAM_HALF * 2.0), 0.0, 1.0)
	return FOREST_TOP + int(round(t * float(JUNGLE_TOP - FOREST_TOP)))


func bridge_layer_count() -> int:
	return JUNGLE_TOP - BRIDGE_FIRST_LAYER + 1


## Fills one horizontal layer of the land bridge. Returns the changed cells.
func raise_bridge_layer(layer: int) -> Array:
	var y := BRIDGE_FIRST_LAYER + layer
	var changed := []
	for z in range(BRIDGE_Z0, BRIDGE_Z1):
		var cx := stream_center(z)
		for x in range(int(cx - STREAM_HALF) - 1, int(cx + STREAM_HALF) + 2):
			if x < 1 or x >= SX - 1 or y > bridge_top(x, z):
				continue
			var id := get_block(x, y, z)
			if id == Blocks.AIR or Blocks.is_water(id):
				data[idx(x, y, z)] = Blocks.BRIDGE
				changed.append(Vector3i(x, y, z))
				_update_walk(x, z)
	return changed


## Ruins on the land bridge: three at each end. Each is 3 ruin stone blocks.
static func ruin_sites() -> Array:
	var out := []
	for side in [-1.0, 1.0]:
		for z in [46, 50, 54]:
			var x := int(round(stream_center(z) + side * (STREAM_HALF - 4.0)))
			out.append(Vector2i(x, z))
	return out


func ruin_blocks(site: Vector2i) -> Array:
	var y := bridge_top(site.x, site.y) + 1
	return [Vector3i(site.x, y, site.y), Vector3i(site.x, y + 1, site.y), Vector3i(site.x + 1, y, site.y)]


# ---------------------------------------------------------------- walking

func _update_walk(x: int, z: int) -> void:
	var h := -1
	for y in range(SY - 1, -1, -1):
		var id: int = data[idx(x, y, z)]
		if id == Blocks.AIR or Blocks.is_leaf(id):
			continue
		if Blocks.is_trunk(id) or Blocks.is_water(id) or id == Blocks.MOUNTAIN:
			h = -1
		else:
			h = y + 1
		break
	walk_h[z * SX + x] = h


func walk_height(x: int, z: int) -> int:
	if x < 0 or x >= SX or z < 0 or z >= SZ:
		return -1
	return walk_h[z * SX + x]


## Block a unit standing in this column stands on.
func ground_block(x: int, z: int) -> int:
	var h := walk_height(x, z)
	if h <= 0:
		return Blocks.AIR
	return get_block(x, h - 1, z)


## Smooth ground height under a world position, for placing units.
func ground_y_at(p: Vector3) -> float:
	var h := walk_height(int(floor(p.x)), int(floor(p.z)))
	if h < 0:
		# Standing on something unwalkable (e.g. water): use the top non-water block.
		var x := int(floor(p.x))
		var z := int(floor(p.z))
		for y in range(SY - 1, -1, -1):
			var id := get_block(x, y, z)
			if id != Blocks.AIR and not Blocks.is_water(id) and not Blocks.is_leaf(id):
				return float(y + 1)
		return 0.0
	return float(h)


## Is there water at this world position (a unit standing in it)?
func water_at(p: Vector3) -> bool:
	var x := int(floor(p.x))
	var z := int(floor(p.z))
	var y := int(floor(p.y + 0.2))
	return Blocks.is_water(get_block(x, y, z)) or Blocks.is_water(get_block(x, y + 1, z))


## Line of sight between two points through solid, non-leaf blocks.
func line_of_sight(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	var n := int(ceil(d.length() * 2.0))
	if n <= 1:
		return true
	for i in range(1, n):
		var p := a + d * (float(i) / n)
		var id := get_block(int(floor(p.x)), int(floor(p.y)), int(floor(p.z)))
		if Blocks.is_solid(id) and not Blocks.is_leaf(id):
			return false
	return true


## Ray through the blocks. Returns {} or {pos: Vector3i, normal: Vector3i, id: int}.
func raycast(origin: Vector3, dir: Vector3, max_dist: float = 400.0, hit_water := true) -> Dictionary:
	dir = dir.normalized()
	var pos := Vector3i(floori(origin.x), floori(origin.y), floori(origin.z))
	var step := Vector3i(signi(int(sign(dir.x))), signi(int(sign(dir.y))), signi(int(sign(dir.z))))
	var t_delta := Vector3(
		absf(1.0 / dir.x) if dir.x != 0.0 else INF,
		absf(1.0 / dir.y) if dir.y != 0.0 else INF,
		absf(1.0 / dir.z) if dir.z != 0.0 else INF)
	var t_max := Vector3(
		((pos.x + (1 if step.x > 0 else 0)) - origin.x) / dir.x if dir.x != 0.0 else INF,
		((pos.y + (1 if step.y > 0 else 0)) - origin.y) / dir.y if dir.y != 0.0 else INF,
		((pos.z + (1 if step.z > 0 else 0)) - origin.z) / dir.z if dir.z != 0.0 else INF)
	var normal := Vector3i.ZERO
	var t := 0.0
	while t < max_dist:
		if pos.y < SY and pos.y >= 0 and pos.x >= 0 and pos.x < SX and pos.z >= 0 and pos.z < SZ:
			var id := get_block(pos.x, pos.y, pos.z)
			if id != Blocks.AIR and (hit_water or not Blocks.is_water(id)):
				return {"pos": pos, "normal": normal, "id": id}
		elif pos.y < 0:
			return {}
		if t_max.x < t_max.y and t_max.x < t_max.z:
			pos.x += step.x
			t = t_max.x
			t_max.x += t_delta.x
			normal = Vector3i(-step.x, 0, 0)
		elif t_max.y < t_max.z:
			pos.y += step.y
			t = t_max.y
			t_max.y += t_delta.y
			normal = Vector3i(0, -step.y, 0)
		else:
			pos.z += step.z
			t = t_max.z
			t_max.z += t_delta.z
			normal = Vector3i(0, 0, -step.z)
	return {}
