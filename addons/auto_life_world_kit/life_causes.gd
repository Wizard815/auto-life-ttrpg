class_name LifeCauses
extends LifeModule
## Causes and groups (the kit's "causes" feature; design: docs/world-building.md, section 8). How like-minded people
## find each other and do something together:
##
##   1. Spark   events feed a cause's HEAT where they happen (raids feed "defend the valley", a hanging feeds "rebel").
##              Heat cools a tenth a week.
##   2. Pull    each week, where a cause is hot, each named person's pull = their traits that fit it + the roles it
##              draws + a grievance (how much they hate who it is against) + how hot it is there. Pull 1 or more and
##              they follow it.
##   3. Form    when enough follow it in one town and one of them is ambitious enough to step up, a GROUP is born: a
##              leader, members, a home town (they keep their own side: a group is people, not a realm).
##   4. Act     what the group does depends on what the cause wants:
##                defend, protect   the members stand guard at home (the town's guards grow while the group lasts)
##                revenge           the leader goes after the one it is against (a goal through the GM's hand)
##                rebel             the town grows restless, a little every week (the world's rules may forbid it)
##                anything else     they meet, grow close, and their dislike of who it is against grows
##              Members always grow fond of each other and colder to who it is against.
##   5. Land    a rebel or conquer group strong enough against its home town's guards (its members x "per_member" men,
##              x the groups knob, against guards x the town's fort + "relief" (0.2) of its side's army, at least "gate"
##              of it) DEMANDS the town: an event
##              everyone hears, and a clock for the GM. If it is still that strong "ultimatum_days" later, the dice
##              decide (better odds the stronger it is): the town goes over and the group becomes a realm of its own
##              there (its leader the lord, its members its people, at war with the town's old side), or it is
##              crushed. The world's rules (canon gates "found" and "war") can forbid it. Ideas: CK3 faction
##              discontent and ultimatums, EU4 separatists (research report "Auto Life for the Game Master").
##              data "causes_rules" { land: { per_member: 8, gate: 0.8, relief: 0.2, ultimatum_days: 14, wants: [rebel, conquer] } }
##              ({ land: false } turns it off)
##   5b. Spread a group that takes a town lights its cause in the old side's towns within two days (half its spark:
##              "contagion", Imperator/Qud's rebellions that spread).
##   5c. Merge   two active groups of the same cause whose homes are within a day join: the bigger takes the smaller in
##              (Pathfinder's kingdom rules average two groups into one; here the members simply add up, 16 at most).
##   5d. Split   a group of six or more with a member who has come to dislike the leader (opinion under -20) may split:
##              they leave with every member who likes them better than the leader (two at least), same cause, their
##              own name. data "causes_rules" { merge: false } / { split: false } / { spread: 0 } turn each off.
##   6. End     won (who it is against is dead, or a side with no towns and no lairs left), lost (fewer members than
##              its line), or the leader dies and nobody steps up. A group of the world's own making (not one the GM
##              lit) whose cause stays cool in its home for "rest_days" (60) goes home too: rested, unless it has made
##              its demand. data "causes_rules" { rest_days: 0 } turns that off. Members go home with the memory.
##
## Causes of the world's own (data "causes_rules" { auto: true }; on in new worlds): with no hand-made cause, what
## happens lights plain ones, so groups rise in any world:
##   a town taken           "rebel against <the new side>" in that town (heat 3)
##   a monster or bandit raid "defend against <the raiders>" in that town (heat 2)
##   a levy or war tax      "rebel against <that side>" in its seat (heat 1)
## Each is a cause like any other (the GM sees it, can break up its groups); it only names who is involved.
## A cause also takes "unite": true with a dominance share (data "causes_rules" { dominance: 0.4 }): when one side holds
## more than that share of the towns, a "stop them" cause against it sparks in every town it doesn't hold (the
## balance-against-the-strong rule of section 8).
## data "causes": [ { id, want, against (a side or a person), fed_by { event kind: heat }, draws { traits { trait:
##   weight }, roles [] }, forms (company, militia, warband, cult, guild, gang, crusade), min_members (3),
##   members_below (2), spark (heat it takes, 4), places [] (only there; default anywhere), name } ]
## State s.causes: { heat: { cause: { place: heat } }, groups: { id: { cause, name, kind, leader, members [ids], home,
##   formed, state: active | won | lost | broken | merged | rested, note, ended, guards } }, seq, made: { cause id: data } }

