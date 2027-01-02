class_name LifePlayed
extends LifeModule
## People the GM plays (the kit's "played" feature; owner, 2027-01-02: "NPCs that are not in control of the auto life and
## the GM can move them himself, and the auto life system will react off that"). The sim never acts for a person the GM
## plays: they don't travel, trade, take jobs, marry, change side, plot, age into the grave or start a war until the GM
## says so, and no one but the GM and the players can kill them. Everything around them goes on, and answers what they do.
##
##   play(id, note) / release(id)     the GM takes a person, or hands them back to the world
##   deed({ who, what, kind, size, place, target, secret })   something they did, in the GM's words. The world answers:
##       talk        it is news (it travels like any news); a secret deed stays with the GM and nobody is blamed
##       feelings    the target, whoever loves the target, and the named people who saw it
##       towns       unrest up (harm, threat, rally against the town's side) or down (help)
##       sides       the target's side likes or hates the doer's side more (hate makes a war likelier)
##       answers     after harm, someone who hates them and can fight may set out after them. When they get there the
##                   GM is told: it is the GM's scene, never a death off-screen
##   The GM moves them with the Director as ever (move, goal, join, marry, war, ...). Only the GM's hand (by gm, or
##   minerva, who asks first) works on them: the Architect's moves for, by or against them are refused.
##
## How it holds: a played person's engine state is "away" (the engine's own word for "not here to be used": it skips them
## for jobs, posts, armies and decisions), they are out of their town's list of people the sim lives for, and a world
## rule refuses the rest. The side they lead keeps living its days (trade, guards, defence), but starts no war and makes
## no peace by itself.
## State s.played: { id: { day, note, home } }.

const KINDS := ["help", "harm", "threat", "rally", "betray", "speech"]
const SIZES := { "minor": 0, "major": 1, "huge": 2 }
const FELT := [12.0, 30.0, 55.0]
const STIR := [0.04, 0.12, 0.25]
const SIDE := [0.05, 0.15, 0.35]
const FAME := [2.0, 6.0, 15.0]
const ANSWER := [0.1, 0.4, 0.8]
const FIGHTERS := ["captain", "knight", "soldier", "guard", "mercenary", "adventurer"]
const WITNESSES := 40

var _hand := 0
var _rng := LifeRng.new()


const ASK_AGAIN := 30


func setup() -> void:
	s.played = {}
	s.played_calls = {}
	w.add_gate(gate)


func loaded() -> void:
	if not s.has("played"):
		s.played = {}


func is_played(id: String) -> bool:
	return s.get("played", {}).has(id)


## The GM's own hand: whatever this sets off on a played person is the GM's will.
func hand(act: Callable) -> void:
	_hand += 1
	act.call()
	_hand -= 1


func _leads(f) -> bool:
	return is_played(w.agents.lord_of(str(f)))


func gate(action: String, ctx: Dictionary) -> bool:
	if _hand > 0 or s.get("played", {}).is_empty():
		return true
	var cn := w.module("canon") as LifeCanon
	if bool(ctx.get("by_player", false)) or (cn != null and (cn._player > 0 or cn._force > 0)):
		return true
	match action:
		"death", "defect", "join", "found":
			return not is_played(str(ctx.get("agent", "")))
		"marry":
			return not (is_played(str(ctx.get("a", ""))) or is_played(str(ctx.get("b", ""))))
		"war":
			return not _leads(ctx.get("a", ""))   # others may still go to war on them
		"peace":
			return not (_leads(ctx.get("a", "")) or _leads(ctx.get("b", "")))
	return true


## The GM takes a person. Returns { ok, note, still: [what goes on around them without their say] }.
func play(id: String, note := "") -> Dictionary:
	var a := w.agents.agent(id)
	if a.is_empty() or a.state in ["dead", "faded"]:
		return { "ok": false, "note": "no living person '%s'" % id }
	if is_played(id):
		s.played[id].note = note if note != "" else str(s.played[id].note)
		return { "ok": true, "note": "you play %s already" % a.get("name", id), "still": _still(id) }
	a.fame = maxf(float(a.get("fame", 0.0)), 1.0)   # nobody the GM plays fades into the crowd
	var home := ""
	for p: String in s.get("notables", {}):
		if s.notables[p].has(id):
			s.notables[p].erase(id)
			home = p
	s.played[id] = { "day": w.day(), "note": note, "home": home }
	var d := w.module("director") as LifeDirector
	if d != null:
		for gid: String in d.goals():
			var g: Dictionary = d.goals()[gid]
			if g.state == "going" and g.agent == id and str(g.get("by", "gm")) == "architect":
				d.drop(gid)
				g.note = "the GM plays them now"
	_hold(id)
	return { "ok": true, "note": "%s is yours now: the world won't act for them, only answer them" % a.get("name", id), "still": _still(id) }


