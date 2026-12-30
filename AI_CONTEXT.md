# Project: git-scrub

**Goal:** Safe, scale-safe, interactive Windows PowerShell wrapper around `git-filter-repo` for redacting text across commits/tags or permanently erasing committed paths inside an isolated bare temporary clone. Runs locally on Windows via PowerShell 5.1+ or PowerShell 7+.

**Stack & Build:** Windows PowerShell 5.1 & PowerShell 7+ (`git-scrub.ps1`), Git for Windows, Python 3, `git-filter-repo`. No CI/CD or build step.

## Key Files

- `git-scrub.ps1` — Pure 7-bit ASCII (UTF-8 no BOM, LF) dual-compatible CLI: `-RepoUrl`, `-RulesFile`, `-DryRun`, `-Help`/`-h`/`/?`, `Invoke-Native` + `Invoke-NativeLive`, `Test-RegexRules`, bare temp clone + branch/tag isolation, box/rail UI + `Write-SummaryCard`, Mode `[1]` text/msg/tag rewrite with O(1)-RAM streaming 4-surface Python verifier (`glob:`/`regex:`/`literal:`/plain), Mode `[2]` glob/literal path parity, and guarded cleanup.
- `banner-dark.svg` / `banner-light.svg` — Self-contained `1200x260` obsidian/white + brass (`#D5A848`/`#8C6314`) animated typing banners (`git-scrub` <-> `scrub-git :)`, 12s CSS `@keyframes` on fixed `32px` pitch, no scripts/external URLs/`foreignObject`, `prefers-reduced-motion` fallback) switched via `<picture>` in `README.md`.
- `rules.example.txt` — Tracked template showing `regex:`, `glob:`, `literal:`, blank-deletion (`==>`), `\\` escaping, and `-DryRun` usage.
- `.gitignore` — Excludes `rules.txt` and `*.local.txt` so target scrub strings are never committed.
- `README.md` / `.gitattributes` / `LICENSE` — Mode guide, safety pipeline, team/complex repo notes (`refs/pull/*`, GPG, rotation), CLI reference, local sync warning, auth & `GH006` troubleshooting, and MIT license.

## Env / Secrets (Names Only)

None (uses local Git Credential Manager interactively; target scrub strings live only in gitignored `rules.txt` / custom `*.local.txt` / temporary `%TEMP%\git-scrub-<stamp>\rules-clean.txt`).

## Current State & Quirks

- **HEAD:** `82eae0e` (with uncommitted vanished-ref detection & safety warning pass).
- **PS 5.1 Safety (`Invoke-Native` / `Invoke-NativeLive`):** `Invoke-Native` captures quiet metadata `2>&1` under temporary `$ErrorActionPreference = "Continue"`; `Invoke-NativeLive` pipes stdout to `Out-Host` and returns scalar `[int]$LASTEXITCODE` on `git clone`, `git filter-repo`, and `git push` to preserve live progress and interactive SSH/GCM prompts without hanging or `RemoteException`.
- **Windows BOM & ASCII Guard:** `git-scrub.ps1` is strictly 7-bit ASCII (runtime box-drawing via `[char]0x250C`..`0x2502`); generated rule/helper files write UTF-8 without BOM (`UTF8Encoding($false)`).
- **Early Guards & Bare Clone Isolation:** Rejects local paths (`drive:\`, `\\`, `./`, `../`, `file://`) before `Normalize-RepoUrl`; clones `--bare --progress` with `core.longpaths=true` into `%TEMP%\git-scrub-<stamp>\repo.git`; resolves default branch via `symbolic-ref --short HEAD` (fallback: first `refs/heads` entry); reads branches directly from `refs/heads`; caps `$ScopeSummary` display at 4 names; when `[2] Default branch only` is selected, prunes other `refs/heads/*` and unmerged `refs/tags/*` (`git tag --merged $Branch`) inside the temp clone only.
- **Mode `[2]` Glob/Literal Parity:** Classifies `*`/`?` as globs (`--path-glob`, raw pathspec) and keeps everything else including `[id]` routes literal (`--path`, `:(literal)$p`), with `core.quotePath=false`, `WildcardPattern::Escape` on `-ilike` case-mismatch suggestions, and `rev-list --all --objects` typo lookup.
- **O(1)-RAM Streaming Python Verifier & Early Regex Check:** `Test-RegexRules` validates `regex:` rules via Python `re.compile(..., re.MULTILINE)` in `Build-RulesInteractive` and `[3/5]` before rewrite. `Invoke-PythonVerify` translates `glob:` rules via `glob_to_regex` (`*`, `?`, `[...]`, `[!...]`), streams commit messages/identities/tags (tag names, tagger name/email, and annotated messages) via chunked `Popen` `\x00` reader (with stderr drain threads), scans filenames via `log --all -m --name-only --format=` (catching duplicate-content paths), collects deduplicated `shas.txt` from `rev-list --all --objects`, and scans blobs via `cat-file --batch` (`stdin=shas.txt`; full decode `<= 2 MiB`, 1 MiB + 4 KiB overlap streaming `> 2 MiB`).
- **Push Gate & Protected Wipe:** Auto-skips push on 0 changed refs (`NO CHANGES`) or when all target refs vanish; handles 0-ref `git show-ref` exit `1` cleanly in `Get-RefSnapshot`; surfaces `CLEAN (VANISHED REFS)` (Yellow) with manual `git push origin --delete <ref>` instructions below summary card and in `NEXT STEP` (never `--prune`); warns on default-branch-only scope; requires exact `FORCE-PUSH` with red warning on `LEAKS FOUND`, `PUSH` otherwise; pushes explicit refspecs (`refs/heads/*:refs/heads/*` or `refs/heads/${Branch}:refs/heads/${Branch}`, plus `refs/tags/*:refs/tags/*` when tags exist, with `--force` and never `--all --tags`); uses `-not ($ans -match "^[Yy]$")` for EOF-safe prompts; prints `GH006`/GCM hints on push failure; `Test-TrackedRulesFile` runs `git -C $parent ls-files --error-unmatch -- $leaf` across any repo; `finally` prompts to clear `$RulesFile` only when `$Mode1Ran -and $PushSucceeded -and (-not $DryRun) -and ($ScriptExitCode -eq 0)`.

## Next Up (Queue)

- None queued.

## Licensing & Headers

- **License:** MIT (`LICENSE` at root, `Copyright (c) 2026 Rishabh Kumar Mahato`). No vendored/font carve-outs.
- **Headers:** Every new first-party source file (`.ps1`) must carry the 7-bit ASCII 2-line `SPDX-License-Identifier: MIT` + `Copyright (c) 2026 Rishabh Kumar Mahato (rishabhkrm) | https://github.com/rishabhkrmahato/git-scrub` header (UTF-8 no-BOM LF; keep `git-scrub.ps1` 100% 7-bit ASCII).
