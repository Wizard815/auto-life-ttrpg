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
##   GET  /w/<id>/events   ?since_day&who&limit&place&budget   newest first, only what "who" may know (a player: what reached place)
##   GET  /w/<id>/digest   ?place&since_day&who&count   the engine's "since you were here", by importance
##   POST /w/<id>/push     { arc, beat, deed, relevance, by, why, against }   (a players' deed bending a beat)
##   POST /w/<id>/complete { arc, beat, deed, by } (a quest the players did)
##   POST /w/<id>/learn    { arc, who }           (a party learns of a secret arc: its news reaches them)
##   GET  /w/<id>/places                         every place: id, name, kind, region, whether it has a market (GM)
##   GET  /w/<id>/market   ?place                prices there: { index (vs base), relative (vs every market), goods }
##   GET  /w/<id>/jobs     ?place&reach          open jobs on the board there (and up to reach days away)
##   GET  /w/<id>/here     ?place&who          a place card: weather, closed roads, states, people, draws, dungeons, hidden hints
##   GET  /w/<id>/dungeons ?who                every dungeon not gone (GM: claim, neglect, breaks)
##   GET  /w/<id>/weather                      today's weather per region and the roads snowed shut
##   POST /w/<id>/reveal   { place, who, how }  a party learns the way to a hidden place
##   POST /w/<id>/fame     { draw, x, why }     a deed makes a draw more (or less) famous
##   POST /w/<id>/dungeon  { id, floors | boss: true, by }   the party cleared floors or beat the boss
##   POST /w/<id>/state    { target, state, why } | { target, state, end: true }   a timed state on a town or side
##   GET  /w/<id>/mind     ?agent&who&about       a person's mind (LifeMinds.mind): the GM sees traits, drives, opinions, memory
##   POST /w/<id>/sway     { of, about, approach, margin, coins, why, by, toward }   the table works on someone's mind
##   GET  /w/<id>/brief    ?since_day&count       what an architect model reads to steer the world (LifeMinds.brief)
##   GET  /w/<id>/pacts                       cults' patron pacts: patron kind, rank 0..4, next rank (GM)
##   GET  /w/<id>/dooms                       dooms waiting for the GM, and whether they wait (hold)
##   POST /w/<id>/dooms   { hold }                                 dooms wait for the GM (true) or not
##   POST /w/<id>/doom    { id, go }                               let it happen (go: true) or hold it back
##   GET  /w/<id>/locks                       every protection: the world's own and the GM's locks (GM)
##   POST /w/<id>/lock    { who | place, mode, against, text }   the GM locks a person (death) or place (ruin)
##   POST /w/<id>/unlock  { id }                                 lifts the GM's lock
##   POST /w/<id>/chance  { place, tone }     something good, bad or odd happens there now (the GM asks)
##   GET  /w/<id>/played                      the people the GM plays (the sim never acts for them; GM)
##   POST /w/<id>/play    { who, note }       the GM takes a person
##   POST /w/<id>/answer  { id, yes }         the GM answers a town's call for help to a lord they play (id from "calls")
##   POST /w/<id>/release { who }             the GM hands them back to the world
##   POST /w/<id>/deed    { who, what, kind (help, harm, threat, rally, betray, speech), size (minor, major, huge), place,
##                          target, secret }  something they did: the world answers ({ answers })
##   GET  /w/<id>/magic    ?place              every aura (GM), or the aura at a place and a spell's misfire chance there
##   POST /w/<id>/misfire  { place, who }      a spell cast there: did it misfire, and how (the kit's own table)
##   POST /w/<id>/preview/<act> {…}          a dry run of a Director move: what would happen, then put back (GM)
##   GET  /w/<id>/snapshots                  the saves kept at each session mark (GM)
##   POST /w/<id>/rewind   { day | "undo" }   back to a session mark, or undo the last rewind (GM)
##   GET  /w/<id>/prep     ?place&party        a session prep sheet: since, fronts, clocks, hooks, standing (+ rumours
##                                          and "Meanwhile..." for place)
##   GET  /w/<id>/meanwhile ?who&place&since_day&count   "Meanwhile..." for the players since the last session mark
##   GET  /w/<id>/rumours  ?place&die (6|8)   a rumour table for a town: true, partial or false lines
##   GET  /w/<id>/fronts   ?count               the top threats (GM): impulse, cast, portents, doom, stakes
##   POST /w/<id>/front    { id }              a portent comes true: that threat moves a step on (GM)
##   GET  /w/<id>/clocks   ?who                 the world as clocks: plots, arcs, risings, causes, GM goals (a party: not secret)
##   GET  /w/<id>/since    ?since_day&count     since last session (GM): coming, news, places, clocks moved
##   POST /w/<id>/session  { note }             the GM marks a session: "since last session" compares with it
##   GET  /w/<id>/hooks    ?kind                ready hooks (GM): relics sides want, lost and plundered items, claimants
##   GET  /w/<id>/history  ?place&limit         what locals say about a town (GM): lore, changes of hands, big events
##   POST /w/<id>/delete
## "who": "gm" (everything), or a comma list of ids the asker is (a party id, an account id): an event is theirs when
## its vis has "all", "party:<id>" or "agent:<id>" for one of them. Empty: only what everyone may know.

const SNAPS := 5  # session snapshots kept per world
const BUILTIN := { "continent": "res://worlds/continent", "vale": "res://tests/data/fantasy_vale.json" }
const MAX_DAYS := 3650

var data_dir: String
var worlds := {}   # id -> LifeWorld (loaded on first use)
var used := {}     # id -> Time.get_ticks_msec() of its last request
## One sidecar serves every table world. Each is saved after every change, so a world nobody asked about for
## LIFE_IDLE_MINUTES (30) is dropped from memory and loaded again on its next request; at most LIFE_MAX_LOADED (8)
## stay loaded, the least recently used going first.
var builder: LifeBuilderService  # the world builder's requests (/w/<id>/builder/...)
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
			_forget(id)
	while worlds.size() > max_loaded:
		var oldest := ""
		for id: String in worlds.keys():
			if id != keep and (oldest == "" or int(used.get(id, 0)) < int(used.get(oldest, 0))):
				oldest = id
		if oldest == "":
			break
		_forget(oldest)


## Lets a world go from memory. A world and its parts hold each other (the engine's name maker keeps its world), so
## only forgetting it would keep all of it, tens of MB a time, for as long as the sidecar runs: take it apart.
func _forget(id: String) -> void:
	var w: LifeWorld = worlds.get(id)
	worlds.erase(id)
	used.erase(id)
	if w == null:
		return
	_name_cache.erase(w.get_instance_id())
	w.remove_meta("kit")
	w.extra = {}
	w._extra_list = []
	w._gates.clear()
	for p in w.get_property_list():
		if int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and w.get(p.name) is RefCounted:
			w.set(p.name, null)


