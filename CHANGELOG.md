# Changelog

Versions are this repo's tags (`v0.6.0`); Alexandria's Admin → Code mods checks them for updates.

## 0.8.0 (unreleased, work in progress)

The living world at a 5e table (plugin `srd5e`, GM page **5e table**, ten `auto_life_5e_*` tools for Minerva). Kit
side only: no game system in the engine or the sidecar's sim.

- **Sidecar table view** (`server/life_table_view.gd`, `/w/<id>/table/...`): threats (lairs, bands on the move,
  risings) by region or around a place, a route leg by leg with who is on it, a dungeon's floors with the kinds and
  heads on each, people with power and class, each side's feeling about a party, and `take` (the party's purchases come
  out of a market's stock). `market` also gives each good against the same good in every market (`goods_relative`).
- **5e rules** (`alexandria/srd5e.mjs`): stat blocks for named people by power, class and role; monster sides by plain
  name or the GM's link (never guessed otherwise); d100 encounter tables from who is out there, with XP and difficulty
  for the party (SRD 5.2.1 budget); travel pace and forced march; SRD gear at a town's prices; downtime; standing on
  -3..+3; dungeons stocked by CR band; the session recap with XP.
- **SRD data** (`alexandria/data/`, CC BY 4.0, credited): the numbers, and a name/CR/price index of the SRD 5.1's 334
  monsters and 237 priced items, built from Alexandria's own SRD module by `tools/make_srd_index.mjs`. No rules text.

## 0.7.0 (unreleased, work in progress)

On main to build on; not ready for a live table yet.

The living world gets an LLM architect, and Minerva can read and sway NPC minds (needs Alexandria with `d.ai` for
code mods; stacked on the Director).

- **People you play** (kit feature `played`, `LifePlayed`; `GET played`, `POST play|release|deed|answer`, tool
  `auto_life_played`, "People you play" on the Living world page): the GM takes an NPC; the sim then never acts for
  them, and answers what the GM says they did (unrest, opinions, feelings between sides, someone setting out after
  them). A meeting like that is the GM's scene, never an off-screen death. Towns that call on a lord the GM plays ask
  the GM. Tests: `test_played.gd`, a bridge test.
- **Small things happen** (kit feature `chances`, `LifeChances`): good, bad and odd town events mixed from scene, cause
  and twist, about 900,000 combinations; feel sliders `events` and `luck`; `POST chance` and "Make something happen".
  Test: `test_chances.gd`.
- **The Director's `lair`**: put monsters or bandits in a place (a dungeon opens), with undo.
- **The builder** works from a picture alone with places and lore by hand, sets the first day, gives monster and bandit
  sides their lairs, picks everyday events, and paces wars so towns don't change hands every two weeks. Names can be
  given name first (`names.order: "given_first"`).
- **News in plainer words**: "Karand: boom (active)" reads "Good trade comes to Karand"; sides with plural names take
  plural verbs.
- **The world learns from your recap** (`alexandria/recap.mjs`, `POST standing/suggest`, GM only): "Suggest from the
  last recap" on the Living world page reads the last recap you approved and fills in the "What the party did" rows.
  It records nothing by itself; names the world doesn't have are listed, and deeds already recorded are left out.
- **Long stress runs** (`tools/stress.gd`: a busy GM and an Architect acting alone, for years of world time, every
  act, undo and day checked) and what they found: one lord leads a side and serves it, whoever moves them
  (`test_crowns.gd`); a death taken back gives back the crown, the inheritance and the killer's good name; widows
  may wed again; an empty seat is filled in two weeks; no wars on or with fallen sides; a side with a town is alive;
  groups the world made go home after 60 quiet days (`causes_rules { rest_days }`); news reads as sentences, stale
  lines give way in a budget, and the Architect's reasons stay out of it; a world dropped from the sidecar's memory
  is freed (each reload used to keep 12 MB and more).
