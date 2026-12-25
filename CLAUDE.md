## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `gotsanity/SaneRecipeTracker`, through the `gh` CLI. The repo is public, so keep personal details out of them. See `docs/agents/issue-tracker.md`.

### Triage labels

Uses the default labels: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## Deploying to the game

After changing anything in `SaneRecipeTracker/`, deploy it so the user can test in game:

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1
```

It overwrites the installed addon with the repo copy and verifies it. Add `-DryRun` to preview. Tell the user what its last line says to do (`/reload` or restart the game). This script is the only way to write to the WoW install: never edit files there directly, and never touch anything else in it.

## Refreshing the recipe data

`SaneRecipeTracker/Data.lua` is generated; never edit it by hand. To update it, run `py -I -B tools/refresh.py` for a preview, show the user what would change (including "Check by hand"), and run it with `--apply --deploy` only after they agree. `--restore` undoes it. Details in `tools/README.md`.
