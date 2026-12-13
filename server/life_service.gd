class_name LifeService
extends RefCounted
## The sidecar's requests (server/life_server.gd puts them on HTTP): one Auto-Life world, with the kit, per table world
## (an Alexandria world id). The sim is the only truth: this only creates worlds, moves them on, records what players
## did, and reads out what someone may know. Every world is saved after every change (the exact save, to_bytes).
##
## Requests (JSON bodies and answers; ids are [A-Za-z0-9_-], up to 64):
##   GET  /health                                 { ok, kit, engine, worlds, loaded, idle_minutes, max_loaded }
##   POST /w/<id>/create   { world: "continent" | "vale", seed } or { data: {...world data...} }   (replaces any world)
##   GET  /w/<id>/status                          { day, date, report (the kit's features), arcs (GM view) }
##   POST /w/<id>/advance  { days }               { day, date, events (how many happened) }
##   GET  /w/<id>/events   ?since_day&who&limit   newest first, only what "who" may know
##   GET  /w/<id>/digest   ?place&since_day&who&count   the engine's "since you were here", by importance
##   POST /w/<id>/push     { arc, beat, deed, relevance, by, why, against }   (a players' deed bending a beat)
##   POST /w/<id>/complete { arc, beat, deed, by } (a quest the players did)
##   POST /w/<id>/learn    { arc, who }           (a party learns of a secret arc: its news reaches them)
##   GET  /w/<id>/places                         every place: id, name, kind, region, whether it has a market (GM)
##   GET  /w/<id>/market   ?place                prices there against the base: { index, goods: { good: ratio } }
##   GET  /w/<id>/jobs     ?place&reach          open jobs on the board there (and up to reach days away)
##   POST /w/<id>/delete
## "who": "gm" (everything), or a comma list of ids the asker is (a party id, an account id): an event is theirs when
## its vis has "all", "party:<id>" or "agent:<id>" for one of them. Empty: only what everyone may know.

const BUILTIN := { "continent": "res://worlds/continent", "vale": "res://tests/data/fantasy_vale.json" }
const MAX_DAYS := 3650

var data_dir: String
var worlds := {}   # id -> LifeWorld (loaded on first use)
var used := {}     # id -> Time.get_ticks_msec() of its last request
## One sidecar serves every table world. Each is saved after every change, so a world nobody asked about for
## LIFE_IDLE_MINUTES (30) is dropped from memory and loaded again on its next request; at most LIFE_MAX_LOADED (8)
## stay loaded, the least recently used going first.
var idle_ms := 30 * 60 * 1000
var max_loaded := 8


func _init(dir: String) -> void:
	data_dir = dir
	DirAccess.make_dir_recursive_absolute(data_dir)
	if OS.get_environment("LIFE_IDLE_MINUTES") != "":
		idle_ms = maxi(1, int(OS.get_environment("LIFE_IDLE_MINUTES"))) * 60 * 1000
	if OS.get_environment("LIFE_MAX_LOADED") != "":
		max_loaded = maxi(1, int(OS.get_environment("LIFE_MAX_LOADED")))


## Drops worlds from memory that sat idle, and the least recently used past max_loaded (keep: the one being asked for).
func sweep(keep := "") -> void:
	var now := Time.get_ticks_msec()
	for id: String in worlds.keys():
		if id != keep and now - int(used.get(id, 0)) > idle_ms:
			worlds.erase(id)
			used.erase(id)
	while worlds.size() > max_loaded:
		var oldest := ""
		for id: String in worlds.keys():
			if id != keep and (oldest == "" or int(used.get(id, 0)) < int(used.get(oldest, 0))):
				oldest = id
		if oldest == "":
			break
		worlds.erase(oldest)
		used.erase(oldest)


