extends SceneTree
## Ready hooks and town history (addons/auto_life_world_kit/life_hooks.gd) through the sidecar, on the big continent.
## Run: bash test.sh tests/test_hooks.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-hooks-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/h1/create", {}, { "world": "continent", "seed": 7 })[0] == 200, "the continent is made")
	var w: LifeWorld = sv.worlds["h1"]
	var r := sv.handle("GET", "/w/h1/hooks", {}, {})
	check(r[0] == 200 and r[1].hooks is Array, "hooks answer on day 0")
	var hk: Array = r[1].hooks
	# The continent starts with relics known or found and two sides that seek them.
	var relic := hk.filter(func(h): return h.kind == "relic")
	check(not relic.is_empty(), "relics that sides want are hooks (%d)" % relic.size())
	check(relic.all(func(h): return h.who.size() >= 2 or (h.who.size() >= 1 and h.text.contains("race"))), "a relic hook names who wants it")
	check(hk.all(func(h): return not h.text.contains("relic_") and not h.text.contains("PLACEHOLDER")), "hook texts say names, not ids: %s" % (hk[0].text if not hk.is_empty() else ""))
	check(hk.all(func(h): return h.has("place_name") and h.has("who_names") and h.has("stakes")), "each hook has its place, people and stakes")
	# A hidden relic is never a hook; a relic no side knows of isn't either.
	check(not hk.any(func(h): return h.id == "relic:relic_moraltar" and w.s.relics.relic_moraltar.state == "hidden"), "a hidden relic is no hook")
	# Run on: items get made, change hands and fall; claimants come of age.
	sv.handle("POST", "/w/h1/advance", {}, { "days": 150 })
	hk = sv.handle("GET", "/w/h1/hooks", {}, {})[1].hooks
	var kinds := {}
	for h in hk:
		kinds[h.kind] = int(kinds.get(h.kind, 0)) + 1
	print("  after 150 days: ", kinds)
	check(kinds.size() >= 2, "more than one kind of hook after 150 days: %s" % [kinds])
	check(hk.filter(func(h): return h.kind == "claimant").size() <= LifeHooks.MAX_CLAIMANTS, "claimants are kept to a few")
	for h in hk.filter(func(h): return h.kind == "claimant"):
		var who: String = h.who[0]
		check(w.agents.alive(who) and w.lineage.claims(who).size() > 0, "a claimant is alive and has a claim: %s" % h.text)
		break
	for h in hk.filter(func(h): return h.kind in ["lost", "plunder"]):
		check(not h.title.contains("PLACEHOLDER") and h.title != "", "an item has a name: %s" % h.title)
		break
	var only: Array = sv.handle("GET", "/w/h1/hooks", { "kind": "relic" }, {})[1].hooks
	check(only.all(func(h): return h.kind == "relic"), "hooks can be asked for by kind")
	# Town history.
	var town := ""
	for p: String in w.s.settlements:
		if not w.s.settlements[p].get("owners", []).is_empty():
			town = p
			break
	if town == "":
		town = w.s.settlements.keys()[0]
	var hs: Array = sv.handle("GET", "/w/h1/history", { "place": town }, {})
	check(hs[0] == 200 and hs[1].place_name != "" and hs[1].lore is Array and hs[1].changes_of_hands is Array and hs[1].big_events is Array, "a town's history answers: %s" % [hs[1].keys()])
	if not hs[1].changes_of_hands.is_empty():
		var o: Dictionary = hs[1].changes_of_hands[0]
		check(o.to != "" and not o.to.contains("_"), "a change of hands says who took it, by name: %s" % [o])
	check(sv.handle("GET", "/w/h1/history", { "place": "atlantis" }, {})[0] == 400, "an unknown place is refused")
	print("test_hooks: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
