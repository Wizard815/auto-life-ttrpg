class_name LifeDirector
extends LifeModule
## The DM's hand on the living world (owner, 2026-12-13: "things the DM should have a say in, as it's his story: he can
## add things the auto life will try to do to keep his story going, add thoughts to NPCs, kill someone or force an
## assassin to be bought; his story updates the auto life, and some way to affect it directly"). Three ways in:
##
##   act(kind, args)      it happens now (a death, a marriage, a town changing hands, a thought in someone's head)
##   goal(agent, kind, target, opts)   someone works toward it on their own: they travel there by road and do it when
##                        they arrive (or fail, and the log says why); assassins are hired, then go
##   story beats          LifeArcs.add_arc at runtime: the DM's planned moments with roles, dates, drivers, stand-ins
##                        and protection (the kit's arcs feature), added while the world runs
##
## Every act and goal is logged (s.director.log) with the DM's reason, and its events say "because" the DM's story. A
## secret act's events are GM-only until the DM reveals them. Acts still go through the world's gates (world rules,
## protections): a protected person can't be killed by the DM's hand either, unless the act says force.
##
## Kinds of act:
##   death { agent, why, force, by? }                  someone dies; why is how ("a heart attack"), by who did it (a
##                                                     person: those who cared for the dead turn on them)
##   assassinate { target, by?, hired_by?, fee? }       a blade is bought: by (or the nearest mercenary or adventurer)
##                                                     goes to the target and kills them; hired_by pays the fee
##   marry { a, b }                                    two people marry
##   move { agent, to }                                someone sets off for a place (by road, the engine's travel)
##   join { agent, faction }                           someone changes side
##   owner { place, faction }                          a town changes hands
##   war { a, b } | peace { a, b } | aggression { faction, value } | set_lord { faction, agent } | unrest { place, value }
##   thought { of, about, value (-100..100), why, days }   someone's opinion of someone: a reason in their head
##   memory { agent, text }                            something they now remember (what they talk about)
##   mood { agent, value, why, hours }                 (worlds with reactions)
##   money { agent | place, coins }                    give or take money
##   trait { agent, trait, value }                     greed, bravery, loyalty, honor, ambition (0..1)
##   lair { place, faction, members (40) }             monsters or bandits make a lair at a place that is no town (a
##                                                     dungeon breaks open, a gang moves in); more of them join one there
##   role { agent, role } | add_person { id, name, role, faction, home }   people the DM adds or changes
## Every act is logged with an id and who did it (by: gm, architect, minerva); undo(id, reason) takes one back with
## the opposite act, as news with the GM's reason (a death: they live after all), so the world adapts from there.
## Goal kinds: go (to a place), kill (a person: an assassination), marry (a person), join (a faction, at its seat),
##   meet (a person: they become friends, or enemies with value < 0).
## data "director": { fee: 300, assassin_roles: ["mercenary", "adventurer"], log_keep: 500 }
## State s.director: { log: [{ day, kind, args, why, secret, ok, note }], goals: { id: { agent, kind, target, why,
##   secret, made, by_day, state: going | done | failed, note } }, seq }

const ACTS := ["death", "assassinate", "marry", "move", "join", "owner", "war", "peace", "aggression", "set_lord", "unrest",
	"thought", "memory", "mood", "money", "trait", "role", "add_person", "lair"]
const GOALS := ["go", "kill", "marry", "join", "meet"]


## The ids the Architect cites at the end of a reason: " [e12, plot:p1]".
static var _cites := RegEx.create_from_string("\\s*\\[[a-z]+[0-9:_][^\\]]*\\]\\s*$")


func _cfg() -> Dictionary:
	return data.get("director", {}) if data.get("director") is Dictionary else {}


func setup() -> void:
	s.director = { "log": [], "goals": {}, "seq": 0 }


func loaded() -> void:
	if not s.has("director"):
		setup()


## A fact wrong with an act's args ("" when they can be used). Numbers may come as text from a model; an empty field
## counts as not given. Changes args in place.
func _bad_args(kind: String, args: Dictionary) -> String:
	for k in args.keys():
		if args[k] == null:
			args.erase(k)
	for k: String in ["value", "days", "hours", "coins", "fee", "members"]:
		if not args.has(k):
			continue
		var v = args[k]
		if v is String and (v as String).strip_edges().is_valid_float():
			v = (v as String).strip_edges().to_float()
		if not (v is float or v is int) or not is_finite(float(v)):
			return "%s must be a number" % k
		args[k] = clampf(float(v), -1e9, 1e9)
	match kind:
		"war", "peace":
			var a := str(args.get("a", ""))
			var b := str(args.get("b", ""))
			if a == b or not w.s.factions.has(a) or not w.s.factions.has(b):
				return "two sides of this world are needed (a and b)"
			if kind == "war" and "free" in [w.factions.kind(a), w.factions.kind(b)]:
				return "the free folk are no side to go to war with"
			if kind == "war" and not (w.faction_alive(a) and w.faction_alive(b)):
				return "%s has fallen: there is no one to fight" % _place_or_side(a if not w.faction_alive(a) else b)
			if kind == "war" and w.factions.enemies_of(a).has(b):
				return "they are at war already"
			if kind == "peace" and not w.factions.enemies_of(a).has(b):
				return "they are not at war"
		"aggression":
			if not w.s.factions.has(str(args.get("faction", ""))) or not args.has("value"):
				return "a faction and a value (0 to 1) are needed"
			args.value = clampf(float(args.value), 0.0, 1.0)
		"set_lord":
			if not w.s.factions.has(str(args.get("faction", ""))) or _alive(args.get("agent", "")).is_empty():
				return "a faction and a living person are needed"
			if w.factions.kind(str(args.faction)) == "free":
				return "the free folk follow no one: give the crown of a side"
		"unrest":
			if not w.s.settlements.has(str(args.get("place", ""))) or not args.has("value"):
				return "a town and a value (0 to 1) are needed"
			args.value = clampf(float(args.value), 0.0, 1.0)
	return ""


