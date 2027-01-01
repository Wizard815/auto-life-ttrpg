extends SceneTree
## A sweep of the feel sliders over the big continent (research report "Auto Life for the Game Master", rec. 1:
## expressive range). Each slider is set low, as is and high on its own, 60 days are run, and a line of numbers comes
## out per run, so a change to the rules can be seen to keep each slider doing what it says, without the world dying
## or freezing. Not a test: it prints, and flags a run that looks broken.
##   godot --headless --path . -s tools/sweep.gd            (about a minute)
##   DAYS=120 SLIDERS=war,chaos godot --headless --path . -s tools/sweep.gd
##   SEEDS=7,8,9 CSV=/tmp/sweep.csv godot --headless --path . -s tools/sweep.gd   (several seeds; a CSV row per run
##   for a spreadsheet or a heatmap: slider, value, seed and every number)

const COLS := ["events", "big", "deaths", "battles", "groups", "auras", "alive", "towns_changed", "seconds", "flag"]


func _run(values: Dictionary, days: int, seed := 7) -> Dictionary:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("sweep-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/s/create", {}, { "world": "continent", "seed": seed })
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
	n.groups = w.s.get("causes", {}).get("groups", {}).size()
	n.auras = w.s.get("magic", {}).get("auras", {}).size()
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
	var sliders := ["lethality", "war", "chaos", "gossip", "groups", "magic", "monsters"]
	if OS.get_environment("SLIDERS") != "":
		sliders = OS.get_environment("SLIDERS").split(",")
	var seeds := [7]
	if OS.get_environment("SEEDS") != "":
		seeds = Array(OS.get_environment("SEEDS").split(",")).map(func(x): return int(x))
	var csv: FileAccess = null
	if OS.get_environment("CSV") != "":
		csv = FileAccess.open(OS.get_environment("CSV"), FileAccess.WRITE)
		csv.store_line(",".join(["slider", "value", "seed"] + COLS))
	print("slider     value  seed  events  big  deaths  battles  groups  auras  alive    towns_changed  s     flag")
	var runs := [["(as is)", 1.0]]
	for sl in sliders:
		for v in [0.2, 2.0]:
			runs.append([sl, v])
	for seed in seeds:
		for run in runs:
			var r := _run({} if run[0] == "(as is)" else { run[0]: run[1] }, days, seed)
			print("%-10s %5s  %4d  %6d %4d %7d %8d %7d %6d  %-8s %13d  %4.1f  %s" % [run[0], str(run[1]), seed, r.events, r.big, r.deaths, r.battles, r.groups, r.auras, r.alive, r.towns_changed, r.seconds, r.flag])
			if csv != null:
				csv.store_line(",".join([run[0], str(run[1]), str(seed)] + COLS.map(func(c): return str(r[c]))))
	if csv != null:
		csv.close()
	quit(0)