## [status, answer]
func handle(method: String, path: String, query: Dictionary, body: Dictionary) -> Array:
	var parts := path.strip_edges().trim_prefix("/").split("/", false)
	if method == "GET" and parts.size() == 1 and parts[0] == "health":
		sweep()
		return [200, { "ok": true, "kit": _kit_version(), "engine": _engine(), "worlds": _ids(), "loaded": worlds.size(),
			"idle_minutes": idle_ms / 60000, "max_loaded": max_loaded }]
	if parts.size() >= 3 and parts.size() <= 4 and parts[0] == "w" and parts[2] == "builder":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		if builder == null:
			builder = LifeBuilderService.new(self)
		return builder.handle(parts[1], method, parts[3] if parts.size() == 4 else "", query, body)
	if parts.size() >= 3 and parts.size() <= 4 and parts[0] == "w" and parts[2] == "director":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var dw := _world(parts[1])
		if dw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var out := _director(dw, method, parts[3] if parts.size() == 4 else "", query, body)
		if method == "POST" and out[0] == 200:
			_save(parts[1], dw)
		return out
	if parts.size() == 4 and parts[0] == "w" and parts[2] == "preview" and method == "POST":
		# A dry run of a Director move (the Architect's approval cards): the move is made on the world, what it did is
		# read out, and the world is put back exactly as it was (its own save). Nothing is saved; no one sees it.
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var pw := _world(parts[1])
		if pw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var was := pw.to_bytes()
		var first := int(pw.s.next_event)
		var owners := {}
		for t in pw.map.places:
			owners[t] = pw.factions.owner_of(t)
		var alive: Array = pw.s.agents.keys().filter(func(a): return pw.agents.alive(a))
		var po: Array
		if parts[3] == "front":
			var fa := LifeFronts.advance(pw, str(body.get("id", "")))
			po = [200 if fa.ok else 400, fa]
		else:
			po = _director(pw, "POST", parts[3], query, body)
		var nm := _names(pw)
		var happens: Array = pw.s.events.filter(func(e): return int(e.id) >= first).map(func(e): return _named(nm, str(e.text)))
		var changes := []
		for t in owners:
			if pw.factions.owner_of(t) != owners[t]:
				changes.append("%s passes to %s" % [_name_of(nm, t), _name_of(nm, pw.factions.owner_of(t))])
		for a in alive:
			if not pw.agents.alive(a):
				changes.append("%s dies" % _name_of(nm, a))
		pw.from_bytes(was)
		var res: Dictionary = po[1] if po[1] is Dictionary else {}
		return [po[0], { "ok": po[0] == 200 and res.get("ok", true) != false, "note": _named(nm, str(res.get("note", res.get("error", "")))),
			"happens": happens.slice(0, 12), "changes": changes, "dry_run": true }]
	if parts.size() == 3 and parts[0] == "w" and parts[2] == "macros":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var mw := _world(parts[1])
		if mw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var m := mw.module("macros") as LifeMacros
		if m == null:
			return [409, { "error": "this world has no feel sliders (data 'macros')" }]
		if method == "POST":
			var vals = body.get("values", {})
			if not vals is Dictionary or vals.is_empty():
				return [400, { "error": "values { slider: number } are needed" }]
			m.set_values(vals)
			_save(parts[1], mw)
		return [200, { "sliders": m.view() }]
	if parts.size() >= 3 and parts.size() <= 4 and parts[0] == "w" and parts[2] == "causes":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var cw := _world(parts[1])
		if cw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var cout := _causes(cw, method, parts[3] if parts.size() == 4 else "", body)
		if method == "POST" and cout[0] == 200:
			_save(parts[1], cw)
		return cout
	if parts.size() >= 3 and parts.size() <= 4 and parts[0] == "w" and parts[2] == "plots":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var pw := _world(parts[1])
		if pw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var pout := _plots(pw, method, parts[3] if parts.size() == 4 else "", query, body)
		if method == "POST" and pout[0] == 200:
			_save(parts[1], pw)
		return pout
	if parts.size() == 4 and parts[0] == "w" and parts[2] == "table":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var tw := _world(parts[1])
		if tw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var tout := _table(tw, method, parts[3], query, body)
		if method == "POST" and tout[0] == 200:
			_save(parts[1], tw)
		return tout
	if parts.size() >= 3 and parts.size() <= 4 and parts[0] == "w" and parts[2] == "standing":
		if not _ok_id(parts[1]):
			return [400, { "error": "a world id is letters, digits, - and _" }]
		var stw := _world(parts[1])
		if stw == null:
			return [404, { "error": "no world '%s' yet: create it first" % parts[1] }]
		var sout := _standing(stw, method, parts[3] if parts.size() == 4 else "", query, body)
		if method == "POST" and sout[0] == 200:
			_save(parts[1], stw)
		return sout
	if parts.size() != 3 or parts[0] != "w":
		return [404, { "error": "no such request" }]
	var id := parts[1]
	if not _ok_id(id):
		return [400, { "error": "a world id is letters, digits, - and _" }]
	var what := parts[2]
	if method == "POST" and what == "create":
		return _create(id, body)
	if method == "POST" and what == "delete":
		_forget(id)
		for f in ["world.bin", "world.json", "save.bin"]:
			DirAccess.remove_absolute(_dir(id).path_join(f))
		_drop_snaps(id)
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
		["GET", "realms"]:
			# The GM's view of the world at a glance: every side (its lord, towns, wars, laws, lairs, relics), the
			# chronicle of big events, the stories people tell, and the risings.
			var nm := _names(w)
			var sides := []
			for f: String in w.s.factions:
				var towns: Array = w.factions.settlements_of(f)
				var lairs := 0
				for place: String in w.s.lairs:
					if str(w.s.lairs[place].get("faction", "")) == f:
						lairs += 1
				var people := w.agents.of_faction(f).size()
				if towns.is_empty() and lairs == 0 and people == 0:
					continue
				var lord := w.agents.lord_of(f)
				sides.append({ "id": f, "name": _name_of(nm, f), "kind": w.factions.kind(f), "lord": _name_of(nm, lord) if lord != "" else "",
					"lord_id": lord, "towns": towns.map(func(t): return _name_of(nm, t)), "lairs": lairs, "people": people,
					"at_war_with": w.factions.enemies_of(f).filter(w.faction_alive).map(func(x): return _name_of(nm, x)), "might": snappedf(w.factions.might(f), 0.01),
					"laws": w.laws.laws_of(f).map(func(l): return str(w.data.get("laws", {}).get(l, {}).get("name", str(l).replace("_", " ")))),
					"relics": w.relics.held_by(f) })
			sides.sort_custom(func(a, b): return a.towns.size() > b.towns.size() or (a.towns.size() == b.towns.size() and a.people > b.people))
			var chron: Array = w.s.get("chronicle", [])
			var limit := clampi(int(query.get("limit", 30)), 1, 300)
			var stories: Array = w.stories.top(10).map(func(x): return { "kind": x.kind, "name": _named(nm, str(x.get("name", ""))), "about": _name_of(nm, str(x.get("agent", ""))), "score": snappedf(float(x.get("score", 0)), 0.1), "lines": x.get("lines", []).map(func(l): return _named(nm, str(l))) })
			var risings := []
			for r in w.data.get("risings", []):
				if r is Dictionary:
					var rs := w.risings.state(str(r.get("id", "")))
					if not rs.is_empty():
						risings.append({ "id": r.id, "side": _name_of(nm, str(r.get("faction", ""))), "state": rs.duplicate() })
			return [200, { "day": w.day(), "date": w.date_string(), "sides": sides,
				"chronicle": chron.slice(maxi(0, chron.size() - limit)).map(func(c): return { "date": c.date, "day": c.day, "text": _named(nm, str(c.text)), "place": _name_of(nm, str(c.get("place", ""))) }),
				"stories": stories, "risings": risings }]
		["GET", "pacts"]:
			# Patron pacts (GM): which cults made one, with what kind of power, how deep it runs and when it deepens.
			var pm := w.module("pacts") as LifePacts
			if pm == null:
				return [409, { "error": "this world has no pacts (data 'pacts')" }]
			var nm := _names(w)
			return [200, { "day": w.day(), "pacts": pm.view().map(func(p):
				p.home_name = _name_of(nm, str(p.home))
				return p) }]
		["GET", "dooms"], ["POST", "dooms"], ["POST", "doom"]:
			# Dooms wait for the GM (LifeDooms): with hold on, a plot about to strike or a group about to rise stops at the
			# brink until the GM lets it happen or holds it back.
			if method == "POST" and what == "dooms":
				LifeDooms.set_hold(w, bool(body.get("hold", false)))
				_save(id, w)
			var dout := {}
			if what == "doom":
				dout = LifeDooms.answer(w, str(body.get("id", "")), bool(body.get("go", false)))
				if not dout.ok:
					return [400, { "error": dout.note }]
				_save(id, w)
			var dnm := _names(w)
			return [200, { "day": w.day(), "hold": LifeDooms.on(w), "note": "" if dout.is_empty() else _named(dnm, str(dout.note)),
				"waiting": LifeDooms.waiting(w).map(func(x): return { "id": x.key, "kind": x.kind, "text": _named(dnm, str(x.text)), "day": x.day, "place_name": _name_of(dnm, str(x.place)) }) }]
		["GET", "locks"], ["POST", "lock"], ["POST", "unlock"]:
			# The GM's locks (LifeCanon): the world can't kill a locked person or ruin a locked place; players can still,
			# unless the mode is "law".
			var cn := w.module("canon") as LifeCanon
			if cn == null:
				return [409, { "error": "this world has no world rules (data 'canon')" }]
			if method == "POST":
				if what == "lock":
					var why := cn.lock(body)
					if why != "":
						return [400, { "error": why }]
				elif not cn.unlock(str(body.get("id", ""))):
					return [404, { "error": "no lock of the Game Master's on '%s'" % body.get("id", "") }]
				_save(id, w)
			var nm := _names(w)
			return [200, { "day": w.day(), "locks": cn.locks().map(func(l):
				l.name = _name_of(nm, str(l.get("who", l.get("place", ""))))
				return l) }]
		["GET", "played"], ["POST", "play"], ["POST", "release"], ["POST", "deed"], ["POST", "answer"]:
			# The people the GM plays (LifePlayed): the sim never acts for them, only answers what the GM has them do.
			var pl := w.module("played") as LifePlayed
			if pl == null:
				return [409, { "error": "this world has no Director (data 'director')" }]
			var res := {}
			if method == "POST":
				var who := str(body.get("who", ""))
				match what:
					"play":
						res = pl.play(who, str(body.get("note", "")).substr(0, 200))
					"release":
						res = { "ok": pl.release(who), "note": "the GM doesn't play '%s'" % who }
					"deed":
						res = pl.deed(body)
					"answer":
						res = pl.answer_call(str(body.get("id", "")), bool(body.get("yes", false)))
				if not res.ok:
					return [400, { "error": res.note }]
				_save(id, w)
			var nm := _names(w)
			var out := { "day": w.day(), "kinds": LifePlayed.KINDS, "sizes": LifePlayed.SIZES.keys(), "played": pl.list().map(func(x):
				x.at_name = _name_of(nm, x.at)
				x.side = _name_of(nm, x.faction)
				x.still = x.still.map(func(t): return _named(nm, t))
				return x), "calls": pl.calls().map(func(c):
				c.text = _named(nm, "%s asks %s for help against the %s at %s (about %d strong)" % [c.town, c.who, c.faction, c.lair, c.strong])
				return c) }
			if what in ["play", "deed", "answer"]:
				out.note = _named(nm, str(res.note))
			if what == "deed":
				out.answers = res.answers.map(func(t): return _named(nm, t))
			return [200, out]
		["POST", "chance"]:
			# The GM asks for something to happen in a town now: { place, tone? (good, bad, odd) }.
			var ch := w.module("chances") as LifeChances
			if ch == null:
				return [409, { "error": "this world has no chances (data 'chances')" }]
			var ev := ch.happen(str(body.get("place", "")), null, str(body.get("tone", "")))
			if ev.is_empty():
				return [400, { "error": "nothing fits: no such town, or no one in it" }]
			_save(id, w)
			return [200, { "day": w.day(), "id": ev.id, "tone": ev.tone, "text": _named(_names(w), str(ev.text)) }]
		["GET", "magic"]:
			# Magic in the world (GM): every aura, or the aura at a place and a spell's misfire chance there.
			var mg := w.module("magic") as LifeMagic
			if mg == null:
				return [409, { "error": "this world has no magic (data 'magic')" }]
			var nm := _names(w)
			var place := str(query.get("place", ""))
			if place != "":
				if not _has_place(w, place):
					return [400, { "error": "no place '%s'" % place }]
				var at := mg.at(place)
				at.place_name = _name_of(nm, place)
				at.from_name = _name_of(nm, str(at.get("from", "")))
				return [200, at]
			return [200, { "magic": mg.magic(), "auras": mg.view().map(func(a):
				a.place_name = _name_of(nm, str(a.place))
				return a), "misfires": LifeMagic.MISFIRES }]
		["POST", "misfire"]:
			# A spell is cast at a place: does it misfire, and how (the kit's own table and dice).
			var mg := w.module("magic") as LifeMagic
			if mg == null:
				return [409, { "error": "this world has no magic (data 'magic')" }]
			var place := str(body.get("place", ""))
			if not _has_place(w, place):
				return [400, { "error": "no place '%s'" % place }]
			var out := mg.misfire(place, str(body.get("who", "")).substr(0, 60))
			out.place_name = _name_of(_names(w), place)
			return [200, out]
		["GET", "prep"]:
			# A session prep sheet (the Alexandrian's campaign status document): one read before play, from the parts above.
			var pp := str(query.get("place", ""))
			var sections := {}
			for part in [["since", "/since"], ["fronts", "/fronts"], ["dooms", "/dooms"], ["locks", "/locks"], ["clocks", "/clocks"], ["hooks", "/hooks"]]:
				var r := handle("GET", "/w/%s%s" % [id, part[1]], {}, {})
				sections[part[0]] = r[1] if r[0] == 200 else {}
			if pp != "" and _has_place(w, pp):
				sections.rumours = handle("GET", "/w/%s/rumours" % id, { "place": pp }, {})[1]
				sections.meanwhile = handle("GET", "/w/%s/meanwhile" % id, { "who": str(query.get("party", "main")), "place": pp }, {})[1]
			if w.module("standing") != null:
				sections.standing = handle("GET", "/w/%s/standing" % id, { "party": str(query.get("party", "main")) }, {})[1]
			return [200, { "day": w.day(), "date": w.date_string(), "sheet": sections }]
		["GET", "meanwhile"]:
			# "Meanwhile..." for the players: what reached them since the last session mark, a few lines, the same news
			# merged, oldest first, ready to read aloud. Only what "who" may hear at "place" (never the GM's secrets).
			var mw_who := _who(query.get("who", ""))
			var mw_place := str(query.get("place", ""))
			if mw_place != "" and mw_place != "*" and not _has_place(w, mw_place):
				return [400, { "error": "no place '%s'" % mw_place }]
			var mk := LifeClocks.last_mark(w)
			var from := int(query.get("since_day", mk.get("day", 0)))
			var heard := []
			for i in range(w.s.events.size() - 1, -1, -1):
				var e: Dictionary = w.s.events[i]
				if int(e.day) < from:
					break
				if float(e.get("salience", 1.0)) >= 0.35 and not str(e.kind) in ["weather", "state", "price_high", "price_low", "standing"] and may_hear(w, e, mw_who, mw_place):
					heard.append(_public(e, w))
				if heard.size() >= 2000:
					break
			var nmw := _names(w)
			for e: Dictionary in heard:
				e.region_name = _name_of(nmw, str(e.get("region", ""))).capitalize()
			var kept := LifeNewsBudget.trim(heard, 3)
			kept.sort_custom(func(a, b): return float(a.get("salience", 0)) > float(b.get("salience", 0)))
			kept = kept.slice(0, clampi(int(query.get("count", 7)), 1, 20))
			kept.sort_custom(func(a, b): return int(a.id) < int(b.id))
			var lines := kept.map(func(e): return { "id": int(e.id), "date": str(e.date), "text": str(e.text).left(1).to_upper() + str(e.text).substr(1), "place": str(e.get("place", "")) })
			return [200, { "since_day": from, "day": w.day(), "date": w.date_string(), "lines": lines,
				"text": "Meanwhile...\n" + "\n".join(lines.map(func(l): return "- " + l.text)) if not lines.is_empty() else "" }]
		["GET", "rumours"]:
			# A rumour table for a town (d6 or d8): what it has heard, true, told wrong, or just talk (marked for the GM).
			var rp := str(query.get("place", ""))
			if not w.map.places.has(rp):
				return [400, { "error": "no place '%s'" % rp }]
			var nm := _names(w)
			var tb := LifeRumours.table(w, rp, int(query.get("die", 6)))
			for l: Dictionary in tb.lines:
				l.text = _named(nm, str(l.text))
				l.text = str(l.text).left(1).to_upper() + str(l.text).substr(1)
				l.note = _named(nm, str(l.note))
			tb.place_name = _name_of(nm, rp)
			return [200, tb]
		["GET", "fronts"]:
			# Fronts (GM): the top threats the world runs, each with its impulse, cast, next portents, doom and stakes.
			var nm := _names(w)
			var fr := LifeFronts.fronts(w, clampi(int(query.get("count", 3)), 1, 10)).map(func(f):
				for k in ["name", "impulse", "doom", "stakes"]:
					f[k] = _named(nm, str(f[k]))
				f.portents = f.portents.map(func(x): return _named(nm, str(x)))
				f.cast = f.cast.map(func(x): return _name_of(nm, str(x)))
				return f)
			return [200, { "day": w.day(), "fronts": fr }]
		["POST", "front"]:
			# The GM's one click: a portent comes true, the threat moves a step on.
			var fo := LifeFronts.advance(w, str(body.get("id", "")), _by(body))
			if not fo.ok:
				return [400, { "error": fo.note }]
			fo.note = _named(_names(w), str(fo.note))
			_save(id, w)
			return [200, fo]
		["GET", "clocks"]:
			# The world as clocks (plots, arcs, risings, causes, GM goals). A party sees only the ones that aren't secret.
			var nm := _names(w)
			var gm_view := str(query.get("who", "gm")) == "gm"
			var cl := LifeClocks.clocks(w).filter(func(c): return gm_view or not c.secret).map(func(c):
				c.name = _named(nm, str(c.name))
				return c)
			return [200, { "day": w.day(), "clocks": cl }]
		["GET", "since"]:
			# Since last session (GM): bangs coming, news that mattered, what changed per town, clocks that moved.
			var nm := _names(w)
			var sn := LifeClocks.since(w, int(query.get("since_day", -1)), clampi(int(query.get("count", 7)), 1, 50))
			for lane in ["coming", "moved"]:
				for c in sn[lane]:
					c.name = _named(nm, str(c.name))
			for x in sn.warnings:
				x.text = _named(nm, str(x.text))
			for n in sn.news:
				n.text = _named(nm, str(n.text))
				n.place_name = _name_of(nm, str(n.place))
			var per := []
			for place: String in sn.places:
				per.append({ "place": place, "place_name": _name_of(nm, place), "lines": sn.places[place].map(func(x): return { "date": x.date, "text": _named(nm, str(x.text)) }) })
			sn.places = per
			return [200, sn]
		["POST", "session"]:
			# The GM marks a session (start or end): the next "since last session" compares with this.
			var mk := LifeClocks.mark(w, str(body.get("note", "")).substr(0, 300))
			_save(id, w)
			_snap(id, w, "snap-%d" % w.day())
			return [200, { "day": mk.day, "date": mk.date, "clocks": mk.clocks.size() }]
		["GET", "snapshots"]:
			# The saves kept at each session mark (the last few), and the one from before the last rewind.
			return [200, { "day": w.day(), "snapshots": _snaps(id), "undo": FileAccess.file_exists(_dir(id).path_join("undo.bin")) }]
		["POST", "rewind"]:
			# The GM takes the world back to a session mark (an off-screen turn they don't want), or undoes the last
			# rewind. The world as it stood is kept as "undo" first. The same dice: living the days again gives the same
			# days, unless the GM changes something first.
			var to := str(body.get("day", ""))
			var sf := _dir(id).path_join("undo.bin" if to == "undo" else "snap-%d.bin" % int(to))
			if not FileAccess.file_exists(sf):
				return [404, { "error": "no snapshot for day %s" % to }]
			var from := w.day()
			if to != "undo" and int(to) > from:
				return [400, { "error": "day %d has not come yet: a rewind only goes back" % int(to) }]
			var old: Dictionary = w.s
			var kept := _gm_settings(w)
			var bytes := FileAccess.get_file_as_bytes(sf)
			_snap(id, w, "undo")
			w.from_bytes(bytes)
			if to != "undo":
				_keep_gm_settings(w, kept)
			_shelve(id, w.day(), to == "undo")
			_save(id, w)
			# From here on ids are used again for other things: whoever keeps marks by id drops theirs from these on.
			return [200, { "day": w.day(), "date": w.date_string(), "from_day": from, "back_days": from - w.day(),
				"events_from": _first_other(old.get("events", []), w.s.get("events", []), ["day", "text"], int(old.next_event), int(w.s.next_event)),
				"log_from": _first_other(old.get("director", {}).get("log", []), w.s.get("director", {}).get("log", []), ["day", "kind", "args"],
					int(old.get("director", {}).get("log_seq", 0)) + 1, int(w.s.get("director", {}).get("log_seq", 0)) + 1) }]
		["GET", "hooks"]:
			# Ready hooks for the GM from what the world keeps: relics sides want, lost and plundered items, claimants.
			var nm := _names(w)
			var hk := LifeHooks.hooks(w).map(func(h):
				h.title = _named(nm, str(h.title))
				h.text = _named(nm, str(h.text))
				h.place_name = _name_of(nm, str(h.place))
				h.who_names = h.who.map(func(x): return _name_of(nm, str(x)))
				return h)
			var kind := str(query.get("kind", ""))
			if kind != "":
				hk = hk.filter(func(h): return h.kind == kind)
			return [200, { "day": w.day(), "hooks": hk }]
		["GET", "history"]:
			# What locals say about a town (GM): its lore, every change of hands, the big events there, what was made there.
			var place := str(query.get("place", ""))
			if not _has_place(w, place):
				return [400, { "error": "no place '%s'" % place }]
			var nm := _names(w)
			var hs := LifeHooks.history(w, place, clampi(int(query.get("limit", 20)), 1, 200))
			hs.place_name = _name_of(nm, place)
			hs.owner = _name_of(nm, str(hs.owner))
			hs.lore = hs.lore.map(func(l): return _named(nm, str(l)))
			hs.changes_of_hands = hs.changes_of_hands.map(func(o): return { "date": o.date, "to": _name_of(nm, o.to), "from": _name_of(nm, o.from), "how": o.how })
			hs.big_events = hs.big_events.map(func(c): return { "date": c.date, "day": c.day, "text": _named(nm, str(c.text)) })
			hs.made_here = hs.made_here.map(func(x): return _named(nm, str(x)))
			return [200, hs]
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
			var min_salience := float(query.get("min_salience", 0))   # leave out the small things (0..1)
			# A player hears news where they are: only what has travelled to that place (gossip or travel time), plus
			# what was told to them. No place given for a player: only what was told to them. place "*": whatever they could
			# hear anywhere (not secret from them), for the GM's "news you approve" list.
			var here := str(query.get("place", ""))
			if here != "" and here != "*" and not _has_place(w, here):
				return [400, { "error": "no place '%s'" % here }]
			var out := []
			# ?budget=N: at most N lines a day, a quarter of them from one region, the same news merged (LifeNewsBudget).
			var budget := clampi(int(query.get("budget", 0)), 0, 50)
			for i in range(w.s.events.size() - 1, -1, -1):
				var e: Dictionary = w.s.events[i]
				if int(e.day) < since:
					break
				if float(e.get("salience", 1.0)) < min_salience:
					continue
				if may_hear(w, e, who, here):
					out.append(_public(e, w, who.has("gm")))
					if out.size() >= (limit if budget == 0 else 2000):
						break
			if budget > 0:
				var nm := _names(w)
				for e: Dictionary in out:
					e.region_name = _name_of(nm, str(e.get("region", ""))).capitalize()
				out = LifeNewsBudget.trim(out, budget).slice(0, limit)
			return [200, { "events": out }]
		["GET", "digest"]:
			var who := _who(query.get("who", ""))
			var place := str(query.get("place", ""))
			if not w.s.settlements.has(place) and not _has_place(w, place):
				return [400, { "error": "no place '%s'" % place }]
			var merged := {}
			for one: String in (who if not who.is_empty() else [""]):
				for e: Dictionary in w.history.digest(place, int(query.get("since_day", 0)), one, clampi(int(query.get("count", 10)), 1, 100)):
					merged[e.id] = _public(e, w, who.has("gm"))
			var out := merged.values()
			out.sort_custom(func(x, y): return x.salience > y.salience or (x.salience == y.salience and int(x.id) > int(y.id)))
			return [200, { "digest": out.slice(0, clampi(int(query.get("count", 10)), 1, 100)) }]
		["GET", "places"]:
			var out := []
			for p in w.data.get("places", []):
				if p is Dictionary and p.has("id"):
					out.append({ "id": p.id, "name": str(p.get("name", str(p.id).replace("_", " ").capitalize())).replace("PLACEHOLDER ", ""), "kind": str(p.get("kind", "")), "region": str(p.get("region", "")),
						"market": w.economy.has_market(p.id) })
			return [200, { "places": out }]
		["GET", "market"]:
			var place := str(query.get("place", ""))
			if not w.economy.has_market(place):
				return [404, { "error": "no market at '%s'" % place }]
			# index: this market against the goods' base prices. relative: against the same goods across every market in
			# the world right now, so a sim that runs dear everywhere doesn't make every shop dear; only where it is
			# dearer or cheaper than elsewhere. Both are geometric means, so one scarce good can't pull the whole level.
			var goods := {}
			var goods_relative := {}   # each good here against the same good in every market now (1 = as dear as elsewhere)
			var logs := 0.0
			var rel_logs := 0.0
			var n := 0
			for g: String in w.economy.goods():
				var base := w.economy.base_price(g)
				var here := w.economy.price(place, g)
				if base <= 0.0 or here <= 0.0:
					continue
				var all := 0.0
				var m := 0
				for p: String in w.s.markets:
					var v := w.economy.price(p, g)
					if v > 0.0:
						all += log(v)
						m += 1
				goods[g] = snappedf(here / base, 0.001)
				goods_relative[g] = snappedf(exp(log(here) - (all / m if m > 0 else log(here))), 0.001)
				logs += log(here / base)
				rel_logs += log(here) - (all / m if m > 0 else log(here))
				n += 1
			var stm := w.module("standing") as LifeStanding
			var ppct := stm.price_pct(str(query.get("party", "main")), place) if stm != null else 0
			return [200, { "place": place, "party_pct": ppct, "index": snappedf(exp(logs / n), 0.001) if n > 0 else 1.0,
				"relative": snappedf(exp(rel_logs / n), 0.001) if n > 0 else 1.0, "goods": goods, "goods_relative": goods_relative }]
		["GET", "jobs"]:
			var place := str(query.get("place", ""))
			if not w.s.settlements.has(place):
				return [400, { "error": "no town '%s'" % place }]
			var out := []
			for c: Dictionary in w.contracts.contracts_at(place, clampf(float(query.get("reach", 0)), 0.0, 30.0)):
				var nm := _names(w)
				out.append({ "id": c.id, "town": c.town, "kind": c.kind, "target": c.get("target", ""), "faction": c.get("faction", ""),
					"reward": int(c.reward), "posted_day": int(c.posted_day), "town_name": _name_of(nm, str(c.town)),
					"target_name": _name_of(nm, str(c.get("target", ""))), "faction_name": _name_of(nm, str(c.get("faction", ""))) })
			out.sort_custom(func(a, b): return a.reward > b.reward)
			return [200, { "jobs": out }]
		["GET", "here"]:
			var place := str(query.get("place", ""))
			if not _has_place(w, place):
				return [404, { "error": "no place '%s'" % place }]
			var who := _who(query.get("who", ""))
			var nm := _names(w)
			return [200, LifeWorldView.here(w, place, "gm" in who, who, func(x): return _name_of(nm, str(x)))]
		["GET", "dungeons"]:
			var nm := _names(w)
			return [200, { "dungeons": LifeWorldView.dungeons(w, "gm" in _who(query.get("who", "")), func(x): return _name_of(nm, str(x))) }]
		["GET", "mind"]:
			# A person's mind: everyone sees who they are and how they feel about the party; the GM sees why, and more.
			var who := _who(query.get("who", ""))
			var nm := _names(w)
			var out := LifeMinds.mind(w, str(query.get("agent", "")), "gm" in who, func(x): return _name_of(nm, str(x)), str(query.get("about", "party:main")))
			return [404, { "error": "no person '%s'" % query.get("agent", "") }] if out.is_empty() else [200, out]
		["POST", "sway"]:
			var out := LifeMinds.sway(w, str(body.get("of", "")), str(body.get("about", "party:main")), str(body.get("approach", "")),
				int(body.get("margin", 0)), { "coins": body.get("coins", 0), "why": str(body.get("why", "")), "by": str(body.get("by", "the party")),
				"toward": -1 if int(body.get("toward", 1)) < 0 else 1 })
			if not out.ok:
				return [400, { "error": out.note }]
			_save(id, w)
			return [200, out]
		["GET", "brief"]:
			var nm := _names(w)
			var br := LifeMinds.brief(w, int(query.get("since_day", maxi(0, w.day() - 7))), func(x): return _name_of(nm, str(x)),
				func(e): return _public(e, w), clampi(int(query.get("count", 15)), 1, 50))
			for c in br.get("clocks", []):
				c.name = _named(nm, str(c.name))
			return [200, br]
		["GET", "weather"]:
			var nm := _names(w)
			return [200, LifeWorldView.weather(w, func(x): return _name_of(nm, str(x)))]
		["POST", "reveal"]:
			# The GM lets a party (or a person) know the way to a hidden place (they found it, a guide, a map).
			var place := str(body.get("place", ""))
			if not w.hidden.on() or not w.hidden.is_hidden(place):
				return [404, { "error": "'%s' is not a hidden place" % place }]
			var by := str(body.get("who", "main"))
			w.hidden.found(by, place, str(body.get("how", "found")))
			_save(id, w)
			return [200, { "place": place, "knows_way": w.hidden.knows_way(by, place) }]
		["POST", "fame"]:
			# A deed makes a draw (a shrine, an inn, a relic) more or less famous: more people come.
			var draw := str(body.get("draw", ""))
			if not w.draws.on() or not w.draws.ids().has(draw):
				return [404, { "error": "no draw '%s'" % draw }]
			w.draws.add_fame(draw, clampf(float(body.get("x", 0.1)), -1.0, 1.0), str(body.get("why", "")))
			_save(id, w)
			return [200, { "draw": draw, "fame": w.draws.fame(draw) }]
		["POST", "dungeon"]:
			# The party cleared floors of a dungeon, or beat its boss.
			var did := str(body.get("id", ""))
			if not w.s.has("dungeons") or w.dungeons.dungeon(did).is_empty():
				return [404, { "error": "no dungeon '%s'" % did }]
			var by := str(body.get("by", "main"))
			var out := {}
			if body.get("boss", false):
				out.spoils = w.dungeons.beat_boss(did, by)
			else:
				w.dungeons.clear_floor(did, by, clampi(int(body.get("floors", 1)), 1, 20))
			_save(id, w)
			var nm := _names(w)
			out.dungeon = LifeWorldView._dungeon(w, did, true, func(x): return _name_of(nm, str(x)))
			return [200, out]
		["POST", "state"]:
			# The GM starts or ends a timed state on a town or side (a plague, a festival, a siege), when the world has states.
			if not w.states.on():
				return [409, { "error": "this world has no timed states (data 'states')" }]
			var target := str(body.get("target", ""))
			var st := str(body.get("state", ""))
			if body.get("end", false):
				w.states.end(target, st)
			elif not w.states.start(target, st, str(body.get("why", ""))):
				return [400, { "error": "could not start '%s' on '%s'" % [st, target] }]
			_save(id, w)
			return [200, { "target": target, "states": w.states.states_of(target) }]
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