func release(id: String) -> bool:
	if not is_played(id):
		return false
	var was: Dictionary = s.played[id]
	s.played.erase(id)
	var a := w.agents.agent(id)
	if a.is_empty() or a.state in ["dead", "faded"]:
		return true
	if a.state == "away" and not on_road(id):
		a.state = "idle"
	# Back among the people the sim lives for, where they stand now.
	var p := str(a.get("at", ""))
	if str(was.home) != "" and s.has("notables"):
		if not s.notables.has(p):
			p = str(was.home)
		if s.notables.has(p) and not s.notables[p].has(id):
			s.notables[p].append(id)
			a.home = p
	w.agents.changed()
	return true


## What they are in the middle of that others carry on: a plot, a group, a side.
func _still(id: String) -> Array:
	var out := []
	for f: String in s.factions:
		if w.agents.lord_of(f) == id:
			out.append("%s, the side they lead, lives its days but starts no war and makes no peace until you say so" % f)
	for pid: String in s.get("conspiracies", {}).get("plots", {}):
		var p: Dictionary = s.conspiracies.plots[pid]
		if p.state == "plotting" and p.leader == id:
			out.append("the plot they lead goes on through the others in it")
	for gid: String in s.get("causes", {}).get("groups", {}):
		var g: Dictionary = s.causes.groups[gid]
		if g.state == "active" and g.leader == id:
			out.append("the group they lead goes on through its members")
	return out


func on_road(id: String) -> bool:
	for g in s.groups:
		if str(g.get("agent", "")) == id or str(g.get("commander", "")) == id or (g.get("named") is Array and g.named.has(id)):
			return true
	return false


func _hold(id: String) -> void:
	var a := w.agents.agent(id)
	if a.is_empty() or a.state in ["dead", "faded"]:
		s.played.erase(id)
		return
	if a.state == "idle":
		a.state = "away"
	if s.has("wake"):
		s.wake.erase(id)


func hourly() -> void:
	for id: String in s.played.keys():
		_hold(id)


func daily() -> void:
	hourly()
	_calls()


## A town that would call on a lord the GM plays asks the GM instead of hearing the sim's answer. One ask per lair
## until it is answered, then again after ASK_AGAIN days if the lair still stands.
func _calls() -> void:
	if not s.has("threats") or s.played.is_empty():
		return
	var open: Dictionary = s.get_or_add("played_calls", {})
	for key: String in open.keys():
		var t: Dictionary = s.threats.get(key, {})
		if t.is_empty() or t.state != "posted" or not _leads(s.settlements[t.town].owner):
			open.erase(key)
	for key: String in s.threats:
		var t: Dictionary = s.threats[key]
		if not t.state in ["new", "posted"] or not s.settlements.has(t.town) or not _leads(s.settlements[t.town].owner):
			continue
		t.asked = w.day()   # the engine never answers for them
		if t.state != "posted" or open.has(key) and (not open[key].answered or w.day() - int(open[key].day) < ASK_AGAIN):
			continue
		var lord := w.agents.lord_of(s.settlements[t.town].owner)
		open[key] = { "day": w.day(), "lord": lord, "answered": false }
		w.event("calls_on_you", t.town, "%s asks %s for help against the %s at %s" % [t.town, lord, t.faction, t.lair], { "lair": t.lair, "lord": lord, "vis": ["gm"] })


func calls() -> Array:
	var out := []
	var open: Dictionary = s.get("played_calls", {})
	for key: String in open:
		if open[key].answered or not s.threats.has(key):
			continue
		var t: Dictionary = s.threats[key]
		out.append({ "id": key, "who": str(open[key].lord), "town": str(t.town), "lair": str(t.lair), "faction": str(t.faction), "strong": int(t.guess), "day": int(open[key].day) })
	return out


## The GM's answer to a call: yes sends men (if their side has them to spare), no is heard by the town.
func answer_call(key: String, yes: bool) -> Dictionary:
	var open: Dictionary = s.get("played_calls", {})
	if not open.has(key) or open[key].answered or not s.threats.has(key) or s.threats[key].state != "posted":
		return { "ok": false, "note": "no one is waiting on that answer" }
	var t: Dictionary = s.threats[key]
	var lord := str(open[key].lord)
	if yes:
		hand(func(): w.contracts._ask_lord(key, t))
		if t.state != "lord":
			open[key].answered = true
			return { "ok": true, "sent": false, "note": "%s has no men to spare for %s (%s)" % [lord, t.town, w.agents.last_reason] }
		open.erase(key)
		return { "ok": true, "sent": true, "note": "%s sends men to %s" % [lord, t.lair] }
	open[key].answered = true
	w.event("lord_refused", t.town, "%s's call for help is refused by %s" % [t.town, lord], { "lair": t.lair, "lord": lord })
	return { "ok": true, "sent": false, "note": "%s tells %s no" % [lord, t.town] }


