extends SceneTree
## Groups taking land and becoming realms (LifeCauses step 5) through the sidecar, on the small vale.
## Run: bash test.sh tests/test_land.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _rise(sv: LifeService, id: String, w: LifeWorld) -> Array:
	sv.handle("POST", "/w/%s/causes/add" % id, {}, { "id": "free", "want": "rebel", "against": "crown", "draws": { "roles": ["merchant", "adventurer", "mercenary", "smith", "farmer"], "traits": { "greed": 0.5, "ambition": 0.5 } }, "min_members": 2 })
	var gs := []
	for week in 10:
		for place: String in w.s.settlements:
			if w.factions.owner_of(place) == "crown":
				sv.handle("POST", "/w/%s/causes/spark" % id, {}, { "cause": "free", "place": place, "heat": 16 })
		sv.handle("POST", "/w/%s/advance" % id, {}, { "days": 7 })
		gs = sv.handle("GET", "/w/%s/causes" % id, {}, {})[1].groups.filter(func(g): return g.cause == "free")
		if not gs.is_empty():
			break
	return gs


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-land-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/l1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["l1"]
	var gs := _rise(sv, "l1", w)
	check(not gs.is_empty(), "a rebel group forms")
	if gs.is_empty():
		print("test_land: %d passed, %d failed" % [passed, failed])
		quit(1)
		return
	var gid: String = gs[0].id
	var g: Dictionary = w.s.causes.groups[gid]
	var town: String = g.home
	# Make the town weak enough that the group can demand it (few guards, its side's army away).
	var full := (w.module("causes") as LifeCauses).land_odds(gid)
	check(float(full.relief) > 0.0, "the town's side can send help: %s" % [full])
	w.s.settlements[town].guards = 2.0
	var owner := w.factions.owner_of(town)
	w.s.factions[owner].pool = 10.0
	var cz := w.module("causes") as LifeCauses
	check(cz.land_odds(gid).ratio >= 0.8, "the group is strong against its town: %s" % [cz.land_odds(gid)])
	var demanded := false
	var realm := ""
	for week in 6:
		sv.handle("POST", "/w/l1/advance", {}, { "days": 7 })
		w.s.settlements[town].guards = minf(float(w.s.settlements[town].guards), 2.0)
		if w.s.factions.has(owner):
			w.s.factions[owner].pool = minf(float(w.s.factions[owner].pool), 10.0)
		if g.has("ultimatum") and not demanded:
			demanded = true
			var cl: Array = sv.handle("GET", "/w/l1/clocks", { "who": "main" }, {})[1].clocks
			check(cl.any(func(c): return c.kind == "uprising"), "the demand is an open clock everyone can see: %s" % [cl])
			check(w.s.events.any(func(e): return e.kind == "group_demands" and (e.get("vis", ["all"]) as Array).has("all") == false or e.kind == "group_demands"), "and news")
		if g.state != "active":
			realm = str(g.get("realm", ""))
			break
	check(demanded, "the group demands its town")
	check(g.state != "active", "the demand runs out: won or crushed (%s: %s)" % [g.state, g.note])
	print("  ", g.state, ": ", g.note)
	if g.state == "won":
		check(realm != "" and w.factions.owner_of(town) == realm, "the town goes over to a new realm")
		check(w.agents.lord_of(realm) == g.leader, "the group's leader is its lord")
		check(w.factions.enemies_of(realm).has(owner), "at war with the old side")
		check(w.agents.of_faction(realm).size() >= 2, "its members are its people")
		var rl: Dictionary = sv.handle("GET", "/w/l1/realms", {}, {})[1]
		check(rl.sides.any(func(x): return x.id == realm and x.name.begins_with("Free ")), "it shows in the world at a glance, named: %s" % [rl.sides.filter(func(x): return x.id == realm)])
		sv.handle("POST", "/w/l1/advance", {}, { "days": 30 })
		check(w.s.factions.has(realm), "the new realm lives on")
	else:
		check(g.state == "lost" and w.factions.owner_of(town) == owner, "crushed: the town stays")
	# Forced: take_land works on its own, and the world's rules can forbid it.
	var sv2 := LifeService.new(OS.get_user_data_dir().path_join("test-land2-%d" % Time.get_ticks_usec()))
	sv2.handle("POST", "/w/l2/create", {}, { "world": "vale", "seed": 3 })
	var w2: LifeWorld = sv2.worlds["l2"]
	var gs2 := _rise(sv2, "l2", w2)
	if not gs2.is_empty():
		var cz2 := w2.module("causes") as LifeCauses
		w2.add_gate(func(action, ctx): return action != "found")
		check(cz2.take_land(gs2[0].id) == "", "a world rule against founding stops it")
	# Off.
	var d := LifeWorld.load_json("res://tests/data/fantasy_vale.json")
	d.causes = []
	d.causes_rules = { "land": false }
	var w3 := LifeWorld.new(d)
	LifeKit.attach(w3)
	check((w3.module("causes") as LifeCauses)._land_rules().is_empty(), "causes_rules land: false turns it off")
	# Dooms wait for the GM: the same rising stops at the brink until the GM lets it go.
	sv.handle("POST", "/w/l4/create", {}, { "world": "vale", "seed": 3 })
	var w4: LifeWorld = sv.worlds["l4"]
	sv.handle("POST", "/w/l4/dooms", {}, { "hold": true })
	var gs4 := _rise(sv, "l4", w4)
	if not gs4.is_empty():
		var g4: Dictionary = w4.s.causes.groups[gs4[0].id]
		var t4: String = g4.home
		var o4 := w4.factions.owner_of(t4)
		# Kept weak (another side may storm it first: then the card must go).
		for day in 42:
			w4.s.settlements[t4].guards = 2.0
			w4.s.factions[o4].pool = 10.0
			sv.handle("POST", "/w/l4/advance", {}, { "days": 1 })
			if w4.s.get("dooms", {}).get("waiting", {}).has("group:" + gs4[0].id):
				break
		var dv: Dictionary = sv.handle("GET", "/w/l4/dooms", {}, {})[1]
		check(g4.state == "active" and dv.waiting.any(func(x): return x.id == "group:" + gs4[0].id), "the rising waits for the GM at the brink: %s %s" % [g4.state, dv])
		sv.handle("POST", "/w/l4/doom", {}, { "id": "group:" + gs4[0].id, "go": true })
		for day in 7:
			w4.s.settlements[t4].guards = 2.0
			w4.s.factions[o4].pool = 10.0
			sv.handle("POST", "/w/l4/advance", {}, { "days": 1 })
		if w4.factions.owner_of(t4) != o4 and g4.state == "active":
			# The world moved on (another side stormed the town first): the card is gone.
			check(sv.handle("GET", "/w/l4/dooms", {}, {})[1].waiting.is_empty() and w4.s.dooms.go.is_empty(), "a doom the world moved past leaves the list")
		else:
			check(g4.state != "active", "let go, it rises at the next look: %s" % g4.state)
	print("test_land: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
