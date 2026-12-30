class_name LifeStanding
extends LifeModule
## The party's standing with each side (the kit's "standing" feature; research report "Auto Life for the Game Master",
## rec. 4). Pathfinder 2e's reputation bands for the scale, Blades in the Dark's "ripple" to a side's friends and foes,
## Starsector's caps (small deeds only go so far), and the world answering at the ends of the scale:
##
##   points    -50..50 per party per side, in bands: hunted (-30 and below), hated (-15), disliked (-5), ignored,
##             liked (5), admired (15), revered (30 and up)
##   deeds     what the party did at the table: { side (or a person or town: their side), size minor | major | huge,
##             good (true: for the side; false: against it), why }. A minor deed is 1 point, major 2, huge 5 (x3 to
##             reach the scale's ends in a campaign); a minor deed never moves standing past liked or disliked, a major
##             one past admired or hated. Each deed is logged with the day and why, so every change has its reason.
##   people    a deed for or against a person: they remember it (an opinion of "party:<id>", 10 points a step, for a
##             year), and it counts for their side unless they belong to none (kind "free")
##   ripple    a deed against a side pleases its enemies at war with it (half, rounded down); a deed for it does the
##             reverse. Allies are not guessed at.
##   fading    every 30 days, standing inside liked..disliked drifts one point back to ignored (strong feelings stay)
##   answers   once a week the sim rolls the kit's own dice for each side that hates or hunts the party: hunters set out
##             (an event the GM sees, a hook) or a price goes on the party's heads; a side that admires or reveres
##             the party may send an offer. Both through events only: the GM decides what reaches the table.
## The engine's own reputation (s.reputation, which contracts add to) gets every change too.
## data "standing": {} (on), or { parties: ["main"], rules: { hunt_chance, offer_chance, fade_every } }
## State s.standing: { <party>: { <side>: { points, log [ { day, delta, why, size, good, from } ] } }, answered: { key: day } }

const BANDS := [[30, "revered"], [15, "admired"], [5, "liked"], [-4, "ignored"], [-14, "disliked"], [-29, "hated"], [-50, "hunted"]]
const SIZE := { "minor": 1, "major": 2, "huge": 5 }
const CAP := { "minor": 14, "major": 29, "huge": 50 }

var _rng := LifeRng.new()


func _rules() -> Dictionary:
	var d = data.get("standing", {})
	return d.get("rules", {}) if d is Dictionary and d.get("rules") is Dictionary else {}


func setup() -> void:
	s.standing = { "answered": {} }


func loaded() -> void:
	if not s.has("standing"):
		setup()


static func band(points: int) -> String:
	for b in BANDS:
		if points >= int(b[0]):
			return str(b[1])
	return "hunted"


func points(party: String, side: String) -> int:
	return int(s.standing.get(party, {}).get(side, {}).get("points", 0))


func _side_of(target: String) -> String:
	if w.s.factions.has(target):
		return target
	var a := w.agents.agent(target)
	if not a.is_empty():
		return str(a.get("faction", ""))
	if w.s.get("settlements", {}).has(target):
		return w.place_owner(target)
	return ""


func _move(party: String, side: String, delta: int, cap: int, why: String, size: String, good: bool, from := "") -> int:
	var p: Dictionary = s.standing.get_or_add(party, {})
	var r: Dictionary = p.get_or_add(side, { "points": 0, "log": [] })
	var was := int(r.points)
	var now := was + delta
	# A deed only goes so far: past its cap it moves nothing (but never pulls back what bigger deeds won).
	if delta > 0:
		now = maxi(was, mini(now, cap))
	elif delta < 0:
		now = mini(was, maxi(now, -cap))
	now = clampi(now, -50, 50)
	if now == was:
		return 0
	r.points = now
	r.log.append({ "day": w.day(), "delta": now - was, "why": why, "size": size, "good": good, "from": from })
	while r.log.size() > 40:
		r.log.pop_front()
	w.add_reputation(party, side, float(now - was))
	if band(was) != band(now):
		w.event("standing", "", "%s now %s the party" % [side, { "revered": "reveres", "admired": "admires", "liked": "likes", "ignored": "pays no mind to", "disliked": "dislikes", "hated": "hates", "hunted": "hunts" }[band(now)]],
			{ "faction": side, "party": party, "vis": ["gm"], "salience": 0.6 })
	return now - was


