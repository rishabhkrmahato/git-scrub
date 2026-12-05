<div align="center">
  <img src="./banner.svg" alt="git-scrub — Safe Git History Scrubber for Windows" width="100%" />

  <p><strong>Safe, isolated Windows PowerShell wrapper around <code>git-filter-repo</code> for scrubbing text, commit/tag messages, or leaked paths across full Git history.</strong></p>

  <p>
    <img src="https://img.shields.io/badge/PowerShell-5.1_%26_7+-5391FE?style=flat-square&logo=powershell&logoColor=white" alt="PowerShell 5.1 & 7+" />
    <img src="https://img.shields.io/badge/Platform-Windows-0078D6?style=flat-square&logo=windows&logoColor=white" alt="Windows" />
    <img src="https://img.shields.io/badge/Engine-git--filter--repo-22D3EE?style=flat-square&logo=git&logoColor=090D12" alt="git-filter-repo" />
    <img src="https://img.shields.io/badge/License-MIT-10B981?style=flat-square" alt="MIT License" />
  </p>
</div>

> **Platform:** **Windows** (`powershell.exe` 5.1+ or `pwsh.exe` 7+) with Git for Windows and Python 3. *(Linux/macOS users can invoke `git-filter-repo` directly from bash/zsh.)*

---

## Safety Pipeline

```text
Remote Repo ─▶ %TEMP% Clone ─▶ Rewrite & Python Verify ─▶ Summary & PUSH Gate ─▶ Shred %TEMP%
```

* **Zero local disk mutation:** Always clones into `%TEMP%\git-scrub-<stamp>\repo` and deletes the workspace (including `rules-clean.txt` and read-only packfiles) in `finally`.
* **Dry-run mode (`-DryRun`):** Runs the complete clone, rewrite, and 4-surface Python verification without modifying anything on remote.
* **Smart multi-branch scope:** Detects all remote branches (`refs/remotes/origin`), asks whether to scrub all branches or only the default branch, and creates tracking branches before rewriting.
* **Zero-false-green verification:** Mode `[1]` runs an inline Python 3 scanner across file diffs, commit messages, author/committer identities, object filenames, and annotated tag messages; Mode `[2]` verifies history removal per path with explicit exit-code checks.
* **Hard `PUSH` gate & tracked-file guard:** Requires exact case-sensitive `PUSH` before force-pushing, and refuses to wipe tracked rule templates such as `rules.example.txt`.

---

## Terminal Preview

```text
┌────────────────────────────────────────────────────────────────────┐
│ PS> git-scrub                                            [DRY-RUN] │
│ Safe, Isolated Git History Scrubber :: Powered by git-filter-repo  │
└────────────────────────────────────────────────────────────────────┘

[1/5] PREFLIGHT ──────────────────────────────────────────────────────
  [ OK ] git version 2.56.0.windows.2
  [ OK ] Python 3.14.7 (via 'python')
  [ OK ] git-filter-repo ready

[2/5] TARGET & SCOPE ─────────────────────────────────────────────────
  [ OK ] Target URL: https://github.com/owner/repo.git
  [INFO] Cloning isolated copy into temp workspace...
         C:\Users\name\AppData\Local\Temp\git-scrub-20261205-233555\repo
  [INFO] Multiple remote branches detected (2): dev, main
  [ OK ] Ready: All branches (2: dev, main) (18 commits, 2 tag(s))

[3/5] RULES ──────────────────────────────────────────────────────────
  [ OK ] Loaded 2 active rule(s) from rules.txt

[4/5] SCRUB & VERIFY ─────────────────────────────────────────────────
  [ OK ] History rewrite complete
  [ OK ] Updated 4 ref(s)
  [INFO] Scanning 4 history surfaces via Python verifier...
  [ OK ] 0 matches in blobs and commit messages
  [ OK ] 0 matches in author/committer identities
  [ OK ] 0 matches in object filenames
  [ OK ] 0 matches in tag names and annotated tag messages

[5/5] PUSH GATE ──────────────────────────────────────────────────────

┌────────────────────────────────────────────────────────────────────┐
│ SCRUB SUMMARY                                                      │
│ ────────────────────────────────────────────────────────────────── │
│ Target        : https://github.com/owner/repo.git                  │
│ Scope         : All branches (2: dev, main)                        │
│ Tags          : 2 tag(s)                                           │
│ Rewrite       : Mode 1: 2 rule(s), 4 ref(s) updated                │
│ Verification  : CLEAN                                              │
└────────────────────────────────────────────────────────────────────┘

  [INFO] Dry-run complete -- nothing was pushed.
  [ OK ] Cleaned up temporary workspace: C:\Users\name\AppData\Local\Temp\git-scrub-20261205-233555
```

---

## Prerequisites

* **Windows 10 / 11** with Windows PowerShell 5.1 (built-in) or PowerShell 7+ (`pwsh`)
* **Git for Windows** (`git`)
* **Python 3** (`python`, `py`, or `python3`)
* **`git-filter-repo`** — if missing, `git-scrub.ps1` offers to install it automatically via `pip install --user git-filter-repo` and adds your Python `Scripts` folder to `PATH`.

---

## Quick Start & CLI Reference

1. **Clone or download** this repository:
   ```powershell
   git clone https://github.com/rishabhkrmahato/git-scrub.git
   cd git-scrub
   ```

2. **Commit & push any wanted local changes** in your target repository first (scrubbing rewrites remote history).

