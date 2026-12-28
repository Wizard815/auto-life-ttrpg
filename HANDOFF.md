# Handoff: Auto-Life TTRPG (the tabletop kit and Alexandria addon)

Written 2026-12-24. Read this first if you are a model or person picking the work up cold.

**Who builds right now: Claude** (the owner's decision, 2026-12-28). Local models: do not start a task unless the owner tells you to.
The rest of this file stays valid for when the owner switches back; then only this line changes.

**Which branch to start from:** `handoff`. Finished work goes from there to `main`, see "Branches and pull requests".

## What this is

A kit on top of the [Auto-Life](https://github.com/Wizard815/auto-life) engine that keeps a tabletop world living
between sessions and on its own lore. It is also an [Alexandria](https://github.com/Wizard815/alexandria) code mod: a
headless Godot server (the sidecar) runs the world, and the mod connects it to the app.

| Where | What |
|---|---|
| `addons/auto_life_world_kit/` | The kit. `life_kit.gd` (loads features), `life_canon.gd` (world rules), `life_arcs.gd` (plots), `life_peoples.gd`, `life_builder.gd` and `life_lore_reader.gd` (world from a LegendKeeper export and map), `life_director.gd` (the GM's hand), `life_minds.gd` (what an NPC thinks, and swaying them) |
| `server/` | The sidecar: `life_server.gd` (HTTP), `life_service.gd` (routes), `life_builder_service.gd`, `life_world_view.gd` |
| `alexandria/` | The mod: `index.mjs` (routes, hooks, assistant tools), `architect.mjs` (the model that steers the world), `pages/` |
| `codemod.json` | The mod's id, version (0.7.0) and its switchable plugins |
| `engine.json` | The exact engine commit. The engine is fetched, never copied in |
| `docker/` | The sidecar image and an example compose override for Alexandria |
| `docs/world-building.md` | The design |

## Check

```bash
GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 bash test.sh                       # everything; needs rsync and node
GODOT=... bash test.sh tests/test_minds.gd                                         # one file
bash tools/check_upstream.sh --repin                                               # move to a newer engine
```

On 2026-12-24: every kit test and the 12 mod tests pass, on engine 3938bbf.

## What the 2026-12-24 merge brought in (#17)

| PR | Branch | What |
|---|---|---|
| #4 | `claude/project-thread-ttuy3y` | Mod 0.6.0: plugins (news, arrivals, market, jobs, arcs), GM and player pages |
| #9 | `world-builder` | A living world from a LegendKeeper export and its map picture |
| #10 | `engine-parts` | Place cards, dungeons, weather, GM levers |
| #12 | `lore-guess` | First guess of sides, people, towns and goods from the lore pages |
| #14 | `director` | The Director: GM acts, NPC goals, story beats |
| #16 | `claude/project-thread-ttuy3y-architect` | The LLM Architect, NPC minds and swaying them |

Also in it: a fix for bribes and gifts. The newer engine stores money as whole units, 100 to a coin, and
`life_minds.gd` still counted in coins, so bribes did nothing. Its test is updated to match.

The mod needs Alexandria's code-mod plugins and pages (Alexandria PR #91). They are on
Alexandria's `main`.

## Branches and pull requests

The owner's rule, 2026-12-25: **`handoff` is the place to work from. Finished work goes from `handoff` to `main`.**

- **Who builds** is the line at the top of this file. The steps below are for local models, when it is their turn. Claude opens its
  pull requests straight into `main`.
- **Working:** make a branch from `handoff` for each task. Merge it into `handoff` yourself and push, with no need to wait for
  anyone. Half-done work may sit there, but it must not break the build or the tests. Never force-push `handoff`.
- **Finished** means the whole task is done and its tests pass. Then open a pull request into `main`. **The owner merges it.** Never
  push to `main`, never merge into it yourself, and never go around the review rule.
- **Keep half-done work out of that pull request.** Do not open it from `handoff` itself, because that would bring everything in
  `handoff` along. Make a clean branch and copy over only the finished task's commits:

  ```bash
  git fetch origin
  git log --oneline --no-merges origin/main..origin/handoff   # find the task's commits
  git checkout -b finished/<task> origin/main
  git cherry-pick -x <commit> <commit>                       # oldest first
  git diff --stat origin/main                                 # only this task's files may show
  ```

  Run the tests again on this branch, then push it. If a commit does not apply because it needs other unfinished work, finish
  that work first. To make this easy, name the task in every commit message, and put changes to this file in commits
  of their own.
- **After the owner merges,** bring `handoff` level: `git checkout handoff && git pull && git merge origin/main`, then push.
- No checks run on GitHub here: run the tests above and put the result in the pull request.
- The owner pushes version tags.

## What to do next

Nothing here is started unless it says so. One task, one branch, one pull request.

State on 2026-12-28: task 2 is built and waits in pull request #19. #18 adds today's snowfall to the weather, for task 3. Claude is
working on task 5, the dice.

1. **Run the mod inside Alexandria with a real sidecar.** So far only tests have done it.
2. **A setting for rival conflict, for each world** (approved by the owner on 2026-12-24). It goes on the World builder page, and
   quiet is the default. Today every side gets `"aggression": 0.1`, set in `addons/auto_life_world_kit/life_lore_reader.gd` and
   `server/life_builder_service.gd`, and `rivals` are read from the lore but never fight. Done when a world built with the
   setting on can start a war between rivals, and one built with it off gives the same world as today. Tests:
   `tests/test_builder.gd`, `tests/test_lore.gd`.
3. **Weather and events for Alexandria.** Alexandria will read weather and events from here (its tasks 3 and 4). `GET
   /w/<id>/weather` exists. Add only what Alexandria turns out to miss.
4. **Point the Architect at a local model** (Alexandria job `gm`) and time a look. It took about 20 seconds with a hosted model on
   a tiny world; big worlds and local models are untested.
5. **Move the kit's own dice** (`life_peoples`, `life_arcs`, `life_canon`) from Godot's generator to the engine's `LifeRng`. Do it
   in its own pull request; it changes results once.
6. **Planned, not started:** a queue where the GM approves news, conspiracies with a list of leads, causes and groups, then feel
   sliders. Ask the owner which one comes first.

## Known problems

- The world builder guesses roughly: a compass rose can read as land, climate runs too cold, some words make the wrong
  person a lord. The GM fixes these on the World builder page.
- Built worlds have no wars yet: every side's aggression is 0.1. Task 2 above changes that.
- The shop market's prices use the engine's coin readers. Job rewards are already in coins.

## Rules

- No tabletop code in the engine, and no engine changes from here. Ask for them in the engine repo.
- The simulation decides what happens. A model may only propose, and only through the Director.
- Never invent lore, and never copy a real campaign's lore or `.lk` files into a repo. GM-only stays GM-only.
- In anything Alexandria shows: Game Master, TTRPG, 5e. Never "D&D" or "DM".
- License PolyForm Shield. This repo is public: no keys, home addresses or paths.
