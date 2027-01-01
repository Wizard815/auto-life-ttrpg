class_name LifeFronts
extends RefCounted
## Fronts (Dungeon World; Sly Flourish's lazy fronts), from the research report "Auto Life for the Game Master": the
## top three threats the world is running, each as a card the GM can run a session from:
##   impulse   what it wants        cast      who is in it          portents  what happens next, in order
##   doom      what happens if no one stops it                      stakes    a question only play can answer
## Read from the sim's own plots, risings, groups and wars (nothing invented), ranked by how close and how bad.
## can_advance: false for a war (armies move it), a united rising (its host marches by the sim's dice) and a plot about
## to strike.
## advance(id): the GM's one-click "a portent comes true": the threat moves a step on (a plot an eighth nearer, a
## rising a step angrier, a group makes its demand, a hunt for the party a Wanted step worse). Logged in the GM's hand (LifeDirector) when there is one.

const MAX := 3


static func fronts(w: LifeWorld, count := MAX) -> Array:
	var all := []
	for pid: String in w.s.get("conspiracies", {}).get("plots", {}):
		var p: Dictionary = w.s.conspiracies.plots[pid]
		if p.state != "plotting":
			continue
		var g: Dictionary = p.goal
		var steps := ["%s draws in another to the plot" % p.leader, "a careless word leaves a lead somewhere", "%s's people get ready" % p.leader,
			"the plot strikes: %s %s" % [g.kind, g.target]]
		var at := clampi(int(float(p.progress) * 4.0), 0, 3)
		all.append({ "id": "plot:" + pid, "kind": "plot", "name": "%s's plot" % p.leader, "impulse": "to %s %s" % [g.kind, g.target],
			"cast": [p.leader] + p.members.map(func(m): return str(m.id)), "portents": steps.slice(at), "doom": "%s %s" % [g.target, { "kill": "dies", "take": "changes hands", "rebel": "rises in revolt", "turn": "turns coat", "steal": "is robbed" }.get(g.kind, "falls")],
			"stakes": "Will the party find %s before it strikes?" % ("who is behind it" if float(p.exposure) < 0.5 else "the last proof"),
			"score": float(p.progress) * 1.2 + (0.3 if g.kind in ["kill", "take"] else 0.1), "secret": true, "can_advance": float(p.progress) < 0.99 })
	for r in w.data.get("risings", []):
		if not r is Dictionary:
			continue
		var st := w.risings.state(str(r.get("id", "")))
		if st.is_empty() or int(st.get("woken", 0)) == 0:
			continue
		var f := str(r.get("faction", ""))
		var x := float(st.fury) / maxf(0.01, float(r.get("unite_at", 4)))
		var steps := ["more %s bands wake in the wild" % f, "the bands gather at a rally", "a warlord rises among the %s" % f, "a host marches on the nearest town"]
		all.append({ "id": "rising:" + r.id, "kind": "rising", "name": "the %s rising" % f, "impulse": "to unite and burn the towns", "cast": [str(st.get("warlord", ""))].filter(func(a): return a != ""),
			"portents": steps.slice(2 if st.get("united", false) else clampi(int(x * 2.0), 0, 2)), "doom": "towns sacked and ruined", "stakes": "Who stands against the %s when the host comes?" % f,
			"score": (1.0 if st.get("united", false) else x) + 0.2, "secret": false, "can_advance": not st.get("united", false) })
	for gid: String in w.s.get("causes", {}).get("groups", {}):
		var g: Dictionary = w.s.causes.groups[gid]
		if g.state != "active":
			continue
		var c: Dictionary = w.s.causes.get("made", {}).get(g.cause, {})
		var want := str(c.get("want", ""))
		if not want in ["rebel", "conquer", "revenge"]:
			continue
		var steps := ["%s grows, %d strong" % [g.name, g.members.size() + 1], "%s demands %s" % [g.name, g.home], "%s rises at %s" % [g.name, g.home]]
		if want == "revenge":
			steps = ["%s hunts %s" % [g.name, c.get("against", "")], "%s strikes at %s" % [g.name, c.get("against", "")]]
		all.append({ "id": "group:" + gid, "kind": "group", "name": g.name, "impulse": "to %s against %s" % [want, c.get("against", "")], "cast": [g.leader] + g.members,
			"portents": steps.slice(1 if g.has("ultimatum") else 0), "doom": ("%s becomes a realm of its own" % g.home) if want != "revenge" else ("%s dies" % c.get("against", "")),
			"stakes": "Does the party side with %s, or with %s?" % [g.name, c.get("against", "")], "score": (0.9 if g.has("ultimatum") else 0.4) + 0.05 * g.members.size(), "secret": false, "can_advance": true })
	for pair: Array in w.s.get("wars", []):
		var a := str(pair[0])
		var b := str(pair[1])
		if not w.faction_alive(a) or not w.faction_alive(b):
			continue
		var big := a if w.factions.might(a) >= w.factions.might(b) else b
		var small := b if big == a else a
		all.append({ "id": "war:%s:%s" % [a, b], "kind": "war", "name": "the war of %s and %s" % [a, b], "impulse": "%s wants %s's towns" % [big, small],
			"cast": [w.agents.lord_of(a), w.agents.lord_of(b)].filter(func(x): return x != ""), "portents": ["%s's army marches" % big, "a town of %s is besieged" % small, "%s sues for peace or breaks" % small],
			"doom": "%s holds no more towns" % small, "stakes": "Can %s hold out, and what will it give for help?" % small,
			"score": 0.5 + 0.1 * float(w.factions.settlements_of(small).size() <= 2), "secret": false, "can_advance": false })
	# A side hunting the party (Heat and Wanted, LifeStanding): the hunt is a front, its portents the Wanted steps left.
	var st_mod := w.module("standing")
	for key: String in w.s.get("standing", {}).get("heat", {}):
		var h: Dictionary = w.s.standing.heat[key]
		var ks := key.split("|")
		var lv := int(h.get("wanted", 0))
		if lv == 0 or not w.faction_alive(ks[1]):
			continue
		var hv: Dictionary = st_mod.heat_of(ks[0], ks[1]) if st_mod != null else {}
		var steps := ["%s posts a bounty on the party" % ks[1], "%s sends squads after the party" % ks[1], "%s's soldiers take the party on sight" % ks[1]]
		all.append({ "id": "hunt:%s:%s" % [ks[0], ks[1]], "kind": "hunt", "name": "%s's hunt for the party" % ks[1], "impulse": "to bring the party in",
			"cast": [str(hv.get("hunter", ""))].filter(func(x): return x != ""), "portents": steps.slice(lv - 1),
			"doom": "the party is taken, or must leave %s's lands" % ks[1], "stakes": "Does the party pay, hide, or fight %s?" % ks[1],
			"score": 0.45 + 0.1 * lv, "secret": false, "can_advance": lv < 4 })
	all.sort_custom(func(x, y): return float(x.score) > float(y.score))
	return all.slice(0, count)


