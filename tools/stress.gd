extends SceneTree
## A long stress run of a table world with a busy GM and an Architect that acts alone: every few days random Director
## acts (good and bad ones), goals, beats, fronts, plots' dooms, locks, deeds, sways, previews, undos with a reason and
## a rewind now and then, through the sidecar's own routes. After every act its effect is checked, after every undo that
## it is back, and every day that the world holds together. Prints problems (grouped) and a line of numbers per 60 days.
## Not part of test.sh (minutes, not seconds).
##   WORLD=continent DAYS=720 SEED=1 EVERY=3 godot --headless --path . -s tools/stress.gd

var sv: LifeService
var w: LifeWorld
var r := RandomNumberGenerator.new()
var id := "stress"
var problems := {}      # kind -> [count, first example]
var counts := {}
var acts_ok := {}
var acts_no := {}
var undos := {}
var dead := {}
var locked := {}
var logged := []        # log ids that may be undone
var stutters := {}      # kind -> how often the same line came a fourth time in a fortnight
var text_days := {}
var big := 0
var n_events := 0
var check_from := 0


func env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d


func bad(kind: String, what: String) -> void:
	if not problems.has(kind):
		problems[kind] = [0, []]
	problems[kind][0] += 1
	if problems[kind][1].size() < 4:
		problems[kind][1].append("day %d: %s" % [w.day(), what])


func call_(m: String, op: String, q := {}, b := {}) -> Array:
	var out := sv.handle(m, "/w/%s/%s" % [id, op], q, b)
	w = sv.worlds[id]
	if not out[0] in [200, 400, 404, 409]:
		bad("status", "%s %s gave %s" % [m, op, out[0]])
	return out


func pick(a: Array) -> Variant:
	return a[r.randi() % a.size()] if not a.is_empty() else ""


func people() -> Array:
	return w.s.agents.keys().filter(func(x): return w.agents.alive(x) and w.s.agents[x].get("role", "") != "child")


func sides() -> Array:
	return w.s.factions.keys().filter(func(f): return w.faction_alive(f))


func random_act() -> Array:
	var p := people()
	var k := str(pick(LifeDirector.ACTS))
	if k == "death" and r.randf() < 0.5:
		k = "thought"
	var a := {}
	match k:
		"death": a = { "agent": pick(p), "why": "a fever" } if r.randf() < 0.5 else { "agent": pick(p), "by": pick(p) }
		"assassinate": a = { "target": pick(p), "hired_by": pick(p) }
		"marry": a = { "a": pick(p), "b": pick(p) }
		"move": a = { "agent": pick(p), "to": pick(w.map.places.keys()) }
		"join": a = { "agent": pick(p), "faction": pick(sides()) }
		"owner": a = { "place": pick(w.s.settlements.keys()), "faction": pick(sides()) }
		"war", "peace": a = { "a": pick(sides()), "b": pick(sides()) }
		"aggression": a = { "faction": pick(sides()), "value": r.randf() }
		"set_lord":
			var f = pick(sides())
			var own := p.filter(func(x): return w.s.agents[x].faction == f)
			a = { "faction": f, "agent": pick(own if not own.is_empty() else p) }
		"unrest": a = { "place": pick(w.s.settlements.keys()), "value": r.randf() }
		"thought": a = { "of": pick(p), "about": pick(p), "value": r.randi_range(-100, 100), "why": "a slight" }
		"memory": a = { "agent": pick(p), "text": "saw a light on the hill" }
		"mood": a = { "agent": pick(p), "value": 0.5 }
		"money": a = { "agent": pick(p), "coins": r.randi_range(-500, 500) } if r.randf() < 0.5 else { "place": pick(w.s.settlements.keys()), "coins": r.randi_range(-500, 500) }
		"trait": a = { "agent": pick(p), "trait": pick(["greed", "bravery", "loyalty", "honor", "ambition"]), "value": r.randf() }
		"role": a = { "agent": pick(p), "role": pick(["merchant", "mercenary", "priest"]) }
		"add_person": a = { "id": "new_%d" % r.randi(), "name": "Newcomer %d" % (r.randi() % 999), "role": "adventurer", "faction": pick(sides()), "home": pick(w.s.settlements.keys()) }
	return [k, a]


