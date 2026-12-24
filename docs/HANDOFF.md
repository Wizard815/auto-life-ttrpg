# Handoff: Auto-Life mod for Alexandria (the "Auto-Life TTRPG" kit), thread "Take over the Auto-Life mod"

Written 2026-12-24 for a local model starting cold. This covers only this thread's part. The super-addon thread
("Plan auto-life as a super addon") writes its own notes in `auto-life-addon.md` (it owns kit PR #4, Alexandria PR
#91 and kit PR #16).

## What it is

An A-Life mod for Alexandria (the owner's TTRPG app). It runs a D&D world inside the Auto-Life simulation, so the
world keeps living between sessions and follows the owner's lore instead of making things up.

- The engine is Auto-Life (github.com/Wizard815/auto-life, Godot 4.7.2 GDScript), owned by the "Auto-Life system
  architecture" chat.
- This repo (github.com/Wizard815/auto-life-ttrpg, PolyForm Shield, owner code only) is the kit plus the Alexandria
  code mod. It pins the engine by commit and doesn't copy it in.
- Upstream is marked: README section "Upstream", GitHub description, and an `upstream` remote (fetch only). The owner
  decided on no real GitHub fork (M3).

## Where things are

| What | Where |
|---|---|
| Kit repo, local clone | `~/work/auto-life-ttrpg`. The clone has an `upstream` remote with push disabled, and `gh repo set-default Wizard815/auto-life-ttrpg` is set. Without that default, `gh` targets upstream. |
| Engine, local clone | `~/work/auto-life` (read only for this thread; never push to it) |
| Engine pin | `engine.json`, currently 3938bbf (AL-22) on main. `tools/get_engine.sh` fetches it into gitignored folders. |
| Tests | `bash test.sh`. It copies the repo to `~/.cache/auto-life-ttrpg-run`, runs `tests/test_*.gd`, then the node bridge tests. Godot is at `~/Applications/godot-4.7.2/Godot_v4.7.2-stable_linux.x86_64`. |
| Repin after an engine push | `bash tools/check_upstream.sh --repin` on a branch, then a PR. The architecture chat pings when it pushes. |
| Docker check of the sidecar image | `sh tools/docker_smoke.sh` (needs only Docker). The tested place is RaidLab's `workshop` container: `ssh unraid`, then `docker exec workshop sh -c ...`. Leave every other RaidLab container alone. |
| Private notes and design | `/mnt/OnePiece/HomeLab/Games/Auto-Life-Mod/` (`plans.md` = owner answers L46–L59, M1–M3, and the build log; `docs/world-building.md` = the design). Edit a copy in `~/work/Auto-Life-Mod`, then copy it back, merging with what other chats wrote. |
| Board lane | `/mnt/OnePiece/HomeLab/Games/Board/lanes/dnd-kit.md` (prefix DK-). Edit only that lane. |
| Owner's lore (private) | `~/Downloads/BloodEarth.lk` (the Dec 4 export), and `Games/Japan/DND/Lore/` (exported pages and maps). Never copy lore into a repo. |
| Map pictures used | `~/work/alx-demo/maps/japan.jpg`, `ciridan.jpg` (the owner uploaded them in this thread) |
| Local demo | `~/work/alx-demo/`: `README.md`, `start.sh`, `alx.sh`, `sidecar.sh`, `stop.sh`, `setup.sh`, `api.sh`. Alexandria demo at 127.0.0.1:8400, sidecar at 8095. The demo wipes its data on each start; run `setup.sh` afterwards. Demo sign-ins are printed by Alexandria's own demo script. The sidecar token is in `~/work/alx-demo/token`. |
| Alexandria clone (demo only) | `~/work/alexandria`, branch `pr91` (= Alexandria PR #91 head). Rebuild the web with `cd web && npm run build`. |

## The open PR stack (none merged; merge in this order, after Alexandria #91)

| PR | Branch → base | What |
|---|---|---|
| #4 (super-addon thread) | `claude/project-thread-ttuy3y` → main | mod 0.6.0: plugins, GM and player pages, market and jobs, idle unload. Pairs with Alexandria PR #91; they merge together. |
| #9 | `world-builder` → #4 | World builder: a living world from the LK export plus its map picture (layers, places, regions, roads, GM edits) |
| #10 | `engine-parts` → #9 | Engine parts at the table: place card, dungeons, weather, GM levers (reveal, fame, dungeon, state); builder climate |
| #12 | `lore-guess` → #10 | First guess of sides, people, towns and goods from the LK pages' tags and Facts boxes; standard life rules; DM fixes |
| #14 | `director` → #12 | The DM's hand: Director (acts now, NPC goals, story beats added at runtime, a log; secret acts are GM-only) |
| #16 (super-addon thread) | `claude/project-thread-ttuy3y-architect` → #14 | an LLM Architect plus Minerva NPC minds (see `auto-life-addon.md`) |

All of #9–#14 passed `bash test.sh` on engine 3938bbf. Last counts: arcs 79, builder 40, director 22, kit 46,
lore 27, peoples 23, service 35, world view 24, node bridge 10. Each stacked branch still pins an older engine in its
own `engine.json`; main is on 3938bbf. When a stacked PR is retargeted onto main, take main's `engine.json`.

The only local branch not pushed is `demo-merge`, a scratch merge for the demo; drop it.

## Key files (kit repo)

- `addons/auto_life_world_kit/`: `life_kit.gd` (feature loader, `kit.json`), `life_canon.gd`, `life_arcs.gd` (now
  with `add_arc` for runtime beats), `life_peoples.gd`, `life_builder.gd` (map → layers, places, roads),
  `life_lore_reader.gd` (LK pages → first guess), `life_director.gd` (the DM's hand).
- `server/`: `life_server.gd` (HTTP), `life_service.gd` (routes), `life_builder_service.gd` (`/w/<id>/builder/...`),
  `life_world_view.gd` (place card, dungeons, weather).
- `alexandria/`: `index.mjs` (mod routes, hooks, MCP tools), `pages/gm.html`, `board.html`, `builder.html`,
  `director.html`, `test/bridge.test.mjs`.
- `tools/`: `get_engine.sh`, `check_upstream.sh`, `run_server.sh`, `docker_smoke.sh`, `try_builder.gd` (try the
  builder on a real `.lk` and picture).
- `docker/`: `sidecar.Dockerfile`, `alexandria.override.example.yml`, plus `.dockerignore` (keeps lore out of images).

## Unfinished and known problems

- **Kit dice:** `life_peoples`, `life_arcs` and `life_canon` still roll with Godot's RNG seeded by `hash()`. The plan
  (told to the architecture chat) is to move them to the engine's `LifeRng` (PCG32; JS twin `tools/life_dice.mjs` in
  the engine repo) in its own PR. That changes kit results once.
- **Builder guesses are rough.** The colour guesses mistake a compass rose for land. The climate guess runs too cold
  (one southern Japan region came out at −9°C). Words like "head" in a Role fact make lords (a monk did). Many "Known
  for" items aren't goods. The DM fixes these on the World builder page.
- **Builder worlds are quiet:** no wars yet. Every side's aggression is 0.1, and Rivals become rivals only. Making
  rivalries into conflict is the owner's call, still open.
- **Open questions to the owner:** M1 (paint inside Alexandria, as built?) and M2 (Japan first?) were never
  answered. The owner OK'd things by building on them.
- **LK API:** LK pages imported from an `.lk` export are GM-only until Alexandria reads them through the owner's
  LegendKeeper API key (paid plan; the owner holds it, it isn't in any repo). The demo uses a fake MCP URL so nothing
  calls out.
- **Board lane, Next:** DK-17 (GM approval queue for news, Living World pages in Biblio), DK-11 (conspiracies and a
  leads ledger), DK-12 (causes and groups, then feel sliders).

## Rules that bind this work (owner)

- Work locally in `~/work`; never build, edit or loop over the NAS. Write back only your own files.
- Kit repo: branch → PR → tests → `gh pr merge --admin --squash --delete-branch`, and only when green. Never push
  main. The stacked PRs above wait for the owner's review.
- No D&D code in the engine. Engine changes are asked of the architecture chat (lockstep).
- Lore: never invent canon or events, never copy `.lk` or lore text into repos, and DM-only stays DM-only.
- Never put the owner's email or private data in external requests. Owner questions are numbered M1, M2…
- To stop a sidecar, run `~/work/alx-demo/stop.sh` (or a pkill pattern kept in a file). A pkill pattern typed in the
  same command line kills your own shell.
