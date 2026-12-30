# ScarletUI agent guide

ScarletUI is a Lua World of Warcraft addon built on Ace3. This guide holds the
rules that span files; what each file does is in its header comment. The TOCs
and source are authoritative when client versions change.

## Clients and loading

All manifests load the same addon files in the same order, except that Vanilla,
TBC, and Mists append `Modules\Bag.lua` and `Modules\Nameplates.lua`, and Forever
appends `Modules\Nameplates.lua`, `Modules\RaidFrames.lua`, `Modules\BetterLFG.lua`, and
`Modules\CraftProfitThresholds.lua` and `Modules\CraftProfitRecipes.lua` (generated data: see
`docs/craft-thresholds.md`):

| Manifest | Client | Interface |
| --- | --- | --- |
| `ScarletUI-Mainline.toc` | Retail | 120100 |
| `ScarletUI-Camelot.toc` | Classic Forever beta | 16001 |
| `ScarletUI-Vanilla.toc` | Classic Era | 11509 |
| `ScarletUI-TBC.toc` | TBC Anniversary | 20506 |
| `ScarletUI-Mists.toc` | Mists Classic | 50504 |

Update every manifest when adding or removing a loaded module.
Keep `LoadSavedVariablesFirst: 1` in each manifest so saved settings are restored
before addon scripts initialize AceDB. Fully restart WoW after changing TOC metadata
or adding files (sounds included).
`GetWoWVersion()` in `Modules/Helpers.lua` returns a client identifier and interface
number. Identifiers for these targets are `RETAIL`, `FOREVER`, `VANILLA`, `TBC`, and `MOP`.
Era, Anniversary, and Mists keep the Classic UI (`retail` and `lightWeightMode` stay false)
while still using Edit Mode when `IsEditModeSupported()` passes. Use `MOP` for
Mists, not `MISTS`. Detection for other legacy clients (WOTLK, CATA) remains in
the code without manifests. Forever uses Mainline UI frames despite its Classic version
number, so `OnEnable()` sets both `retail` and `lightWeightMode` for it and Retail.
ElvUI also enables lightweight mode. See `docs/classic-beta.md` for beta details.

Gate client-specific code on the API existing, not on the client identifier:
registering an event the client lacks errors (for example `EQUIPMENT_SETS_CHANGED`
without `C_EquipmentSet`). `Bag.lua`, `Nameplates.lua`, `RaidFrames.lua`, and
`BetterLFG.lua` add their own AceDB defaults and settings pages; the parent checks
`self.SetupBags`, `self.SetupNameplates`, `self.SetupRaidFrames`, `self.SetupBetterLFG`,
and the `Get*SettingsPage` methods before using them.

Forever's `BetterLFG.lua` (saved key `betterLFG`, page `betterLFGSettings`, on by
default) was the standalone Better LFG addon (`HealersFirst`). It draws its own
sorted, filtered list over Blizzard's Looking for Group browse list and writes
nothing of Blizzard's but `SetAlpha` on five of its widgets; its filter dropdowns
are its own frames, never Blizzard's shared menu (that taints LFG searches). While
the standalone addon is loaded it stays off for the session and copies
`HealersFirstDB` into its own filters.

