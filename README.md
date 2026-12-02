# git-scrub

A safe, interactive **Windows PowerShell** wrapper around [`git-filter-repo`](https://github.com/newren/git-filter-repo) for redacting sensitive text, old usernames, URLs, or accidentally committed files across **every commit and tag** in a Git repository — while preserving your full commit timeline, dates, and author history.

> **Platform:** **Windows only** (Windows PowerShell 5.1+ or PowerShell 7). Uses Windows PowerShell and Git Credential Manager. *(Linux/macOS users can run `git-filter-repo` directly from bash/zsh.)*

---

## Why Use `git-scrub`?

Rewriting Git history by hand is easy to mess up. `git-scrub` wraps `git-filter-repo` with guardrails so you can clean any repository in under a minute without risking your local working copy:

* **Isolated Temp Clone:** Always clones a fresh copy into `%TEMP%` and deletes it afterward — your real local repo folder is never touched while rewriting.
* **Interactive Rule Builder:** No need to memorize `git-filter-repo` syntax or hand-craft `rules.txt` — build case-insensitive, exact-case, or regex rules right inside the terminal (or load an existing `rules.txt`).
* **Smart Repo URL Input:** Paste a browser URL, a branch URL, `github.com/user/repo`, or simple `user/repo` shorthand — `.git` and `https://` are normalized automatically.
* **Built-In Verification:** Scans every commit diff and commit message after rewriting and confirms **`0` matches remain** before showing the push gate.
* **Tags Included:** Force-pushes both the branch and rewritten Git tags (`--tags --force`) so old tags don't stay pinned to un-scrubbed commits.
* **Hard Safety Gate:** Requires typing **`PUSH`** (all caps) before anything on GitHub is modified, and offers to wipe `rules.txt` immediately afterward.
* **Gitignored Rules:** `rules.txt` is listed in `.gitignore` so the strings you are scrubbing can never be committed accidentally.

---

## Prerequisites

* **Windows 10 / 11** with PowerShell 5.1+ (built-in) or PowerShell 7
* **Git for Windows** (`git`)
* **Python 3** (`python` / `py`)
* **`git-filter-repo`** — if not installed yet, `git-scrub.ps1` offers to install it automatically via `pip install --user git-filter-repo`.

---

## Quick Start

1. **Clone or download** this repository:
   ```powershell
   git clone https://github.com/rishabhkrmahato/git-scrub.git
   cd git-scrub
   ```

2. **Make sure your target repo has no uncommitted local edits** (commit & push anything you want to keep first).

3. **Run the scrubber:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\git-scrub.ps1
   ```

4. **Follow the interactive prompts:**
   * **Repository URL** — any of these formats work:
     * `https://github.com/owner/repo` *(copy straight from your browser address bar)*
     * `https://github.com/owner/repo.git`
     * `github.com/owner/repo`
     * `owner/repo` *(GitHub shorthand)*
     * `https://github.com/owner/repo/tree/main` *(branch links are auto-cleaned)*
     * Any standard HTTPS/SSH Git URL (GitLab, Bitbucket, etc.)
   * **Choose a mode:**
     * **`[1]` Replace / redact text** across all file blobs and commit messages (uses existing `rules.txt` or opens the built-in interactive rule builder).
     * **`[2]` Permanently erase file(s) or folder(s)** from the entire commit history (e.g. `.env`, `secrets/key.json`).
   * **Inspect the verification output** (`0 matches remaining`) and rebuilt commit log.
   * **Type `PUSH`** to force-push the clean history + updated tags to GitHub.

5. **Sync your local repo folder on PC** (so GitHub Desktop and local Git match the clean commit hashes and tags):
   ```powershell
   cd C:\path	o\your-target-repo
   git fetch origin --tags --force
   git reset --hard origin/main
   ```
   *(Replace `main` with your default branch name if different.)*

> **Optional (full local disk cleanup):** Git keeps old pre-scrub objects in your local reflog for ~30–90 days, and any *unpushed* local tags won't be overwritten by `fetch --tags`. To purge them locally too (close GitHub Desktop / VS Code first to avoid Windows folder locks):
   > ```powershell
   > git tag                              # check for any unpushed local tags; delete with: git tag -d <tag>
   > git reflog expire --expire=now --all
   > git gc --prune=now
   > ```

---

## Manual `rules.txt` Format (Optional)

If you have a long list of replacements, copy `rules.example.txt` to `rules.txt` (gitignored) and add one rule per line before running the script:

```text
regex:(?i)old-username==>REDACTED
literal:ExactCaseToken==>REDACTED
https://example.com/private-link==>https://example.com/removed
```

If `rules.txt` is missing or empty, `git-scrub.ps1` automatically walks you through creating rules interactively.

---

## Troubleshooting

### `Authentication failed` when force-pushing
GitHub no longer accepts passwords over HTTPS, and GitHub Desktop stores its login separately from command-line `git`. Run these two lines once in PowerShell to switch CLI `git` to browser sign-in, then re-run `git-scrub.ps1`:

```powershell
git config --global credential.helper manager
"protocol=https`nhost=github.com`n" | git credential reject
```

A browser sign-in prompt will pop up on the next `PUSH`.

---

## Important Security Notes

* **Solo repos vs. shared repos:** Force-pushing rewrites commit hashes. If anyone else has a clone of the repo, they will need to re-clone or reset to `origin/main`.
* **Real passwords / API keys:** Rewriting Git history cleans your repository, but automated bots scan public GitHub pushes within seconds. If an actual secret or API token was ever exposed publicly, **always revoke and rotate the credential** in addition to scrubbing history.
* **GitHub cache:** Commit diffs, branches, tags, and search reflect the scrubbed history immediately after force-pushing; GitHub's background garbage collection cleans up unreferenced old objects asynchronously.

---

## License

MIT — see [`LICENSE`](./LICENSE).
