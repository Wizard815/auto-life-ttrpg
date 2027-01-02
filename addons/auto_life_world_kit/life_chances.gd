class_name LifeChances
extends LifeModule
## Chance: the thousands of small and large things, good, bad and strange, that happen to people and towns (the kit's
## "chances" feature; owner, 2027-01-02: "random things and events ... like real life so much can happen, good and bad").
## The engine's own happenings are written one by one; these are mixed from parts:
##
##   scene    "{A} finds {x} {y}": who (people who really live in that town), and one of each part the scene lists
##   cause    why, fitting the scene and the town now (weather of the season, war, unrest, money, grief, luck, ...)
##   twist    how it ends, by the scene's tone
##
## data/chances.json holds them (packs: everyday, frontier): variety() counts what they can make, before names and
## towns, and the kit's test keeps that above 100,000. The same scene doesn't come twice to a town within half a year.
## Every one is news, remembered by who it happened to, and moves something: the town's unrest, stores and money, a
## person's money, mood, fame and health, and what two people think of each other, so the rest of the sim carries on
## from it. Nobody dies of one (deaths are the engine's), and people the GM plays are never in one.
##   How often: "per_year" a town (10), times the feel slider "events" (0 none .. 3). Good or bad: 45 / 40 / 15 of
##   good, bad and strange, moved by the slider "luck" (up: more good), unrest, war and hunger (more bad).
## data "chances": {} (everyday), or { packs: ["everyday", "frontier"], per_year: 10, scenes: [the world's own, as in
##   the file], causes: { group: [..] }, twists: { tone: [..] } }.
## State s.chances: { last: { "scene|town": day }, n }.

const FILE := "res://addons/auto_life_world_kit/data/chances.json"
const TONES := ["good", "bad", "odd"]
const AGAIN := 180

static var _file := {}
var _scenes := []
var _causes := {}
var _twists := {}


func _cfg() -> Dictionary:
	return data.get("chances", {}) if data.get("chances") is Dictionary else {}


func setup() -> void:
	s.chances = { "last": {}, "n": 0 }


func loaded() -> void:
	if not s.has("chances"):
		setup()


func _parts() -> void:
	if not _scenes.is_empty():
		return
	if _file.is_empty():
		_file = LifeWorld.load_json(FILE)
	for p: String in _cfg().get("packs", ["everyday"]):
		_scenes.append_array(_file.get("packs", {}).get(p, []))
	_scenes.append_array(_cfg().get("scenes", []))
	for k in ["causes", "twists"]:
		var into := _causes if k == "causes" else _twists
		for src: Dictionary in [_file, _cfg()]:
			for g: String in src.get(k, {}):
				into[g] = into.get(g, []) + src[k][g]


## How many different events the parts can make (before whom and where): { good, bad, odd, all }.
func variety() -> Dictionary:
	_parts()
	var out := { "good": 0, "bad": 0, "odd": 0, "all": 0 }
	for sc: Dictionary in _scenes:
		var n := 1
		for k in sc.get("parts", {}):
			n *= maxi(1, sc.parts[k].size())
		var c := 0
		for g: String in sc.get("causes", []):
			c += _causes.get(g, []).size()
		n *= maxi(1, c) * maxi(1, _twists.get(sc.tone, []).size())
		out[sc.tone] += n
		out.all += n
	return out


func _slider(id: String) -> float:
	var m := w.module("macros") as LifeMacros
	return m.value(id) if m != null else 1.0


func daily() -> void:
	var chance := float(_cfg().get("per_year", 10.0)) * _slider("events") / 365.0
	if chance <= 0.0:
		return
	for p: String in s.settlements:
		if w.factions.is_ruined(p):
			continue
		var rng := LifeKitDice.rng([int(data.get("seed", 1)), "chance", p, w.day()])
		if rng.randf() < chance:
			happen(p, rng)


## Good, bad or strange here and now.
func _tone(p: String, rng: LifeRng) -> String:
	var luck := maxf(0.05, _slider("luck"))
	var st: Dictionary = s.settlements[p]
	var good := 45.0 * luck
	var bad := 40.0 / luck * (1.0 + float(st.get("unrest", 0.0))) * (1.3 if w.factions.at_war(w.factions.owner_of(p)) else 1.0)
	var u := rng.randf() * (good + bad + 15.0)
	return "good" if u < good else "bad" if u < good + bad else "odd"


