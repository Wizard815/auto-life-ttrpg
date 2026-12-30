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
##   heat      (Blades in the Dark's heat and wanted level; Kenshi's bounties that run out) a deed marked "crime" breaks
##             a side's law: heat 1 / 2 / 4 by size. Each 9 heat is one Wanted level (0..4) and heat starts again.
##             Heat cools 1 a week with no new crime; a Wanted level drops after 60 days with none.
##   wanted    once a week a side with the party Wanted answers, at most every 14 days: 1 notices on its town gates (an
##             event anyone there sees), 2 a bounty (GM), 3 a squad hunts the party (GM), 4 orders to take them on sight
##             (GM). The GM decides what reaches the table.
##   renown    (Mount & Blade: Bannerlord's clan renown) one score for the party across the world: 2 / 8 / 25 per deed
##             by size, good or bad (infamy is fame too). Tiers at 50, 150, 350 and 900: unknown, known in the towns
##             they've been, known in the region, famous, legendary (the GM may let a legendary party found a realm).
##             It fades 2% a month. A new tier is news for the GM.
##   folk      (Kingdom Come: Deliverance's per-town standing) a deed done in a town ("where") also moves how that town's
##             commoners, soldiers or merchants (deed "folk"; commoners when not given) see the party, -10..10, and a
##             crime there sets its soldiers against them. Merchants' standing moves the town's prices for the party,
##             1% a point. Fades a point a month.
##   rivals    once the party is known in the region (renown tier 2), the world's most famous living adventurer or
##             sellsword who isn't a lord takes them for rivals (GM news). The jobs that rival takes and finishes show on
##             the GM's standing view; players hear the rival's name.
##   followers living people who think well of the party (an opinion of 30 or more) and hold no seat: they might
##             join if asked (GM view).
## The engine's own reputation (s.reputation, which contracts add to) gets every change too.
## data "standing": {} (on), or { parties: ["main"], rules: { hunt_chance, offer_chance, fade_every } }
## State s.standing: { <party>: { <side>: { points, log [ { day, delta, why, size, good, from } ] } }, answered: { key: day },
##   heat: { "<party>|<side>": { heat, wanted, last_crime, answered } } }

const BANDS := [[30, "revered"], [15, "admired"], [5, "liked"], [-4, "ignored"], [-14, "disliked"], [-29, "hated"], [-50, "hunted"]]
const SIZE := { "minor": 1, "major": 2, "huge": 5 }
const CAP := { "minor": 14, "major": 29, "huge": 50 }
const RENOWN := { "minor": 2, "major": 8, "huge": 25 }
const TIERS := [[900, "legendary"], [350, "famous"], [150, "known in the region"], [50, "known where they've been"], [0, "unknown"]]
const FOLK := ["commoners", "soldiers", "merchants"]
const HEAT := { "minor": 1, "major": 2, "huge": 4 }
const WANTED := ["not wanted", "on notice", "bountied", "hunted by squads", "taken on sight"]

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
	if w.factions.kind(side) == "free":
		return 0  # the unaffiliated folk are no side to stand well or badly with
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
	_add_renown(party, size)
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


## A crime against a side's law (a deed marked crime): heat, and Wanted levels each 9. Returns { heat, wanted, up }.
func crime(party: String, side: String, size: String, why: String) -> Dictionary:
	if side == "" or w.factions.kind(side) == "free":
		return {}
	var hs: Dictionary = s.standing.get_or_add("heat", {})
	var h: Dictionary = hs.get_or_add("%s|%s" % [party, side], { "heat": 0, "wanted": 0, "last_crime": w.day(), "answered": -999 })
	h.heat = int(h.heat) + int(HEAT.get(size, 1))
	h.last_crime = w.day()
	var up := 0
	while int(h.heat) >= 9 and int(h.wanted) < 4:
		h.heat = int(h.heat) - 9
		h.wanted = int(h.wanted) + 1
		up += 1
	if int(h.wanted) >= 4:
		h.heat = mini(int(h.heat), 8)
	if up > 0:
		w.event("party_wanted", "", "%s now has the party %s (%s)" % [side, WANTED[int(h.wanted)], why if why != "" else "their crimes"],
			{ "faction": side, "party": party, "vis": ["gm"], "salience": 0.65 })
	return { "heat": int(h.heat), "wanted": int(h.wanted), "up": up }


func heat_of(party: String, side: String) -> Dictionary:
	var h: Dictionary = s.standing.get("heat", {}).get("%s|%s" % [party, side], {})
	var hunter := str(h.get("hunter", ""))
	return { "heat": int(h.get("heat", 0)), "wanted": int(h.get("wanted", 0)), "label": WANTED[int(h.get("wanted", 0))],
		"hunter": hunter if int(h.get("wanted", 0)) >= 2 and w.agents.alive(hunter) else "" }


