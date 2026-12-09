class_name VoxelWorld
extends RefCounted
## Block data for the fixed map, plus terrain queries used by units and the camera.
## X runs west (forest) to east (jungle). Z runs north (mountain) to south.

const SX := 160
const SZ := 100
const SY := 48
const GROUND := 23          # top block of the plateaus
const WATER_TOP := 14       # top water block (9 blocks, about 30 ft, below the plateaus)
const BRIDGE_Z0 := 44
const BRIDGE_Z1 := 56       # exclusive
const BRIDGE_FIRST_LAYER := 4
const QUEEN_POS := Vector2i(22, 50)
const BRIAR_POS := Vector2i(138, 50)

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


# ---------------------------------------------------------------- map shape

static func stream_center(z: float) -> float:
	return 80.0 + 5.0 * sin(z * 0.07 + 0.5)


static func mountain_line(x: float) -> float:
	return 9.0 + 2.5 * sin(x * 0.09) + 1.5 * sin(x * 0.21 + 1.0)


## 0 = Lavender Queen (west), 1 = Briared Flowers (east).
static func side_of(x: float, z: float) -> int:
	return 0 if x < stream_center(z) else 1


static func in_stream_zone(x: float, z: float) -> bool:
	return absf(x - stream_center(z)) < 19.0


static func _hash(x: int, z: int, salt: int) -> float:
	var h := (x * 374761393 + z * 668265263 + salt * 982451653) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h % 100000) / 100000.0


func _stream_top(d: float) -> int:
	if d < 6.0:
		return 3
	if d < 10.0:
		return 11
	if d < 13.0:
		return 15
	if d < 19.0:
		return 15 + int(round((d - 13.0) / 6.0 * float(GROUND - 15)))
	return 999


func generate() -> void:
	data.fill(Blocks.AIR)
	for z in SZ:
		var cx := stream_center(z)
		for x in SX:
			var d := absf(x - cx)
			var forest := x < cx
			var zw := mountain_line(x)
			var top := GROUND
			# Gentle bumps on the plateaus, flat around the leaders.
			var bump := 0.8 * sin(x * 0.19) * cos(z * 0.23) + 0.7 * sin((x + z) * 0.11)
			var near_leader := Vector2(x, z).distance_to(Vector2(QUEEN_POS)) < 12.0 \
					or Vector2(x, z).distance_to(Vector2(BRIAR_POS)) < 12.0
			if bump > 0.6 and not near_leader:
				top += 1
			var slope := z < zw + 7.0
			if slope:
				top = GROUND + int((zw + 7.0 - z) * 1.3)
			var st := _stream_top(d)
			var water := false
			var water_id := Blocks.WATER_DEEP if d < 6.0 else Blocks.WATER_SHALLOW
			if st < top:
				top = st
				water = st < WATER_TOP
			var wall := z < zw or x < 3 or x >= SX - 3 or z >= SZ - 3
			if wall:
				var wall_top := 30
				if z < zw:
					wall_top = 38 + int(5.0 * sin(x * 0.05) + 3.0 * sin(x * 0.17))
				for y in range(0, mini(wall_top, SY - 1) + 1):
					data[idx(x, y, z)] = Blocks.BEDROCK if y == 0 else Blocks.MOUNTAIN
				continue
			for y in range(0, top + 1):
				var id := Blocks.STONE
				if y == 0:
					id = Blocks.BEDROCK
				elif y == top:
					if slope:
						id = Blocks.ORE if _hash(x, z, 7) < 0.12 else Blocks.STONE
					elif d < 13.0:
						id = Blocks.SAND
					elif d < 19.0:
						id = Blocks.DIRT
					else:
						id = Blocks.GRASS_FOREST if forest else Blocks.GRASS_JUNGLE
				elif y >= top - 3:
					if slope:
						id = Blocks.ORE if _hash(x + y, z, 9) < 0.1 else Blocks.STONE
					elif d < 13.0:
						id = Blocks.SAND
					else:
						id = Blocks.SOIL_FOREST if forest else Blocks.DIRT
				elif _hash(x * 3 + y, z, 11) < 0.015:
					id = Blocks.ORE
				data[idx(x, y, z)] = id
			if water:
				for y in range(top + 1, WATER_TOP + 1):
					data[idx(x, y, z)] = water_id
	_plant_trees()
	for z in SZ:
		for x in SX:
			_update_walk(x, z)


func _plant_trees() -> void:
	for z in range(6, SZ - 6):
		for x in range(6, SX - 6):
			var cx := stream_center(z)
			if absf(x - cx) < 23.0 or z < mountain_line(x) + 10.0:
				continue
			var p := Vector2(x, z)
			if p.distance_to(Vector2(QUEEN_POS)) < 13.0 or p.distance_to(Vector2(BRIAR_POS)) < 13.0:
				continue
			var forest := x < cx
			var chance := 0.022 if forest else 0.032
			if _hash(x, z, 3) > chance:
				continue
			var base := GROUND
			while get_block(x, base + 1, z) != Blocks.AIR:
				base += 1
			var trunk_h := (4 + int(_hash(x, z, 5) * 3.0)) if forest else (6 + int(_hash(x, z, 5) * 3.0))
			var wood := Blocks.WOOD_FOREST if forest else Blocks.WOOD_JUNGLE
			var leaf := Blocks.LEAF_FOREST if forest else Blocks.LEAF_JUNGLE
			var r := 2 if forest else 3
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

func bridge_layer_count() -> int:
	return GROUND - BRIDGE_FIRST_LAYER + 1


## Fills one horizontal layer of the land bridge. Returns the changed columns.
func raise_bridge_layer(layer: int) -> Array:
	var y := BRIDGE_FIRST_LAYER + layer
	var changed := []
	for z in range(BRIDGE_Z0, BRIDGE_Z1):
		var cx := stream_center(z)
		for x in range(int(cx) - 19, int(cx) + 20):
			var id := get_block(x, y, z)
			if id == Blocks.AIR or Blocks.is_water(id):
				var top_id := Blocks.BRIDGE
				data[idx(x, y, z)] = top_id
				changed.append(Vector3i(x, y, z))
				_update_walk(x, z)
	return changed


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


## Smooth ground height under a world position, for placing units.
func ground_y_at(p: Vector3) -> float:
	var h := walk_height(int(floor(p.x)), int(floor(p.z)))
	if h < 0:
		# Standing on something unwalkable (e.g. water edge): use the top block.
		var x := int(floor(p.x))
		var z := int(floor(p.z))
		for y in range(SY - 1, -1, -1):
			if get_block(x, y, z) != Blocks.AIR:
				return float(y + 1)
		return 0.0
	return float(h)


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
