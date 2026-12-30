extends SceneTree
## Session snapshots and rewind (sidecar POST session / GET snapshots / POST rewind).
## Run: bash test.sh tests/test_rewind.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-rewind-%d" % Time.get_ticks_usec()))
	sv.handle("POST", "/w/r1/create", {}, { "world": "vale", "seed": 3 })
	sv.handle("POST", "/w/r1/advance", {}, { "days": 3 })
	check(sv.handle("POST", "/w/r1/session", {}, { "note": "session 1" })[0] == 200, "the GM marks a session")
	var w: LifeWorld = sv.worlds["r1"]
	var at_mark := w.to_bytes()
	var d0 := w.day()
	sv.handle("POST", "/w/r1/advance", {}, { "days": 20 })
	var lived := w.to_bytes()
	var v: Dictionary = sv.handle("GET", "/w/r1/snapshots", {}, {})[1]
	check(v.snapshots.size() == 1 and int(v.snapshots[0].day) == d0 and not v.undo, "one snapshot, at the mark: %s" % [v])
	var r := sv.handle("POST", "/w/r1/rewind", {}, { "day": d0 })
	check(r[0] == 200 and int(r[1].back_days) == 20 and w.day() == d0, "rewind: back 20 days: %s" % [r[1]])
	check(w.to_bytes() == at_mark, "the world is exactly as at the mark")
	sv.handle("POST", "/w/r1/advance", {}, { "days": 20 })
	check(w.to_bytes() == lived, "living the days again gives the same days")
	sv.handle("POST", "/w/r1/rewind", {}, { "day": d0 })
	check(sv.handle("POST", "/w/r1/rewind", {}, { "day": "undo" })[0] == 200 and w.to_bytes() == lived, "undo puts back the world from before the rewind")
	# A reload from disk sees the rewound world.
	sv.handle("POST", "/w/r1/rewind", {}, { "day": d0 })
	var sv2 := LifeService.new(sv.data_dir)
	check(sv2.handle("GET", "/w/r1/snapshots", {}, {})[1].day == d0, "the rewind is saved")
	check(sv.handle("POST", "/w/r1/rewind", {}, { "day": 999 })[0] == 404, "no snapshot, no rewind")
	for i in 7:
		sv.handle("POST", "/w/r1/advance", {}, { "days": 1 })
		sv.handle("POST", "/w/r1/session", {}, {})
	check(sv.handle("GET", "/w/r1/snapshots", {}, {})[1].snapshots.size() == LifeService.SNAPS, "only the last %d are kept" % LifeService.SNAPS)
	print("test_rewind: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