const WANTS := ["defend", "protect", "revenge", "rebel", "conquer", "profit", "faith", "explore", "survive", "stop"]
const KINDS := ["company", "militia", "warband", "cult", "guild", "gang", "crusade"]
const WEEK := 7
const FED := { "defend": { "raid": 3, "raid_failed": 1.5, "town_ruined": 5, "siege": 3, "riot": 1, "threat": 2 },
	"protect": { "raid": 2, "raid_failed": 1, "threat": 2, "siege": 2 },
	"revenge": { "death": 2, "town_taken": 3, "raid": 1 }, "rebel": { "law_passed": 2, "riot": 3, "price_high": 1, "town_taken": 2 },
	"conquer": { "war": 2, "town_taken": 2 }, "profit": { "price_high": 1, "site_open": 1 }, "faith": { "omen": 3, "relic_rumour": 2 },
	"explore": { "way_learned": 2, "sighting": 2 }, "survive": { "price_high": 2, "storm": 2, "swarm": 3 }, "stop": { "town_taken": 3, "siege": 2 } }
const DRAWS := { "defend": { "bravery": 1.0, "loyalty": 0.5 }, "protect": { "bravery": 0.7, "honor": 0.7 }, "revenge": { "bravery": 0.6, "honor": 0.4 },
	"rebel": { "ambition": 0.7, "greed": 0.3 }, "conquer": { "ambition": 1.0, "bravery": 0.4 }, "profit": { "greed": 1.0 },
	"faith": { "honor": 0.8, "loyalty": 0.4 }, "explore": { "bravery": 0.8, "ambition": 0.3 }, "survive": { "bravery": 0.4, "loyalty": 0.6 },
	"stop": { "bravery": 0.6, "honor": 0.4 } }

var _rng := LifeRng.new()   # the kit's own dice (LifeKitDice keys), never the world's


func _rules() -> Dictionary:
	return data.get("causes_rules", {}) if data.get("causes_rules") is Dictionary else {}


func setup() -> void:
	s.causes = { "heat": {}, "groups": {}, "seq": 0, "made": {} }
	_listen()


func loaded() -> void:
	if not s.has("causes"):
		s.causes = { "heat": {}, "groups": {}, "seq": 0, "made": {} }
	_listen()


func _listen() -> void:
	if not w.event_added.is_connected(_heard):
		w.event_added.connect(_heard)


## Every cause: the world's data and the ones added while it runs (by the GM, or sparked by the balance rule).
func causes() -> Dictionary:
	var out := {}
	var given = data.get("causes", [])
	if given is Array:
		for c in given:
			if c is Dictionary and str(c.get("id", "")) != "":
				out[str(c.id)] = c
	for id: String in s.causes.made:
		out[id] = s.causes.made[id]
	return out


## A new cause while the world runs. Returns { ok, cause, note }.
func add(c: Dictionary) -> Dictionary:
	var want := str(c.get("want", ""))
	if not want in WANTS:
		return { "ok": false, "note": "a cause wants one of %s" % [WANTS] }
	var against := str(c.get("against", ""))
	if against != "" and not w.s.factions.has(against) and w.agents.agent(against).is_empty():
		return { "ok": false, "note": "no side or person '%s'" % against }
	var id := str(c.get("id", ""))
	if id == "" or causes().has(id):
		s.causes.seq = int(s.causes.seq) + 1
		id = "cause_%d" % s.causes.seq
	var one := c.duplicate(true)
	one.id = id
	if not one.has("forms") or not str(one.forms) in KINDS:
		one.forms = { "defend": "militia", "protect": "militia", "revenge": "warband", "rebel": "gang", "conquer": "warband",
			"profit": "company", "faith": "cult", "explore": "company", "survive": "company", "stop": "warband" }.get(want, "company")
	# What feeds it and whom it draws, when not given: plain defaults by what it wants.
	if not one.get("fed_by") is Dictionary or one.fed_by.is_empty():
		one.fed_by = FED.get(want, {})
	if not one.get("draws") is Dictionary:
		one.draws = {}
	if not one.draws.get("traits") is Dictionary or one.draws.traits.is_empty():
		one.draws.traits = DRAWS.get(want, { "bravery": 0.5, "ambition": 0.5 })
	s.causes.made[id] = one
	return { "ok": true, "cause": id, "note": "a cause to %s%s" % [want, " against %s" % against if against != "" else ""] }


## The GM (or a story) lights a cause in a town.
func spark(cause: String, place: String, heat: float) -> bool:
	if not causes().has(cause) or not w.s.settlements.has(place):
		return false
	var h: Dictionary = s.causes.heat.get(cause, {})
	h[place] = float(h.get(place, 0.0)) + heat
	s.causes.heat[cause] = h
	return true