## Do it now. Returns { ok, note, ... } (ok false: why not, nothing changed).
func act(kind: String, args: Dictionary, why := "", secret := false, by := "gm") -> Dictionary:
	var pl := w.module("played") as LifePlayed
	if pl == null:
		return _act(kind, args, why, secret, by)
	var no := pl.refuses(kind, args, by)
	if no != "":
		return _log(kind, args, why, secret, { "ok": false, "note": no }, by)
	if not by in ["gm", "minerva"]:
		return _act(kind, args, why, secret, by)
	# The GM's hand works on the people the GM plays (everyone else's is refused by LifePlayed's rule).
	var out := [{}]
	pl.hand(func(): out[0] = _act(kind, args, why, secret, by))
	return out[0]


func _act(kind: String, args: Dictionary, why := "", secret := false, by := "gm") -> Dictionary:
	if not kind in ACTS:
		return _log(kind, args, why, secret, { "ok": false, "note": "no act '%s'" % kind }, by)
	var bad := _bad_args(kind, args)
	if bad != "":
		return _log(kind, args, why, secret, { "ok": false, "note": bad }, by)
	var out := { "ok": true, "note": "" }
	var undo := {}
	var first_event := int(w.s.next_event)
	var vis := ["gm"] if secret else []
	var because := "the GM's story" + (": " + why if why != "" else "")
	match kind:
		"death":
			var a := _alive(args.get("agent", ""))
			if a.is_empty():
				out = { "ok": false, "note": "no living person '%s'" % args.get("agent", "") }
			elif not args.get("force", false) and not w.allows("death", { "agent": a.id, "why": why }):
				out = { "ok": false, "note": "the world's rules protect %s (send force: true to override)" % a.name }
			else:
				# The engine asks the world's rules again as it kills: a forced death goes past them (LifeCanon.forced).
				var cn := w.module("canon") as LifeCanon
				# What people say of it: how it happened, never the Architect's reasoning or the ids it cites.
				var cause := _cites.sub(str(args.get("why", why if by != "architect" else "")), "")
				if cause == "" and str(args.get("by", "")) != "":
					cause = "killed by %s" % _name(str(args.by))
				if cause == "":
					cause = "no one can say how"
				var stood := _standing_of(a)
				var die := func(): w.agents.kill(a.id, cause, because)
				if cn != null and args.get("force", false):
					cn.forced(die)
				else:
					die.call()
				if a.state != "dead":
					out = { "ok": false, "note": "%s did not die (something in the world stopped it)" % a.name }
				else:
					_tag_since(first_event, vis, because)
					undo = { "op": "revive", "agent": a.id }
					undo.merge(_passed_on(a, stood))
					if str(args.get("by", "")) not in ["", a.id]:
						undo.killer = str(args.by)
						_killed_by(a, str(args.by))
		"assassinate":
			out = _hire(args, why, secret, by)
		"marry":
			var a := _alive(args.get("a", ""))
			var b := _alive(args.get("b", ""))
			if a.is_empty() or b.is_empty() or a.id == b.id:
				out = { "ok": false, "note": "two living people are needed" }
			elif w.agents.alive(str(a.get("spouse", ""))) or w.agents.alive(str(b.get("spouse", ""))):
				out = { "ok": false, "note": "one of them is married already" }
			elif not args.get("force", false) and not w.allows("marry", { "a": a.id, "b": b.id }):
				out = { "ok": false, "note": "the world's rules forbid it" }
			else:
				undo = { "op": "divorce", "a": a.id, "b": b.id, "a_was": str(a.get("spouse", "")), "b_was": str(b.get("spouse", "")) }
				a.spouse = b.id
				b.spouse = a.id
				_event("marriage", str(a.get("at", "")), "%s marries %s" % [a.name, b.name], { "agent": a.id, "other": b.id }, vis, because)
		"move":
			var a := _alive(args.get("agent", ""))
			var to := str(args.get("to", ""))
			if a.is_empty() or not w.map.places.has(to):
				out = { "ok": false, "note": "a living person and a place are needed" }
			else:
				undo = { "op": "travel", "agent": a.id, "to": str(a.get("at", "")) }
				w.agents._travel(a, to)
				out.note = "%s sets off for %s" % [a.name, to]
		"join":
			var a := _alive(args.get("agent", ""))
			var f := str(args.get("faction", ""))
			if a.is_empty() or not w.s.factions.has(f):
				out = { "ok": false, "note": "a living person and a faction are needed" }
			else:
				var was := str(a.faction)
				undo = { "op": "faction", "agent": a.id, "faction": was, "after": f }
				if was != f:
					undo.crowns = _leave_crown(a, f)
				a.faction = f
				w.agents.changed()
				_event("joins", str(a.get("at", "")), "%s leaves %s for %s" % [a.name, was, f], { "agent": a.id, "from": was, "to": f, "major": true }, vis, because)
		"owner":
			var place := str(args.get("place", ""))
			var f := str(args.get("faction", ""))
			if not w.s.settlements.has(place) or (f != "" and not w.s.factions.has(f)):
				out = { "ok": false, "note": "a town and a faction are needed" }
			else:
				undo = { "op": "owner", "place": place, "faction": w.factions.owner_of(place), "after": f }
				w.set_owner(place, f)
				if f != "" and not w.faction_alive(f):
					w.set_alive(f, true)   # a fallen side that holds a town again is back
				_event("town_taken", place, "%s is now held by %s" % [place, f if f != "" else "nobody"], { "faction": f, "major": true }, vis, because)
		"war", "peace", "aggression", "set_lord":
			var a2: Dictionary = args.duplicate()
			a2.do = kind
			match kind:
				"war":
					undo = { "op": "act", "kind": "peace", "args": { "a": args.get("a", ""), "b": args.get("b", "") } }
				"peace":
					undo = { "op": "act", "kind": "war", "args": { "a": args.get("a", ""), "b": args.get("b", "") } }
				"set_lord":
					undo = { "op": "act", "kind": "set_lord", "args": { "faction": args.get("faction", ""), "agent": w.agents.lord_of(str(args.faction)) }, "after": str(args.agent) }
					var nl := _alive(args.agent)
					undo.args.back = { "agent": nl.id, "faction": str(nl.faction), "role": str(nl.role) }
					_take_crown(nl, str(args.faction))
				"aggression":
					undo = { "op": "act", "kind": "aggression", "args": { "faction": args.get("faction", ""), "value": float(w.s.factions.get(str(args.get("faction", "")), {}).get("aggression", 0.5)) }, "after": float(args.value) }
			w.history.do_action(a2)
			if kind in ["war", "peace"] and w.factions.enemies_of(str(args.a)).has(str(args.b)) != (kind == "war"):
				out = { "ok": false, "note": "the world's rules forbid it" }
			_tag_since(first_event, vis, because)
		"unrest":
			# The engine's own "unrest" step is a riot over prices; the GM's sets how restless one town is.
			var place := str(args.place)
			var was := float(w.s.settlements[place].get("unrest", 0.0))
			w.s.settlements[place].unrest = float(args.value)
			undo = { "op": "unrest", "place": place, "by": float(args.value) - was }
			if absf(float(args.value) - was) >= 0.1:
				_event("unrest", place, "%s in %s" % ["tempers rise" if float(args.value) > was else "tempers cool", place], { "salience": 0.4 }, vis, because)
		"thought":
			var of := _alive(args.get("of", ""))
			var about := str(args.get("about", ""))
			if of.is_empty() or about == "":
				out = { "ok": false, "note": "of (a living person) and about are needed" }
			else:
				var v := clampf(float(args.get("value", 30)), -100.0, 100.0)
				var reason := str(args.get("why", why if why != "" else "the GM's story"))
				var before := _reason(of.id, about, reason)
				w.agents.add_opinion(of.id, about, v, reason, int(args.get("days", 365)))
				undo = { "op": "thought", "of": of.id, "about": about, "why": reason, "was": before, "after": _reason(of.id, about, reason) }
				out.opinion = w.agents.opinion(of.id, about)
		"memory":
			var a := _alive(args.get("agent", ""))
			if a.is_empty() or str(args.get("text", "")) == "":
				out = { "ok": false, "note": "a living person and a text are needed" }
			else:
				w.agents.remember(a, str(args.text))
		"mood":
			var a := _alive(args.get("agent", ""))
			if a.is_empty() or not w.reactions.on():
				out = { "ok": false, "note": "this world has no moods (data 'reactions'), or no such person" }
			else:
				w.reactions.add_mood(a.id, float(args.get("value", 0.3)), str(args.get("why", why)), int(args.get("hours", 72)))
		"money":
			var coins := float(args.get("coins", 0))
			if str(args.get("agent", "")) != "" and not _alive(args.agent).is_empty():
				_add_money_agent(_alive(args.agent), coins)
				undo = { "op": "act", "kind": "money", "args": { "agent": args.agent, "coins": -coins } }
			elif w.s.settlements.has(str(args.get("place", ""))):
				_add_money_town(str(args.place), coins)
				undo = { "op": "act", "kind": "money", "args": { "place": args.place, "coins": -coins } }
			else:
				out = { "ok": false, "note": "an agent or a town is needed" }
		"trait":
			var a := _alive(args.get("agent", ""))
			var t := str(args.get("trait", ""))
			if a.is_empty() or not t in ["greed", "bravery", "loyalty", "honor", "ambition"]:
				out = { "ok": false, "note": "a living person and one of greed, bravery, loyalty, honor, ambition" }
			else:
				undo = { "op": "act", "kind": "trait", "args": { "agent": a.id, "trait": t, "value": float(a.traits.get(t, 0.5)) }, "after": clampf(float(args.get("value", 0.5)), 0.0, 1.0) }
				a.traits[t] = clampf(float(args.get("value", 0.5)), 0.0, 1.0)
		"role":
			var a := _alive(args.get("agent", ""))
			if a.is_empty() or str(args.get("role", "")) == "":
				out = { "ok": false, "note": "a living person and a role are needed" }
			elif str(args.role) != "lord" and w.s.factions.keys().any(func(f): return w.agents.lord_of(f) == a.id):
				out = { "ok": false, "note": "%s leads a side: give the crown to someone else first" % a.name }
			else:
				undo = { "op": "act", "kind": "role", "args": { "agent": a.id, "role": str(a.role) }, "after": str(args.role) }
				a.role = str(args.role)
				w.agents.changed()
		"lair":
			var place := str(args.get("place", ""))
			var f := str(args.get("faction", ""))
			var n := clampf(float(args.get("members", 40)), 2.0, 2000.0)
			if not w.map.places.has(place) or w.s.settlements.has(place) or not w.factions.kind(f) in ["monster", "bandit"]:
				out = { "ok": false, "note": "a place that is no town and a monster or bandit side are needed" }
			elif w.s.lairs.has(place) and str(w.s.lairs[place].faction) != f:
				out = { "ok": false, "note": "the %s live there" % w.s.lairs[place].faction }
			else:
				if w.s.lairs.has(place):
					w.s.lairs[place].members = float(w.s.lairs[place].members) + n
				else:
					w.factions.make_lair(place, f, n, false)
					undo = { "op": "unlair", "place": place, "faction": f }
				_event("lair_founded", place, "%s gather at %s (about %d strong)" % [f, place, int(w.s.lairs[place].members)], { "faction": f, "major": n >= 60.0 }, vis, because)
		"add_person":
			var id := str(args.get("id", ""))
			var home := str(args.get("home", ""))
			if id == "" or w.s.agents.has(id) or not w.map.places.has(home):
				out = { "ok": false, "note": "a new id and a home place are needed" }
			else:
				var d := { "id": id, "name": str(args.get("name", id)), "role": str(args.get("role", "commoner")), "faction": str(args.get("faction", "free")), "home": home }
				if not w.s.factions.has(d.faction):
					d.faction = "free"
				w.agents.add_agent(d)
				undo = { "op": "remove", "agent": id }
				_event("arrival", home, "%s comes to %s" % [d.name, home], { "agent": id }, vis, because)
	if out.get("ok", false) and not undo.is_empty():
		out.undo = undo
	return _log(kind, args, why, secret, out, by)


