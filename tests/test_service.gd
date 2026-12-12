extends SceneTree
## The sidecar's requests (server/life_service.gd), without sockets. Run: bash test.sh tests/test_service.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var dir := OS.get_user_data_dir().path_join("test-life-%d" % Time.get_ticks_usec())
	var sv := LifeService.new(dir)
	var r := sv.handle("GET", "/health", {}, {})
	check(r[0] == 200 and r[1].ok and r[1].worlds.is_empty(), "health answers, no worlds yet")
	check(sv.handle("GET", "/w/t1/status", {}, {})[0] == 404, "an unknown world is a 404")
	check(sv.handle("POST", "/w/../x/create", {}, {})[0] == 404 and sv.handle("POST", "/w/a b/create", {}, {})[0] == 400, "bad world ids are refused")
	check(sv.handle("POST", "/w/t1/create", {}, { "world": "nowhere" })[0] == 400, "an unknown built-in world is refused")
	var d := LifeWorld.load_json("res://tests/data/fantasy_vale.json")
	d.arcs = [
		{ "id": "open", "beats": [{ "id": "b", "day": 2, "text": "a fair at kingsreach", "place": "kingsreach" }] },
		{ "id": "cult", "secret": true, "beats": [{ "id": "b", "day": 3, "text": "the cult meets", "place": "kingsreach" }, { "id": "c", "day": 300, "text": "the summoning" }] }]
	r = sv.handle("POST", "/w/t1/create", {}, { "data": d, "seed": 5 })
	check(r[0] == 200 and r[1].day == 0, "a world is made from data")
	check(r[1].report.any(func(x): return x.feature == "arcs" and x.state in ["on", "partly on"]), "with the kit attached (arcs on)")
	r = sv.handle("POST", "/w/t1/advance", {}, { "days": 10 })
	check(r[0] == 200 and r[1].day == 10 and r[1].events > 0, "advance moves the world on: %s" % [r[1]])
	var gm: Array = sv.handle("GET", "/w/t1/events", { "who": "gm", "limit": "500" }, {})[1].events
	var pl: Array = sv.handle("GET", "/w/t1/events", { "who": "main,acc1", "limit": "500" }, {})[1].events
	var kinds_gm := gm.filter(func(e): return e.get("arc", "") == "cult")
	var kinds_pl := pl.filter(func(e): return e.get("arc", "") == "cult")
	check(not kinds_gm.is_empty() and kinds_pl.is_empty(), "the GM sees the secret cult's news; players don't")
	check(pl.any(func(e): return e.get("arc", "") == "open"), "players see a public arc's news")
	check(gm.all(func(e): return not e.keys().any(func(k): return str(k).begins_with("_"))), "engine-internal keys never leave the sidecar")
	r = sv.handle("POST", "/w/t1/learn", {}, { "arc": "cult", "who": "main" })
	check(r[0] == 200 and r[1].known_by == ["main"], "a party can learn of a secret arc")
	r = sv.handle("POST", "/w/t1/push", {}, { "arc": "cult", "beat": "c", "deed": 1.0, "relevance": "beat", "by": "main" })
	check(r[0] == 200 and float(r[1].hold) < 1.0, "a players' deed pushes a beat: hold %s" % r[1].get("hold"))
	check(sv.handle("POST", "/w/t1/push", {}, { "arc": "nope", "beat": "c" })[0] == 404, "an unknown arc is a 404")
	r = sv.handle("GET", "/w/t1/digest", { "place": "kingsreach", "since_day": "0", "who": "main" }, {})
	check(r[0] == 200 and r[1].digest is Array, "a digest for a place: %d lines" % r[1].get("digest", []).size())
	check(sv.handle("GET", "/w/t1/digest", { "place": "atlantis" }, {})[0] == 400, "a digest for an unknown place is refused")
	r = sv.handle("GET", "/w/t1/status", {}, {})
	check(r[0] == 200 and r[1].arcs.size() == 2 and r[1].date != "", "status: date and arcs")
	# Saved after every change: a fresh service on the same folder goes on exactly as the running one.
	sv.handle("POST", "/w/t1/advance", {}, { "days": 5 })
	var again := LifeService.new(dir)
	check(again.handle("GET", "/health", {}, {})[1].worlds == ["t1"], "the world is kept on disk")
	check(again.handle("GET", "/w/t1/status", {}, {})[1].day == 15, "a fresh service loads it from disk, at the same day")
	sv.handle("POST", "/w/t1/advance", {}, { "days": 40 })
	again.handle("POST", "/w/t1/advance", {}, { "days": 40 })
	check((sv.worlds.t1 as LifeWorld).to_bytes() == (again.worlds.t1 as LifeWorld).to_bytes(), "a reloaded world goes on exactly the same")
	check(sv.handle("POST", "/w/t1/create", {}, { "world": "vale", "seed": 2 })[0] == 200, "a built-in world can be made too (and replaces the old one)")
	check(sv.handle("POST", "/w/t1/delete", {}, {})[0] == 200 and sv.handle("GET", "/w/t1/status", {}, {})[0] == 404, "a world can be deleted")
	check(LifeService.may_know({ "vis": ["gm", "party:main"] }, ["main"]) and not LifeService.may_know({ "vis": ["gm"] }, ["main"]) and LifeService.may_know({}, []), "may_know: parties, the GM, and events everyone may know")
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
