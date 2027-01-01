extends SceneTree
## Clocks and "since last session" (addons/auto_life_world_kit/life_clocks.gd) through the sidecar, on the small vale.
## Run: bash test.sh tests/test_clocks.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-clocks-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/k1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["k1"]
	check(sv.handle("GET", "/w/k1/clocks", {}, {})[1].clocks is Array, "clocks answer on a quiet world")
	sv.handle("POST", "/w/k1/plots/add", {}, { "name": "The Mill Oath", "leader": "reeve", "members": ["captain"],
		"goal": { "kind": "kill", "target": "king" }, "days": 40, "recruit": false })
	sv.handle("POST", "/w/k1/causes/add", {}, { "id": "valley", "want": "defend", "against": "goblins", "fed_by": { "raid": 3 }, "min_members": 50 })
	w.event("raid", "millbrook", "goblins raid millbrook", { "faction": "goblins" })
	var cl: Array = sv.handle("GET", "/w/k1/clocks", {}, {})[1].clocks
	var plot := cl.filter(func(c): return c.kind == "plot" and c.segments == 8)
	check(plot.size() == 1 and plot[0].filled == 0 and plot[0].secret, "a plot is a secret 8-part clock, empty at first: %s" % [plot])
	check(plot.size() == 1 and not plot[0].name.contains("_"), "a clock says names: %s" % (plot[0].name if plot.size() else ""))
	check(cl.any(func(c): return c.kind == "plot" and c.segments == 6 and c.secret), "its exposure is a 6-part clock (secret too: it names the leader)")
	check(cl.any(func(c): return c.kind == "cause" and c.name.contains("Millbrook")), "a cause heating up in a town is a clock: %s" % [cl.filter(func(c): return c.kind == "cause")])
	var party: Array = sv.handle("GET", "/w/k1/clocks", { "who": "main" }, {})[1].clocks
	check(party.all(func(c): return not c.secret) and party.size() < cl.size(), "a party sees only the clocks that aren't secret")
	sv.handle("POST", "/w/k1/director/goal", {}, { "agent": "captain", "kind": "go", "target": "millbrook" })
	check(sv.handle("GET", "/w/k1/clocks", {}, {})[1].clocks.filter(func(c): return c.kind == "goal").all(func(c): return c.secret), "the GM's goals are no clock a party sees")
	# Mark a session, run on, look at what changed.
	var mk := sv.handle("POST", "/w/k1/session", {}, { "note": "session 1" })
	check(mk[0] == 200 and mk[1].day == 0, "the GM marks a session")
	sv.handle("POST", "/w/k1/advance", {}, { "days": 25 })
	var sn: Dictionary = sv.handle("GET", "/w/k1/since", {}, {})[1]
	check(sn.marked and sn.since_day == 0 and sn.note == "session 1", "since last session starts at the mark")
	check(sn.moved.any(func(m): return str(m.id).begins_with("plot:") and m.to > m.from), "the plot's clock moved since: %s" % [sn.moved])
	check(sn.news.size() <= 7 and sn.news.all(func(n): return n.has("place_name") and n.count >= 1), "news is a short list, merged: %d (+%d more)" % [sn.news.size(), sn.more_news])
	check(sn.news.size() < 2 or float(sn.news[0].salience) >= float(sn.news[-1].salience), "the news that matters most comes first")
	check(sn.places is Array and sn.coming is Array, "towns and bangs coming are lanes too")
	sv.handle("POST", "/w/k1/advance", {}, { "days": 14 })
	sn = sv.handle("GET", "/w/k1/since", {}, {})[1]
	check(sn.coming.any(func(c): return str(c.id).begins_with("plot:")) or w.s.conspiracies.plots.values()[0].state != "plotting", "a plot near striking is a bang coming: %s %s" % [sn.coming, w.s.conspiracies.plots.values()[0].progress])
	# A reload keeps the marks.
	sn = sv.handle("GET", "/w/k1/since", { "since_day": "35" }, {})[1]
	check(not sn.marked and sn.since_day == 35, "since_day asks from a day instead")
	print("test_clocks: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
