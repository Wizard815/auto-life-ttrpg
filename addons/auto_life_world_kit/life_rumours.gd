class_name LifeRumours
extends RefCounted
## A rumour table for a town (research report "Auto Life for the Game Master", item 15): a d6 (or d8) the GM rolls when
## the party asks around. Each line comes from what the town has heard, and the GM sees whether it is:
##   true      what happened, as it happened
##   partial   what happened, told wrong: the doer lost, the place moved, the numbers grown. With the engine's word of
##             mouth (data "gossip" with "drift") these are the drifts the rumour really took on its road; without it,
##             the kit's own dice make one (keyed on the event, so the same line every time).
##   false     not what happened: a line from the kit's own table (FALSE below), filled with real names from around the
##             town. It says nothing about the world that the GM must keep: it is talk, and the GM sees that it is false.
## Players are shown the lines only (Alexandria strips "truth" and "note"). Static; no state of its own.

const FALSE := [
	"%LORD% is gravely ill, and the household hides it",
	"%SIDE% pays brigands to rob the roads to %NEAR%",
	"a beast was seen in the hills past %NEAR%, bigger than any ox",
	"the well at %TOWN% has gone bad, and someone did it on purpose",
	"%LORD% means to raise the taxes after the harvest",
	"%RIVAL% is about to march on %TOWN%",
	"there is coin buried under the old ruin near %NEAR%",
	"a stranger asking about %LORD% paid in foreign silver",
	"the priests at %TOWN% keep something locked in the crypt",
	"the next caravan from %NEAR% will not arrive",
]
const SKIP := ["state", "happening", "weather", "price_high", "price_low"]


## The table for a place: { place, die, lines: [{ roll, text, truth, note, event }] }.
static func table(w: LifeWorld, place: String, die := 6) -> Dictionary:
	die = 8 if die >= 8 else 6
	# Town talk is what anyone may know: nothing kept for the GM, and nothing told only to one party or person.
	var heard: Array = w.news_at(place, 45.0).filter(func(e): return e.get("vis", ["all"]).has("all") and not str(e.kind) in SKIP and not str(e.text).contains("PLACEHOLDER"))
	heard.sort_custom(func(a, b): return _worth(a) > _worth(b))
	var lines := []
	var n_false := 1 if die == 6 else 2
	var seen := {}
	for e: Dictionary in heard:
		if lines.size() >= die - n_false:
			break
		var l := _line(w, place, e)
		if seen.has(str(e.text)):
			continue  # the same news twice (two raids on one town): one line
		seen[str(e.text)] = true
		lines.append(l)
	var r := LifeKitDice.rng([int(w.data.get("seed", 1)), "rumours", place, w.day() / 7])
	var used := {}
	while lines.size() < die:
		var i := r.randi_range(0, FALSE.size() - 1)
		if used.has(i) and used.size() < FALSE.size():
			continue
		used[i] = true
		lines.append({ "text": _fill(w, place, FALSE[i], r), "truth": "false", "note": "talk: nothing like this happened", "event": -1 })
	# Shuffle so the false ones aren't always last (kit dice: the same order all week).
	for i in range(lines.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var t = lines[i]
		lines[i] = lines[j]
		lines[j] = t
	for i in lines.size():
		lines[i].roll = i + 1
	return { "place": place, "die": die, "lines": lines }


static func _worth(e: Dictionary) -> float:
	return float(e.get("salience", 0.3)) + float(e.get("care", 0.0)) * 0.1 + float(e.get("heat", 0.0))


static func _line(w: LifeWorld, place: String, e: Dictionary) -> Dictionary:
	var text := str(e.text)
	var doer := str(e.get("by", e.get("agent", "")))
	var notes := []
	var who := str(e.get("who", doer)) if e.has("who") else doer
	var at := str(e.get("at", e.place)) if e.has("at") else str(e.place)
	var scale := float(e.get("scale", 1.0))
	if not e.has("chain"):
		# No word of mouth in this world: the kit makes one drift, keyed on the event and the town.
		var r := LifeKitDice.rng([int(w.data.get("seed", 1)), "rumour", int(e.id), place])
		var x := r.randf()
		if x < 0.15 and doer != "":
			who = ""
		elif x < 0.25:
			var near: Array = w.map.within(str(e.place), 1.5).map(func(n): return str(n.get("id", n.get("place", ""))))
			near = near.filter(func(p): return p != "" and p != str(e.place) and w.map.kind_of(p) in ["town", "city", "village", "fort"])
			if not near.is_empty():
				at = near[r.randi_range(0, near.size() - 1)]
		elif x < 0.4:
			scale = 1.3 + r.randf() * 0.7
	if doer != "" and who == "" and text.contains(doer):
		text = text.replace(doer, "someone")
		notes.append("who did it is lost")
	if at != str(e.place) and text.contains(str(e.place)):
		text = text.replace(str(e.place), at)
		notes.append("it happened at %s, not %s" % [e.place, at])
	if absf(scale - 1.0) > 0.15:
		var rx := RegEx.create_from_string("\\b\\d+\\b")
		var out := ""
		var last := 0
		var any := false
		for m in rx.search_all(text):
			out += text.substr(last, m.get_start() - last) + str(maxi(1, roundi(int(m.get_string()) * scale)))
			last = m.get_end()
			any = true
		text = out + text.substr(last)
		if any:
			notes.append("the numbers %s in the telling" % ("grew" if scale > 1.0 else "shrank"))
		elif scale > 1.15:
			text += " (and they say it was worse than that)"
			notes.append("it grew in the telling")
	return { "text": text, "truth": "partial" if not notes.is_empty() else "true", "note": "; ".join(notes) if not notes.is_empty() else "as it happened", "event": int(e.id) }


static func _fill(w: LifeWorld, place: String, line: String, r: LifeRng) -> String:
	var side := w.factions.owner_of(place)
	var lord := w.agents.lord_of(side) if side != "" else ""
	var rivals: Array = w.factions.enemies_of(side) if side != "" else []
	var near: Array = w.map.within(place, 2.0).map(func(n): return str(n.get("id", n.get("place", "")))).filter(func(p): return p != "" and p != place)
	var pick := func(a: Array, fallback: String) -> String: return str(a[r.randi_range(0, a.size() - 1)]) if not a.is_empty() else fallback
	return line.replace("%LORD%", lord if lord != "" else "the lord").replace("%SIDE%", side if side != "" else "someone in power") \
		.replace("%RIVAL%", pick.call(rivals, "an old enemy")).replace("%NEAR%", pick.call(near, "the next town")).replace("%TOWN%", place)
