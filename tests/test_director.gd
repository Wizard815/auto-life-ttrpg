extends SceneTree
## The DM's hand (addons/auto_life_world_kit/life_director.gd) through the sidecar's director requests, on the small
## vale world. Run: bash test.sh tests/test_director.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-director-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/d1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["d1"]
	var view: Dictionary = sv.handle("GET", "/w/d1/director", {}, {})[1]
	check(view.people.any(func(p): return p.id == "king") and view.factions.size() > 0 and view.towns.size() > 0 and view.acts.has("assassinate"), "the director lists people, sides, towns and acts")
	# A thought in someone's head.
	var r := sv.handle("POST", "/w/d1/director/act", {}, { "kind": "thought", "args": { "of": "reeve", "about": "king", "value": -60, "why": "the king took his land" } })
	check(r[0] == 200 and float(r[1].opinion) < 0.0, "a thought: the reeve now dislikes the king (%s)" % [r[1].get("opinion")])
	check(w.agents.opinion_reasons("reeve", "king").any(func(x): return str(x).contains("took his land") or (x is Dictionary and str(x.get("why", "")).contains("took his land"))), "with the DM's reason")
	# A marriage, a death.
	r = sv.handle("POST", "/w/d1/director/act", {}, { "kind": "marry", "args": { "a": "trader_0", "b": "trader_1" }, "why": "an alliance of houses" })
	check(r[0] == 200 and w.agents.agent("trader_0").spouse == "trader_1", "two people marry")
	check(sv.handle("POST", "/w/d1/director/act", {}, { "kind": "marry", "args": { "a": "trader_0", "b": "trader_2" } })[0] == 400, "a married person can't marry again")
	r = sv.handle("POST", "/w/d1/director/act", {}, { "kind": "death", "args": { "agent": "reeve" }, "why": "the plot needs it" })
	check(r[0] == 200 and not w.agents.alive("reeve"), "the DM kills someone")
	var ev: Array = sv.handle("GET", "/w/d1/events", { "who": "gm", "limit": "50" }, {})[1].events
	check(ev.any(func(e): return e.kind == "death" and str(e.get("because", "")).contains("the GM's story")), "the death says it was the GM's story")
	# A secret: the town changes hands, players don't hear it.
	r = sv.handle("POST", "/w/d1/director/act", {}, { "kind": "owner", "args": { "place": "millbrook", "faction": "rebels" }, "why": "a quiet coup", "secret": true })
	check(r[0] == 200 and w.factions.owner_of("millbrook") == "rebels", "a town changes hands")
	var pl: Array = sv.handle("GET", "/w/d1/events", { "who": "main", "limit": "50" }, {})[1].events
	check(not pl.any(func(e): return e.kind == "town_taken" and e.place == "millbrook"), "a secret act stays GM-only")
	check(sv.handle("POST", "/w/d1/director/act", {}, { "kind": "explode", "args": {} })[0] == 400, "unknown acts are refused")
	# A goal: the farm boy goes to the port on his own.
	r = sv.handle("POST", "/w/d1/director/goal", {}, { "agent": "young_hero", "kind": "go", "target": "southport", "why": "a letter calls him" })
	check(r[0] == 200, "a goal is set: %s" % [r[1]])
	var gid: String = r[1].get("goal", "")
	# An assassin is bought: the king pays, the nearest blade goes.
	var king_money := float(w.agents.agent("king").get("money", 0))
	r = sv.handle("POST", "/w/d1/director/act", {}, { "kind": "assassinate", "args": { "target": "jarl", "hired_by": "king", "fee": 200 }, "why": "the king wants the jarl dead" })
	check(r[0] == 200 and r[1].assassin != "" and r[1].assassin != "jarl", "a blade is hired: %s" % [r[1]])
	check(float(w.agents.agent("king").get("money", 0)) < king_money, "the king paid")
	# A story beat in 10 days.
	r = sv.handle("POST", "/w/d1/director/beat", {}, { "text": "the crown turns warlike", "in_days": 10, "do": { "do": "aggression", "faction": "crown", "value": 0.9 } })
	check(r[0] == 200, "a story beat is added: %s" % [r[1]])
	var arc_id: String = r[1].get("arc", "")
	for i in 12:
		sv.handle("POST", "/w/d1/advance", {}, { "days": 10 })
		var gs: Dictionary = sv.handle("GET", "/w/d1/director", {}, {})[1].goals
		if i >= 2 and gs.values().all(func(g): return g.state != "going"):
			break
	var goals: Dictionary = sv.handle("GET", "/w/d1/director", {}, {})[1].goals
	check(goals[gid].state == "done" and str(goals[gid].note).contains("southport"), "the farm boy reached the port on his own: %s" % [goals[gid]])
	var kill = goals.values().filter(func(g): return g.kind == "kill")
	check(kill.size() == 1 and kill[0].state in ["done", "failed"], "the assassin's job ended: %s" % [kill[0] if not kill.is_empty() else "none"])
	if not kill.is_empty() and kill[0].state == "done":
		check(not w.agents.alive("jarl"), "the jarl is dead")
		ev = sv.handle("GET", "/w/d1/events", { "who": "gm", "limit": "2000" }, {})[1].events
		check(ev.any(func(e): return e.kind == "assassination"), "an assassination event")
	var arcs := w.module("arcs") as LifeArcs
	check(arcs.state(arc_id, "b") in ["done", "rerouted"] and float(w.s.factions.crown.aggression) == 0.9, "the story beat happened: %s" % arcs.state(arc_id, "b"))
	# It all survives a save and a load.
	sv.max_loaded = 0
	sv.sweep()
	var v2: Dictionary = sv.handle("GET", "/w/d1/director", {}, {})[1]
	check(v2.log.size() >= 6 and v2.goals.has(gid), "the log and goals are saved: %d entries" % v2.log.size())
	check((sv.worlds["d1"].module("arcs") as LifeArcs).arc(arc_id).size() > 0, "a story beat added at runtime is saved too")
	# What a model might send: half a move never breaks the world, and a move that changes nothing is refused.
	w = sv.worlds["d1"]
	for bad: Array in [["war", {}], ["war", { "a": "crown", "b": "nowhere" }], ["war", { "a": "crown", "b": "crown" }], ["aggression", { "faction": "crown" }],
			["aggression", { "faction": "crown", "value": "very" }], ["set_lord", { "faction": "crown", "agent": "nobody" }], ["unrest", { "place": "nowhere", "value": 1 }],
			["thought", { "of": "king", "about": "reeve", "value": {} }], ["money", { "agent": "king", "coins": null, "place": null }]]:
		var b := sv.handle("POST", "/w/d1/director/act", {}, { "kind": bad[0], "args": bad[1] })
		check(b.size() == 2 and (b[0] == 400 or bad[0] == "money"), "%s %s: refused, not broken (%s)" % [bad[0], bad[1], b])
	var calm: Array = w.s.factions.keys().filter(func(f): return f != "crown" and not w.factions.enemies_of("crown").has(f))
	var said_no := sv.handle("POST", "/w/d1/director/act", {}, { "kind": "peace", "args": { "a": "crown", "b": calm[0] } })
	check(said_no[0] == 400, "no peace without a war: %s" % [said_no])
	var was_first := int(w.s.next_event)
	check(sv.handle("POST", "/w/d1/director/act", {}, { "kind": "war", "args": { "a": "crown", "b": calm[0] }, "secret": true })[0] == 200, "a secret war")
	check(w.s.events.filter(func(e): return int(e.id) >= was_first).all(func(e): return e.vis == ["gm"]), "every event of a secret act is the GM's")
	w.event("raid", "millbrook", "an open raid", {})
	sv.handle("POST", "/w/d1/director/act", {}, { "kind": "aggression", "args": { "faction": "crown", "value": 0.4 }, "secret": true })
	check(not w.s.events[-1].has("vis"), "a secret act with no news of its own hides nobody else's")
	check(sv.handle("POST", "/w/d1/director/act", {}, { "kind": "unrest", "args": { "place": "millbrook", "value": 0.8 } })[0] == 200 and absf(float(w.s.settlements.millbrook.unrest) - 0.8) < 0.001, "unrest sets that town's")
	# The GM puts monsters in a place (a dungeon opens), and takes it back.
	var wild: Array = w.s.factions.keys().filter(func(f): return w.factions.kind(f) in ["monster", "bandit", "horde"])
	var empty: Array = w.data.places.filter(func(p): return not w.s.settlements.has(p.id) and not w.s.lairs.has(p.id)).map(func(p): return p.id)
	check(not wild.is_empty() and not empty.is_empty(), "a wild side and an empty place: %s, %s" % [wild, empty])
	if not wild.is_empty() and not empty.is_empty():
		var open := sv.handle("POST", "/w/d1/director/act", {}, { "kind": "lair", "args": { "place": empty[0], "faction": wild[0], "members": 40 } })
		check(open[0] == 200 and w.s.lairs.has(empty[0]) and int(w.factions.lair_strength(empty[0])) >= 1, "a lair opens: %s" % [open])
		var back := sv.handle("POST", "/w/d1/director/undo", {}, { "id": w.s.director.log[-1].id, "why": "a false alarm" })
		check(back[0] == 200 and not w.s.lairs.has(empty[0]), "and closes again: %s" % [back])
	check(sv.handle("POST", "/w/d1/director/act", {}, { "kind": "lair", "args": { "place": "nowhere", "faction": "crown", "members": 5 } })[0] == 400, "no lair nowhere")
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