## Feel sliders (LifeMacros): GET /w/<id>/macros (each slider, its value and the rules it moves), POST
## /w/<id>/macros { values { id: number } }.

## Causes and groups (LifeCauses).
##   GET  /w/<id>/causes               every cause, where it is hot, and every group
##   POST /w/<id>/causes/add           { id?, want, against, fed_by { kind: heat }, draws { traits, roles }, forms, min_members,
##                                     members_below, spark, places, name }
##   POST /w/<id>/causes/spark         { cause, place, heat }     the GM lights it in a town
##   POST /w/<id>/causes/disband       { group, why }
func _causes(w: LifeWorld, method: String, op: String, body: Dictionary) -> Array:
	var c := w.module("causes") as LifeCauses
	if c == null:
		return [409, { "error": "this world has no causes (data 'causes')" }]
	var nm := _names(w)
	match [method, op]:
		["GET", ""]:
			var v := c.view(func(x): return _name_of(nm, str(x)))
			for g: Dictionary in v.groups:
				g.name = _named(nm, g.name)
				g.note = _named(nm, g.note)
			return [200, v]
		["POST", "add"]:
			var r := c.add(body)
			if r.ok:
				r.note = _named(nm, r.note)
			return [200 if r.ok else 400, r if r.ok else { "error": r.note }]
		["POST", "spark"]:
			return [200, { "ok": true }] if c.spark(str(body.get("cause", "")), str(body.get("place", "")), clampf(float(body.get("heat", 5)), 0.0, 100.0)) else [400, { "error": "a cause id and a town are needed" }]
		["POST", "disband"]:
			return [200, { "ok": true }] if c.disband(str(body.get("group", "")), str(body.get("why", ""))) else [400, { "error": "no group still going by that id" }]
	return [404, { "error": "no such request" }]


