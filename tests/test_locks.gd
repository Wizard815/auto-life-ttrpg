extends SceneTree
## The GM's locks (LifeCanon.lock/unlock, GET locks, POST lock/unlock): the world can't kill a locked person or ruin a
## locked place, they last through a reload, and the GM lifts them.
## Run: bash test.sh tests/test_locks.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var dir := OS.get_user_data_dir().path_join("test-locks-%d" % Time.get_ticks_usec())
	var sv := LifeService.new(dir)
	check(sv.handle("POST", "/w/k1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["k1"]
	var cn := w.module("canon") as LifeCanon
	check(cn != null, "world rules are on in a new world")
	var who := ""
	for id: String in w.s.agents:
		if str(w.s.agents[id].get("name", "")) != "" and w.s.agents[id].get("state", "") != "dead":
			who = id
			break
	var town: String = w.s.settlements.keys()[0]
	check(w.allows("death", { "agent": who }), "before a lock, %s may die" % who)
	var r := sv.handle("POST", "/w/k1/lock", {}, { "who": who, "text": "needed for act two" })
	check(r[0] == 200 and r[1].locks.size() == 1 and r[1].locks[0].gm and r[1].locks[0].name != "", "the GM locks a person: %s" % [r])
	check(not w.allows("death", { "agent": who }), "the world can't kill a locked person")
	var by_player := [true]
	cn.as_player(func(): by_player[0] = w.allows("death", { "agent": who }))
	check(not by_player[0], "a law lock holds against players too")
	sv.handle("POST", "/w/k1/lock", {}, { "who": who, "mode": "players_only" })
	check(sv.handle("GET", "/w/k1/locks", {}, {})[1].locks.size() == 1, "a second lock replaces the first")
	check(not w.allows("death", { "agent": who }), "players_only: the world still can't")
	cn.as_player(func(): by_player[0] = w.allows("death", { "agent": who }))
	check(by_player[0], "players_only: players can")
	check(sv.handle("POST", "/w/k1/lock", {}, { "place": town })[0] == 200 and not w.allows("ruin", { "place": town }), "a locked town can't be ruined")
	check(sv.handle("POST", "/w/k1/lock", {}, { "who": "nobody_at_all" })[0] == 400, "no such person: refused")
	check(sv.handle("POST", "/w/k1/lock", {}, { "who": who, "mode": "sometimes" })[0] == 400, "an unknown mode: refused")
	check(sv.handle("POST", "/w/k1/lock", {}, { "place": town, "against": ["death"] })[0] == 400, "a town is locked against ruin only")
	check(sv.handle("POST", "/w/k1/lock", {}, {})[0] == 400, "nothing to lock: refused")
	sv.handle("POST", "/w/k1/advance", {}, { "days": 3 })
	# Through a reload: a new service reads the saved world.
	var sv2 := LifeService.new(dir)
	var l2: Array = sv2.handle("GET", "/w/k1/locks", {}, {})[1].locks
	check(l2.size() == 2, "the locks last through a reload: %s" % [l2])
	var w2: LifeWorld = sv2.worlds["k1"]
	check(not w2.allows("death", { "agent": who }), "and still hold")
	check(sv2.handle("POST", "/w/k1/unlock", {}, { "id": who })[0] == 200 and w2.allows("death", { "agent": who }), "the GM lifts a lock")
	check(sv2.handle("POST", "/w/k1/unlock", {}, { "id": who })[0] == 404, "lifting it twice: no such lock")
	# The GM's own hand can still force past a lock.
	sv2.handle("POST", "/w/k1/lock", {}, { "who": who })
	var forced := sv2.handle("POST", "/w/k1/director/act", {}, { "kind": "death", "args": { "agent": who, "force": true }, "why": "the GM's choice" })
	check(forced[0] == 200 and forced[1].ok and w2.s.agents[who].state in ["dead", "faded"], "the GM's Director can force past a lock: %s %s" % [forced, w2.s.agents[who].state])
	var plain := sv2.handle("POST", "/w/k1/director/act", {}, { "kind": "death", "args": { "agent": "reeve" }, "why": "x" })
	check(plain[0] in [200, 400], "a death on someone else still works the usual way")
	# A world saved before world rules were on loads with no canon state: locking still works.
	w2.s.erase("canon")
	check(sv2.handle("POST", "/w/k1/lock", {}, { "place": town })[0] == 200 and not w2.allows("ruin", { "place": town }), "an older save can be locked too")
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
