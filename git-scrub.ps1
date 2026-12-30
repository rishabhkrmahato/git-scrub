# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Rishabh Kumar Mahato (rishabhkrm) | https://github.com/rishabhkrmahato/git-scrub
<#
.SYNOPSIS
    Safe, interactive Git history scrubber for Windows powered by git-filter-repo.
    Always works inside a fresh temporary clone -- never touches your local working folder.

.DESCRIPTION
    Supports two modes:
      1. Replace / redact text across all file blobs, commit messages, and tag messages
         (includes a built-in interactive rule builder, or uses gitignored rules.txt)
      2. Permanently erase accidentally committed file(s) or folder(s) from entire history

.PARAMETER RepoUrl
    Target Git repository URL or GitHub shorthand (e.g. owner/repo).

.PARAMETER RulesFile
    Path to rules file (defaults to rules.txt alongside git-scrub.ps1).

.PARAMETER DryRun
    Runs the full clone, rewrite, and verification inside %TEMP% without pushing.

.PARAMETER Help
    Displays the styled CLI usage card and exits.

.EXAMPLE
    .\git-scrub.ps1
    .\git-scrub.ps1 -RepoUrl "owner/repo"
    .\git-scrub.ps1 -RepoUrl "https://github.com/owner/repo" -DryRun
    .\git-scrub.ps1 -RepoUrl "owner/repo" -RulesFile .\custom.local.txt
#>

