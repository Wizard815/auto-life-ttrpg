class_name LifeDooms
extends RefCounted
## "Dooms wait for you" (research report "Auto Life for the Game Master": extend approval to dooms, so a doom never
## fires without the GM). With hold on, a plot about to strike and a group about to rise for its town stop at the
## brink and wait: the GM lets it happen or holds it back. Off by default: the world runs as it always did.
##
## State s.dooms (made only once the GM turns hold on): { hold: bool, waiting: { key: { key, kind, text, day } },
## go: { key: day } }. Keys: "plot:<id>", "group:<id>".
## held(w, key, text) is asked by the module at the brink: true means "wait". let(w, key) lets it happen the next day;
## the module's own hold_back(key) is called by stop(w, key).


const GO_DAYS := 7


static func on(w: LifeWorld) -> bool:
	return bool(w.s.get("dooms", {}).get("hold", false))


static func set_hold(w: LifeWorld, hold: bool) -> void:
	var d: Dictionary = w.s.get_or_add("dooms", { "hold": false, "waiting": {}, "go": {} })
	if hold != bool(d.hold):
		# Turned off: whatever waited goes ahead on the world's own dice. Turned on: nothing was let go beforehand.
		d.waiting = {}
		d.go = {}
	d.hold = hold


## At the brink: true means the doom waits for the GM. A doom the GM let go passes once.
static func held(w: LifeWorld, key: String, kind: String, text: String, place := "", from := "") -> bool:
	var d: Dictionary = w.s.get("dooms", {})
	if d.get("go", {}).has(key):
		# Good for this brink only: a go the world never used (the demand was dropped) doesn't pass a later one.
		var fresh: bool = w.day() - int(d.go[key]) <= GO_DAYS
		d.go.erase(key)
		if fresh:
			return false
	if not bool(d.get("hold", false)):
		return false
	if not d.waiting.has(key):
		d.waiting[key] = { "key": key, "kind": kind, "text": text, "day": w.day(), "place": place, "from": from }
		w.event("doom_waiting", place, "waiting for the GM: %s" % text, { "vis": ["gm"], "salience": 0.8, "doom": key })
	return true


## What waits for the GM. A doom the world moved past (the plot ended, the group backed down) is dropped.
static func waiting(w: LifeWorld) -> Array:
	var d: Dictionary = w.s.get("dooms", {})
	for k: String in d.get("waiting", {}).keys():
		if not _live(w, k, str(d.waiting[k].get("from", ""))):
			d.waiting.erase(k)
	for k: String in d.get("go", {}).keys():
		if not _live(w, k, ""):
			d.go.erase(k)
	return d.get("waiting", {}).values()


## Still at the brink? A plot still plotting; a group still active, still demanding, from the side it demanded of.
static func _live(w: LifeWorld, key: String, from: String) -> bool:
	var ps := key.split(":")
	match ps[0]:
		"plot":
			return str(w.s.get("conspiracies", {}).get("plots", {}).get(ps[1], {}).get("state", "")) == "plotting"
		"group":
			var g: Dictionary = w.s.get("causes", {}).get("groups", {}).get(ps[1], {})
			return str(g.get("state", "")) == "active" and g.has("ultimatum") and (from == "" or w.factions.owner_of(str(g.home)) == from)
	return false


## The GM's answer: go (it happens on the next day) or hold it back (the module steps it back). Returns { ok, note }.
static func answer(w: LifeWorld, key: String, go: bool) -> Dictionary:
	var d: Dictionary = w.s.get("dooms", {})
	waiting(w)
	if not d.get("waiting", {}).has(key):
		return { "ok": false, "note": "nothing waits by that id" }
	var item: Dictionary = d.waiting[key]
	d.waiting.erase(key)
	if go:
		d.go[key] = w.day()
		return { "ok": true, "note": "it happens: %s" % item.text }
	var ps := key.split(":")
	var note := ""
	match ps[0]:
		"plot":
			var p: Dictionary = w.s.get("conspiracies", {}).get("plots", {}).get(ps[1], {})
			if not p.is_empty():
				p.progress = 0.75
			note = "held back: the plot loses its moment and must ready itself again"
		"group":
			var g: Dictionary = w.s.get("causes", {}).get("groups", {}).get(ps[1], {})
			if not g.is_empty():
				g.erase("ultimatum")
				d.get("go", {}).erase(key)
				w.event("group_backs_down", str(g.get("home", "")), "%s backs down from its demand for %s" % [g.get("name", ps[1]), g.get("home", "")], { "group": ps[1], "vis": ["gm"] })
			note = "held back: the group backs down from its demand"
	var dir := w.module("director")
	if dir != null:
		dir._log("doom", { "doom": key, "go": go }, note, true, { "ok": true, "note": note })
	return { "ok": true, "note": note }