func list() -> Array:
	var out := []
	for id: String in s.played:
		var a := w.agents.agent(id)
		if a.is_empty():
			continue
		out.append({ "id": id, "name": str(a.get("name", id)), "role": str(a.get("role", "")), "faction": str(a.get("faction", "")),
			"at": str(a.get("at", "")), "travelling": on_road(id), "hurt": a.state == "injured", "since": int(s.played[id].day), "note": str(s.played[id].note), "still": _still(id) })
	return out


## Why a move by anyone but the GM can't touch this ("" when it can).
func refuses(kind: String, args: Dictionary, by: String) -> String:
	if by in ["gm", "minerva"] or s.played.is_empty():
		return ""
	var who := []
	match kind:
		"assassinate":
			who = [args.get("target", ""), args.get("by", "")]
		"marry":
			who = [args.get("a", ""), args.get("b", "")]
		"thought":
			who = [args.get("of", "")]
		"war", "peace":
			for f in [args.get("a", ""), args.get("b", "")]:
				if _leads(f):
					return "the GM plays who leads %s" % f
		"set_lord", "aggression":
			if _leads(args.get("faction", "")):
				return "the GM plays who leads %s" % args.faction
			who = [args.get("agent", "")]
		_:
			who = [args.get("agent", "")]
	for id in who:
		if is_played(str(id)):
			return "the GM plays %s" % w.agents.agent(str(id)).get("name", id)
	return ""


# --- What they do, and how the world answers ------------------------------------------

## Returns { ok, note, answers: [text] }.
func deed(d: Dictionary) -> Dictionary:
	var id := str(d.get("who", ""))
	if not is_played(id):
		return { "ok": false, "note": "the GM doesn't play '%s': take them first" % id }
	var a := w.agents.agent(id)
	var what := str(d.get("what", "")).strip_edges().substr(0, 300)
	var kind := str(d.get("kind", "speech"))
	var size := str(d.get("size", "major"))
	var place := str(d.get("place", "")) if str(d.get("place", "")) != "" else str(a.at)
	var target := str(d.get("target", ""))
	var secret := bool(d.get("secret", false))
	if what == "" or not kind in KINDS or not SIZES.has(size):
		return { "ok": false, "note": "say what they did; kind is one of %s, size one of %s" % [KINDS, SIZES.keys()] }
	if not w.map.places.has(place):
		return { "ok": false, "note": "no place '%s'" % place }
	var t_agent := w.agents.agent(target)
	if target != "" and t_agent.is_empty() and not s.factions.has(target) and not s.settlements.has(target):
		return { "ok": false, "note": "no person, side or town '%s'" % target }
	var n: int = SIZES[size]
	var name := str(a.get("name", id))
	var answers := []
	var side := str(t_agent.get("faction", "")) if not t_agent.is_empty() else target if s.factions.has(target) \
		else w.factions.owner_of(target if s.settlements.has(target) else place)
	var mine := str(a.faction)
	var good: int = { "help": 1, "harm": -1, "threat": -1, "betray": -1, "rally": 0, "speech": 0 }[kind]
	a.fame = float(a.fame) + FAME[n] * (0.25 if secret else 1.0)
	w.agents.remember(a, what)
	var e := { "agent": id, "deed": kind, "size": size, "target": target, "major": n > 0 and not secret, "salience": [0.45, 0.7, 0.9][n], "because": "the GM's story" }
	if secret:
		e.vis = ["gm"]
	w.event("npc_deed", place, what, e)
	# The town.
	if s.settlements.has(place):
		var st: Dictionary = s.settlements[place]
		var stir: float = STIR[n] * { "help": -1.0, "harm": 1.0, "threat": 0.7, "betray": 0.7, "rally": 1.0 if side != mine else -0.5, "speech": 0.0 }[kind]
		if stir != 0.0:
			var was := float(st.unrest)
			st.unrest = clampf(was + stir, 0.0, 1.0)
			if absf(float(st.unrest) - was) >= 0.01:
				answers.append("%s is %s" % [place, "more restless" if stir > 0.0 else "calmer"])
	if secret:
		answers.append("no one knows it was %s" % name)
		return _done(d, what, answers, secret)
	w.renown.heard_at(a, place)
	# The people: the target, those who love them, and those who saw.
	var hurt := {}   # id -> how much they turned
	if not t_agent.is_empty() and w.agents.alive(target) and good != 0:
		hurt[target] = good * FELT[n] * 1.5
	for o: String in s.agents:
		if o == id or hurt.has(o) or is_played(o) or not w.agents.alive(o):
			continue
		if not t_agent.is_empty() and good != 0 and (str(s.agents[o].get("spouse", "")) == target or w.agents.opinion(o, target) >= 30.0):
			hurt[o] = good * FELT[n]
	var seen := 0
	for o: String in s.agents:
		var b: Dictionary = s.agents[o]
		if seen >= WITNESSES:
			break
		if o == id or hurt.has(o) or is_played(o) or str(b.get("at", "")) != place or not w.agents.alive(o) or b.role == "child" or str(b.get("name", "")) == "":
			continue
		seen += 1
		var v := 0.0
		if good != 0:
			v = good * FELT[n] * (1.0 if str(b.faction) == side else 0.5)
			if good < 0 and str(b.faction) == mine and side != mine:
				v = FELT[n] * 0.3   # their own side cheers a blow at another
		else:
			# A speech or a call to arms: the bold and ambitious are drawn, the loyal of another side put off.
			var t: Dictionary = b.get("traits", {})
			v = FELT[n] * (float(t.get("ambition", 0.5)) + float(t.get("bravery", 0.5)) - (float(t.get("loyalty", 0.5)) * 1.6 if str(b.faction) != mine else 0.3))
		if absf(v) >= 2.0:
			hurt[o] = v
	var warm := 0
	var cold := 0
	for o: String in hurt:
		w.agents.add_opinion(o, id, clampf(hurt[o], -90.0, 90.0), what, [180, 720, 3650][n])
		if hurt[o] > 0.0:
			warm += 1
		else:
			cold += 1
	if warm > 0:
		answers.append("%d %s better of %s" % [warm, "person thinks" if warm == 1 else "people think", name])
	if cold > 0:
		answers.append("%d %s worse of %s" % [cold, "person thinks" if cold == 1 else "people think", name])
	# The sides.
	if good != 0 and side != mine and w.factions.kind(side) == "kingdom" and w.factions.kind(mine) == "kingdom":
		if not s.feelings.has(side):
			s.feelings[side] = { "likes": {}, "hates": {} }
		var how := "likes" if good > 0 else "hates"
		var row: Dictionary = s.feelings[side].get_or_add(how, {})
		row[mine] = minf(1.0, float(row.get(mine, 0.0)) + SIDE[n])
		answers.append("%s %s %s more" % [side, how, mine])
	if good < 0:
		var after := _answer(id, target, n, what, hurt)
		if after != "":
			answers.append(after)
	return _done(d, what, answers, secret)


