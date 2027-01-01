class_name LifeClocks
extends RefCounted
## The world as clocks, and "since last session" (research report "Auto Life for the Game Master", rec. 3; Blades in
## the Dark progress clocks, Dungeon World fronts, the Alexandrian campaign status document). Nothing here changes the
## world: it reads the sim's own numbers and shows them the way GMs already run threats at the table.
##
## A clock: { id, kind, name (named for what happens when it fills), segments (4, 6 or 8), filled, secret, source }
##   plot      a conspiracy's progress ("Ardoow Ardulf's plot strikes") and its exposure ("... is found out")
##   arc       a story arc's beats done
##   rising    a monster rising's fury toward uniting under a warlord
##   cause     a cause's heat in its hottest town, until a group forms there
##   goal      a GM-set goal, by the days left to its deadline (always secret: it is the GM's plan)
##   pact      a cult's patron pact (LifePacts), by its rank: 4 segments, secret
##   uprising  a group's demand for its town, by the days left before it rises
##
## Since last session: the GM marks a session (POST session); the next look compares with that mark, in three lanes:
##   coming    bangs that will come looking for the party: clocks at 3/4 or more, beats due soon, plots near striking
##   news      what mattered since, most important first, the same kind at the same place merged
##   places    per town: changes of hands and big events since
## plus the clocks that moved since the mark.

const NEAR := 0.75


static func _seg(n: int) -> int:
	return 4 if n <= 4 else (6 if n <= 6 else 8)


static func _fill(x: float, segments: int) -> int:
	return clampi(floori(clampf(x, 0.0, 1.0) * segments + 0.0001), 0, segments)


static func clocks(w: LifeWorld) -> Array:
	var out := []
	for pid: String in w.s.get("conspiracies", {}).get("plots", {}):
		var p: Dictionary = w.s.conspiracies.plots[pid]
		if p.state != "plotting":
			continue
		var goal: Dictionary = p.get("goal", {})
		out.append({ "id": "plot:" + pid, "kind": "plot", "name": "%s's plot to %s %s" % [p.leader, goal.get("kind", "?"), goal.get("target", "")],
			"segments": 8, "filled": _fill(float(p.progress), 8), "value": snappedf(float(p.progress), 0.01), "secret": true, "source": pid, "fills": "it strikes" })
		out.append({ "id": "exposed:" + pid, "kind": "plot", "name": "%s's plot is found out" % p.leader,
			"segments": 6, "filled": _fill(float(p.exposure), 6), "value": snappedf(float(p.exposure), 0.01), "secret": true, "source": pid, "fills": "everyone hears" })
	var arcs := w.module("arcs")
	if arcs != null:
		for a: Dictionary in arcs.arcs():
			if a.status in ["done", "turned"]:
				continue
			var n: int = a.beats.size()
			if n == 0:
				continue
			var done: int = a.beats.filter(func(b): return b.state in ["done", "by_players", "rerouted", "echoed"]).size()
			var seg := _seg(n)
			out.append({ "id": "arc:" + a.id, "kind": "arc", "name": "%s comes to pass" % str(a.id).replace("_", " "), "segments": seg,
				"filled": _fill(float(done) / n, seg), "value": snappedf(float(done) / n, 0.01), "secret": bool(a.secret), "source": a.id, "fills": "its last beat" })
	for r in w.data.get("risings", []):
		if not r is Dictionary:
			continue
		var st := w.risings.state(str(r.get("id", "")))
		if st.is_empty() or int(st.get("woken", 0)) == 0:
			continue
		var f := str(r.get("faction", ""))
		if st.get("united", false):
			out.append({ "id": "rising:" + r.id, "kind": "rising", "name": "the %s host sacks towns" % f, "segments": 6,
				"filled": _fill(float(st.get("sacked", 0)) / maxf(1.0, float(r.get("rampage", 3))), 6), "value": float(st.get("sacked", 0)), "secret": false, "source": r.id, "fills": "its rampage ends" })
		else:
			var x := float(st.fury) / maxf(0.01, float(r.get("unite_at", 4)))
			out.append({ "id": "rising:" + r.id, "kind": "rising", "name": "the %s unite under a warlord" % f, "segments": 8,
				"filled": _fill(x, 8), "value": snappedf(x, 0.01), "secret": false, "source": r.id, "fills": "a warlord rises" })
	var causes: Dictionary = w.s.get("causes", {})
	for cid: String in causes.get("heat", {}):
		var h: Dictionary = causes.heat[cid]
		var best := ""
		for place: String in h:
			if best == "" or float(h[place]) > float(h[best]):
				best = place
		if best == "" or float(h[best]) <= 0.5:
			continue
		var formed := false
		for gid: String in causes.get("groups", {}):
			var g: Dictionary = causes.groups[gid]
			if g.cause == cid and g.state == "active" and g.home == best:
				formed = true
		if formed:
			continue
		var x := float(h[best]) / 20.0
		out.append({ "id": "cause:%s:%s" % [cid, best], "kind": "cause", "name": "a %s group forms in %s" % [str(causes.get("made", {}).get(cid, {}).get("want", cid)), best],
			"segments": 6, "filled": _fill(x, 6), "value": snappedf(x, 0.01), "secret": true, "source": cid, "fills": "a group forms" })
	# A group's demand for its home town: when it runs out, the town goes over or the group is crushed.
	var cz := w.module("causes")
	for gid: String in causes.get("groups", {}):
		var g: Dictionary = causes.groups[gid]
		if g.state == "active" and g.has("ultimatum") and cz != null:
			var days := maxf(1.0, float(cz._land_rules().get("ultimatum_days", 14)))
			var x := float(w.day() - int(g.ultimatum)) / days
			out.append({ "id": "uprising:" + gid, "kind": "uprising", "name": "%s takes %s" % [g.name, g.home], "segments": 4,
				"filled": _fill(x, 4), "value": snappedf(x, 0.01), "secret": false, "source": gid, "fills": "the town goes over, or they are crushed" })
	if w.has_module("director"):
		var goals: Dictionary = w.s.get("director", {}).get("goals", {})
		for gid: String in goals:
			var g: Dictionary = goals[gid]
			if g.get("state", "") != "going":
				continue
			var span := maxf(1.0, float(int(g.by_day) - int(g.made)))
			var x := float(w.day() - int(g.made)) / span
			out.append({ "id": "goal:" + gid, "kind": "goal", "name": "%s's deadline to %s %s" % [g.agent, g.kind, g.target], "segments": 6,
				"filled": _fill(x, 6), "value": snappedf(x, 0.01), "secret": true, "source": gid, "fills": "the deadline passes" })
	var pm := w.module("pacts") as LifePacts
	if pm != null:
		for p: Dictionary in pm.view():
			if p.broken:
				continue
			out.append({ "id": "pact:" + str(p.group), "kind": "pact", "name": "%s's pact with %s" % [p.group_name, p.patron_name], "segments": 4,
				"filled": int(p.rank), "value": snappedf(float(p.rank) / 4.0, 0.01), "secret": true, "source": p.group, "fills": "the patron calls in its due" })
	return out


