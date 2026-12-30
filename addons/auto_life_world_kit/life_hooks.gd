class_name LifeHooks
extends RefCounted
## Ready hooks for the GM, read from what the engine already keeps (research report "Auto Life for the Game Master",
## rec. 2; Dwarf Fortress artifact claims, CK3 relics and claimants). Nothing here changes the world: it only looks.
##
##   relic      a relic that sides want and don't hold (two or more of them, or one and someone holds it): a race,
##              a theft, or a siege the party can join on any side
##   lost       a notable item lying where its owner fell: anyone who goes there can pick it up
##   plunder    a notable item a side took from a beaten owner: the owner's kin (or the owner) want it back
##   claimant   a living person whose blood gives them a claim on a realm or town that someone else holds
##   aura       a place where the old power runs strong (LifeMagic, level 3 and up)
##
## Texts keep ids; the sidecar turns them into names. Each hook: { kind, id, title, text, place, who [ids], stakes }.
## Town history (what locals say): the town's lore from data, every change of hands, and the big events there.

const MAX_CLAIMANTS := 6


static func hooks(w: LifeWorld) -> Array:
	var out := []
	out.append_array(_relics(w))
	out.append_array(_items(w))
	out.append_array(_claimants(w))
	out.append_array(_auras(w))
	return out


## Places where the old power runs strong (level 3 and up): somewhere to send the curious, the greedy and the mad.
static func _auras(w: LifeWorld) -> Array:
	var out := []
	var mg := w.module("magic")
	if mg == null:
		return out
	for a: Dictionary in mg.view():
		if int(a.level) < 3:
			continue
		var feel: String = { "arcane": "hums with raw magic", "fey": "is thin to the fey realm", "holy": "is hallowed", "infernal": "is cursed" }.get(a.aura, "hums with power")
		out.append({ "kind": "aura", "id": "aura:" + str(a.place), "title": str(a.place), "text": "%s %s (aura %d)%s" % [a.place, feel, a.level, ", and it stirred lately" if int(a.last) >= w.day() - 30 and int(a.last) >= 0 else ""],
			"place": str(a.place), "who": [], "stakes": "spells there misfire more often; what draws power there may want it" })
	return out


static func _seekers(w: LifeWorld) -> Array:
	var out := []
	for f: String in w.data.get("factions", {}):
		if w.data.factions[f] is Dictionary and w.data.factions[f].has("seeks_relics") and w.faction_alive(f):
			out.append(f)
	return out


static func _relics(w: LifeWorld) -> Array:
	var out := []
	var seekers := _seekers(w)
	for id: String in w.s.get("relics", {}):
		var r: Dictionary = w.s.relics[id]
		if r.state in ["destroyed", "hidden"]:
			continue
		var holder := str(r.get("holder", ""))
		var want := seekers.filter(func(f): return f != holder and w.relics.known_to(f).has(id))
		if want.size() < 2 and (want.is_empty() or holder == ""):
			continue
		var place := w.relics.place_of(id)
		# A relic's place is often a site of its own name: then say the region it is in.
		var where := " at " + place if place != id else (" in " + w.map.region_of(place).capitalize() if w.map.region_of(place) != "" else "")
		var how := { "known": "is talked about", "found": "has been found", "attuned": "is attuned", "corrupted": "is corrupted",
			"poisoned": "has turned bad" }.get(r.state, "is " + str(r.state))
		var text := ""
		if holder != "":
			text = "%s holds %s%s (it %s), and %s want it" % [holder, id, where, how, " and ".join(want)]
		else:
			text = "%s %s%s, and %s race for it" % [id, how, where, " and ".join(want)]
		out.append({ "kind": "relic", "id": "relic:" + id, "title": id, "text": text, "place": place, "who": ([holder] if holder != "" else []) + want,
			"stakes": "whoever holds it: %s" % ("guarded, ward %d" % int(r.get("ward", 0)) if holder != "" else "no one yet") })
	return out


static func item_name(w: LifeWorld, it: Dictionary) -> String:
	var n := str(it.get("name", ""))
	if n == "" or n.begins_with("PLACEHOLDER"):
		return "the %s of %s" % [str(it.kind).replace("_", " "), str(it.get("made_at", "?"))]
	return n