## [status, answer]
func handle(method: String, path: String, query: Dictionary, body: Dictionary) -> Array:
	var parts := path.strip_edges().trim_prefix("/").split("/", false)
	if method == "GET" and parts.size() == 1 and parts[0] == "health":
		sweep()
		return [200, { "ok": true, "kit": _kit_version(), "engine": _engine(), "worlds": _ids(), "loaded": worlds.size(),
			"idle_minutes": idle_ms / 60000, "max_loaded": max_loaded }]
	if parts.size() != 3 or parts[0] != "w":
		return [404, { "error": "no such request" }]
	var id := parts[1]
	if not _ok_id(id):
		return [400, { "error": "a world id is letters, digits, - and _" }]
	var what := parts[2]
	if method == "POST" and what == "create":
		return _create(id, body)
	if method == "POST" and what == "delete":
		worlds.erase(id)
		used.erase(id)
		for f in ["world.bin", "world.json", "save.bin"]:
			DirAccess.remove_absolute(_dir(id).path_join(f))
		DirAccess.remove_absolute(_dir(id))
		return [200, { "ok": true }]
	var w := _world(id)
	if w == null:
		return [404, { "error": "no world '%s' yet: create it first" % id }]
	used[id] = Time.get_ticks_msec()
	sweep(id)
	match [method, what]:
		["GET", "status"]:
			var out := { "day": w.day(), "date": w.date_string(), "report": (w.get_meta("kit") as LifeKit).report() }
			var arcs := w.module("arcs")
			if arcs != null:
				out.arcs = arcs.arcs()
			return [200, out]
		["POST", "advance"]:
			var days := clampi(int(body.get("days", 1)), 0, MAX_DAYS)
			var before := int(w.s.next_event)
			w.advance_days(days)
			_save(id, w)
			return [200, { "day": w.day(), "date": w.date_string(), "events": int(w.s.next_event) - before }]
		["GET", "events"]:
			var who := _who(query.get("who", ""))
			var since := int(query.get("since_day", 0))
			var limit := clampi(int(query.get("limit", 50)), 1, 500)
			var out := []
			for i in range(w.s.events.size() - 1, -1, -1):
				var e: Dictionary = w.s.events[i]
				if int(e.day) < since:
					break
				if may_know(e, who):
					out.append(_public(e))
					if out.size() >= limit:
						break
			return [200, { "events": out }]
		["GET", "digest"]:
			var who := _who(query.get("who", ""))
			var place := str(query.get("place", ""))
			if not w.s.settlements.has(place) and not w.data.get("places", []).any(func(p): return p.id == place):
				return [400, { "error": "no place '%s'" % place }]
			var merged := {}
			for one: String in (who if not who.is_empty() else [""]):
				for e: Dictionary in w.history.digest(place, int(query.get("since_day", 0)), one, clampi(int(query.get("count", 10)), 1, 100)):
					merged[e.id] = e
			var out := merged.values()
			out.sort_custom(func(x, y): return x.salience > y.salience or (x.salience == y.salience and int(x.id) > int(y.id)))
			return [200, { "digest": out.slice(0, clampi(int(query.get("count", 10)), 1, 100)) }]
		["GET", "places"]:
			var out := []
			for p in w.data.get("places", []):
				if p is Dictionary and p.has("id"):
					out.append({ "id": p.id, "name": str(p.get("name", p.id)), "kind": str(p.get("kind", "")), "region": str(p.get("region", "")),
						"market": w.economy.has_market(p.id) })
			return [200, { "places": out }]
		["GET", "market"]:
			var place := str(query.get("place", ""))
			if not w.economy.has_market(place):
				return [404, { "error": "no market at '%s'" % place }]
			var goods := {}
			var sum := 0.0
			for g: String in w.economy.goods():
				var base := w.economy.base_price(g)
				if base > 0.0:
					goods[g] = snappedf(w.economy.price(place, g) / base, 0.001)
					sum += goods[g]
			return [200, { "place": place, "index": snappedf(sum / goods.size(), 0.001) if not goods.is_empty() else 1.0, "goods": goods }]
		["GET", "jobs"]:
			var place := str(query.get("place", ""))
			if not w.s.settlements.has(place):
				return [400, { "error": "no town '%s'" % place }]
			var out := []
			for c: Dictionary in w.contracts.contracts_at(place, clampf(float(query.get("reach", 0)), 0.0, 30.0)):
				out.append({ "id": c.id, "town": c.town, "kind": c.kind, "target": c.get("target", ""), "faction": c.get("faction", ""),
					"reward": int(c.reward), "posted_day": int(c.posted_day) })
			out.sort_custom(func(a, b): return a.reward > b.reward)
			return [200, { "jobs": out }]
		["POST", "push"], ["POST", "complete"], ["POST", "learn"]:
			var arcs := w.module("arcs") as LifeArcs
			if arcs == null:
				return [409, { "error": "this world has no arcs" }]
			var arc := str(body.get("arc", ""))
			if arcs.arc(arc).is_empty():
				return [404, { "error": "no arc '%s'" % arc }]
			var out := {}
			match what:
				"push":
					out.change = arcs.push(arc, str(body.get("beat", "")), float(body.get("deed", 1.0)), body.get("relevance", "beat"),
						str(body.get("by", "")), str(body.get("why", "")), bool(body.get("against", true)))
					out.hold = arcs.hold(arc, str(body.get("beat", "")))
				"complete":
					arcs.complete(arc, str(body.get("beat", "")), float(body.get("deed", 1.0)), str(body.get("by", "")))
					out.state = arcs.state(arc, str(body.get("beat", "")))
				"learn":
					arcs.learn(arc, str(body.get("who", "")))
					out.known_by = arcs.s.arcs[arc].known_by
			_save(id, w)
			return [200, out]
	return [404, { "error": "no such request" }]