func _cool() -> void:
	var hs: Dictionary = s.standing.get("heat", {})
	for key: String in hs:
		var h: Dictionary = hs[key]
		var quiet := w.day() - int(h.last_crime)
		if quiet > 0 and quiet % 7 == 0 and int(h.heat) > 0:
			h.heat = int(h.heat) - 1
		if quiet > 0 and quiet % 60 == 0 and int(h.wanted) > 0:
			h.wanted = int(h.wanted) - 1
			var ps := key.split("|")
			w.event("party_wanted", "", "%s's hunt for the party cools: %s" % [ps[1], WANTED[int(h.wanted)]], { "faction": ps[1], "party": ps[0], "vis": ["gm"], "salience": 0.4 })


func _answer_wanted() -> void:
	var hs: Dictionary = s.standing.get("heat", {})
	for key: String in hs:
		var h: Dictionary = hs[key]
		var lv := int(h.wanted)
		var ps := key.split("|")
		if lv == 0 or not w.faction_alive(ps[1]) or w.day() - int(h.answered) < 14:
			continue
		h.answered = w.day()
		var towns: Array = w.factions.settlements_of(ps[1])
		var town := str(towns[0]) if not towns.is_empty() else ""
		# From Wanted 2 the hunt has a face: a named fighter of that side (or a sell-sword it pays) takes the bounty.
		var hunter := _hunter(h, ps[1]) if lv >= 2 else ""
		var by := " %s takes it up" % hunter if hunter != "" else ""
		var t: Array = [
			["wanted_notice", "notices at the gates of %s's towns ask after the party" % ps[1], ["all"]],
			["wanted_bounty", "%s posts a bounty on the party;%s" % [ps[1], by] if by != "" else "%s posts a bounty on the party" % ps[1], ["gm"]],
			["wanted_squad", "%s sends a squad to hunt the party down%s" % [ps[1], ", led by %s" % hunter if hunter != "" else ""], ["gm"]],
			["wanted_orders", "%s's soldiers have orders to take the party on sight" % ps[1], ["gm"]],
		][lv - 1]
		w.event(t[0], town, t[1], { "faction": ps[1], "party": ps[0], "vis": t[2], "salience": 0.5 + 0.1 * lv, "agent": hunter })


const HUNTER_ROLES := ["captain", "knight", "soldier", "guard", "mercenary", "adventurer"]


## The one hunting the party for a side: kept while alive, else the side's best fighter (its own first, then a
## sell-sword anywhere). "" when no one fits.
func _hunter(h: Dictionary, side: String) -> String:
	if w.agents.alive(str(h.get("hunter", ""))):
		return str(h.hunter)
	var best := ""
	var top := -INF
	for id: String in w.s.agents:
		var a: Dictionary = w.s.agents[id]
		var role := str(a.get("role", ""))
		if not w.agents.alive(id) or not role in HUNTER_ROLES or str(a.get("name", "")) == "":
			continue
		var own := str(a.get("faction", "")) == side
		if not own and not role in ["mercenary", "adventurer"]:
			continue
		var score := (10.0 if own else 0.0) + float(a.get("fame", 0.0)) + float(a.get("power", 0.0)) * 0.1
		if score > top:
			top = score
			best = id
	h.hunter = best
	return best


func renown(party: String) -> Dictionary:
	var p := float(s.standing.get("renown", {}).get(party, 0.0))
	var tier := 0
	for i in TIERS.size():
		if p >= TIERS[i][0]:
			tier = TIERS.size() - 1 - i
			break
	var next := -1 if tier == 4 else int(TIERS[TIERS.size() - 2 - tier][0])
	return { "points": roundi(p), "tier": tier, "label": TIERS[TIERS.size() - 1 - tier][1], "next": next }


func _add_renown(party: String, size: String) -> void:
	var before: int = renown(party).tier
	var rn: Dictionary = s.standing.get_or_add("renown", {})
	rn[party] = float(rn.get(party, 0.0)) + float(RENOWN.get(size, 0))
	var now := renown(party)
	if int(now.tier) >= 2:
		_pick_rival(party)
	if int(now.tier) > before:
		w.event("party_renown", "", "the party is now %s" % now.label, { "party": party, "vis": ["gm"], "salience": 0.5 + 0.05 * int(now.tier) })


## A deed in a town moves how its folk see the party. Returns { folk: points } for what moved.
func folk_deed(party: String, town: String, folk: Array, size: String, good: bool, crime: bool) -> Dictionary:
	if not w.s.get("settlements", {}).has(town):
		return {}
	var ts: Dictionary = s.standing.get_or_add("towns", {})
	var t: Dictionary = ts.get_or_add("%s|%s" % [party, town], { "commoners": 0, "soldiers": 0, "merchants": 0 })
	var n: int = int(SIZE.get(size, 1)) * (1 if good else -1)
	var who := folk.filter(func(f): return f in FOLK)
	if who.is_empty():
		who = ["commoners"]
	var out := {}
	for f: String in who:
		t[f] = clampi(int(t[f]) + n, -10, 10)
		out[f] = int(t[f])
	if crime:
		t.soldiers = clampi(int(t.soldiers) - int(SIZE.get(size, 1)), -10, 10)
		out.soldiers = int(t.soldiers)
	return out


