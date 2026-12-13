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
4. In a world: **Mods**, turn on "Auto-Life living world". A **Living world** tab appears on the Mods page: start
   the living world there (a built-in world and a seed), or from code with
   `POST /api/worlds/<world>/codemods/auto-life/link` and `{ "world": "continent", "seed": 1 }` or `{ "data": {...} }`.
5. On the same tab, match your towns (Shops → Towns) to the living world's places. A town whose name is a place's
   name is matched by itself.

From then on, whenever the world clock passes whole days, the living world lives them at once (Alexandria's
`clockPassed` hook; a timer every 30 minutes catches up anything missed). The GM gets a note each time.

### Its parts (plugins)

The tab shows a switch for each part, per world:

| Part | What it does |
| --- | --- |
| News and rumours | Players hear what reached them, as it is told. Off: only the GM sees the news. |
| Since you were here | When the party arrives in a matched town, the GM gets what happened there since their last visit. |
| Living markets | Shop prices in matched towns follow the sim's market there, on top of the GM's own town level. It is the town against the rest of the world (a siege or a bad harvest shows, the sim's overall drift does not), held to -30%..+60%. |
| Job board | The jobs the sim's towns post, for the GM and players (`auto_life_jobs` for the assistants). |
| Arcs and fate | The GM's arcs table and levers (push, complete, learn). |

Players get a **News and jobs** page (Home → Addons) with only what they may know.

### Versions and updates

Releases are this repo's version tags (`v0.6.0`, …); `codemod.json` names the repo as its `source`. Admin → Code mods
→ **Check for updates** says when a newer tag is out. To update: `git fetch --tags && git checkout v<new>` (or
`git pull`) in the folder, then approve it again. Alexandria fingerprints the mod's files and won't run changed code
until an admin approves it. Don't run the tests inside that folder, because fetching the engine there changes the
fingerprint. Admin → Code mods also shows whether the sidecar is up.

### One sidecar for every world

One sidecar serves all of a server's worlds. Each world is saved after every change, so a world nobody asked about
for `LIFE_IDLE_MINUTES` (30) leaves memory and loads again on its next request, and at most `LIFE_MAX_LOADED` (8)
stay loaded at once (least recently used first out).

### World builder (GM page)

The living world can be built from your own world only: your LegendKeeper export and its map picture.
**Mods → World builder**: pick the export you uploaded to one of this world's LegendKeeper sources (or upload a .lk
file), then the map picture. The map's pins become places (kinds from the page folders: `Dungeons/` → dungeon), its
region outlines or labels become regions, and the land is guessed from the picture's colours on a grid: water, height
and biome. Fix it with the brush, add places that have no pin, add or remove roads (proposed over the land; sea links
where no road reaches), set the scale from two places and the km between them, then **Build the living world**. Your
edits are kept when you upload a newer export. Agents can help with the `auto_life_builder` tool (never builds).
Money, goods and factions are not read from the export yet: towns get plain stand-in markets by biome.

## What players and the GM see

- **GM:** everything: `status`, `news`, `digest`, `arcs`, and can record deeds (`push`, `complete`, `learn`).
- **Players:** the date, and `news` / `digest` filtered by the sim: only events whose `vis` lets their party
  (`ALX_AUTO_LIFE_PARTY`, default `main`) or their own account know them. Secret plots stay GM-only until a party
  learns of them.
- **Minerva and players' assistants** get MCP tools (`auto_life_news`, `auto_life_digest`, and for the GM
  `auto_life_status`, `auto_life_arcs`, `auto_life_push`). They read what the sim did; they never make world state up.

## Tests

`bash test.sh` (at the repo root) runs `alexandria/test/` with Node 22+, against a real sidecar it starts itself.