## Who leads what: one lord leads a side and serves it. Someone who changes side lays down the crown they wore (the
## engine's own succession picks the next: an heir, a usurper, the blood), and someone given a crown serves that side.
## Returns { side: who leads it now } for the sides they led.
func _leave_crown(a: Dictionary, to: String) -> Dictionary:
	var out := {}
	for f: String in w.s.factions:
		if f == to or w.agents.lord_of(f) != a.id:
			continue
		w.s.lords[f] = ""
		if str(a.get("title", "")) == "lord of " + f:
			a.title = ""
		if w.faction_alive(f) and w.factions.kind(f) == "kingdom":
			var side := str(a.faction)
			var role := str(a.role)
			a.faction = f
			a.role = "lord"
			w.history.on_death(a)   # the engine's succession; nobody dies
			a.faction = side
			a.role = role
		out[f] = w.agents.lord_of(f)
	return out


func _take_crown(a: Dictionary, f: String) -> void:
	var old := w.agents.agent(w.agents.lord_of(f))
	if not old.is_empty() and old.id != a.id and str(old.get("title", "")) == "lord of " + f:
		old.title = ""
	if str(a.faction) != f:
		_leave_crown(a, f)
		a.faction = f
	a.role = "lord"   # the engine finds the next lord only for one whose role it was
	w.agents.changed()