## Marks a session: what "since last session" compares with next time.
static func mark(w: LifeWorld, note := "") -> Dictionary:
	var snap := {}
	for c: Dictionary in clocks(w):
		snap[c.id] = c.filled
	var m := { "day": w.day(), "date": w.date_string(), "clocks": snap, "note": note, "event": w.last_event_id() }
	var sessions: Array = w.s.get_or_add("sessions", [])
	sessions.append(m)
	while sessions.size() > 50:
		sessions.pop_front()
	return m


static func last_mark(w: LifeWorld) -> Dictionary:
	var sessions: Array = w.s.get("sessions", [])
	return sessions[-1] if not sessions.is_empty() else {}


static func since(w: LifeWorld, since_day := -1, count := 7) -> Dictionary:
	var m := last_mark(w)
	var from := since_day if since_day >= 0 else int(m.get("day", 0))
	var before: Dictionary = m.get("clocks", {}) if since_day < 0 else {}
	var now := clocks(w)
	var moved := []
	var coming := []
	for c: Dictionary in now:
		var was := int(before.get(c.id, 0))
		if c.filled != was:
			moved.append({ "id": c.id, "name": c.name, "from": was, "to": c.filled, "segments": c.segments, "secret": c.secret })
		if float(c.filled) / c.segments >= NEAR:
			coming.append({ "id": c.id, "name": c.name, "when": "%d of %d" % [c.filled, c.segments], "fills": c.fills, "secret": c.secret })
	# The Three Clue Rule: a plot the party could no longer piece together (fewer than 3 leads left to find).
	var cz := w.module("conspiracies")
	var warnings := []
	if cz != null:
		for pid: String in w.s.conspiracies.plots:
			var p: Dictionary = w.s.conspiracies.plots[pid]
			var left: int = cz.clues_left(pid)
			if p.state == "plotting" and left < 3:
				warnings.append({ "id": "clues:" + pid, "text": "%s's plot has only %d lead%s left for the party to find: plant more (Director page, or auto_life_plots lead)" % [p.leader, left, "" if left == 1 else "s"] })
	var arcs := w.module("arcs")
	if arcs != null:
		for a: Dictionary in arcs.arcs():
			for b: Dictionary in a.beats:
				if b.state == "waiting" and int(b.due) >= w.day() and int(b.due) <= w.day() + 14:
					coming.append({ "id": "beat:%s:%s" % [a.id, b.id], "name": "%s: %s" % [a.id, b.id], "when": "in %d days" % (int(b.due) - w.day()), "fills": "the beat", "secret": bool(a.secret) })
	# News: what mattered, merged by kind and place, most important first.
	var groups := {}
	for e: Dictionary in w.s.events:
		if int(e.day) < from:
			continue
		var sal := float(e.get("salience", 0.3 if e.get("major", false) else 0.0))
		if e.get("major", false):
			sal = maxf(sal, 0.75)
		var key := "%s|%s" % [e.kind, e.place]
		if not groups.has(key):
			groups[key] = { "kind": e.kind, "place": str(e.place), "text": str(e.text), "salience": sal, "count": 0, "day": int(e.day), "id": int(e.id) }
		var g: Dictionary = groups[key]
		g.count += 1
		if sal > float(g.salience) or (sal == float(g.salience) and int(e.day) > int(g.day)):
			g.text = str(e.text)
			g.salience = sal
			g.day = int(e.day)
			g.id = int(e.id)
	var news := groups.values()
	news.sort_custom(func(a, b): return float(a.salience) > float(b.salience) or (float(a.salience) == float(b.salience) and int(a.count) > int(b.count)))
	news = news.filter(func(n): return float(n.salience) > 0.0 or int(n.count) >= 3)
	# Places: changes of hands and big events since.
	var places := {}
	for c: Dictionary in w.s.get("chronicle", []):
		if int(c.get("day", -1)) >= from and str(c.get("place", "")) != "":
			places.get_or_add(str(c.place), []).append({ "date": c.date, "text": str(c.text) })
	return { "since_day": from, "day": w.day(), "marked": not m.is_empty() and since_day < 0, "note": str(m.get("note", "")),
		"coming": coming, "warnings": warnings, "news": news.slice(0, count), "more_news": maxi(0, news.size() - count), "places": places, "moved": moved }
