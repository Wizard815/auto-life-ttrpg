extends SceneTree
## Live edits with a reason, and taking them back (LifeDirector.undo, POST director/undo): the opposite act happens
## now as news with the GM's reason, and the world goes on from there.
## Run: bash test.sh tests/test_undo.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _act(sv: LifeService, kind: String, args: Dictionary, why := "", by := "gm") -> Array:
	return sv.handle("POST", "/w/u1/director/act", {}, { "kind": kind, "args": args, "why": why, "by": by })


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-undo-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/u1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["u1"]
	sv.handle("POST", "/w/u1/advance", {}, { "days": 3 })
	# A death with how and who: those who cared for the dead turn on the killer.
	w.agents.add_opinion("trader_0", "trader_1", 60.0, "old friends", 3650)
	var r := _act(sv, "death", { "agent": "trader_1", "by": "captain" })
	check(r[0] == 200 and int(r[1].log_id) > 0, "a death by someone: %s" % [r[1]])
	check(w.s.events.any(func(e): return e.kind == "death" and str(e.text).contains("killed by")), "the news says who did it")
	check(w.agents.opinion("trader_0", "captain") <= -50.0, "a friend of the dead turns on the killer (%.0f)" % w.agents.opinion("trader_0", "captain"))
	var r2 := _act(sv, "death", { "agent": "trader_2" }, "a heart attack")
	check(w.s.events.any(func(e): return e.kind == "death" and str(e.text).contains("a heart attack")), "a death with how")
	# The Architect's reasoning (and the news it cites) is the GM's: the news only says how.
	_act(sv, "death", { "agent": "trader_3" }, "it weakens the rebels [e12, plot:p1]", "architect")
	_act(sv, "death", { "agent": "trader_4", "why": "drowned at the ford [e9]" }, "it weakens the rebels [e12]", "architect")
	check(w.s.events.all(func(e): return not "[e" in str(e.text) and not "weakens" in str(e.text)) and w.s.events.any(func(e): return str(e.text).ends_with("drowned at the ford")), "the Architect's reasons stay out of the news")
	# Take one back: they live after all, with the GM's reason as news.
	var u := sv.handle("POST", "/w/u1/director/undo", {}, { "id": r2[1].log_id, "why": "the healer reached him in time" })
	check(u[0] == 200 and w.agents.alive("trader_2"), "undo: trader_2 lives again: %s" % [u[1]])
	check(w.s.events.any(func(e): return e.kind == "revived" and str(e.text).contains("the healer reached him in time")), "as news, with the reason")
	check(sv.handle("POST", "/w/u1/director/undo", {}, { "id": r2[1].log_id })[0] == 400, "an act is taken back once")
	# Other acts: a town changing hands, a change of side, a thought, money.
	var town: String = w.s.settlements.keys()[0]
	var was := w.factions.owner_of(town)
	var other: String = w.s.factions.keys().filter(func(f): return f != was)[0]
	var o := _act(sv, "owner", { "place": town, "faction": other }, "", "architect")
	check(w.factions.owner_of(town) == other and o[1].log_id > 0, "the Architect gives a town away")
	sv.handle("POST", "/w/u1/director/undo", {}, { "id": o[1].log_id, "why": "the deed was forged" })
	check(w.factions.owner_of(town) == was, "taken back: %s holds it again" % was)
	var log: Array = sv.handle("GET", "/w/u1/director", {}, {})[1].log
	check(log.any(func(l): return l.kind == "owner" and l.by == "architect" and l.get("undone", false)), "the log says who did it and that it was taken back")
	var before := w.agents.opinion("reeve", "king")
	var t := _act(sv, "thought", { "of": "reeve", "about": "king", "value": -40 }, "taxes")
	sv.handle("POST", "/w/u1/director/undo", {}, { "id": t[1].log_id, "why": "a misunderstanding" })
	check(absf(w.agents.opinion("reeve", "king") - before) < 1.0, "a thought taken back (%.0f -> %.0f)" % [before, w.agents.opinion("reeve", "king")])
	var j := _act(sv, "join", { "agent": "reeve", "faction": other })
	var side := str(w.agents.agent("reeve").faction)
	sv.handle("POST", "/w/u1/director/undo", {}, { "id": j[1].log_id, "why": "he never meant it" })
	check(side == other and str(w.agents.agent("reeve").faction) != other, "a change of side taken back")
	var m := _act(sv, "memory", { "agent": "reeve", "text": "a dream" })
	check(sv.handle("POST", "/w/u1/director/undo", {}, { "id": m[1].log_id })[0] == 400, "a memory can't be taken back")
	# A goal the Architect set is taken back before it is done.
	var g := sv.handle("POST", "/w/u1/director/goal", {}, { "agent": "reeve", "kind": "go", "target": str(w.agents.agent("king").get("at", "")), "why": "a summons", "by": "architect" })
	check(g[0] == 200 and int(g[1].get("log_id", -1)) > 0, "a goal is logged")
	var gu := sv.handle("POST", "/w/u1/director/undo", {}, { "id": g[1].log_id, "why": "the summons was forged" })
	check(gu[0] == 200 and w.s.director.goals[g[1].goal].state == "failed", "a goal taken back stops (%s)" % [gu])
	var gl: Array = sv.handle("GET", "/w/u1/director", {}, {})[1].log
	check(gl.any(func(l): return l.kind == "goal:go" and l.by == "architect" and l.get("undone", false)), "the goal's log row says the Architect and taken back")
	# An undo never steps on what came after the act.
	o = _act(sv, "owner", { "place": town, "faction": other })
	var third: String = w.s.factions.keys().filter(func(f): return f != was and f != other)[0]
	_act(sv, "owner", { "place": town, "faction": third })
	check(sv.handle("POST", "/w/u1/director/undo", {}, { "id": o[1].log_id })[0] == 400 and w.factions.owner_of(town) == third, "a town that changed hands again stays")
	var ag := _act(sv, "aggression", { "faction": other, "value": 0.9 })
	_act(sv, "aggression", { "faction": other, "value": 0.2 })
	check(sv.handle("POST", "/w/u1/director/undo", {}, { "id": ag[1].log_id })[0] == 400 and absf(float(w.s.factions[other].aggression) - 0.2) < 0.001, "a later value stays")
	w.agents.add_opinion("reeve", "king", 10.0, "a good harvest", 365)
	before = w.agents.opinion("reeve", "king")
	t = _act(sv, "thought", { "of": "reeve", "about": "king", "value": -40 }, "a rumour")
	check(sv.handle("POST", "/w/u1/director/undo", {}, { "id": t[1].log_id })[0] == 200 and absf(w.agents.opinion("reeve", "king") - before) < 0.01, "only that reason goes")
	var towns: Array = w.s.settlements.keys()
	var was_unrest := float(w.s.settlements[towns[0]].get("unrest", 0.0))
	var un := _act(sv, "unrest", { "place": towns[0], "value": 0.9 })
	w.s.settlements[towns[1]].unrest = 0.33
	sv.handle("POST", "/w/u1/director/undo", {}, { "id": un[1].log_id })
	check(absf(float(w.s.settlements[towns[0]].unrest) - was_unrest) < 0.001 and absf(float(w.s.settlements[towns[1]].unrest) - 0.33) < 0.001, "unrest: that town only")
	var purse := float(w.agents.agent("king").get("money", 0))
	var hi := _act(sv, "assassinate", { "target": "jarl", "hired_by": "king", "fee": 50 })
	var hu := sv.handle("POST", "/w/u1/director/undo", {}, { "id": hi[1].log_id, "why": "cold feet" })
	check(hi[0] == 200 and hu[0] == 200 and absf(float(w.agents.agent("king").money) - purse) < 1.0 and w.s.director.goals[hi[1].goal].state == "failed", "an assassin called off, the fee back: %s %s" % [hi, hu])
	var bt := sv.handle("POST", "/w/u1/director/beat", {}, { "text": "a storm", "in_days": 9, "by": "architect" })
	check(bt[0] == 200 and str(w.s.director.log[-1].by) == "architect", "a story beat says who made it")
	# The world goes on afterwards.
	check(sv.handle("POST", "/w/u1/advance", {}, { "days": 20 })[0] == 200 and w.agents.alive("trader_2"), "the world lives on after the undos")
	print("test_undo: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