The actionbar, movers, unit-frame, and raid-frame modules have been removed.
The exception is Forever's experimental `RaidFrames.lua` (saved key `raidFrames`,
page `raidFramesSettings`; the old `raidFramesModule` names stay gone): off by
default, it lays Blizzard's own raid unit frames out with secure group headers.
They follow WoW's settings: Edit Mode's Party Frames and Raid Frames (layout,
sort, row size, size, opacity, Display Border, and position when Blizzard's are
hidden), the group titles, and the raid CVars (Display Pets through pet headers,
the raid manager's hide switch), read again on Edit Mode's events and its
`EditMode.Exit` callback.
Scarlet UI keeps options only for what WoW lacks.
Blizzard handles those frames, bags on Retail and Forever, and nameplates on Retail
(and on Forever apart from the threat numbers and threat colors). Keep native bag/bank
item-level overlays and the independent CVar controls when changing related code.

## Settings

- `Modules/Options.lua` builds the AceConfig table; the settings window
  (`Modules/SettingsFrame.lua`) and the Blizzard AddOns panel both read it, so
  each setting is defined once. There is no central module list: each feature's
  enable toggle is the first setting on its own page.
- The welcome window's tick boxes (`GROUPS` in `Modules/Welcome.lua`) are not
  settings of their own: each reads and saves options by path, and only a box the
  player changed is applied. Moving or renaming an option means updating its path
  there (`tests/welcome-features.lua`).
- Settings that only work with a switch on are `disabled`, never `hidden`, while
  it is off. An option's own `disabled` replaces its group's, so it checks the
  group's condition too.
- AceConfig rejects unknown option keys: layout hints go in `NAV` in
  `SettingsFrame.lua`, not in the options table.
- The settings window's pages and tabs come from `NAV`, not the options table:
  three headers (On Screen, Items & Professions, Setup), pages A to Z under
  each. A `NAV` entry may list several option groups as one page; it stacks
  their cards. Only `split` pages (Nameplates, Game Settings, the bag cards)
  show their titled cards as tabs, the switch above them, and an entry with
  `tabs` (Combat, Bags & Bank) shows a tab per part. Each feature's own
  `enabled` toggle heads its options; settings that depend on it carry
  `arg = { indent = n }` and sit indented under it. A page name greys while
  every part's `enabled` is off. Only Reminders (`master = true`) keeps a
  switch made by the window, saved in `settingsMasters`. Saved variables and
  option paths don't depend on the layout; links use option paths. A page or
  header with no setting on this client is left out. A search lists matches
  untabbed. `tests/settings-tabs.lua` covers the layout;
  `tests/option-toggles.lua` opens every toggle's group on every client and
  checks each client's page list.
- Option keys on a `master` page must differ across the page, hidden ones too
  (`settingsMasters` saves by key; `tests/module-loading.lua` checks).
- Link to settings with `OpenSettingsPage(path)` / `SettingsLinkName(path)`, using
  an option-group path in `Options().args`, never a `NAV` position.

## Taint and combat

- Never write fields into Blizzard frames or tables, or replace Blizzard
  functions. Watch them with `hooksecurefunc` or `HookScript` post-hooks and keep
  state in addon locals or weak tables. The one exception: with the experimental
  raid frames switched on, `RaidFrames.lua` reparents `PartyFrame` and
  `CompactRaidFrameContainer` once, out of combat, to frames of its own on
  `EditModeManagerFrame.Border`, so they show only while Edit Mode is open.
- Never call Blizzard's secure functions or write its globals (such as the threat
  color objects) from addon code: they then run tainted and error on secret values.
