extends Node2D
class_name Renderer2D

# Port of the old js/render.js (removed with the JS client): top-down orthographic view, no horizon. The camera
# heading points up the screen, the road is a band either side of the centreline,
# and the car is drawn rotated by its heading relative to the camera.

const ROAD_W_FRAC := 0.358
# The design window is 420x820 (project.godot), and at that size ROAD_W_FRAC puts
# the road at 0.358*420 = 150px with a scale of ~1.634. That scale also shows
# 820/1.634 ~= 500 world units of road ahead. This is the amount of lookahead the
# game is tuned for, so the zoom is capped to never show less than that: on a wide
# desktop window the width formula alone would zoom in until only a few car
# lengths are visible, while the cap keeps the phone's exact zoom and simply
# reveals more road to the sides. The two agree at the phone size, which is why
# the phone look is unchanged.
const MIN_WORLD_H := 500.0
const CAR_ANCHOR := 0.55
const ROAD_BACK := 120
const ROAD_AHEAD := 220
const ROAD_BUFFER := 48

# One theme per road. Road is always darker than the ground, or the ribbon
# vanishes into the background.
const THEMES := [
	{"ground": Color8(72, 211, 80), "road": Color8(73, 73, 73), "stripe": Color8(84, 84, 84), "pole": Color8(40, 44, 40)},
	{"ground": Color8(17, 58, 86), "road": Color8(200, 200, 200), "stripe": Color8(222, 222, 222), "pole": Color8(10, 34, 52)},
	{"ground": Color8(254, 169, 46), "road": Color8(75, 75, 75), "stripe": Color8(92, 92, 92), "pole": Color8(150, 96, 20)},
	{"ground": Color8(220, 32, 81), "road": Color8(74, 74, 74), "stripe": Color8(90, 90, 90), "pole": Color8(130, 16, 46)},
	{"ground": Color8(89, 196, 255), "road": Color8(74, 74, 74), "stripe": Color8(90, 90, 90), "pole": Color8(30, 96, 140)},
	{"ground": Color8(77, 16, 35), "road": Color8(203, 203, 203), "stripe": Color8(222, 222, 222), "pole": Color8(40, 8, 18)},
]

# The selectable cars. Every one is a real top-down sprite from `assets/cars/`
# (free CC0 art; see `assets/cars/CREDITS.md`), stored nose-up so it shares the
# car's -Y nose frame. The flat vector bodies the port shipped with were drawn in
# code and read as placeholders, so they are gone; `body` is kept per model only
# so the menu swatch and the ghost tint have a colour to work from.
const CAR_MODELS := [
	{"name": "Roadster", "body": Color8(92, 156, 255), "dark": Color8(46, 96, 186), "glass": Color8(16, 28, 54), "tex": "res://assets/cars/topdown_car.png"},
	{"name": "Redline", "body": Color8(214, 60, 40), "dark": Color8(120, 28, 20), "glass": Color8(28, 32, 40), "tex": "res://assets/cars/topdown_car_red.png"},
	{"name": "Viper", "body": Color8(34, 38, 48), "dark": Color8(14, 16, 22), "glass": Color8(120, 190, 255), "tex": "res://assets/cars/topdown_car_viper.png"},
	{"name": "Cab", "body": Color8(224, 192, 64), "dark": Color8(150, 120, 20), "glass": Color8(30, 34, 44), "tex": "res://assets/cars/topdown_car_taxi.png"},
	{"name": "Hauler", "body": Color8(140, 150, 170), "dark": Color8(80, 88, 104), "glass": Color8(40, 48, 62), "tex": "res://assets/cars/topdown_car_truck.png"},
]

# Reattach pillars read differently from ordinary ones: live (you may still catch
# it) versus spent (this arc is done). Live is a warm amber, spent a dull bronze.
const REATTACH_FILL := Color8(255, 196, 0)
const REATTACH_SPENT_FILL := Color8(150, 112, 0)

var track: Track
var car_ref: Car
var ghost_car: Car = null
var ghost_visible := false
var cam_x := 0.0
var cam_y := 0.0
var cam_angle := 0.0
var shake := 0.0
var flash := 0.0
var pulse := 0.0
var car_index := 0
var seed_num := 1

