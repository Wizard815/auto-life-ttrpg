extends SceneTree
## One lord leads a side and serves it, whatever the GM does (found by tools/stress.gd): a lord who changes side lays
## the crown down, an outsider given a crown serves that side, and a death taken back gives back the crown, the
## inheritance and the quiet. Run: bash test.sh tests/test_crowns.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-crowns-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/c1/create", {}, { "world": "vale", "seed": 3 })
	var w: LifeWorld = sv.worlds["c1"]
	var act := func(kind: String, args: Dictionary) -> Array:
		return sv.handle("POST", "/w/c1/director/act", {}, { "kind": kind, "args": args, "why": "test" })
	var undo := func(r: Array) -> Array:
		return sv.handle("POST", "/w/c1/director/undo", {}, { "id": r[1].get("log_id", -1), "why": "it was a dream" })
	# A lord changes side.
	var j: Array = act.call("join", { "agent": "king", "faction": "rebels" })
	var next := w.agents.lord_of("crown")
	check(j[0] == 200 and next != "king" and next != "" and str(w.agents.agent(next).faction) == "crown", "the king joins the rebels: the crown has a new lord (%s)" % next)
	check(w.agents.lord_of("rebels") == "jarl", "the rebels keep their own")
	check(undo.call(j)[0] == 200 and w.agents.lord_of("crown") == "king" and str(w.agents.agent("king").faction) == "crown", "taken back: the king leads the crown again")
	# An outsider is given the crown.
	var l: Array = act.call("set_lord", { "faction": "crown", "agent": "captain" })
	check(l[0] == 200 and w.agents.lord_of("crown") == "captain" and str(w.agents.agent("captain").faction) == "crown", "the captain leads the crown and serves it")
	check(str(w.agents.agent("king").get("title", "")) != "lord of crown", "the king is lord in name no more")
	check(undo.call(l)[0] == 200 and w.agents.lord_of("crown") == "king" and str(w.agents.agent("captain").faction) == "free" and str(w.agents.agent("captain").role) == "mercenary", "taken back: the captain is a free blade again")
	check(act.call("set_lord", { "faction": "free", "agent": "captain" })[0] == 400, "the free folk have no lord")
	# The lord of one side is given another: the first finds a new one.
	var b: Array = act.call("set_lord", { "faction": "crown", "agent": "jarl" })
	check(b[0] == 200 and w.agents.lord_of("crown") == "jarl" and not w.agents.lord_of("rebels") in ["jarl", ""], "the jarl takes the crown, the rebels choose another")
	undo.call(b)
	check(w.agents.lord_of("crown") == "king" and w.agents.lord_of("rebels") != "", "taken back: the king again, and the rebels have a lord")
	# A lord given by the GM has an heir found when they die.
	act.call("set_lord", { "faction": "rebels", "agent": "trader_3" })
	act.call("death", { "agent": "trader_3" })
	check(w.agents.lord_of("rebels") != "", "a lord the GM made is followed by another")
	# A murdered king who lives after all.
	w.agents.agent("king").spouse = "trader_4"
	w.agents.agent("trader_4").spouse = "king"
	var purse := int(w.agents.agent("king").money)
	var widow := int(w.agents.agent("trader_4").money)
	var d: Array = act.call("death", { "agent": "king", "by": "trader_5" })
	check(w.agents.opinion("trader_4", "trader_5") <= -50.0 and int(w.agents.agent("trader_4").money) == widow + purse, "the widow inherits and hates the killer")
	check(undo.call(d)[0] == 200 and w.agents.lord_of("crown") == "king", "he lives after all, and leads the crown")
	check(int(w.agents.agent("king").money) == purse and int(w.agents.agent("trader_4").money) == widow, "his purse is his again")
	check(w.agents.opinion("trader_4", "trader_5") > -50.0, "no one hates the killer who never killed")
	# A death that stands: the widow may wed again, and if he comes back then, she stays wed.
	d = act.call("death", { "agent": "king" })
	check(act.call("marry", { "a": "trader_4", "b": "trader_5" })[0] == 200, "a widow weds again")
	undo.call(d)
	check(str(w.agents.agent("trader_4").spouse) == "trader_5" and str(w.agents.agent("king").spouse) == "", "the king comes back to a wife wed to another, and is unwed")
	# A death that went on: the heir's own fall since is not undone.
	d = act.call("death", { "agent": "king" })
	act.call("set_lord", { "faction": "crown", "agent": "reeve" })
	undo.call(d)
	check(w.agents.lord_of("crown") == "reeve", "someone else crowned since keeps the crown")
	# A side with no lord, and a fallen side.
	w.s.lords["crown"] = ""
	l = act.call("set_lord", { "faction": "crown", "agent": "reeve" })
	check(undo.call(l)[0] == 200 and w.agents.lord_of("crown") == "", "a crown given to an empty seat is taken back: empty again")
	sv.handle("POST", "/w/c1/advance", {}, { "days": 17 })
	check(w.agents.lord_of("crown") != "", "a seat left empty is filled in two weeks (%s)" % w.agents.lord_of("crown"))
	check(act.call("role", { "agent": w.agents.lord_of("crown"), "role": "merchant" })[0] == 400, "a lord is no merchant while they lead")
	w.set_alive("rebels", false)
	sv.handle("POST", "/w/c1/director/act", {}, { "kind": "peace", "args": { "a": "crown", "b": "rebels" } })
	check(act.call("war", { "a": "crown", "b": "rebels" })[0] == 400, "no war on a fallen side")
	check(act.call("owner", { "place": w.s.settlements.keys()[0], "faction": "rebels" })[0] == 200 and w.faction_alive("rebels"), "a fallen side given a town is back")
	w.set_alive("rebels", false)
	sv.handle("POST", "/w/c1/advance", {}, { "days": 1 })
	check(w.faction_alive("rebels") == (not w.factions.settlements_of("rebels").is_empty()), "a side with a town stands")
	check(sv.handle("POST", "/w/c1/advance", {}, { "days": 30 })[0] == 200, "the world lives on")
	print("test_crowns: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
