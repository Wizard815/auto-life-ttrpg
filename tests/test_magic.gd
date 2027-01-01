extends SceneTree
## Magic in the world (addons/auto_life_world_kit/life_magic.gd) and the Magic feel slider, through the sidecar.
## Run: bash test.sh tests/test_magic.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _auras(seed: int, magic: float) -> int:
	var d := LifeWorld.load_world_dir("res://worlds/continent")
	d.seed = seed
	d.macros = { "magic": magic }
	d.magic = {}
	var w := LifeWorld.new(d)
	LifeKit.attach(w)
	return (w.module("magic") as LifeMagic).view().size()


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-magic-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/g1/create", {}, { "world": "continent", "seed": 7 })[0] == 200, "the continent is made")
	var w: LifeWorld = sv.worlds["g1"]
	var rep: Array = sv.handle("GET", "/w/g1/status", {}, {})[1].report
	check(rep.any(func(r): return r.feature == "magic" and r.state == "on"), "the kit report has magic on")
	var v: Dictionary = sv.handle("GET", "/w/g1/magic", {}, {})[1]
	check(v.auras.size() >= 1 and v.auras.all(func(a): return a.aura in LifeMagic.KINDS and a.level >= 1 and a.level <= 7), "a few places hold old power: %s" % [v.auras.map(func(a): return "%s %s %d" % [a.place_name, a.aura, a.level])])
	check(v.auras.any(func(a): return a.aura in ["holy", "infernal"] and str(a.place).begins_with("relic_")), "a held relic makes its place holy or infernal")
	check(v.misfires.size() == 12, "the kit's own misfire table")
	# More magic, more auras (same seed).
	var low := _auras(7, 0.2)
	var high := _auras(7, 2.0)
	check(high > low, "the Magic slider: %d auras at 0.2, %d at 2" % [low, high])
	# At a place: the misfire chance.
	var place: String = v.auras[0].place
	var at: Dictionary = sv.handle("GET", "/w/g1/magic", { "place": place }, {})[1]
	check(at.level >= 1 and at.misfire > 0.0 and at.d20 >= 1 and at.place_name != "", "a spell cast there may misfire: %s" % [at])
	var plain := ""
	for p: String in w.map.places:
		if w.map.kind_of(p) == "town" and (w.module("magic") as LifeMagic).at(p).level == 0:
			plain = p
			break
	check(plain == "" or sv.handle("GET", "/w/g1/magic", { "place": plain }, {})[1].misfire == 0.0, "a plain town has no aura")
	var misfired := 0
	for i in 40:
		var r: Dictionary = sv.handle("POST", "/w/g1/misfire", {}, { "place": place, "who": "caster %d" % i })[1]
		if r.misfired:
			misfired += 1
			check(LifeMagic.MISFIRES.has(r.effect), "a misfire says what happens")
	check(misfired > 0 and misfired < 40, "some spells misfire there, not all (%d of 40)" % misfired)
	check(sv.handle("POST", "/w/g1/misfire", {}, { "place": "atlantis" })[0] == 400, "an unknown place is refused")
	# Surges over time; strong auras grow.
	var n1: int = sv.handle("GET", "/w/g1/magic", {}, {})[1].auras.size()
	sv.handle("POST", "/w/g1/macros", {}, { "values": { "magic": 2.0 } })
	var n2: int = sv.handle("GET", "/w/g1/magic", {}, {})[1].auras.size()
	check(n2 > n1, "turning Magic up in a living world wakes more places (%d -> %d)" % [n1, n2])
	sv.handle("POST", "/w/g1/macros", {}, { "values": { "magic": 0.2 } })
	var n3: int = sv.handle("GET", "/w/g1/magic", {}, {})[1].auras.size()
	check(n3 < n1, "and turning it down lets them fade (%d)" % n3)
	sv.handle("POST", "/w/g1/macros", {}, { "values": { "magic": 2.0 } })
	sv.handle("POST", "/w/g1/advance", {}, { "days": 120 })
	var surges: Array = w.s.events.filter(func(e): return e.kind == "magic_surge")
	check(not surges.is_empty(), "auras stir now and then: %d surges, e.g. %s" % [surges.size(), surges[0].text if not surges.is_empty() else ""])
	var pl: Array = sv.handle("GET", "/w/g1/events", { "who": "gm", "limit": "500" }, {})[1].events.filter(func(e): return e.kind == "magic_surge")
	check(pl.all(func(e): return not str(e.text).contains("_")), "surge news says names: %s" % (pl[0].text if not pl.is_empty() else ""))
	var hk: Array = sv.handle("GET", "/w/g1/hooks", { "kind": "aura" }, {})[1].hooks
	check(hk.all(func(h): return h.kind == "aura" and h.text.contains("aura")), "strong auras are hooks: %s" % [hk.map(func(h): return h.text)])
	# By hand.
	var d := LifeWorld.load_json("res://tests/data/fantasy_vale.json")
	d.magic = { "auras": [{ "place": "millbrook", "kind": "fey", "level": 4 }, { "place": "nowhere", "level": 2 }] }
	var w2 := LifeWorld.new(d)
	LifeKit.attach(w2)
	var m2 := w2.module("magic") as LifeMagic
	check(m2.view().size() == 1 and m2.at("millbrook").aura == "fey" and m2.at("millbrook").level == 4, "a world can set its auras by hand")
	print("test_magic: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