var _w := 420.0
var _h := 820.0
var _anchor_y := 451.0
var _scale := 1.6
var _view_angle := 0.0
var _world_to_screen := Transform2D.IDENTITY
var _player_pose := Vector3.ZERO
var _ghost_pose := Vector3.ZERO
var _prior_camera := Vector3.ZERO
var _prior_player := Vector3.ZERO
var _prior_ghost := Vector3.ZERO
var _interpolating := false

var _mesh_track: Track
var _mesh_lo := 0
var _mesh_hi := -1
var _road_colors := {}
var _road_bands: Array[PackedVector2Array] = []
var _road_tints: Array[PackedColorArray] = []
var _road_indices := PackedInt32Array()

var _sprites := {}


func _sprite(path: String) -> Texture2D:
	if not _sprites.has(path):
		_sprites[path] = load(path)
	return _sprites[path]


# A custom track carries its own road and ground colours, so it looks the way its
# author made it. `theme_override` is empty for every built-in track, which keeps
# the per-seed palette exactly as it was.
var theme_override := {}


func theme() -> Dictionary:
	if not theme_override.is_empty():
		return theme_override
	return THEMES[((seed_num - 1) % THEMES.size() + THEMES.size()) % THEMES.size()]


var _shake_off := Vector2.ZERO


func _to_screen(wx: float, wy: float) -> Vector2:
	return _world_to_screen * Vector2(wx, wy)


func _pose(car: Car) -> Vector3:
	return Vector3(car.x, car.y, car.angle) if car != null else Vector3.ZERO


func _blend_pose(from: Vector3, to: Vector3, weight: float) -> Vector3:
	return Vector3(lerpf(from.x, to.x, weight), lerpf(from.y, to.y, weight), lerp_angle(from.z, to.z, weight))


# Rendering interpolates between physics updates. Input, collisions and replay
# timing still use the exact fixed-step state in Game and Car.
func begin_tick() -> void:
	_prior_camera = Vector3(cam_x, cam_y, cam_angle)
	_prior_player = _pose(car_ref)
	_prior_ghost = _pose(ghost_car)
	_interpolating = true


func snap_pose() -> void:
	_interpolating = false
	queue_redraw()


func flash_hit(amount: float) -> void:
	flash = maxf(flash, amount)


# Drop every transient effect. The menu is drawn over the road, so a crash shake
# that was still decaying must not follow the player into Settings.
func clear_fx() -> void:
	shake = 0.0
	flash = 0.0
	pulse = 0.0
	_shake_off = Vector2.ZERO
	queue_redraw()


func zoom_pulse(amount: float) -> void:
	pulse = maxf(pulse, amount)


func _ready() -> void:
	get_viewport().size_changed.connect(queue_redraw)


func _process(delta: float) -> void:
	var animate := _interpolating or shake > 0.0 or flash > 0.0 or pulse > 0.0
	if shake > 0.0:
		shake = maxf(0.0, shake - delta * 60.0)
	if flash > 0.0:
		flash = maxf(0.0, flash - delta * 2.8)
	if pulse > 0.0:
		pulse = maxf(0.0, pulse - delta * 0.18)
	if animate:
		queue_redraw()


func _draw() -> void:
	if track == null or car_ref == null:
		return
	var vp := get_viewport_rect().size
	_w = vp.x
	_h = vp.y
	_anchor_y = _h * CAR_ANCHOR
	# Zoom the road to ROAD_W_FRAC of the width, but never so far that the visible
	# world is shorter than MIN_WORLD_H - on a wide or short window that cap is what
	# keeps enough road ahead of the car to play, instead of a screen full of tarmac.
	_scale = minf((_w * ROAD_W_FRAC) / (2.0 * Cfg.ROAD_HALF_WIDTH), _h / MIN_WORLD_H)
	_scale *= 1.0 + pulse
	_shake_off = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * shake * 0.6 if shake > 0.0 else Vector2.ZERO
	var camera := Vector3(cam_x, cam_y, cam_angle)
	_player_pose = _pose(car_ref)
	_ghost_pose = _pose(ghost_car)
	if _interpolating:
		var weight := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
		camera = _blend_pose(_prior_camera, camera, weight)
		_player_pose = _blend_pose(_prior_player, _player_pose, weight)
		_ghost_pose = _blend_pose(_prior_ghost, _ghost_pose, weight)
	_view_angle = camera.z
	_world_to_screen = Transform2D(-PI / 2.0 - _view_angle, Vector2.ONE * _scale, 0.0, Vector2.ZERO)
	_world_to_screen.origin = Vector2(_w / 2.0, _anchor_y) + _shake_off \
		- _world_to_screen.basis_xform(Vector2(camera.x, camera.y))

	var t := theme()
	draw_rect(Rect2(Vector2(-40, -40), Vector2(_w + 80, _h + 80)), t["ground"])
	_draw_road(t)
	_draw_finish()
	_draw_poles(t)
	_draw_ghost()
	_draw_rope()
	_draw_car()
	if flash > 0.001:
		draw_rect(Rect2(Vector2.ZERO, Vector2(_w, _h)), Color(1, 1, 1, flash))