3. **Run `git-scrub.ps1`** (either shell works):
   ```powershell
   # Windows PowerShell 5.1
   powershell -ExecutionPolicy Bypass -File .\git-scrub.ps1

   # PowerShell 7+
   pwsh -File .\git-scrub.ps1

   # Safe preview without pushing
   pwsh -File .\git-scrub.ps1 -RepoUrl "owner/repo" -DryRun
   ```

4. **Sync your local repo folder on PC** after typing `PUSH`:

   * **Single branch (`main`):**
     ```powershell
     cd C:\path\to\your-target-repo
     git fetch origin --tags --force
     git reset --hard origin/main
     ```
   * **All branches:**
     ```powershell
     cd C:\path\to\your-target-repo
     git fetch origin --prune --tags --force
     git checkout main
     git reset --hard origin/main
     # For any other checked-out branch: git checkout <branch>; git reset --hard origin/<branch>
     ```

> **Optional (full local disk purge):** Git retains pre-scrub objects in your local reflog for ~30–90 days, and unpushed local tags are not overwritten by `fetch --tags`. Close GitHub Desktop / VS Code to avoid file locks, then run:
> ```powershell
> git tag                              # inspect unpushed local tags; remove with: git tag -d <tag>
> git reflog expire --expire=now --all
> git gc --prune=now
> ```

### CLI Options

| Flag | Alias / Variant | Default | Description |
| :--- | :--- | :--- | :--- |
| `-RepoUrl <url>` | Positional `#1` | Prompted | GitHub shorthand (`owner/repo`, `owner/repo.git`), full browser URL (`/tree/...`, `/blob/...`, `?query`, `#fragment`), `git@...`, or `ssh://...` |
| `-RulesFile <path>` | Positional `#2` | `.\rules.txt` | Path to a custom rules file (tracked files like `rules.example.txt` are protected from overwrite and post-scrub wipe) |
| `-DryRun` | — | Off | Clones, rewrites, and runs full verification inside `%TEMP%`, renders the summary card, and skips `PUSH` |
| `-Help` | `-h`, `/?`, `--help`, `-help` | Off | Displays the styled CLI usage card and exits cleanly |

### Interactive Modes

* **`[1]` Replace / redact text across blobs, commit messages & tags:**
  * Loads active rules from `rules.txt` (or your `-RulesFile`) or launches the **Interactive Rule Builder** (`[Enter]` -> `REDACTED`, `NONE` -> empty deletion, custom text).
  * Match type `[1]` (case-insensitive) auto-escapes `\` to `\\` in replacements so Windows paths stay safe in Python `re.sub`; `[3]` (raw regex) supports Python backreferences (`\1`, `\g<1>`).
* **`[2]` Permanently erase file(s) / folder(s) (`--invert-paths`):**
  * Normalizes comma-separated paths (`\` -> `/`, strips quotes and leading `./` or `/`).
  * Pre-checks every path against repository history before rewriting and flags Windows case mismatches or typos.

---

## Manual `rules.txt` Format (Optional)

Copy `rules.example.txt` to `rules.txt` (gitignored) for repeatable batch scrubs:

```text
regex:(?i)old-username==>REDACTED
regex:(?i)temporary-secret==>
regex:(?i)C:\\Users\\oldname==>C:\\Users\\REDACTED
literal:ExactCaseToken==>REDACTED
https://example.com/private-link==>https://example.com/removed
```

If `rules.txt` is missing or has no active rules, `git-scrub.ps1` launches the Interactive Rule Builder automatically.

---

## What Gets Scrubbed vs. What Doesn't

| Target Surface | Mode `[1]` (Text) | Mode `[2]` (Paths) | Notes |
| :--- | :---: | :---: | :--- |
| **File contents (blobs)** across all commits | Scrubbed | File removed | Mode `[1]` rewrites matching text in every historical revision |
| **Commit messages** | Scrubbed | Rebuilt | Applied via `--replace-message` |
| **Specific files / folders** | Contents only | Erased | Mode `[2]` strips matching paths via `--invert-paths` |
| **Tags & annotated tag messages** | Scrubbed | Rewritten | Force-pushed with `--tags --force`; verified by Python stream 4 |
| **Filenames / object paths** | Flagged only | Erased | `--replace-text` does not rename files; Python verifier alerts if a filename matches |
| **Author / committer names & emails** | Flagged only | Preserved | Python verifier flags remaining identity matches; requires `--mailmap` / author rewrite |
| **Third-party forks, caches & exposed keys** | Not affected | Not affected | **Always revoke and rotate** any real API token, password, or private key immediately |

---

## Troubleshooting

### `Authentication failed` or `403` when force-pushing
GitHub rejects HTTPS password auth, and GitHub Desktop stores credentials separately from CLI `git`. Run these two commands once in PowerShell to reset CLI credentials to Git Credential Manager, then re-run `git-scrub.ps1`:

```powershell
git config --global credential.helper manager
"protocol=https`nhost=github.com`n" | git credential reject
```

### Branch protection / `GH006` / `pre-receive hook` rejection
If GitHub blocks force-pushing (`protected branch` or `GH006`), temporarily allow force-pushes (or pause the ruleset) under **GitHub Repo -> Settings -> Branches / Rules -> Rulesets**, re-run `git-scrub.ps1`, and re-enable protection right after syncing.

---

## License

MIT — see [`LICENSE`](./LICENSE).