## Gives a crown back to someone when the one who got it then still wears it.
func _crown_back(a: Dictionary, crowns: Dictionary) -> void:
	for f: String in crowns:
		if w.faction_alive(f) and w.agents.lord_of(f) == str(crowns[f]) and str(crowns[f]) != a.id:
			_take_crown(a, f)
			w.history.set_lord(f, a.id, "undo")


## What someone has and leads, before they die; and where it went, after: so a death taken back takes that back too.
func _standing_of(a: Dictionary) -> Dictionary:
	var kin := {}
	for k: String in a.get("children", []) + [str(a.get("spouse", ""))]:
		if w.agents.alive(k):
			kin[k] = w.s.agents[k].get("money", 0)
	return { "led": w.s.factions.keys().filter(func(f): return w.agents.lord_of(f) == a.id), "kin": kin,
		"items": w.items.of(a.id).map(func(it): return it.id) }


func _passed_on(a: Dictionary, was: Dictionary) -> Dictionary:
	var out := { "crowns": {}, "items": {} }
	for f: String in was.led:
		out.crowns[f] = w.agents.lord_of(f)
	for k: String in was.kin:
		var got = w.s.agents[k].get("money", 0) - was.kin[k]
		if got > 0:
			out.heir = k
			out.money = got
	for id: String in was.items:
		out.items[id] = str(w.items.item(id).get("owner", ""))
	return out


## A death the GM says someone caused (death { by }): those who cared for the dead turn on the killer, and the killer
## remembers it. The world takes it from there (heirs, feuds, plots of revenge are the sim's own).
func _killed_by(a: Dictionary, by: String) -> void:
	var killer := w.agents.agent(by)
	if killer.is_empty() or by == a.id:
		return
	w.agents.remember(killer, "killed %s" % a.get("name", a.id))
	for id: String in w.s.agents:
		if id == by or id == a.id or not w.agents.alive(id):
			continue
		if str(w.s.agents[id].get("spouse", "")) == a.id or w.agents.opinion(id, a.id) >= 30.0:
			w.agents.add_opinion(id, by, -60.0, "killed %s" % a.get("name", a.id), 3650)


