<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="./banner-light.svg" />
    <img src="./banner-dark.svg" alt="git-scrub — Safe, Isolated Git History Scrubber for Windows" width="100%" />
  </picture>

  <p><strong>Safe, isolated Windows PowerShell wrapper around <code>git-filter-repo</code> for scrubbing text, commit/tag messages, or leaked paths across full Git history.</strong></p>

  <p>
    <img src="https://img.shields.io/badge/PowerShell-5.1_%26_7+-5391FE?style=flat-square&logo=powershell&logoColor=white" alt="PowerShell 5.1 & 7+" />
    <img src="https://img.shields.io/badge/Platform-Windows-0078D6?style=flat-square&logo=windows&logoColor=white" alt="Windows" />
    <img src="https://img.shields.io/badge/Engine-git--filter--repo-D4AF6A?style=flat-square&logo=git&logoColor=070708" alt="git-filter-repo" />
    <img src="https://img.shields.io/badge/License-MIT-10B981?style=flat-square" alt="MIT License" />
  </p>
</div>

> **Which Mode Do I Need?**
> - **Mode `[1]` (Text & Message Scrub):** Redact or delete leaked text, secrets, URLs, or usernames *inside* file contents, commit messages, and tags.
> - **Mode `[2]` (File / Folder Erase):** Permanently remove leaked files or folders (such as `.env`, `*.key`, or `app/[id]/page.tsx`) from every commit in history.
>
> Your local working folders are **never touched** — every scrub runs inside a fresh bare clone in `%TEMP%`, and `-DryRun` is zero-risk.

> **Platform:** **Windows** (`powershell.exe` 5.1+ or `pwsh.exe` 7+) with Git for Windows and Python 3. *(Linux/macOS users can invoke `git-filter-repo` directly from bash/zsh.)*

---

## Safety Pipeline

```text
Remote Repo ─▶ %TEMP% Bare Clone ─▶ Rewrite & Streaming Python Verify ─▶ Summary & PUSH Gate ─▶ Shred %TEMP%
```

* **Zero local disk mutation:** Always clones with `git clone --bare --progress` (`core.longpaths=true`) into `%TEMP%\git-scrub-<stamp>\repo.git` — no working tree is ever checked out, avoiding Windows `MAX_PATH`, case-collision, and LFS smudge issues. Local paths are rejected upfront.
* **True branch & tag isolation:** Reads branches directly from `refs/heads` (and resolves default branch via `symbolic-ref HEAD`). When choosing `[2] Default branch only`, other local branches and unmerged tags are pruned inside the disposable `%TEMP%` clone only — never on the remote.
* **Live progress & interactive auth pass-through:** Runs `git clone`, `git filter-repo`, and `git push` directly against the console so native `--progress` bars and SSH / Git Credential Manager prompts work smoothly.
* **Dry-run mode (`-DryRun`):** Runs the complete bare clone, rewrite, and 4-surface streaming Python verification without modifying anything on remote or prompting to wipe `rules.txt`.
* **O(1)-RAM streaming Python verification:** Mode `[1]` streams commit messages, identities, filenames (`log --all -m --name-only`, catching duplicate-content paths), and tags (names, tagger names/emails, and annotated messages) via `Popen`, and scans unique blobs via `git cat-file --batch` (1 MiB chunks with 4 KiB overlap for blobs > 2 MiB) across `regex:`, `glob:` (including `*`, `?`, `[0-9]`, `[!a-z]`), `literal:`, and plain rules; Mode `[2]` verifies history removal per path with literal/glob parity.
* **Auto-skip & hard `PUSH` gate:** Automatically skips pushing when 0 refs changed (`NO CHANGES`), warns if pushing default-branch-only scope, requires exact `FORCE-PUSH` with a red warning if `LEAKS FOUND`, requires exact `PUSH` otherwise, pushes explicit refspecs (`refs/heads/*:refs/heads/*` + `refs/tags/*:refs/tags/* --force`, never combining `--all` and `--tags`), protects tracked rule files (`git -C <dir> ls-files`), and only prompts to clear `rules.txt` after a successful, non-dry-run push.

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
  [INFO] Cloning isolated bare copy into temp workspace...
         C:\Users\name\AppData\Local\Temp\git-scrub-20261230-162000\repo.git
  Cloning into bare repository '...repo.git'...
  [INFO] Multiple branches detected (2): dev, main
  [ OK ] Ready: All branches (2: dev, main) (18 commits, 2 tag(s))

