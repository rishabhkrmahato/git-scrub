# Project: git-scrub

**Goal:** Safe, interactive Windows PowerShell wrapper around `git-filter-repo` for redacting text across all commits/tags or permanently erasing accidentally committed paths inside an isolated temporary clone. Runs locally on Windows via CLI.

**Stack & Build:** Windows PowerShell 5.1+ / PowerShell 7 (`git-scrub.ps1`), Git for Windows, Python 3, `git-filter-repo`. No CI/CD or build step.

## Key Files

- `git-scrub.ps1` — Interactive CLI workflow: prerequisite check (auto-offers `pip install --user git-filter-repo`), URL normalizer, Mode `[1]` text/message rewrite, Mode `[2]` `--invert-paths` erasure, post-scrub verification, and `PUSH` confirmation gate.
- `rules.example.txt` — Template showing `regex:`, `literal:`, and `==>` replacement syntax.
- `.gitignore` — Excludes `rules.txt` and `*.local.txt` so target secrets/strings are never committed.
- `README.md` / `.gitattributes` / `LICENSE` — Usage guide, local reflog cleanup steps, Git credential helper troubleshooting, and license.

## Env / Secrets (Names Only)

None (uses local Git Credential Manager interactively; target scrub strings live only in gitignored `rules.txt` / temporary `%TEMP%\git-scrub-<stamp>\rules-clean.txt`).

## Current State & Quirks

- **HEAD:** `57599c7` (`update LICENSE file`); no tags or workflows.
- **Windows BOM Guard:** `git-scrub.ps1` explicitly writes temp rules as UTF-8 without BOM (`UTF8Encoding($false)`) because `git-filter-repo` fails if line 1 starts with a BOM.
- **Safety Brakes:** Clones fresh into `%TEMP%\git-scrub-<stamp>\repo` (never edits local working copy); `git-filter-repo` strips `origin`, so script re-adds `origin` and requires exact case-sensitive `PUSH` before `git push origin <branch> --tags --force`.
- **Post-Push Sync:** Rewrites commit hashes and tags; existing local clones require `git fetch origin --tags --force` + `git reset --hard origin/<branch>` (plus `git reflog expire --expire=now --all` & `git gc --prune=now` for full local purge).

## Next Up (Queue)

- None queued yet — add next task here.