static func mood(points: int) -> String:
	return "warm" if points >= 5 else "friendly" if points >= 2 else "hostile" if points <= -5 else "wary" if points <= -2 else "neutral"


func folk_of(party: String, town: String) -> Dictionary:
	var t: Dictionary = s.standing.get("towns", {}).get("%s|%s" % [party, town], {})
	var out := {}
	for f: String in FOLK:
		out[f] = { "points": int(t.get(f, 0)), "mood": mood(int(t.get(f, 0))) }
	return out


## The town's prices for the party, in percent: merchants who like the party sell for less.
func price_pct(party: String, town: String) -> int:
	return -int(s.standing.get("towns", {}).get("%s|%s" % [party, town], {}).get("merchants", 0))


func towns_view(party: String) -> Array:
	var out := []
	for key: String in s.standing.get("towns", {}):
		var ps := key.split("|")
		if ps[0] == party:
			out.append({ "town": ps[1], "folk": folk_of(party, ps[1]), "price_pct": price_pct(party, ps[1]) })
	return out


## The party's rival: chosen once the party is known in the region.
func _pick_rival(party: String) -> void:
	var rv: Dictionary = s.standing.get_or_add("rivals", {})
	if rv.has(party) and w.agents.alive(str(rv[party])):
		return
	var best := ""
	var top := -1.0
	for id: String in w.s.agents:
		var a: Dictionary = w.s.agents[id]
		if not w.agents.alive(id) or not str(a.get("role", "")) in ["adventurer", "mercenary"] or str(a.get("name", "")) == "":
			continue
		var f := float(a.get("fame", 0.0)) + float(a.get("renown", 0.0))
		if f > top:
			top = f
			best = id
	if best == "":
		return
	rv[party] = best
	w.event("party_rival", str(w.agents.agent(best).get("at", "")), "%s starts to see the party as rivals" % best, { "party": party, "agent": best, "vis": ["gm"], "salience": 0.55 })


func rival_of(party: String) -> Dictionary:
	var id := str(s.standing.get("rivals", {}).get(party, ""))
	if id == "" or not w.agents.alive(id):
		return {}
	var jobs := []
	for i in range(w.s.events.size() - 1, -1, -1):
		var e: Dictionary = w.s.events[i]
		if str(e.kind) in ["contract_taken", "contract_done"] and str(e.get("actor", "")) == id:
			jobs.append({ "day": int(e.day), "text": str(e.text) })
			if jobs.size() >= 5:
				break
	return { "agent": id, "at": str(w.agents.agent(id).get("at", "")), "jobs": jobs }


func followers(party: String) -> Array:
	var out := []
	for id: String in w.s.agents:
		if not w.agents.alive(id) or str(w.s.agents[id].get("role", "")) == "lord" or str(w.s.agents[id].get("name", "")) == "":
			continue
		var o := w.agents.opinion(id, "party:" + party)
		if o >= 30.0:
			out.append({ "agent": id, "opinion": roundi(o), "role": str(w.s.agents[id].get("role", "")), "at": str(w.s.agents[id].get("at", "")) })
	out.sort_custom(func(a, b): return int(a.opinion) > int(b.opinion))
	return out.slice(0, 10)


func _parties() -> Array:
	var d = data.get("standing", {})
	var out: Array = d.get("parties", []) if d is Dictionary and d.get("parties") is Array else []
	for k: String in s.standing:
		if not k in ["answered", "heat", "renown", "towns", "rivals"] and not out.has(k):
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
	_cool()
	if w.day() % 30 == 29:
		for party: String in s.standing.get("renown", {}):
			s.standing.renown[party] = float(s.standing.renown[party]) * 0.98
		for key: String in s.standing.get("towns", {}):
			var t: Dictionary = s.standing.towns[key]
			for f: String in FOLK:
				t[f] = int(t[f]) - signi(int(t[f]))
	if w.day() % 7 != 6:
		return
	_answer_wanted()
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
		if w.factions.kind(side) == "free":
			continue
		var r: Dictionary = s.standing[party][side]
		out.append({ "side": side, "points": int(r.points), "band": band(int(r.points)), "log": r.log.slice(maxi(0, r.log.size() - 10)) }.merged(heat_of(party, side)))
	for key: String in s.standing.get("heat", {}):
		var ps := key.split("|")
		if ps[0] == party and not s.standing.get(party, {}).has(ps[1]):
			out.append({ "side": ps[1], "points": 0, "band": band(0), "log": [] }.merged(heat_of(party, ps[1])))
	out.sort_custom(func(a, b): return absi(a.points) > absi(b.points))
	return out
