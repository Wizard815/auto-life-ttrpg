# Auto-Life for Alexandria

This repo is an Alexandria code mod as well as the kit: `codemod.json` at its root points Alexandria at
`alexandria/index.mjs`. Nothing needs to go into Alexandria's own repo.

## Install

1. Clone this repo as a folder in Alexandria's code mods folder (`ALX_CODE_MODS_DIR`; `/data/code-mods` in Docker,
   which is `./data/code-mods` next to Alexandria's compose file). It must be a real folder, not a link:
   ```bash
   git clone https://github.com/Wizard815/auto-life-ttrpg data/code-mods/auto-life
   ```
2. Run the sidecar (the simulation): with Docker, use `docker/alexandria.override.example.yml` (it builds
   `docker/sidecar.Dockerfile` and wires both together). Without Docker: `LIFE_TOKEN=<secret> bash tools/run_server.sh`
   on the same machine and set `ALX_AUTO_LIFE_URL=http://127.0.0.1:8095` and `ALX_AUTO_LIFE_TOKEN=<secret>` for
   Alexandria.
3. In Alexandria: **Admin > Code mods**, approve "Auto-Life living world", restart.
4. In a world: **Mods**, turn on "Auto-Life living world". Then link a living world (GM):
   `POST /api/worlds/<world>/codemods/auto-life/link` with `{ "world": "continent", "seed": 1 }` (a built-in) or
   `{ "data": { ...world data... } }`.

From then on, whenever the world clock passes whole days, the living world lives them. The GM gets a note each time.

Updating: `git pull` in that folder, then approve again. Alexandria fingerprints the mod's files and won't run
changed code until an admin approves it. Don't run the tests inside that folder, because fetching the engine there
changes the fingerprint.

## What players and the GM see

- **GM:** everything: `status`, `news`, `digest`, `arcs`, and can record deeds (`push`, `complete`, `learn`).
- **Players:** the date, and `news` / `digest` filtered by the sim: only events whose `vis` lets their party
  (`ALX_AUTO_LIFE_PARTY`, default `main`) or their own account know them. Secret plots stay GM-only until a party
  learns of them.
- **Minerva and players' assistants** get MCP tools (`auto_life_news`, `auto_life_digest`, and for the GM
  `auto_life_status`, `auto_life_arcs`, `auto_life_push`). They read what the sim did; they never make world state up.

## Tests

`bash test.sh` (at the repo root) runs `alexandria/test/` with Node 22+, against a real sidecar it starts itself.
