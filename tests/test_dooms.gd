extends SceneTree
## Dooms wait for the GM (addons/auto_life_world_kit/life_dooms.gd; GET/POST dooms, POST doom): with hold on, a plot
## about to strike stops at the brink until the GM lets it happen or holds it back. Off by default.
## Run: bash test.sh tests/test_dooms.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _plot(w: LifeWorld) -> Dictionary:
	return w.s.conspiracies.plots.values()[-1]


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-dooms-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/m1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["m1"]
	var v: Dictionary = sv.handle("GET", "/w/m1/dooms", {}, {})[1]
	check(not v.hold and v.waiting.is_empty() and not w.s.has("dooms"), "off by default, and nothing in the state until used")
	check(sv.handle("POST", "/w/m1/dooms", {}, { "hold": true })[1].hold, "the GM turns hold on")
	sv.handle("POST", "/w/m1/plots/add", {}, { "leader": "reeve", "members": ["captain"], "goal": { "kind": "kill", "target": "king" }, "days": 8, "recruit": false })
	sv.handle("POST", "/w/m1/advance", {}, { "days": 15 })
	v = sv.handle("GET", "/w/m1/dooms", {}, {})[1]
	check(v.waiting.size() == 1 and str(v.waiting[0].id).begins_with("plot:") and not str(v.waiting[0].text).contains("_"), "the plot waits at the brink: %s" % [v])
	check(_plot(w).state == "plotting" and w.agents.alive("king"), "and has not struck")
	check(w.s.events.any(func(e): return e.kind == "doom_waiting" and e.vis == ["gm"]), "the GM hears it waits (only the GM)")
	var n: int = w.s.events.filter(func(e): return e.kind == "doom_waiting").size()
	sv.handle("POST", "/w/m1/advance", {}, { "days": 5 })
	check(w.s.events.filter(func(e): return e.kind == "doom_waiting").size() == n, "it says so once, not every day")
	# Hold it back: the plot loses its moment.
	var r := sv.handle("POST", "/w/m1/doom", {}, { "id": v.waiting[0].id, "go": false })
	check(r[0] == 200 and absf(float(_plot(w).progress) - 0.75) < 0.01 and r[1].waiting.is_empty(), "held back: %s" % [r[1]])
	check(sv.handle("POST", "/w/m1/doom", {}, { "id": v.waiting[0].id, "go": true })[0] == 400, "nothing waits by that id now")
	sv.handle("POST", "/w/m1/advance", {}, { "days": 10 })
	v = sv.handle("GET", "/w/m1/dooms", {}, {})[1]
	check(v.waiting.size() == 1, "it readies itself and waits again")
	# Let it happen.
	check(sv.handle("POST", "/w/m1/doom", {}, { "id": v.waiting[0].id, "go": true })[0] == 200, "the GM lets it happen")
	sv.handle("POST", "/w/m1/advance", {}, { "days": 1 })
	check(_plot(w).state != "plotting", "the plot strikes the next day: %s" % _plot(w).state)
	check(w.module("director").log_of(10).any(func(l): return str(l.kind) == "doom"), "the GM's hand logs the answers")
	# Turning hold off lets whatever waits go ahead.
	sv.handle("POST", "/w/m1/plots/add", {}, { "leader": "jarl", "members": [], "goal": { "kind": "kill", "target": "trader_1" }, "days": 8, "recruit": false })
	sv.handle("POST", "/w/m1/advance", {}, { "days": 15 })
	check(sv.handle("GET", "/w/m1/dooms", {}, {})[1].waiting.size() == 1, "a second plot waits")
	check(sv.handle("POST", "/w/m1/dooms", {}, { "hold": false })[1].waiting.is_empty(), "hold off: nothing waits")
	sv.handle("POST", "/w/m1/advance", {}, { "days": 1 })
	check(_plot(w).state != "plotting", "and the plot goes ahead: %s" % _plot(w).state)
	# A go that was never used doesn't pass a doom much later, or once hold is turned on again.
	LifeDooms.set_hold(w, true)
	w.s.dooms.go["group:x"] = w.day() - 30
	check(LifeDooms.held(w, "group:x", "group", "x rises"), "an old go is spent")
	LifeDooms.set_hold(w, false)
	w.s.dooms.go["group:y"] = w.day()
	LifeDooms.set_hold(w, true)
	check(LifeDooms.held(w, "group:y", "group", "y rises"), "hold turned on again holds everything")
	print("test_dooms: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