## Conspiracies with leads (LifeConspiracies).
##   GET  /w/<id>/plots?who=gm          every plot, its members, progress, exposure and all its leads
##   GET  /w/<id>/plots?who=<party>     the party's leads ledger: only the leads it found
##   GET  /w/<id>/plots/here?place=P    leads not found yet at a place (GM)
##   POST /w/<id>/plots/add             { name, leader, goal { kind, target, coins }, members, days, secret, leads }
##   POST /w/<id>/plots/lead            { plot, text, points_to, place, how }
##   POST /w/<id>/plots/find            { plot, lead, by }
##   POST /w/<id>/plots/expose          { plot, why }  |  POST /w/<id>/plots/drop { plot }
func _plots(w: LifeWorld, method: String, op: String, query: Dictionary, body: Dictionary) -> Array:
	var c := w.module("conspiracies") as LifeConspiracies
	if c == null:
		return [409, { "error": "this world has no conspiracies (made before they existed): data 'conspiracies'" }]
	var nm := _names(w)
	var name_of := func(x): return _name_of(nm, str(x))
	match [method, op]:
		["GET", ""]:
			var gm := str(query.get("who", "gm")) == "gm"
			var list := c.view(gm, name_of)
			# What the sim wrote keeps ids, named here; what the GM wrote stays as they wrote it.
			for p: Dictionary in list:
				for k in ["name", "label", "note"]:
					if p.get(k) is String and not (k != "note" and p.get("own_name", false)):
						p[k] = _named(nm, p[k])
				for l: Dictionary in p.leads:
					if l.sim:
						l.text = _named(nm, l.text)
			return [200, { "plots": list, "goals": LifeConspiracies.GOALS if gm else [], "hows": LifeConspiracies.HOWS.keys() if gm else [] }]
		["GET", "here"]:
			var here := c.leads_at(str(query.get("place", "")))
			for l: Dictionary in here:
				if l.sim:
					l.text = _named(nm, l.text)
				if not l.own_name:
					l.name = _named(nm, l.name)
			return [200, { "leads": here }]
		["POST", "add"]:
			var r := c.add(body)
			if r.ok:
				r.note = _named(nm, r.note)
			return [200 if r.ok else 400, r if r.ok else { "error": r.note }]
		["POST", "lead"]:
			var l := c.lead(str(body.get("plot", "")), body)
			return [200, { "lead": l }] if not l.is_empty() else [400, { "error": "a lead needs a plot and a text" }]
		["POST", "find"]:
			var r := c.find(str(body.get("plot", "")), str(body.get("lead", "")), str(body.get("by", "party:main")))
			return [200 if r.ok else 404, r if r.ok else { "error": r.note }]
		["POST", "expose"]:
			return [200, { "ok": true }] if c.expose(str(body.get("plot", "")), str(body.get("why", ""))) else [400, { "error": "no plot still going by that id" }]
		["POST", "drop"]:
			return [200, { "ok": true }] if c.drop(str(body.get("plot", ""))) else [400, { "error": "no plot still going by that id" }]
	return [404, { "error": "no such request" }]