- Don't add buttons to Blizzard menus (`AddButton`) or parent frames into their
  layouts (a layout frame reads fields on every child, and a field our code set
  taints its layout); use our own `UIParent` frames shown through `HookScript`.
  The raid frames' holders above sit on the Edit Mode window's `Border`, which
  its layout skips (Blizzard's own `ignoreInLayout`) and which lays out nothing. Extend unit
  menus only through `Menu.ModifyMenu`, never `UIDropDownMenu`/`UnitPopup` hooks.
- Don't add rows to `PAPERDOLL_STATCATEGORIES` (taints `CharacterFrame:OnShow`).
  Don't call dock, tab, or edit-box functions from `UPDATE_FLOATING_CHAT_WINDOWS`
  unless something changed (the taint reaches the chat edit box). Never call the
  `ChatFrame_*` group/channel functions, `SetChatColorNameByClass`, or add a chat
  message filter: they taint the chat message handler, and on Forever every chat
  message then errors in instances. Change chat windows only through the C
  settings (`AddChatWindowChannel`, ...) and ask for a reload.
- Secure frames (reminder icons, the fishing button, transmog overlays) change
  only out of combat. They hide or come off in `PLAYER_REGEN_DISABLED`, which fires
  before the lockdown; nothing on them is shown, hidden, moved, or given attributes
  until `PLAYER_REGEN_ENABLED`. A secure template owns `OnClick`, so our click
  handling goes in `PostClick`. Keep secure and plain parts separate: plain
  frames with no secure children may change in combat.
- Bindings, CVars, macros (`CreateMacro`/`EditMacro`), equipment set swaps,
  action bar toggles, Edit Mode layout changes, and `SetPropagateKeyboardInput`
  wait until combat ends. Disable buttons that open protected panels in combat.
- Setting `OnEnter`, `OnLeave`, or `OnMouseUp` implies `EnableMouse(true)`; frames
  meant to stay click-through must not get those scripts.
- Forever returns secret values (`issecretvalue`), mostly in combat. They may be
  formatted and shown, but never compared, added, measured, saved, or published;
  keep the last readable value instead. A secret or failed lookup counts as the
  quiet answer (buffed, no threat).
- Forever and Retail hide auras in combat and in encounters, keystone dungeons and PvP
  matches: a lookup by index then errors, one by name or spell ID says nothing is there.
  Read auras only through `ScarletUI.ReadAura` (`Helpers.lua`), which tells "none" from
  "can't be read" (`tests/hidden-auras.lua`).

## Saved settings

`ScarletUIDB` stores addon settings through AceDB. `db.global` holds feature
settings, CVar overrides, and Edit Mode installation metadata keyed by client and
variant. `db.char.editMode` holds character prompt/display state. Blizzard stores
the actual Edit Mode layouts.

- AceDB strips values equal to their defaults at logout. Anything saved at logout
  uses `OnDatabaseShutdown`, which runs before that, each module with its own
  callback target (a second registration on one target replaces the first).
- Values that must be kept exactly as written (`welcome`, `playtime`,
  `characterCache`, `bankCache`, `settingsMasters`, `whatsNewSeen`) have no AceDB default.
- A renamed setting keeps working through a one-time move in `OnInitialize`.
  Old removed-module keys (such as `actionbarsModule`) may remain in saved data;
  they must not be required or used by the current setup or options code.
- `PrepareCVarSettings` runs before AceDB applies defaults: it tells a fresh
  install from an existing one and initializes `CVarModule.onboarding`.

Shared settings are synced, not enforced. A change the player or another addon
makes to a shared setting (CVars, bag sort, action bar toggles, tracking) becomes
the shared value and reaches the other characters at their next login; Scarlet UI
must not put its older value back. A character's values only count as changes
after it has received the shared ones that session, so a skipped apply (combat,
a failed write) cannot replace them.

CVar overrides are shared. `AdoptCVarChanges` compares each CVar with what this
session wrote; one that differs becomes the override. It runs on `CVAR_UPDATE`,
before each apply, and from `OnDatabaseShutdown`. Before applying an override or adding a custom CVar,
original values are saved in `db.char.cvarOriginalValues` for character CVars and
`db.global.CVarModule.originalValues` for shared CVars, using the storage flags
from `GetCVarInfo`. Clients without that API use character backups.
Disabling restores originals and retains overrides for re-enabling; other
characters restore on their next login. Clearing an input or removing a CVar
restores its original and saves a `false` override to prevent AceDB defaults or
auto-discovery from enabling it again. Default applies the Blizzard default as
an override, retaining the original backup. Successful restoration releases the
backup; a later override captures a fresh baseline. Failed or unavailable restores
keep the backup for retry. Resetting addon preferences preserves pending backups.
Existing installs can only snapshot their current values, not pre-addon values
that were never saved.

Fresh installs start with CVars disabled and ask in the welcome window
(`Modules/Welcome.lua`) instead of a popup. Installs from before it that never
answered still get the Enable / Leave Disabled dialog. Enabling there applies
overrides, then shows a Got It notice explaining how to restore originals:
`/sui` > Game Settings > turn off Enable CVar Overrides. Choices persist across reloads;
an unacknowledged notice returns after login. `CVarModule.onboarding` tracks
`offer`, `review`, or `done`.

## Edit Mode

Frame positions and supported frame settings, including party and raid layout,
are managed through Blizzard Edit Mode. Check API availability with
`IsEditModeSupported()`; do not assume support from the client identifier alone.

All clients use the same `STANDARD`, `COMPACT`, and `ULTRAWIDE` preset definitions
(`Modules/EditModeLayouts.lua`). Variant selection uses UIParent dimensions: aspect
ratio at least 2.1 selects Ultrawide; otherwise width at most 1500 selects Compact;
other displays use Standard.

Layout schema version is currently 22. Existing saved layouts are not silently
replaced when definitions change. `/sui` > Layout > Edit Mode Profile > Update Profile
applies current defaults to the current display's ScarletUI profile and activates
it. Bump the schema version when changing preset definitions so status and prompt
metadata can track changes. Choosing Keep Current sets
`db.global.editMode.suppressPrompts`, disabling all automatic Edit Mode
install/switch prompts for the account on that client.

Scarlet UI's own movable frames (loot rolls, reminders bar, fishing panel, stat
display) each get a red box while Edit Mode is open (`InitializeEditModeBoxes` in
`Modules/EditMode.lua`), told by the `EditMode.Enter` and `EditMode.Exit` callbacks on
`EventRegistry`, never by hooks. A new movable frame lists its box in a field named in
`BOX_LISTS`. The boxes save to the frame's own position setting, are never protected,
and hide in combat. Without Edit Mode or `EventRegistry`, `/sui loot` shows the loot
rolls' box by itself and the other frames keep only their drag handles.
`tests/edit-mode-boxes.lua` covers this.

