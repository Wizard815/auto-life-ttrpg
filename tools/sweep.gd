extends SceneTree
## A sweep of the feel sliders over the big continent (research report "Auto Life for the Game Master", rec. 1:
## expressive range). Each slider is set low, as is and high on its own, 60 days are run, and a line of numbers comes
## out per run, so a change to the rules can be seen to keep each slider doing what it says, without the world dying
## or freezing. Not a test: it prints, and flags a run that looks broken.
##   godot --headless --path . -s tools/sweep.gd            (about a minute)
##   DAYS=120 SLIDERS=war,chaos godot --headless --path . -s tools/sweep.gd

func _run(values: Dictionary, days: int) -> Dictionary:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("sweep-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/s/create", {}, { "world": "continent", "seed": 7 })
	if not values.is_empty():
		sv.handle("POST", "/w/s/macros", {}, { "values": values })
	var w: LifeWorld = sv.worlds["s"]
	var owners := {}
	for p: String in w.map.places:
		owners[p] = w.place_owner(p)
	var alive0 := 0
	for a: Dictionary in w.s.agents.values():
		if not a.get("state", "") in ["dead", "faded"]:
			alive0 += 1
	var n := { "events": 0, "big": 0, "deaths": 0, "battles": 0 }
	w.event_added.connect(func(e):
		n.events += 1
		if float(e.get("salience", 0.0)) >= 0.35:
			n.big += 1
		if "death" in str(e.kind) or str(e.kind) in ["died", "killed", "slain"]:
			n.deaths += 1
		if str(e.kind) in ["raid", "siege", "battle", "raid_failed", "town_taken", "conquest"]:
			n.battles += 1)
	var t0 := Time.get_ticks_msec()
	w.advance_days(days)
	var alive := 0
	for a: Dictionary in w.s.agents.values():
		if not a.get("state", "") in ["dead", "faded"]:
			alive += 1
	var changed := 0
	for p: String in owners:
		if w.place_owner(p) != owners[p]:
			changed += 1
	n.alive = "%d/%d" % [alive, alive0]
	n.towns_changed = changed
	n.seconds = (Time.get_ticks_msec() - t0) / 1000.0
	n.flag = ""
	if n.events < days:
		n.flag = "QUIET"
	elif alive < alive0 * 0.5:
		n.flag = "DIE-OFF"
	return n


func _init() -> void:
	var days := int(OS.get_environment("DAYS")) if OS.get_environment("DAYS") != "" else 60
	var sliders := ["lethality", "war", "chaos", "gossip"]
	if OS.get_environment("SLIDERS") != "":
		sliders = OS.get_environment("SLIDERS").split(",")
	print("slider     value  events  big  deaths  battles  alive    towns_changed  s     flag")
	var base := _run({}, days)
	print("%-10s %5s  %6d %4d %7d %8d  %-8s %13d  %4.1f  %s" % ["(as is)", "1", base.events, base.big, base.deaths, base.battles, base.alive, base.towns_changed, base.seconds, base.flag])
	for sl in sliders:
		for v in [0.2, 2.0]:
			var r := _run({ sl: v }, days)
			print("%-10s %5s  %6d %4d %7d %8d  %-8s %13d  %4.1f  %s" % [sl, str(v), r.events, r.big, r.deaths, r.battles, r.alive, r.towns_changed, r.seconds, r.flag])
	quit(0)