## Takes back an act from the log (its id), with the GM's reason: the opposite act happens now, as news with that
## reason, so the world (and the Architect) adapt from here. What the first act set off stays: that happened.
## Returns { ok, note }.
func undo(log_id: int, reason: String, by := "gm") -> Dictionary:
	var e := {}
	for l: Dictionary in s.director.log:
		if int(l.get("id", -1)) == log_id:
			e = l
	if e.is_empty():
		return { "ok": false, "note": "no act %d in the log" % log_id }
	if e.get("undone", false):
		return { "ok": false, "note": "that act was already taken back" }
	var u: Dictionary = e.get("undo", {})
	if u.is_empty():
		return { "ok": false, "note": "a %s can't be taken back (only changed by a new act)" % e.kind }
	var why := "undo: %s" % (reason if reason != "" else "the GM took it back")
	var vis := ["gm"] if e.get("secret", false) else []
	var out := { "ok": true, "note": "" }
	match str(u.op):
		"revive":
			var a := w.agents.agent(str(u.agent))
			if a.is_empty() or a.state != "dead":
				out = { "ok": false, "note": "they are not dead now" }
			else:
				a.state = "idle"
				a.erase("died")
				w.agents.remember(a, "lived after all: %s" % reason)
				w.agents.changed()
				_take_back_death(a, u)
				_event("revived", str(a.get("at", "")), "%s lives after all: %s" % [a.get("name", a.id), reason if reason != "" else "the tale of the death was wrong"], { "agent": a.id, "major": true }, vis, why)
		"divorce":
			var a := w.agents.agent(str(u.a))
			var b := w.agents.agent(str(u.b))
			if str(a.get("spouse", "")) != str(u.b) or str(b.get("spouse", "")) != str(u.a):
				return { "ok": false, "note": "they are not married to each other now" }
			# Widowed before: widowed again (unless the one they lost came back since).
			a.spouse = _lost(a.id, str(u.get("a_was", "")))
			b.spouse = _lost(b.id, str(u.get("b_was", "")))
			_event("marriage_ends", str(a.get("at", "")), "%s and %s are no longer wed: %s" % [a.get("name", u.a), b.get("name", u.b), reason], { "agent": u.a, "other": u.b }, vis, why)
		"travel":
			var a := _alive(u.agent)
			if a.is_empty() or not w.map.places.has(str(u.to)):
				out = { "ok": false, "note": "they can't go back now" }
			else:
				w.agents._travel(a, str(u.to))
		"faction":
			var a := _alive(u.agent)
			if a.is_empty() or not w.s.factions.has(str(u.faction)):
				out = { "ok": false, "note": "they or their old side are gone" }
			elif str(a.faction) != str(u.after):
				out = { "ok": false, "note": "they have changed side again since" }
			else:
				_leave_crown(a, str(u.faction))
				a.faction = str(u.faction)
				w.agents.changed()
				_crown_back(a, u.get("crowns", {}))
				_event("joins", str(a.get("at", "")), "%s goes back to %s: %s" % [a.name, u.faction, reason], { "agent": a.id, "to": u.faction }, vis, why)
		"owner":
			if w.factions.owner_of(str(u.place)) != str(u.after):
				return { "ok": false, "note": "%s has changed hands again since: give it to someone with a new act" % u.place }
			w.set_owner(str(u.place), str(u.faction))
			if str(u.faction) != "" and not w.faction_alive(str(u.faction)):
				w.set_alive(str(u.faction), true)
			_event("town_taken", str(u.place), "%s is held by %s again: %s" % [u.place, u.faction if str(u.faction) != "" else "nobody", reason], { "faction": u.faction, "major": true }, vis, why)
		"unlair":
			if str(w.s.lairs.get(str(u.place), {}).get("faction", "")) != str(u.faction):
				return { "ok": false, "note": "that lair is gone already" }
			w.s.lairs.erase(str(u.place))
			_event("lair_starved", str(u.place), "the %s leave %s: %s" % [u.faction, u.place, reason], { "faction": u.faction }, vis, why)
		"unrest":
			if not w.s.settlements.has(str(u.place)):
				return { "ok": false, "note": "that town is gone" }
			var st: Dictionary = w.s.settlements[str(u.place)]
			st.unrest = clampf(float(st.get("unrest", 0.0)) - float(u.by), 0.0, 1.0)
		"thought":
			# That one reason leaves their head; what else they think of each other stays.
			var ops: Array = w.s.agents.get(str(u.of), {}).get("opinions", {}).get(str(u.about), [])
			var at := ops.find_custom(func(m): return m == u.after) if not u.after.is_empty() else -1
			if at < 0:
				out = { "ok": false, "note": "that thought has passed, or changed since" }
			elif u.was.is_empty():
				ops.remove_at(at)
			else:
				ops[at] = (u.was as Dictionary).duplicate()
		"unhire":
			if not drop(str(u.goal)):
				return { "ok": false, "note": "the blade has done the job or given it up: undo what they did instead" }
			s.director.goals[str(u.goal)].note = "taken back: %s" % reason
			if not w.agents.agent(str(u.assassin)).is_empty():
				_add_money_agent(w.agents.agent(str(u.assassin)), -float(u.fee))
			if not w.agents.agent(str(u.payer)).is_empty():
				_add_money_agent(w.agents.agent(str(u.payer)), float(u.fee))
		"drop":
			if not drop(str(u.goal)):
				out = { "ok": false, "note": "that goal is already over (done or failed); undo what it did instead" }
			else:
				s.director.goals[str(u.goal)].note = "taken back: %s" % reason
		"remove":
			var a := w.agents.agent(str(u.agent))
			if not a.is_empty():
				a.state = "faded"
				w.agents.changed()
				_event("departure", str(a.get("at", "")), "%s is gone: %s" % [a.get("name", u.agent), reason], { "agent": u.agent }, vis, why)
		"act":
			var args: Dictionary = (u.args as Dictionary).duplicate()
			args.force = true
			var back: Dictionary = args.get("back", {})
			args.erase("back")
			if u.has("after") and _now(str(u.kind), args) != u.after:
				return { "ok": false, "note": "that has changed again since: make a new act instead" }
			if str(u.kind) == "set_lord" and str(args.agent) == "":
				# No one led them before: the seat is empty again.
				var f := str(args.faction)
				var now := w.agents.agent(w.agents.lord_of(f))
				w.s.lords[f] = ""
				if str(now.get("title", "")) == "lord of " + f:
					now.title = ""
				_event("lord_gone", str(now.get("at", "")), "%s no longer leads %s: %s" % [now.get("name", now.get("id", "")), f, reason], { "faction": f, "major": true }, vis, why)
				_log("undo", { "of": log_id }, why, e.get("secret", false), { "ok": true, "note": "took back the set_lord" }, by)
			elif str(u.kind) == "set_lord" and _alive(args.agent).is_empty():
				return { "ok": false, "note": "the lord before is dead or gone: name a new one instead" }
			else:
				out = act(str(u.kind), args, why, e.get("secret", false), by)
				s.director.log[-1].erase("undo")
			if out.ok and not back.is_empty() and w.agents.alive(str(back.agent)):
				# The one who had the crown for a while goes back to who they were.
				var b := w.agents.agent(str(back.agent))
				if str(b.faction) == str(args.faction) and w.s.factions.has(str(back.faction)):
					b.faction = str(back.faction)
				b.role = str(back.role)
				w.agents.changed()
	if out.ok:
		e.undone = true
		e.undone_why = reason
		if str(u.op) != "act":
			_log("undo", { "of": log_id }, why, e.get("secret", false), { "ok": true, "note": "took back the %s" % e.kind }, by)
	return out


