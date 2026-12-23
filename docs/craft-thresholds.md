# Craft Profit skill-up thresholds

`Modules/CraftProfitThresholds.lua` gives each profession recipe (by spell id)
the skill where it turns yellow and where it turns grey. Craft Profit's Level
route uses them for its skill-up odds; Forever's API shows only the grey level.
It also takes a trainer recipe no trainer has shown yet as learnable at its
yellow skill, marked as an estimate until a trainer visit records the real one.
Once a trainer has listed something above the skill without it, the route only takes
it when it would stop short of its target otherwise (shown as `trainer?`), and not at all
when a trainer's full list (every filter ticked) reached past it. When the game lists
no unlearned recipes, the file's recipes of that profession stand in for them.
A recipe missing from the file (new since it was built) falls back to the
route's estimate from the colours seen.

**Shipped data:** Forever (product `wowf`) build **1.60.1.71542**.

- Source: Blizzard's client database table SkillLineAbility
  (`TrivialSkillLineRankLow` = yellow, `TrivialSkillLineRankHigh` = grey),
  exported as CSV by wago.tools. No guide-site data.
- Only the professions Craft Profit reads: Alchemy, Blacksmithing, Cooking,
  Enchanting, Engineering, First Aid, Leatherworking, Mining, Tailoring.
- Only `ScarletUI-Camelot.toc` (Forever) loads the file.

## Regenerating after a patch

1. Find the current Forever build: the first `wowf` entry at
   <https://wago.tools/api/builds>.
2. Download `https://wago.tools/db2/SkillLineAbility/csv?build=<build>` into a
   new, empty folder outside the repo. Don't commit the CSV.
3. `python -I tools/craft-thresholds.py <path to the CSV> <build>`
4. Update the build above, run `python tools/run-tests.py`, and commit.
