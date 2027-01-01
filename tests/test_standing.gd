extends SceneTree
## The party's standing with each side (addons/auto_life_world_kit/life_standing.gd) through the sidecar, on the vale.
## Run: bash test.sh tests/test_standing.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-standing-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/s1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	var w: LifeWorld = sv.worlds["s1"]
	var rep: Array = sv.handle("GET", "/w/s1/status", {}, {})[1].report
	check(rep.any(func(r): return r.feature == "standing" and r.state == "on"), "the kit report has standing on")
	check(sv.handle("GET", "/w/s1/standing", {}, {})[1].sides.is_empty(), "no standing with anyone at first")
	check(LifeStanding.band(0) == "ignored" and LifeStanding.band(5) == "liked" and LifeStanding.band(-15) == "hated" and LifeStanding.band(-30) == "hunted" and LifeStanding.band(30) == "revered", "the bands")
	# A deed against the goblins: the goblins' enemies at war with them are pleased (half).
	var foes: Array = w.factions.enemies_of("goblins")
	var r := sv.handle("POST", "/w/s1/standing/deed", {}, { "target": "goblins", "size": "huge", "good": false, "why": "burned the goblin warren" })
	check(r[0] == 200 and r[1].moved[0].moved.size() >= 1, "a deed is recorded: %s" % [r[1]])
	var m := w.module("standing") as LifeStanding
	check(m.points("main", "goblins") == -5, "a huge deed against a side is -5 (%d)" % m.points("main", "goblins"))
	check(foes.is_empty() or foes.all(func(f): return m.points("main", f) == 2), "its enemies at war with it like the party more, by half (%s)" % [foes.map(func(f): return m.points("main", f))])
	# Small deeds only go so far.
	for i in 20:
		m.deed("main", "crown", "minor", true, "small kindness %d" % i)
	check(m.points("main", "crown") == 14, "minor deeds stop at the top of liked (%d)" % m.points("main", "crown"))
	m.deed("main", "crown", "major", true, "saved the reeve")
	check(m.points("main", "crown") == 16, "a major deed goes on into admired (%d)" % m.points("main", "crown"))
	m.deed("main", "crown", "minor", false, "a rude word")
	check(m.points("main", "crown") == 15, "a minor deed against still counts down")
	# A person or a town is their side.
	var person := ""
	for a: Dictionary in w.s.agents.values():
		if str(a.get("faction", "")) == "crown" and a.get("state", "") != "dead":
			person = a.id
			break
	sv.handle("POST", "/w/s1/standing/deed", {}, { "target": person, "size": "minor", "good": true, "why": "a small help" })
	check(m.points("main", "crown") == 15, "a minor deed doesn't lift admired any higher")
	sv.handle("POST", "/w/s1/standing/deed", {}, { "target": person, "size": "major", "good": true, "why": "helped them" })
	check(m.points("main", "crown") == 17, "a deed for a person counts for their side (%d)" % m.points("main", "crown"))
	check(w.agents.opinion(person, "party:main") >= 20.0, "and the person remembers it (%s)" % w.agents.opinion(person, "party:main"))
	# The after-session form: many deeds at once.
	r = sv.handle("POST", "/w/s1/standing/deeds", {}, { "party": "main", "deeds": [{ "target": "rebels", "size": "major", "good": false, "why": "turned in a rebel" }, { "target": "goblins", "size": "major", "good": false, "why": "killed the chief" }] })
	check(r[0] == 200 and r[1].moved.size() == 2, "the after-session form takes many deeds")
	check(sv.handle("POST", "/w/s1/standing/deeds", {}, { "deeds": [{ "target": "dragons" }] })[0] == 400, "an unknown target is refused")
	check(sv.handle("POST", "/w/s1/standing/deed", {}, { "target": "crown", "size": "enormous" })[0] == 400, "an unknown size is refused")
	var v: Dictionary = sv.handle("GET", "/w/s1/standing", {}, {})[1]
	var crown: Dictionary = v.sides.filter(func(x): return x.side == "crown")[0]
	check(crown.band == "admired" and crown.side_name != "" and crown.log.size() <= 10 and crown.log.any(func(l): return l.why == "helped them"), "the view: band, name and the reasons: %s" % [crown.log])
	# Hated: the world answers within some weeks; strong standing doesn't fade, weak does.
	for i in 3:
		m.deed("main", "goblins", "huge", false, "more burning")
	check(LifeStanding.band(m.points("main", "goblins")) == "hated", "the goblins hate the party (%d)" % m.points("main", "goblins"))
	var before := m.points("main", "rebels")
	sv.handle("POST", "/w/s1/advance", {}, { "days": 70 })
	var answers: Array = w.s.events.filter(func(e): return e.kind in ["party_hunted", "party_offer"])
	check(not answers.is_empty(), "the world answers: %s" % [answers.map(func(e): return e.text)])
	check(answers.all(func(e): return e.vis == ["gm"]), "answers are the GM's to use")
	check(m.points("main", "crown") >= 17, "strong standing stays (%d)" % m.points("main", "crown"))
	check(absi(m.points("main", "rebels")) < absi(before) or before == 0, "weak standing fades toward nothing (%d -> %d)" % [before, m.points("main", "rebels")])
	check(w.reputation_of("main", "crown") == float(m.points("main", "crown")), "the engine's reputation follows")
	var pl: Array = sv.handle("GET", "/w/s1/events", { "who": "main", "limit": "500" }, {})[1].events
	check(not pl.any(func(e): return e.kind in ["standing", "party_hunted", "party_offer"]), "players don't hear the GM's standing news")
	# Heat and Wanted: crimes against the crown's law, in a town it holds now.
	var ct: Array = w.factions.settlements_of("crown")
	var ctown := str(ct[0]) if not ct.is_empty() else ""
	var hr := sv.handle("POST", "/w/s1/standing/deeds", {}, { "party": "main", "deeds": [
		{ "target": "crown", "size": "huge", "good": false, "why": "robbed the tax cart", "crime": true, "where": ctown },
		{ "target": "crown", "size": "huge", "good": false, "why": "broke a man out of the gaol", "crime": true },
		{ "target": "crown", "size": "minor", "good": false, "why": "struck a guard", "crime": true }] })
	check(hr[0] == 200 and int(hr[1].moved[2].heat.wanted) == 1 and int(hr[1].moved[2].heat.heat) == 0, "9 heat is one Wanted level: %s" % [hr[1].moved.map(func(x): return x.heat)])
	check(w.s.events.any(func(e): return e.kind == "party_wanted" and e.vis == ["gm"]), "the GM hears the party is wanted")
	var cv: Dictionary = sv.handle("GET", "/w/s1/standing", {}, {})[1].sides.filter(func(x): return x.side == "crown")[0]
	check(int(cv.wanted) == 1 and cv.label == "on notice", "the view shows it: %s" % [cv])
	sv.handle("POST", "/w/s1/advance", {}, { "days": 15 })
	check(w.s.events.any(func(e): return e.kind == "wanted_notice" and e.vis == ["all"]), "notices go up at the crown's gates, where anyone sees them")
	sv.handle("POST", "/w/s1/advance", {}, { "days": 50 })
	check(m.heat_of("main", "crown").wanted == 0, "60 quiet days and the hunt cools")
	check(sv.handle("POST", "/w/s1/standing/deed", {}, { "target": "crown", "size": "minor", "good": true, "why": "paid a fine" })[1].moved[0].heat.is_empty(), "a deed that is no crime makes no heat")
	# Renown: every deed counts, good or bad; tiers are news.
	var rv: Dictionary = sv.handle("GET", "/w/s1/standing", {}, {})[1].renown
	check(int(rv.points) > 50 and int(rv.tier) >= 1 and rv.label != "unknown" and int(rv.next) > int(rv.points), "the party's renown: %s" % [rv])
	check(w.s.events.any(func(e): return e.kind == "party_renown"), "a new tier is news for the GM")
	var r0 := int(m.renown("main").points)
	sv.handle("POST", "/w/s1/advance", {}, { "days": 60 })
	check(int(m.renown("main").points) < r0, "renown fades a little when the party does nothing (%d -> %d)" % [r0, m.renown("main").points])
	# Folk: a deed in a town moves how its people see the party; merchants move the prices.
	var fr := sv.handle("POST", "/w/s1/standing/deeds", {}, { "deeds": [
		{ "target": "crown", "size": "major", "good": true, "why": "cleared the market of thieves", "where": "millbrook", "folk": ["merchants", "commoners"] },
		{ "target": "crown", "size": "major", "good": true, "why": "paid the guild fair", "where": "millbrook", "folk": "merchants" },
		{ "target": "crown", "size": "minor", "good": false, "why": "a brawl in the square", "where": "millbrook", "crime": true }] })
	check(fr[0] == 200 and int(fr[1].moved[1].folk.merchants) == 4, "merchants like the party: %s" % [fr[1].moved.map(func(x): return x.folk)])
	var tv: Array = sv.handle("GET", "/w/s1/standing", {}, {})[1].towns
	var mb: Array = tv.filter(func(t): return t.town == "millbrook")
	check(mb.size() == 1 and mb[0].town_name != "" and mb[0].folk.merchants.mood == "friendly" and mb[0].folk.soldiers.points < 0 and mb[0].price_pct == -4, "the town view: %s" % [mb])
	var mk: Dictionary = sv.handle("GET", "/w/s1/market", { "place": "millbrook" }, {})[1]
	check(int(mk.party_pct) == -4, "the market knows: %s" % [mk.get("party_pct")])
	# Rivals and followers: known in the region, the world's best adventurer takes the party for rivals.
	for k in 6:
		m.deed("main", "crown", "huge", true, "great deed %d" % k)
	var sw: Dictionary = sv.handle("GET", "/w/s1/standing", {}, {})[1]
	check(int(sw.renown.tier) >= 2, "known in the region (%s)" % [sw.renown])
	var adv: Array = w.s.agents.keys().filter(func(a): return w.agents.alive(a) and str(w.s.agents[a].get("role", "")) in ["adventurer", "mercenary"] and str(w.s.agents[a].get("name", "")) != "")
	if not adv.is_empty():
		check(sw.rival.has("agent") and sw.rival.agent in adv and sw.rival.name != "", "a rival: %s" % [sw.rival])
		check(w.s.events.any(func(e): return e.kind == "party_rival" and e.vis == ["gm"]), "the GM hears of the rivalry")
	var fan: String = w.s.agents.keys().filter(func(a): return w.agents.alive(a) and str(w.s.agents[a].get("role", "")) != "lord" and str(w.s.agents[a].get("name", "")) != "")[0]
	w.agents.add_opinion(fan, "party:main", 45.0, "test: saved my life", 365)
	var fl: Array = sv.handle("GET", "/w/s1/standing", {}, {})[1].followers
	check(fl.any(func(f): return f.agent == fan and f.name != ""), "someone who thinks well of the party might join: %s" % [fl])
	print("test_standing: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
