extends SceneTree
## Prints a world's biggest news as JSON lines for tools/judge.mjs: the continent run for DAYS days with the feel
## sliders in VALUES (JSON, e.g. {"war": 2}) and SEED. Not a test.
##   DAYS=60 SEED=7 VALUES='{"war":2}' godot --headless --path . -s tools/chronicle.gd

func _init() -> void:
	var days := int(OS.get_environment("DAYS")) if OS.get_environment("DAYS") != "" else 60
	var seed := int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 7
	var values = JSON.parse_string(OS.get_environment("VALUES")) if OS.get_environment("VALUES") != "" else {}
	var sv := LifeService.new(OS.get_user_data_dir().path_join("chronicle-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/c/create", {}, { "world": "continent", "seed": seed })
	if values is Dictionary and not values.is_empty():
		sv.handle("POST", "/w/c/macros", {}, { "values": values })
	sv.handle("POST", "/w/c/advance", {}, { "days": days })
	var ev: Array = sv.handle("GET", "/w/c/events", { "who": "gm", "limit": "60", "min_salience": "0.4", "budget": "2" }, {})[1].events
	ev.reverse()
	for e in ev:
		print("CHRONICLE ", JSON.stringify({ "date": e.date, "text": e.text }))
	quit(0)