## The GM ends a group (it breaks up; nothing else changes).
func disband(gid: String, why := "") -> bool:
	var g: Dictionary = s.causes.groups.get(gid, {})
	if g.is_empty() or g.state != "active":
		return false
	_end(gid, "broken", why if why != "" else "broken up by the GM")
	return true


func groups() -> Dictionary:
	return s.causes.groups


## A group a person is in, or "".
func group_of(agent: String) -> String:
	for gid: String in s.causes.groups:
		var g: Dictionary = s.causes.groups[gid]
		if g.state == "active" and (g.leader == agent or agent in g.members):
			return gid
	return ""


# ---- 1. spark: events feed heat ---------------------------------------------------------------------------------------

func _heard(e: Dictionary) -> void:
	var place := str(e.get("place", ""))
	if place == "" or not w.s.settlements.has(place):
		return
	if _rules().get("auto", false) == true:
		_auto(e, place)
	var all := causes()
	for id: String in all:
		var c: Dictionary = all[id]
		var fed: Dictionary = c.get("fed_by", {}) if c.get("fed_by") is Dictionary else {}
		if not fed.has(e.kind):
			continue
		if c.get("places") is Array and not c.places.is_empty() and not place in c.places:
			continue
		var against := str(c.get("against", ""))
		if against != "" and not _names_in(e).has(against):
			continue
		spark(id, place, float(fed[e.kind]) * _feel())
		s.causes.get_or_add("seen", {})[id] = true


## The world's own causes, lit by what happens (see the header).
func _auto(e: Dictionary, place: String) -> void:
	var f := str(e.get("faction", ""))
	if f == "" or not w.s.factions.has(f) or w.factions.kind(f) == "free":
		return
	var want := ""
	var heat := 0.0
	match str(e.kind):
		"town_taken":
			want = "rebel"
			heat = 3.0
		"raid":
			if not w.factions.kind(f) in ["monster", "bandit"]:
				return
			want = "defend"
			heat = 2.0
		"law_passed":
			if not str(e.get("law", "")) in ["levy", "war_tax"]:
				return
			want = "rebel"
			heat = 1.0
		_:
			return
	var id := "auto_%s_%s" % [want, f]
	if not causes().has(id):
		var r := add({ "id": id, "want": want, "against": f, "name": ("the folk against %s" if want == "rebel" else "the watch against the %s") % f })
		if not r.get("ok", false):
			return
		_event("cause_sparked", place, "talk in %s turns to %s %s" % [place, "rising against" if want == "rebel" else "standing against", f], { "cause": id })
	spark(id, place, heat * _feel())


## The ids an event is about: its fields and the words of its text (texts keep ids).
func _names_in(e: Dictionary) -> Dictionary:
	var out := {}
	for k: String in e:
		if e[k] is String:
			out[e[k]] = true
	for word in str(e.get("text", "")).split(" ", false):
		out[word.strip_edges().trim_suffix(",").trim_suffix(".").trim_suffix("'s")] = true
	return out


# ---- every day: weekly pull and forming, acts, ends -------------------------------------------------------------------

func daily() -> void:
	for gid: String in s.causes.groups.keys():
		if s.causes.groups[gid].state == "active":
			_tend(gid)
	if w.day() % WEEK != WEEK - 1:
		return
	_balance()
	var all := causes()
	for id: String in all:
		var h: Dictionary = s.causes.heat.get(id, {})
		for place: String in h.keys():
			h[place] = float(h[place]) * 0.9
			if float(h[place]) < 0.2:
				h.erase(place)
				continue
			_pull(id, place)
	for gid: String in s.causes.groups.keys():
		if s.causes.groups[gid].state == "active":
			_act(gid)
	if _rules().get("merge", true) != false:
		_merge()
	if _rules().get("split", true) != false:
		_split()


## 5c: groups of one cause close together join.
func _merge() -> void:
	var act: Array = s.causes.groups.keys().filter(func(g): return s.causes.groups[g].state == "active")
	for i in act.size():
		for j in range(i + 1, act.size()):
			var a: Dictionary = s.causes.groups[act[i]]
			var b: Dictionary = s.causes.groups[act[j]]
			if a.state != "active" or b.state != "active" or a.cause != b.cause:
				continue
			if a.home != b.home and not w.map.within(a.home, 1.0).any(func(n): return n.id == b.home):
				continue
			var big: String = act[i] if a.members.size() >= b.members.size() else act[j]
			var small: String = act[j] if big == act[i] else act[i]
			var gb: Dictionary = s.causes.groups[big]
			var gs: Dictionary = s.causes.groups[small]
			for m: String in [gs.leader] + gs.members:
				if gb.members.size() < 15 and m != gb.leader and not m in gb.members and w.agents.alive(m):
					gb.members.append(m)
			var gname := str(gs.name)
			gs.members = []
			_end(small, "merged", "joined %s" % gb.name)
			_event("group_merges", gb.home, "%s joins %s, %d strong now" % [gname, gb.name, gb.members.size() + 1], { "group": big }, [])


