<#
.SYNOPSIS
    Safe, interactive Git history scrubber for Windows powered by git-filter-repo.
    Always works inside a fresh temporary clone — never touches your local working folder.

.DESCRIPTION
    Supports two modes:
      1. Replace / redact text across all file blobs and commit messages
         (includes a built-in interactive rule builder, or uses gitignored rules.txt)
      2. Permanently erase accidentally committed file(s) or folder(s) from entire history

.EXAMPLE
    .\git-scrub.ps1
    .\git-scrub.ps1 -RepoUrl "owner/repo"
    .\git-scrub.ps1 -RepoUrl "https://github.com/owner/repo"
#>

[CmdletBinding()]
param(
    [string]$RepoUrl = "",
    [string]$RulesFile = ""
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($RulesFile)) {
    $RulesFile = Join-Path $ScriptDir "rules.txt"
}

function Write-Step([string]$Msg) {
    Write-Host "`n==> $Msg" -ForegroundColor Cyan
}

function Write-Ok([string]$Msg) {
    Write-Host "  [OK] $Msg" -ForegroundColor Green
}

function Write-Warn([string]$Msg) {
    Write-Host "  [!] $Msg" -ForegroundColor Yellow
}

function Write-Err([string]$Msg) {
    Write-Host "  [X] $Msg" -ForegroundColor Red
}

function Find-PythonCmd {
    foreach ($cmd in @("python", "py", "python3")) {
        if (Get-Command $cmd -ErrorAction SilentlyContinue) {
            try {
                $ver = & $cmd --version 2>&1
                if ($LASTEXITCODE -eq 0 -and ($ver -match "Python 3")) {
                    return $cmd
                }
            } catch {}
        }
    }
    return $null
}

function Add-PythonScriptsToPath([string]$PyCmd) {
    $pyCode = @"
import os, site, sysconfig
paths = []
for scheme in (None, 'nt_user', 'posix_user'):
    try:
        p = sysconfig.get_path('scripts', scheme) if scheme else sysconfig.get_path('scripts')
        if p and os.path.isdir(p) and p not in paths:
            paths.append(p)
    except Exception:
        pass
try:
    ub = site.getuserbase()
    if ub:
        for sub in ('Scripts', 'bin'):
            p = os.path.join(ub, sub)
            if os.path.isdir(p) and p not in paths:
                paths.append(p)
except Exception:
    pass
print(';'.join(paths))
"@
    try {
        $extra = (& $PyCmd -c $pyCode 2>$null).Trim()
        if ($extra) {
            foreach ($dir in ($extra -split ";")) {
                if ($dir -and ($env:PATH -notlike "*$dir*")) {
                    $env:PATH = "$dir;$env:PATH"
                }
            }
        }
    } catch {}
}

