Regenerate from the repository root with Python 3 (standard library only):

```sh
python3 tools/gen_thresholds.py
python3 tools/gen_vendor.py
python3 tools/gen_recipes.py
python3 tools/gen_trainer.py
python3 tools/gen_sources.py
python3 tools/gen_tools.py
luacheck .
tools/typecheck.sh
for s in tests/*_spec.lua; do luajit "$s" || exit 1; done
```

## Pins

`python3 tools/bump_pins.py` moves each pin to its newest upstream and prints what moved, or
nothing when all are current. `.github/workflows/refresh-data.yml` runs it daily, regenerates,
runs the specs and opens a pull request; a scheduled run that fails is re-run once ten minutes
later by `retry-refresh.yml`, and one that fails again opens the issue "Data refresh failed", or comments on it while it is open, and the next passing run closes it.

| Pin | In | Newest upstream |
| --- | --- | --- |
| `BUILD` | `gen_thresholds.py` | highest 1.6x build of `wow_classic_beta` on wago.tools (`tools/latest_build.py` prints it) |
| `TEACH_BUILD` | `gen_thresholds.py` | highest 1.1x build of `wow_classic_era` on wago.tools |
| `PT_COMMIT` | `gen_vendor.py` | last LibPeriodicTable commit that changed the Tradeskill file's bytes |
| `FDB_TAG`, `FDB_ASSET`, `FDB_SHA256` | `fdb_pin.py` | newest `data-v*` release of fitzforge/polestar, with the zip asset and the checksum its `SHA256SUMS` states |
| `CLASSICDB_COMMIT` | `gen_trainer.py` | moved by hand only: a waiver in `AGENTS.md` |

`SOURCE_DATE` is set to the day a generator pin moved. The Blizzard UI source pin in `forever_sim/fetch.py`,
moved with forever-core, and the annotation revision in `typecheck.sh` are test inputs, moved by hand
with the addons that share them.

## Refresh guard

The refresh regenerates every `Data` file from moving upstreams, so `.github/workflows/refresh-data.yml`
diffs what it built against what was committed before it snapshots and moves the pins:

```sh
luajit tools/data_dump.lua Data data.jsonl
python3 tools/check_refresh.py --old <data-dir> --new <data-dir> --fdb <forever-db.zip>
```

`data_dump.lua` loads the six generated files with a stub namespace and writes one JSON line per record the
player could lose: each recipe's thresholds, a craft's reagents and output, a trainer row (fee and required
skill), the trainers who teach a recipe, a profession's rank trainings and the quests and books that teach a
rank, which trainer trains which profession, a recipe's teaching scroll, a scroll's named drops and
world-drop marking, the gathering skill that yields a reagent, the reagents creatures carry, a vendor price,
a bundled pattern seller and side, the limited-stock vendors, and a node's required skill. `check_refresh.py`
exits 1 on a regression: a record
lost, a fee, threshold or price zeroed, a reagent, trainer, drop or stock entry dropped. Gains, moves and
changed fees, chances, prices and requirements are only reported. forever-db, pinned in `tools/fdb_pin.py`,
is the second source only where it has facts: it records quests, so a lost rank quest prints its forever-db
record, and every other kind says it carries nothing. `python3 tools/check_refresh_test.py` runs its rules
and its dump.

When the game itself made a change the guard calls a regression, such as a recipe whose reagents the client
swapped, the refresh lands by hand: run `bump_pins.py` and the generators, run the guard against the committed
`Data`, and show in the pull request the client's own rows at both builds (the wago.tools DB2 the generator read)
that make the change. Once that data is on `main` the scheduled refresh diffs against it and passes.

## Generators

The generator pins one Forever build (`BUILD`), caches downloads in `tools/.cache/`,
and writes sorted `Data/Thresholds.lua`. Use `--refresh` to download again or
`--offline` to require cached sources. The header date identifies the selected
source snapshot, so repeated runs are byte-identical.