## 5d: a member who dislikes the leader leaves with those who like them better.
func _split() -> void:
	for gid: String in s.causes.groups.keys():
		var g: Dictionary = s.causes.groups[gid]
		if g.state != "active" or g.members.size() < 6:
			continue
		for m: String in g.members:
			if not w.agents.alive(m) or w.agents.opinion(m, g.leader) >= -20.0:
				continue
			var with: Array = g.members.filter(func(x): return x != m and w.agents.alive(x) and w.agents.opinion(x, m) > w.agents.opinion(x, g.leader))
			if with.size() < 2 or _roll(g.cause, g.home, "split:" + gid + m) > 0.5:
				continue
			s.causes.seq = int(s.causes.seq) + 1
			var nid := "group_%d" % s.causes.seq
			var at := str(w.agents.agent(m).get("at", g.home))
			var home := at if w.s.settlements.has(at) else str(g.home)
			var name := "%s's %s" % [m, g.kind]
			s.causes.groups[nid] = { "cause": g.cause, "name": name, "kind": g.kind, "leader": m, "members": with.slice(0, 11), "home": home,
				"formed": w.day(), "state": "active", "note": "split from %s" % g.name, "guards": 0.0 }
			g.members = g.members.filter(func(x): return x != m and not x in with)
			for x: String in [m] + with:
				w.agents.add_opinion(x, g.leader, -10.0, "we left %s" % g.name, 365)
			_event("group_splits", home, "%s breaks from %s with %d others: %s" % [m, g.name, with.size(), name], { "group": nid, "agent": m }, [])
			break


## 2 and 3: who follows the cause in a town, and whether a group is born there.
func _pull(id: String, place: String) -> void:
	var c: Dictionary = causes().get(id, {})
	var heat := float(s.causes.heat[id][place])
	if heat < float(c.get("spark", 4.0)):
		return
	if str(c.get("against", "")) != "" and _beaten(str(c.against), id):
		return   # nothing left to stand against
	for gid: String in s.causes.groups:
		var g: Dictionary = s.causes.groups[gid]
		if g.state == "active" and g.cause == id and (g.home == place or w.map.within(place, 1.0).any(func(n): return n.id == g.home)):
			# A group here (or a day away) already: new followers join it rather than start their own.
			for a: Dictionary in _followers(c, place, heat):
				if g.members.size() < 12:
					g.members.append(a.id)
					_event("group_joins", place, "%s joins %s" % [a.id, g.name], { "group": gid, "agent": a.id })
			return
	var fol := _followers(c, place, heat)
	if fol.size() < int(c.get("min_members", 3)):
		return
	var lead: Dictionary = fol[0]
	for a: Dictionary in fol:
		if float(a.get("traits", {}).get("ambition", 0.3)) > float(lead.get("traits", {}).get("ambition", 0.3)):
			lead = a
	if float(lead.get("traits", {}).get("ambition", 0.3)) < 0.35 and _roll(id, place, "step_up") > 0.6:
		return   # nobody steps up this week
	s.causes.seq = int(s.causes.seq) + 1
	var gid := "group_%d" % s.causes.seq
	var kind := str(c.get("forms", "company"))
	var name := str(c.get("name", "the %s of %s" % [kind, place]))
	var members: Array = fol.filter(func(a): return a.id != lead.id).map(func(a): return a.id).slice(0, 11)
	s.causes.groups[gid] = { "cause": id, "name": name, "kind": kind, "leader": lead.id, "members": members, "home": place,
		"formed": w.day(), "state": "active", "note": "", "guards": 0.0 }
	var against := str(c.get("against", ""))
	_event("group_formed", place, "%s gathers %d to %s%s: %s" % [lead.id, members.size() + 1, str(c.get("want", "")),
		" against %s" % against if against != "" else "", name], { "group": gid, "agent": lead.id, "major": true }, [])
	for m in members + [lead.id]:
		w.agents.remember(w.agents.agent(m), "joined %s" % name)