## What an act changes, read straight from the world.
func fact(k: String, a: Dictionary) -> Variant:
	match k:
		"death": return w.agents.alive(str(a.agent))
		"marry": return [str(w.s.agents.get(a.a, {}).get("spouse", "")), str(w.s.agents.get(a.b, {}).get("spouse", ""))]
		"join": return str(w.s.agents.get(a.agent, {}).get("faction", ""))
		"owner": return w.factions.owner_of(str(a.place))
		"war", "peace": return w.factions.enemies_of(str(a.a)).has(str(a.b))
		"aggression": return float(w.s.factions[a.faction].get("aggression", 0.5)) if w.s.factions.has(a.faction) else 0.0
		"set_lord": return w.agents.lord_of(str(a.faction))
		"unrest": return snappedf(float(w.s.settlements[a.place].get("unrest", 0.0)), 0.0001)
		"trait": return float(w.s.agents[a.agent].traits.get(a.trait, 0.5)) if w.s.agents.has(a.agent) else 0.0
		"role": return str(w.s.agents[a.agent].role) if w.s.agents.has(a.agent) else ""
	return null


func do_act() -> void:
	var ka := random_act()
	var k: String = ka[0]
	var a: Dictionary = ka[1]
	var by: String = pick(["gm", "architect", "architect", "minerva"])
	var was: Variant = fact(k, a)
	if r.randf() < 0.15:
		var b0 := w.to_bytes()
		call_("POST", "preview/act", {}, { "kind": k, "args": a.duplicate() })
		if w.to_bytes() != b0:
			bad("preview changed the world", k)
	var out := call_("POST", "director/act", {}, { "kind": k, "args": a.duplicate(), "why": "stress", "by": by, "secret": r.randf() < 0.2 })
	if out[0] != 200:
		acts_no[k] = int(acts_no.get(k, 0)) + 1
		if was != null and k != "money" and fact(k, a) != was:
			bad("a refused act changed something", "%s %s: %s" % [k, a, out[1]])
		return
	acts_ok[k] = int(acts_ok.get(k, 0)) + 1
	var now: Variant = fact(k, a)
	var ok := true
	match k:
		"death": ok = now == false
		"marry": ok = now[0] == a.b and now[1] == a.a
		"join": ok = now == a.faction
		"owner": ok = now == a.faction
		"war": ok = now == true
		"peace": ok = now == false
		"set_lord": ok = now == a.agent
		"role": ok = now == a.role
	if not ok:
		bad("an act said ok and did nothing: " + k, "%s -> %s" % [a, now])
	if r.randf() < 0.35:
		var u := call_("POST", "director/undo", {}, { "id": out[1].log_id, "why": "it was a dream" })
		var key := k + (" ok" if u[0] == 200 else " no")
		undos[key] = int(undos.get(key, 0)) + 1
		if u[0] == 200 and was != null and fact(k, a) != was:
			bad("an undo at once did not bring it back: " + k, "%s was %s is %s" % [a, was, fact(k, a)])
		if u[0] != 200 and not k in ["memory", "mood"]:
			bad("an undo at once was refused: " + k, str(u[1]))
	else:
		logged.append([int(out[1].log_id), k, a])


func gm_step() -> void:
	var x := r.randf()
	if x < 0.55:
		do_act()
	elif x < 0.65 and not logged.is_empty():
		var l: Array = logged.pop_at(r.randi() % logged.size())
		var u := call_("POST", "director/undo", {}, { "id": l[0], "why": "the GM thought better of it" })
		var key := "late " + str(l[1]) + (" ok" if u[0] == 200 else " no")
		undos[key] = int(undos.get(key, 0)) + 1
	elif x < 0.73:
		var k: String = pick(LifeDirector.GOALS)
		var t: Variant = pick(w.map.places.keys()) if k == "go" else (pick(sides()) if k == "join" else pick(people()))
		call_("POST", "director/goal", {}, { "agent": pick(people()), "kind": k, "target": t, "why": "stress", "by": "architect" })
	elif x < 0.78:
		call_("POST", "director/beat", {}, { "text": "a stranger comes to the gate", "place": pick(w.s.settlements.keys()), "in_days": r.randi_range(1, 30), "roles": { "stranger": pick(people()) }, "do": [] })
	elif x < 0.84:
		var fr: Array = call_("GET", "fronts")[1].get("fronts", [])
		if not fr.is_empty():
			call_("POST", "front", {}, { "id": pick(fr).id, "by": "architect" })
	elif x < 0.88:
		call_("POST", "standing/deed", {}, { "target": pick(sides()), "size": pick(["minor", "major"]), "good": r.randf() < 0.5, "why": "stress", "crime": r.randf() < 0.3 })
	elif x < 0.92:
		call_("POST", "sway", {}, { "of": pick(people()), "approach": pick(["persuade", "bribe", "threaten", "deceive"]), "margin": r.randi_range(-10, 10), "coins": 50, "why": "stress" })
	elif x < 0.95:
		if locked.size() < 4:
			var p: String = pick(people())
			if call_("POST", "lock", {}, { "who": p, "text": "stress" })[0] == 200:
				locked[p] = true
		else:
			var p2: String = pick(locked.keys())
			call_("POST", "unlock", {}, { "id": p2 })
			locked.erase(p2)
	elif x < 0.97:
		call_("POST", "dooms", {}, { "hold": r.randf() < 0.5 })
		for d in call_("GET", "dooms")[1].get("waiting", []):
			call_("POST", "doom", {}, { "id": d.id, "go": r.randf() < 0.5 })
	elif x < 0.985:
		call_("POST", "session", {}, { "note": "stress" })
	else:
		var sn: Array = call_("GET", "snapshots")[1].get("snapshots", [])
		if not sn.is_empty() and w.day() - int(sn[-1].day) < 40:
			if call_("POST", "rewind", {}, { "day": sn[-1].day })[0] == 200:
				counts["rewinds"] = int(counts.get("rewinds", 0)) + 1
				logged = logged.filter(func(l): return l[0] < int(w.s.director.log_seq))
				dead.clear()
				text_days.clear()
				locked.clear()
				for l in call_("GET", "locks")[1].get("locks", []):
					if str(l.get("who", "")) != "":
						locked[str(l.who)] = true


