extends SceneTree
## Dry runs of Director moves (POST /w/<id>/preview/<act>): what would happen is read out, and the world is put back.
## Run: bash test.sh tests/test_preview.gd

var failed := 0
var passed := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", what)


func _init() -> void:
	var sv := LifeService.new(OS.get_user_data_dir().path_join("test-preview-%d" % Time.get_ticks_usec()))
	check(sv.handle("POST", "/w/p1/create", {}, { "world": "vale", "seed": 3 })[0] == 200, "the vale is made")
	sv.handle("POST", "/w/p1/advance", {}, { "days": 5 })
	var w: LifeWorld = sv.worlds["p1"]
	var before := w.to_bytes()
	var r := sv.handle("POST", "/w/p1/preview/act", {}, { "kind": "death", "args": { "agent": "reeve" }, "why": "the plot needs it" })
	check(r[0] == 200 and r[1].ok and r[1].dry_run, "the dry run answers: %s" % [r[1]])
	check(r[1].changes.any(func(c): return str(c).ends_with("dies") and not str(c).contains("_")), "it says who would die, by name: %s" % [r[1].changes])
	check(r[1].happens.size() >= 1, "and what the news would say: %s" % [r[1].happens])
	check(w.agents.alive("reeve"), "but the reeve is still alive")
	check(w.to_bytes() == before, "and the world is exactly as it was")
	var bad := sv.handle("POST", "/w/p1/preview/act", {}, { "kind": "death", "args": { "agent": "nobody" } })
	check(bad[0] == 400 and not bad[1].ok and w.to_bytes() == before, "a move that would fail says so, and changes nothing")
	# The real move afterwards still works, and the same as without a dry run.
	var sv2 := LifeService.new(OS.get_user_data_dir().path_join("test-preview2-%d" % Time.get_ticks_usec()))
	sv2.handle("POST", "/w/p1/create", {}, { "world": "vale", "seed": 3 })
	sv2.handle("POST", "/w/p1/advance", {}, { "days": 5 })
	sv.handle("POST", "/w/p1/director/act", {}, { "kind": "death", "args": { "agent": "reeve" }, "why": "x" })
	sv2.handle("POST", "/w/p1/director/act", {}, { "kind": "death", "args": { "agent": "reeve" }, "why": "x" })
	sv.handle("POST", "/w/p1/advance", {}, { "days": 10 })
	sv2.handle("POST", "/w/p1/advance", {}, { "days": 10 })
	check(sv.worlds["p1"].to_bytes() == sv2.worlds["p1"].to_bytes(), "a dry run leaves no trace in what happens next")
	print("test_preview: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