function Test-FilterRepo {
    try {
        $null = & git filter-repo --version 2>&1
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Ensure-Prerequisites {
    Write-Step "Checking prerequisites (git, Python 3, git-filter-repo)"

    if (-not (Get-Command "git" -ErrorAction SilentlyContinue)) {
        Write-Err "Git is not installed or not on PATH. Install Git for Windows and retry."
        exit 1
    }
    Write-Ok (git --version)

    $py = Find-PythonCmd
    if (-not $py) {
        Write-Err "Python 3 was not found on PATH. Install Python 3 and retry."
        exit 1
    }
    Write-Ok (& $py --version)

    Add-PythonScriptsToPath $py

    if (-not (Test-FilterRepo)) {
        Write-Warn "git-filter-repo is not installed yet."
        $ans = Read-Host "  Install git-filter-repo now via '$py -m pip install --user git-filter-repo'? (Y/N)"
        if ($ans -notmatch "^[Yy]$") {
            Write-Err "Cannot continue without git-filter-repo."
            exit 1
        }
        & $py -m pip install --user --upgrade git-filter-repo
        if ($LASTEXITCODE -ne 0) {
            Write-Err "pip install failed."
            exit 1
        }
        Add-PythonScriptsToPath $py
        if (-not (Test-FilterRepo)) {
            Write-Err "git-filter-repo installed, but 'git filter-repo' is still not on PATH. Restart PowerShell and retry."
            exit 1
        }
    }
    Write-Ok "git-filter-repo ready"
}

function Normalize-RepoUrl([string]$Raw) {
    $u = $Raw.Trim()
    if ([string]::IsNullOrWhiteSpace($u)) { return "" }

    # Keep SSH URLs intact (e.g. git@github.com:user/repo.git)
    if ($u -match "^git@") { return $u }

    # Shorthand: owner/repo
    if ($u -match "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$") {
        return "https://github.com/$u.git"
    }

    # Any GitHub URL (with or without https://, www., .git, or trailing /tree/main...)
    if ($u -match "^(?:https?://)?(?:www\.)?github\.com/([^/\s]+)/([^/\s]+?)(?:\.git)?(?:/.*)?$") {
        $owner = $Matches[1]
        $repo = $Matches[2]
        return "https://github.com/$owner/$repo.git"
    }

    # Other Git hosts (GitLab, Bitbucket, etc.) missing scheme
    if ($u -notmatch "^https?://" -and $u -match "^[A-Za-z0-9.-]+\.[A-Za-z]{2,}/") {
        $u = "https://$u"
    }

    return $u
}

function Parse-RuleLines([string]$Path) {
    $cleanLines = New-Object System.Collections.Generic.List[string]
    $verifyTerms = New-Object System.Collections.Generic.List[object]

    if (-not (Test-Path -LiteralPath $Path)) {
        return [PSCustomObject]@{
            CleanLines  = $cleanLines
            VerifyTerms = $verifyTerms
        }
    }

    foreach ($raw in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
        $line = $raw.Trim()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line.StartsWith("#")) { continue }
        $cleanLines.Add($line)

        if ($line -match "^(.*?)==>") {
            $lhs = $Matches[1]
            if ($lhs.StartsWith("regex:")) {
                $pattern = $lhs.Substring(6)
                $pattern = $pattern -replace "^\(\?[a-zA-Z]+\)", ""
                $verifyTerms.Add([PSCustomObject]@{ Kind = "regex"; Term = $pattern; Label = $lhs.Substring(6) })
            } elseif ($lhs.StartsWith("literal:")) {
                $lit = $lhs.Substring(8)
                $verifyTerms.Add([PSCustomObject]@{ Kind = "literal"; Term = $lit; Label = $lit })
            } else {
                $verifyTerms.Add([PSCustomObject]@{ Kind = "literal"; Term = $lhs; Label = $lhs })
            }
        } else {
            $verifyTerms.Add([PSCustomObject]@{ Kind = "literal"; Term = $line; Label = $line })
        }
    }

    return [PSCustomObject]@{
        CleanLines  = $cleanLines
        VerifyTerms = $verifyTerms
    }
}

function Build-RulesInteractive([string]$TargetPath) {
    Write-Step "Interactive Rule Builder (saved to gitignored rules.txt)"
    Write-Host "  Add one or more strings/URLs to redact. Press Enter on an empty line when finished." -ForegroundColor Gray

    $built = New-Object System.Collections.Generic.List[string]
    $idx = 1

    while ($true) {
        $find = Read-Host "`n  Rule #$idx - Text, username, or URL to erase (blank to finish)"
        if ([string]::IsNullOrWhiteSpace($find)) {
            if ($built.Count -eq 0) {
                Write-Warn "At least one rule is required (or press Ctrl+C to exit)."
                continue
            }
            break
        }

        $repl = Read-Host "  Replace with [press Enter for REDACTED]"
        if ([string]::IsNullOrEmpty($repl)) {
            $repl = "REDACTED"
        }

        Write-Host "  Match type: [1] Case-insensitive (recommended)  [2] Exact case  [3] Raw regex" -ForegroundColor Gray
        $matchType = (Read-Host "  Select 1, 2, or 3 [default: 1]").Trim()
        if ([string]::IsNullOrWhiteSpace($matchType)) { $matchType = "1" }

        $ruleLine = ""
        if ($matchType -eq "2") {
            $ruleLine = "literal:$find==>$repl"
        } elseif ($matchType -eq "3") {
            $ruleLine = "regex:$find==>$repl"
        } else {
            $escaped = [regex]::Escape($find)
            $ruleLine = "regex:(?i)$escaped==>$repl"
        }

        $built.Add($ruleLine)
        Write-Ok "Added: $ruleLine"
        $idx++
    }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($TargetPath, ($built -join "`n") + "`n", $utf8NoBom)
    Write-Ok "Saved $($built.Count) rule(s) to $TargetPath"
}

# =========================================================
# Main Interactive Flow
# =========================================================
Write-Host "=======================================================" -ForegroundColor DarkCyan
Write-Host "  git-scrub :: Safe Git History Scrubber (Windows PS)" -ForegroundColor Cyan
Write-Host "=======================================================" -ForegroundColor DarkCyan

Ensure-Prerequisites

if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    Write-Host "`nEnter your GitHub repo link (any of these work):" -ForegroundColor White
    Write-Host "  - https://github.com/username/repo   (copy straight from browser)" -ForegroundColor Gray
    Write-Host "  - github.com/username/repo" -ForegroundColor Gray
    Write-Host "  - username/repo                      (GitHub shorthand)" -ForegroundColor Gray
    $RepoUrl = Read-Host "Repository"
}

