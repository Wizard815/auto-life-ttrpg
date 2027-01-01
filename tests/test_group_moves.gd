extends SceneTree
## Groups that merge, split and spread their cause (addons/auto_life_world_kit/life_causes.gd, steps 5b-5d).
## Run: bash test.sh tests/test_group_moves.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _group(w: LifeWorld, gid: String, cause: String, leader: String, members: Array, home: String) -> void:
	w.s.causes.groups[gid] = { "cause": cause, "name": "the band of " + gid, "kind": "company", "leader": leader, "members": members, "home": home,
		"formed": w.day(), "state": "active", "note": "", "guards": 0.0 }


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-gmoves-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/g1/create", {}, { "world": "vale", "seed": 3 })
	var w: LifeWorld = sv.worlds["g1"]
	var cz := w.module("causes") as LifeCauses
	sv.handle("POST", "/w/g1/causes/add", {}, { "id": "free_vale", "want": "rebel", "against": "crown", "spark": 4 })
	var people: Array = w.s.agents.keys().filter(func(a): return w.agents.alive(a) and w.agents.lord_of("crown") != a)
	# Merge: two groups of one cause in one town.
	_group(w, "ga", "free_vale", people[0], people.slice(1, 4), "millbrook")
	_group(w, "gb", "free_vale", people[4], people.slice(5, 7), "millbrook")
	cz._merge()
	check(w.s.causes.groups.ga.state == "active" and w.s.causes.groups.gb.state == "merged", "the smaller group joins the bigger")
	check(w.s.causes.groups.ga.members.size() == 3 + 3 and people[4] in w.s.causes.groups.ga.members, "with its leader and members (%d)" % w.s.causes.groups.ga.members.size())
	check(w.s.events.any(func(e): return e.kind == "group_merges" and not e.has("vis")), "everyone hears they joined forces")
	# A group of another cause doesn't merge.
	sv.handle("POST", "/w/g1/causes/add", {}, { "id": "guard_vale", "want": "defend", "against": "goblins" })
	_group(w, "gc", "guard_vale", people[8], people.slice(9, 11), "millbrook")
	cz._merge()
	check(w.s.causes.groups.gc.state == "active", "a group of another cause stays apart")
	# Split: a member who dislikes the leader leaves with those who like them better.
	var g: Dictionary = w.s.causes.groups.ga
	var rebel: String = g.members[0]
	w.agents.add_opinion(rebel, g.leader, -60.0, "test: a quarrel", 365)
	for x in [g.members[1], g.members[2]]:
		w.agents.add_opinion(x, rebel, 50.0, "test: friends", 365)
		w.agents.add_opinion(x, g.leader, -20.0, "test: doubts", 365)
	var split := false
	for i in 12:
		cz._split()
		if w.s.causes.groups.values().any(func(x): return x.leader == rebel and x.state == "active"):
			split = true
			break
		w.s.hour = int(w.s.hour) + 24
	check(split, "the quarrel splits the group")
	if split:
		var ng: Dictionary = w.s.causes.groups.values().filter(func(x): return x.leader == rebel)[0]
		check(ng.members.size() >= 2 and ng.cause == "free_vale" and not rebel in g.members and not ng.members.any(func(m): return m in g.members), "with its friends, same cause, and they leave the old one: %s" % [ng.members])
		check(w.s.events.any(func(e): return e.kind == "group_splits"), "everyone hears of the split")
	# Spread: a group that takes a town lights its cause in the old side's towns nearby.
	var crown_towns: Array = w.factions.settlements_of("crown")
	var home := ""
	for t: String in crown_towns:
		if w.map.within(t, 2.0).any(func(n): return n.id != t and n.id in crown_towns):
			home = t
			break
	check(home != "", "a crown town with crown neighbours: %s" % [crown_towns])
	if home != "":
		var busy := []
		for x: Dictionary in w.s.causes.groups.values():
			if x.state == "active":
				busy.append_array([x.leader] + x.members)
		var free: Array = people.filter(func(a): return not a in busy)
		_group(w, "gd", "free_vale", free[0], free.slice(1, 3), home)
		var realm := cz.take_land("gd")
		var hot: Dictionary = w.s.causes.heat.get("free_vale", {})
		check(realm != "" and hot.keys().any(func(t): return t != home and t in crown_towns and float(hot[t]) >= 2.0), "the cause catches in the crown's towns nearby: %s" % [hot])
	# The world's own causes: a raid by monsters lights "defend" in that town; a conquest lights "rebel".
	var monsters: Array = w.s.factions.keys().filter(func(f): return w.factions.kind(f) in ["monster", "bandit"])
	if not monsters.is_empty():
		w.event("raid", "millbrook", "%s raid millbrook" % monsters[0], { "faction": monsters[0] })
		check(cz.causes().has("auto_defend_" + monsters[0]) and float(w.s.causes.heat["auto_defend_" + monsters[0]].get("millbrook", 0.0)) > 0.0, "a raid lights the town's will to defend itself")
	w.event("town_taken", "millbrook", "crown takes millbrook", { "faction": "crown", "from": "rebels" })
	check(cz.causes().has("auto_rebel_crown"), "a conquest lights a rising against the conqueror")
	check(w.s.events.any(func(e): return e.kind == "cause_sparked" and e.vis == ["gm"]), "the GM hears the talk turn")
	print("test_group_moves: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