## The GM's "a portent comes true": the threat moves one step on. Returns { ok, note }.
static func advance(w: LifeWorld, id: String, by := "gm") -> Dictionary:
	var parts := id.split(":")
	var note := ""
	match parts[0]:
		"plot":
			var p: Dictionary = w.s.get("conspiracies", {}).get("plots", {}).get(parts[1], {})
			if p.is_empty() or p.state != "plotting":
				return { "ok": false, "note": "no plot '%s' going" % parts[1] }
			p.progress = minf(0.99, float(p.progress) + 0.125)
			note = "%s's plot moves a step nearer (%d%%)" % [p.leader, roundi(float(p.progress) * 100.0)]
		"rising":
			var st := w.risings.state(parts[1])
			if st.is_empty():
				return { "ok": false, "note": "no rising '%s'" % parts[1] }
			if st.get("united", false):
				return { "ok": false, "note": "that rising is already united under its warlord: its host moves by the sim's own dice now" }
			var r: Dictionary = {}
			for x in w.data.get("risings", []):
				if x is Dictionary and str(x.get("id", "")) == parts[1]:
					r = x
			st.fury = float(st.fury) + float(r.get("unite_at", 4)) / 4.0
			note = "the %s rising grows angrier" % str(r.get("faction", parts[1]))
		"group":
			var g: Dictionary = w.s.get("causes", {}).get("groups", {}).get(parts[1], {})
			if g.is_empty() or g.state != "active":
				return { "ok": false, "note": "no group '%s' going" % parts[1] }
			if not g.has("ultimatum"):
				g.ultimatum = w.day()
				w.event("group_demands", g.home, "%s demands %s, %d strong" % [g.name, g.home, g.members.size() + 1], { "group": parts[1], "salience": 0.7 })
				note = "%s makes its demand" % g.name
			else:
				g.ultimatum = int(g.ultimatum) - 7
				note = "%s's patience runs shorter" % g.name
		"hunt":
			var h: Dictionary = w.s.get("standing", {}).get("heat", {}).get("%s|%s" % [parts[1], parts[2] if parts.size() > 2 else ""], {})
			if h.is_empty() or int(h.get("wanted", 0)) == 0:
				return { "ok": false, "note": "no one is hunting that party" }
			if int(h.wanted) >= 4:
				return { "ok": false, "note": "the hunt is already at its worst: taken on sight" }
			h.wanted = int(h.wanted) + 1
			h.last_crime = w.day()
			h.answered = -999
			note = "%s's hunt for the party grows: %s" % [parts[2], LifeStanding.WANTED[int(h.wanted)]]
		_:
			return { "ok": false, "note": "that front can't be moved on by hand (wars move by the sim's own armies)" }
	var dir := w.module("director")
	if dir != null:
		dir._log("advance", { "front": id }, "a portent comes true", true, { "ok": true, "note": note }, by)
	return { "ok": true, "note": note }