## Named, living people at a place who feel the pull, strongest first.
func _followers(c: Dictionary, place: String, heat: float) -> Array:
	var draws: Dictionary = c.get("draws", {}) if c.get("draws") is Dictionary else {}
	var tw: Dictionary = draws.get("traits", {}) if draws.get("traits") is Dictionary else {}
	var roles: Array = draws.get("roles", draws.get("classes", [])) if (draws.get("roles", draws.get("classes")) is Array) else []
	var against := str(c.get("against", ""))
	var foe := against
	if w.s.factions.has(against):
		foe = w.agents.lord_of(against)
	var out := []
	for aid: String in w.s.agents:
		var a: Dictionary = w.s.agents[aid]
		if str(a.get("at", "")) != place or a.get("state", "") in ["dead", "faded", "away"] or a.get("role", "") in ["child", "lord"]:
			continue
		if str(a.get("name", "")) == "" or aid == against or group_of(aid) != "":
			continue
		if w.s.factions.has(against) and str(a.get("faction", "")) == against:
			continue
		var t: Dictionary = a.get("traits", {})
		var pull := heat / 20.0
		for k: String in tw:
			pull += float(t.get(k, 0.3)) * float(tw[k])
		if str(a.get("role", "")) in roles:
			pull += 0.5
		if foe != "":
			pull += maxf(0.0, -w.agents.opinion(aid, foe)) / 100.0
		pull += _roll(str(c.id), place, "pull:" + aid) * 0.2
		if pull >= 1.0:
			a = a.duplicate()
			a.id = aid
			a._pull = pull
			out.append(a)
	out.sort_custom(func(x, y): return float(x._pull) > float(y._pull))
	return out


## Every day: the dead leave, a new leader steps up, it ends when won or too small.
func _tend(gid: String) -> void:
	var g: Dictionary = s.causes.groups[gid]
	var c: Dictionary = causes().get(g.cause, {})
	g.members = g.members.filter(func(m): return w.agents.alive(m))
	if not w.agents.alive(g.leader):
		if g.members.is_empty():
			_end(gid, "broken", "%s is dead and nobody steps up" % g.leader)
			return
		var best: String = g.members[0]
		for m: String in g.members:
			if float(w.agents.agent(m).get("traits", {}).get("ambition", 0.3)) > float(w.agents.agent(best).get("traits", {}).get("ambition", 0.3)):
				best = m
		g.members.erase(best)
		g.leader = best
		_event("group_leader", g.home, "%s now leads %s" % [best, g.name], { "group": gid, "agent": best }, [])
	var against := str(c.get("against", ""))
	if against != "" and _beaten(against, str(g.cause)):
		# A person dead is won at once; a side must stay beaten a week (monster sides come back: a new lair, a band).
		if not w.s.factions.has(against) or w.day() - int(g.get("beaten_since", w.day())) >= 7:
			_end(gid, "won", "%s is beaten" % against)
			return
		g.beaten_since = int(g.get("beaten_since", w.day()))
	else:
		g.erase("beaten_since")
	if g.members.size() + 1 < int(c.get("members_below", 2)):
		_end(gid, "lost", "too few are left")
		return
	var rest := int(_rules().get("rest_days", 60))
	if rest > 0 and str(g.cause).begins_with("auto_") and not g.has("ultimatum") and _pact_of(gid).is_empty():
		if float(s.causes.heat.get(g.cause, {}).get(g.home, 0.0)) >= 1.0:
			g.hot = w.day()
		elif w.day() - int(g.get("hot", g.formed)) >= rest:
			_end(gid, "rested", "it has been quiet about %s, and they go home" % g.home)


## Who it is against is beaten: a person dead; a side with no towns, lairs, bands or people left, once the cause has
## seen it act (a cause the GM lit against a side that is quiet right now isn't won by that).
func _beaten(against: String, cause := "") -> bool:
	if w.s.factions.has(against):
		if not s.causes.get("seen", {}).get(cause, false):
			return false
		if not w.factions.settlements_of(against).is_empty():
			return false
		for place: String in w.s.lairs:
			if str(w.s.lairs[place].get("faction", "")) == against:
				return false
		# A side with bands out (raiders, a host) or living people isn't beaten either.
		if not w.factions.groups_of(against).is_empty() or not w.agents.of_faction(against).is_empty():
			return false
		return true
	return not w.agents.agent(against).is_empty() and not w.agents.alive(against)


