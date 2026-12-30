extends SceneTree
## Fronts (addons/auto_life_world_kit/life_fronts.gd) through the sidecar, on the small vale and the continent.
## Run: bash test.sh tests/test_fronts.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-fronts-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/f1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["f1"]
	sv.handle("POST", "/w/f1/plots/add", {}, { "leader": "reeve", "members": ["captain"], "goal": { "kind": "kill", "target": "king" }, "days": 60, "recruit": false })
	var fr: Array = sv.handle("GET", "/w/f1/fronts", {}, {})[1].fronts
	check(fr.size() >= 1 and fr.size() <= 3, "at most three fronts: %d" % fr.size())
	var plot := fr.filter(func(f): return f.kind == "plot")
	check(plot.size() == 1, "the plot is a front")
	if plot.size() == 1:
		var f: Dictionary = plot[0]
		check(f.impulse.begins_with("to kill") and f.cast.size() == 2 and f.portents.size() >= 1 and f.doom != "" and f.stakes.ends_with("?"), "with impulse, cast, portents, doom and stakes: %s" % [f])
		check(not f.name.contains("_") and not f.doom.contains("_"), "in names")
		var before := float(w.s.conspiracies.plots.values()[0].progress)
		var r := sv.handle("POST", "/w/f1/front", {}, { "id": f.id })
		check(r[0] == 200 and float(w.s.conspiracies.plots.values()[0].progress) > before + 0.1, "the GM advances a portent: %s" % [r[1]])
		check(w.module("director").log_of(5).any(func(l): return str(l.kind) == "advance"), "the GM's hand logs it")
	check(sv.handle("POST", "/w/f1/front", {}, { "id": "plot:nope" })[0] == 400, "an unknown front is refused")
	# The continent: wars and risings make fronts too.
	sv.handle("POST", "/w/c1/create", {}, { "world": "continent", "seed": 7 })
	sv.handle("POST", "/w/c1/advance", {}, { "days": 60 })
	var cf: Array = sv.handle("GET", "/w/c1/fronts", { "count": "5" }, {})[1].fronts
	check(cf.size() >= 1 and cf.all(func(f): return f.kind in ["plot", "rising", "group", "war"]), "the continent's fronts: %s" % [cf.map(func(f): return f.name)])
	var war := cf.filter(func(f): return f.kind == "war")
	if not war.is_empty():
		check(sv.handle("POST", "/w/c1/front", {}, { "id": war[0].id })[0] == 400, "a war can't be moved on by hand")
	check(cf.all(func(f): return f.has("can_advance") and (f.kind != "war" or not f.can_advance)), "each front says if it can be pressed; a war never")
	print("test_fronts: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