## A deed of the party's: { side or target, size, good, why }. Returns what moved: { side: delta } (ripples included).
func deed(party: String, target: String, size: String, good: bool, why: String) -> Dictionary:
	var side := _side_of(target)
	if side == "" or not SIZE.has(size):
		return {}
	var n: int = SIZE[size] * (1 if good else -1)
	var out := {}
	# A deed for or against a person: they remember it (10 opinion points a step), and their side counts it unless
	# they belong to no real side (the unaffiliated "free" folk).
	if not w.agents.agent(target).is_empty():
		w.agents.add_opinion(target, "party:" + party, float(n * 10), why if why != "" else ("the party helped me" if good else "the party wronged me"), 365)
		out[target] = n * 10
		if w.factions.kind(side) == "free":
			return out
	var d := _move(party, side, n, CAP[size], why, size, good)
	if d != 0:
		out[side] = d
	var half := int(n / 2)
	if half != 0:
		for foe: String in w.factions.enemies_of(side):
			var fd := _move(party, foe, -half, CAP[size], "the party %s %s" % ["helped" if good else "struck at", side], size, not good, side)
			if fd != 0:
				out[foe] = fd
	return out


func _parties() -> Array:
	var d = data.get("standing", {})
	var out: Array = d.get("parties", []) if d is Dictionary and d.get("parties") is Array else []
	for k: String in s.standing:
		if k != "answered" and not out.has(k):
			out.append(k)
	return out


func daily() -> void:
	var fade := int(_rules().get("fade_every", 30))
	if fade > 0 and w.day() % fade == fade - 1:
		for party: String in _parties():
			for side: String in s.standing.get(party, {}):
				var r: Dictionary = s.standing[party][side]
				var p := int(r.points)
				if p != 0 and absi(p) < 15:
					r.points = p - signi(p)
					w.add_reputation(party, side, float(-signi(p)))
	if w.day() % 7 != 6:
		return
	for party: String in _parties():
		for side: String in s.standing.get(party, {}):
			if not w.faction_alive(side):
				continue
			var b := band(points(party, side))
			var key := "%s|%s" % [party, side]
			if w.day() - int(s.standing.answered.get(key, -999)) < 28:
				continue
			_rng.seed = LifeKitDice.key([int(data.get("seed", 1)), "standing", party, side, w.day()])
			var town := ""
			var towns: Array = w.factions.settlements_of(side)
			if not towns.is_empty():
				town = towns[0]
			if b in ["hated", "hunted"] and _rng.randf() < float(_rules().get("hunt_chance", 0.5 if b == "hunted" else 0.25)):
				s.standing.answered[key] = w.day()
				var text := "%s sends hunters after the party" % side if b == "hunted" else "%s puts a price on the party's heads" % side
				w.event("party_hunted", town, text, { "faction": side, "party": party, "vis": ["gm"], "salience": 0.7 })
			elif b in ["admired", "revered"] and _rng.randf() < float(_rules().get("offer_chance", 0.3)):
				s.standing.answered[key] = w.day()
				w.event("party_offer", town, "%s would welcome the party: an offer of work, a title or a gift waits in %s" % [side, town if town != "" else "their halls"],
					{ "faction": side, "party": party, "vis": ["gm"], "salience": 0.55 })


## For the GM (or a party's own view): every side the party has a standing with, its band and the reasons.
func view(party: String) -> Array:
	var out := []
	for side: String in s.standing.get(party, {}):
		var r: Dictionary = s.standing[party][side]
		out.append({ "side": side, "points": int(r.points), "band": band(int(r.points)), "log": r.log.slice(maxi(0, r.log.size() - 10)) })
	out.sort_custom(func(a, b): return absi(a.points) > absi(b.points))
	return out