## Once a week: what the group does.
func _act(gid: String) -> void:
	var g: Dictionary = s.causes.groups[gid]
	var c: Dictionary = causes().get(g.cause, {})
	var want := str(c.get("want", ""))
	var against := str(c.get("against", ""))
	var all: Array = [g.leader] + g.members
	for a: String in all:
		for b: String in all:
			if a != b:
				w.agents.add_opinion(a, b, 4.0, "in %s together" % g.name, 120)
		var foe := w.agents.lord_of(against) if w.s.factions.has(against) else against
		if foe != "" and w.agents.alive(foe):
			w.agents.add_opinion(a, foe, -3.0, "%s stands against them" % g.name, 120)
	match want:
		"defend", "protect", "stop":
			# They stand guard at home while the group lasts: the town's guards grow by what they add.
			var st: Dictionary = w.s.settlements.get(g.home, {})
			if not st.is_empty():
				var add := float(all.size()) * 1.5 - float(g.guards)
				st.guards = float(st.get("guards", 0.0)) + add
				g.guards = float(g.guards) + add
			for m: String in all:
				var a := w.agents.agent(m)
				if str(a.get("at", "")) != g.home and str(a.get("state", "")) != "away":
					w.agents._travel(a, g.home)
		"revenge":
			var dir := w.module("director") as LifeDirector
			if dir != null and not w.agents.agent(against).is_empty() and w.agents.alive(against) and not g.get("goal_set", false):
				var r := dir.goal(g.leader, "kill", against, { "why": "revenge: %s" % g.name, "by_day": w.day() + 180, "by": "world" })
				g.goal_set = r.get("ok", false)
		"rebel":
			var st: Dictionary = w.s.settlements.get(g.home, {})
			if not st.is_empty() and w.allows("unrest", { "place": g.home, "by": gid }):
				st.unrest = minf(1.0, float(st.get("unrest", 0.0)) + 0.04 * minf(3.0, float(all.size()) / 3.0))
	_land(gid, want)
	if s.causes.groups[gid].state != "active":
		return
	if _roll(g.cause, g.home, "tale:" + gid) < 0.15:
		_event("group_deed", g.home, "%s is seen about %s, %d strong" % [g.name, g.home, all.size()], { "group": gid }, [])


# ---- 5: a group takes land ---------------------------------------------------------------------------------------

func _land_rules() -> Dictionary:
	var l = _rules().get("land", {})
	if l is bool and not l:
		return {}
	var out := { "per_member": 8.0, "gate": 0.8, "relief": 0.2, "ultimatum_days": 14, "wants": ["rebel", "conquer"] }
	if l is Dictionary:
		out.merge(l, true)
	return out


## The group's strength and the town's defence against it.
func land_odds(gid: String) -> Dictionary:
	var g: Dictionary = s.causes.groups[gid]
	var lr := _land_rules()
	var st: Dictionary = w.s.settlements.get(g.home, {})
	if lr.is_empty() or st.is_empty():
		return {}
	var men := float(g.members.size() + 1) * float(lr.per_member) * w.knob("groups")
	var pacts := w.module("pacts") as LifePacts
	if pacts != null:
		men *= pacts.strength(gid)  # a patron's favour
	var fort := float(w.data.get("settlements", {}).get(g.home, {}).get("fort", 1.5))
	# The town's own guards behind its walls, and the help its side can send (a share of its army).
	var owner := w.factions.owner_of(g.home)
	var relief := float(w.s.factions.get(owner, {}).get("pool", 0.0)) * float(lr.get("relief", 0.2)) if owner != "" and w.factions.kind(owner) != "free" else 0.0
	var defence := maxf(1.0, float(st.get("guards", 0.0)) * fort + relief)
	return { "men": men, "defence": snappedf(defence, 0.1), "relief": snappedf(relief, 0.1), "ratio": snappedf(men / defence, 0.01), "gate": float(lr.gate) }


