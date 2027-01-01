extends SceneTree
## A long run of the big random continent through the sidecar, checked every day (research report "Auto Life for the
## Game Master", rec. 1: golden seeds, same-seed runs, world checks, text checks, alarms). Run: bash test.sh tests/test_soak.gd
##
##   same seed, same world   two worlds from the same data and seed are byte for byte the same after 30 days
##   golden seed             the day-30 fingerprint matches tests/data/golden.json (GOLDEN_UPDATE=1 writes it again,
##                           only when a change to the rules is meant to change the world)
##   world checks            every day: no one dead comes back, every plot and group member is a real person, plot
##                           progress and exposure stay in 0..1, money is a number, every event's place is real
##   text checks             nothing the sidecar sends a GM or a player holds engine stand-ins or template marks
##   alarms                  the world doesn't go quiet, one side doesn't take every town, causes don't end the day
##                           they start, and the GM's news (what matters) stays readable per day

var failed := 0
var passed := 0
var DAYS := int(OS.get_environment("DAYS")) if OS.get_environment("DAYS") != "" else 60
const BAD_TEXT := ["PLACEHOLDER", "%s", "%d", "{", "}", "<null>", "Nil", "<Object"]


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("ok: ", what)
	else:
		failed += 1
		print("FAIL: ", what)


func _fingerprint(w: LifeWorld) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(w.to_bytes())
	return h.finish().hex_encode().substr(0, 16)


## Every string inside a sidecar answer, with where it was.
func _strings(v: Variant, at: String, out: Array) -> void:
	if v is String:
		out.append([at, v])
	elif v is Dictionary:
		for k in v:
			_strings(v[k], at + "." + str(k), out)
	elif v is Array:
		for i in v.size():
			_strings(v[i], at + "[%d]" % i, out)


func _bad_texts(sv: LifeService, id: String, who: String) -> Array:
	var answers := {}
	answers["events"] = sv.handle("GET", "/w/%s/events" % id, { "who": who, "limit": "2000" }, {})[1]
	if who == "gm":
		for r in ["places", "realms", "plots", "causes", "director", "dungeons", "hooks", "clocks", "since", "fronts", "pacts", "magic", "standing", "snapshots"]:
			answers[r] = sv.handle("GET", "/w/%s/%s" % [id, r], { "who": "gm" }, {})[1]
		# The GM's tools for a town: its rumour table, "Meanwhile..." and the prep sheet.
		var w: LifeWorld = sv.worlds[id]
		var towns: Array = w.s.settlements.keys()
		for t in towns.slice(0, 5):
			answers["rumours_" + t] = sv.handle("GET", "/w/%s/rumours" % id, { "place": t, "die": "8" }, {})[1]
		if not towns.is_empty():
			answers["meanwhile"] = sv.handle("GET", "/w/%s/meanwhile" % id, { "who": "main", "place": towns[0] }, {})[1]
			answers["prep"] = sv.handle("GET", "/w/%s/prep" % id, { "place": towns[0] }, {})[1]
	var all := []
	_strings(answers, who, all)
	var bad := []
	for s in all:
		for b in BAD_TEXT:
			if b in str(s[1]):
				bad.append("%s: %s" % [s[0], str(s[1]).substr(0, 120)])
				break
	return bad