func _nan(v: Variant, at: String) -> String:
	if v is float:
		return at if is_nan(v) or is_inf(v) else ""
	if v is Dictionary:
		for k in v:
			var x := _nan(v[k], at + "." + str(k))
			if x != "":
				return x
	elif v is Array:
		for i in v.size():
			var x := _nan(v[i], at + "[%d]" % i)
			if x != "":
				return x
	return ""


func daily_checks() -> void:
	for a: Dictionary in w.s.agents.values():
		if a.state == "dead":
			dead[a.id] = true
		elif dead.has(a.id):
			dead.erase(a.id)
			if not w.s.director.log.any(func(l): return int(l.day) >= w.day() - 1 and l.kind == "undo"):
				bad("the dead came back", a.id)
		if a.state == "dead":
			continue
		var sp := str(a.get("spouse", ""))
		if sp != "" and w.s.agents.has(sp) and w.agents.alive(sp) and str(w.s.agents[sp].get("spouse", "")) != a.id:
			bad("a one-sided marriage", "%s thinks they are wed to %s (who is wed to '%s')" % [a.id, sp, w.s.agents[sp].get("spouse", "")])
		if not w.s.factions.has(str(a.faction)) and str(a.faction) != "free":
			bad("someone serves a side that is not there", "%s -> %s" % [a.id, a.faction])
		if str(a.get("at", "")) != "" and not w.map.places.has(str(a.at)):
			bad("someone is nowhere", "%s at %s" % [a.id, a.at])
	for p: String in locked:
		if not w.agents.alive(p) and w.s.agents.get(p, {}).get("state", "") == "dead":
			bad("a locked person died", p)
	for f: String in w.s.factions:
		var towns: Array = w.factions.settlements_of(f)
		if not w.faction_alive(f) and not towns.is_empty():
			bad("a fallen side holds towns", "%s holds %s" % [f, towns.slice(0, 3)])
		var l: String = w.agents.lord_of(f)
		if l != "" and str(w.s.agents[l].faction) != f:
			bad("a lord serves another side", "%s leads %s and serves %s" % [l, f, w.s.agents[l].faction])
		if w.faction_alive(f) and w.factions.kind(f) == "kingdom" and l == "":
			bad("a side with no lord", f)
		if w.faction_alive(f):
			for e in w.factions.enemies_of(f):
				if not w.faction_alive(e):
					bad("a war with a fallen side", "%s and %s" % [f, e])
	for p in w.s.get("conspiracies", {}).get("plots", {}).values():
		if p.get("state", "") == "active" and not w.agents.alive(str(p.leader)):
			bad("an active plot led by the dead", str(p.leader))
	for g in w.s.get("causes", {}).get("groups", {}).values():
		if g.state == "active" and not w.agents.alive(str(g.leader)):
			bad("an active group led by the dead", str(g.leader))


func on_event(e: Dictionary) -> void:
	n_events += 1
	counts[e.kind] = int(counts.get(e.kind, 0)) + 1
	if float(e.get("salience", 0.0)) >= 0.35:
		big += 1
	var ag := str(e.get("agent", ""))
	if dead.has(ag) and not w.agents.alive(ag) and not e.kind in ["death", "revived", "funeral"]:
		bad("the dead in the news: " + e.kind, "%s (%s)" % [e.text, ag])
	# The same sentence four times in a fortnight is a stutter.
	var t := "%s|%s" % [e.text, e.place]
	var seen: Array = text_days.get(t, []).filter(func(d): return w.day() - int(d) <= 14)
	seen.append(w.day())
	text_days[t] = seen
	if seen.size() >= 4:
		stutters[e.kind] = int(stutters.get(e.kind, 0)) + 1