## The dead spouse someone was widowed by, when the dead were still theirs ("" otherwise).
func _lost(id: String, was: String) -> String:
	return was if was != "" and not w.agents.alive(was) and str(w.agents.agent(was).get("spouse", "")) == id else ""


## What a death set off that is not true any more: the crown the heir still wears, what they inherited and still have,
## and the hate for the killing. A widow or widower who has wed again since stays with their new spouse.
func _take_back_death(a: Dictionary, u: Dictionary) -> void:
	_crown_back(a, u.get("crowns", {}))
	var heir := _alive(u.get("heir", ""))
	if not heir.is_empty():
		w.pay(heir, "money", a, "money", mini(int(u.get("money", 0)), int(heir.get("money", 0))))
	var got: Dictionary = u.get("items", {})
	for id: String in got:
		if not w.items.item(id).is_empty() and str(w.items.item(id).get("owner", "")) == str(got[id]):
			w.items.give(id, a.id)
	var sp := w.agents.agent(str(a.get("spouse", "")))
	if not sp.is_empty() and str(sp.get("spouse", "")) != a.id:
		a.spouse = ""
	var killer := str(u.get("killer", ""))
	if killer == "":
		return
	for id: String in w.s.agents:
		var ops: Dictionary = w.s.agents[id].get("opinions", {})
		if ops.has(killer):
			ops[killer] = ops[killer].filter(func(m): return str(m.get("why", "")) != "killed %s" % a.get("name", a.id))


## The value an act with one value left behind, as it is now.
func _now(kind: String, args: Dictionary) -> Variant:
	match kind:
		"set_lord":
			return w.agents.lord_of(str(args.faction))
		"aggression":
			return float(w.s.factions.get(str(args.faction), {}).get("aggression", 0.5))
		"trait":
			return float(w.agents.agent(str(args.agent)).get("traits", {}).get(str(args.trait), 0.5))
		"role":
			return str(w.agents.agent(str(args.agent)).get("role", ""))
	return null


## The newest reason of these words someone has for what they think of someone ({} when there is none).
func _reason(of: String, about: String, why: String) -> Dictionary:
	var ops: Array = w.s.agents.get(of, {}).get("opinions", {}).get(about, [])
	for i in range(ops.size() - 1, -1, -1):
		if str(ops[i].get("why", "")) == why:
			return (ops[i] as Dictionary).duplicate()
	return {}


## Someone works toward it on their own. opts: { why, secret, by_day (gives up after), value (meet) }.
func goal(agent: String, kind: String, target: String, opts := {}) -> Dictionary:
	var a := _alive(agent)
	if a.is_empty():
		return { "ok": false, "note": "no living person '%s'" % agent }
	var pl := w.module("played") as LifePlayed
	var no := pl.refuses("goal", { "agent": agent }, str(opts.get("by", "gm"))) if pl != null else ""
	if no != "":
		return { "ok": false, "note": no }
	if not kind in GOALS:
		return { "ok": false, "note": "no goal '%s' (one of %s)" % [kind, GOALS] }
	if _where(kind, target) == "":
		return { "ok": false, "note": "can't find where '%s' is" % target }
	s.director.seq = int(s.director.seq) + 1
	var gid := "g%d" % s.director.seq
	s.director.goals[gid] = { "agent": agent, "kind": kind, "target": target, "why": str(opts.get("why", "")), "secret": bool(opts.get("secret", false)),
		"made": w.day(), "by_day": int(opts.get("by_day", w.day() + 120)), "state": "going", "note": "", "value": float(opts.get("value", 40)), "hired_by": str(opts.get("hired_by", "")), "by": str(opts.get("by", "gm")) }
	var logged := _log("goal:" + kind, { "agent": agent, "target": target, "goal": gid }, str(opts.get("why", "")), bool(opts.get("secret", false)), { "ok": true, "note": "%s now works to %s %s" % [a.name, "go to" if kind == "go" else kind, _name(target) if kind in ["kill", "marry", "meet"] else _place_or_side(target)], "undo": { "op": "drop", "goal": gid } }, str(opts.get("by", "gm")))
	_step(gid)
	return { "ok": true, "goal": gid, "log_id": logged.get("log_id", -1) }