## The GM's hand (LifeDirector) and the GM's story beats (LifeArcs.add_arc).
##   GET  /w/<id>/director            the log, the goals, and the living named people, sides and places to pick from
##   POST /w/<id>/director/act        { kind, args, why, secret }        it happens now
##   POST /w/<id>/director/goal       { agent, kind, target, why, secret, by_day }   someone works toward it
##   POST /w/<id>/director/drop       { goal }
##   POST /w/<id>/director/undo       { id, why }                       take an act back, with the reason
##   POST /w/<id>/director/beat       { id?, text, day | in_days, place, roles { role: agent id }, do (engine action or
##                                    list, "$role" allowed), protect [roles], secret, importance, fate, difficulty }
## Who made a change: gm (default), architect or minerva.
func _by(body: Dictionary) -> String:
	var b := str(body.get("by", "gm"))
	return b if b in ["gm", "architect", "minerva"] else "gm"


func _director(w: LifeWorld, method: String, op: String, query: Dictionary, body: Dictionary) -> Array:
	var d := w.module("director") as LifeDirector
	if d == null:
		return [409, { "error": "this world has no Director (made before it existed): data 'director'" }]
	var nm := _names(w)
	match [method, op]:
		["GET", ""]:
			var people := []
			for id: String in w.s.agents:
				var a: Dictionary = w.s.agents[id]
				if a.get("state", "") in ["dead", "faded"] or a.get("role", "") == "child":
					continue
				if str(a.get("name", "")) == "" or (a.get("role", "") == "commoner" and float(a.get("fame", 0)) < 1.0 and not query.has("all")):
					continue
				people.append({ "id": id, "name": str(a.name).replace("PLACEHOLDER ", ""), "role": a.role, "faction": a.faction, "at": str(a.get("at", "")), "at_name": _name_of(nm, str(a.get("at", ""))) })
			people.sort_custom(func(x, y): return x.name < y.name)
			var factions := []
			for f: String in w.s.factions:
				factions.append({ "id": f, "name": _name_of(nm, f) })
			var towns := []
			for p: String in w.s.settlements:
				towns.append({ "id": p, "name": _name_of(nm, p), "owner": w.factions.owner_of(p) })
			var arcs := w.module("arcs") as LifeArcs
			return [200, { "log": d.log_of(int(query.get("count", 50))), "goals": d.goals(), "people": people, "factions": factions, "towns": towns,
				"acts": LifeDirector.ACTS, "goal_kinds": LifeDirector.GOALS, "beats": arcs.arcs() if arcs != null else [] }]
		["POST", "act"]:
			var r := d.act(str(body.get("kind", "")), body.get("args", {}) if body.get("args") is Dictionary else {}, str(body.get("why", "")), bool(body.get("secret", false)), _by(body))
			return [200 if r.ok else 400, r if r.ok else { "error": r.note }]
		["POST", "undo"]:
			# Take back an act (its log id), with the GM's reason: the opposite happens now, as news with that reason.
			var u := d.undo(int(body.get("id", -1)), str(body.get("why", "")).substr(0, 300), _by(body))
			if not u.ok:
				return [400, { "error": u.note }]
			return [200, u]
		["POST", "goal"]:
			var r := d.goal(str(body.get("agent", "")), str(body.get("kind", "")), str(body.get("target", "")),
				{ "why": str(body.get("why", "")), "secret": bool(body.get("secret", false)), "by_day": int(body.get("by_day", w.day() + 120)), "value": float(body.get("value", 40)), "by": _by(body) })
			return [200 if r.ok else 400, r if r.ok else { "error": r.note }]
		["POST", "drop"]:
			return [200, { "ok": true }] if d.drop(str(body.get("goal", ""))) else [400, { "error": "no such goal on its way" }]
		["POST", "beat"]:
			var arcs := w.module("arcs") as LifeArcs
			if arcs == null:
				return [409, { "error": "this world has no arcs" }]
			var roles := {}
			for r: String in body.get("roles", {}):
				roles[r] = { "agent": str(body.roles[r]) }
			var day := int(body.get("day", w.day() + int(body.get("in_days", 30))))
			var aid := str(body.get("id", "dm_%d_%d" % [w.day(), int(w.s.next_event)]))
			var beat := { "id": "b", "day": maxi(day, w.day() + 1), "text": str(body.get("text", "")), "do": body.get("do", []),
				"lead_days": int(body.get("lead_days", mini(30, maxi(1, day - w.day())))) }
			if str(body.get("place", "")) != "":
				beat.place = str(body.place)
			if body.get("protect") is Array:
				beat.protect = body.protect
			var arc := { "id": aid, "kind": "plot", "secret": bool(body.get("secret", false)), "roles": roles, "beats": [beat],
				"tiers": { "difficulty": int(body.get("difficulty", 5)), "importance": int(body.get("importance", 5)), "fate": int(body.get("fate", 7)) } }
			var err := arcs.add_arc(arc)
			if err != "":
				return [400, { "error": err }]
			d._log("beat", { "arc": aid, "day": beat.day }, str(body.get("text", "")), arc.secret, { "ok": true, "note": "story beat on day %d" % beat.day }, _by(body))
			return [200, { "ok": true, "arc": aid, "day": beat.day }]
	return [404, { "error": "no such director request" }]