While the real frame is hidden its box holds a sample: plain, mouse-less pictures drawn
by the box's `Draw` with the player's settings, through the same drawing code as the
frame. Loot rolls are the exception: their sample copies Blizzard's art by hand, because
a roll frame made without a roll writes to `GroupLootContainer`. Dropped boxes snap as
Blizzard's frames do (`FindSnap`): its Snap and grid settings and its frames' positions
are read on each drop, and its rules repeated, since its own code only takes frames
registered in its tables. Blizzard's frames therefore don't snap to our boxes.
`tests/edit-mode-snap.lua` covers both.

## Development and checks

A change runs only the tests related to it; only a release runs them all, through
`tools/release.py` (see Releasing). Argus picks a change's related test files and runs
them itself after the review. While working, a coder runs only the tests for what it
changed, by name. A reviewer runs none. To run tests by name:

```sh
python tools/run-tests.py cvars welcome   # tests/cvars.lua and tests/welcome.lua
```

Each file gets a fresh Lua 5.1 state. The command exits non-zero and names the failing
files if any test fails or can't run, and runs nothing if a name matches no test file.
Its last line says how many ran and passed.
It needs Python's `lupa` package (there is no standalone Lua on the dev PC) and the
gitignored `Libs/` folder. A worktree without `Libs` reads the main checkout's in place:
don't copy or link it.
The tests use WoW API mocks; they do not prove in-game rendering or protected API
behavior. After changes, verify every TOC entry exists and run `git diff --check`.
No session can run the game, so never claim an in-game check. List what the owner
should check in game once, in the `try` line of your report block: short steps,
one action each (the window or command to open, what they should see, a `/run`
probe where one helps). Only if your final message has no report block, end it
with those steps as an "Owner checks" paragraph instead.
QA can't see your final message, so map each testable acceptance criterion to the
test that covers it in the body of your last commit message, one line per
criterion: `criterion -> tests/x.lua: assertion name`.
No separate build or lint tool is configured. `tools/` is not packaged.

Tests never shell out (no `io.popen` or `os.execute`, so no git): compare against
a baseline stored in the test or under `tests/fixtures/`; `tests/source-lint.lua` checks.
New tests stand alone (no `dofile` of another test, no state shared between
files) and build on `tests/mock.lua`, whose header documents its API: recording
frames, timers, combat lockdown, secret values, the protected-frame rules, and
per-client API profiles (`mock.CLIENTS`, `mock.client(id)`) to loop a test over
every client. `tests/option-toggles.lua` shows loading the whole addon from a TOC
on it. Older tests keep their own mocks; `tests/module-loading.lua` chains several
tests through shared globals and is left that way for now.

Chunked or incremental passes must be asserted with `mock.measure` (one change, one refresh; each frame under budget), and every caller must handle "not finished" (`tests/incremental-callers.lua`).

Hand-kept data tables (item and spell IDs, writs) carry a comment naming their
source and what was not checked in game.

The minimap button's right-click menu (`Modules/MinimapMenu.lua`) lists the
windows; a new window gets an entry there.

Commands: `/sui help` lists the players' (`COMMANDS` in `ScarletUI.lua`): a short
list, or all of them while the minimap button is hidden. It leaves out the alias
`/sui bank` (`/sui chars`).
Debugging commands work but aren't listed there:

- `/sui debug` toggles the debug frame.
- `/sui perf` toggles the slow handler timer: prints any Scarlet UI handler over
  5 ms (`/sui perf 2`: over 2 ms).
  For a job spread over frames (`ScarletUI:RunSlice`) the line also names the longest
  stretch between two pauses and the memory it took, and for any handler whether the
  PC itself looks busy. Give a new `Pause` a label: a few words for what runs next.
- `/sui setcheck` prints the gear sets of the item under the mouse.
- `/sui threatdebug` prints what the threat calls return for each nameplate.
- `/sui raidframes` reports what the experimental raid frames turned off.

`tests/welcome.lua` fails if a command is in neither list.

`tests/taint-rules.lua` reads the bytecode of every TOC-loaded file and fails on
writing a global (or a field of a global table) that isn't ours, on references to
`ClearOutfit`, `ChangeToOutfit`, `CastSpellByName`, `SetActiveSpecGroup`, or
`UseContainerItem`, on `UIDropDownMenu*`, `EasyMenu`, or `UnitPopup_*`, on the
chat-taint functions above (`CHAT`), and on
`SetParent` called on a Blizzard global (`PartyFrame:SetParent(...)`). Hook
Blizzard code with `hooksecurefunc` or `HookScript` instead. A safe hit goes in its
`ALLOWED` table with a comment saying why.