[CmdletBinding()]
param(
    [string]$RepoUrl = "",
    [string]$RulesFile = "",
    [switch]$DryRun,
    [Alias("h", "-help")][switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs
)

$ErrorActionPreference = "Stop"

# Box-drawing characters constructed at runtime so this source file remains 100% 7-bit ASCII
$script:BoxTL = [char]0x250C
$script:BoxTR = [char]0x2510
$script:BoxBL = [char]0x2514
$script:BoxBR = [char]0x2518
$script:BoxH  = [char]0x2500
$script:BoxV  = [char]0x2502

function New-RuleLine([int]$Width) {
    if ($Width -le 0) { return "" }
    return (New-Object System.String ($script:BoxH, $Width))
}

function Write-HeaderBanner([bool]$IsDryRun) {
    $inner = 68
    $top = "$($script:BoxTL)$(New-RuleLine $inner)$($script:BoxTR)"
    $bot = "$($script:BoxBL)$(New-RuleLine $inner)$($script:BoxBR)"
    $titleLeft = "PS> git-scrub"
    $badge = if ($IsDryRun) { "[DRY-RUN]" } else { "" }
    $sub = "Safe, Isolated Git History Scrubber :: Powered by git-filter-repo"

    Write-Host ""
    Write-Host $top -ForegroundColor DarkCyan

    Write-Host "$($script:BoxV) " -ForegroundColor DarkCyan -NoNewline
    Write-Host "PS> " -ForegroundColor Cyan -NoNewline
    Write-Host "git-scrub" -ForegroundColor White -NoNewline
    $used = 1 + $titleLeft.Length
    if ($IsDryRun) {
        $pad = $inner - $used - $badge.Length - 1
        if ($pad -lt 1) { $pad = 1 }
        Write-Host (" " * $pad) -NoNewline
        Write-Host $badge -ForegroundColor Yellow -NoNewline
        Write-Host " $($script:BoxV)" -ForegroundColor DarkCyan
    } else {
        $pad = $inner - $used
        if ($pad -lt 0) { $pad = 0 }
        Write-Host (" " * $pad) -NoNewline
        Write-Host $script:BoxV -ForegroundColor DarkCyan
    }

    $subPad = $inner - 1 - $sub.Length
    if ($subPad -lt 0) { $subPad = 0 }
    Write-Host "$($script:BoxV) " -ForegroundColor DarkCyan -NoNewline
    Write-Host $sub -ForegroundColor DarkGray -NoNewline
    Write-Host (" " * $subPad) -NoNewline
    Write-Host $script:BoxV -ForegroundColor DarkCyan

    Write-Host $bot -ForegroundColor DarkCyan
}

function Write-Step([int]$Num, [int]$Total, [string]$Title) {
    $label = "[$Num/$Total] $Title"
    $ruleLen = 70 - $label.Length - 1
    if ($ruleLen -lt 4) { $ruleLen = 4 }
    Write-Host ""
    Write-Host "[$Num/$Total] " -ForegroundColor Cyan -NoNewline
    Write-Host "$Title " -ForegroundColor White -NoNewline
    Write-Host (New-RuleLine $ruleLen) -ForegroundColor DarkGray
}

function Write-Ok([string]$Msg) {
    Write-Host "  [ OK ] " -ForegroundColor Green -NoNewline
    Write-Host $Msg -ForegroundColor White
}

function Write-Warn([string]$Msg) {
    Write-Host "  [WARN] " -ForegroundColor Yellow -NoNewline
    Write-Host $Msg -ForegroundColor Yellow
}

function Write-Err([string]$Msg) {
    Write-Host "  [FAIL] " -ForegroundColor Red -NoNewline
    Write-Host $Msg -ForegroundColor Red
}

function Write-Info([string]$Msg) {
    Write-Host "  [INFO] " -ForegroundColor Cyan -NoNewline
    Write-Host $Msg -ForegroundColor White
}

function Write-Hint([string]$Msg) {
    Write-Host "         $Msg" -ForegroundColor DarkGray
}

function Write-UsageCard {
    Write-HeaderBanner $false
    $inner = 68
    $top = "$($script:BoxTL)$(New-RuleLine $inner)$($script:BoxTR)"
    $bot = "$($script:BoxBL)$(New-RuleLine $inner)$($script:BoxBR)"

    Write-Host ""
    Write-Host $top -ForegroundColor DarkCyan
    Write-Host "$($script:BoxV) " -ForegroundColor DarkCyan -NoNewline
    Write-Host ("{0,-67}" -f "CLI USAGE & OPTIONS") -ForegroundColor Cyan -NoNewline
    Write-Host $script:BoxV -ForegroundColor DarkCyan
    Write-Host $bot -ForegroundColor DarkCyan

    Write-Host "`n  SYNTAX" -ForegroundColor Cyan
    Write-Host "    .\git-scrub.ps1 [-RepoUrl <url>] [-RulesFile <path>] [-DryRun] [-Help]" -ForegroundColor White

    Write-Host "`n  FLAGS" -ForegroundColor Cyan
    Write-Host "    -RepoUrl <url>     " -ForegroundColor White -NoNewline
    Write-Host "GitHub shorthand (owner/repo), HTTPS, or SSH URL" -ForegroundColor DarkGray
    Write-Host "    -RulesFile <path>  " -ForegroundColor White -NoNewline
    Write-Host "Custom rules file path (default: .\rules.txt)" -ForegroundColor DarkGray
    Write-Host "    -DryRun            " -ForegroundColor White -NoNewline
    Write-Host "Clone, scrub, and verify in %TEMP% without pushing" -ForegroundColor DarkGray
    Write-Host "    -Help, -h, /?      " -ForegroundColor White -NoNewline
    Write-Host "Show this usage card and exit (--help also works)" -ForegroundColor DarkGray

    Write-Host "`n  MODES" -ForegroundColor Cyan
    Write-Host "    [1] Text & Message Scrub  " -ForegroundColor White -NoNewline
    Write-Host "Rewrite blobs, commit msgs, and tags via rules" -ForegroundColor DarkGray
    Write-Host "    [2] File / Folder Erase   " -ForegroundColor White -NoNewline
    Write-Host "Remove paths from entire history (--invert-paths)" -ForegroundColor DarkGray

    Write-Host "`n  EXAMPLES" -ForegroundColor Cyan
    Write-Host "    powershell -ExecutionPolicy Bypass -File .\git-scrub.ps1" -ForegroundColor DarkGray
    Write-Host "    pwsh -File .\git-scrub.ps1 -RepoUrl `"owner/repo`" -DryRun" -ForegroundColor DarkGray
    Write-Host "    .\git-scrub.ps1 -RepoUrl `"owner/repo`" -RulesFile .\my.local.txt" -ForegroundColor DarkGray
    Write-Host ""
}

function Write-SummaryCard {
    param(
        [string]$Target,
        [string]$Scope,
        [string]$Tags,
        [string]$Rewrite,
        [string]$VerifyStatus
    )

    $rows = @(
        @{ Key = "Target";       Val = $Target;       Color = "White" },
        @{ Key = "Scope";        Val = $Scope;        Color = "White" },
        @{ Key = "Tags";         Val = $Tags;         Color = "White" },
        @{ Key = "Rewrite";      Val = $Rewrite;      Color = "White" },
        @{ Key = "Verification"; Val = $VerifyStatus; Color = $(
            if ($VerifyStatus -eq "CLEAN") { "Green" }
            elseif ($VerifyStatus -eq "LEAKS FOUND") { "Red" }
            else { "Yellow" }
        ) }
    )

    $keyWidth = 14
    $maxLine = 68
    foreach ($r in $rows) {
        $len = 2 + $keyWidth + 2 + $r.Val.Length + 1
        if ($len -gt $maxLine) { $maxLine = $len }
    }

    $top = "$($script:BoxTL)$(New-RuleLine $maxLine)$($script:BoxTR)"
    $mid = "$($script:BoxV) $(New-RuleLine ($maxLine - 2)) $($script:BoxV)"
    $bot = "$($script:BoxBL)$(New-RuleLine $maxLine)$($script:BoxBR)"
    $hdr = "SCRUB SUMMARY"
    $hdrPad = $maxLine - 1 - $hdr.Length
    if ($hdrPad -lt 0) { $hdrPad = 0 }

    Write-Host ""
    Write-Host $top -ForegroundColor DarkCyan
    Write-Host "$($script:BoxV) " -ForegroundColor DarkCyan -NoNewline
    Write-Host $hdr -ForegroundColor Cyan -NoNewline
    Write-Host (" " * $hdrPad) -NoNewline
    Write-Host $script:BoxV -ForegroundColor DarkCyan
    Write-Host $mid -ForegroundColor DarkCyan

    foreach ($r in $rows) {
        $kStr = $r.Key.PadRight($keyWidth)
        $pad = $maxLine - (1 + $keyWidth + 2 + $r.Val.Length)
        if ($pad -lt 1) { $pad = 1 }
        Write-Host "$($script:BoxV) " -ForegroundColor DarkCyan -NoNewline
        Write-Host $kStr -ForegroundColor DarkGray -NoNewline
        Write-Host ": " -ForegroundColor DarkGray -NoNewline
        Write-Host $r.Val -ForegroundColor $r.Color -NoNewline
        Write-Host (" " * $pad) -NoNewline
        Write-Host $script:BoxV -ForegroundColor DarkCyan
    }

    Write-Host $bot -ForegroundColor DarkCyan
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [string[]]$ArgList = @()
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $raw = @(& $Exe @ArgList 2>&1)
        $code = $LASTEXITCODE
        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($item in $raw) {
            if ($null -eq $item) { continue }
            if ($item -is [System.Management.Automation.ErrorRecord]) {
                $lines.Add($item.ToString())
            } else {
                $lines.Add([string]$item)
            }
        }
        $arr = $lines.ToArray()
        return [PSCustomObject]@{
            ExitCode = $code
            Lines    = $arr
            Text     = ($arr -join "`n")
        }
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Invoke-NativeLive {
    param(
        [Parameter(Mandatory = $true)][string]$Exe,
        [string[]]$ArgList = @()
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $Exe @ArgList | Out-Host
        return [int]$LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

function Find-PythonCmd {
    foreach ($cmd in @("python", "py", "python3")) {
        if (Get-Command $cmd -ErrorAction SilentlyContinue) {
            try {
                $res = Invoke-Native $cmd @("--version")
                if ($res.ExitCode -eq 0 -and ($res.Text -match "Python 3")) {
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
        $res = Invoke-Native $PyCmd @("-c", $pyCode)
        if ($res.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($res.Text)) {
            foreach ($rawDir in ($res.Text.Trim() -split ';')) {
                $dir = $rawDir.Trim()
                if ($dir -and (($env:PATH -split ';') -notcontains $dir)) {
                    $env:PATH = "$dir;$env:PATH"
                }
            }
        }
    } catch {}
}

function Test-FilterRepo {
    try {
        $res = Invoke-Native "git" @("filter-repo", "--version")
        return ($res.ExitCode -eq 0)
    } catch {
        return $false
    }
}

function Ensure-Prerequisites {
    Write-Step 1 5 "PREFLIGHT"

    if (-not (Get-Command "git" -ErrorAction SilentlyContinue)) {
        throw "Git is not installed or not on PATH. Install Git for Windows and retry."
    }
    $gitVer = Invoke-Native "git" @("--version")
    if ($gitVer.ExitCode -ne 0) {
        throw "Unable to run 'git --version'."
    }
    Write-Ok $gitVer.Text.Trim()

    $py = Find-PythonCmd
    if (-not $py) {
        throw "Python 3 was not found on PATH. Install Python 3 and retry."
    }
    $pyVer = Invoke-Native $py @("--version")
    Write-Ok "$($pyVer.Text.Trim()) (via '$py')"

    Add-PythonScriptsToPath $py

    if (-not (Test-FilterRepo)) {
        Write-Warn "git-filter-repo is not installed yet."
        $ans = Read-Host "  Install git-filter-repo now via '$py -m pip install --user git-filter-repo'? (Y/N)"
        if (-not ($ans -match "^[Yy]$")) {
            throw "Cannot continue without git-filter-repo."
        }
        $pipRes = Invoke-Native $py @("-m", "pip", "install", "--user", "--upgrade", "git-filter-repo")
        if ($pipRes.ExitCode -ne 0) {
            throw "pip install failed: $($pipRes.Text)"
        }
        Add-PythonScriptsToPath $py
        if (-not (Test-FilterRepo)) {
            throw "git-filter-repo installed, but 'git filter-repo' is still not on PATH. Restart PowerShell and retry."
        }
    }
    Write-Ok "git-filter-repo ready"
    return $py
}

function Normalize-RepoUrl([string]$Raw) {
    if ([string]::IsNullOrWhiteSpace($Raw)) { return "" }

    $u = $Raw.Trim()
    $u = $u.Trim('"', "'").Trim()
    if ([string]::IsNullOrWhiteSpace($u)) { return "" }

    # Strip ?query and #fragment, then trailing slash
    $u = ($u -replace '[?#].*$', '').Trim().TrimEnd('/')
    if ([string]::IsNullOrWhiteSpace($u)) { return "" }

    # Preserve SSH URLs intact (git@host:owner/repo.git or ssh://...)
    if ($u -match '^(?:git@|ssh://)') {
        return $u
    }

    # Shorthand: owner/repo or owner/repo.git (avoid .git.git and relative ./ or ../ paths)
    if ($u -match '^(?!\.{1,2}/)([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?$') {
        return "https://github.com/$($Matches[1])/$($Matches[2]).git"
    }

    # GitHub URLs (with/without scheme, www., .git, or /tree/..., /blob/..., etc.)
    if ($u -match '^(?:https?://)?(?:www\.)?github\.com/([^/\s]+)/([^/\s]+?)(?:\.git)?(?:/.*)?$') {
        $owner = $Matches[1]
        $repo  = $Matches[2]
        return "https://github.com/$owner/$repo.git"
    }

    # Other Git hosts (GitLab, Bitbucket, Codeberg, etc.) missing scheme
    if ($u -notmatch '^(?:https?|file)://' -and $u -match '^[A-Za-z0-9.-]+\.[A-Za-z]{2,}(?::\d+)?/') {
        $u = "https://$u"
    }

    return $u
}

function Parse-RuleLines([string]$Path) {
    $cleanLines = New-Object System.Collections.Generic.List[string]

    if (-not (Test-Path -LiteralPath $Path)) {
        return [PSCustomObject]@{
            CleanLines = $cleanLines
        }
    }

    $rawLines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    foreach ($raw in $rawLines) {
        # Preserve deliberate leading/trailing spaces; strip only trailing CR
        $line = $raw -replace "`r$", ""
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line.TrimStart().StartsWith("#")) { continue }

        $cleanLines.Add($line)
    }

    return [PSCustomObject]@{
        CleanLines = $cleanLines
    }
}

function Test-RegexRules([string]$PyCmd, [string]$TempDir, [string[]]$RuleLines) {
    if (-not $RuleLines -or $RuleLines.Count -eq 0) {
        return [PSCustomObject]@{ Ok = $true; Error = "" }
    }

    $pySource = @'
import re
import sys

if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")

errors = []
with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as fh:
    for idx, raw in enumerate(fh, start=1):
        line = raw.rstrip("\r\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        lhs = line.split("==>", 1)[0] if "==>" in line else line
        if lhs.startswith("regex:"):
            pat_str = lhs[6:]
            if not pat_str:
                continue
            try:
                re.compile(pat_str, re.MULTILINE)
            except re.error as exc:
                errors.append(f"Invalid regex in rule #{idx}: {exc}")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
'@

    $checkScript = Join-Path $TempDir "check-regex.py"
    $checkRules = Join-Path $TempDir "check-rules.txt"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($checkScript, $pySource, $utf8NoBom)
    [System.IO.File]::WriteAllText($checkRules, ($RuleLines -join "`n") + "`n", $utf8NoBom)
    try {
        $res = Invoke-Native $PyCmd @($checkScript, $checkRules)
        if ($res.ExitCode -ne 0) {
            return [PSCustomObject]@{
                Ok    = $false
                Error = $res.Text.Trim()
            }
        }
        return [PSCustomObject]@{ Ok = $true; Error = "" }
    } finally {
        if (Test-Path -LiteralPath $checkScript) {
            Remove-Item -LiteralPath $checkScript -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $checkRules) {
            Remove-Item -LiteralPath $checkRules -Force -ErrorAction SilentlyContinue
        }
    }
}

function Build-RulesInteractive([string]$TargetPath, [string]$Label, [string]$PyCmd, [string]$TempDir) {
    Write-Info "Interactive Rule Builder -> saving to $Label"
    Write-Hint "Add strings, usernames, or URLs to redact. Press Enter on a blank line when done."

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

        if ($find.Contains("==>")) {
            Write-Warn "Search term cannot contain '==>' (reserved rule delimiter). Please re-enter."
            continue
        }

        $replInput = Read-Host "  Replace with [Enter = REDACTED, NONE = delete]"
        if ([string]::IsNullOrEmpty($replInput)) {
            $repl = "REDACTED"
        } elseif ($replInput -ceq "NONE") {
            $repl = ""
        } else {
            $repl = $replInput
        }

        Write-Host "  Match type: [1] Case-insensitive (recommended)  [2] Exact case  [3] Raw regex" -ForegroundColor White
        Write-Hint "Raw regex [3] uses Python re.sub (backreferences like \1 apply in replacement)."
        $matchType = ""
        while ($true) {
            $mt = (Read-Host "  Select 1, 2, or 3 [default: 1]").Trim()
            if ([string]::IsNullOrWhiteSpace($mt)) { $mt = "1" }
            if ($mt -in @("1", "2", "3")) {
                $matchType = $mt
                break
            }
            Write-Warn "Please enter 1, 2, or 3."
        }

        $ruleLine = ""
        if ($matchType -eq "2") {
            $ruleLine = "literal:$find==>$repl"
        } elseif ($matchType -eq "3") {
            Write-Hint "Python backreferences (\1, \g<1>) apply; escape literal '\' as '\\'."
            $ruleLine = "regex:$find==>$repl"
            $rxCheck = Test-RegexRules $PyCmd $TempDir @($ruleLine)
            if (-not $rxCheck.Ok) {
                Write-Err "Invalid Python regex: $($rxCheck.Error)"
                Write-Warn "Please re-enter rule #$idx."
                continue
            }
        } else {
            $escaped = [regex]::Escape($find)
            $safeRepl = $repl.Replace("\", "\\")
            $ruleLine = "regex:(?i)$escaped==>$safeRepl"
        }

        $built.Add($ruleLine)
        Write-Ok "Added rule #$idx"
        $idx++
    }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($TargetPath, ($built -join "`n") + "`n", $utf8NoBom)
    Write-Ok "Saved $($built.Count) rule(s) to $Label"
    Write-Hint "Rule recap:"
    for ($i = 0; $i -lt $built.Count; $i++) {
        Write-Host "    $($i + 1). $($built[$i])" -ForegroundColor DarkGray
    }
}

function Test-TrackedRulesFile([string]$Path) {
    if (-not (Get-Command "git" -ErrorAction SilentlyContinue)) {
        return $false
    }
    $parent = Split-Path -Parent $Path
    $leaf = Split-Path -Leaf $Path
    if ([string]::IsNullOrWhiteSpace($parent) -or [string]::IsNullOrWhiteSpace($leaf)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        return $false
    }
    $res = Invoke-Native "git" @("-C", $parent, "ls-files", "--error-unmatch", "--", $leaf)
    return ($res.ExitCode -eq 0)
}

function Get-RefSnapshot {
    $res = Invoke-Native "git" @("show-ref")
    if ($res.ExitCode -eq 1 -and [string]::IsNullOrWhiteSpace($res.Text)) {
        return @{}
    }
    if ($res.ExitCode -ne 0) {
        throw "Failed to read repository refs: $($res.Text)"
    }
    $map = @{}
    foreach ($line in $res.Lines) {
        $t = $line.Trim()
        if (-not $t) { continue }
        $parts = $t -split '\s+', 2
        if ($parts.Count -eq 2 -and ($parts[1] -match '^refs/(heads|tags)/')) {
            $map[$parts[1]] = $parts[0]
        }
    }
    return $map
}

function Get-ChangedRefCount($Before, $After) {
    $allKeys = New-Object System.Collections.Generic.HashSet[string]
    foreach ($k in $Before.Keys) { [void]$allKeys.Add($k) }
    foreach ($k in $After.Keys)  { [void]$allKeys.Add($k) }

    $changed = 0
    foreach ($k in $allKeys) {
        $bVal = if ($Before.ContainsKey($k)) { $Before[$k] } else { "" }
        $aVal = if ($After.ContainsKey($k))  { $After[$k] }  else { "" }
        if ($bVal -ne $aVal) {
            $changed++
        }
    }
    return $changed
}

function Invoke-PythonVerify([string]$PyCmd, [string]$RulesPath, [string]$TempDir) {
    $pySource = @'
import re
import subprocess
import sys
import threading

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")

TWO_MIB = 2 * 1024 * 1024
ONE_MIB = 1024 * 1024
OVERLAP = 4096

def start_stderr_drain(pipe, limit=65536):
    chunks = []
    total = [0]

    def _drain():
        try:
            while True:
                data = pipe.read(8192)
                if not data:
                    break
                if total[0] < limit:
                    chunks.append(data[: limit - total[0]])
                    total[0] += len(chunks[-1])
        finally:
            pipe.close()

    t = threading.Thread(target=_drain, daemon=True)
    t.start()
    return t, chunks

def iter_nul_records(args, err_label):
    proc = subprocess.Popen(
        ["git"] + args,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    err_t, err_chunks = start_stderr_drain(proc.stderr)
    buf = b""
    try:
        while True:
            chunk = proc.stdout.read(65536)
            if not chunk:
                break
            buf += chunk
            if b"\x00" in buf:
                parts = buf.split(b"\x00")
                buf = parts.pop()
                for rec in parts:
                    if rec:
                        yield rec.decode("utf-8", errors="replace")
        if buf:
            yield buf.decode("utf-8", errors="replace")
    finally:
        proc.stdout.close()
        rc = proc.wait()
        err_t.join()
    if rc != 0:
        err_text = b"".join(err_chunks).decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"{err_label} failed: {err_text}")

def read_exact(stream, n):
    chunks = []
    remaining = n
    while remaining > 0:
        chunk = stream.read(remaining)
        if not chunk:
            raise RuntimeError("Unexpected EOF from git cat-file --batch")
        chunks.append(chunk)
        remaining -= len(chunk)
    return b"".join(chunks)

def glob_to_regex(pat):
    i = 0
    n = len(pat)
    out = []
    while i < n:
        c = pat[i]
        if c == "*":
            out.append(r"[^\n]*")
            i += 1
        elif c == "?":
            out.append(r"[^\n]")
            i += 1
        elif c == "[":
            j = i + 1
            if j < n and pat[j] == "!":
                j += 1
            if j < n and pat[j] == "]":
                j += 1
            while j < n and pat[j] != "]":
                j += 1
            if j >= n:
                out.append(r"\[")
                i += 1
            else:
                stuff = pat[i + 1 : j]
                neg = stuff.startswith("!")
                if neg:
                    stuff = stuff[1:]
                stuff = stuff.replace("\\", "\\\\")
                if stuff.startswith("^"):
                    stuff = "\\" + stuff
                elif stuff.startswith("]"):
                    stuff = "\\]" + stuff[1:]
                stuff = stuff.replace("[", r"\[")
                out.append(f"[^{stuff}]" if neg else f"[{stuff}]")
                i = j + 1
        else:
            out.append(re.escape(c))
            i += 1
    return "".join(out)

def load_rules(path):
    rules = []
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for idx, raw in enumerate(fh, start=1):
            line = raw.rstrip("\r\n")
            if not line.strip():
                continue
            if line.lstrip().startswith("#"):
                continue
            lhs = line.split("==>", 1)[0] if "==>" in line else line
            if lhs.startswith("regex:"):
                pat_str = lhs[6:]
                if not pat_str:
                    continue
                kind = "regex"
                try:
                    compiled = re.compile(pat_str, re.MULTILINE)
                except re.error as exc:
                    raise ValueError(f"Invalid regex in rule #{idx}: {exc}")
            elif lhs.startswith("glob:"):
                pat_str = lhs[5:]
                if not pat_str:
                    continue
                kind = "glob"
                rx_str = glob_to_regex(pat_str)
                try:
                    compiled = re.compile(rx_str, re.MULTILINE)
                except re.error as exc:
                    raise ValueError(f"Invalid glob in rule #{idx}: {exc}")
            elif lhs.startswith("literal:"):
                lit = lhs[8:]
                if not lit:
                    continue
                kind = "literal"
                compiled = re.compile(re.escape(lit))
            else:
                lit = lhs
                if not lit:
                    continue
                kind = "literal"
                compiled = re.compile(re.escape(lit))
            rules.append((idx, kind, compiled))
    return rules

def main():
    if len(sys.argv) < 3:
        print("ERR|Missing rules or temp SHA list path argument", file=sys.stderr)
        return 1

    rules_path = sys.argv[1]
    shas_path = sys.argv[2]

    try:
        rules = load_rules(rules_path)
    except Exception as exc:
        print(f"ERR|{exc}", file=sys.stderr)
        return 1

    if not rules:
        print("ERR|No active rules to verify", file=sys.stderr)
        return 1

    hits = []
    max_per_surface = 20

    def add_hit(surface, rule_idx, kind, location, counts):
        c = counts.get(surface, 0) + 1
        counts[surface] = c
        if c <= max_per_surface:
            hits.append(f"HIT|{surface}|Rule #{rule_idx} ({kind})|{location}")

    surface_counts = {}

    try:
        # Stream 1a: Commit messages
        for rec in iter_nul_records(["log", "--all", "-z", "--format=%H%x1f%B"], "git log messages"):
            parts = rec.split("\x1f", 1)
            if len(parts) != 2:
                continue
            sha, body = parts
            for r_idx, kind, pat in rules:
                if pat.search(body):
                    add_hit("commit_msgs", r_idx, kind, f"commit {sha[:8]}", surface_counts)

        # Stream 2: Author and committer identities
        field_names = ("author name", "author email", "committer name", "committer email")
        for rec in iter_nul_records(
            ["log", "--all", "-z", "--format=%H%x1f%an%x1f%ae%x1f%cn%x1f%ce"],
            "git log identities",
        ):
            parts = rec.split("\x1f")
            if len(parts) != 5:
                continue
            sha = parts[0][:8]
            for fname, fval in zip(field_names, parts[1:]):
                for r_idx, kind, pat in rules:
                    if pat.search(fval):
                        add_hit("identities", r_idx, kind, f"commit {sha} ({fname})", surface_counts)

        # Surface 3: Filenames across full commit history (catches duplicate-content paths)
        seen_paths = set()
        proc = subprocess.Popen(
            ["git", "-c", "core.quotePath=false", "log", "--all", "-m", "--name-only", "--format="],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        err_t, err_chunks = start_stderr_drain(proc.stderr)
        try:
            for raw_line in proc.stdout:
                obj_path = raw_line.rstrip(b"\r\n").decode("utf-8", errors="replace")
                if not obj_path or obj_path in seen_paths:
                    continue
                seen_paths.add(obj_path)
                for r_idx, kind, pat in rules:
                    if pat.search(obj_path):
                        add_hit("filenames", r_idx, kind, obj_path, surface_counts)
        finally:
            proc.stdout.close()
            rc = proc.wait()
            err_t.join()
        if rc != 0:
            err_text = b"".join(err_chunks).decode("utf-8", errors="replace").strip()
            raise RuntimeError(f"git log filenames failed: {err_text}")

        # Pass 1: Stream rev-list objects -> collect unique object SHAs & sample path for Pass 2
        sha_paths = {}
        with open(shas_path, "w", encoding="ascii", newline="\n") as sha_fh:
            proc = subprocess.Popen(
                ["git", "-c", "core.quotePath=false", "rev-list", "--all", "--objects"],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            err_t, err_chunks = start_stderr_drain(proc.stderr)
            try:
                for raw_line in proc.stdout:
                    line = raw_line.rstrip(b"\r\n").decode("utf-8", errors="replace")
                    if not line:
                        continue
                    if " " in line:
                        sha, obj_path = line.split(" ", 1)
                    else:
                        sha, obj_path = line, ""
                    if sha and sha not in sha_paths:
                        sha_paths[sha] = obj_path
                        sha_fh.write(sha + "\n")
            finally:
                proc.stdout.close()
                rc = proc.wait()
                err_t.join()
            if rc != 0:
                err_text = b"".join(err_chunks).decode("utf-8", errors="replace").strip()
                raise RuntimeError(f"git rev-list objects failed: {err_text}")

        # Pass 2: Stream unique blobs via git cat-file --batch (stdin from temp file avoids Windows pipe deadlock)
        with open(shas_path, "rb") as sha_in:
            proc = subprocess.Popen(
                ["git", "cat-file", "--batch"],
                stdin=sha_in,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            err_t, err_chunks = start_stderr_drain(proc.stderr)
            try:
                while True:
                    hdr_raw = proc.stdout.readline()
                    if not hdr_raw:
                        break
                    hdr = hdr_raw.rstrip(b"\r\n").decode("ascii", errors="replace")
                    parts = hdr.split(" ")
                    if len(parts) == 2 and parts[1] == "missing":
                        continue
                    if len(parts) != 3:
                        raise RuntimeError(f"Unexpected cat-file header: {hdr!r}")
                    obj_sha, obj_type, size_str = parts
                    obj_size = int(size_str)

                    if obj_type != "blob":
                        remaining = obj_size
                        while remaining > 0:
                            skip = proc.stdout.read(min(remaining, ONE_MIB))
                            if not skip:
                                raise RuntimeError("Unexpected EOF skipping non-blob object")
                            remaining -= len(skip)
                        _ = proc.stdout.read(1)
                        continue

                    sample_path = sha_paths.get(obj_sha, "")
                    loc = f"blob {obj_sha[:8]} ({sample_path})" if sample_path else f"blob {obj_sha[:8]}"

                    if obj_size <= TWO_MIB:
                        data = read_exact(proc.stdout, obj_size)
                        _ = proc.stdout.read(1)
                        text = data.decode("utf-8", errors="replace")
                        for r_idx, kind, pat in rules:
                            if pat.search(text):
                                add_hit("blobs", r_idx, kind, loc, surface_counts)
                    else:
                        matched_rules = set()
                        remaining = obj_size
                        tail = b""
                        while remaining > 0:
                            to_read = min(remaining, ONE_MIB)
                            chunk = read_exact(proc.stdout, to_read)
                            remaining -= len(chunk)
                            window = tail + chunk
                            text = window.decode("utf-8", errors="replace")
                            for r_idx, kind, pat in rules:
                                if r_idx in matched_rules:
                                    continue
                                if pat.search(text):
                                    matched_rules.add(r_idx)
                                    add_hit("blobs", r_idx, kind, loc, surface_counts)
                            tail = window[-OVERLAP:] if len(window) > OVERLAP else window
                        _ = proc.stdout.read(1)
            finally:
                proc.stdout.close()
                rc = proc.wait()
                err_t.join()
            if rc != 0:
                err_text = b"".join(err_chunks).decode("utf-8", errors="replace").strip()
                raise RuntimeError(f"git cat-file --batch failed: {err_text}")

        # Stream 4: Tags (tag names + tagger identities + annotated tag messages)
        for rec in iter_nul_records(
            ["for-each-ref", "--format=%(refname:short)%01%(objecttype)%01%(taggername)%01%(taggeremail)%01%(contents)%00", "refs/tags"],
            "git for-each-ref tags",
        ):
            parts = rec.split("\x01", 4)
            if len(parts) != 5:
                continue
            tag_name = parts[0].lstrip("\r\n")
            tagger_name = parts[2]
            tagger_email = parts[3]
            tag_body = parts[4]
            if not tag_name:
                continue
            for r_idx, kind, pat in rules:
                if pat.search(tag_name):
                    add_hit("tags", r_idx, kind, f"tag name '{tag_name}'", surface_counts)
                if tagger_name and pat.search(tagger_name):
                    add_hit("tags", r_idx, kind, f"tag '{tag_name}' (tagger name)", surface_counts)
                if tagger_email and pat.search(tagger_email):
                    add_hit("tags", r_idx, kind, f"tag '{tag_name}' (tagger email)", surface_counts)
                if tag_body.strip() and pat.search(tag_body):
                    add_hit("tags", r_idx, kind, f"tag '{tag_name}'", surface_counts)
    except Exception as exc:
        print(f"ERR|{exc}", file=sys.stderr)
        return 1

    blobs_total = surface_counts.get("blobs", 0) + surface_counts.get("commit_msgs", 0)
    if blobs_total == 0:
        print("OK|blobs_msgs|0 matches in blobs and commit messages")
    if surface_counts.get("identities", 0) == 0:
        print("OK|identities|0 matches in author/committer identities")
    if surface_counts.get("filenames", 0) == 0:
        print("OK|filenames|0 matches in object filenames")
    if surface_counts.get("tags", 0) == 0:
        print("OK|tags|0 matches in tag names, taggers, and annotated tag messages")

    for h in hits:
        print(h)

    for s, c in surface_counts.items():
        if c > max_per_surface:
            print(f"INFO|{s}|{c - max_per_surface} additional match(es) omitted")

    return 2 if hits else 0

if __name__ == "__main__":
    sys.exit(main())
'@

    $verifyScript = Join-Path $TempDir "verify.py"
    $shasPath = Join-Path $TempDir "shas.txt"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($verifyScript, $pySource, $utf8NoBom)
    try {
        return (Invoke-Native $PyCmd @($verifyScript, $RulesPath, $shasPath))
    } finally {
        if (Test-Path -LiteralPath $verifyScript) {
            Remove-Item -LiteralPath $verifyScript -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $shasPath) {
            Remove-Item -LiteralPath $shasPath -Force -ErrorAction SilentlyContinue
        }
    }
}

# =========================================================
# Help Switch Check (runs before resolving paths)
# =========================================================
$helpTokens = @("/?", "--help", "-help", "-?")
$helpRequested = $Help.IsPresent
if (-not $helpRequested) {
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($RepoUrl)   { $candidates.Add($RepoUrl) }
    if ($RulesFile) { $candidates.Add($RulesFile) }
    if ($ExtraArgs) {
        foreach ($ea in $ExtraArgs) {
            if ($ea) { $candidates.Add($ea) }
        }
    }
    foreach ($c in $candidates) {
        if ($helpTokens -contains $c.Trim().ToLowerInvariant()) {
            $helpRequested = $true
            break
        }
    }
}

if ($helpRequested) {
    Write-UsageCard
    exit 0
}

# Resolve $RulesFile upfront
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
if ([string]::IsNullOrWhiteSpace($RulesFile)) {
    $RulesFile = Join-Path $ScriptDir "rules.txt"
}
if (-not [System.IO.Path]::IsPathRooted($RulesFile)) {
    $RulesFile = Join-Path (Get-Location).Path $RulesFile
}
$RulesFile = [System.IO.Path]::GetFullPath($RulesFile)
$RulesLabel = Split-Path -Leaf $RulesFile

# =========================================================
# Main Execution Flow
# =========================================================
Write-HeaderBanner $DryRun.IsPresent

$OrigLoc = Get-Location
$TempBase = $null
$TempRulesUtf8 = $null
$Mode1Ran = $false
$PushSucceeded = $false
$ScriptExitCode = 0

try {
    $py = Ensure-Prerequisites

    # ---------------------------------------------------------
    # [2/5] TARGET & SCOPE
    # ---------------------------------------------------------
    Write-Step 2 5 "TARGET & SCOPE"

    if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
        Write-Host "  Enter your repository URL or shorthand (any of these work):" -ForegroundColor White
        Write-Hint "- https://github.com/owner/repo  (browser URL)"
        Write-Hint "- github.com/owner/repo"
        Write-Hint "- owner/repo                     (GitHub shorthand)"
        Write-Hint "- git@github.com:owner/repo.git  (SSH)"
        $RepoUrl = Read-Host "`n  Repository"
    }

    $trimmedRawRepo = if ($null -ne $RepoUrl) { $RepoUrl.Trim().Trim('"', "'").Trim() } else { "" }
    if ($trimmedRawRepo -match '^(?:[A-Za-z]:[\\/]|\\\\|\.\.?[\\/]|file://)') {
        throw "Local filesystem paths are not supported ('$trimmedRawRepo'). Pass a remote URL instead (owner/repo, HTTPS, or SSH)."
    }

    $RepoUrl = Normalize-RepoUrl $RepoUrl
    if ([string]::IsNullOrWhiteSpace($RepoUrl)) {
        throw "No repository URL provided."
    }
    Write-Ok "Target URL: $RepoUrl"

    $Stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $TempBase = Join-Path $env:TEMP "git-scrub-$Stamp"
    $CloneDir = Join-Path $TempBase "repo.git"
    New-Item -ItemType Directory -Path $TempBase -Force | Out-Null

    Write-Info "Cloning isolated bare copy into temp workspace..."
    Write-Hint $CloneDir
    $cloneExit = Invoke-NativeLive "git" @("-c", "core.longpaths=true", "clone", "--bare", "--progress", $RepoUrl, $CloneDir)
    if ($cloneExit -ne 0) {
        throw "git clone --bare failed (exit $cloneExit)."
    }

    Set-Location $CloneDir

    # Empty-repo guard
    $headCheck = Invoke-Native "git" @("rev-parse", "--verify", "HEAD")
    if ($headCheck.ExitCode -ne 0) {
        throw "Repository is empty (no commits / HEAD found). Nothing to scrub."
    }

    # In a bare clone, all remote branches live directly under refs/heads
    $localBrRes = Invoke-Native "git" @("for-each-ref", "--format=%(refname:short)", "refs/heads")
    if ($localBrRes.ExitCode -ne 0) {
        throw "Failed to inspect branches: $($localBrRes.Text)"
    }
    $allBranches = New-Object System.Collections.Generic.List[string]
    foreach ($rawB in $localBrRes.Lines) {
        $b = $rawB.Trim()
        if ($b) { $allBranches.Add($b) }
    }
    if ($allBranches.Count -eq 0) {
        throw "Repository has no branches under refs/heads. Nothing to scrub."
    }

    $brRes = Invoke-Native "git" @("symbolic-ref", "--short", "HEAD")
    $Branch = if ($brRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($brRes.Text)) {
        $brRes.Text.Trim()
    } else {
        $allBranches[0]
    }

    $maxShownBranches = 4
    if ($allBranches.Count -gt $maxShownBranches) {
        $shownBranches = ($allBranches | Select-Object -First $maxShownBranches) -join ", "
        $branchListDisplay = "$shownBranches, +$($allBranches.Count - $maxShownBranches) more"
    } else {
        $branchListDisplay = $allBranches -join ", "
    }

    $ScrubAllBranches = $false
    $SelectedDefaultOnly = $false
    if ($allBranches.Count -gt 1) {
        Write-Info "Multiple branches detected ($($allBranches.Count)): $branchListDisplay"
        Write-Host "    [1] All branches (recommended)" -ForegroundColor White
        Write-Host "    [2] Default branch only ($Branch)" -ForegroundColor White
        while ($true) {
            $scopeAns = (Read-Host "  Select branch scope 1 or 2 [default: 1]").Trim()
            if ([string]::IsNullOrWhiteSpace($scopeAns) -or $scopeAns -eq "1") {
                $ScrubAllBranches = $true
                break
            } elseif ($scopeAns -eq "2") {
                $ScrubAllBranches = $false
                $SelectedDefaultOnly = $true
                break
            }
            Write-Warn "Please enter 1 or 2."
        }
    }

    if ($SelectedDefaultOnly) {
        foreach ($other in $allBranches) {
            if ($other -cne $Branch) {
                $delBr = Invoke-Native "git" @("update-ref", "-d", "refs/heads/$other")
                if ($delBr.ExitCode -ne 0) {
                    throw "Failed to isolate branch '$other': $($delBr.Text)"
                }
            }
        }
        $allTagsRes = Invoke-Native "git" @("tag")
        if ($allTagsRes.ExitCode -ne 0) {
            throw "Failed to list tags: $($allTagsRes.Text)"
        }
        $mergedTagsRes = Invoke-Native "git" @("tag", "--merged", $Branch)
        if ($mergedTagsRes.ExitCode -ne 0) {
            throw "Failed to inspect tags merged into '$Branch': $($mergedTagsRes.Text)"
        }
        $mergedSet = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::Ordinal)
        foreach ($mt in $mergedTagsRes.Lines) {
            $mtTrim = $mt.Trim()
            if ($mtTrim) { [void]$mergedSet.Add($mtTrim) }
        }
        $prunedTagCount = 0
        foreach ($t in $allTagsRes.Lines) {
            $tTrim = $t.Trim()
            if ($tTrim -and -not $mergedSet.Contains($tTrim)) {
                $delTag = Invoke-Native "git" @("update-ref", "-d", "refs/tags/$tTrim")
                if ($delTag.ExitCode -ne 0) {
                    throw "Failed to isolate tag '$tTrim': $($delTag.Text)"
                }
                $prunedTagCount++
            }
        }
        if ($prunedTagCount -gt 0) {
            Write-Info "Isolated scope: excluded $prunedTagCount tag(s) not merged into '$Branch' (temp clone only)"
        }
    }

    if ($ScrubAllBranches) {
        $ScopeSummary = "All branches ($($allBranches.Count): $branchListDisplay)"
    } else {
        $ScopeSummary = "Default branch ($Branch)"
    }

    $countArgs = if ($ScrubAllBranches) { @("rev-list", "--count", "--all") } else { @("rev-list", "--count", $Branch) }
    $cntRes = Invoke-Native "git" $countArgs
    $CommitCount = if ($cntRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($cntRes.Text)) {
        $cntRes.Text.Trim()
    } else {
        "?"
    }
    $tagRes = Invoke-Native "git" @("tag")
    $TagList = @($tagRes.Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    Write-Ok "Ready: $ScopeSummary ($CommitCount commits, $($TagList.Count) tag(s))"

    Write-Host "`n  Choose scrub mode:" -ForegroundColor White
    Write-Host "    [1] Replace / redact text across all files, commit msgs & tags" -ForegroundColor White
    Write-Host "    [2] Permanently erase specific file(s) / folder(s) from history" -ForegroundColor White
    $mode = (Read-Host "  Select 1 or 2").Trim()
    if ($mode -ne "1" -and $mode -ne "2") {
        throw "Invalid mode selection '$mode'. Expected 1 or 2."
    }

    # ---------------------------------------------------------
    # [3/5] RULES
    # ---------------------------------------------------------
    Write-Step 3 5 "RULES"

    $parsedRules = $null
    $pathsToRemove = New-Object System.Collections.Generic.List[string]
    $userAborted = $false

    if ($mode -eq "1") {
        $Mode1Ran = $true
        $existing = Parse-RuleLines $RulesFile
        if ($existing.CleanLines.Count -gt 0) {
            Write-Ok "Found $($existing.CleanLines.Count) active rule(s) in ${RulesLabel}:"
            for ($i = 0; $i -lt $existing.CleanLines.Count; $i++) {
                Write-Host "    $($i + 1). $($existing.CleanLines[$i])" -ForegroundColor DarkGray
            }
            Write-Host "`n    [1] Use existing $RulesLabel" -ForegroundColor White
            Write-Host "    [2] Build new rules interactively (replaces $RulesLabel)" -ForegroundColor White
            $ruleChoice = (Read-Host "  Select 1 or 2 [default: 1]").Trim()
            if ($ruleChoice -eq "2") {
                if (Test-TrackedRulesFile $RulesFile) {
                    throw "Refusing to overwrite tracked file '$RulesLabel'. Omit -RulesFile (defaults to rules.txt) or pass an untracked path such as custom.local.txt."
                }
                Build-RulesInteractive $RulesFile $RulesLabel $py $TempBase
            } elseif (-not [string]::IsNullOrWhiteSpace($ruleChoice) -and $ruleChoice -ne "1") {
                throw "Invalid selection '$ruleChoice'. Expected 1 or 2."
            }
        } else {
            if (Test-TrackedRulesFile $RulesFile) {
                throw "Refusing to overwrite tracked file '$RulesLabel' (0 active rules). Omit -RulesFile (defaults to rules.txt) or pass an untracked path such as custom.local.txt."
            }
            Write-Warn "No active rules found in $RulesLabel -- launching interactive rule builder."
            Build-RulesInteractive $RulesFile $RulesLabel $py $TempBase
        }

        $parsedRules = Parse-RuleLines $RulesFile
        if ($parsedRules.CleanLines.Count -eq 0) {
            throw "No active rules available in $RulesLabel."
        }
        $rxCheck = Test-RegexRules $py $TempBase $parsedRules.CleanLines.ToArray()
        if (-not $rxCheck.Ok) {
            throw "Rule validation failed in ${RulesLabel}: $($rxCheck.Error)"
        }
        Write-Ok "Loaded $($parsedRules.CleanLines.Count) active rule(s) from $RulesLabel"
    } else {
        Write-Host "  Enter repo-relative file/folder paths or globs to erase (comma-separated)." -ForegroundColor White
        Write-Hint "Example: .env, *.key, secrets/key.json, app/[id]/page.tsx, old-folder/"
        $rawPaths = (Read-Host "  Paths to erase").Trim()

        foreach ($p in ($rawPaths -split ",")) {
            $tp = $p.Trim().Trim('"', "'").Trim()
            # Convert \ to / first, then strip leading ./ and /
            $tp = $tp.Replace("\", "/")
            while ($tp -match '^(?:\./|/)') {
                $tp = $tp -replace '^(?:\./|/)', ''
            }
            if ($tp) { $pathsToRemove.Add($tp) }
        }
        if ($pathsToRemove.Count -eq 0) {
            throw "No paths provided."
        }

        Write-Info "Pre-checking path(s) in repository history..."
        $missingPaths = New-Object System.Collections.Generic.List[string]
        $allHistoryPaths = $null

        foreach ($p in $pathsToRemove) {
            $isGlob = ($p.IndexOf('*') -ge 0) -or ($p.IndexOf('?') -ge 0)
            $pathSpec = if ($isGlob) { $p } else { ":(literal)$p" }
            $chk = Invoke-Native "git" @("-c", "core.quotePath=false", "log", "--all", "-n", "1", "--oneline", "--", $pathSpec)
            if ($chk.ExitCode -ne 0) {
                throw "Git pre-check failed for '$p': $($chk.Text)"
            }
            if ([string]::IsNullOrWhiteSpace($chk.Text)) {
                $missingPaths.Add($p)
                if ($null -eq $allHistoryPaths) {
                    $histRes = Invoke-Native "git" @("-c", "core.quotePath=false", "rev-list", "--all", "--objects")
                    if ($histRes.ExitCode -ne 0) {
                        throw "Failed to scan historical filenames: $($histRes.Text)"
                    }
                    $seenSet = New-Object System.Collections.Generic.HashSet[string]
                    foreach ($hp in $histRes.Lines) {
                        $spIdx = $hp.IndexOf(' ')
                        if ($spIdx -ge 0 -and $spIdx -lt ($hp.Length - 1)) {
                            $objPath = $hp.Substring($spIdx + 1)
                            if ($objPath) { [void]$seenSet.Add($objPath) }
                        }
                    }
                    $allHistoryPaths = @($seenSet)
                }

                $pNoTrail = $p.TrimEnd('/')
                $pEsc = [System.Management.Automation.WildcardPattern]::Escape($pNoTrail)
                $caseMatches = @($allHistoryPaths | Where-Object {
                    ($_ -ieq $pNoTrail) -or ($_ -ilike "$pEsc/*")
                })
                if ($caseMatches.Count -gt 0) {
                    $sample = ($caseMatches | Select-Object -First 3) -join ", "
                    Write-Warn "Path '$p' had 0 exact matches -- case mismatch? Found: $sample"
                } else {
                    $leaf = Split-Path -Leaf $pNoTrail
                    $leafMatches = @($allHistoryPaths | Where-Object { (Split-Path -Leaf $_) -ieq $leaf })
                    if ($leafMatches.Count -gt 0) {
                        $sample = ($leafMatches | Select-Object -First 3) -join ", "
                        Write-Warn "Path '$p' not found -- did you mean: $sample"
                    } else {
                        Write-Warn "Path '$p' was not found anywhere in repository history."
                    }
                }
            } else {
                $kindTag = if ($isGlob) { "glob" } else { "literal" }
                Write-Ok "Confirmed in history ($kindTag): $p"
            }
        }

        if ($missingPaths.Count -gt 0) {
            $cont = Read-Host "  One or more paths were not found. Continue anyway? (Y/N)"
            if (-not ($cont -match "^[Yy]$")) {
                $userAborted = $true
                Write-Warn "Scrub cancelled before rewrite."
            }
        }

        if (-not $userAborted) {
            Write-Ok "Queued $($pathsToRemove.Count) path(s): $($pathsToRemove -join ', ')"
        }
    }

    if (-not $userAborted) {
        # ---------------------------------------------------------
        # [4/5] SCRUB & VERIFY
        # ---------------------------------------------------------
        Write-Step 4 5 "SCRUB & VERIFY"

        $refsBefore = Get-RefSnapshot
        $refsAfter = @{}
        $NothingChanged = $false
        $VerifyOk = $true

        if ($mode -eq "1") {
            $TempRulesUtf8 = Join-Path $TempBase "rules-clean.txt"
            $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
            [System.IO.File]::WriteAllText($TempRulesUtf8, ($parsedRules.CleanLines -join "`n") + "`n", $utf8NoBom)

            Write-Info "Running git-filter-repo (files + commit messages + tags)..."
            $frExit = Invoke-NativeLive "git" @("filter-repo", "--force", "--replace-text", $TempRulesUtf8, "--replace-message", $TempRulesUtf8)
            if ($frExit -ne 0) {
                throw "git filter-repo failed (exit $frExit)."
            }
            Write-Ok "History rewrite complete"

            $refsAfter = Get-RefSnapshot
            $changedRefs = Get-ChangedRefCount $refsBefore $refsAfter
            if ($changedRefs -eq 0) {
                $NothingChanged = $true
                Write-Warn "Rewrite changed 0 refs (rule/path likely matched nothing)"
            } else {
                Write-Ok "Updated $changedRefs ref(s)"
            }

            Write-Info "Scanning 4 history surfaces via streaming Python verifier..."
            $vRes = Invoke-PythonVerify $py $TempRulesUtf8 $TempBase
            if ($vRes.ExitCode -ne 0 -and $vRes.ExitCode -ne 2) {
                Write-Err "Python verification failed (exit $($vRes.ExitCode)): $($vRes.Text)"
                throw "Verification failed; aborting before push gate."
            }

            foreach ($vLine in $vRes.Lines) {
                if ([string]::IsNullOrWhiteSpace($vLine)) { continue }
                $parts = $vLine -split '\|', 4
                if ($parts[0] -eq "OK" -and $parts.Count -ge 3) {
                    Write-Ok $parts[2]
                } elseif ($parts[0] -eq "HIT" -and $parts.Count -ge 4) {
                    $VerifyOk = $false
                    Write-Err "[$($parts[1])] $($parts[2]) -> $($parts[3])"
                } elseif ($parts[0] -eq "INFO" -and $parts.Count -ge 3) {
                    Write-Warn "[$($parts[1])] $($parts[2])"
                }
            }

            if ($vRes.ExitCode -eq 2) {
                $VerifyOk = $false
                Write-Warn "Remaining leaks found! Note: filenames require Mode [2]; author/committer identities require a mailmap/author rewrite."
            }
            $RewriteSummary = "Mode 1: $($parsedRules.CleanLines.Count) rule(s), $changedRefs ref(s) updated"
        } else {
            Write-Info "Running git-filter-repo --invert-paths..."
            $frArgs = New-Object System.Collections.Generic.List[string]
            $frArgs.Add("filter-repo")
            $frArgs.Add("--force")
            $frArgs.Add("--invert-paths")
            foreach ($p in $pathsToRemove) {
                $isGlob = ($p.IndexOf('*') -ge 0) -or ($p.IndexOf('?') -ge 0)
                if ($isGlob) {
                    $frArgs.Add("--path-glob")
                } else {
                    $frArgs.Add("--path")
                }
                $frArgs.Add($p)
            }

            $frExit = Invoke-NativeLive "git" $frArgs.ToArray()
            if ($frExit -ne 0) {
                throw "git filter-repo failed (exit $frExit)."
            }
            Write-Ok "Path removal complete"

            $refsAfter = Get-RefSnapshot
            $changedRefs = Get-ChangedRefCount $refsBefore $refsAfter
            if ($changedRefs -eq 0) {
                $NothingChanged = $true
                Write-Warn "Rewrite changed 0 refs (rule/path likely matched nothing)"
            } else {
                Write-Ok "Updated $changedRefs ref(s)"
            }

            foreach ($p in $pathsToRemove) {
                $isGlob = ($p.IndexOf('*') -ge 0) -or ($p.IndexOf('?') -ge 0)
                $pathSpec = if ($isGlob) { $p } else { ":(literal)$p" }
                $pRes = Invoke-Native "git" @("-c", "core.quotePath=false", "log", "--all", "--oneline", "--", $pathSpec)
                if ($pRes.ExitCode -ne 0) {
                    Write-Err "Verification failed for '$p' (exit $($pRes.ExitCode)): $($pRes.Text)"
                    throw "Verification failed; aborting before push gate."
                }
                if (-not [string]::IsNullOrWhiteSpace($pRes.Text)) {
                    $VerifyOk = $false
                    Write-Err "Still found history entries for '$p'!"
                    foreach ($hitLine in ($pRes.Lines | Select-Object -First 10)) {
                        Write-Host "           $hitLine" -ForegroundColor Red
                    }
                } else {
                    Write-Ok "0 history entries remaining for '$p'"
                }
            }
            $RewriteSummary = "Mode 2: $($pathsToRemove.Count) path(s), $changedRefs ref(s) updated"
        }

        $vanishedRefs = @($refsBefore.Keys | Where-Object { -not $refsAfter.ContainsKey($_) } | Sort-Object)
        $remainingBranchCount = @($refsAfter.Keys | Where-Object { $_ -like "refs/heads/*" }).Count
        $defaultBranchExists = $refsAfter.ContainsKey("refs/heads/$Branch")

        Write-Info "Rebuilt commit timeline preview (latest 15 commits):"
        $logArgs = if ($ScrubAllBranches) { @("log", "--all", "--oneline", "--decorate", "-n", "15") } else { @("log", "--oneline", "--decorate", "-n", "15", $Branch) }
        $logRes = Invoke-Native "git" $logArgs
        if ($logRes.ExitCode -eq 0) {
            foreach ($l in $logRes.Lines) {
                if (-not [string]::IsNullOrWhiteSpace($l)) {
                    Write-Host "    $l" -ForegroundColor DarkGray
                }
            }
        }

        # Re-add origin (git-filter-repo intentionally removes origin as a safety brake)
        $remList = (Invoke-Native "git" @("remote")).Lines
        if ($remList -contains "origin") {
            $null = Invoke-Native "git" @("remote", "set-url", "origin", $RepoUrl)
        } else {
            $null = Invoke-Native "git" @("remote", "add", "origin", $RepoUrl)
        }

        # ---------------------------------------------------------
        # [5/5] PUSH GATE
        # ---------------------------------------------------------
        Write-Step 5 5 "PUSH GATE"

        $afterTagsRes = Invoke-Native "git" @("tag")
        $afterTagCount = @($afterTagsRes.Lines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count
        $verifyLabel = if (-not $VerifyOk) {
            "LEAKS FOUND"
        } elseif ($NothingChanged) {
            "NO CHANGES"
        } elseif ($vanishedRefs.Count -gt 0) {
            "CLEAN (VANISHED REFS)"
        } else {
            "CLEAN"
        }

        Write-SummaryCard `
            -Target $RepoUrl `
            -Scope $ScopeSummary `
            -Tags "$afterTagCount tag(s)" `
            -Rewrite $RewriteSummary `
            -VerifyStatus $verifyLabel

        if ($vanishedRefs.Count -gt 0) {
            Write-Host ""
            Write-Warn "git-filter-repo removed $($vanishedRefs.Count) ref(s) locally because all their commits became empty:"
            foreach ($vr in $vanishedRefs) {
                Write-Hint "- $vr"
            }
            Write-Warn "Force-pushing will NOT delete these ref(s) on the remote (old commits/files remain there until deleted)."
            Write-Hint "Delete them manually from your local repo folder if desired:"
            foreach ($vr in $vanishedRefs) {
                Write-Host "    git push origin --delete $vr" -ForegroundColor Yellow
            }
        }

        if ($DryRun) {
            Write-Host ""
            Write-Info "Dry-run complete -- nothing was pushed."
        } elseif ($NothingChanged) {
            Write-Host ""
            Write-Info "Rewrite changed 0 refs -- skipping push."
        } else {
            $pushRefspecs = New-Object System.Collections.Generic.List[string]
            if ($ScrubAllBranches) {
                if ($remainingBranchCount -gt 0) {
                    $pushRefspecs.Add("refs/heads/*:refs/heads/*")
                }
            } else {
                if ($defaultBranchExists) {
                    $pushRefspecs.Add("refs/heads/${Branch}:refs/heads/${Branch}")
                }
            }
            if ($afterTagCount -gt 0) {
                $pushRefspecs.Add("refs/tags/*:refs/tags/*")
            }

            if ($pushRefspecs.Count -eq 0) {
                Write-Host ""
                Write-Warn "All target ref(s) vanished during rewrite -- skipping git push."
                Write-Hint "Use the 'git push origin --delete <ref>' command(s) above to remove them from the remote."
            } else {
                $pushArgs = New-Object System.Collections.Generic.List[string]
                $pushArgs.Add("push")
                $pushArgs.Add("origin")
                foreach ($rs in $pushRefspecs) {
                    $pushArgs.Add($rs)
                }
                $pushArgs.Add("--force")
                $pushCmdPreview = "git " + ($pushArgs -join " ")

                $requiredToken = "PUSH"
                if (-not $VerifyOk) {
                    $requiredToken = "FORCE-PUSH"
                    Write-Host ""
                    Write-Err "WARNING: Verification detected remaining leaks in the rewritten history!"
                    Write-Err "Pushing now will leave those matches on remote (review [FAIL] entries above)."
                }

                if ($SelectedDefaultOnly) {
                    Write-Host ""
                    Write-Warn "Default-branch-only scope: other remote branches and unmerged tags are NOT modified and may still contain old data."
                }

                Write-Host ""
                Write-Warn "Action: $pushCmdPreview"
                $confirm = Read-Host "  Type $requiredToken to force-push (anything else cancels safely)"

                if ($confirm -ceq $requiredToken) {
                    Write-Info "Force-pushing clean history to origin..."
                    $pushExit = Invoke-NativeLive "git" $pushArgs.ToArray()
                    if ($pushExit -ne 0) {
                        Write-Err "git push failed (exit $pushExit)."
                        Write-Warn "Troubleshooting hints:"
                        Write-Hint "- Branch protection / GH006: temporarily allow force-pushes in GitHub Settings -> Branches / Rules -> Rulesets, retry, then re-enable."
                        Write-Hint '- Auth / 403 / GCM: reset CLI credentials with: git config --global credential.helper manager  then  "protocol=https`nhost=github.com`n" | git credential reject'
                        throw "git push --force failed (exit $pushExit)."
                    }
                    $PushSucceeded = $true
                    Write-Ok "Clean history pushed to remote successfully!"

                    $topRule = New-RuleLine 68
                    Write-Host "`n  $topRule" -ForegroundColor DarkCyan
                    Write-Host "  NEXT STEP: Sync your local repo folder on PC" -ForegroundColor Cyan
                    Write-Host "  $topRule" -ForegroundColor DarkCyan
                    Write-Host "  Open Terminal in your local repo folder and run:" -ForegroundColor White
                    if ($ScrubAllBranches) {
                        Write-Host "    git fetch origin --prune --tags --force" -ForegroundColor Green
                        Write-Host "    git checkout $Branch" -ForegroundColor Green
                        Write-Host "    git reset --hard origin/$Branch" -ForegroundColor Green
                        Write-Hint "(For any other checked-out branch: git checkout <branch>; git reset --hard origin/<branch>)"
                    } else {
                        Write-Host "    git fetch origin --tags --force" -ForegroundColor Green
                        Write-Host "    git reset --hard origin/$Branch" -ForegroundColor Green
                    }
                    Write-Hint "Do NOT run 'git pull' and push back, or you will restore the old commits on remote."
                    if ($vanishedRefs.Count -gt 0) {
                        Write-Host ""
                        Write-Warn "Also delete vanished ref(s) from the remote:"
                        foreach ($vr in $vanishedRefs) {
                            Write-Host "    git push origin --delete $vr" -ForegroundColor Yellow
                        }
                    }
                    Write-Host ""
                } else {
                    Write-Warn "Push cancelled. Nothing on remote was changed."
                }
            }
        }
    }
} catch {
    Write-Host ""
    Write-Err $_.Exception.Message
    $ScriptExitCode = 1
} finally {
    Set-Location $OrigLoc

    if ($TempRulesUtf8 -and (Test-Path -LiteralPath $TempRulesUtf8)) {
        Remove-Item -LiteralPath $TempRulesUtf8 -Force -ErrorAction SilentlyContinue
    }

    if ($TempBase -and (Test-Path -LiteralPath $TempBase)) {
        Remove-Item -LiteralPath $TempBase -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $TempBase) {
            try {
                Get-ChildItem -LiteralPath $TempBase -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    if ($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
                        $_.Attributes = ($_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly))
                    }
                }
            } catch {}
            Remove-Item -LiteralPath $TempBase -Recurse -Force -ErrorAction SilentlyContinue
        }

        if (-not (Test-Path -LiteralPath $TempBase)) {
            Write-Ok "Cleaned up temporary workspace: $TempBase"
        } else {
            Write-Warn "Could not completely delete temporary workspace: $TempBase"
        }
    }

    if ($Mode1Ran -and $PushSucceeded -and (-not $DryRun) -and ($ScriptExitCode -eq 0) -and (Test-Path -LiteralPath $RulesFile)) {
        if (Test-TrackedRulesFile $RulesFile) {
            Write-Info "Tracked file '$RulesLabel' is protected and will not be cleared."
        } else {
            $wipe = Read-Host "`n  Clear $RulesLabel now so scrubbed strings don't linger on disk? (Y/N)"
            if ($wipe -match "^[Yy]$") {
                $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
                [System.IO.File]::WriteAllText($RulesFile, "# Cleared after scrub on $(Get-Date -Format 'dd-MM-yyyy HH:mm')`n", $utf8NoBom)
                Write-Ok "$RulesLabel cleared."
            }
        }
    }
}

if ($ScriptExitCode -ne 0) {
    exit $ScriptExitCode
}