func _init() -> void:
	var root := OS.get_user_data_dir().path_join("test-soak-%d" % Time.get_ticks_usec())
	var sv := LifeService.new(root.path_join("a"))
	var t0 := Time.get_ticks_msec()
	# SEED=n soaks another seed (the golden check below is for seed 7 only); for a sweep of seeds:
	#   for s in $(seq 1 20); do SEED=$s godot --headless --path . -s tests/test_soak.gd; done
	var seed := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 7
	check(sv.handle("POST", "/w/soak/create", {}, { "world": "continent", "seed": seed })[0] == 200, "the continent is made (seed %d)" % seed)
	var w: LifeWorld = sv.worlds["soak"]
	sv.handle("POST", "/w/soak/session", {}, { "note": "soak" })
	var kinds := {}
	var per_day := {}
	var headlines := {}
	w.event_added.connect(func(e):
		kinds[e.kind] = int(kinds.get(e.kind, 0)) + 1
		per_day[w.day()] = int(per_day.get(w.day(), 0)) + 1
		if float(e.get("salience", 0.0)) >= 0.35:
			headlines[w.day()] = int(headlines.get(w.day(), 0)) + 1)
	var dead := {}
	var problems := []
	var places: Dictionary = w.map.places
	var locked := ""
	for day in DAYS:
		w.advance_days(1)
		if day % 10 == 9:
			# The GM at the table: a deed (a crime every other time), a portent, a session mark.
			var sides: Array = w.s.factions.keys().filter(func(f): return w.faction_alive(f) and w.factions.kind(f) == "kingdom")
			if not sides.is_empty():
				sv.handle("POST", "/w/soak/standing/deed", {}, { "target": sides[day % sides.size()], "size": "major", "good": day % 20 != 9, "why": "soak", "crime": day % 20 == 9 })
			var fr: Array = sv.handle("GET", "/w/soak/fronts", {}, {})[1].get("fronts", [])
			if not fr.is_empty() and fr[0].kind != "war":
				sv.handle("POST", "/w/soak/front", {}, { "id": fr[0].id })
			sv.handle("POST", "/w/soak/session", {}, { "note": "soak %d" % day })
		if day % 30 == 19:
			# Dooms wait for the GM, and the GM locks a famous person for a while.
			sv.handle("POST", "/w/soak/dooms", {}, { "hold": true })
			var best := ""
			for a: Dictionary in w.s.agents.values():
				if w.agents.alive(a.id) and str(a.get("name", "")) != "" and (best == "" or float(a.get("fame", 0)) > float(w.s.agents[best].get("fame", 0))):
					best = a.id
			if best != "":
				sv.handle("POST", "/w/soak/lock", {}, { "who": best, "text": "soak" })
				locked = best
		if day % 30 == 29:
			var dv: Dictionary = sv.handle("GET", "/w/soak/dooms", {}, {})[1]
			for i in dv.waiting.size():
				sv.handle("POST", "/w/soak/doom", {}, { "id": dv.waiting[i].id, "go": i % 2 == 0 })
			if day % 60 == 59:
				sv.handle("POST", "/w/soak/dooms", {}, { "hold": false })
			if locked != "":
				sv.handle("POST", "/w/soak/unlock", {}, { "id": locked })
				locked = ""
		if locked != "" and not w.agents.alive(locked):
			problems.append("day %d: %s was locked and died" % [w.day(), locked])
			locked = ""
		for a: Dictionary in w.s.agents.values():
			if a.get("state", "") == "dead":
				dead[a.id] = true
			elif dead.has(a.id):
				problems.append("day %d: %s was dead and is %s" % [w.day(), a.id, a.get("state", "")])
		for pid: String in w.s.get("conspiracies", {}).get("plots", {}):
			var p: Dictionary = w.s.conspiracies.plots[pid]
			if not w.s.agents.has(p.leader):
				problems.append("day %d: plot %s has no real leader %s" % [w.day(), pid, p.leader])
			for m in p.members:
				if not w.s.agents.has(str(m.id)):
					problems.append("day %d: plot %s member %s is no one" % [w.day(), pid, m.id])
			if float(p.progress) < 0.0 or float(p.progress) > 1.0001 or float(p.exposure) < 0.0 or float(p.exposure) > 1.0001:
				problems.append("day %d: plot %s progress %s exposure %s" % [w.day(), pid, p.progress, p.exposure])
		for gid: String in w.s.get("causes", {}).get("groups", {}):
			var g: Dictionary = w.s.causes.groups[gid]
			for m in [g.leader] + g.members:
				if not w.s.agents.has(str(m)):
					problems.append("day %d: group %s member %s is no one" % [w.day(), gid, m])
		for f: String in w.s.get("money", {}):
			var v = w.s.money[f]
			if not (v is int or v is float) or is_nan(float(v)) or is_inf(float(v)):
				problems.append("day %d: %s money is %s" % [w.day(), f, v])
	for e: Dictionary in w.s.events:
		if str(e.place) != "" and not places.has(str(e.place)):
			problems.append("event %d (%s) at unknown place %s" % [e.id, e.kind, e.place])
	var ms := Time.get_ticks_msec() - t0
	for p in problems.slice(0, 10):
		print("  ", p)
	check(problems.is_empty(), "the world holds together for %d days (%d problems)" % [DAYS, problems.size()])
	check(ms < DAYS * 1000, "%d days of the continent in %.1f s (budget %d s)" % [DAYS, ms / 1000.0, DAYS])

	# Text checks, for the GM and for a party.
	for who in ["gm", "main"]:
		var bad := _bad_texts(sv, "soak", who)
		for b in bad.slice(0, 5):
			print("  ", b)
		check(bad.is_empty(), "no stand-ins or template marks in what the %s is sent (%d found)" % [who, bad.size()])

	# Alarms.
	var quiet_weeks := 0
	for wk in DAYS / 7:
		var n := 0
		for d in range(wk * 7 + 1, wk * 7 + 8):
			n += int(per_day.get(d, 0))
		if n == 0:
			quiet_weeks += 1
	check(quiet_weeks == 0, "no week goes by with nothing happening (%d quiet weeks)" % quiet_weeks)
	var towns := 0
	var by_side := {}
	for pl: String in places:
		var o := w.place_owner(pl)
		if o != "" and w.map.kind_of(pl) in ["town", "city", "village", "castle"]:
			towns += 1
			by_side[o] = int(by_side.get(o, 0)) + 1
	var top := 0
	for f in by_side:
		top = maxi(top, by_side[f])
	check(towns > 0 and top < towns * 0.9, "no side holds 90%% of the towns (%d of %d)" % [top, towns])
	var ended := 0
	var instant := 0
	for gid: String in w.s.get("causes", {}).get("groups", {}):
		var g: Dictionary = w.s.causes.groups[gid]
		if g.state != "active":
			ended += 1
			if int(g.get("ended", g.formed)) - int(g.formed) <= 2:
				instant += 1
	check(ended == 0 or instant <= ended * 0.2, "groups don't end the day they start (%d of %d ended within 2 days)" % [instant, ended])
	var hl := []
	for d in range(1, DAYS + 1):
		hl.append(int(headlines.get(d, 0)))
	hl.sort()
	var median: int = hl[hl.size() / 2]
	check(median <= 25, "the GM's news that matters stays readable: median %d a day, most %d (budget 25)" % [median, hl[-1]])
	var common := kinds.keys()
	common.sort_custom(func(a, b): return kinds[a] > kinds[b])
	print("  %d kinds of happening; most common: %s" % [kinds.size(), ", ".join(common.slice(0, 6).map(func(k): return "%s %d" % [k, kinds[k]]))])

	if seed != 7:
		print("test_soak: %d passed, %d failed" % [passed, failed])
		quit(1 if failed > 0 else 0)
		return
	# Same seed, same world; and the golden fingerprint.
	var sv2 := LifeService.new(root.path_join("b"))
	sv2.handle("POST", "/w/soak/create", {}, { "world": "continent", "seed": 7 })
	var w2: LifeWorld = sv2.worlds["soak"]
	var w3 := LifeService.new(root.path_join("c"))
	w3.handle("POST", "/w/soak/create", {}, { "world": "continent", "seed": 7 })
	w2.advance_days(30)
	(w3.worlds["soak"] as LifeWorld).advance_days(30)
	var fp := _fingerprint(w2)
	check(fp == _fingerprint(w3.worlds["soak"]), "two worlds from the same seed match after 30 days")
	var gf := "res://tests/data/golden.json"
	var golden: Dictionary = {}
	if FileAccess.file_exists(gf):
		golden = JSON.parse_string(FileAccess.get_file_as_string(gf))
	if OS.get_environment("GOLDEN_UPDATE") == "1" or not golden.has("continent_7_day30"):
		golden["continent_7_day30"] = fp
		var f := FileAccess.open(ProjectSettings.globalize_path(gf), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(golden, "\t") + "\n")
		print("  golden fingerprint written: ", fp)
	else:
		check(golden.continent_7_day30 == fp, "the day-30 fingerprint is the golden one (%s, golden %s): if a rule change meant this, run with GOLDEN_UPDATE=1" % [fp, golden.continent_7_day30])
	print("test_soak: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