## May anyone in "who" (ids the asker is) know of this event? "gm" knows everything; no vis or "all" is everyone's.
## may_know, and for a player at a place: the news has travelled there (or was told to them).
static func may_hear(w: LifeWorld, e: Dictionary, who: Array, here: String) -> bool:
	if who.has("gm"):
		return true
	if not may_know(e, who):
		return false
	var vis: Array = e.get("vis", ["all"])
	for one: String in who:
		if one != "" and (vis.has("party:" + one) or vis.has("agent:" + one)):
			return true   # told to them: they know wherever they are
	if here == "":
		return false
	if here == "*" or str(e.get("place", "")) == here:
		return true
	if w.gossip.on():
		return w.gossip.knows(here, int(e.id))
	var age := (int(w.s.hour) - int(e.hour)) / 24.0
	return age >= w.map.days(str(e.place), here) / w.rule("news_speed", 1.0)


static func _has_place(w: LifeWorld, place: String) -> bool:
	return w.data.get("places", []).any(func(p): return p is Dictionary and p.get("id", "") == place)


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


# --- The party's standing ----------------------------------------------------------------------------------------
## GET  /w/<id>/standing?party=main        every side the party has a standing with: points, band, why (last 10)
## POST /w/<id>/standing/deed              { party, target (a side, person or town), size minor|major|huge, good, why,
##                                          crime (breaks the law of the side holding "where", else the target's side),
##                                          where (a town: its folk see it), folk (commoners|soldiers|merchants, or a list) }
## POST /w/<id>/standing/deeds             { party, deeds: [ { target, size, good, why } ] }   (the after-session form)

func _rival_named(m: LifeStanding, party: String, nm: Dictionary) -> Dictionary:
	var r := m.rival_of(party)
	if r.is_empty():
		return {}
	r.name = _name_of(nm, str(r.agent))
	r.at_name = _name_of(nm, str(r.at))
	for j: Dictionary in r.jobs:
		j.text = _named(nm, str(j.text))
	return r