func _land(gid: String, want: String) -> void:
	var g: Dictionary = s.causes.groups[gid]
	var lr := _land_rules()
	if lr.is_empty() or not want in lr.wants:
		return
	var owner := w.factions.owner_of(g.home)
	var lead := w.agents.agent(g.leader)
	if owner == "" or lead.is_empty():
		return
	# Only a town held by who the cause is against (a side, or a person's side): rebels don't rise against their own.
	var against := str(causes().get(g.cause, {}).get("against", ""))
	var foe_side := against if w.s.factions.has(against) else str(w.agents.agent(against).get("faction", ""))
	if foe_side != "" and owner != foe_side:
		return
	if g.get("realm", "") != "":
		return
	var odds := land_odds(gid)
	if odds.is_empty():
		return
	var strong: bool = odds.ratio >= odds.gate
	if not g.has("ultimatum"):
		if strong and w.allows("found", { "agent": g.leader, "from": owner, "town": g.home, "group": gid }):
			g.ultimatum = w.day()
			_event("group_demands", g.home, "%s demands %s from %s, %d strong" % [g.name, g.home, owner, g.members.size() + 1],
				{ "group": gid, "faction": owner, "salience": 0.7 }, [])
		return
	if w.day() - int(g.ultimatum) < int(lr.ultimatum_days):
		return
	if not strong:
		# The moment passed: the town's guards grew, or members fell away.
		g.erase("ultimatum")
		_event("group_backs_down", g.home, "%s backs down from its demand for %s" % [g.name, g.home], { "group": gid }, [])
		return
	if LifeDooms.held(w, "group:" + gid, "group", "%s rises for %s against %s" % [g.name, g.home, owner], g.home, owner):
		return
	var chance := clampf(float(odds.ratio) - 0.3, 0.2, 0.9)
	if _roll(g.cause, g.home, "land:" + gid) < chance:
		take_land(gid)
	else:
		_event("group_crushed", g.home, "%s rises at %s and is crushed by %s" % [g.name, g.home, owner], { "group": gid, "faction": owner, "salience": 0.7, "major": true }, [])
		for m: String in g.members.duplicate():
			if _roll(g.cause, g.home, "fall:" + m) < 0.3:
				w.agents.add_opinion(m, w.agents.lord_of(owner), -30.0, "%s was crushed" % g.name, 3650)
		_end(gid, "lost", "crushed at %s" % g.home)


## The town goes over to the group, which becomes a realm there. Returns the new side's id ("" when the world forbids it).
func take_land(gid: String) -> String:
	var g: Dictionary = s.causes.groups[gid]
	var town := str(g.home)
	var old := w.factions.owner_of(town)
	var lead := w.agents.agent(g.leader)
	if lead.is_empty() or not w.allows("found", { "agent": g.leader, "from": old, "town": town, "group": gid }):
		return ""
	var c: Dictionary = causes().get(g.cause, {})
	var want := str(c.get("want", ""))
	var id := "realm_%s_%d" % [town, w.new_id()]
	if old != "" and w.factions.kind(old) != "free" and not w.allows("war", { "a": id, "b": old }):
		return ""
	var tname := str(w.data.get("settlements", {}).get(town, {}).get("name", town.capitalize()))
	if w.map.places.has(town) and str(w.map.places[town].get("name", "")) != "":
		tname = str(w.map.places[town].name)
	var name := ("Free %s" % tname) if want == "rebel" else ("%s of %s" % [str(g.name).trim_prefix("the ").trim_prefix("The ").capitalize(), tname])
	var fd: Dictionary = (w.factions.fdata(old).duplicate(true) if old != "" else {})
	for k in ["laws", "refuses", "rivals", "plan", "seeks_relics", "neutral", "name", "march_every"]:
		fd.erase(k)
	fd.name = name
	fd.kind = "kingdom"
	fd.lord = g.leader
	fd.seat = town
	fd.parent = old
	fd.founded_by = g.leader
	fd.from_group = gid
	if not w.s.has("founded"):
		w.s.founded = {}
	w.s.founded[id] = fd
	w.s.factions[id] = { "pool": float(g.members.size() + 1) * float(_land_rules().get("per_member", 8.0)), "money": 0, "alive": true }
	for m: String in [g.leader] + g.members:
		var a := w.agents.agent(m)
		if not a.is_empty():
			w.ambition._leave(a, id)
	lead.role = "lord"
	w.history.set_lord(id, g.leader, "founded")
	w.factions.change_owner(town, id, "rising", g.leader)
	if old != "" and w.factions.kind(old) != "free":
		w.factions.declare_war(id, old, "founded")
		var lord := w.agents.lord_of(old)
		if lord != "":
			w.agents.add_opinion(lord, g.leader, -100.0, "took %s from me" % town, 7300)
	g.realm = id
	# 5b: the news lights the cause in the old side's towns nearby.
	var spread := float(_rules().get("spread", 0.5))
	if spread > 0.0 and old != "":
		var h: Dictionary = s.causes.heat.get_or_add(g.cause, {})
		for n: Dictionary in w.map.within(town, 2.0):
			if n.id != town and w.s.settlements.has(n.id) and w.factions.owner_of(n.id) == old:
				h[n.id] = float(h.get(n.id, 0.0)) + float(c.get("spark", 4.0)) * spread
	_event("group_takes_land", town, "%s takes %s from %s: it is %s now, with %s as its lord" % [g.name, town, old, id, g.leader],
		{ "group": gid, "faction": id, "from": old, "major": true, "salience": 0.85 }, [])
	_end(gid, "won", "took %s and founded %s" % [town, id])
	return id


