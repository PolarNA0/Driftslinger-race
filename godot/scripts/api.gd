extends RefCounted
class_name Api

# Port of the old js/api.js (removed with the JS client). Talking to the leaderboard server.
#
# The game is offline-first, so nothing here is allowed to block play: a run is
# always saved locally first, and the upload is best-effort. If there is no
# network the submission goes into a queue and is retried later, so a run made in
# a tunnel still counts when the phone gets signal back.
#
# The submitted time is not sent: the server recomputes it from the button steps.
# Sending it would only invite the server to disagree with the client.
#
# An upload needs a signed-in player, because a run belongs to an account. A
# guest's runs still queue, and are sent once they sign in.

const QUEUE_NAME := "queue.v2"
const CLIENT_NAME := "clientId.v1"
const MAX_QUEUE := 50
static var _flushing := false


static func _queue_path() -> String:
	return "user://slingdrift.%s.json" % QUEUE_NAME


static func _client_path() -> String:
	return "user://slingdrift.%s.json" % CLIENT_NAME


# A stable per-device id, kept so a guest's queue survives a reload.
static func client_id() -> String:
	if FileAccess.file_exists(_client_path()):
		var f := FileAccess.open(_client_path(), FileAccess.READ)
		if f != null:
			var existing := f.get_as_text().strip_edges()
			f.close()
			if existing != "":
				return existing
	var id := ""
	for i in range(16):
		id += "%02x" % (randi() % 256)
	var w := FileAccess.open(_client_path(), FileAccess.WRITE)
	if w != null:
		w.store_string(id)
		w.close()
	return id


static func read_queue() -> Array:
	if not FileAccess.file_exists(_queue_path()):
		return []
	var f := FileAccess.open(_queue_path(), FileAccess.READ)
	if f == null:
		return []
	var json := JSON.new()
	var ok := json.parse(f.get_as_text()) == OK
	f.close()
	if not ok or not json.data is Array:
		return []
	return (json.data as Array).filter(func(entry): return entry is Dictionary and entry.has("track"))


static func _write_queue(q: Array) -> bool:
	var first := maxi(0, q.size() - MAX_QUEUE)
	return Storage._write_text(_queue_path(), JSON.stringify(q.slice(first)))


# Queue a finished run. Always succeeds - uploading is not the player's problem.
static func enqueue(track: int, steps: String, name: String) -> int:
	var owner := Account.current_user_id()
	var q := []
	for e in read_queue():
		var entry: Dictionary = e
		if str(entry.get("mode", "speedrun")) != "speedrun":
			q.append(entry)
			continue
		if str(entry.get("owner", "")) == owner and int(entry.get("track", -1)) == track and str(entry.get("steps", "")) == steps:
			continue
		q.append(entry)
	q.append({
		"mode": "speedrun",
		"track": track,
		"steps": steps,
		"name": name,
		"owner": owner,
		"at": int(Time.get_unix_time_from_system() * 1000.0),
	})
	_write_queue(q)
	return q.size()


# Queue a finished endless run. The score is a distance, so the queue keeps only
# the furthest for the seed: a later shorter run must not overwrite a better one.
static func enqueue_endless(seed: int, metres: float, name: String) -> int:
	var owner := Account.current_user_id()
	var q := []
	var best := metres
	for e in read_queue():
		var entry: Dictionary = e
		if str(entry.get("mode", "speedrun")) == "endless" and int(entry.get("track", -1)) == seed and str(entry.get("owner", "")) == owner:
			best = maxf(best, float(entry.get("metres", 0.0)))
			continue
		q.append(entry)
	q.append({
		"mode": "endless",
		"track": seed,
		"metres": best,
		"name": name,
		"owner": owner,
		"at": int(Time.get_unix_time_from_system() * 1000.0),
	})
	_write_queue(q)
	return q.size()


static func queue_length() -> int:
	return read_queue().size()


# Send one queued entry. Returns {drop}, {retry} or {ok, body}.
static func _post(entry: Dictionary, user_id: String) -> Dictionary:
	var token: String = await Account.auth_token()
	# A guest cannot upload: the run has no account to belong to. Keep it queued
	# rather than dropping it, so signing in later sends it.
	if token == "" or Account.current_user_id() != user_id:
		return {"retry": true}

	var payload := {"track": int(entry["track"])}
	if str(entry.get("mode", "speedrun")) == "endless":
		payload["mode"] = "endless"
		payload["metres"] = float(entry.get("metres", 0.0))
	else:
		payload["steps"] = str(entry.get("steps", ""))

	var res: Dictionary = await Net.shared().post_json(
		NetConfig.function_endpoint("run"),
		NetConfig.auth_headers(token),
		payload,
	)

	# 422: the server replayed the run and it was not a finish. Re-sending it
	# cannot change that, so drop it instead of retrying forever.
	if int(res["status"]) == 422:
		return {"drop": true}
	# 401: the token went stale mid-queue. Retry, and the next flush refreshes.
	if int(res["status"]) == 401:
		return {"retry": true}
	# 409: signed in but with no username yet. Retry once a name exists.
	if int(res["status"]) == 409:
		return {"retry": true}
	if not bool(res["ok"]):
		return {"retry": true}
	return {"ok": true, "body": res["body"]}