[3/5] RULES ──────────────────────────────────────────────────────────
  [ OK ] Loaded 2 active rule(s) from rules.txt

[4/5] SCRUB & VERIFY ─────────────────────────────────────────────────
  [INFO] Running git-filter-repo (files + commit messages + tags)...
  [ OK ] History rewrite complete
  [ OK ] Updated 4 ref(s)
  [INFO] Scanning 4 history surfaces via streaming Python verifier...
  [ OK ] 0 matches in blobs and commit messages
  [ OK ] 0 matches in author/committer identities
  [ OK ] 0 matches in object filenames
  [ OK ] 0 matches in tag names, taggers, and annotated tag messages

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
  [ OK ] Cleaned up temporary workspace: C:\Users\name\AppData\Local\Temp\git-scrub-20261230-162000
```

---

## Prerequisites

* **Windows 10 / 11** with Windows PowerShell 5.1 (built-in) or PowerShell 7+ (`pwsh`)
* **Git for Windows** (`git`)
* **Python 3** (`python`, `py`, or `python3`)
* **`git-filter-repo`** — if missing, `git-scrub.ps1` offers to install it automatically via `pip install --user git-filter-repo` and adds your Python `Scripts` folder to `PATH`.

---

## Quick Start & CLI Reference

1. **Clone the repository** or **download `git-scrub.ps1` directly** (standalone single-file script):
   ```powershell
   # Option A: clone repo
   git clone https://github.com/rishabhkrmahato/git-scrub.git
   cd git-scrub

   # Option B: standalone download
   Invoke-WebRequest -Uri "https://raw.githubusercontent.com/rishabhkrmahato/git-scrub/main/git-scrub.ps1" -OutFile ".\git-scrub.ps1"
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

> **WARNING — Never run `git pull` and push back:** After rewriting history, **never run `git pull` and push back**, or you will merge the old commits and push the scrubbed secrets right back to remote. Always use `git fetch` + `git reset --hard` above (or re-clone fresh).

> **Optional (full local disk purge):** Git retains pre-scrub objects in your local reflog for ~30–90 days, and unpushed local tags are not overwritten by `fetch --tags`. Close any GUI Git clients or editors holding locks on `.git`, then run:
> ```powershell
> git tag                              # inspect unpushed local tags; remove with: git tag -d <tag>
> git reflog expire --expire=now --all
> git gc --prune=now
> ```

## Team & Complex Repo Notes

* **Collaborators must hard-reset or re-clone:** Anyone with an existing clone must run `git fetch origin --prune --tags --force` + `git reset --hard origin/<branch>` (or re-clone). Warn teammates never to `git pull` and push back.
* **Commit signatures invalidated:** Rewriting commits changes commit SHAs, which invalidates GPG / SSH commit signatures on rewritten commits.
* **GitHub pull request cache (`refs/pull/*`):** Force-pushing rewrites branches and tags, not GitHub's read-only PR refs or cached web views. For sensitive leaks on GitHub, contact **GitHub Support** to request a cache/object purge after scrubbing.
* **Rotate leaked credentials immediately:** History scrubbing cannot recall forks, CI logs, or search/archive mirrors. Always **revoke and rotate** exposed API keys, tokens, or passwords right away.

### CLI Options

| Flag | Alias / Variant | Default | Description |
| :--- | :--- | :--- | :--- |
| `-RepoUrl <url>` | Positional `#1` | Prompted | GitHub shorthand (`owner/repo`, `owner/repo.git`), full browser URL (`/tree/...`, `/blob/...`, `?query`, `#fragment`), `git@...`, or `ssh://...` (local paths are rejected) |
| `-RulesFile <path>` | Positional `#2` | `.\rules.txt` | Path to a custom rules file (tracked files in any repo, such as `rules.example.txt`, are protected from overwrite and post-scrub wipe) |
| `-DryRun` | — | Off | Clones bare, rewrites, and runs full streaming verification inside `%TEMP%`, renders the summary card, skips `PUSH`, and never prompts to wipe `rules.txt` |
| `-Help` | `-h`, `/?`, `--help`, `-help` | Off | Displays the styled CLI usage card and exits cleanly |