## One event in this town (the GM can ask for one). Returns the event ({} when nothing fits).
func happen(p: String, rng: LifeRng = null, tone := "") -> Dictionary:
	_parts()
	if not s.settlements.has(p):
		return {}
	if rng == null:
		s.chances.n = int(s.chances.n) + 1
		rng = LifeKitDice.rng([int(data.get("seed", 1)), "asked", p, w.day(), int(s.chances.n)])
	if not tone in TONES:
		tone = _tone(p, rng)
	var day := w.day()
	var folk := _folk(p)
	var fits := _scenes.filter(func(x):
		if x.tone != tone or day - int(s.chances.last.get("%s|%s" % [x.id, p], -9999)) < AGAIN:
			return false
		var t := JSON.stringify(x)
		return folk.size() >= (2 if "{B}" in t else 1 if "{A}" in t else 0))
	if fits.is_empty():
		return {}
	var sc: Dictionary = fits[rng.randi() % fits.size()]
	# The people: A, B and N, three different ones (N may be missing in a small place).
	var who := {}
	var left := folk.duplicate()
	for k in ["A", "B", "N"]:
		if not left.is_empty():
			who[k] = left.pop_at(rng.randi() % left.size())
	# The sentence.
	var fill := {}
	var plural := false
	for k: String in sc.get("parts", {}):
		var v := str(sc.parts[k][rng.randi() % sc.parts[k].size()])
		if v.begins_with("+"):
			plural = true
			v = v.substr(1)
		fill[k] = v
	var text := str(sc.text)
	for k: String in fill:
		text = text.replace("{%s}" % k, fill[k])
	text = text.replace("~", "" if plural else "s")
	var cause := _pick_cause(sc, p, who.has("N"), rng)
	if not cause.is_empty():
		text += " " + str(cause.text) if text.ends_with(",") else ", " + str(cause.text)
	var ends: Array = _twists.get(tone, []).filter(func(x): return who.has("N") or not "{N}" in str(x.text))
	var twist: Dictionary = ends[rng.randi() % ends.size()] if not ends.is_empty() else {}
	if not twist.is_empty():
		text += ". " + str(twist.text)
	var ids := {}
	for k: String in who:
		if "{%s}" % k in text:
			ids[k] = who[k]
			text = text.replace("{%s}" % k, str(w.agents.agent(who[k]).get("name", who[k])))
	text = text.replace("{P}", p)
	text = text[0].to_upper() + text.substr(1) if text[0] != p[0] or not text.begins_with(p) else text
	# What it moves.
	var fx: Dictionary = sc.get("fx", {})
	var size := _effects(p, ids, fx, text) + _effects(p, ids, twist.get("fx", {}), text)
	s.chances.last["%s|%s" % [sc.id, p]] = day
	var e := { "what": sc.id, "tone": tone, "salience": clampf(0.28 + size, 0.28, 0.6) + (0.1 if tone == "odd" else 0.0), "because": "chance" }
	if ids.has("A"):
		e.agent = ids.A
	if ids.has("B"):
		e.other = ids.B
	return w.event("chance", p, text, e)


## Who can be in it: named people who are here, grown, free to act, and not played by the GM.
func _folk(p: String) -> Array:
	var pl := w.module("played") as LifePlayed
	var out := []
	for id: String in s.agents:
		var a: Dictionary = s.agents[id]
		if str(a.get("at", "")) == p and a.state == "idle" and a.role != "child" and str(a.get("name", "")) != "" and (pl == null or not pl.is_played(id)):
			out.append(id)
	return out


func _pick_cause(sc: Dictionary, p: String, has_n: bool, rng: LifeRng) -> Dictionary:
	var groups: Array = sc.get("causes", []).duplicate()
	# What the town lives through now comes first, one time in three.
	if sc.tone != "good" and rng.randf() < 0.33:
		if w.factions.at_war(w.factions.owner_of(p)):
			groups = ["war"]
		elif float(s.settlements[p].get("unrest", 0.0)) > 0.5:
			groups = ["unrest"]
	var all := []
	for g: String in groups:
		all.append_array(_causes.get(g, []).filter(func(x): return (not x.has("seasons") or w.season() in x.seasons) and (has_n or not "{N}" in str(x.text))))
	return all[rng.randi() % all.size()] if not all.is_empty() else {}


## Returns how much it weighs as news.
func _effects(p: String, ids: Dictionary, fx: Dictionary, text: String) -> float:
	var st: Dictionary = s.settlements[p]
	var size := 0.0
	if fx.has("unrest"):
		st.unrest = clampf(float(st.unrest) + float(fx.unrest), 0.0, 1.0)
		size += absf(float(fx.unrest)) * 2.0
	if fx.has("treasury"):
		st.treasury = maxi(0, int(st.treasury) + w.to_units(float(fx.treasury)))
		size += 0.03
	if fx.has("food") and s.markets.has(p):
		var staple := str(data.get("people", {}).get("staple", "food"))
		var stock: Dictionary = s.markets[p].stock
		if stock.has(staple):
			stock[staple] = float(stock[staple]) * float(fx.food)
			size += absf(1.0 - float(fx.food))
	var a := w.agents.agent(str(ids.get("A", "")))
	var b := w.agents.agent(str(ids.get("B", "")))
	if not a.is_empty():
		if not fx.is_empty():
			w.agents.remember(a, text)
		if fx.has("money"):
			a.money = maxi(0, int(a.money) + w.to_units(float(fx.money)))
		if fx.has("fame"):
			a.fame = maxf(0.0, float(a.fame) + float(fx.fame))
			size += float(fx.fame) * 0.02
		if fx.has("mood") and w.reactions.on():
			w.reactions.add_mood(a.id, float(fx.mood), text, 24 * 14)
		if fx.has("hurt"):
			a.state = "injured"
			a.until = w.day() + int(fx.hurt)
			w.agents.changed()
			size += 0.05
		if not b.is_empty():
			if fx.has("like"):
				w.agents.add_opinion(b.id, a.id, float(fx.like), text, 720)
			if fx.has("like_back"):
				w.agents.add_opinion(a.id, b.id, float(fx.like_back), text, 720)
	return size
