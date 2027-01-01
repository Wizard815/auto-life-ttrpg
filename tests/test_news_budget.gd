extends SceneTree
## The news budget (addons/auto_life_world_kit/life_news_budget.gd) on the continent: GET events?budget=N.
## Run: bash test.sh tests/test_news_budget.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-budget-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/c1/create", {}, { "world": "continent", "seed": 7 })
	sv.handle("POST", "/w/c1/advance", {}, { "days": 20 })
	var all: Array = sv.handle("GET", "/w/c1/events", { "who": "gm", "since_day": "10", "limit": "500" }, {})[1].events
	var cut: Array = sv.handle("GET", "/w/c1/events", { "who": "gm", "since_day": "10", "limit": "500", "budget": "6" }, {})[1].events
	var per_day := {}
	var per_region := {}
	for e in cut:
		per_day[e.day] = int(per_day.get(e.day, 0)) + 1
		var k := "%d|%s" % [e.day, e.get("region", "")]
		per_region[k] = int(per_region.get(k, 0)) + 1
	check(all.size() > cut.size() * 2, "the budget says much less: %d of %d" % [cut.size(), all.size()])
	check(per_day.values().all(func(n): return n <= 6), "at most 6 a day: %s" % [per_day])
	check(per_region.values().all(func(n): return n <= 1), "at most 1 a day from a region (6 / 4)")
	check(cut.any(func(e): return int(e.get("merged", 0)) > 1 and str(e.text).contains("more like it")), "the same news merged: %s" % [cut.filter(func(e): return e.has("merged")).map(func(e): return e.text).slice(0, 2)])
	check(cut.all(func(e): return not str(e.text).contains("_")), "in names")
	for i in range(1, cut.size()):
		if int(cut[i].id) > int(cut[i - 1].id):
			check(false, "newest first")
			break
	var top_day := {}
	for e in all:
		if float(e.get("salience", 0)) > float(top_day.get(e.day, {}).get("salience", -1)):
			top_day[e.day] = e
	check(top_day.keys().all(func(d): return cut.any(func(e): return e.day == d and float(e.salience) >= float(top_day[d].salience))), "each day's biggest news is kept")
	check(sv.handle("GET", "/w/c1/events", { "who": "gm", "since_day": "10", "limit": "3", "budget": "6" }, {})[1].events.size() == 3, "limit still counts")
	# The same line day after day gives way to other news; with nothing else to say it is still said.
	var raid := func(d: int, i: int) -> Dictionary: return { "id": i, "day": d, "kind": "raid", "region": "west", "text": "wolves raid Oakby", "salience": 0.6 }
	var few := LifeNewsBudget.trim([raid.call(3, 5), { "id": 4, "day": 2, "kind": "feast", "region": "east", "text": "a feast at Elmby", "salience": 0.5 }, raid.call(2, 3), raid.call(1, 1)], 1)
	check(few.map(func(e): return e.kind) == ["raid", "feast", "raid"] and not few[0].has("_line"), "a stale line gives way: %s" % [few])
	# "Meanwhile...": what reached the party since the session mark, a few lines, never the GM's secrets.
	sv.handle("POST", "/w/c1/session", {}, {})
	sv.handle("POST", "/w/c1/advance", {}, { "days": 15 })
	var w: LifeWorld = sv.worlds["c1"]
	var town: String = w.factions.settlements_of(w.s.factions.keys()[0])[0]
	var mw: Dictionary = sv.handle("GET", "/w/c1/meanwhile", { "who": "main", "place": town }, {})[1]
	check(mw.lines.size() >= 1 and mw.lines.size() <= 7 and str(mw.text).begins_with("Meanwhile..."), "a few lines to read: %s" % [mw.text])
	var by_id := {}
	for e in w.s.events:
		by_id[int(e.id)] = e
	check(mw.lines.all(func(l): return by_id.has(int(l.id)) and int(by_id[int(l.id)].day) >= 20 and LifeService.may_hear(w, by_id[int(l.id)], ["main"], town)), "only what the party could hear, since the mark")
	check(mw.lines.all(func(l): return not str(l.text).contains("_")), "in names")
	print("test_news_budget: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
