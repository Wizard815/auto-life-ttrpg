class_name LifeNewsBudget
extends RefCounted
## A news budget (research report "Auto Life for the Game Master", item 9; Kreminski's advice for chroniclers: say
## less, and say what matters). A continent makes dozens of events a day; a table hears a handful.
##   merge   the same kind of news in one region on one day is one line: "Outlaws raid Brais (and 3 more like it in
##           Alane)", with count and places
##   rank    by salience (the engine's score), then newest
##   stale   the very same line again within STALE days counts half, so other news goes first
##   budget  per_day lines a day at most, per_region from any one region a day (default per_day / 4, at least 1)
## Nothing is lost: the full list is still there without ?budget. Static; works on event dictionaries as the sidecar
## sends them (newest first in, newest first out).


const STALE := 14


static func trim(events: Array, per_day: int, per_region := 0) -> Array:
	if per_day <= 0:
		return events
	if per_region <= 0:
		per_region = maxi(1, per_day / 4)
	var groups := {}
	var order := []
	for e: Dictionary in events:
		var k := "%d|%s|%s" % [int(e.get("day", 0)), str(e.get("kind", "")), str(e.get("region", ""))]
		if not groups.has(k):
			groups[k] = { "head": e, "count": 0, "places": [] }
			order.append(k)
		var g: Dictionary = groups[k]
		g.count = int(g.count) + 1
		if float(e.get("salience", 0.0)) > float(g.head.get("salience", 0.0)):
			g.head = e
		var p := str(e.get("place", ""))
		if p != "" and not p in g.places:
			g.places.append(p)
	var by_day := {}
	for k: String in order:
		var g: Dictionary = groups[k]
		var e: Dictionary = g.head.duplicate()
		if int(g.count) > 1:
			e.merged = int(g.count)
			e.places = g.places
			var where := str(e.get("region_name", e.get("region", "")))
			e.text = "%s (and %d more like it%s)" % [e.text, int(g.count) - 1, (" in " + where) if where != "" else ""]
		e._line = str(groups[k].head.get("text", ""))
		by_day.get_or_add(int(e.get("day", 0)), []).append(e)
	var out := []
	var days := by_day.keys()
	days.sort()
	var said := {}
	for d in days:
		for e: Dictionary in by_day[d]:
			e._weight = float(e.get("salience", 0.0)) * (0.5 if said.has(e._line) and int(d) - int(said[e._line]) <= STALE else 1.0)
		for e: Dictionary in by_day[d]:
			said[e._line] = d
	days.reverse()
	for d in days:
		var list: Array = by_day[d]
		list.sort_custom(func(a, b): return a._weight > b._weight or (a._weight == b._weight and int(a.get("id", 0)) > int(b.get("id", 0))))
		var per := {}
		var kept := []
		for e: Dictionary in list:
			var r := str(e.get("region", ""))
			if int(per.get(r, 0)) >= per_region:
				continue
			per[r] = int(per.get(r, 0)) + 1
			e.erase("_weight")
			e.erase("_line")
			kept.append(e)
			if kept.size() >= per_day:
				break
		kept.sort_custom(func(a, b): return int(a.get("id", 0)) > int(b.get("id", 0)))
		out.append_array(kept)
	return out
