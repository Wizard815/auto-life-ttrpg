class_name LifeNewsBudget
extends RefCounted
## A news budget (research report "Auto Life for the Game Master", item 9; Kreminski's advice for chroniclers: say
## less, and say what matters). A continent makes dozens of events a day; a table hears a handful.
##   merge   the same kind of news in one region on one day is one line: "Outlaws raid Brais (and 3 more like it in
##           Alane)", with count and places
##   rank    by salience (the engine's score), then newest
##   budget  per_day lines a day at most, per_region from any one region a day (default per_day / 4, at least 1)
## Nothing is lost: the full list is still there without ?budget. Static; works on event dictionaries as the sidecar
## sends them (newest first in, newest first out).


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
		by_day.get_or_add(int(e.get("day", 0)), []).append(e)
	var out := []
	var days := by_day.keys()
	days.sort()
	days.reverse()
	for d in days:
		var list: Array = by_day[d]
		list.sort_custom(func(a, b): return float(a.get("salience", 0.0)) > float(b.get("salience", 0.0)) or (float(a.get("salience", 0.0)) == float(b.get("salience", 0.0)) and int(a.get("id", 0)) > int(b.get("id", 0))))
		var per := {}
		var kept := []
		for e: Dictionary in list:
			var r := str(e.get("region", ""))
			if int(per.get(r, 0)) >= per_region:
				continue
			per[r] = int(per.get(r, 0)) + 1
			kept.append(e)
			if kept.size() >= per_day:
				break
		kept.sort_custom(func(a, b): return int(a.get("id", 0)) > int(b.get("id", 0)))
		out.append_array(kept)
	return out