## May anyone in "who" (ids the asker is) know of this event? "gm" knows everything; no vis or "all" is everyone's.
static func may_know(e: Dictionary, who: Array) -> bool:
	if who.has("gm"):
		return true
	var vis: Array = e.get("vis", ["all"])
	if vis.has("all"):
		return true
	for one: String in who:
		if one != "" and (vis.has("party:" + one) or vis.has("agent:" + one)):
			return true
	return false


# --- Worlds ---------------------------------------------------------------------------------------------------------

func _create(id: String, body: Dictionary) -> Array:
	var d := {}
	if body.get("data") is Dictionary:
		d = (body.data as Dictionary).duplicate(true)
	else:
		var name := str(body.get("world", ""))
		if not BUILTIN.has(name):
			return [400, { "error": "give data, or world: one of %s" % [BUILTIN.keys()] }]
		var src: String = BUILTIN[name]
		d = LifeWorld.load_world_dir(src) if not src.ends_with(".json") else LifeWorld.load_json(src)
	if d.is_empty():
		return [400, { "error": "that world has no data" }]
	if body.has("seed"):
		d.seed = int(body.seed)
	DirAccess.make_dir_recursive_absolute(_dir(id))
	# world.bin is the exact copy the world is rebuilt from (Godot's JSON reader is off in the last digit for about a
	# third of decimals, so a world rebuilt from JSON would drift); world.json is there for people to read.
	var b := FileAccess.open(_dir(id).path_join("world.bin"), FileAccess.WRITE)
	b.store_buffer(var_to_bytes(d))
	b.close()
	var f := FileAccess.open(_dir(id).path_join("world.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "\t"))
	f.close()
	var w := _make(d)
	worlds[id] = w
	used[id] = Time.get_ticks_msec()
	_save(id, w)
	return [200, { "day": w.day(), "date": w.date_string(), "report": (w.get_meta("kit") as LifeKit).report() }]


func _make(d: Dictionary) -> LifeWorld:
	var w := LifeWorld.new(d)
	w.set_meta("kit", LifeKit.attach(w))
	return w


func _world(id: String) -> LifeWorld:
	if worlds.has(id):
		return worlds[id]
	var bf := _dir(id).path_join("world.bin")
	if not FileAccess.file_exists(bf):
		return null
	var w := _make(bytes_to_var(FileAccess.get_file_as_bytes(bf)))
	var sf := _dir(id).path_join("save.bin")
	if FileAccess.file_exists(sf):
		w.from_bytes(FileAccess.get_file_as_bytes(sf))
	worlds[id] = w
	used[id] = Time.get_ticks_msec()
	return w


func _save(id: String, w: LifeWorld) -> void:
	var tmp := _dir(id).path_join("save.bin.tmp")
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_buffer(w.to_bytes())
	f.close()
	DirAccess.rename_absolute(tmp, _dir(id).path_join("save.bin"))


func _dir(id: String) -> String:
	return data_dir.path_join(id)


func _ids() -> Array:
	var out := []
	for d: String in DirAccess.get_directories_at(data_dir):
		if FileAccess.file_exists(_dir(d).path_join("world.bin")):
			out.append(d)
	return out


func _ok_id(id: String) -> bool:
	if id.is_empty() or id.length() > 64:
		return false
	for c: String in id:
		if not (c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"):
			return false
	return true


func _who(v) -> Array:
	var out := []
	for one: String in str(v).split(",", false):
		out.append(one.strip_edges())
	return out


## An event as it leaves the sidecar: everything but the engine's internal keys.
func _public(e: Dictionary) -> Dictionary:
	var out := {}
	for k: String in e:
		if not k.begins_with("_"):
			out[k] = e[k]
	return out


func _kit_version() -> String:
	return str(LifeWorld.load_json("res://addons/auto_life_world_kit/kit.json").get("version", "0"))


func _engine() -> String:
	return str(LifeWorld.load_json("res://engine.json").get("commit", "")).substr(0, 7)
