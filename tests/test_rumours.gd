extends SceneTree
## Rumour tables (addons/auto_life_world_kit/life_rumours.gd) through the sidecar: the continent (word of mouth with
## drift) and the small vale (no gossip: the kit's own drift).
## Run: bash test.sh tests/test_rumours.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-rumours-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/c1/create", {}, { "world": "continent", "seed": 7 })
	sv.handle("POST", "/w/c1/advance", {}, { "days": 40 })
	var w: LifeWorld = sv.worlds["c1"]
	var town: String = w.factions.settlements_of(w.s.factions.keys()[0])[0]
	var r := sv.handle("GET", "/w/c1/rumours", { "place": town }, {})
	check(r[0] == 200 and r[1].die == 6 and r[1].lines.size() == 6, "a d6 table for %s" % town)
	var lines: Array = r[1].lines
	check(lines.map(func(l): return int(l.roll)) == [1, 2, 3, 4, 5, 6], "rolls 1 to 6")
	check(lines.filter(func(l): return l.truth == "false").size() == 1, "one line is only talk")
	check(lines.all(func(l): return l.truth in ["true", "partial", "false"] and str(l.note) != "" and str(l.text) != ""), "each line has its truth and a note")
	check(lines.all(func(l): return not str(l.text).contains("_") and not str(l.text).contains("%") and not str(l.text).contains("PLACEHOLDER")), "in names, with nothing left unfilled: %s" % [lines.map(func(l): return l.text)])
	var heard := w.news_at(town, 45.0).map(func(e): return int(e.id))
	check(lines.filter(func(l): return l.truth != "false").all(func(l): return int(l.event) in heard), "the true and partial lines are things the town heard")
	check(sv.handle("GET", "/w/c1/rumours", { "place": town }, {})[1].lines == lines, "the same table all week")
	check(sv.handle("GET", "/w/c1/rumours", { "place": town, "die": "8" }, {})[1].lines.size() == 8, "a d8 table")
	check(sv.handle("GET", "/w/c1/rumours", { "place": "nowhere" }, {})[0] == 400, "an unknown place is refused")
	# Across all the continent's towns, some lines are told wrong.
	var partial := 0
	for f: String in w.s.factions:
		for t: String in w.factions.settlements_of(f):
			partial += sv.handle("GET", "/w/c1/rumours", { "place": t }, {})[1].lines.filter(func(l): return l.truth == "partial").size()
	check(partial > 0, "word of mouth tells some things wrong (%d lines)" % partial)
	# The vale has no gossip: the kit makes its own drifts.
	sv.handle("POST", "/w/v1/create", {}, { "world": "vale", "seed": 3 })
	sv.handle("POST", "/w/v1/advance", {}, { "days": 30 })
	var v := sv.handle("GET", "/w/v1/rumours", { "place": "millbrook" }, {})
	check(v[0] == 200 and v[1].lines.size() == 6, "a table in the vale: %s" % [v[1]])
	# A secret stays out of the town's talk, and a player's copy of an event never says who is behind it.
	var wv: LifeWorld = sv.worlds["v1"]
	wv.event("raid", "millbrook", "the secret cellar burns", { "vis": ["gm"], "salience": 1.0 })
	wv.event("raid", "millbrook", "only the party knows this", { "vis": ["party:main"], "salience": 1.0 })
	wv.event("raid", "millbrook", "the mill burns", { "salience": 1.0, "because": "the reeve paid", "hired_by": "reeve" })
	var tv: Array = sv.handle("GET", "/w/v1/rumours", { "place": "millbrook", "die": "8" }, {})[1].lines
	check(tv.any(func(l): return str(l.text).to_lower().contains("mill burns")) and not tv.any(func(l): return str(l.text).contains("cellar") or str(l.text).contains("only the party")), "nobody in town talks of a secret: %s" % [tv.map(func(l): return l.text)])
	var pe: Dictionary = sv.handle("GET", "/w/v1/events", { "who": "main", "place": "millbrook" }, {})[1].events.filter(func(e): return str(e.text).contains("mill burns"))[0]
	var ge: Dictionary = sv.handle("GET", "/w/v1/events", { "who": "gm" }, {})[1].events.filter(func(e): return str(e.text).contains("mill burns"))[0]
	check(not pe.has("because") and not pe.has("hired_by") and ge.hired_by == "reeve", "who paid is for the GM only")
	print("test_rumours: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
