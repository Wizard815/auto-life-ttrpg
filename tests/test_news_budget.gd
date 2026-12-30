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
	print("test_news_budget: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
