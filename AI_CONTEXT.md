# Project: git-scrub

**Goal:** Safe, interactive Windows PowerShell wrapper around `git-filter-repo` for redacting text across commits/tags or permanently erasing committed paths inside an isolated temporary clone. Runs locally on Windows via PowerShell 5.1+ or PowerShell 7+.

**Stack & Build:** Windows PowerShell 5.1 & PowerShell 7+ (`git-scrub.ps1`), Git for Windows, Python 3, `git-filter-repo`. No CI/CD or build step.

## Key Files

- `git-scrub.ps1` — Pure 7-bit ASCII (UTF-8 no BOM) dual-compatible CLI: `-RepoUrl`, `-RulesFile`, `-DryRun`, `-Help`/`-h`/`/?`, `Invoke-Native` wrapper, hi-tech box/rail UI + `Write-SummaryCard`, Mode `[1]` text/msg/tag rewrite with 4-surface Python verifier, Mode `[2]` path normalization + pre-check + `--invert-paths`, multi-branch scope, and protected cleanup.
- `banner.svg` — Self-contained `1200x260` dark terminal billboard header (no external URLs/scripts/webfonts) for GitHub light & dark themes.
- `rules.example.txt` — Tracked template showing `regex:`, `literal:`, blank-deletion (`==>`), `\\` escaping, and `-DryRun` usage.
- `.gitignore` — Excludes `rules.txt` and `*.local.txt` so target scrub strings are never committed.
- `README.md` / `.gitattributes` / `LICENSE` — CLI reference, safety pipeline, scrubbing matrix, single/multi-branch sync commands, auth & `GH006` troubleshooting, and MIT license.

## Env / Secrets (Names Only)

None (uses local Git Credential Manager interactively; target scrub strings live only in gitignored `rules.txt` / custom `*.local.txt` / temporary `%TEMP%\git-scrub-<stamp>\rules-clean.txt`).

## Current State & Quirks

- **HEAD:** `fdd9fa6` (Phase 1 + Phase 2 upgrades shipped on `main`).
- **PS 5.1 Safety (`Invoke-Native`):** Captures native `2>&1` under temporary `$ErrorActionPreference = "Continue"` so PS 5.1 never throws terminating `RemoteException` on benign `git` stderr; `Add-PythonScriptsToPath` checks exact `PATH` segments.
- **Windows BOM & ASCII Guard:** `git-scrub.ps1` is strictly 7-bit ASCII (runtime box-drawing via `[char]0x250C`..`0x2502`); generated rule/helper files write UTF-8 without BOM (`UTF8Encoding($false)`).
- **Multi-Branch & Empty-Repo Guard:** Verifies `HEAD` exists (`git rev-parse --verify HEAD`), enumerates `refs/remotes/origin`, creates `--track` local branches when scrubbing all branches, and snapshots `refs/heads/*` + `refs/tags/*` before/after `git-filter-repo` to detect 0-ref no-ops (`NO CHANGES`).
- **4-Surface Python Verifier (Mode `[1]`):** Parses exact `rules-clean.txt` syntax (`regex:`, `literal:`, plain, with/without `==>`, skipping empty patterns) and scans (1) blob diffs & commit messages, (2) author/committer names & emails, (3) `git rev-list --all --objects` filenames, and (4) `refs/tags` tag names & annotated tag messages; exits `0` (clean), `2` (hits), or `1` (error, treated as `[FAIL]`).
- **Safety Brakes & Protected Wipe:** Clones into `%TEMP%\git-scrub-<stamp>\repo`, clears read-only `.git` attributes on retry in `finally`, deletes `rules-clean.txt` before `%TEMP%` removal, checks `Test-TrackedRulesFile` (`git -C $ScriptDir ls-files --error-unmatch`) before interactive overwrite and post-scrub wipe (protecting `rules.example.txt`), skips push under `-DryRun`, and requires exact `PUSH` otherwise.

## Next Up (Queue)

- None queued.

## Licensing & Headers

- **License:** MIT (`LICENSE` at root, `Copyright (c) 2026 Rishabh Kumar Mahato`). No vendored/font carve-outs.
- **Headers:** Every new first-party source file (`.ps1`) must carry the 7-bit ASCII 2-line `SPDX-License-Identifier: MIT` + `Copyright (c) 2026 Rishabh Kumar Mahato (rishabhkrm) | https://github.com/rishabhkrmahato/git-scrub` header (UTF-8 no-BOM LF; keep `git-scrub.ps1` 100% 7-bit ASCII).
