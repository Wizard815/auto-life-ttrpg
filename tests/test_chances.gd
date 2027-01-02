extends SceneTree
## Chance (LifeChances): over 100,000 different good, bad and strange events from parts, that read well, happen to
## people who are there, move the world, and follow the GM's sliders.
## Run: bash test.sh tests/test_chances.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var dir := OS.get_user_data_dir().path_join("test-chances-%d" % Time.get_ticks_usec())
	var sv := LifeService.new(dir)
	sv.handle("POST", "/w/c1/create", {}, { "world": "vale", "seed": 4 })
	var w: LifeWorld = sv.worlds["c1"]
	var ch := w.module("chances") as LifeChances
	check(ch != null, "a new world has chances")
	var v := ch.variety()
	check(v.all >= 100000 and v.good >= 50000 and v.bad >= 50000 and v.odd >= 20000, "the mix: %s" % [v])
	print("variety: %s" % [v])
	# Every scene of both packs, and every cause and twist, reads as a sentence: no slot left, no doubled word.
	ch._file.packs.everyday.append_array(ch._file.packs.frontier)
	ch._scenes.clear()
	ch._causes.clear()
	ch._twists.clear()
	var town: String = w.s.settlements.keys()[0]
	var n := 0
	for id: String in w.s.agents:
		if w.s.agents[id].role != "child" and n < 6:
			w.s.agents[id].at = town
			w.s.agents[id].state = "idle"
			w.s.agents[id].name = "Person %s" % "ABCDEF"[n]
			n += 1
	var seen := {}
	var scenes := {}
	var bad := []
	var odd_form := RegEx.create_from_string("[{}~+|]|  |\\b(\\w+) \\1\\b|,,|\\.\\.|,\\.")
	for i in 4000:
		w.s.chances.last.clear()
		for a: Dictionary in w.s.agents.values():
			if a.state == "injured":
				a.state = "idle"
		var e := ch.happen(town)
		if e.is_empty():
			continue
		seen[e.text] = true
		scenes[e.what] = true
		if odd_form.search(e.text) != null:
			bad.append(e.text)
		if i % 400 == 0:
			print("  [%s] %s" % [e.tone, e.text])
	check(seen.size() > 3900, "4000 in one town, hardly two alike: %d" % seen.size())
	check(scenes.size() == ch._scenes.size(), "every scene came up: %d of %d" % [scenes.size(), ch._scenes.size()])
	check(bad.is_empty(), "every one reads as a sentence: %s" % [bad.slice(0, 5)])
	# In a living year, at the slider's pace; people feel it; the same scene keeps away.
	var counts := []
	for ev in [0.0, 1.0, 3.0]:
		sv.handle("POST", "/w/c2/create", {}, { "world": "continent", "seed": 4 })
		var w2: LifeWorld = sv.worlds["c2"]
		(w2.module("macros") as LifeMacros).set_values({ "events": ev })
		w2.advance_days(60)
		counts.append(w2.s.events.filter(func(e): return e.kind == "chance").size())
		if ev == 3.0:
			var es: Array = w2.s.events.filter(func(e): return e.kind == "chance")
			check(es.any(func(e): return e.has("agent") and w2.s.agents.has(e.agent)), "they happen to people who live there")
			check(["good", "bad", "odd"].all(func(t): return es.any(func(e): return e.tone == t)), "good, bad and strange")
	check(counts[0] == 0 and counts[1] > 10 and counts[2] > counts[1] * 2, "the Events slider: %s" % [counts])
	var luck := []
	for l in [0.3, 3.0]:
		(w.module("macros") as LifeMacros).set_values({ "luck": l })
		var good := 0
		for i in 400:
			if ch._tone(town, LifeKitDice.rng(["t", i])) == "good":
				good += 1
		luck.append(good)
	check(luck[1] > luck[0] * 3, "the Luck slider: %s good of 400" % [luck])
	var r := sv.handle("POST", "/w/c1/chance", {}, { "place": town, "tone": "good" })
	check(r[0] == 200 and r[1].tone == "good" and r[1].text != "", "the GM asks for one: %s" % [r[1]])
	check(sv.handle("POST", "/w/c1/chance", {}, { "place": "nowhere" })[0] == 400, "no such town")
	print("chances: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