## The world again from its data, in the service so it can be let go after.
func _copy() -> LifeWorld:
	sv._forget("copy")
	sv.worlds["copy"] = sv._make(bytes_to_var(FileAccess.get_file_as_bytes(sv._dir(id).path_join("world.bin"))))
	return sv.worlds["copy"]


func _init() -> void:
	var days := int(env("DAYS", "360"))
	var seed := int(env("SEED", "1"))
	var every := int(env("EVERY", "3"))
	r.seed = seed * 7919
	sv = LifeService.new(OS.get_user_data_dir().path_join("stress-%d-%d" % [seed, Time.get_ticks_usec()]))
	var body := { "world": env("WORLD", "continent"), "seed": seed }
	if env("DATA", "") != "":
		body = { "data": LifeWorld.load_json(env("DATA", "")), "seed": seed }
	print("create ", sv.handle("POST", "/w/stress/create", {}, body)[0])
	w = sv.worlds[id]
	if env("VALUES", "") != "":
		call_("POST", "macros", {}, { "values": JSON.parse_string(env("VALUES", "")) })
	w.event_added.connect(on_event)
	var t0 := Time.get_ticks_msec()
	var slowest := 0
	var life_ms := 0
	print("day  ms/day slowest  KB   events big  alive  sides wars towns_top groups plots goals")
	for i in days:
		var t := Time.get_ticks_msec()
		w.advance_days(1)
		var dt := Time.get_ticks_msec() - t
		life_ms += dt
		slowest = maxi(slowest, dt)
		daily_checks()
		if every > 0 and i % every == 0:
			for n in r.randi_range(1, 3):
				gm_step()
		if i % 60 == 59:
			var nn := _nan(w.s, "s")
			if nn != "":
				bad("not a number", nn)
			# A reload lives the next days the same.
			var tw := _copy()
			tw.from_bytes(w.to_bytes())
			if tw.to_bytes() != w.to_bytes():
				bad("a reload changed the save", "")
			else:
				var tw2 := _copy()
				var b0 := w.to_bytes()
				tw2.from_bytes(b0)
				w.advance_days(2)
				tw2.advance_days(2)
				if tw2.to_bytes() != w.to_bytes():
					var diff := []
					for k in w.s:
						if var_to_bytes(w.s[k]) != var_to_bytes(tw2.s.get(k)):
							diff.append(k)
					bad("a reloaded world went another way", str(diff))
			var top := {}
			for p: String in w.s.settlements:
				var o: String = w.factions.owner_of(p)
				top[o] = int(top.get(o, 0)) + 1
			var mx := 0
			for o in top:
				mx = maxi(mx, top[o])
			var wars := 0
			for f in sides():
				wars += w.factions.enemies_of(f).size()
			print("%4d %6d %7d %5d %6d %4d %6d %5d %4d %4d/%d %5d %5d %5d" % [w.day(), life_ms / 60, slowest, w.to_bytes().size() / 1024, n_events, big, people().size(), sides().size(), wars / 2, mx, w.s.settlements.size(),
				w.s.causes.groups.values().filter(func(g): return g.state == "active").size(), w.s.conspiracies.plots.values().filter(func(p): return p.get("state", "") == "active").size(), w.s.director.goals.values().filter(func(g): return g.state == "going").size()])
			life_ms = 0
			slowest = 0
			n_events = 0
			big = 0
	print("took %.1f s; acts ok %s; refused %s" % [(Time.get_ticks_msec() - t0) / 1000.0, acts_ok, acts_no])
	print("undos %s" % undos)
	var ks := counts.keys()
	ks.sort_custom(func(x, y): return counts[x] > counts[y])
	print("kinds: ", ", ".join(ks.slice(0, 40).map(func(k): return "%s %d" % [k, counts[k]])))
	var sizes := w.s.keys()
	sizes.sort_custom(func(x, y): return var_to_bytes(w.s[x]).size() > var_to_bytes(w.s[y]).size())
	print("biggest: ", ", ".join(sizes.slice(0, 12).map(func(k): return "%s %dK" % [k, var_to_bytes(w.s[k]).size() / 1024])))
	print("same line 4+ times in a fortnight: ", stutters)
	print("PROBLEMS ", problems.size())
	for k in problems:
		print("  [%d] %s" % [problems[k][0], k])
		for x in problems[k][1]:
			print("        ", str(x).substr(0, 300))
	quit(0)