func goals() -> Dictionary:
	return s.director.goals


func log_of(count := 50) -> Array:
	var l: Array = s.director.log
	return l.slice(maxi(0, l.size() - count))


## The DM drops a goal (nothing else changes).
func drop(gid: String) -> bool:
	var g: Dictionary = s.director.goals.get(gid, {})
	if g.is_empty() or g.state != "going":
		return false
	g.state = "failed"
	g.note = "dropped by the GM"
	return true


func daily() -> void:
	_seats()
	for gid: String in s.director.goals.keys():
		if s.director.goals[gid].state == "going":
			_step(gid)


## However it came about (an heir sworn elsewhere, a story beat, an undo), a lord serves the side they lead, a side
## that lost its lord without an heir finds one after two weeks, and a fallen side whose last army takes a town is back.
const SEAT_DAYS := 14

func _seats() -> void:
	for f: String in w.s.factions:
		if w.factions.kind(f) != "kingdom":
			continue
		if not w.faction_alive(f):
			if w.factions.settlements_of(f).is_empty():
				continue
			w.set_alive(f, true)
		var empty: Dictionary = s.director.get("empty_seats", {})
		var a := w.agents.agent(w.agents.lord_of(f))
		if not a.is_empty():
			if empty.has(f):
				empty.erase(f)
			if str(a.faction) != f and w.agents.lord_of(str(a.faction)) != a.id:
				a.faction = f
				w.agents.changed()
		elif w.s.lords.has(f) and not w.factions.settlements_of(f).is_empty():
			if not empty.has(f):
				empty[f] = w.day()
				s.director.empty_seats = empty
			elif w.day() - int(empty[f]) >= SEAT_DAYS:
				var was := w.agents.agent(str(w.s.lords[f]))
				w.history.on_death({ "id": str(was.get("id", f)), "name": str(was.get("name", f)), "role": "lord", "faction": f,
					"heir": str(was.get("heir", "")), "house": str(was.get("house", "")), "home": w.factions.settlements_of(f)[0] })


# ---- goals, step by step ----------------------------------------------------------------------------------------------

## Where the goal is done: a place, the target person's place, the faction's seat.
func _where(kind: String, target: String) -> String:
	match kind:
		"go":
			return target if w.map.places.has(target) else ""
		"kill", "marry", "meet":
			var t := _alive(target)
			return str(t.get("at", t.get("home", ""))) if not t.is_empty() else ""
		"join":
			return str(w.factions.fdata(target).get("seat", "")) if w.s.factions.has(target) else ""
	return ""


func _step(gid: String) -> void:
	var g: Dictionary = s.director.goals[gid]
	var a := _alive(g.agent)
	if a.is_empty():
		_end(gid, "failed", "%s is dead" % g.agent)
		return
	if w.day() > int(g.by_day):
		_end(gid, "failed", "ran out of time")
		return
	var where := _where(g.kind, g.target)
	if where == "":
		_end(gid, "failed", "%s is gone" % g.target)
		return
	if str(a.get("at", "")) != where:
		# On the road already (the engine moves them, state "away"); otherwise set off.
		# (Someone the GM plays is always "away" to the engine: what counts is whether they are on a road.)
		var pl := w.module("played") as LifePlayed
		if str(a.get("state", "")) != "away" or (pl != null and pl.is_played(a.id) and not pl.on_road(a.id)):
			w.agents._travel(a, where)
		return
	var vis := ["gm"] if g.secret else []
	match g.kind:
		"go":
			_end(gid, "done", "%s reached %s" % [a.name, where])
		"kill":
			var pl := w.module("played") as LifePlayed
			if pl != null and pl.is_played(g.target) and not str(g.get("by", "gm")) in ["gm", "minerva"]:
				# Never a death off-screen for someone the GM plays: the GM has a scene.
				_end(gid, "done", "%s has found %s" % [a.name, _name(g.target)])
				_event("confrontation", where, "%s has come for %s at %s: play it out" % [a.name, _name(g.target), where],
					{ "agent": a.id, "victim": g.target, "major": true, "salience": 0.9 }, ["gm"], g.why)
				return
			var r := act("death", { "agent": g.target, "why": "assassinated by %s" % a.name, "by": a.id }, g.why, g.secret, str(g.get("by", "gm")))
			if r.ok:
				_end(gid, "done", "%s killed %s" % [a.name, _name(g.target)])
				_event("assassination", where, "%s is assassinated%s" % [_name(g.target), "" if g.secret else " by %s" % a.name],
					{ "agent": a.id, "victim": g.target, "hired_by": g.hired_by, "major": true }, vis, "the GM's story" + (": " + g.why if g.why != "" else ""))
			else:
				_end(gid, "failed", r.note)
		"marry":
			var r := act("marry", { "a": a.id, "b": g.target }, g.why, g.secret, str(g.get("by", "gm")))
			_end(gid, "done" if r.ok else "failed", r.note)
		"join":
			var r := act("join", { "agent": a.id, "faction": g.target }, g.why, g.secret, str(g.get("by", "gm")))
			_end(gid, "done" if r.ok else "failed", r.note)
		"meet":
			w.agents.add_opinion(a.id, g.target, g.value, g.why if g.why != "" else "they met", 365)
			w.agents.add_opinion(g.target, a.id, g.value, g.why if g.why != "" else "they met", 365)
			_end(gid, "done", "%s met %s" % [a.name, _name(g.target)])