## Local installations

The development checkout is `G:\World of Warcraft Addons\ScarletUI`.
Under `G:\World of Warcraft`, the `_retail_`, `_classic_` (Mists), `_classic_era_`,
`_anniversary_` (TBC), `_forever_`, and `_classic_beta_` (Forever beta) clients have
`Interface\AddOns\ScarletUI` junctions to it.
Edits reach those linked installs immediately; `/reload` loads changed Lua and
clears previously registered hooks. Restart after a fresh addon installation.
Verify link targets before changing installation paths; a client added later
may not have a junction yet.

Keep changes scoped to the task, preserve unrelated work, and commit completed
changes. This Windows checkout can report unrelated executable-bit differences;
use `git -c core.fileMode=false` for task status/staging instead of changing the
repository configuration or staging unrelated files.

## Merging

When your work is done and committed, merge your branch into `master` yourself.
Don't ask the owner first: in this repo this overrides any general "ask before
merging" rule. If Argus holds the merge, wait for its go-ahead.

1. Update your branch from `master` and resolve any conflicts.
2. If step 1 brought in changes that touch yours, run the tests for what you changed
   again, by name. A failure that also happens on `master`
   without your change doesn't block the merge; mention it in your report.
3. Merge into `master`. Never push.
4. Say in your report what players would notice, or that they would notice nothing.
   Merging doesn't release: no version bump, tag or What's New entry.

The main checkout often has uncommitted work from other chats. Never stash, reset
or overwrite it. If the merge would touch a file that has uncommitted changes
there, stop and ask.

Ask the owner only if the merge needs a real decision: a conflict whose right
resolution is unclear, or a test your change broke that you can't fix.

## Releasing

Releases go out in batches. The Argus coordinator decides when a batch is ready and
raises a card for it; publishing needs the owner's yes on that card. Release only
when the coordinator tells your session to. One session then does the whole batch, on
`master` in the main checkout:

1. Read what merged since the last release: `git log <latest v* tag>..master`.
2. If players would notice any of it, add notes for the new version, covering the whole
   batch, to the top of `NOTES` in `Modules/WhatsNew.lua` (the What's new window after
   an update, `/sui whatsnew`) and commit them. They all have the new version: one
   feature note per new feature, however many changes in the batch touched it, and one
   note per fix. Each is a short line written for players (150 characters at most), not a
   commit message. Mark each as:
   - Feature, only for something players couldn't do at all in the last release:
     `{ version = "1.62.0", feature = "Moonwells: the world map shows pins for the moonwells that work for Tailoring's Mooncloth." }`.
     The text names the feature, then says plainly what players can now do and where to
     find it: the window, button or key, or the settings page by name ("in the Reminders
     settings"). If only some clients have it, add `shown` or its settings `page` (see the
     comment above `NOTES`). Leave older notes alone.
   - Fix, for a bug fix, a small change, or an improvement to a feature that was already
     there: `{ version = "1.61.1", fix = "Moonwell pins no longer overlap." }`. If it is
     about a setting, name the setting in the text and add its settings `page`, which shows
     a button that opens it.

   When unsure, mark it a fix. The window lists the features added since the version the
   player last saw; fixes only show in the folded list under them, and an update with only
   fixes doesn't open the window. Don't tell players to type /sui. `release.py` runs
   `tests/whats-new.lua` with the other tests and refuses to release if a note has no
   mark, or both. It only warns when the new version has no note.
3. Run the release tool once, with the biggest part any change in the batch needs:
   PATCH for fixes, MINOR for new features or options, MAJOR for breaking changes such
   as a saved-variable reset.

   ```sh
   python tools/release.py patch|minor|major --dry-run   # preview
   python tools/release.py patch|minor|major
   ```

The version is `## Version: MAJOR.MINOR.PATCH`, identical in all five TOCs
(`tests/toc-version.lua` checks) and shown in the settings window's title bar. Only
`release.py` changes it. The script refuses a dirty tree or a branch other than
`master`, runs the full suite, bumps the latest `v*` tag, rewrites the TOCs, commits them,
and creates an annotated tag (CurseForge packages a pushed annotated tag as a
Release, anything else as an Alpha). It never pushes; never push tags yourself either.

If it refuses because the main checkout has uncommitted changes from other chats,
don't stash, commit or discard them: report that the release is still pending. Do the
same if its tests fail. A batch of only tooling
or docs needs no release.
