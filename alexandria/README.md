# Auto-Life for Alexandria

This repo is an Alexandria code mod as well as the kit: `codemod.json` at its root points Alexandria at
`alexandria/index.mjs`. Nothing needs to go into Alexandria's own repo.

> **Work in progress.** Everything here is on main so it can be built on, but the mod is not ready for a live table
> yet: leave it off (or unapproved) in Alexandria for real games. See HANDOFF.md for what is next.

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
| News you approve | Off by default. On: players hear living-world news only after the GM shows it, from "News waiting for you" on the Living world tab (show or hide each, or show all) or by asking Minerva (`auto_life_news_review`). Hidden news stays away until the GM puts it back to waiting. A new world starts with nothing shown. |
| Conspiracies and leads | Start a hidden plot on the Director page (or ask Minerva, `auto_life_plots`): a leader, a goal (kill someone, take or raise a town, turn someone, rob a treasury) and about how many days. It grows on its own, draws in greedy, ambitious or disloyal people near its members, and each one leaves a lead in a town. When the party arrives somewhere, you get the leads they could find there; mark one found and it goes in the players' leads ledger (Board), under "an unknown plot" until enough is known. Enough found leads expose it; if not, on its day it strikes through the Director, so protected people stay protected. Players never see who is behind a plot until it is exposed. |
| Causes and groups | Add a cause on the Director page (or ask Minerva, `auto_life_causes`): what it wants (defend, protect, revenge, rebel, faith, profit...) and whom it is against. What happens in the world heats it in a town (raids feed "defend", a death or a lost town feeds "revenge"); you can also light it yourself. Where it burns, the people it fits (traits, role, grudges) band together under an ambitious leader: a militia stands guard at home (the town's guards grow), a warband goes after its target, a gang stirs unrest. A rebel or conquer group strong enough against its home town (and the help the town's side can send) demands it; two weeks later, if still strong, the town goes over and the group becomes a realm of its own there, or it is crushed (an "uprising" clock shows it coming). Groups end when they win, fall below their line, or lose their leader with no one to step up. Players hear when a group forms. Optional: data `causes_rules { dominance: 0.4 }` sparks a league against any side that holds too much of the land. |
| Feel sliders | On the Living world tab (or ask Minerva, `auto_life_feel`): Lives matter, War, Chaos, Gossip, Groups and Monsters. Each moves several of the world's rules at once (War 2 means armies march twice as often, with more defections and revolts); 1 is the world as built. A rule the world has its own setting slider for is left to that slider. |
| The party's standing | How each side feels about the party, from hunted to revered (`auto_life_standing`). After a session, record what the party did on the Living world tab: who, for or against them, how big, and why. Small deeds only go so far, a side's enemies at war feel the opposite by half, weak feelings fade. Sides that hate the party send hunters or put a price on it; sides that admire it send offers: news for you to use or not. Players see each side's band, not the reasons. |
| Magic | Places that hold old power (arcane, fey, holy, infernal), set by the Magic feel slider; they stir now and then (news) and grow. Ask Minerva (`auto_life_magic`) for the aura where a caster works a spell and the misfire chance there, or to roll a misfire on the mod's own table. Strong auras show in Ready hooks. |
| Fronts | The three biggest threats the world runs (plots, monster risings, groups set on a town or a person, wars), each with what it wants, who is in it, what comes next and what happens if no one stops it. "A portent comes true" moves one a step on. Minerva reads them with `auto_life_fronts`. |
| Dry runs | On every Architect card, "What would happen?" shows the news and who dies or which towns change hands, without changing the world. Say why when you press "No": the Architect is told next time. |
| Rewind | Every "Mark this session" keeps a save (the last 5). "Go back" takes the world back to one; the next catch-up lives those days again with the same dice, plus anything you changed first (a slider, a move you said no to). "Undo" puts it back. |
| Rumour table | A d6 or d8 of what a town is saying, from what it has really heard: true, told wrong, or just talk. You see which; players (and their helpers) only hear the lines, for the party's town. Minerva rolls on it with `auto_life_rumours`. |
| Heat and Wanted | Tick "a crime" on a deed in the after-session form: the side whose law it broke gets heat, and every 9 heat the party is wanted a level more (notices, a bounty, squads, taken on sight). It cools if the party lies low. |
| Renown and news budget | The party's renown grows with every deed, good or bad (known locally, in the region, famous, legendary). News is kept to a readable few lines a day, the same news merged, on the players' board and your Latest news. |
| Meanwhile and town folk | "Meanwhile..." is a few lines of what reached the party since your last session, on the players' board and ready to read aloud. Deeds done in a town move how its commoners, soldiers and merchants see the party; friendly merchants sell for less. |
| Patron pacts | A cult may make a secret pact with a power (arcane, fey, holy or infernal: who it is, is yours). It deepens over months: bolder, a mark on their town, strange lights, then the patron's due. People go missing. Shown on the Director page and as a secret clock. |
| Locks | Lock a person or a town from the Living world tab (or ask Minerva): the world, and the Architect, can't kill a locked person or ruin a locked town until you lift it. "Only the players can" leaves it to the table. Your own Director can still force a death. |
| Dooms wait for me | A box on the Fronts card: a plot about to strike or a group about to rise for its town stops at the brink and waits under "Waiting for you" (and on the prep sheet). Let it happen, or hold it back: the plot loses its moment, the group backs down. Off by default. |
| Prep sheet | "Make the sheet" puts the living world's side of prep on one page to copy or print: what is coming, the fronts, clocks, hooks, the party's standing and rival, and the talk of the party's town. Ask Minerva to prep a session and it reads the same sheet (`auto_life_prep`). |
| Since you were here | When the party arrives in a matched town, the GM gets what happened there since their last visit. |
| Living markets | Shop prices in matched towns follow the sim's market there, on top of the GM's own town level. It is the town against the rest of the world (a siege or a bad harvest shows, the sim's overall drift does not), held to -30%..+60%. |
| Job board | The jobs the sim's towns post, for the GM and players (`auto_life_jobs` for the assistants). |
| Arcs and fate | The GM's arcs table and levers (push, complete, learn). |
| The Architect | A model looks at the world every few days and steers it through the Director, with the GM's story notes. See below. |
| Minds and sway | Minerva reads an NPC's real mind before playing them (`auto_life_mind`) and records the party persuading, threatening, lying to, inspiring, bribing or gifting them after a roll (`auto_life_sway`). |
| 5e table tools | The living world at a 5e table, on the **5e table** GM page and Minerva's `auto_life_5e_*` tools. See below. |

Players get a **News and jobs** page (Home → Addons) with only what they may know.

### The Architect (an LLM steering the world)

The simulation is the only truth; the Architect is a model that reads it and nudges it, so the world keeps serving
the GM's story. It needs Alexandria with model calls for code mods (`d.ai`) and uses the Game Master model by
default (the ALT or main chat model can be picked).

- **When:** as the world lives days (the clock, Catch up, or days by hand) it lives them in steps of *Every* days
  (default 7). After each step the Architect reads a brief (the sidecar's `brief`: the most important news in names,
  wars, the GM's goals and arcs, the people who drive things) and answers with a summary for the GM, up to three
  adventure hooks, and up to *Up to* moves (default 3). A long gap makes at most 12 looks and lives the rest alone.
- **Moves** are Director steps only (act, goal, beat), so the world's rules and protections still hold; the
  Architect can never force past them. It prefers nudges: a thought in someone's head with a reason, a memory, a
  mood, someone setting off or meeting someone.
- **Modes:** off · suggest (every move waits for the GM) · **half** (default: nudges happen at once; a death, a war, a
  town changing hands, a new lord, an assassin, a marriage, someone changing sides or a story beat waits) ·
  **custom** (you tick what it may do on its own, from a thought in someone's head to a death; the rest waits) · auto.
- **Undo with a reason:** every change in the Director log says who made it (you, the Architect, Minerva, or the
  world's own plots and causes) and has Undo with a box for why. The world adapts from the opposite: a death taken
  back becomes "X lives after all: the healer got there in time", a town goes back to its old owner, a goal stops.
  The Architect's done moves have the same Undo (`POST architect/moves/<id>/undo { reason }`), and its next look is
  told what you took back and why, plus your own hand edits since its last look, so it builds on them.
- **A death can say how:** the Director's why is how it happened ("a heart attack"), and "killed by" names a
  killer: the killer remembers it, and the dead's spouse and friends turn on them.
- **Story notes:** what the story builds toward, who must not die yet, what stays secret. They go with every look.
- **Where:** Mods → Living world → The Architect (settings, what it saw, Make it happen / No for waiting moves, its
  last moves), the `auto_life_architect` tool, and a GM note after every look.

Measured with Tencent Hy4 Flash on the small vale: about 20 s per look. In 14 days it summarised the siege and the
goblins without inventing anything, sent a sell-sword to meet the reeve, and turned the reeve against the king
(the story notes asked for his rising), all as secret nudges.

### Minds and sway

`GET mind` (GM) gives a person as the sim has them: who they are, where, how they feel about the party and why,
traits, what drives them, who they love and hate and why, money, fame, power, memories. `POST sway` records the
table working on them: persuade, intimidate, deceive and inspire need the roll's total and DC; bribe and gift need
coins. Their nature decides how far they move (greed for a bribe, bravery against threats, loyalty against turning
on their own side), a bad miss backfires, a threat leaves a grudge, a lie fades in 30 days, and they remember who
tried. Opinions between the sim's own people change what the sim does (who betrays whom); `toward: -1` turns
someone against another person.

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

### 5e table tools (GM page "5e table")

The sim knows numbers (heads in a lair, a person's power, days on a road, a market's prices); this part says what they
are at a 5e table, with the SRD's own numbers. Everything is GM-only; tell the players what you choose.

| Tool | What it gives |
| --- | --- |
| Stat blocks (`auto_life_5e_npc`) | A named person as the strongest SRD person of their class or role whose CR fits their power (a knight-born with power 12 is a Knight, CR 3; a weak one a Guard). Compendium id, CR, AC, HP, why. |
| Encounter tables (`auto_life_5e_encounters`) | A d100 table for a region (`*` for the whole world), or within some days of a place (default: 2 days around the party), from who is really out there: lairs (a quarter of their heads goes out), raiders and prowlers on the roads, and the patrols and caravans you could meet instead. Each row: its SRD stat block, how many, its XP, and how hard for the party (SRD 5.2.1 budgets). When the sim has 40 goblins out, it says so, and how many of them would be a fair fight. |
| Travel (`auto_life_5e_travel`) | A trip over the sim's roads at a fast, normal or slow pace (SRD travel pace and forced march): miles, days and hours per leg, closed roads, who is on each road now, and the kit's estimate of the chance a day of a hostile meeting. |
| Prices (`auto_life_5e_shop`) | The SRD's priced gear at a town's prices: each category follows its goods there against the same goods elsewhere (no iron after a siege: swords are dear). `POST 5e/buy` takes what the party bought out of the sim's stock. |
| Downtime (`auto_life_5e_downtime`) | Crafting, practicing a profession, recuperating, researching and training (SRD 5.1) at the town's prices. Research there turns up what the living world knows (news, leads, minds): you pick. |
| Standing (`auto_life_5e_standing`) | Each side's standing with the party on the -3..+3 faction scale, from the deeds you recorded, and for other sides what their named people really think of the party. |
| Dungeons (`auto_life_5e_dungeon`) | A dungeon's rank as a CR band, and each floor's monsters (the sim's own kinds and numbers) as stat blocks with XP and difficulty. A kind with no SRD match lists SRD suggestions in the band for you to link. |
| Links (`auto_life_5e_link`) | Which SRD stat block a side, kind, class, role, person or kind of band is. A monster side gets one only by its plain name (goblins are Goblin) or by your link: what a monster is belongs to your world, so it is never guessed. Bandit sides are the SRD Bandit and patrols are Guards until you link another. |
| Recap (`auto_life_5e_recap`) | Since the last session: the big news, your own records (Director log), the fights the party won (`auto_life_5e_fight`) and XP each. End the session to start the next recap there. |

Settings (`GET/POST 5e/settings`): `party` (the characters' levels), `pace`, `miles_per_day` (24: a sim travel day is a
normal-pace day), `encounter_scale`, and the kit's curves `power_cr`, `families`, `goods`, `rank_cr`, each changeable per
world. What is the SRD and what is the kit's guess is written at the top of `alexandria/srd5e.mjs`, and each answer says
where its numbers came from.

**Credits.** The 5e numbers and the names, CR and prices of monsters and gear come from the System Reference Document
5.1 (and the XP budget per character from SRD 5.2.1) by Wizards of the Coast LLC, licensed under CC BY 4.0
(`alexandria/data/`, built from Alexandria's own SRD module by `tools/make_srd_index.mjs`). No rules text is copied: the
full cards are in Alexandria's Compendium under the same ids. `GET 5e/credits` gives the attribution.

## Before a session: since last session, clocks, hooks

The short version, before, at and after the table: [docs/running-a-session.md](../docs/running-a-session.md).

On the Living world tab (always there; tools for Minerva):

- **Since last session** (`auto_life_since`): what is coming for the party (clocks at 3/4, beats due in two weeks,
  plots near striking), the few things that mattered (the same thing in the same town merged), town by town, and the
  clocks that moved. Press **Mark this session** when you sit down to play; the next look starts there.
- **Clocks** (`auto_life_clocks`): plots, arcs, monster risings, causes heating a town and your Director deadlines
  as 4, 6 or 8-part clocks named for what happens when they fill. Players see the ones that aren't secret.
- **Ready hooks** (`auto_life_hooks`): relics sides want, lost and plundered items, people with a claim on a seat.
  **What locals say** about a town (`auto_life_town_history`): its lore, changes of hands and big events.

## What players and the GM see

- **GM:** everything: `status`, `news`, `digest`, `arcs`, and can record deeds (`push`, `complete`, `learn`).
- **Players:** the date, and `news` / `digest` filtered by the sim: only events whose `vis` lets their party
  (`ALX_AUTO_LIFE_PARTY`, default `main`) or their own account know them. Secret plots stay GM-only until a party
  learns of them. With **News you approve** on, only what the GM showed (`GET/POST news/review`). From
  `plots`, only the leads their party found (the GM gets every plot, `plots/here` and `POST plots/add|lead|find|expose|drop`).
- **Minerva and players' assistants** get MCP tools (`auto_life_news`, `auto_life_digest`, and for the GM
  `auto_life_status`, `auto_life_arcs`, `auto_life_push`). They read what the sim did; they never make world state up.

## Tests

`bash test.sh` (at the repo root) runs `alexandria/test/` with Node 22+, against a real sidecar it starts itself.
