# Craft Profit recipe data

## Skill-up thresholds

`Modules/CraftProfitThresholds.lua` gives each profession recipe (by spell id)
the skill where it turns yellow and where it turns grey. Craft Profit's Level
route uses them for its skill-up odds; Forever's API shows only the grey level.
It also takes a recipe no item teaches (see below) and no trainer has shown yet as a
trainer's, learnable a little below its yellow skill (`CraftProfit.TAUGHT_BEFORE_YELLOW`: a
safe gap, so that at most one in ten of a profession's trainer recipes is really taught
later), marked as an estimate until a visit records the real one. Until then the route
leans on it only where a point from it costs a good deal less than from a recipe the player
knows, was shown or can buy (`CraftProfit.UNSEEN`), shows it as `not seen`, and keeps its
materials off the shopping list. When this character read a trainer's whole list (Available and
Unavailable ticked) and it isn't on it, the route says that this trainer doesn't teach it and
that a higher one does, or another may (`CraftProfit.Unseen`, from `trainerLists`: the highest
skill each trainer's list went up to). Another trainer who shows it settles it.
The trainers' lists put one in doubt when they should have shown it: it
turns yellow at or below the highest skill listed, and the lists showed at least 75% of
what a trainer may teach up to there (`CraftProfit.LISTED`). The route takes one in
doubt only when it would stop short of its target otherwise (as few as it needs,
with a line under the steps). When the game lists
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

## Item-taught recipes and cooldowns

`Modules/CraftProfitRecipes.lua` holds two lists, from the same build and source:

- `ITEM_TAUGHT`: the recipes a recipe item teaches (Item, ItemXItemEffect, ItemEffect,
  SpellEffect). The route never guesses that a trainer teaches one. Trainers teach 38 of
  them all the same: those join once a trainer visit shows them.
- `COOLDOWNS`: the 14 recipes with a cooldown of an hour or more (SpellCooldowns), in
  hours. The route plans one or two crafts of a known one and never learns one.

What a trainer listed wins over both, and a recipe the player knows always stays usable.
The tables don't say which merchant, quest or drop has an item, nor which recipes only a
specialization's trainer teaches (14 without an item, such as Blight). There is no list of
those: `TaughtToSpecialists` in `Modules/CraftProfit.lua` tells them by what they make (rare
gear past skill 200). After a patch, `tests/craft-route-real-recipes.lua` checks it against
the recipes in its fixture. Season of Discovery's recipes, still in the client, are
told by their spell ids (400000 to 599999), not by a list.

## Regenerating after a patch

1. Find the current Forever build: the first `wowf` entry at
   <https://wago.tools/api/builds>.
2. Download `https://wago.tools/db2/<table>/csv?build=<build>` as `<table>.csv` into a
   new, empty folder outside the repo, for SkillLineAbility, Item, ItemXItemEffect,
   ItemEffect, SpellEffect and SpellCooldowns. Don't commit the CSVs.
3. `python -I tools/craft-thresholds.py <folder>/SkillLineAbility.csv <build>` and
   `python -I tools/craft-recipes.py <folder> <build>`
4. Update the build above, run the tests that use the data, and commit:
   `python tools/run-tests.py craft-thresholds craft-route-real-recipes craft-route-replay craft-route-tools-and-limits craft-route-trainer-recipes craft-route-unseen-recipes`
