class_name LifeMagic
extends LifeModule
## Magic as a force in the world (the kit's "magic" feature, moved by the Magic feel slider; research report "Auto Life
## for the Game Master": Ars Magica's place auras, Dwarf Fortress's magic tied to the world). Ideas only; every table
## here is the kit's own (the 5e SRD has no wild magic table to borrow).
##
##   auras     some places hold old power: wild places, dungeons, relic sites. Each has a kind (arcane, fey, holy,
##             infernal) and a level 1..5. How many places, and how strong, follows the Magic slider when the world
##             starts (at 0.2 almost none; at 2 about one place in eight). A relic attuned by a light side makes its
##             place holy; a corrupted one, infernal.
##   surges    once a week each aura may stir (level x 3% x Magic): something strange happens there, from the kit's own
##             table, and everyone near can hear of it. Places that stir often grow stronger (every 90 days, +1 for 3
##             or more surges, up to 5 x Magic, at most 7).
##   at the table  GET magic?place: the aura there and the misfire chance for a spell cast there (level x 5% x Magic,
##             as "a d20 of N or less"), with a roll on the kit's misfire table when asked.
## data "magic": {} (on; at Magic 1 a few weak auras), or { auras: [ { place, kind, level } ] } to set them by hand.
## State s.magic: { auras: { place: { kind, level, surges, last } }, next_grow }

const KINDS := ["arcane", "fey", "holy", "infernal"]
const SURGES := {
	"arcane": ["lights dance over %s all night", "every lamp in %s burns blue for a day", "the stones around %s hum when touched",
		"a rain of tiny glass beads falls on %s", "for an hour, everyone in %s hears the same whispered word"],
	"fey": ["the paths around %s lead back where they began", "flowers bloom out of season at %s", "a child near %s comes home a day older than when they left",
		"music with no players is heard near %s", "the animals near %s stop to listen to something no one else hears"],
	"holy": ["the wells of %s run sweet and clear", "the sick who sleep at %s wake a little better", "a bell no one rang sounds over %s",
		"a light like dawn shows at %s at midnight", "an old oath sworn at %s is remembered by everyone at once"],
	"infernal": ["the milk sours all over %s", "shadows at %s fall the wrong way", "a smell of brimstone hangs over %s",
		"people at %s dream of a door with no handle", "a crow speaks a name at %s, and the one named falls ill"],
}
const MISFIRES := ["the spell works, and something else happens too: roll again on this table for a side effect",
	"the spell goes off a turn late", "the spell hits the nearest other creature instead", "the caster glows faintly for a day",
	"the spell's area or reach doubles", "the spell fizzles, but the slot is not used", "the caster's voice becomes a whisper for an hour",
	"colors drain from everything within 30 feet for a minute", "a harmless spirit of the place appears and follows the caster for a day",
	"the caster forgets one minor fact until they rest", "the spell works at full strength, and the aura here weakens by one",
	"the spell works, and the aura here grows by one"]

var _rng := LifeRng.new()


func _cfg() -> Dictionary:
	var d = data.get("magic", {})
	return d if d is Dictionary else {}


func _roll(parts: Array) -> float:
	_rng.seed = LifeKitDice.key([int(data.get("seed", 1)), "magic"] + parts)
	return _rng.randf()


func magic() -> float:
	return w.knob("magic") if w.module("macros") != null else 1.0


func setup() -> void:
	s.magic = { "auras": {}, "next_grow": 90 }
	var given = _cfg().get("auras", null)
	if given is Array:
		for a in given:
			if a is Dictionary and w.map.places.has(str(a.get("place", ""))):
				s.magic.auras[str(a.place)] = { "kind": str(a.get("kind", "arcane")) if str(a.get("kind", "")) in KINDS else "arcane",
					"level": clampi(int(a.get("level", 1)), 1, 7), "surges": 0, "last": -1 }
		return
	_place_auras(magic())
	# Relics set the tone of their place.
	for id: String in w.s.get("relics", {}):
		_relic_tone(id)


## The world's own auras for a Magic level: a wild place holds one when its roll (the kit's dice, the same for the
## place every time) is under 0.08 x Magic. Moving the slider later adds the places now under it and lets the ones now
## over it fade (only auras the world placed itself: never ones set by hand, by relics or by a patron).
func _place_auras(m: float) -> void:
	var share := 0.08 * m
	for place: String in w.map.places:
		var k := w.map.kind_of(place)
		var wild := k in ["wild", "ruin", "site", "dungeon", "lair", "fort", "shrine", "tower", "cave", "relic"] or str(place).begins_with("relic_")
		if not wild:
			continue
		var has: bool = s.magic.auras.has(place)
		if _roll(["aura", place]) >= share:
			if has and s.magic.auras[place].get("natural", false):
				s.magic.auras.erase(place)
			continue
		if has:
			continue
		var level := 1 + int(_roll(["level", place]) * 3.0 * minf(m, 1.5))
		var kind: String = KINDS[int(_roll(["kind", place]) * 4.0) % 4]
		s.magic.auras[place] = { "kind": kind, "level": clampi(level, 1, 5), "surges": 0, "last": -1, "natural": true }
	s.magic.placed_at = m


