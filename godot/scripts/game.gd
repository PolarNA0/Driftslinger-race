extends Node2D
class_name Game

# Port of the old js/game.js (removed with the JS client): the loop, the three modes, records, replays and ghosts.
#
# One button: hold to hook the next pole and swing, let go to fly straight.
# Leaving the road ends the run.
#
#   endless  - an infinite road, scored by distance.
#   speedrun - one of the twenty fixed tracks, scored by time.
#   replay   - a saved speedrun re-simulated from its button steps, read-only.
#
# The simulation is fixed-step and deterministic, so a replay is just the button
# steps and the same run can be reproduced exactly for ghosts and the board.

const FIXED_DT := 1.0 / 120.0
const MAX_STEPS := 8
const LEAD := 90.0

# Endless is one shared road, not a per-device one.
#
# The endless board ranks players against each other, and that only means anything
# if everyone is driving the same road. The seed is what builds the road, so it is
# pinned here rather than taken from the player's track preference: two devices
# playing endless race the identical road, and a distance on the board is a
# distance on the same course. Change this number to change the endless road for
# everyone at once (and it is the seed the board is keyed by).
const ENDLESS_SEED := 7

signal changed(extra: Dictionary)
signal ticked()
# Discrete one-button events, for audio and haptics. The physics stays pure; the
# loop only reports what changed between two steps.
signal sfx(name: String)

var renderer: Renderer2D
var track: Track
var car: Car
var cam_x := 0.0
var cam_y := 0.0
var cam_angle := 0.0

var mode := "endless"
var seed_num := 1
var car_skin := 0
var reduced_motion := false

# Supplies `Track.new` opts for a seed. App installs this so a custom (player-built)
# track id resolves to its op list; a built-in track needs no provider and falls
# back to `Tracks.track_opts`. Kept as a Callable so Game stays free of the editor.
var opts_provider: Callable = Callable()
var held := false
var acc := 0.0
var state := "ready"
var steps := []

var replay_steps := []
var replay_index := 0

var ghost_car: Car = null
var ghost_steps: Variant = null
var ghost_index := 0

# Reference curves for the HUD's live pace delta. Each curve is built once from a
# real replay: `pace_s` maps road position -> time, `pace_t` maps elapsed time ->
# metres. The delta is measured at the same road position (speedrun) or the same
# time (endless), so it starts at zero instead of counting down from the record.
var pace_s := {}
var pace_t := {}
var _pace_cache := {}
var _track_opts := {}


func _ready() -> void:
	renderer = Renderer2D.new()
	add_child(renderer)
	set_physics_process(false)


func load_track(p_seed: int, p_mode: String = "") -> void:
	if p_mode != "":
		mode = p_mode
	# Endless always uses the shared seed, whatever the caller asked for: the road
	# has to be the same for everyone or the distance board compares nothing. The
	# passed seed is the speedrun track and is ignored in endless.
	seed_num = ENDLESS_SEED if mode == "endless" else p_seed
	var opts := {} if mode == "endless" else _opts_for(seed_num)
	_track_opts = opts
	track = Track.new(seed_num, opts) if not opts.is_empty() else Track.new(seed_num)
	car = Car.new()
	car.reset(track)
	renderer.track = track
	renderer.car_ref = car
	renderer.seed_num = seed_num
	# A custom track paints its own road/ground; a built-in track has no theme in its
	# opts and keeps the per-seed palette.
	var theme: Variant = opts.get("theme", null)
	renderer.theme_override = CustomTracks.theme_colors({"road": str(theme["road"]), "ground": str(theme["ground"])}) if theme is Dictionary else {}
	renderer.car_index = car_skin
	renderer.ghost_car = null
	renderer.ghost_visible = false
	cam_x = car.x
	cam_y = car.y
	cam_angle = car.angle
	_update_renderer_camera()
	renderer.snap_pose()
	held = false
	acc = 0.0
	steps = []
	clear_ghost()
	state = "ready"
	changed.emit({})


# Set up a replay: re-simulate the stored button steps on this track.
func load_replay(p_seed: int) -> bool:
	var rep = Storage.get_replay(p_seed)
	if rep == null:
		return false
	replay_steps = Replay.decode_steps(rep["steps"])
	replay_index = 0
	load_track(p_seed, "replay")
	return true