func _draw_road(t: Dictionary) -> void:
	var last := track.road.size() - 1
	if last < 1:
		return
	var lo := maxi(0, car_ref.hint - ROAD_BACK)
	var hi := mini(last, car_ref.hint + ROAD_AHEAD)
	if track != _mesh_track or lo < _mesh_lo or hi > _mesh_hi or t != _road_colors:
		_build_road_mesh(maxi(0, lo - ROAD_BUFFER), mini(last, hi + ROAD_BUFFER), t)
	draw_set_transform_matrix(_world_to_screen)
	for i in range(_road_bands.size()):
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _road_indices, _road_bands[i], _road_tints[i])
	draw_set_transform_matrix(Transform2D.IDENTITY)


# Build indexed road strips in world space. The camera can move without
# rebuilding them, and independent quads still draw through self-crossings.
func _build_road_mesh(lo: int, hi: int, t: Dictionary) -> void:
	_mesh_track = track
	_mesh_lo = lo
	_mesh_hi = hi
	_road_colors = t
	_road_bands.clear()
	_road_tints.clear()
	var sample_count := hi - lo + 1
	var normals := PackedVector2Array()
	normals.resize(sample_count)
	_road_indices.resize((sample_count - 1) * 6)
	var road := track.road
	for i in range(sample_count):
		var back: Vector2 = road[maxi(0, lo + i - 1)]
		var ahead: Vector2 = road[mini(road.size() - 1, lo + i + 1)]
		var tangent := (ahead - back).normalized()
		normals[i] = Vector2(-tangent.y, tangent.x)
		if i == sample_count - 1:
			break
		var vertex := i * 2
		var index := i * 6
		_road_indices[index] = vertex
		_road_indices[index + 1] = vertex + 2
		_road_indices[index + 2] = vertex + 3
		_road_indices[index + 3] = vertex
		_road_indices[index + 4] = vertex + 3
		_road_indices[index + 5] = vertex + 1
	var widths := [Cfg.ROAD_HALF_WIDTH + 4.0, Cfg.ROAD_HALF_WIDTH, Cfg.ROAD_HALF_WIDTH * 0.42]
	var colors := [t["road"].darkened(0.14), t["road"], t["stripe"]]
	for band in range(widths.size()):
		var points := PackedVector2Array()
		points.resize(sample_count * 2)
		for i in range(sample_count):
			var p: Vector2 = road[lo + i]
			var edge := normals[i] * float(widths[band])
			points[i * 2] = p + edge
			points[i * 2 + 1] = p - edge
		var tint := PackedColorArray()
		tint.resize(points.size())
		tint.fill(colors[band])
		_road_bands.append(points)
		_road_tints.append(tint)


func _draw_finish() -> void:
	if track.finish == null:
		return
	var s: float = track.finish_s
	if s - car_ref.s > 900.0 or car_ref.s - s > 400.0:
		return
	var p := track.point_at(s)
	var nx := -sin(float(p["heading"]))
	var ny := cos(float(p["heading"]))
	var hw := Cfg.ROAD_HALF_WIDTH
	var a := _to_screen(float(p["x"]) + nx * hw, float(p["y"]) + ny * hw)
	var b := _to_screen(float(p["x"]) - nx * hw, float(p["y"]) - ny * hw)
	draw_line(a, b, Color8(244, 244, 244), 12.0 * _scale, true)
	var cells := 8
	for i in range(0, cells, 2):
		var t0 := float(i) / float(cells)
		var t1 := float(i + 1) / float(cells)
		draw_line(a.lerp(b, t0), a.lerp(b, t1), Color8(20, 20, 20), 12.0 * _scale, true)