- **Live edits you can undo, with a reason** (PR on top of the GM tools): every Director change is logged with who
  made it (gm, architect, minerva, world) and an inverse; `POST director/undo { id, why }` applies it as news the
  world adapts to (revived, back to the old side or owner, a goal stopped). A death takes `by` (the killer is
  remembered and hated by the dead's friends) and its why says how. Architect mode **custom** with per-kind
  `allow` ticks; Architect moves can be undone (`architect/moves/<id>/undo`), and its prompt lists the GM's hand
  edits and the moves taken back. Pages: Undo + reason on both logs, "killed by" on a death. Tests: `test_undo.gd`,
  a bridge test for custom mode and undo.
- **The Architect** (plugin `architect`, `alexandria/architect.mjs`): looks every few days, summarises for the GM with
  adventure hooks, and steers through the Director with the GM's story notes. Modes off, suggest, half (default),
  auto; big moves wait for the GM; it can never force past the world's protections.
- **Minds and sway** (plugin `minds`, kit `LifeMinds`): sidecar `mind`, `sway` and `brief`; tools `auto_life_mind`,
  `auto_life_sway`, `auto_life_architect`. The house rule's assistant text is now always on.
- **The kit's own dice use the engine's LifeRng** (`LifeKitDice`): people names and picks, old age, arc drivers and
  fate-bound rolls are seeded by an FNV-1a 64 key instead of Godot's `hash()` and `RandomNumberGenerator`, so a port
  gives the same results. This changes those results once for every world (same seed, other names and rolls).
- **News you approve** (plugin `review`, off by default): players hear living-world news only after the GM shows
  it (Living world tab, or Minerva's `auto_life_news_review`). Sidecar `events?place=*`: what players could hear
  anywhere, for that list.
- **Conspiracies with leads** (kit feature `conspiracies`, `LifeConspiracies`; plugin `plots`, on by default): hidden
  plots with a leader, a goal (kill, take, rebel, turn, steal), members and a day they are ready. They recruit nearby
  people by bribe, blackmail or talk, each recruit leaves a lead in a town, and the GM hears of the leads where the
  party arrives. Found leads raise exposure and go in the players' leads ledger (Board); at full exposure everyone
  hears and the target's side turns on the plotters, otherwise it strikes through the Director. Sidecar `plots`,
  Director page section, tool `auto_life_plots`.
- **Causes and groups** (kit feature `causes`, `LifeCauses`; plugin `causes`): events heat a cause in a town; where it
  burns, the people it fits form a group under an ambitious leader. Defend and protect groups stand guard (the
  town's guards grow), revenge groups go after their target through the Director, rebel groups stir unrest; members
  grow close and colder to their foe. Groups end won, lost or leaderless. Optional balance rule (`causes_rules
  { dominance }`) sparks a league against a side that holds too much. Sidecar `causes`, Director page section, tool
  `auto_life_causes`.
- **Feel sliders** (kit feature `macros`, `LifeMacros`; plugin `feel`): Lives matter, War, Chaos, Gossip, Groups,
  Monsters. Each scales several engine rules through its own settings (base x slider ^ power) and sets a knob of
  its name; at 1 every rule is what it was. A world's own setting slider for a rule wins. Living world tab section,
  sidecar `macros`, tool `auto_life_feel`.
- **Fixes from a GM run inside Alexandria:** places can be named in any case or by the Alexandria town (`?place=Millbrook`),
  and a wrong one lists the places; the first visit to a town tells the GM what happened there before the party came;
  players' news no longer comes up empty right after a restart; linking or building a new world clears the old world's
  visits, prices and Architect briefs, and the Architect no longer waits weeks after one; the Architect won't give
  someone a goal they already have; the Director's log says "go to Millbrook"; "GM", not "DM", in what Alexandria shows.
- **Fix:** assistant tool paths start with `/codemods/...` (Alexandria gave "World not found" for every write tool).

From the research report "Auto Life for the Game Master" (2026-12-30), five pieces for the GM:

- **A soak test and a slider sweep** (`tests/test_soak.gd`, `tools/sweep.gd`): 60 days of the big continent through
  the sidecar, checked every day (no one dead comes back, plot and group members are real people, money is a number,
  places are real), what the GM and a party are sent has no engine stand-ins, alarms for a world that goes quiet, one
  side holding 90% of towns, groups ending at once, or too much news a day; two worlds from one seed match after 30
  days, and the day-30 fingerprint is kept in `tests/data/golden.json` (`GOLDEN_UPDATE=1` writes it again). The sweep
  runs each feel slider low and high and prints a line per run.
- **Fix:** the engine's `PLACEHOLDER` marker no longer leaves the sidecar in `text_ids` or `tale`.
- **Fix:** the War slider did nothing where sides march on their own schedule (every side on the continent); it now
  scales a side's own `march_every` too (slider `faction_scales`, from the data's value).
- **Ready hooks and town history** (kit `LifeHooks`): relics sides want and don't hold, notable items lying where
  their owner fell or kept as plunder, and living people whose blood claims a seat someone else holds. "What locals
  say": a town's lore, every change of hands, the big events there. Sidecar `hooks`, `history`; tools
  `auto_life_hooks`, `auto_life_town_history`; "Ready hooks" on the Living world tab.
- **Clocks and since last session** (kit `LifeClocks`): plots (striking, found out), arcs, monster risings, causes
  heating a town and GM deadlines as 4, 6 or 8-part clocks; the GM marks a session and "since last session" shows
  what is coming for the party, the news that mattered (merged, ranked), town by town, and the clocks that moved.
  Sidecar `clocks`, `since`, `session`; tools `auto_life_since`, `auto_life_clocks`; both on the Living world tab,
  and players see the open clocks on the board.
- **The party's standing** (kit feature `standing`, `LifeStanding`; plugin `standing`): -50..50 per side in bands
  from hunted to revered, moved by deeds the GM records (minor, major, huge; small deeds only go so far; a side's
  enemies at war feel the opposite by half), every change with its reason; weak standing fades; sides that hate the
  party send hunters or put a price on it, sides that admire it send offers (news for the GM). Sidecar `standing`;
  tool `auto_life_standing`; the after-session form on the Living world tab; players see bands on the board.
- **Groups take land and become realms** (`LifeCauses` step 5): a rebel or conquer group strong enough against its
  home town (members x 8 men x the Groups slider, against guards x fort + a fifth of the town's side's army) demands
  the town: news for everyone, and an "uprising" clock. Two weeks on, if still that strong, the dice decide: the town
  goes over and the group becomes a realm there ("Free Millbrook"; its leader the lord, at war with the old side), or
  it is crushed. Only towns of who the cause is against; world rules (`found`, `war`) can forbid it;
  `causes_rules { land: false }` turns it off. The Director page shows a group's strength against its town.
- **Magic in the world** (kit feature `magic`, `LifeMagic`, and a Magic feel slider): some wild places, caves, sites
  and relic places hold old power (arcane, fey, holy, infernal; level 1..5, how many and how strong follow the
  slider); a held relic makes its place holy (a light side) or infernal. Auras stir now and then (news from the kit's
  own table) and grow when they stir often. At the table: the aura at or near a place and a spell's misfire chance
  there (a d20 of N or less), and a misfire roll on the kit's own table (the 5e SRD has none). Strong auras are ready
  hooks. Sidecar `magic`, `misfire`; tool `auto_life_magic`.
- **Three clues** (the Alexandrian's Three Clue Rule): a plot with fewer than three leads left for the party to find is
  flagged on the Director page and in "since last session".
- **The Architect over two months with a real model** (free Nemotron 3.5 Super, continent, half mode, a look every 14
  days): 4 looks, no errors, summaries grounded in the news. Two fixes from it: a move already waiting for the GM is
  not queued again (it had asked to press the same front five times; the GM is told "n already waiting"), and a
  misspelt or named id ("aleel_rosell", "Corila") is mended to the id it plainly means (one or two letters off, no
  other id as close) before the world sees it.
- **Dooms wait for the GM** (`POST dooms {hold}`, `POST doom {id, go}`, Minerva's `auto_life_dooms`, a box on the
  Fronts card): with hold on, a plot about to strike or a group about to rise for its town stops at the brink until
  the GM lets it happen or holds it back (the plot drops back to three quarters, the group backs down). A doom the
  world moved past (the plot ended, another side took the town) leaves the list. Off by default; nothing changes in
  the world's state until the GM turns it on. The prep sheet lists what waits.
- **The Architect leaves waiting dooms alone.** In a real free-model run with dooms held, it saw two plots "ready to
  strike" and asked to kill their targets another way. It is now told what waits for the GM's word, and a move that
  cites a waiting doom, or is a kill by its plotters or on its target, is dropped (the GM's note says so).
- **The hunt has a face.** From Wanted 2 a side's bounty goes to a named hunter (its best fighter, else a sell-sword),
  named in the news, the standing table and the prep sheet; a side hunting the party is a front card ("bounty, squads,
  taken on sight" as portents, the hunter as its cast), and "a portent comes true" makes the hunt a step worse.
- **Locks.** The GM locks a person or a town (Living world tab, `POST lock`/`unlock`, Minerva's `auto_life_lock`):
  the world can't kill a locked person or ruin a locked town, "only the players can" leaves it to the table, and the
  Architect is told who is locked and its moves to kill them are dropped. Locks live in the world's state, so they last
  through saves and rewinds. New and older table worlds get world rules (`canon`) switched on, empty. Fixed on the
  way: a Director death with `force: true` on a protected person said it worked but the engine's own check stopped it;
  a forced death now goes past the rules, and a death that still doesn't happen says so. A world saved before world
  rules were on no longer breaks when they are. Golden fingerprint refreshed (the state now holds the canon section).
- **Minerva finds the living-world tools from plain words.** Asked "make sure X can't die before the finale" with the
  free model, Minerva wrote a house rule instead of a lock: Alexandria offers about 16 of its 300 tools per message and
  the lock wasn't among them. The house rule now names the words (prep, threat, doom, wanted, protect, alive, "can't
  die", plot armour, lock...) that bring in auto_life_prep, fronts, lock, dooms and standing, and tells Minerva to lock
  rather than write a rule. The next ask made a lock card, and approving it locked the person. A name no one in the
  living world has is refused with "nothing was locked". A bridge test keeps the rule inside Alexandria's limits
  (24 words, 12 tools), past which Alexandria refuses the whole house rule.
- **A few cards at a time.** At most 5 Architect cards wait for the GM; past that the model is told to make only small
  moves, and a big move that would wait is left out (the GM's note says how many).
- **Old Architect cards expire.** A card waiting for the GM expires when its front can no longer be pressed, when it is
  a copy of an older card, or after 28 world days; it moves to the Architect's log with the reason, so "Waiting for
  you" only holds moves that still make sense.
- **Soak with the GM at the table** (`SEED=n DAYS=n` on `tests/test_soak.gd`): every 10 days a deed (a crime every
  other time), a portent and a session mark; every 30 days dooms held and answered and a famous person locked (a
  locked person who dies is a problem); and the text scan reads fronts, pacts, magic, standing, rumour tables,
  "Meanwhile..." and the prep sheet too. 20 seeds x 60 days and 4 seeds x 365 days clean. The year-long runs found
  groups "winning" within two days against monster sides that died out and came back: a side must now stay beaten a
  week before a group against it has won, and new followers a day from a group of their cause join it instead of
  starting another.
- **A model judge for the sliders** (`tools/judge.mjs`, `tools/chronicle.gd`; report item 18): the continent as is and
  with the sliders in `VALUES` are told as chronicles, and a model says which reads more like a world a GM could run
  a campaign in, asked twice with the order swapped (only an answer that holds both ways counts). First run, free
  Nemotron 3.5 Super, 45 days: "as is" beat War 2 both ways (it keeps the war swinging both ways).
- **Prep sheet** (the Alexandrian's campaign status document): one page before play with what is coming, since last
  session, the fronts, clocks, hooks, the party's standing (renown, rival, wanted) and the party's town's rumour table
  and "Meanwhile...". Copy or print it from the Living world tab; Minerva gets it with `auto_life_prep`. Sidecar `prep`.
- **Rivals and followers:** once the party is known in the region (renown tier 2), the world's most famous living
  adventurer or sellsword becomes their rival (GM news; the jobs the rival takes and finishes show on the GM's
  standing table; players hear the name). People who think well of the party (opinion 30+) and hold no seat are
  listed as might-join for the GM.
- **The world lights its own causes** (`causes_rules` `auto`, on in new worlds): a town taken lights "rebel against
  the new side" there, a monster or bandit raid "defend against the raiders", a levy or war tax "rebel against that
  side" at its seat. Plain causes that only name who is involved, so groups can rise in a world with no hand-made
  causes; the GM hears the talk turn and sees them like any other. Golden fingerprint refreshed.
- **The slider sweep takes seeds and writes a CSV** (`SEEDS=7,8,9 CSV=sweep.csv`), counts groups and auras, and
  sweeps the Groups, Magic and Monsters sliders too. **It found the Magic slider did nothing in a living world**
  (auras were placed once, at the Magic level the world was made with): moving it now wakes or fades the world's own
  auras (never hand-set, relic or patron ones). Aura share 0.08 x Magic (was 0.06, too few to tell levels apart).
  Golden fingerprint refreshed.
- **Groups merge, split and spread** (causes steps 5b-5d; Pathfinder kingdoms, Imperator and Qud's spreading
  rebellions): two groups of one cause within a day of each other join (16 at most); a member of a group of six or more
  who has come to dislike the leader may split off with those who like them better; a group that takes a town lights
  its cause in the old side's towns within two days. Each is news everyone hears; `causes_rules` turns each off.
- **The Architect presses fronts:** its brief lists the fronts (id, impulse, next portent, doom), and it may make a
  "front" move (a portent comes true) for one of them instead of starting a new threat. Never for wars; always a big
  move (waits for the GM in half mode); the dry run shows it too.
- **Patron pacts** (kit `LifePacts`, feature `pacts`; Stellaris's patron pacts, ideas only): a cult group may bind
  itself to a power (arcane, fey, holy or infernal; who it is stays the GM's). Secret ranks deepen with time (60,
  180, 360, 600 days by default; Stellaris uses years): bolder (+25% strength per rank when it demands land), the
  patron's mark (an aura of its kind at home), strange lights (everyone there sees), the patron calls in its due. Each
  month someone may go missing at the home. Too few members and the pact breaks, angrily. A secret 4-segment clock;
  on the Director page; sidecar `pacts`; tool `auto_life_pacts`. Golden fingerprint refreshed (new state section).
- **"Meanwhile..."**: what reached the party since the last session mark, up to 7 lines, the same news merged, oldest
  first, as the party heard it (and only what the GM showed, with "News you approve" on). On the players' board, and
  for the GM to read aloud or copy under "Since last session". Sidecar `meanwhile`; tool `auto_life_meanwhile`.
- **Town folk** (Kingdom Come: Deliverance): a deed done in a town moves how its commoners, soldiers or merchants see
  the party (-10..10: hostile, wary, neutral, friendly, warm); a crime there sets its soldiers against them. Merchants'
  feeling moves the town's prices for the party, 1% a point, through the shop price hook. "Town by town" on the GM's
  standing table; deeds take `where` and `folk`.
- **Renown** (Bannerlord's clan renown): one score for the party across the world, 2/8/25 per deed by size, good or
  bad. Tiers at 50/150/350/900 (known where they've been, in the region, famous, legendary), news for the GM; fades 2%
  a month. On the GM's standing table and the players' board.
- **News budget** (`?budget=N` on events, kit `LifeNewsBudget`): at most N lines a day, a quarter from any one region,
  the same kind of news in a region on a day merged into one line ("and 3 more like it in Alane"). The players' board
  reads 6 a day and the GM's Latest news 8; "all" still shows everything. Tool `auto_life_news` takes `budget`.
- **Heat and Wanted** (Blades in the Dark's heat, Kenshi's bounties that run out): a deed marked "a crime" breaks the
  law of the side holding the town (or the target's side). Heat 1/2/4 by size; each 9 heat is a Wanted level (1 on
  notice, 2 bountied, 3 hunted by squads, 4 taken on sight), answered once a fortnight with an event (notices are
  public, the rest the GM's). Heat cools a point a week, a level drops after 60 quiet days. Players see a Wanted
  level once notices are up.
- **Rumour tables** (kit `LifeRumours`): a d6 or d8 for a town from what it has really heard. Each line is true,
  told wrong (the doer lost, the place moved, the numbers grown: the engine's word-of-mouth drift where the world has
  it, the kit's own keyed dice where not) or just talk (the kit's own table, filled with real names from around the
  town). The GM sees which; players get the lines only, for the party's town. Sidecar `rumours`; tool
  `auto_life_rumours`; "Rumour table" on the Living world tab.
- **Snapshots and rewind:** each "Mark this session" keeps a save (the last 5). The GM can take the world back to a
  mark, say after an off-screen turn they don't want; the next catch-up lives the days again with the same dice plus
  whatever the GM changed first. "Undo" puts back the world from before the rewind. Sidecar `snapshots`, `rewind`;
  tool `auto_life_rewind`; under "Since last session".
- **Dry runs and reasons on the Architect's cards:** "What would happen?" makes the move on the world, reads out the
  news and who dies or which towns change hands, and puts the world back exactly (sidecar `preview/<act>`). "No" takes
  an optional reason, and the Architect's next looks are told what the GM said no to and why.
- **Fronts** (Dungeon World, Sly Flourish; kit `LifeFronts`): the top three threats the world runs (plots, risings,
  groups set on a town or a person, wars), each with impulse, cast, next portents, doom and a stakes question; "A
  portent comes true" moves one a step on (logged in the GM's hand). Sidecar `fronts`, `front`; tool
  `auto_life_fronts`; on the Living world tab.
- **The Architect cites what happened:** its brief gives each news line an id and adds the plots, groups, clocks past
  half and the party's standing; every move must cite an id from the brief, and a move that cites nothing real is
  dropped (the GM's note says how many).

## 0.6.0 (unreleased)

The Alexandria code mod becomes a full super addon (needs Alexandria with code mod plugins, pages and the
`clockPassed`, `arrived` and `townPrices` hooks).

- **Pages:** a Living world tab for the GM on the Mods page (start or unlink the world, catch up, live days by hand,
  the kit's features, arcs, town matching, the job board, all news) and a News and jobs page for players.
- **Parts you switch per world:** News and rumours, Since you were here, Living markets, Job board, Arcs and fate.
- **Towns and places:** Alexandria towns match sim places by name or by the GM's choice (`places`, `places/map`).
- **Living markets:** shop prices in matched towns follow how dear the town is against the rest of the world (the
  sidecar's `relative`, a geometric mean so one scarce good can't pull the whole level), held to -30%..+60%.
- **Names, not ids:** news, digests and jobs say "Old Fort", not `old_fort` (the id text stays in `text_ids`).
- **News travels:** players hear only what has reached the party's town (gossip, or travel time x news speed) plus
  what was told to them; the GM still sees everything.
- **Since you were here:** arriving in a matched town tells the GM what happened there since the last visit.
- **Job board:** `jobs` route and the `auto_life_jobs` assistant tool.
- **Clock:** syncs on Alexandria's `clockPassed` hook at once; the fallback timer is now every 30 minutes.
- **Health:** Admin → Code mods shows whether the sidecar is up and how many worlds it holds.
- **Sidecar:** `places`, `market` and `jobs` requests; idle worlds leave memory (`LIFE_IDLE_MINUTES`,
  `LIFE_MAX_LOADED`).
- `codemod.json` names its source repo, the parts it needs (`clock`) and uses (`shop`, `travel`), its plugins and pages.

## 0.5.0

The kit as an Alexandria code mod with a Godot sidecar: link, sync with the world clock, news and digest by who may
know, arcs and the GM's levers, MCP tools.