# Try to send everything queued. Returns the last successful result, so the
# caller can show "you are #12" once the run lands. Runs are sent oldest first.
static func flush() -> Variant:
	var user_id := Account.current_user_id()
	if _flushing or user_id == "":
		return null
	_flushing = true
	var last: Variant = null
	while Account.current_user_id() == user_id:
		var entry := {}
		for pending in read_queue():
			var owner := str(pending.get("owner", ""))
			if owner == "" or owner == user_id:
				entry = pending
				break
		if entry.is_empty():
			break
		var r: Dictionary = await _post(entry, user_id)
		if bool(r.get("retry", false)):
			break
		# A finish can enqueue or replace an entry while this request is in flight.
		# Remove only the exact entry that was just acknowledged or rejected.
		var current := read_queue()
		var index := current.find(entry)
		if index >= 0:
			current.remove_at(index)
			if not _write_queue(current):
				break
		if bool(r.get("ok", false)):
			var body: Variant = r.get("body")
			var merged: Dictionary = body if body is Dictionary else {}
			merged["track"] = int(entry["track"])
			merged["mode"] = str(entry.get("mode", "speedrun"))
			last = merged
	_flushing = false
	return last


# The signed-in player's own best runs, keyed by track, or null when offline.
#
# A player's times live on the server, but the game reads its records from local
# storage. On a device that never made the run - a reinstall, a second phone, a
# cleared cache - signing in would otherwise show nothing even though the account
# holds the times. This pulls them back down so the account is the source of
# truth, not the device.
static func fetch_my_runs() -> Variant:
	var me := Account.current_user_id()
	if me == "":
		return null
	var token: String = await Account.auth_token()
	if token == "":
		return null
	var res: Dictionary = await Net.shared().get_json(
		"%s/runs?user_id=eq.%s&select=track,ticks,steps" % [NetConfig.rest_endpoint(), me],
		NetConfig.auth_headers(token),
	)
	if not bool(res["ok"]):
		return null
	var rows: Variant = res["body"]
	if not (rows is Array):
		return null
	# One row per track, so this is the player's best by construction: the table
	# keeps a single row per user per track and only ever lowers it.
	var out := []
	for r in rows:
		var row: Dictionary = r
		out.append({
			"track": int(row["track"]),
			"time": float(row["ticks"]) / 120.0,
			"steps": row.get("steps"),
		})
	return out


# The signed-in player's own endless distances, keyed by seed, or null when
# offline. Mirrors fetch_my_runs for the endless board: the account is the source
# of truth, so a fresh device pulls its distances back down.
static func fetch_my_endless() -> Variant:
	var me := Account.current_user_id()
	if me == "":
		return null
	var token: String = await Account.auth_token()
	if token == "":
		return null
	var res: Dictionary = await Net.shared().get_json(
		"%s/endless_runs?user_id=eq.%s&select=seed,metres" % [NetConfig.rest_endpoint(), me],
		NetConfig.auth_headers(token),
	)
	if not bool(res["ok"]):
		return null
	var rows: Variant = res["body"]
	if not (rows is Array):
		return null
	var out := []
	for r in rows:
		var row: Dictionary = r
		out.append({"seed": int(row["seed"]), "metres": float(row["metres"])})
	return out


# The real runs on a track, or null when offline.
#
# This is not a page of a board: it is every real run on the track, so the client
# can rank and page them itself. A track holds one run per player, so the whole
# list is small and there is nothing to paginate here.
static func fetch_board(track: int, mode: String = "speedrun") -> Variant:
	var token: String = await Account.auth_token()
	var query := "?track=%d" % track
	if mode == "endless":
		query += "&mode=endless"
	var res: Dictionary = await Net.shared().get_json(
		"%s%s" % [NetConfig.function_endpoint("board"), query],
		NetConfig.auth_headers(token),
	)
	if not bool(res["ok"]):
		return null
	var body: Variant = res["body"]
	if not (body is Dictionary):
		return null
	var rows: Variant = body.get("rows")
	return rows if rows is Array else null