### Interactive Modes

* **`[1]` Replace / redact text across blobs, commit messages & tags:**
  * Loads active rules from `rules.txt` (or your `-RulesFile`) or launches the **Interactive Rule Builder** (`[Enter]` -> `REDACTED`, `NONE` -> empty deletion, custom text).
  * Match type `[1]` (case-insensitive) auto-escapes `\` to `\\` in replacements so Windows paths stay safe in Python `re.sub`; `[3]` (raw regex) validates syntax upfront via Python `re.compile(..., re.MULTILINE)` and supports backreferences (`\1`, `\g<1>`).
* **`[2]` Permanently erase file(s) / folder(s) (`--invert-paths`):**
  * Normalizes comma-separated paths (`\` -> `/`, strips quotes and leading `./` or `/`).
  * **Wildcard vs. literal parity:** Patterns containing `*` or `?` (e.g. `*.env`, `secrets/*.key`) use `--path-glob` and standard pathspecs; everything else — including bracketed routes like `app/[id]/page.tsx` — stays strictly literal via `--path` and `:(literal)<path>`.
  * Pre-checks every path against repository history before rewriting and uses `git rev-list --all --objects` to suggest fixes for Windows case mismatches or typos.

---

## Manual `rules.txt` Format (Optional)

Copy `rules.example.txt` to `rules.txt` (gitignored) for repeatable batch scrubs:

```text
regex:(?i)old-username==>REDACTED
regex:(?i)temporary-secret==>
regex:(?i)C:\\Users\\oldname==>C:\\Users\\REDACTED
glob:secret_token_*==>REDACTED
literal:ExactCaseToken==>REDACTED
https://example.com/private-link==>https://example.com/removed
```

> **Rule Tips:**
> - `glob:` wildcards like `glob:secret_token_*` match **to the end of the line** (which can swallow closing quotes or braces). For a single token, prefer `regex:secret_token_[A-Za-z0-9_]+==>REDACTED`.
> - When using `^` or `$` line anchors inside `regex:` rules, prefix the pattern with `(?m)` (e.g. `regex:(?m)^SECRET=.*$==>SECRET=REDACTED`) so `git-filter-repo` matches per line.

If `rules.txt` is missing or has no active rules, `git-scrub.ps1` launches the Interactive Rule Builder automatically.

---

## What Gets Scrubbed vs. What Doesn't

| Target Surface | Mode `[1]` (Text) | Mode `[2]` (Paths) | Notes |
| :--- | :---: | :---: | :--- |
| **File contents (blobs)** across all commits | Scrubbed | File removed | Mode `[1]` rewrites matching text in every historical revision |
| **Commit messages** | Scrubbed | Rebuilt | Applied via `--replace-message` |
| **Specific files / folders** | Contents only | Erased | Mode `[2]` strips matching paths via `--invert-paths` |
| **Tags & annotated tag messages** | Scrubbed | Rewritten | Force-pushed via explicit `refs/tags/*:refs/tags/* --force`; Python stream 4 verifies tag names, tagger names/emails, and annotated messages |
| **Filenames / object paths** | Flagged only | Erased | `--replace-text` does not rename files; Python verifier alerts if a filename matches |
| **Author / committer names & emails** | Flagged only | Preserved | Python verifier flags remaining identity matches; requires `--mailmap` / author rewrite |
| **Third-party forks, caches & exposed keys** | Not affected | Not affected | **Always revoke and rotate** any real API token, password, or private key immediately |

---

## Troubleshooting

### `Authentication failed` or `403` when force-pushing
GitHub rejects HTTPS password auth, and GUI Git clients may store credentials separately from CLI `git`. Run these two commands once in PowerShell to reset CLI credentials to Git Credential Manager, then re-run `git-scrub.ps1`:

```powershell
git config --global credential.helper manager
"protocol=https`nhost=github.com`n" | git credential reject
```

### Branch protection / `GH006` / `pre-receive hook` rejection
If GitHub blocks force-pushing (`protected branch` or `GH006`), temporarily allow force-pushes (or pause the ruleset) under **GitHub Repo -> Settings -> Branches / Rules -> Rulesets**, re-run `git-scrub.ps1`, and re-enable protection right after syncing.

---

## License

MIT — see [`LICENSE`](./LICENSE).