func set_ghost_self(p_seed: int) -> bool:
	var rep = Storage.get_replay(p_seed)
	if rep == null:
		return false
	var gt := Track.new(p_seed, _opts_for(p_seed))
	var gc := Car.new()
	gc.reset(gt)
	ghost_car = gc
	ghost_steps = Replay.decode_steps(rep["steps"])
	ghost_index = 0
	renderer.ghost_car = gc
	renderer.ghost_visible = true
	renderer.snap_pose()
	return true


func clear_ghost() -> void:
	ghost_car = null
	ghost_steps = null
	ghost_index = 0
	if renderer != null:
		renderer.ghost_car = null
		renderer.ghost_visible = false
		renderer.queue_redraw()


# Build a reference curve from a recorded button sequence. `name` is "pb" or
# "wr"; an empty or invalid replay clears that curve. This is a replay, not a
# second live car: it costs one simulation at run start and gives an exact
# time-at-position lookup for the HUD.
func set_pace(name: String, p_seed: int, steps_text: String) -> void:
	clear_pace(name)
	if steps_text == "":
		return
	var use_current := p_seed == seed_num and track != null and not track.endless
	var opts := _track_opts if use_current else _opts_for(p_seed)
	var cached: Dictionary = _pace_cache.get(name, {})
	if cached.get("seed") == p_seed and cached.get("opts") == opts and cached.get("steps") == steps_text:
		pace_s[name] = cached["positions"]
		pace_t[name] = cached["times"]
		return
	var t := track if use_current else Track.new(p_seed, opts)
	var c := Car.new()
	c.reset(t)
	var input := Replay.decode_steps(steps_text.left(7200))
	var s_pts := [Vector2(c.s, 0.0)]
	var t_pts := [Vector2.ZERO]
	for held_input in input:
		c.step(FIXED_DT, held_input)
		# Pace uses the first time a position was reached. Projection can move
		# backwards near a crossing, so keep only new furthest positions.
		if c.s > (s_pts.back() as Vector2).x:
			s_pts.append(Vector2(c.s, c.time))
		t_pts.append(Vector2(c.time, c.distance() / Cfg.PX_PER_METRE))
		if c.finished or not c.alive:
			break
	if not c.finished:
		s_pts.clear()
		t_pts.clear()
	pace_s[name] = s_pts
	pace_t[name] = t_pts
	_pace_cache[name] = {
		"seed": p_seed, "opts": opts, "steps": steps_text,
		"positions": s_pts, "times": t_pts,
	}


func clear_pace(name: String) -> void:
	pace_s.erase(name)
	pace_t.erase(name)


func clear_paces() -> void:
	pace_s.clear()
	pace_t.clear()


# The reference time at the player's current road position. Returns null when
# there is no usable replay for this mark, so the HUD hides the chip instead of
# falling back to a final-time countdown.
func pace_time_at(name: String, s: float) -> Variant:
	return _pace_at(pace_s.get(name, []), s)


# The reference distance at the player's elapsed time, for the endless HUD.
func pace_distance_at(name: String, elapsed: float) -> Variant:
	return _pace_at(pace_t.get(name, []), elapsed)


func _pace_at(pts: Array, position: float) -> Variant:
	if pts.is_empty():
		return null
	if position <= 0.0:
		return 0.0
	var lo := 0
	var hi := pts.size() - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if (pts[mid] as Vector2).x < position:
			lo = mid + 1
		else:
			hi = mid
	var next: Vector2 = pts[lo]
	if lo == 0 or next.x <= position:
		return next.y
	var previous: Vector2 = pts[lo - 1]
	return lerpf(previous.y, next.y, inverse_lerp(previous.x, next.x, position))


# The opts for a seed: the player's own track when App can supply one, otherwise the
# built-in table. A custom track that has since been deleted falls back to the
# built-in shape for its number rather than crashing mid-run.
func _opts_for(p_seed: int) -> Dictionary:
	if opts_provider.is_valid():
		var o: Variant = opts_provider.call(p_seed)
		if o is Dictionary and not (o as Dictionary).is_empty():
			return o
	return Tracks.track_opts(p_seed)


func start() -> void:
	if state != "ready":
		return
	state = "running"
	held = false
	acc = 0.0
	set_physics_process(true)
	changed.emit({})


func restart() -> void:
	load_track(seed_num, "speedrun" if mode == "replay" else mode)
	start()


func is_replay() -> bool:
	return mode == "replay"


# Best time on this track so far, or null. Used by the HUD and the finish card.
func record_time() -> Variant:
	return Storage.get_best_time(seed_num)