static func _items(w: LifeWorld) -> Array:
	var out := []
	for id: String in w.s.get("items", {}):
		var it: Dictionary = w.s.items[id]
		var owner := str(it.get("owner", ""))
		var last_holder := ""
		for h in it.get("history", []):
			var line := str(h)
			var at := line.find(": held by ")
			if at >= 0:
				last_holder = line.substr(at + 10)
		var name := item_name(w, it)
		if owner == "":
			out.append({ "kind": "lost", "id": "item:" + id, "title": name, "text": "%s lies where %s fell, at %s" % [name, last_holder if last_holder != "" else "its owner", it.place],
				"place": str(it.place), "who": [], "stakes": "a %s%s for whoever finds it" % [str(it.kind).replace("_", " "), " (magic)" if it.get("magic", false) else ""] })
		elif w.s.factions.has(owner):
			out.append({ "kind": "plunder", "id": "item:" + id, "title": name, "text": "%s took %s%s; it is kept at %s" % [owner, name, " from " + last_holder if last_holder != "" else "", it.place],
				"place": str(it.place), "who": [owner], "stakes": "the beaten owner's kin want it back" })
	return out


static func _claimants(w: LifeWorld) -> Array:
	if w.lineage == null or not w.lineage.on():
		return []
	var found := []
	for a: Dictionary in w.s.agents.values():
		if a.get("state", "") in ["dead", "faded"] or a.get("role", "") == "child":
			continue
		for c: Dictionary in w.lineage.claims(a.id):
			if int(c.gens) == 0:
				continue
			var of := str(c.of)
			var holder := ""
			if w.s.factions.has(of):
				holder = w.agents.lord_of(of)
			elif w.s.get("settlements", {}).has(of):
				holder = w.place_owner(of)
			if holder == "" or holder == a.id or str(a.get("faction", "")) == of:
				continue
			found.append({ "a": a, "c": c, "holder": holder })
			break
	found.sort_custom(func(x, y): return int(x.c.value) > int(y.c.value) or (int(x.c.value) == int(y.c.value) and float(x.a.get("fame", 0)) > float(y.a.get("fame", 0))))
	var out := []
	for f in found.slice(0, MAX_CLAIMANTS):
		var a: Dictionary = f.a
		var c: Dictionary = f.c
		var forebear := str(w.lineage.person(str(c.by)).get("name", c.by)).replace("PLACEHOLDER ", "")
		var through := "" if str(c.by) == a.id else " through %s, %d generation%s back" % [forebear, int(c.gens), "" if int(c.gens) == 1 else "s"]
		out.append({ "kind": "claimant", "id": "claim:%s:%s" % [a.id, c.of], "title": a.id, "text": "%s has a %s's claim on %s%s; %s holds it now" % [a.id, c.rank, c.of, through, f.holder],
			"place": str(a.get("at", "")), "who": [a.id, f.holder], "stakes": "backers could put them on the seat" })
	return out


## What locals say about a town: lore lines, changes of hands, and the big events there (oldest first).
static func history(w: LifeWorld, place: String, limit := 20) -> Dictionary:
	var lore := []
	for line in w.data.get("settlements", {}).get(place, {}).get("history", []):
		lore.append(str(line))
	var owners := []
	for o: Array in w.s.get("settlements", {}).get(place, {}).get("owners", []):
		owners.append({ "date": str(o[0]), "to": str(o[1]), "from": str(o[2]), "how": str(o[3]) })
	var big := []
	for c: Dictionary in w.s.get("chronicle", []):
		if str(c.get("place", "")) == place:
			big.append({ "date": c.date, "day": c.day, "text": str(c.text) })
	var items := []
	for id: String in w.s.get("items", {}):
		var it: Dictionary = w.s.items[id]
		if str(it.get("made_at", "")) == place:
			items.append(item_name(w, it))
	return { "place": place, "owner": w.place_owner(place), "lore": lore, "changes_of_hands": owners,
		"big_events": big.slice(maxi(0, big.size() - limit)), "made_here": items }
