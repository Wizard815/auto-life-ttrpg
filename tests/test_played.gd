extends SceneTree
## People the GM plays (LifePlayed): the sim never acts for them, the GM moves them, and the world answers what they do.
## Run: bash test.sh tests/test_played.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var dir := OS.get_user_data_dir().path_join("test-played-%d" % Time.get_ticks_usec())
	var sv := LifeService.new(dir)
	check(sv.handle("POST", "/w/p1/create", {}, { "world": "continent", "seed": 5 })[0] == 200, "the continent is made")
	var w: LifeWorld = sv.worlds["p1"]
	sv.handle("POST", "/w/p1/advance", {}, { "days": 20 })
	# The four kinds the sim moves most: a merchant, a hunter, a lord and a famous townsman.
	var cast := {}
	for id: String in w.s.agents:
		var a: Dictionary = w.s.agents[id]
		if a.state != "idle" or str(a.get("name", "")) == "":
			continue
		var k: String = { "merchant": "merchant", "mercenary": "hunter", "adventurer": "hunter", "lord": "lord" }.get(a.role, "")
		if k == "lord" and w.factions.kind(a.faction) != "kingdom":
			continue
		if k == "" and float(a.fame) > 3.0 and w.s.notables.get(a.home, []).has(id):
			k = "notable"
		if k != "" and not cast.has(k):
			cast[k] = id
	check(cast.size() == 4, "all four kinds are here: %s" % [cast])
	var before := {}
	for k in cast:
		var r := sv.handle("POST", "/w/p1/play", {}, { "who": cast[k], "note": "mine" })
		check(r[0] == 200, "the GM takes the %s: %s" % [k, r[1].get("error", "")])
		var a: Dictionary = w.s.agents[cast[k]]
		a.born = -3000   # older than anyone lives
		before[k] = [a.at, a.faction, a.role, str(a.get("spouse", "")), a.get("children", []).size(), a.money]
	check(sv.handle("POST", "/w/p1/play", {}, { "who": "nobody" })[0] == 400, "no such person")
	var wars: int = w.s.wars.filter(func(p): return p[0] == w.s.agents[cast.lord].faction).size()
	sv.handle("POST", "/w/p1/advance", {}, { "days": 400 })
	for k in cast:
		var a: Dictionary = w.s.agents[cast[k]]
		check(w.agents.alive(cast[k]), "400 days on, the %s lives" % k)
		var now := [a.at, a.faction, a.role, str(a.get("spouse", "")), a.get("children", []).size(), a.money]
		check(now.slice(0, 5) == before[k].slice(0, 5), "the %s did nothing by themselves: %s, %s" % [k, before[k], now])
	check(w.s.wars.filter(func(p): return p[0] == w.s.agents[cast.lord].faction).size() <= wars, "the played lord's side started no war")
	# A town calls on the lord the GM plays: the GM is asked, the sim never answers for them.
	var pl := w.module("played") as LifePlayed
	var side: String = w.s.agents[cast.lord].faction
	var mine: Array = w.s.settlements.keys().filter(func(t): return w.s.settlements[t].owner == side)
	check(not w.s.events.any(func(e): return e.kind in ["lord_refused", "lord_sends"] and e.get("lord", "") == cast.lord and int(e.day) > 21), "the played lord answered no call by themselves")
	w.s.threats.clear()
	w.s.played_calls.clear()
	var lair: String = w.s.lairs.keys()[0]
	for i in 2:
		var key := "%s|%s%d" % [mine[0], lair, i]
		w.s.threats[key] = { "town": mine[0], "lair": lair, "faction": w.s.lairs[lair].faction, "guess": 5.0, "state": "new", "since": w.day(), "contract": "", "asked": -999, "losses": 0 }
		w.contracts._post(key, w.s.threats[key])
	pl.daily()
	var calls: Array = sv.handle("GET", "/w/p1/played", {}, {})[1].calls
	check(calls.size() == 2 and calls[0].who == cast.lord and "asks" in calls[0].text, "the GM is asked: %s" % [calls])
	w.s.factions[side].pool = 500.0
	var no := sv.handle("POST", "/w/p1/answer", {}, { "id": calls[0].id, "yes": false })
	check(no[0] == 200 and no[1].calls.size() == 1 and w.s.events[-1].kind == "lord_refused", "the GM says no: %s" % [no[1].get("note", no[1])])
	var yes := sv.handle("POST", "/w/p1/answer", {}, { "id": calls[1].id, "yes": true })
	check(yes[0] == 200 and yes[1].calls.is_empty() and str(yes[1].note) != "", "the GM says yes: %s" % [yes[1].get("note", yes[1])])
	check(sv.handle("POST", "/w/p1/answer", {}, { "id": calls[1].id, "yes": true })[0] == 400, "answered once")
	pl.daily()
	check(pl.calls().is_empty(), "and not asked again at once")
	# The GM's hand.
	var d := w.module("director") as LifeDirector
	var m: Dictionary = w.s.agents[cast.merchant]
	var to := ""
	for near: Dictionary in w.map.within(m.at, 4.0):
		if w.s.settlements.has(near.id):
			to = near.id
			break
	check(sv.handle("POST", "/w/p1/director/act", {}, { "kind": "move", "args": { "agent": cast.merchant, "to": to } })[0] == 200, "the GM sends them off")
	check(sv.handle("GET", "/w/p1/played", {}, {})[1].played[0].has("travelling"), "the list says who is on a road")
	sv.handle("POST", "/w/p1/advance", {}, { "days": 12 })
	check(m.at == to, "they got there (%s, %s) and stayed" % [m.at, to])
	check(d.goal(cast.notable, "go", to, {}).ok, "a GM goal works")
	sv.handle("POST", "/w/p1/advance", {}, { "days": 40 })
	check(w.s.agents[cast.notable].at == to, "the goal took them there")
	var arch := sv.handle("POST", "/w/p1/director/act", {}, { "kind": "death", "args": { "agent": cast.merchant }, "by": "architect" })
	check(arch[0] == 400 and "the GM plays" in arch[1].error, "the Architect can't touch them: %s" % [arch[1]])
	check(sv.handle("POST", "/w/p1/director/goal", {}, { "agent": cast.merchant, "kind": "go", "target": to, "by": "architect" })[0] == 400, "nor give them goals")
	check(not w.allows("death", { "agent": cast.merchant }), "the world can't kill them")
	var ok := [false]
	(w.module("canon") as LifeCanon).as_player(func(): ok[0] = w.allows("death", { "agent": cast.merchant }))
	check(ok[0], "the players can")
	# A deed and the answers.
	var town: String = m.at
	var fighter := ""
	for id: String in w.s.agents:
		var a: Dictionary = w.s.agents[id]
		if a.role in LifePlayed.FIGHTERS and a.state == "idle" and not cast.values().has(id):
			a.at = town
			fighter = id
			break
	var unrest := float(w.s.settlements[town].unrest)
	var r := sv.handle("POST", "/w/p1/deed", {}, { "who": cast.merchant, "what": "burns the granary", "kind": "harm", "size": "major", "target": town })
	check(r[0] == 200 and r[1].answers.size() >= 2, "a deed: %s" % [r[1].get("answers", r[1])])
	check(float(w.s.settlements[town].unrest) > unrest or unrest >= 1.0, "the town stirs")
	check(w.agents.opinion(fighter, cast.merchant) < 0.0, "who saw it thinks worse of them")
	var hunted := false
	for i in 20:
		sv.handle("POST", "/w/p1/deed", {}, { "who": cast.merchant, "what": "burns house %d" % i, "kind": "harm", "size": "huge" })
		if d.goals().values().any(func(g): return g.kind == "kill" and g.target == cast.merchant and g.by == "world"):
			hunted = true
			break
	check(hunted, "someone sets out after them")
	sv.handle("POST", "/w/p1/advance", {}, { "days": 95 })
	check(w.agents.alive(cast.merchant), "and never kills them off-screen")
	check(w.s.events.any(func(e): return e.kind == "confrontation" and e.vis == ["gm"]), "the GM gets the scene")
	var nobody := w.agents.opinion(fighter, cast.notable)
	var sec := sv.handle("POST", "/w/p1/deed", {}, { "who": cast.notable, "what": "poisons the well", "kind": "harm", "secret": true, "place": town })
	check(sec[0] == 200 and w.s.events[-1].vis == ["gm"] and w.agents.opinion(fighter, cast.notable) == nobody, "a secret deed: nobody is blamed")
	check(sv.handle("POST", "/w/p1/deed", {}, { "who": fighter, "what": "x" })[0] == 400, "only people the GM plays")
	# Through a save, then back to the world.
	var w2: LifeWorld = LifeService.new(dir)._world("p1")
	check(w2.s.played.size() == 4 and not w2.allows("death", { "agent": cast.lord }), "it lasts through a reload")
	check(sv.handle("POST", "/w/p1/director/act", {}, { "kind": "death", "args": { "agent": cast.hunter } })[0] == 200 and not w.agents.alive(cast.hunter), "the GM's own word can end them")
	check(sv.handle("POST", "/w/p1/release", {}, { "who": cast.merchant })[0] == 200 and w.s.agents[cast.merchant].state == "idle" and w.allows("death", { "agent": cast.merchant }), "handed back, they live on")
	check(sv.handle("POST", "/w/p1/release", {}, { "who": cast.merchant })[0] == 400, "twice: not played")
	sv.handle("POST", "/w/p1/advance", {}, { "days": 30 })
	check(w.s.played.size() == 2, "the dead leave the list: %s" % [w.s.played.keys()])
	print("played: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