# Best distance on this track so far, the endless score.
func record_dist() -> float:
	return float(Storage.get_record(seed_num)["dist"])


# Distance in metres, which is the endless score.
func metres() -> float:
	return car.distance() / Cfg.PX_PER_METRE


# Elapsed run time in seconds, the speedrun score. The car's own clock, not a
# separate wall clock, so a run and a ghost of that run agree exactly.
func run_time() -> float:
	return car.time


func set_held(v: bool) -> void:
	if state != "running" or is_replay():
		return
	held = v


# The button value to feed the next fixed step: replay steps, or the player.
func _input_for_step() -> bool:
	if is_replay():
		var v: bool = replay_steps[replay_index] if replay_index < replay_steps.size() else false
		replay_index += 1
		return v
	return held


func _physics_process(delta: float) -> void:
	if state != "running":
		return
	renderer.begin_tick()
	acc += delta
	var n := 0
	while acc >= FIXED_DT and n < MAX_STEPS:
		var input := _input_for_step()
		if mode == "speedrun":
			steps.append(input)
		var was_attached := car.attached
		var was_grabbed := car.grabbed
		var was_scale := car.speed_scale
		car.step(FIXED_DT, input)
		if car.grabbed > was_grabbed:
			sfx.emit("grab")
		if was_attached and not car.attached:
			sfx.emit("release")
		if car.speed_scale > was_scale + 0.001:
			sfx.emit("slingshot")
			if not reduced_motion and renderer != null:
				renderer.zoom_pulse(0.025)
		if ghost_car != null:
			if ghost_index < ghost_steps.size() and ghost_car.alive:
				ghost_car.step(FIXED_DT, ghost_steps[ghost_index])
				ghost_index += 1
			elif not ghost_car.finished:
				renderer.ghost_visible = false
		acc -= FIXED_DT
		n += 1
		if car.finished or not car.alive:
			break
	if n == MAX_STEPS:
		acc = 0.0
	_follow(delta)
	if state == "running":
		ticked.emit()
	if car.finished:
		_finish()
	elif not car.alive:
		_die()


func _follow(delta: float) -> void:
	var tx := car.x + cos(car.angle) * LEAD
	var ty := car.y + sin(car.angle) * LEAD
	cam_angle += U.ang_diff(cam_angle, car.angle) * minf(1.0, 6.0 * delta)
	cam_x += (tx - cam_x) * minf(1.0, 12.0 * delta)
	cam_y += (ty - cam_y) * minf(1.0, 12.0 * delta)
	_update_renderer_camera()


func _update_renderer_camera() -> void:
	renderer.cam_x = cam_x
	renderer.cam_y = cam_y
	renderer.cam_angle = cam_angle


func kick(amount: float) -> void:
	if reduced_motion:
		return
	# The renderer owns the decay, in `_process`, so a crash kick still fades
	# after `_die` stops the physics. Decaying it here only while `_follow` ran
	# left a crashed run shaking forever.
	if renderer != null:
		renderer.shake = maxf(renderer.shake, amount)


func _die() -> void:
	state = "dead"
	set_physics_process(false)
	renderer.snap_pose()
	if is_replay():
		changed.emit({"died": true, "replay": true})
		return
	# A speedrun crash is not a distance record. Saving one used to leave a
	# meaningless entry in `records.v1` for every track, and a daily would have
	# added one per date.
	var prev := {"dist": 0.0, "corners": 0}
	if mode == "endless":
		prev = Storage.save_record(seed_num, metres(), car.grabbed)
	kick(18.0)
	if not reduced_motion and renderer != null:
		renderer.flash_hit(0.32)
	changed.emit({"died": true, "prev": prev})


func _finish() -> void:
	state = "finished"
	set_physics_process(false)
	renderer.snap_pose()
	if is_replay():
		changed.emit({"finished": true, "replay": true})
		return
	var time := car.time
	var prev = Storage.save_best_time(seed_num, time)
	# Every finish goes in the history, not just personal bests.
	Storage.add_run(seed_num, time)
	# A new best gets its replay stored, so the board can show how it was done.
	if prev == null or time < float(prev):
		Storage.save_replay(seed_num, Replay.make_replay(seed_num, steps, time))
	kick(10.0)
	if not reduced_motion and renderer != null:
		renderer.flash_hit(0.18)
	changed.emit({"finished": true, "prev": prev})