## The Magic slider moved since the auras were placed: place them again for the new level.
func _rescale() -> void:
	if _cfg().get("auras", null) is Array:
		return
	var m := magic()
	if not is_equal_approx(float(s.magic.get("placed_at", 1.0)), m):
		_place_auras(m)


func loaded() -> void:
	if not s.has("magic"):
		setup()


func _relic_tone(id: String) -> void:
	var r: Dictionary = w.s.relics[id]
	var place := w.relics.place_of(id)
	if place == "" or not r.state in ["attuned", "corrupted", "poisoned"]:
		return
	var holy: bool = r.state == "attuned" and w.relics.side_of(str(r.get("holder", ""))) == "light"
	var a: Dictionary = s.magic.auras.get_or_add(place, { "kind": "", "level": 2, "surges": 0, "last": -1 })
	a.kind = "holy" if holy else "infernal"
	a.level = maxi(int(a.level), 2)


func daily() -> void:
	_rescale()
	if w.day() % 7 != 3:
		return
	var m := magic()
	for id: String in w.s.get("relics", {}):
		_relic_tone(id)
	for place: String in s.magic.auras:
		var a: Dictionary = s.magic.auras[place]
		if _roll(["surge", place, w.day()]) < float(a.level) * 0.03 * m:
			var lines: Array = SURGES.get(a.kind, SURGES.arcane)
			var text: String = lines[int(_roll(["line", place, w.day()]) * lines.size()) % lines.size()] % place
			a.surges = int(a.surges) + 1
			a.last = w.day()
			w.event("magic_surge", place, text, { "aura": a.kind, "level": a.level, "salience": clampf(0.2 + 0.1 * float(a.level), 0.2, 0.8) })
	if w.day() >= int(s.magic.next_grow):
		s.magic.next_grow = w.day() + 90
		var cap := mini(7, maxi(1, roundi(5.0 * m)))
		for place: String in s.magic.auras:
			var a: Dictionary = s.magic.auras[place]
			if int(a.surges) >= 3 and int(a.level) < cap:
				a.level = int(a.level) + 1
				w.event("aura_grows", place, "the old power at %s grows stronger" % place, { "aura": a.kind, "level": a.level, "vis": ["gm"], "salience": 0.5 })
			a.surges = 0


## The aura at a place (or near it, within half a day), and what it means for a spell cast there.
func at(place: String) -> Dictionary:
	_rescale()
	var a: Dictionary = s.magic.auras.get(place, {})
	var where := place
	if a.is_empty():
		for n: Dictionary in w.map.within(place, 0.5):
			if s.magic.auras.has(n.id) and (a.is_empty() or int(s.magic.auras[n.id].level) > int(a.level)):
				a = s.magic.auras[n.id]
				where = n.id
	if a.is_empty():
		return { "place": place, "aura": "", "level": 0, "misfire": 0.0, "d20": 0 }
	var near := where != place
	var level := int(a.level) - (1 if near else 0)
	var chance := clampf(float(level) * 0.05 * magic(), 0.0, 0.95)
	return { "place": place, "from": where, "aura": a.kind, "level": level, "misfire": snappedf(chance, 0.01), "d20": roundi(chance * 20.0) }


## A roll on the misfire table (the kit's own), with the kit's dice so it is the same for the same day and caster.
func misfire(place: String, who := "") -> Dictionary:
	var info := at(place)
	var r := _roll(["misfire", place, who, w.day(), w.hour])
	var hit := r < float(info.misfire)
	var out := info.duplicate()
	out.misfired = hit
	if hit:
		out.effect = MISFIRES[int(_roll(["effect", place, who, w.day(), w.hour]) * MISFIRES.size()) % MISFIRES.size()]
	return out


func view() -> Array:
	_rescale()
	var out := []
	for place: String in s.magic.auras:
		var a: Dictionary = s.magic.auras[place]
		out.append({ "place": place, "aura": a.kind, "level": int(a.level), "surges": int(a.surges), "last": int(a.last) })
	out.sort_custom(func(x, y): return int(x.level) > int(y.level))
	return out