$RepoUrl = Normalize-RepoUrl $RepoUrl
if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
    Write-Err "No repository URL provided. Exiting."
    exit 1
}
Write-Ok "Normalized repo URL: $RepoUrl"

Write-Host "`nChoose scrub mode:" -ForegroundColor White
Write-Host "  [1] Replace / redact text across all files & commit messages"
Write-Host "  [2] Permanently erase specific file(s) / folder(s) from entire history"
$mode = (Read-Host "Select 1 or 2").Trim()

if ($mode -ne "1" -and $mode -ne "2") {
    Write-Err "Invalid selection. Exiting."
    exit 1
}

$parsedRules = $null
$pathsToRemove = New-Object System.Collections.Generic.List[string]

if ($mode -eq "1") {
    $existing = Parse-RuleLines $RulesFile
    if ($existing.CleanLines.Count -gt 0) {
        Write-Step "Found $($existing.CleanLines.Count) active rule(s) in rules.txt:"
        foreach ($r in $existing.CleanLines) {
            Write-Host "    $r" -ForegroundColor Gray
        }
        Write-Host "`n  [1] Use existing rules.txt" -ForegroundColor White
        Write-Host "  [2] Build new rules interactively (replaces rules.txt)" -ForegroundColor White
        $ruleChoice = (Read-Host "Select 1 or 2 [default: 1]").Trim()
        if ($ruleChoice -eq "2") {
            Build-RulesInteractive $RulesFile
        }
    } else {
        Write-Warn "No active rules found in rules.txt — launching interactive rule builder."
        Build-RulesInteractive $RulesFile
    }

    $parsedRules = Parse-RuleLines $RulesFile
    if ($parsedRules.CleanLines.Count -eq 0) {
        Write-Err "No active rules available. Exiting."
        exit 1
    }
    Write-Ok "Ready with $($parsedRules.CleanLines.Count) rule(s)"
} else {
    Write-Host "`nEnter repo-relative file/folder paths to erase (comma-separated)." -ForegroundColor Gray
    Write-Host "Example: .env, secrets/key.json, old-folder/" -ForegroundColor Gray
    $rawPaths = (Read-Host "Paths to erase").Trim()
    foreach ($p in ($rawPaths -split ",")) {
        $tp = $p.Trim().TrimStart("/").Replace("\", "/")
        if ($tp) { $pathsToRemove.Add($tp) }
    }
    if ($pathsToRemove.Count -eq 0) {
        Write-Err "No paths provided. Exiting."
        exit 1
    }
    Write-Ok "Paths queued for permanent removal: $($pathsToRemove -join ', ')"
}

# Create isolated temp workspace
$Stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$TempBase = Join-Path $env:TEMP "git-scrub-$Stamp"
$CloneDir = Join-Path $TempBase "repo"
New-Item -ItemType Directory -Path $TempBase -Force | Out-Null

$OrigLoc = Get-Location

try {
    Write-Step "Cloning fresh temporary copy into $CloneDir"
    & git clone $RepoUrl $CloneDir
    if ($LASTEXITCODE -ne 0) {
        throw "git clone failed. Check the repo URL and GitHub authentication."
    }

    Set-Location $CloneDir
    $Branch = (& git branch --show-current).Trim()
    if ([string]::IsNullOrWhiteSpace($Branch)) { $Branch = "main" }
    $CommitCount = (& git rev-list --count HEAD).Trim()
    $TagList = @(& git tag)
    Write-Ok "Cloned branch '$Branch' ($CommitCount commits, $($TagList.Count) tag(s))"

    if ($mode -eq "1") {
        # Write UTF-8 WITHOUT BOM so git-filter-repo parses line 1 cleanly on Windows
        $TempRulesUtf8 = Join-Path $TempBase "rules-clean.txt"
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($TempRulesUtf8, ($parsedRules.CleanLines -join "`n") + "`n", $utf8NoBom)

        Write-Step "Rewriting Git history (files + commit messages + tags)"
        & git filter-repo --force --replace-text $TempRulesUtf8 --replace-message $TempRulesUtf8
        if ($LASTEXITCODE -ne 0) {
            throw "git filter-repo failed."
        }
        Write-Ok "History rewrite complete"

        Write-Step "Verifying zero matches remain across entire history"
        $allClean = $true
        foreach ($item in $parsedRules.VerifyTerms) {
            if ([string]::IsNullOrWhiteSpace($item.Term)) { continue }
            if ($item.Kind -eq "regex") {
                $diffHits = & git log --all -i -G $item.Term --oneline
                $msgHits  = & git log --all -i --grep $item.Term --oneline
            } else {
                $diffHits = & git log --all -i -S $item.Term --oneline
                $msgHits  = & git log --all -i --grep $item.Term --oneline
            }
            if ($diffHits -or $msgHits) {
                $allClean = $false
                Write-Err "Still found matches for '$($item.Label)'!"
                if ($diffHits) { Write-Host ($diffHits -join "`n") -ForegroundColor Red }
                if ($msgHits)  { Write-Host ($msgHits -join "`n") -ForegroundColor Red }
            } else {
                Write-Ok "0 matches remaining for '$($item.Label)' (diffs & commit messages)"
            }
        }
        if (-not $allClean) {
            Write-Warn "Review the remaining matches above before deciding whether to push."
        }
    } else {
        Write-Step "Erasing path(s) from entire Git history"
        $argsList = @("filter-repo", "--force", "--invert-paths")
        foreach ($p in $pathsToRemove) {
            $argsList += "--path"
            $argsList += $p
        }
        & git @argsList
        if ($LASTEXITCODE -ne 0) {
            throw "git filter-repo failed."
        }
        Write-Ok "Path removal complete"

        Write-Step "Verifying path(s) no longer exist in any commit"
        foreach ($p in $pathsToRemove) {
            $hits = & git log --all --oneline -- $p
            if ($hits) {
                Write-Err "Still found history entries for '$p'!"
            } else {
                Write-Ok "0 history entries remaining for '$p'"
            }
        }
    }

    Write-Step "Rebuilt commit timeline preview (latest 15 commits)"
    & git log --oneline -n 15

    # Re-add origin (git-filter-repo intentionally removes origin as a safety brake)
    $existingOrigin = (& git remote 2>$null) -contains "origin"
    if ($existingOrigin) {
        & git remote set-url origin $RepoUrl
    } else {
        & git remote add origin $RepoUrl
    }

    Write-Step "Final Confirmation Gate"
    Write-Host "  Target: $RepoUrl (branch: $Branch, tags: $($TagList.Count))" -ForegroundColor White
    Write-Host "  Action: git push origin $Branch --tags --force" -ForegroundColor Yellow
    $confirm = Read-Host "`nType PUSH to force-push the clean history (anything else cancels safely)"

    if ($confirm -ceq "PUSH") {
        Write-Step "Force-pushing clean history and tags to origin/$Branch"
        & git push origin $Branch --tags --force
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "If this failed due to GitHub authentication, run these two lines once and retry:"
            Write-Host '    git config --global credential.helper manager' -ForegroundColor Gray
            Write-Host '    "protocol=https`nhost=github.com`n" | git credential reject' -ForegroundColor Gray
            throw "git push --force failed."
        }
        Write-Ok "Clean history pushed to GitHub successfully!"

        if ($mode -eq "1" -and (Test-Path -LiteralPath $RulesFile)) {
            $wipe = Read-Host "`nClear rules.txt now so scrubbed strings don't linger on disk? (Y/N)"
            if ($wipe -match "^[Yy]$") {
                $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
                [System.IO.File]::WriteAllText($RulesFile, "# Cleared after scrub on $(Get-Date -Format 'dd-MM-yyyy HH:mm')`n", $utf8NoBom)
                Write-Ok "rules.txt cleared."
            }
        }

        Write-Host "`n-------------------------------------------------------" -ForegroundColor DarkCyan
        Write-Host "  NEXT STEP: Sync your local repo folder on PC" -ForegroundColor Cyan
        Write-Host "-------------------------------------------------------" -ForegroundColor DarkCyan
        Write-Host "  Open Terminal in your real local repo folder and run:" -ForegroundColor White
        Write-Host "    git fetch origin --tags --force" -ForegroundColor Green
        Write-Host "    git reset --hard origin/$Branch" -ForegroundColor Green
        Write-Host ""
    } else {
        Write-Warn "Push cancelled. Nothing on GitHub was changed."
    }
} finally {
    Set-Location $OrigLoc
    if (Test-Path -LiteralPath $TempBase) {
        Remove-Item -LiteralPath $TempBase -Recurse -Force -ErrorAction SilentlyContinue
        Write-Ok "Cleaned up temporary workspace: $TempBase"
    }
}