## The balance against the strong: a side holding too much of the land sparks a cause against it.
func _balance() -> void:
	var share := float(_rules().get("dominance", 0.0))
	if share <= 0.0 or w.s.settlements.is_empty():
		return
	var held := {}
	for place: String in w.s.settlements:
		var o := w.factions.owner_of(place)
		if o != "":
			held[o] = int(held.get(o, 0)) + 1
	for f: String in held:
		var id := "stop_" + f
		if float(held[f]) / float(w.s.settlements.size()) <= share:
			continue
		if not causes().has(id):
			add({ "id": id, "want": "stop", "against": f, "fed_by": { "town_taken": 3, "siege": 2 }, "draws": { "traits": { "bravery": 0.6, "honor": 0.4 } },
				"forms": "warband", "name": "the league against %s" % f, "min_members": 3 })
			_event("cause_sparked", "", "Talk turns against %s: it holds too much of the land" % f, { "cause": id }, [])
		for place: String in w.s.settlements:
			if w.factions.owner_of(place) != f:
				spark(id, place, 1.0)


func _end(gid: String, state: String, note: String) -> void:
	var g: Dictionary = s.causes.groups[gid]
	g.state = state
	g.note = note
	g.ended = w.day()
	if float(g.get("guards", 0.0)) > 0.0 and w.s.settlements.has(g.home):
		var st: Dictionary = w.s.settlements[g.home]
		st.guards = maxf(0.0, float(st.guards) - float(g.guards))
		g.guards = 0.0
	for m in [g.leader] + g.members:
		if w.agents.alive(m):
			w.agents.remember(w.agents.agent(m), "%s %s" % [g.name, { "won": "won", "lost": "fell apart", "broken": "broke up", "merged": "joined another group", "rested": "went home" }.get(state, state)])
	_event("group_" + state, g.home, "%s: %s" % [g.name, note], { "group": gid }, [])


## For the GM: causes with where they are hot, and the groups.
func view(name_of: Callable) -> Dictionary:
	var cs := []
	for id: String in causes():
		var c: Dictionary = causes()[id]
		var h: Dictionary = s.causes.heat.get(id, {})
		var hot := h.keys()
		hot.sort_custom(func(a, b): return float(h[a]) > float(h[b]))
		cs.append({ "id": id, "want": str(c.get("want", "")), "against": name_of.call(str(c.get("against", ""))), "against_id": str(c.get("against", "")),
			"forms": str(c.get("forms", "")), "spark": float(c.get("spark", 4.0)), "fed_by": c.get("fed_by", {}),
			"hot": hot.slice(0, 6).map(func(p): return { "place": name_of.call(p), "place_id": p, "heat": snappedf(float(h[p]), 0.1) }) })
	var gs := []
	for gid: String in s.causes.groups:
		var g: Dictionary = s.causes.groups[gid]
		gs.append({ "id": gid, "name": g.name, "kind": g.kind, "cause": g.cause, "leader": name_of.call(g.leader), "leader_id": g.leader,
			"members": g.members.map(func(m): return { "id": m, "name": name_of.call(m) }), "home": name_of.call(g.home), "home_id": g.home,
			"formed": g.formed, "state": g.state, "note": g.note, "realm": name_of.call(str(g.get("realm", ""))) if str(g.get("realm", "")) != "" else "",
			"demands_since": int(g.get("ultimatum", -1)), "land": land_odds(gid) if g.state == "active" else {},
			"pact": _pact_of(gid) })
	return { "causes": cs, "groups": gs, "wants": WANTS, "kinds": KINDS }


# ---- helpers ----------------------------------------------------------------------------------------------------------

## A cult's patron pact for the GM's view ({} without one).
func _pact_of(gid: String) -> Dictionary:
	var p: Dictionary = w.s.get("pacts", {}).get(gid, {})
	if p.is_empty():
		return {}
	return { "patron": p.patron, "patron_name": LifePacts.PATRONS.get(p.patron, p.patron), "rank": int(p.rank), "broken": p.get("broken", false) }


## The "groups" feel slider (LifeMacros), 1 without one.
func _feel() -> float:
	return w.knob("groups") if w.module("macros") != null else 1.0


func _roll(id: String, place: String, what: String) -> float:
	_rng.seed = LifeKitDice.key([int(data.get("seed", 1)), "cause", id, place, what, w.day()])
	return _rng.randf()


## Group events are heard by everyone (vis given as []); the rest GM-only.
func _event(kind: String, place: String, text: String, extra: Dictionary, vis := ["gm"]) -> void:
	var e := extra.duplicate()
	if not vis.is_empty():
		e.vis = vis
	w.event(kind, place, text, e)