That build's `SkillLineAbility` supplies yellow and grey; green is the floored
midpoint of yellow and grey. Its `MinSkillLineRank` is the orange only where it is a
real value inside the range: Forever leaves most at the placeholder 1, and where it
moved a recipe's yellow and grey from Classic Era's (`TEACH_BUILD`) it often kept
Classic's minimum, which then sits too high or above yellow (issue #107). Such a row
takes the same build's pattern or recipe requirement (`ItemSparse`, `ItemEffect`,
`ItemXItemEffect`) when it is at most yellow, leaving out a pattern the client flags
deprecated (`Flags_0` 0x10: "Deprecated Recipe: ...", "... OLD"), which nobody learns from; else a stale minimum moves as far as
its range did; else the row keeps the placeholder 1 and the learn requirement
(`Core/Plan.lua`'s `LearnSkill`) gates the recipe at runtime. A replaced client value
is named in the row's comment, and every emitted row is ordered. `SkillLine` discovers professions and child
lines, `SpellName` supplies comments, and `SpellEffect` excludes gathering abilities.
`Model.Get` returns unknown for a contradictory row, including one a live grey
threshold makes, so displays and plans cannot use it.

A recipe the game retired is left out, and so is out of every other `Data/` file: `RETIRED` in `gen_thresholds.py`
lists each with the build that retired it. `ItemSparse` is partial (about 40% of `Item` rows have no `ItemSparse`
row, many live patterns among them), so a missing row alone does not mean an item is gone; an item that leaves
`ItemSparse` between pinned builds does. Forever 70425 retired the Tinkerbox schematics and the Tinkerbox that way.
The run fails if a later build brings back an item that teaches or makes a listed recipe, so it gets reviewed.

Coverage prints per skill line, including skipped/duplicate rows and missing
names. Gathering abilities and test professions are excluded. Shared recipes
count once per profession but occupy one output key. DB2 download/schema failures
leave existing output untouched.

`gen_vendor.py` writes `Data/Vendor.lua`: unit prices (`BuyPrice / VendorStackCount`
from the same build's `ItemSparse`) for the items in LibPeriodicTable-3.1's
`Tradeskill.Mat.BySource.Vendor` set (pinned commit, LGPL-2.1), since which items
vendors sell is server data the client doesn't ship. Listed items missing from the
build are reported and skipped; a stack count below one fails the run. It also emits
recipe pattern sellers from condition-free `npc_vendor` and `npc_vendor_template`
rows whose `creature_template` has a world spawn, using the client's
`FactionTemplate.FriendGroup` for Alliance, Horde or both. Recipe items with a
`MinFactionID` are excluded. It shares the build pin and cache with `gen_thresholds.py`.

A recipe with no skill range in the build (`TrivialSkillLineRankHigh` below
`TrivialSkillLineRankLow`) never gives a skill-up and gets no row, so the addon shows `?` for it. Equal
bounds are a real range with no yellow or green band (orange below the value, grey from it), as the
smelting recipes have, and get a row; a profession ability or placeholder with equal bounds is not
craftable and still gets none.

`gen_recipes.py` writes `Data/Recipes.lua`, using only spell IDs already present in
the same-build `Data/Thresholds.lua`. `ns.ProfessionSkillLines` names every profession the
build has, including the gathering ones with no skill-up recipe. `ns.ItemGear` holds each crafted
item's required level, class and subclass (its armour or weapon type), inventory type (its slot) and
`AllowableClass`, from the same build's `Item` and `ItemSparse`; the gear view filters that with
`Core/Gear.lua`'s class proficiency table (the client's `SkillRaceClassInfo`). `ns.RecipeScrolls`
holds, per recipe spell, the pattern or recipe item that teaches it and the skill that item asks for,
from the same build's `ItemEffect` and `ItemSparse`: where the client's `SkillLineAbility` orange sits
at its placeholder 1, this is the recipe's real learn requirement. `ns.RankBooks` holds the profession ranks a book teaches
(Forever's Expert First Aid, Cooking and Fishing): the rank spell (`SpellEffect` SKILL or SKILL_STEP, tier in
its base points), the spell that learns it (LEARN_SPELL), the item that casts that (`ItemEffect`) and what the
book asks and costs (`ItemSparse`). The route reads a rank from a book only where no trainer teaches it. It imports the threshold generator's build,
snapshot date, cache and profession discovery; run thresholds first when changing
builds.

`ns.ScrollAbilities` records `ItemSparse.RequiredAbility` on teaching items, joined through `ItemXItemEffect`
and `ItemEffect` to the recipe directly or through `SpellEffect`'s LEARN_SPELL. The requirement is on the
pattern, so the crafted item's use restrictions do not affect learning. Trainer recipes such as The Shatterer
have no equivalent client DB2 prerequisite. `gen_trainer.py` keeps `npc_trainer`'s recipe-to-NPC sets and
writes `ns.TrainerAbilities` from the pinned CMaNGOS dump. The spell comes from `creature_template.TrainerSpell`
or a specialisation quest's `RewSpell` and its finisher in `creature_involvedrelation`. Engineering membership
renewals also identify a trainer by the membership card they award.

All six generators accept `--offline` and `--refresh`. To verify the data
is fresh and reproducible:

```sh
python3 tools/check_generated.py --offline
```

It regenerates all six `Data` files in a scratch copy, fails if any differs from the
committed file, then regenerates again and fails if any is not byte-stable.

`gen_trainer.py` writes `Data/Trainer.lua`: base trainer fees for recipes with
thresholds, from the pinned CMaNGOS classic-db `npc_trainer` table (GPL-3.0). It reads
the dump by the column names in its own `CREATE TABLE` (`dump_tables`, which
`gen_sources.py` shares), and a row whose value count differs fails the run. Its
rows name teaching spells; Classic Era's `SpellEffect` (LEARN_SPELL) maps them to
recipe spells, since Forever's client leaves the teaching spells out.
Specialisation-gated rows are skipped, and fees recorded at a trainer in game win.
The same rows say which trainers teach each recipe: `ns.TrainerSets` holds each distinct list of
trainer NPCs once and `ns.RecipeTrainerSets` names a recipe's list, so a route goes to a trainer
who lists that recipe rather than any trainer whose rank cap covers it (#722). A character level a
trainer asks for a recipe, where one asks above 0, is in `ns.TrainerLevels`.
classic-db's required skill is Classic's: where Forever moved a recipe's yellow and grey
together from Classic Era's, the requirement moves as far (Forever moved its patterns'
requirements that way for all but a few recipes both clients teach by pattern), never below 1. It also writes `ns.TrainerRanks`: each profession rank a trainer teaches (the
taught spell's `SKILL` effect gives the skill line and the new cap), with fee,
required skill and level. Ranks that come from books are absent (`gen_recipes.py` writes `ns.RankBooks`); a rank a
quest teaches is in `ns.RankQuests`, from classic-db's `quest_template`, where a quest's `RewSpell` or `RewSpellCast`
is a rank spell or learns one (Triage, Clamlette Surprise), with the quest's required skill, level and side. `ns.TrainerInferred` keeps classic-db's
requirement for each one the range rule moved, so `/skillup trainers` can show which a trainer confirmed (#124).
`SEEN_REQUIREMENTS` caps a requirement at the skill a player crafted the recipe at, such as 110 for Bronze Warhammer
(#123). A lowered requirement remains in `ns.TrainerInferred` for trainer verification.
`TRAINER_REQUIREMENTS` holds exact skill requirements, each added with its source and a test. A trainer
window can confirm a requirement. `/skillup trainers` lists the misses and `/skillup export trainers` prints them.
An exact value can raise or lower the bundled requirement and is excluded from `ns.TrainerInferred`.

`gen_tools.py` writes `Data/Tools.lua`: the carried tools each threshold recipe needs, from the same build's
`SpellTotems` (a tool item, or a `TotemCategory` such as Runed Copper Rod) joined to the items `ItemSparse` gives each
category. A better tool of the same category type and a superset mask (a Runed Silver Rod for a Copper one) is listed after
the cheapest. The client names a recipe's tools only for a recipe the character has learned; this table lets the shopping
list include a rod for a planned recipe not yet learned (#1227).

`gen_sources.py` writes `Data/Sources.lua`: what neither QuestieDB nor AtlasLoot holds about
where recipes come from, from the same classic-db dump. Who sells a scroll or a reagent, the
quests that reward one, which scroll teaches which recipe and every NPC's name, side and place
are not generated: the addon reads them in game from the player's QuestieDB and AtlasLoot.

Scroll items (`item_template` class 9) are those that teach a recipe through Classic Era's
LEARN_SPELL effects, as trainer spells do. For each, `ns.ScrollDrops` keeps the three likeliest
creature drops from `creature_loot_template` (following `reference_loot_template`), and
`ns.WorldDrops` marks the world drops: scrolls more than 100 creatures drop, or that only
reference tables no creature reaches hold.

Loot chances follow the rules the dump is written for. An item outside a group and every
reference rolls on its own; the items sharing a `groupid` give one of them, a chance of 0
being an equal share of what the others leave. A reference's `groupid` names the one group
of the referenced loot it rolls (0 for all of it) and its `maxcount` how many times. Read
that way no group in the dump sums past 100; one that does fails the run.

`ns.ProfessionTrainers` lists each profession's trainers with the rank caps they teach
(their `npc_trainer` rank spells); a trainer of one rank does not teach another. Where a trainer stands, and whether your side can use it,
comes from QuestieDB.

`ns.GatheredBy` maps reagents to the gathering profession that yields them at least
10% of the time: herb and mining nodes (`gameobject_template` chests whose `Lock`
needs the skill), `skinning_loot_template` and `fishing_loot_template`, with reference loot
expanded. Rarer finds (gems in veins) are left out. A reagent several skills yield keeps
the lowest skill line (Herbalism, Mining, Fishing, Skinning); the pinned data has no overlap.

`FOREVER_NODES` lists the herb and ore nodes new in Forever, which classic-db lacks: each node's skill from Wowhead's
Forever tooltip and the item it yields from the Warcraft Wiki, with the links beside it. Its rows join
`ns.GatheredBy`, `ns.NodeEntrySkills` and `ns.NodeSkills`. A node no source gives a skill for gets no row.

`ns.LootedFrom` marks reagents at least three creatures drop directly at 10% or more, and whose
`item_template` class is Reagent, Trade Goods or Miscellaneous. A shared reference pool is skipped:
it holds potions and world drops, not a beast's own parts. A reagent Herbalism or Mining gathers from
a node stays behind that profession; a reagent creatures carry is loot anyone can get, even when
skinning or fishing also yields it, so cloth is free on a Tailoring or First Aid route in gather
mode. Anyone can kill a creature, so these count as gatherable for every character with no profession
needed.

`ns.LimitedStock` keeps, per item, the vendors whose `npc_vendor` row has a `maxcount` above zero, so
the route can say the nearest seller's stock is limited rather than imply the whole reagent list can be
bought at once.

`ns.NodeEntrySkills` maps a herb or ore node's gameobject entry to the gathering skill and rank it asks for: the
node's `gameobject_template` lock (`data0`) joined to the client's `Lock` DB2, or its `FOREVER_NODES` row (WFA-28
waivers in `AGENTS.md`). The tooltip reads the entry from the object's GUID, which every client language carries.
`ns.NodeSkills` keys the same by locale and exact name for tooltips without a GUID. Localized names join
CMaNGOS tbc-db `locales_gameobject` to those same entries. Its locale dump has no ptBR names or entries
for the two Forever-only nodes. A lock asking no skill (quest plants) is left out, as is a name shared
by nodes asking different skills within one locale.

The recipe generator joins `SkillLineAbility` to `SpellReagents` and base-difficulty
`SpellEffect` rows. A recipe's optional `cooldown` comes from the longer of `SpellCooldowns`
`RecoveryTime` and `CategoryRecoveryTime` on its base-difficulty row, in whole seconds when above zero.
Reagents are sorted by item ID and repeated slots combined.
Missing or unresolved reagent rows are omitted, never converted into free recipes.
Conflicting memberships, reagent rows, outputs or names fail before replacing the
generated file. Output quantities are mean yields from `EffectBasePointsF`; zero
create-item amounts become one, and `Variance` validates that random yields do not
cross the minimum. Scaled or unsupported outputs fail for review. Permanent
enchants and summoned campfires have `output = false`; absence of create-item data
alone does not establish a non-item output. A valid live schematic takes precedence.

`ItemSellPrices` includes positive `ItemSparse.SellPrice` values for bundled recipe
outputs only. Missing ItemSparse rows are reported and have no bundled value.
`RecipeNames[skillLine][name]` uses exact `SpellName.Name_lang` strings from the enUS
export; ambiguous names map to `false`, including ambiguity between old and new
recipe variants. Name matching is a trainer fallback; other client locales need a
verified spell ID. Counts, omissions and file size print on each generation.

Runtime consumers filter `RecipeData[recipeID].skillLine` by the skill line
`ns.ProfessionSkillLine` (Core/Core.lua) resolves from the open profession's name.
These are parent skill-line IDs: First Aid 129, Blacksmithing 164, Leatherworking
165, Alchemy 171, Herbalism 182, Cooking 185, Mining 186, Tailoring 197, Engineering
202, Enchanting 333, Fishing 356 and Skinning 393; expansion child lines 2937–2948
are not recipe filters. Guard unavailable profession info and filter learned
recipes before building a route snapshot. `snapshot.skill` and `snapshot.target`
must use the same effective-skill coordinates (base plus modifier); `Core/Plan.lua`
is the one caller, and hands everything on in base skill with the trained cap applied. Shopping uses segment `crafts`, the ceiling of accumulated
expected crafts, and subtracts owned items once. Unknown reagent arrays contribute
no shopping rows, so only use priced route segments for a complete list.

## Screenshots

`docs/screenshots/*.png` are mocks rendered from the client's own UI art, not in-game captures. Regenerate them from the repository
root with:

```sh
python3 tools/screenshots.py
```

It needs Pillow and the shared `wowmock.py` in the sibling `forever-core` checkout.
Set `FOREVER_CORE` to that checkout if it is in another location. Art and fonts come
from wago.tools for the pinned Forever build and are cached under
`~/.cache/wowmock/`. Every number drawn comes from `Data/*.lua` through a port
of `Core/Model.lua`, or (route, tracker, trainer and reagent scenes) from the addon's own Lua run
under `luajit` with the client stubbed; only the scene's state (skill, bags, auction prices) is chosen
in the script. Repeated runs are byte-identical. `SCALE` (default 2) sets the
render scale.

## Shared tooling

`tools/forever_tools/` is the shared, offline Python (changelog and release checks, TOC traversal, the Lua
taint, multi-value and art lints, strict DB2 CSV parsing, atomic writes, the generated-data gate). It is vendored
byte for byte from `cjber/forever-core` (`.agents/skills/wow-forever-addon/tooling`) and pinned by `forever_tools/MANIFEST.json`:
never edit it here. `python3 tools/forever_tools/sync.py check` verifies it offline (it runs in
`typecheck.sh`); `python3 tools/forever_tools/sync.py update --source <skills checkout>` refreshes it from a
clean checkout of the producer. The other `tools/*.py` entry points stay thin and carry only this repo's policy.

`python3 tools/data_report.py [--base REV]` prints what the generated data adds, removes and changes since a
revision (default `HEAD`), by record key; `tools/check_generated.py` prints the same when output is stale.

## Type checking

Install LuaLS 3.19.1, then run `tools/typecheck.sh` from any directory. The script
fetches Ketho's WoW annotations at `d0b5b51fac4c52c493371b9b18e66ce604ea4326`,
verifies that checkout is clean, runs the Python checker tests, the TOC/XML coverage check
(`tools/typecheck_coverage.py`), the TOC-wide multi-value lint and the art lint
(`tools/lint_art.py`), and fails on any
LuaLS diagnostic. CI downloads LuaLS with a
pinned SHA-256. Editors use the same `.luarc.json` and `.types/` library.

`types/Namespace.lua` describes the shared addon table and data shapes;
`types/Client.lua` fills gaps in Ketho's FrameXML coverage using the Forever
client source; `types/Integrations.lua` describes optional addon APIs;
`types/API.lua` is the public API's contract and `types/TrackerHost.lua` the shared
tracker host's. Runtime
files annotate their parameters and custom frames. Generated files receive their
namespace annotation from the generators. Tests and tools are outside the LuaLS
workspace; every TOC-loaded Lua file is checked.

`python3 tools/lint_multivalue.py [files...]` also runs alone. A final bare
`select(...)` expands in a call, table constructor or return. Use `(select(...))`
for one value, or a local. Intentional expansion needs a trailing line comment:
`return select(2, ...) -- multi-value: forward the remaining results`.