func _draw_poles(t: Dictionary) -> void:
	var lo: int = maxi(0, car_ref.corner - 1)
	var hi: int = mini(track.fillets.size() - 1, car_ref.corner + 16)
	var items := []
	for k in range(lo, hi + 1):
		var f: Dictionary = track.fillets[k]
		# A bend has no pillar: nothing to draw, nothing to grab.
		if not bool(f.get("pillar", true)):
			continue
		var c: Vector2 = f["c"]
		var p := _to_screen(c.x, c.y)
		if p.x < -80.0 or p.x > _w + 80.0 or p.y < -80.0 or p.y > _h + 80.0:
			continue
		items.append({"k": k, "p": p})
	items.sort_custom(func(a, b): return a["p"].y < b["p"].y)
	var r := 13.0 * _scale
	for it in items:
		var f: Dictionary = track.fillets[it["k"]]
		var is_next: bool = it["k"] == car_ref.corner and not car_ref.attached
		if f.get("reattach", false):
			# A reattach pillar is catchable only while it is the corner the car is
			# on. Ride its arc out, or fly past it, and it is gone for good - so it
			# stays bronze once the car's corner has moved beyond it, and a spent
			# one never reads as live again.
			var spent: bool = car_ref.spent_corners.has(it["k"]) or it["k"] < car_ref.corner
			draw_circle(it["p"], r, REATTACH_SPENT_FILL if spent else REATTACH_FILL)
			if is_next and not spent:
				draw_arc(it["p"], r * 1.35, 0.0, TAU, 48, Color8(255, 255, 255), 2.0, true)
			continue
		draw_circle(it["p"], r, Color8(255, 255, 255) if is_next else t["pole"])


func _draw_rope() -> void:
	if not car_ref.attached:
		return
	var f: Dictionary = track.fillets[car_ref.corner]
	var c: Vector2 = f["c"]
	var a := _to_screen(_player_pose.x, _player_pose.y)
	var b := _to_screen(c.x, c.y)
	draw_line(a, b, Color8(255, 255, 255), 2.5, true)


func _draw_car() -> void:
	_draw_car_body(_player_pose.x, _player_pose.y, _player_pose.z, 1.0)


func _draw_ghost() -> void:
	if ghost_car == null or not ghost_visible:
		return
	_draw_car_body(_ghost_pose.x, _ghost_pose.y, _ghost_pose.z, 0.42)


func _skin() -> Dictionary:
	return CAR_MODELS[((car_index % CAR_MODELS.size()) + CAR_MODELS.size()) % CAR_MODELS.size()]


func _draw_car_body(cx: float, cy: float, cang: float, alpha: float) -> void:
	_draw_car_sprite(cx, cy, cang, alpha, _skin())


# Draw a sprite car. The art is stored nose-up, which is the car's own frame (the
# body points along -Y and is rotated by its heading), so the sprite takes exactly
# the same `cang - cam_angle` rotation the road band does. A ghost is drawn
# translucent and washed toward its body colour so it reads as an echo.
func _draw_car_sprite(cx: float, cy: float, cang: float, alpha: float, skin: Dictionary) -> void:
	var tex: Texture2D = _sprite(str(skin["tex"]))
	if tex == null:
		return
	var target_len := 34.0 * _scale
	var aspect := float(tex.get_height()) / float(tex.get_width())
	var size := Vector2(target_len / aspect, target_len)
	var p := _to_screen(cx, cy)
	# Adding a quarter turn here (as an earlier version did) left every sprite car
	# broadside to its direction of travel; the art is already nose-up.
	var rot := cang - _view_angle
	var tint := Color(1, 1, 1, alpha)
	if alpha < 1.0:
		tint = Color(skin["body"].r, skin["body"].g, skin["body"].b, alpha)
	# Transform is in screen space, so the offset is the car's screen position.
	draw_set_transform(p, rot, Vector2.ONE)
	draw_texture_rect(tex, Rect2(-size / 2.0, size), false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
