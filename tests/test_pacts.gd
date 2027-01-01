extends SceneTree
## Patron pacts (addons/auto_life_world_kit/life_pacts.gd): a cult on the vale makes a pact, it deepens, it breaks.
## Run: bash test.sh tests/test_pacts.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-pacts-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/p1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["p1"]
	var pm := w.module("pacts") as LifePacts
	check(pm != null, "pacts are on in a new world")
	w.data.pacts = { "pact_chance": 1.0, "ranks": [7, 21, 35, 49], "upkeep_miss": 1.0 }
	sv.handle("POST", "/w/p1/causes/add", {}, { "id": "old_ways", "want": "faith", "against": "crown", "forms": "cult",
		"draws": { "traits": { "honor": 1.0 }, "roles": ["merchant", "adventurer", "mercenary", "farmer", "priest"] }, "min_members": 2, "spark": 2 })
	var where := ""
	var most := 0
	for place: String in w.s.settlements:
		var n := 0
		for aid: String in w.s.agents:
			if str(w.s.agents[aid].get("at", "")) == place and str(w.s.agents[aid].get("name", "")) != "":
				n += 1
		if n > most:
			most = n
			where = place
	sv.handle("POST", "/w/p1/causes/spark", {}, { "cause": "old_ways", "place": where, "heat": 20 })
	sv.handle("POST", "/w/p1/advance", {}, { "days": 15 })
	var cults: Array = w.s.causes.groups.keys().filter(func(g): return w.s.causes.groups[g].cause == "old_ways")
	check(cults.size() == 1, "a cult forms at %s" % where)
	if cults.size() != 1:
		print("test_pacts: %d passed, %d failed" % [passed, failed])
		quit(1)
		return
	var gid: String = cults[0]
	var g: Dictionary = w.s.causes.groups[gid]
	if g.members.size() + 1 < 3:
		for aid: String in w.s.agents.keys().slice(0, 6):
			if w.agents.alive(aid) and aid != g.leader and not aid in g.members:
				g.members.append(aid)
	sv.handle("POST", "/w/p1/advance", {}, { "days": 8 })
	var v: Array = sv.handle("GET", "/w/p1/pacts", {}, {})[1].pacts
	check(v.size() == 1 and v[0].group == gid and v[0].patron in LifePacts.PATRONS and v[0].home_name != "", "the cult makes a pact: %s" % [v])
	check(w.s.events.any(func(e): return e.kind == "pact_made" and e.vis == ["gm"]), "secret: only the GM hears of it")
	var before := float(w.module("causes").land_odds(gid).get("men", 0.0))
	sv.handle("POST", "/w/p1/advance", {}, { "days": 30 })
	var p: Dictionary = w.s.pacts[gid]
	check(int(p.rank) >= 2, "the pact deepens with time (rank %d)" % p.rank)
	check(w.s.magic.auras.has(g.home) and w.s.magic.auras[g.home].kind == p.patron, "the patron's mark: an aura at home (%s)" % [w.s.magic.auras.get(g.home)])
	check(float(w.module("causes").land_odds(gid).get("men", 0.0)) > before, "the patron's favour makes the cult stronger")
	check(w.s.events.any(func(e): return e.kind == "pact_due" and not e.has("vis")), "the patron wants its due: someone goes missing (anyone hears)")
	var clk: Array = sv.handle("GET", "/w/p1/clocks", {}, {})[1].clocks.filter(func(c): return c.kind == "pact")
	check(clk.size() == 1 and clk[0].secret and int(clk[0].segments) == 4 and int(clk[0].filled) == int(p.rank), "a secret clock for the GM: %s" % [clk])
	# Too few left: the pact breaks.
	g.members.clear()
	sv.handle("POST", "/w/p1/advance", {}, { "days": 2 })
	check(w.s.pacts[gid].broken and w.s.events.any(func(e): return e.kind == "pact_broken"), "with too few left the pact breaks")
	check(sv.handle("GET", "/w/p1/clocks", {}, {})[1].clocks.filter(func(c): return c.kind == "pact").is_empty(), "and its clock goes")
	print("test_pacts: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