func _end(gid: String, state: String, note: String) -> void:
	var g: Dictionary = s.director.goals[gid]
	g.state = state
	g.note = note
	g.ended = w.day()
	_event("dm_goal_" + state, str(_alive(g.agent).get("at", "")), note, { "agent": g.agent, "goal": gid }, ["gm"], "the GM's story")


## Buy a blade: the given one, or the nearest living mercenary (or adventurer) who isn't the target; they get a kill goal.
func _hire(args: Dictionary, why: String, secret: bool, who := "gm") -> Dictionary:
	var target := _alive(args.get("target", ""))
	if target.is_empty():
		return { "ok": false, "note": "no living target '%s'" % args.get("target", "") }
	var by := _alive(args.get("by", ""))
	if by.is_empty():
		var roles: Array = _cfg().get("assassin_roles", ["mercenary", "adventurer"])
		var best := {}
		var bd := INF
		for id: String in w.s.agents:
			var c: Dictionary = w.s.agents[id]
			if id == target.id or c.get("state", "") in ["dead", "faded"] or not str(c.get("role", "")) in roles:
				continue
			var d := w.map.days(str(c.get("at", "")), str(target.get("at", ""))) if str(c.get("at", "")) != "" and str(target.get("at", "")) != "" else INF
			if d < bd:
				bd = d
				best = c
		by = best
	if by.is_empty():
		return { "ok": false, "note": "no blade for hire in this world (no mercenary or adventurer)" }
	var fee := float(args.get("fee", _cfg().get("fee", 300)))
	var payer := str(args.get("hired_by", ""))
	var pa := _alive(payer)
	if not pa.is_empty():
		_add_money_agent(pa, -fee)
	_add_money_agent(by, fee)
	var r := goal(by.id, "kill", target.id, { "why": why, "secret": secret, "hired_by": payer, "by_day": w.day() + int(args.get("days", 90)), "by": who })
	var hired := { "ok": r.ok, "note": "%s is hired to kill %s" % [by.name, target.name], "assassin": by.id, "goal": r.get("goal", "") }
	if r.ok:
		hired.undo = { "op": "unhire", "goal": r.goal, "assassin": by.id, "payer": payer if not pa.is_empty() else "", "fee": fee }
	return hired


# ---- helpers ----------------------------------------------------------------------------------------------------------

func _alive(id) -> Dictionary:
	var a := w.agents.agent(str(id))
	return a if not a.is_empty() and not (a.get("state", "") in ["dead", "faded"]) else {}


func _name(id: String) -> String:
	return str(w.agents.agent(id).get("name", id))


## A place's or a side's name for the GM's log ("go to Millbrook", not "go millbrook"); the id when it has none.
func _place_or_side(id: String) -> String:
	for p in w.data.get("places", []):
		if p is Dictionary and str(p.get("id", "")) == id:
			return str(p.get("name", id.capitalize()))
	var f = w.data.get("factions", {}).get(id)
	return str(f.get("name", id.capitalize())) if f is Dictionary else id


## Money through the engine's helpers when it has them (AL-22: stored balances are whole units, scale in data
## "money"), else in coins as before.
func _add_money_agent(a: Dictionary, coins: float) -> void:
	if w.has_method("to_units"):
		w.add_money(a, "money", w.to_units(coins))
	else:
		a.money = float(a.get("money", 0.0)) + coins


func _add_money_town(place: String, coins: float) -> void:
	var st: Dictionary = w.s.settlements[place]
	if w.has_method("to_units"):
		w.add_money(st, "treasury", w.to_units(coins))
	else:
		st.treasury = float(st.get("treasury", 0.0)) + coins


func _event(kind: String, place: String, text: String, extra: Dictionary, vis: Array, because: String) -> void:
	var e := extra.duplicate()
	if not vis.is_empty():
		e.vis = vis
	e.because = because
	w.event(kind, place, text, e)


## The engine's own act just made these events (none, or several: a lord's death and the heir's rise): mark them
## GM-only when secret, and why.
func _tag_since(first: int, vis: Array, because: String) -> void:
	var ev: Array = w.s.get("events", [])
	for i in range(ev.size() - 1, -1, -1):
		var e: Dictionary = ev[i]
		if int(e.id) < first:
			return
		if not vis.is_empty():
			e.vis = vis
		e.because = because


func _log(kind: String, args: Dictionary, why: String, secret: bool, out: Dictionary, by := "gm") -> Dictionary:
	var l: Array = s.director.log
	s.director.log_seq = int(s.director.get("log_seq", 0)) + 1
	var entry := { "id": s.director.log_seq, "day": w.day(), "kind": kind, "args": args, "why": why, "secret": secret, "ok": bool(out.get("ok", false)), "note": str(out.get("note", "")), "by": by }
	if out.has("undo"):
		entry.undo = out.undo
		out.erase("undo")
	l.append(entry)
	out.log_id = s.director.log_seq
	var keep := int(_cfg().get("log_keep", 500))
	if l.size() > keep:
		s.director.log = l.slice(l.size() - keep)
	return out
