class_name RTSCamera
extends Node3D
## Commander camera: pan with WASD or arrows, rotate with Q/E or middle mouse, zoom with the wheel.

var world: VoxelWorld
var cam: Camera3D
var yaw := 0.0
var pitch := deg_to_rad(-55.0)
var dist := 38.0
var target_dist := 38.0
var rotating := false


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 600.0
	add_child(cam)
	_apply()


func look_at_point(p: Vector3, facing_east: bool) -> void:
	position = p
	yaw = deg_to_rad(-90.0) if facing_east else deg_to_rad(90.0)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			target_dist = clampf(target_dist * 0.88, 10.0, 110.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			target_dist = clampf(target_dist * 1.13, 10.0, 110.0)
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			rotating = event.pressed
	elif event is InputEventMouseMotion and rotating:
		yaw -= event.relative.x * 0.006
		pitch = clampf(pitch - event.relative.y * 0.004, deg_to_rad(-85.0), deg_to_rad(-20.0))


func _process(delta: float) -> void:
	var move := Vector2.ZERO
	if not _typing():
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			move.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			move.y += 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			move.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			move.x += 1
		if Input.is_key_pressed(KEY_Q):
			yaw += 1.6 * delta
		if Input.is_key_pressed(KEY_E):
			yaw -= 1.6 * delta
	var speed := 14.0 + dist * 0.6
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= 2.0
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	position += (right * move.x - fwd * move.y) * speed * delta
	position.x = clampf(position.x, 0.0, float(VoxelWorld.SX))
	position.z = clampf(position.z, 0.0, float(VoxelWorld.SZ))
	if world:
		var gy := world.ground_y_at(position)
		position.y = lerpf(position.y, gy, clampf(delta * 4.0, 0.0, 1.0))
	dist = lerpf(dist, target_dist, clampf(delta * 8.0, 0.0, 1.0))
	_apply()


func _typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit


func _apply() -> void:
	if cam == null:
		return
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	cam.transform = Transform3D(b, b * Vector3(0, 0, dist))