func _done(d: Dictionary, what: String, answers: Array, secret: bool) -> Dictionary:
	var dir := w.module("director") as LifeDirector
	var out := { "ok": true, "note": what, "answers": answers }
	if dir != null:
		var l := dir._log("deed", { "agent": str(d.who), "kind": str(d.get("kind", "speech")), "size": str(d.get("size", "major")), "place": str(d.get("place", "")), "target": str(d.get("target", "")) },
			what, secret, { "ok": true, "note": "; ".join(answers) }, "gm")
		out.log_id = l.get("log_id", -1)
	return out


## Someone who hates them and can fight sets out after them (never more than three at once).
func _answer(id: String, target: String, n: int, what: String, hurt: Dictionary) -> String:
	var dir := w.module("director") as LifeDirector
	if dir == null:
		return ""
	var after := dir.goals().values().filter(func(g): return g.state == "going" and g.kind == "kill" and g.target == id)
	if after.size() >= 3:
		return ""
	_rng.seed = LifeKitDice.key([int(data.get("seed", 1)), "answer", id, w.day(), int(s.next_event)])
	if _rng.randf() >= ANSWER[n]:
		return ""
	var best := {}
	var top := 0.0
	for o: String in hurt:
		if float(hurt[o]) >= 0.0 or after.any(func(g): return g.agent == o):
			continue
		var b := w.agents.agent(o)
		if not str(b.get("role", "")) in FIGHTERS or b.state != "idle" or not w.agents.alive(o) or o == target and n == 2:
			continue
		var score := -w.agents.opinion(o, id) * (0.5 + float(b.get("traits", {}).get("bravery", 0.5)))
		if score > top:
			top = score
			best = b
	if best.is_empty():
		return ""
	var r := dir.goal(best.id, "kill", id, { "why": what, "secret": true, "by": "world", "by_day": w.day() + 90 })
	return "%s swears to answer it and sets out after them" % best.name if r.ok else ""
