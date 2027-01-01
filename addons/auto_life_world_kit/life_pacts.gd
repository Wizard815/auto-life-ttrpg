class_name LifePacts
extends LifeModule
## Patron pacts (the kit's "pacts" feature; research report "Auto Life for the Game Master", item 19, from Stellaris's
## patron pacts, DD #272; ideas only). A cult group (LifeCauses, kind "cult" or a "faith" cause) may bind itself to a
## power: a patron of one of the magic kinds (arcane, fey, holy, infernal; the aura at their home if there is one).
##
##   pact      once a week an active cult with no pact rolls the kit's dice (pact_chance, 0.08): it makes one. Secret:
##             only the GM hears of it.
##   ranks     the pact deepens with time, hidden from everyone but the GM: ranks 1..4 at "ranks" days (default 60,
##             180, 360, 600: Stellaris counts 5/15/30/50 years, too slow for a campaign; set your own).
##               1 the cult grows bolder: its strength counts 25% more when it demands land (per rank)
##               2 the patron's mark: an aura of its kind at the cult's home (with the "magic" feature), stronger each rank
##               3 signs: something strange is seen at the home (an event everyone there hears)
##               4 the patron calls in its due: an event for the GM (the price is the GM's to set)
##   upkeep    every 30 days the patron wants its due: the kit's dice; on a miss someone at the home goes missing (an
##             event everyone there hears: the hook). A cult that falls below 3 people breaks the pact: the patron is
##             angry (a GM event, and the aura at home turns infernal if it wasn't holy).
## data "pacts": {} (on), or { pact_chance, ranks: [60, 180, 360, 600], upkeep_miss: 0.35 }
## State s.pacts: { <group id>: { patron, since, rank, last_due, broken } }

const RANKS := [60, 180, 360, 600]
## Who the patron is stays the GM's: the kit only names its kind.
const PATRONS := { "arcane": "an arcane power", "fey": "a fey power", "holy": "a holy power", "infernal": "an infernal power" }

var _rng := LifeRng.new()


func _cfg() -> Dictionary:
	var d = data.get("pacts", {})
	return d if d is Dictionary else {}


func setup() -> void:
	s.pacts = {}


func loaded() -> void:
	if not s.has("pacts"):
		s.pacts = {}


func _roll(parts: Array) -> float:
	_rng.seed = LifeKitDice.key([int(data.get("seed", 1)), "pacts"] + parts)
	return _rng.randf()


func _ranks() -> Array:
	var r = _cfg().get("ranks", RANKS)
	return r if r is Array and r.size() == 4 else RANKS


func _cultish(g: Dictionary) -> bool:
	if str(g.get("kind", "")) == "cult":
		return true
	var c: Dictionary = w.s.get("causes", {}).get("made", {}).get(str(g.get("cause", "")), {})
	if c.is_empty():
		var cz := w.module("causes") as LifeCauses
		if cz != null:
			c = cz.causes().get(str(g.get("cause", "")), {})
	return str(c.get("want", "")) == "faith"


## How much a pact adds to the group's strength (1 without one).
func strength(gid: String) -> float:
	var p: Dictionary = s.pacts.get(gid, {})
	return 1.0 + 0.25 * int(p.get("rank", 0)) if not p.is_empty() and not p.get("broken", false) else 1.0


func daily() -> void:
	var groups: Dictionary = w.s.get("causes", {}).get("groups", {})
	for gid: String in s.pacts:
		var p: Dictionary = s.pacts[gid]
		if p.get("broken", false):
			continue
		var g: Dictionary = groups.get(gid, {})
		if g.is_empty() or g.state != "active" or g.members.size() + 1 < 3:
			_break(gid, "the cult is no more" if g.is_empty() or g.state != "active" else "too few are left to keep it")
			continue
		var days := w.day() - int(p.since)
		var rank := 0
		for i in 4:
			if days >= int(_ranks()[i]):
				rank = i + 1
		if rank > int(p.rank):
			p.rank = rank
			_rank_up(gid, g, p)
		if w.day() - int(p.last_due) >= 30:
			p.last_due = w.day()
			if _roll(["due", gid, w.day()]) < float(_cfg().get("upkeep_miss", 0.35)):
				w.event("pact_due", g.home, "someone in %s has gone missing" % g.home, { "group": gid, "salience": 0.5 })
	if w.day() % 7 != 5:
		return
	for gid: String in groups:
		var g: Dictionary = groups[gid]
		if g.state != "active" or s.pacts.has(gid) or not _cultish(g):
			continue
		if _roll(["pact", gid, w.day()]) >= float(_cfg().get("pact_chance", 0.08)):
			continue
		var mg := w.module("magic") as LifeMagic
		var kind := ""
		if mg != null:
			kind = str(w.s.magic.auras.get(g.home, {}).get("kind", ""))
		if kind == "":
			kind = ["infernal", "fey", "arcane", "infernal"][int(_roll(["kind", gid]) * 4.0) % 4]
		s.pacts[gid] = { "patron": kind, "since": w.day(), "rank": 0, "last_due": w.day(), "broken": false }
		w.event("pact_made", g.home, "%s makes a pact with %s" % [g.name, PATRONS[kind]], { "group": gid, "vis": ["gm"], "salience": 0.6 })


func _rank_up(gid: String, g: Dictionary, p: Dictionary) -> void:
	var rank := int(p.rank)
	var vis := ["gm"]
	var text := ""
	match rank:
		1:
			text = "%s grows bolder: its patron's favour is on it" % g.name
		2:
			text = "the patron's mark settles on %s" % g.home
		3:
			text = "strange lights are seen over %s at night" % g.home
			vis = []
		4:
			text = "the patron calls in its due from %s" % g.name
	var mg := w.module("magic") as LifeMagic
	if mg != null and rank >= 2:
		var a: Dictionary = w.s.magic.auras.get_or_add(g.home, { "kind": p.patron, "level": 1, "surges": 0, "last": -1 })
		a.kind = p.patron
		a.level = clampi(maxi(int(a.level), rank - 1), 1, 5)
	var extra := { "group": gid, "salience": 0.5 + 0.08 * rank }
	if not vis.is_empty():
		extra.vis = vis
	w.event("pact_rank", g.home, text, extra)


func _break(gid: String, why: String) -> void:
	var p: Dictionary = s.pacts[gid]
	p.broken = true
	var g: Dictionary = w.s.get("causes", {}).get("groups", {}).get(gid, {})
	var home := str(g.get("home", ""))
	w.event("pact_broken", home, "the pact of %s is broken (%s): its patron is angry" % [str(g.get("name", gid)), why], { "group": gid, "vis": ["gm"], "salience": 0.6 })
	if home != "" and w.module("magic") != null and w.s.magic.auras.has(home) and str(p.patron) != "holy":
		w.s.magic.auras[home].kind = "infernal"


## For the GM: every pact, its patron, rank and when the next rank comes.
func view() -> Array:
	var out := []
	for gid: String in s.pacts:
		var p: Dictionary = s.pacts[gid]
		var g: Dictionary = w.s.get("causes", {}).get("groups", {}).get(gid, {})
		var next := -1
		if int(p.rank) < 4:
			next = int(p.since) + int(_ranks()[int(p.rank)])
		out.append({ "group": gid, "group_name": str(g.get("name", gid)), "home": str(g.get("home", "")), "patron": p.patron, "patron_name": PATRONS[p.patron],
			"rank": int(p.rank), "since": int(p.since), "next_rank_day": next, "broken": p.get("broken", false) })
	return out