func _standing(w: LifeWorld, method: String, op: String, query: Dictionary, body: Dictionary) -> Array:
	var m := w.module("standing") as LifeStanding
	if m == null:
		return [409, { "error": "this world has no party standing (data 'standing')" }]
	var nm := _names(w)
	var party := str(body.get("party", query.get("party", "main")))
	if not _ok_id(party):
		return [400, { "error": "a party id is letters, digits, - and _" }]
	if method == "GET" and op == "":
		var v := m.view(party).map(func(x):
			x.side_name = _name_of(nm, str(x.side))
			x.hunter_name = _name_of(nm, str(x.hunter)) if str(x.get("hunter", "")) != "" else ""
			for l in x.log:
				l.why = str(l.why)
				l.from_name = _name_of(nm, str(l.from)) if str(l.from) != "" else ""
			return x)
		return [200, { "party": party, "day": w.day(), "sides": v, "renown": m.renown(party), "rival": _rival_named(m, party, nm), "followers": m.followers(party).map(func(f):
			f.name = _name_of(nm, str(f.agent))
			f.at_name = _name_of(nm, str(f.at))
			return f), "towns": m.towns_view(party).map(func(t):
			t.town_name = _name_of(nm, str(t.town))
			return t), "bands": LifeStanding.BANDS.map(func(b): return { "from": b[0], "band": b[1] }) }]
	if method == "POST" and (op == "deed" or op == "deeds"):
		var list: Array = body.get("deeds", []) if op == "deeds" else [body]
		if list.is_empty() or list.size() > 30:
			return [400, { "error": "give 1 to 30 deeds" }]
		var moved := []
		for dd in list:
			if not dd is Dictionary:
				return [400, { "error": "each deed is { target, size, good, why }" }]
			var size := str(dd.get("size", "minor"))
			if not LifeStanding.SIZE.has(size):
				return [400, { "error": "size is minor, major or huge" }]
			var target := str(dd.get("target", dd.get("side", "")))
			var got := m.deed(party, target, size, dd.get("good", true) == true, str(dd.get("why", "")).substr(0, 200))
			if got.is_empty() and m._side_of(target) == "":
				return [400, { "error": "'%s' is no side, person or town of this world" % target }]
			var where := str(dd.get("where", ""))
			var folk := {}
			if where != "" and w.s.settlements.has(where):
				var fl = dd.get("folk", [])
				folk = m.folk_deed(party, where, fl if fl is Array else [str(fl)], size, dd.get("good", true) == true, dd.get("crime", false) == true)
			var heat := {}
			if dd.get("crime", false) == true:
				# A crime: against the law of the side that holds the place (where), else the target's side.
				var law := w.place_owner(str(dd.where)) if str(dd.get("where", "")) != "" and w.map.places.has(str(dd.where)) else m._side_of(target)
				heat = m.crime(party, law, size, str(dd.get("why", "")).substr(0, 200))
				if not heat.is_empty():
					heat.side_name = _name_of(nm, law)
					heat.label = LifeStanding.WANTED[int(heat.wanted)]
			var named := {}
			for side: String in got:
				named[_name_of(nm, side)] = got[side]
			moved.append({ "target": target, "moved": named, "heat": heat, "folk": folk })
		return [200, { "party": party, "moved": moved }]
	return [404, { "error": "no such standing request" }]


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
	# Every table world has the GM's hand, room for the GM's story beats, conspiracies, causes and feel sliders at 1
	# (all quiet until used).
	if not d.has("director"):
		d.director = {}
	if not d.has("arcs"):
		d.arcs = []
	if not d.has("conspiracies"):
		d.conspiracies = []
	if not d.has("causes"):
		d.causes = []
		if not d.has("causes_rules"):
			d.causes_rules = { "auto": true }
	if not d.has("macros"):
		d.macros = {}
	if not d.has("standing"):
		d.standing = {}
	if not d.has("magic"):
		d.magic = {}
	if not d.has("pacts"):
		d.pacts = {}
	if not d.has("canon"):
		d.canon = {}
	if not d.has("played"):
		d.played = {}
	if not d.has("chances"):
		d.chances = {}
	DirAccess.make_dir_recursive_absolute(_dir(id))
	_drop_snaps(id)   # a world made again in the old one's place: going back would bring the old one back
	# world.bin is the exact copy the world is rebuilt from (Godot's JSON reader is off in the last digit for about a
	# third of decimals, so a world rebuilt from JSON would drift); world.json is there for people to read.
	var b := FileAccess.open(_dir(id).path_join("world.bin"), FileAccess.WRITE)
	b.store_buffer(var_to_bytes(d))
	b.close()
	var f := FileAccess.open(_dir(id).path_join("world.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(d, "\t"))
	f.close()
	var w := _make(d)
	_forget(id)
	worlds[id] = w
	used[id] = Time.get_ticks_msec()
	_save(id, w)
	return [200, { "day": w.day(), "date": w.date_string(), "report": (w.get_meta("kit") as LifeKit).report() }]


func _make(d: Dictionary) -> LifeWorld:
	# A table world made before conspiracies, causes and feel sliders existed gets them (and the GM's hand), quiet until
	# used (every slider starts at 1: the rules as they were).
	if d.has("arcs") and not d.has("conspiracies"):
		d.conspiracies = []
		if not d.has("director"):
			d.director = {}
	if d.has("arcs") and not d.has("causes"):
		d.causes = []
	if d.has("arcs") and not d.has("macros"):
		d.macros = {}
	if d.has("arcs") and not d.has("standing"):
		d.standing = {}
	if d.has("arcs") and not d.has("magic"):
		d.magic = {}
	if d.has("arcs") and not d.has("pacts"):
		d.pacts = {}
	if d.has("arcs") and not d.has("canon"):
		d.canon = {}
	if d.has("arcs") and d.has("director") and not d.has("played"):
		d.played = {}
	if d.has("arcs") and not d.has("chances"):
		d.chances = {}
	var w := LifeWorld.new(d)
	w.set_meta("kit", LifeKit.attach(w))
	# names.order "given_first" ("Clara Hale"); the engine alone writes the family name first ("Hale Clara").
	if d.get("names", {}).get("order", "") == "given_first" and not w.namer.is_valid():
		var ww: WeakRef = weakref(w)
		w.namer = func(ctx: Dictionary) -> String: return _given_first(ww.get_ref(), ctx)
	return w


static func _given_first(w: LifeWorld, ctx: Dictionary) -> String:
	var n: Dictionary = w.data.names
	var gender := str(ctx.get("gender", ""))
	var given: Array = n.get(gender, []) if gender != "" else n.get("male", []) + n.get("female", [])
	var sur: Array = n.get("surnames", [])
	if given.is_empty() or sur.is_empty():
		return ""
	var family := str(ctx.get("house", ""))
	return "%s %s" % [given[w.rng.randi() % given.size()], family if family != "" else sur[w.rng.randi() % sur.size()]]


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


## A copy of the world's save under a name (snap-<day> at a session mark, or undo). Keeps the last SNAPS marks.
func _snap(id: String, w: LifeWorld, name: String) -> void:
	var f := FileAccess.open(_dir(id).path_join(name + ".bin"), FileAccess.WRITE)
	f.store_buffer(w.to_bytes())
	f.close()
	var all := _snaps(id)
	while all.size() > SNAPS:
		DirAccess.remove_absolute(_dir(id).path_join("snap-%d.bin" % int(all.pop_front().day)))


## Every session save of a world goes (the world was deleted, or another one takes its place).
func _drop_snaps(id: String) -> void:
	for f in DirAccess.get_files_at(_dir(id)):
		if f.ends_with(".bin") and (f.begins_with("snap-") or f.begins_with("later-") or f == "undo.bin"):
			DirAccess.remove_absolute(_dir(id).path_join(f))


## After a rewind, marks from days that haven't come yet belong to days that will be lived again: they are set aside
## ("later-"), and come back when the rewind is undone.
func _shelve(id: String, day: int, undone: bool) -> void:
	var dir := _dir(id)
	var ahead := _snaps(id).filter(func(x): return int(x.day) > day)
	for x: Dictionary in ahead:
		DirAccess.rename_absolute(dir.path_join("snap-%d.bin" % int(x.day)), dir.path_join("ahead-%d.bin" % int(x.day)))
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("later-"):
			if undone and int(f.trim_prefix("later-").trim_suffix(".bin")) <= day:
				DirAccess.rename_absolute(dir.path_join(f), dir.path_join(f.replace("later-", "snap-")))
			else:
				DirAccess.remove_absolute(dir.path_join(f))
	for x: Dictionary in ahead:
		DirAccess.rename_absolute(dir.path_join("ahead-%d.bin" % int(x.day)), dir.path_join("later-%d.bin" % int(x.day)))


## The GM's own settings (locks, the feel sliders, "dooms wait for me") are the GM's, not the world's: a rewind keeps
## them as they are now.
func _gm_settings(w: LifeWorld) -> Dictionary:
	return { "locks": w.s.get("canon", {}).get("locks", []).duplicate(true), "macros": w.s.get("macros", {}).duplicate(), "hold": LifeDooms.on(w),
		"played": w.s.get("played", {}).duplicate(true) }


func _keep_gm_settings(w: LifeWorld, kept: Dictionary) -> void:
	var cn := w.module("canon") as LifeCanon
	if cn != null and w.s.canon.get("locks", []) != kept.locks:
		# Someone locked who doesn't live yet in the older world: that lock can't be kept.
		w.s.canon.locks = kept.locks.filter(func(l): return w.s.agents.has(l.who) if l.has("who") else true)
	var pl := w.module("played") as LifePlayed
	if pl != null:
		for id: String in w.s.played.keys():
			if not kept.played.has(id):
				pl.release(id)
		for id: String in kept.played:
			if not pl.is_played(id):
				pl.play(id, str(kept.played[id].note))   # someone who doesn't live yet in the older world can't be
	var mc := w.module("macros") as LifeMacros
	if mc != null and w.s.macros != kept.macros:
		mc.set_values(kept.macros)
	if LifeDooms.on(w) != bool(kept.hold):
		LifeDooms.set_hold(w, bool(kept.hold))


## The first id where two tellings of the same list part ways (ids count up in both).
static func _first_other(a: Array, b: Array, keys: Array, next_a: int, next_b: int) -> int:
	var by_id := {}
	for e: Dictionary in b:
		by_id[int(e.get("id", -1))] = e
	for e: Dictionary in a:
		var o: Dictionary = by_id.get(int(e.get("id", -2)), {})
		if not o.is_empty() and keys.any(func(k): return o.get(k) != e.get(k)):
			return int(e.id)
	return mini(next_a, next_b)


func _snaps(id: String) -> Array:
	var out := []
	for f in DirAccess.get_files_at(_dir(id)):
		if f.begins_with("snap-") and f.ends_with(".bin"):
			out.append({ "day": int(f.trim_prefix("snap-").trim_suffix(".bin")) })
	out.sort_custom(func(a, b): return a.day < b.day)
	return out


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
## The text says names, not ids ("Old Fort", not "old_fort"); the id text stays in text_ids.
## For players (gm false) the keys that say why it happened or who was behind it stay here too.
const GM_KEYS := ["because", "hired_by", "group", "plot", "cause", "doom", "goal"]


func _public(e: Dictionary, w: LifeWorld = null, gm := true) -> Dictionary:
	var out := {}
	for k: String in e:
		if not k.begins_with("_") and (gm or not k in GM_KEYS):
			# The engine's stand-in marker never leaves, in any field (text, text_ids, tale...).
			out[k] = (e[k] as String).replace("PLACEHOLDER ", "").replace("PLACEHOLDER", "") if e[k] is String else e[k]
	if w != null and out.get("text") is String:
		out.text_ids = out.text
		out.text = _named(_names(w), out.text)
		if out.has("place"):
			out.place_name = _name_of(_names(w), str(out.place))
	return out


var _name_cache := {}   # LifeWorld instance id -> { id: name }

## Every id the world knows, with its name: data entries with a "name" (places, agents, factions, sites...) and the
## named people the sim made since. An id with no name reads as words: "old_fort" -> "Old Fort".
func _names(w: LifeWorld) -> Dictionary:
	var key := w.get_instance_id()
	var cached: Dictionary = _name_cache.get(key, {})
	if not cached.is_empty() and int(cached.get("@events", -1)) == int(w.s.next_event):
		return cached
	var out := {}
	for src: Dictionary in [w.data, w.s]:
		for k in src:
			var v = src[k]
			if v is Array:
				for one in v:
					if one is Dictionary and one.get("id") is String:
						_add_name(out, one.id, one.get("name"), NAMED_KINDS.has(k))
			elif v is Dictionary:
				for id in v:
					if id is String and v[id] is Dictionary:
						_add_name(out, id, v[id].get("name"), NAMED_KINDS.has(k))
	out["@events"] = int(w.s.next_event)
	_name_cache[key] = out
	return out


## Things that read as proper names even with no "name" given (a goods id like "iron" stays a plain word).
const NAMED_KINDS := ["places", "settlements", "factions", "agents", "sites", "lairs", "dungeons", "people", "houses", "realms", "draws"]

static func _add_name(out: Dictionary, id: String, name, proper: bool) -> void:
	if id == "" or id.begins_with("@"):
		return
	if name is String and name != "" and not name.begins_with("PLACEHOLDER"):
		out[id] = name
	elif proper and not out.has(id):
		out[id] = id.replace("_", " ").capitalize()


static func _name_of(names: Dictionary, id: String) -> String:
	return str(names.get(id, id.replace("_", " ")))


static var _word := RegEx.create_from_string("[A-Za-z0-9_]+")

static func _named(names: Dictionary, text: String) -> String:
	var out := ""
	var at := 0
	for m in _word.search_all(text):
		out += text.substr(at, m.get_start() - at)
		var t := m.get_string()
		out += str(names[t]) if names.has(t) else (t.replace("_", " ") if "_" in t else t)
		at = m.get_end()
	# The engine marks stand-in prose and names "PLACEHOLDER " (text still to be written): never show the marker.
	# A side called "the Republic" in a line that says "the %s" already, or at its start.
	out = (out + text.substr(at)).replace("PLACEHOLDER ", "").replace("the the ", "the ").replace("The the ", "The ")
	if out.begins_with("the "):
		out = "T" + out.substr(1)
	return _said(out)


## The engine writes some news as a note ("Orow Venwen: exterminated (Outlaws)", "Karand passes levy"): said the way
## people would say it. A feat the kit has no words for stays as it is.
const FEATS := { "exterminated": "%s drives the last of the %s from the land about", "cleared against odds": "%s clears a lair of the %s against the odds",
	"cleared great lair": "%s clears a great lair of the %s", "commander kill": "%s kills %s in battle", "warlord slain": "%s slays the warlord %s",
	"held the town": "%s holds the town against %s" }

static var _feat := RegEx.create_from_string("^(.+?): ([a-z ]+) \\((.*)\\)$")
static var _law := RegEx.create_from_string("^(.+?) (passes|repeals) (?!to |a |the )([a-z ]+)$")

## What lies on a town or a side for a while ("Karand: boom (pending)"), by its phase.
const PHASES := { "pending": "There are signs of %s in %s", "active": "%s comes to %s", "recovering": "%s is passing in %s", "over": "%s is over in %s" }
const STATES := { "boom": "good trade", "unrest": "open unrest" }
## Sides with a plural name ("The Outlaws takes ...").
const PLURAL := { "takes": "take", "storms": "storm", "marches": "march", "besieges": "besiege", "gains": "gain", "regains": "regain", "sends": "send", "likes": "like", "hates": "hate", "loses": "lose" }

static var _state := RegEx.create_from_string("^(.+): ([a-z_ ]+) \\((pending|active|recovering|over)\\)$")
static var _many := RegEx.create_from_string("^(The (?!House )[A-Z][\\w' -]*[^s\\W]s) (takes|storms|marches|besieges|gains|regains|sends|likes|hates|loses)\\b")
static var _lost := RegEx.create_from_string("^(\\d+) ([a-z ]+) of (.+) are left without a master$")

static func _said(text: String) -> String:
	var st := _state.search(text)
	if st != null:
		var who := st.get_string(1)
		var ph := st.get_string(3)
		if st.get_string(2).replace("_", " ") == "war weary":
			var pl := _many.search(who + " takes") != null
			var be := "are" if pl else "is"
			return "%s %s" % [who, { "pending": be + " tiring of war", "active": be + " tired of war", "recovering": be + " getting over the war", "over": ("have" if pl else "has") + " got over the war" }[ph]]
		var line: String = PHASES[ph] % [STATES.get(st.get_string(2), st.get_string(2).replace("_", " ")), who]
		return line.left(1).to_upper() + line.substr(1)
	var many := _many.search(text)
	if many != null:
		return many.get_string(1) + " " + PLURAL[many.get_string(2)] + text.substr(many.get_end())
	var lost := _lost.search(text)
	if lost != null:
		var c := lost.get_string(2)
		var one := lost.get_string(1) == "1"
		return "%s %s of %s %s left without a master" % [lost.get_string(1), c if one or c.ends_with("s") else c + "s", lost.get_string(3), "is" if one else "are"]
	var f := _feat.search(text)
	if f != null:
		var kind := f.get_string(2)
		if FEATS.has(kind) and f.get_string(3) != "":
			return FEATS[kind] % [f.get_string(1), f.get_string(3).trim_prefix("the ")]
		if kind.begins_with("won the "):
			return "%s %s" % [f.get_string(1), kind]
		return text
	var l := _law.search(text)
	if l != null:
		return "%s %s: %s" % [l.get_string(1), "passes a new law" if l.get_string(2) == "passes" else "repeals a law", l.get_string(3)]
	return text


func _kit_version() -> String:
	return str(LifeWorld.load_json("res://addons/auto_life_world_kit/kit.json").get("version", "0"))


func _engine() -> String:
	return str(LifeWorld.load_json("res://engine.json").get("commit", "")).substr(0, 7)


## The table's view for a rules layer (LifeTableView): GM requests, the sim's own numbers.
func _table(w: LifeWorld, method: String, op: String, query: Dictionary, body: Dictionary) -> Array:
	var nm := _names(w)
	var name_of := func(x): return _name_of(nm, str(x))
	match [method, op]:
		["GET", "threats"]:
			var place := str(query.get("place", ""))
			if place != "" and not _has_place(w, place):
				return [400, { "error": "no place '%s'" % place }]
			return [200, LifeTableView.threats(w, str(query.get("region", "")), place, name_of, clampf(float(query.get("days", 2)), 0.1, 30.0))]
		["GET", "route"]:
			var from := str(query.get("from", ""))
			var to := str(query.get("to", ""))
			if not _has_place(w, from) or not _has_place(w, to):
				return [400, { "error": "from and to must be places" }]
			var r := LifeTableView.route(w, from, to, name_of)
			return [404, { "error": "no way from '%s' to '%s'" % [from, to] }] if r.is_empty() else [200, r]
		["GET", "dungeon"]:
			var d := LifeTableView.dungeon(w, str(query.get("id", "")), name_of)
			return [404, { "error": "no dungeon '%s'" % query.get("id", "") }] if d.is_empty() else [200, d]
		["GET", "people"]:
			return [200, { "people": LifeTableView.people(w, str(query.get("place", "")), str(query.get("side", "")), name_of) }]
		["GET", "standing"]:
			return [200, { "about": str(query.get("about", "party:main")), "sides": LifeTableView.standing(w, str(query.get("about", "party:main")), name_of) }]
		["POST", "take"]:
			var t := LifeTableView.take(w, str(body.get("place", "")), str(body.get("good", "")), float(body.get("qty", 0)))
			return [400, { "error": "a market place and one of its goods are needed" }] if t.is_empty() else [200, t]
	return [404, { "error": "no such request" }]
