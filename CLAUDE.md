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

Before releasing, add an entry for the new version to `NOTES` in `Modules/WhatsNew.lua` if players would notice the change: a few short lines written for players, not commit messages. Commit it on `master` first (the script refuses a dirty tree). A release without an entry shows no What's new window; `release.py` warns about that but doesn't stop. An entry about a setting gets its settings `page` (or a per-line `page`, see the comment above `NOTES`), which shows a button that opens it; name the setting in the text but don't tell players to type /sui.

- PATCH for fixes.
- MINOR for new features or options.
- MAJOR for breaking changes, such as a saved-variable reset.

The script refuses a dirty tree or a branch other than `master`, runs the tests, bumps the latest `v*` tag, rewrites `## Version` in all five TOCs, commits that, and creates an annotated tag (CurseForge packages a pushed annotated tag as a Release, anything else as an Alpha). It never pushes; never push tags yourself either.

If it refuses because the main checkout has uncommitted changes from other chats, don't stash, commit or discard them: report that the release is still pending. Do the same if it stops on a test failure that also happens on `master` without your change.
