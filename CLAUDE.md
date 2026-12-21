# ScarletUI

## Merging

When your work is done and committed, merge your branch into `master` yourself. Don't ask first: in this repo this overrides the global "ask before merging" rule.

1. Update your branch from `master` and resolve any conflicts.
2. Run the tests: `python tools/run-tests.py` (a worktree needs `Libs` copied from the main checkout). A failure that also happens on `master` without your change doesn't block the merge; mention it in your report.
3. Merge into `master`. Never push.
4. Release it (see Versioning) unless the change is tooling or docs only.

The main checkout often has uncommitted work from other chats. Never stash, reset or overwrite it. If the merge would touch a file that has uncommitted changes there, stop and ask.

Ask the owner only if the merge needs a real decision: a conflict whose right resolution is unclear, or a test your change broke that you can't fix.

## Versioning

ScarletUI uses semantic versioning (`## Version: MAJOR.MINOR.PATCH`, kept identical in all five TOCs; `tests/toc-version.lua` checks this). The settings window shows it in the title bar.

Branches never bump the version or edit `## Version` in the TOCs. The release happens once, on `master` in the main checkout, after the merge:

```sh
python tools/release.py patch|minor|major --dry-run   # preview
python tools/release.py patch|minor|major
```

Before releasing, add a note for the new version to the top of `NOTES` in `Modules/WhatsNew.lua` if players would notice the change: one short line written for players, not a commit message. Mark each note as one of:

- News, for something players can now do: `{ version = "1.62.0", news = "Moonwells on the map", text = "Pins for Tailoring's Mooncloth." }`. `news` names the feature and is its card's title; `text` says in one line (60 characters at most) what players can do with it. For a feature that already has a card, use its exact name again, keep its other fields (`page`, `shown`, a button) and delete the older note it replaces: only the newest shows, so write `text` for the whole feature as it is now. If only some clients have the feature, add `shown` (see the comment above `NOTES`).
- Fix, for a fix or a small change: `{ version = "1.61.1", fix = "Moonwell pins no longer overlap." }`. Fixes fold into one line, and an update with only fixes doesn't open the window.

A release with both gets one note for each, with the same version. When unsure, mark it a fix. A note about a setting also gets its settings `page` (see the comment above `NOTES`), which shows a button that opens it; name the setting in a fix's text but don't tell players to type /sui.

Commit the note on `master` first (the script refuses a dirty tree). `release.py` runs `tests/whats-new.lua` with the other tests and refuses to release if a note has no mark, or both. It only warns when the new version has no note.

- PATCH for fixes.
- MINOR for new features or options.
- MAJOR for breaking changes, such as a saved-variable reset.

The script refuses a dirty tree or a branch other than `master`, runs the tests, bumps the latest `v*` tag, rewrites `## Version` in all five TOCs, commits that, and creates an annotated tag (CurseForge packages a pushed annotated tag as a Release, anything else as an Alpha). It never pushes; never push tags yourself either.

If it refuses because the main checkout has uncommitted changes from other chats, don't stash, commit or discard them: report that the release is still pending. Do the same if it stops on a test failure that also happens on `master` without your change.
