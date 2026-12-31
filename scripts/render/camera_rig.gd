extends Node3D
## Fixed-north top-down camera with a tilt, soft follow and zoom. The "pseudo-2D with 3D
## elements poking out" look: a 58 degree pitch keeps the horizon hidden while masts,
## trees and towers still cast silhouettes.

var cam: Camera3D
var pitch_deg: float = 56.0
var dist: float = 120.0
var zoom_min: float = 34.0
var zoom_max: float = 320.0
var _target: Vector3 = Vector3.ZERO
var _focus: Vector3 = Vector3.ZERO
var _shake: float = 0.0

func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 2.0
	cam.far = 1400.0
	cam.current = true
	add_child(cam)
	_apply(0.0)

func set_focus(p: Vector3, instant: bool = false) -> void:
	_focus = p
	if instant:
		_target = p
		_apply(0.0)

func add_shake(amount: float) -> void:
	_shake = maxf(_shake, amount)

func zoom_by(factor: float) -> void:
	dist = clampf(dist * factor, zoom_min, zoom_max)

func _process(delta: float) -> void:
	_target = _target.lerp(_focus, clampf(delta * 5.5, 0.0, 1.0))
	_shake = maxf(0.0, _shake - delta * 2.4)
	_apply(delta)

func _apply(_delta: float) -> void:
	var pitch: float = deg_to_rad(pitch_deg)
	var off := Vector3(0.0, sin(pitch) * dist, cos(pitch) * dist)
	var shake := Vector3.ZERO
	if _shake > 0.001:
		shake = Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)) * _shake * 0.6
	cam.position = _target + off + shake
	cam.rotation = Vector3(-pitch, 0.0, 0.0)
