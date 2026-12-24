# talaka statusline — pipeline-aware status bar for Claude Code (Windows).
# Line 1 (always): agent | feature [STAGE] | context bar | cost | lines
# Line 2 (alerts): only rendered when something needs attention
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$stream = [Console]::OpenStandardInput()
$reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true, 8192)
$raw = $reader.ReadToEnd()
$reader.Dispose()
if (-not $raw) { exit }
$data = $raw | ConvertFrom-Json

# --- JSON fields ---
$model = if ($data.model.display_name) { $data.model.display_name } else { "?" }
$projectDir = if ($data.workspace.project_dir) { $data.workspace.project_dir } else { $data.workspace.current_dir }
$pct = if ($null -ne $data.context_window.used_percentage) { [math]::Floor([double]$data.context_window.used_percentage) } else { 0 }
$cost = if ($null -ne $data.cost.total_cost_usd) { [double]$data.cost.total_cost_usd } else { 0.0 }
$linesAdded = if ($null -ne $data.cost.total_lines_added) { [int]$data.cost.total_lines_added } else { 0 }
$linesRemoved = if ($null -ne $data.cost.total_lines_removed) { [int]$data.cost.total_lines_removed } else { 0 }

# Usage limits. Claude Code supplies these; -1 means "not present in the
# payload" so a genuine 0% still renders.
function Get-Pct($v) { if ($null -ne $v) { [math]::Floor([double]$v) } else { -1 } }
$lim5h    = Get-Pct $data.rate_limits.five_hour.used_percentage
$lim7d    = Get-Pct $data.rate_limits.seven_day.used_percentage
$limSpend = Get-Pct $data.rate_limits.spend_limit.used_percentage
$reset5h  = if ($null -ne $data.rate_limits.five_hour.resets_at) { [long]$data.rate_limits.five_hour.resets_at } else { 0 }
$reset7d  = if ($null -ne $data.rate_limits.seven_day.resets_at) { [long]$data.rate_limits.seven_day.resets_at } else { 0 }

function Format-Until([long]$at) {
    if ($at -le 0) { return "" }
    $delta = $at - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if ($delta -le 0) { return "" }
    if     ($delta -ge 86400) { return "$([math]::Floor($delta / 86400))d" }
    elseif ($delta -ge 3600)  { return "$([math]::Floor($delta / 3600))h" }
    else                      { return "$([math]::Floor($delta / 60))m" }
}

# --- Colors ---
$e = [char]27
$cyan    = "$e[36m"; $magenta = "$e[35m"; $green = "$e[32m"
$yellow  = "$e[33m"; $red     = "$e[31m"; $dim   = "$e[2m"
$bold    = "$e[1m";  $reset   = "$e[0m"

# --- Pipeline state ---
# Artefacts dir: $env:ARTEFACTS_DIR, else the location saved at install
# (env.ARTEFACTS_DIR in .claude/settings.local.json), else .tlk.
# Mirrors shared/lifecycle/tools/artefacts-dir.sh.
$artName = $env:ARTEFACTS_DIR
if (-not $artName) {
    $localSettings = Join-Path $projectDir ".claude/settings.local.json"
    if (Test-Path $localSettings) {
        try { $artName = (Get-Content $localSettings -Raw | ConvertFrom-Json).env.ARTEFACTS_DIR } catch { $artName = $null }
    }
}
if (-not $artName) { $artName = ".tlk" }
$tlkDir = if ([System.IO.Path]::IsPathRooted($artName)) { $artName } else { Join-Path $projectDir $artName }
$activeAgent = $null
$slug = ""; $stage = ""; $featCount = 0; $featPath = ""

if (Test-Path $tlkDir) {
    $sessionState = Join-Path $tlkDir "SESSION-STATE.md"
    $activeFeature = ""

    if (Test-Path $sessionState) {
        $content = Get-Content $sessionState -Raw
        if ($content -match '(?m)^## Active agent\s*\r?\n(.+)') {
            $sa = $Matches[1].Trim()
            # "(none)" and the template's "_(none — …)_" both mean unset.
            if ($sa -and $sa -notmatch '^_?\(none') {
                if (-not $activeAgent) { $activeAgent = $sa }
            }
        }
        if ($content -match '(?m)^## Active feature\s*\r?\n(.+)') {
            $af = $Matches[1].Trim()
            if ($af -and $af -notmatch '^_?\(none') { $activeFeature = $af }
        }
    }

    # Find the active feature's folder. session.sh records a slug ("f22-old"); a
    # folder name or a path also turns up. Resolve whichever it is — as a path, a
    # folder under features/, or the folder whose name ends in "-<slug>" — and
    # only with no match fall back to the newest folder (issue #44).
    $featuresDir = Join-Path $tlkDir "features"
    if ($activeFeature) {
        $af = $activeFeature.TrimEnd('/', '\')
        foreach ($c in @($af, (Join-Path $projectDir $af), (Join-Path $featuresDir $af))) {
            if (Test-Path -LiteralPath $c -PathType Container) { $featPath = $c; break }
        }
        if (-not $featPath -and (Test-Path $featuresDir)) {
            $match = Get-ChildItem $featuresDir -Directory |
                Where-Object { $_.Name.EndsWith("-$af") } |
                Sort-Object Name -Descending | Select-Object -First 1
            if ($match) { $featPath = $match.FullName }
        }
    }
    if (-not $featPath -and (Test-Path $featuresDir)) {
        $latest = Get-ChildItem $featuresDir -Directory |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($latest) { $featPath = $latest.FullName }
    }

    # Count active features
    $featuresDir = Join-Path $tlkDir "features"
    if (Test-Path $featuresDir) {
        $featCount = @(Get-ChildItem $featuresDir -Directory).Count
    }

    # Determine pipeline stage
    if ($featPath -and (Test-Path $featPath)) {
        $slug = (Split-Path $featPath -Leaf) -replace '^\d{4}-\d{2}-\d{2}-',''
        $hasSpec = Test-Path (Join-Path $featPath "spec.md")
        $hasUx   = Test-Path (Join-Path $featPath "ux-design.md")
        $hasTech = Test-Path (Join-Path $featPath "tech-plan.md")

        # Designed by /patterns-adapting or /cli-designing: that design is the spec.
        $hasDesign = (Test-Path (Join-Path $featPath "adaptation.md")) -or (Test-Path (Join-Path $featPath "scorecard.md"))
        if (-not $hasSpec -and $hasDesign) { $hasSpec = $true; $hasUx = $true }

        if     (-not $hasSpec) { $stage = "SPEC" }
        elseif (-not $hasUx)   { $stage = "UX" }
        elseif (-not $hasTech) { $stage = "ARCH" }
        else                   { $stage = "BUILD/QA" }
    }
}

# === LINE 1: Compact always-visible bar ===
$l1 = ""

# Agent
if ($activeAgent) { $l1 = "${cyan}@${activeAgent}${reset}" }
else              { $l1 = "${dim}[${model}]${reset}" }

# Feature + stage
if ($slug) {
    $l1 += " ${dim}|${reset} ${magenta}${slug}${reset} ${dim}[${stage}]${reset}"
}

# Context bar (8-wide)
$barWidth = 8
$filled = [math]::Floor($pct * $barWidth / 100)
$empty = $barWidth - $filled
if     ($pct -lt 50) { $barColor = $green }
elseif ($pct -lt 80) { $barColor = $yellow }
else                  { $barColor = $red }
$filledStr = "$([char]0x2593)" * $filled
$emptyStr  = "$([char]0x2591)" * $empty
$bar = "${barColor}${filledStr}${dim}${emptyStr}${reset}"

# Cost + lines
$costFmt = '$' + $cost.ToString("F2")
$linesFmt = "${green}+${linesAdded}${reset}/${red}-${linesRemoved}${reset}"

$l1 += " ${dim}|${reset} ${bar} ${pct}% ${dim}|${reset} ${costFmt} ${dim}|${reset} ${linesFmt}"

# Usage limits — a pace badge, then one bar per window. Same rules, thresholds
# and snapshot as pace.sh / statusline.sh (see the comments there):
#   surplus = quota left − time left; the bar's fill is quota used and its ┆
#   replaces the cell the elapsed share of the window falls into (8 cells, always).
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
function Get-Pace([int]$used, [long]$at, [long]$win) {
    if ($used -lt 0 -or $at -le $now) { return $null }
    $left = [math]::Min($at - $now, $win)
    $tleft = [math]::Floor($left * 100 / $win)
    return @{ Surplus = [int](100 - $used - $tleft); TLeft = [int]$tleft }
}

# Thresholds: defaults, then `- **Pace thresholds:** `k=v …`` in .tlk/PROJECT.md
$th = @{ slow5h = -15; slow7d = -10; push5h = 20; push7d = 10; stop5h = 90; stop7d = 95 }
$projectMd = Join-Path $tlkDir "PROJECT.md"
if (Test-Path $projectMd) {
    $thLine = Get-Content $projectMd | Where-Object { $_ -match '^\s*-\s+\*\*Pace thresholds:\*\*' } | Select-Object -First 1
    if ($thLine -and $thLine -match '`([^`<][^`]*)`') {
        foreach ($kv in ($Matches[1] -split '\s+')) {
            if ($kv -match '^(slow5h|slow7d|push5h|push7d|stop5h|stop7d)=(-?\d+)$') { $th[$Matches[1]] = [int]$Matches[2] }
        }
    }
}

$p5 = Get-Pace $lim5h $reset5h 18000
$p7 = Get-Pace $lim7d $reset7d 604800
$s7OrZero = if ($p7) { $p7.Surplus } else { 0 }
$s5OrZero = if ($p5) { $p5.Surplus } else { 0 }

$mode = ""; $win = ""
if     ($lim7d -ge $th.stop7d) { $mode = "stop"; $win = "7d" }
elseif ($lim5h -ge $th.stop5h) { $mode = "stop"; $win = "5h" }
elseif ($p7 -and $p7.Surplus -le $th.slow7d) { $mode = "slow-down"; $win = "7d" }
elseif ($p5 -and $p5.Surplus -le $th.slow5h) { $mode = "slow-down"; $win = "5h" }
elseif ($p5 -and $p5.TLeft -le 20 -and $p5.Surplus -ge $th.push5h -and $s7OrZero -ge 0) { $mode = "speed-up"; $win = "5h" }
elseif ($p7 -and $p7.Surplus -ge $th.push7d -and $s5OrZero -ge -5) { $mode = "speed-up"; $win = "7d" }
elseif ($lim5h -ge 0 -or $lim7d -ge 0) { $mode = "normal" }

$middot = [char]0x00B7
$badge = switch ($mode) {
    "stop"      { "${red}$([char]0x25A0) stop${middot}${win}${reset}" }
    "slow-down" { "${yellow}$([char]0x25BC) slow-down${middot}${win}${reset}" }
    "speed-up"  { "${green}$([char]0x25B2) speed-up${middot}${win}${reset}" }
    "normal"    { "${dim}$([char]0x25CF) normal${reset}" }
    default     { "" }
}

# Hand the measurement to the coordinator (pace.sh --mode reads it back).
if ((Test-Path $tlkDir) -and ($lim5h -ge 0 -or $lim7d -ge 0)) {
    # Same rules as pace_write_snapshot in pace.sh: rewrite only when the numbers
    # change or the snapshot is 30s old, and sweep temp files a killed render
    # left behind (older than a minute, so a live writer's is never touched).
    $snap = Join-Path $tlkDir "usage.env"
    $tmp = "$snap.tmp.$PID"
    $values = "used_5h=$lim5h`nresets_5h=$reset5h`nused_7d=$lim7d`nresets_7d=$reset7d`nused_spend=$limSpend`n"
    $write = $true
    if (Test-Path $snap) {
        try {
            $prev = 0; $old = ""
            foreach ($line in [System.IO.File]::ReadAllLines($snap)) {
                if ($line -match '^captured_at=(\d+)$') { $prev = [long]$Matches[1] } else { $old += "$line`n" }
            }
            $age = $now - $prev
            if ($old -eq $values -and $age -ge 0 -and $age -lt 30) { $write = $false }
        } catch { }
    }
    if ($write) {
        $cutoff = (Get-Date).AddMinutes(-1)
        Get-ChildItem -LiteralPath $tlkDir -Filter "usage.env.tmp.*" -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff } |
            Remove-Item -Force -ErrorAction SilentlyContinue
        try {
            [System.IO.File]::WriteAllText($tmp, "captured_at=$now`n$values")
            Move-Item -Force $tmp $snap
        } catch { Remove-Item -Force $tmp -ErrorAction SilentlyContinue }
    }
}

# Same ▓/░ as the context bar; the fill rounds up to whole cells.
function Format-Bar([int]$used, $elapsed, $col) {
    $cells = 8
    if ($used -gt 100) { $used = 100 }
    $full = [math]::Floor(($used * $cells + 99) / 100)
    $mark = if ($null -ne $elapsed) { [math]::Min([math]::Floor($elapsed * $cells / 100), $cells - 1) } else { -1 }
    $out = ""; $cur = ""
    for ($i = 0; $i -lt $cells; $i++) {
        if     ($i -eq $mark)                   { $sty = $bold; $ch = [char]0x2506 }
        elseif ($i -lt $full)                   { $sty = $col; $ch = [char]0x2593 }
        else                                    { $sty = $dim; $ch = [char]0x2591 }
        if ($cur -ne $sty) { $out += "${reset}${sty}" }; $cur = $sty
        $out += $ch
    }
    return "${out}${reset}"
}

function Format-Limit($lbl, [int]$used, $pace, [long]$at) {
    if ($used -lt 0) { return "" }
    if     ($used -ge 95)                     { $col = $red }
    elseif ($pace -and $pace.Surplus -lt -5)  { $col = $yellow }
    elseif ($pace)                            { $col = $green }
    elseif ($used -ge 80)                     { $col = $red }
    elseif ($used -ge 50)                     { $col = $yellow }
    else                                      { $col = $green }
    $elapsed = if ($pace) { 100 - $pace.TLeft } else { $null }
    $seg = "$lbl $(Format-Bar $used $elapsed $col) ${col}${used}%${reset}"
    $until = Format-Until $at
    if ($until) { $seg += " ${dim}$([char]0x21BB) ${until}${reset}" }
    return $seg
}

$limSegs = @($badge, (Format-Limit "5h" $lim5h $p5 $reset5h), (Format-Limit "7d" $lim7d $p7 $reset7d))
if ($limSpend -ge 50) { $limSegs += Format-Limit "spend" $limSpend $null 0 }
$limSegs = @($limSegs | Where-Object { $_ })
if ($limSegs.Count -gt 0) { $l1 += " ${dim}|${reset} " + ($limSegs -join " ${dim}|${reset} ") }

Write-Host $l1

# === LINE 2: Conditional alerts ===
$alerts = @()

# --- Alert: usage limit running out ---
# Before the .tlk check below: running out of quota matters whether or not this
# project has the kit installed.
foreach ($lim in @(@("5h", $lim5h, $reset5h), @("7d", $lim7d, $reset7d), @("spend", $limSpend, 0))) {
    $lbl = $lim[0]; $p = [int]$lim[1]; $at = [long]$lim[2]
    if ($p -lt 80) { continue }
    $until = Format-Until $at
    $msg = "$lbl limit $p%"
    if ($until) { $msg += " (resets $until)" }
    if ($p -ge 95) { $alerts += "${red}${msg}${reset}" } else { $alerts += "${yellow}${msg}${reset}" }
}

function Write-Alerts($alerts) {
    if ($alerts.Count -eq 0) { return }
    $line2 = ""
    for ($i = 0; $i -lt $alerts.Count; $i++) {
        if ($i -gt 0) { $line2 += " ${dim}|${reset} " }
        $line2 += $alerts[$i]
    }
    Write-Host "${yellow}$([char]0x26A0)${reset} $line2"
}

# Everything below reads the kit's own state.
if (-not (Test-Path $tlkDir)) { Write-Alerts $alerts; exit }

# --- Alert: Memory stale (SESSION-STATE.md > 24h) ---
$ssPath = Join-Path $tlkDir "SESSION-STATE.md"
if (Test-Path $ssPath) {
    $mtime = (Get-Item $ssPath).LastWriteTime
    $ageHours = [math]::Floor(((Get-Date) - $mtime).TotalHours)
    if ($ageHours -ge 24) {
        $ageDays = [math]::Floor($ageHours / 24)
        $alerts += "${yellow}mem:stale ${ageDays}d${reset}"
    }
}

# --- Alert: Feature stuck (handoff-log.md > 48h) ---
if ($featPath -and (Test-Path $featPath)) {
    $handoff = Join-Path $featPath "handoff-log.md"
    if (Test-Path $handoff) {
        $hoMtime = (Get-Item $handoff).LastWriteTime
        $hoAgeH = [math]::Floor(((Get-Date) - $hoMtime).TotalHours)
        if ($hoAgeH -ge 48) {
            $hoAgeD = [math]::Floor($hoAgeH / 24)
            $alerts += "${red}${slug} STUCK ${hoAgeD}d${reset}"
        }
    }
}

# --- Alert: Yaga investigation active ---
$debugDir = Join-Path $tlkDir "debug"
if (Test-Path $debugDir) {
    $activeInv = Get-ChildItem $debugDir -Directory |
        Sort-Object Name -Descending | Select-Object -First 1
    if ($activeInv) {
        $hypo     = Join-Path $activeInv.FullName "hypothesis.md"
        $instLog  = Join-Path $activeInv.FullName "instrumentation-log.md"
        $findings = Join-Path $activeInv.FullName "findings.md"

        $yagaPhase = "hypothesize"
        if ((Test-Path $hypo) -and (Get-Content $hypo | Measure-Object -Line).Lines -gt 5) {
            $yagaPhase = "instrument"
            if ((Test-Path $instLog) -and (Get-Content $instLog | Measure-Object -Line).Lines -gt 3) {
                $yagaPhase = "observe"
            }
            if ((Test-Path $findings) -and (Get-Content $findings | Measure-Object -Line).Lines -gt 3) {
                $yagaPhase = "strip"
            }
        }
        $alerts += "${cyan}yaga:${yagaPhase}${reset}"
    }
}

# --- Alert: artefact sync (tlk sync) — same rule as statusline.sh: quiet while
# in sync, an alert for a conflict, a held-back push or an unreachable remote.
$syncState = Join-Path $tlkDir ".sync/state"
if ((Test-Path $syncState) -and (Test-Path (Join-Path $tlkDir ".git"))) {
    $ss = ((Get-Content $syncState -TotalCount 1) -split ' ')[0]
    if ($ss -like 'conflict*') { $alerts += "${red}sync:conflict${reset}" }
    elseif ($ss -eq 'secrets') { $alerts += "${yellow}sync:held${reset}" }
    elseif ($ss -in @('offline', 'behind', 'error')) { $alerts += "${yellow}sync:${ss}${reset}" }
}

# --- Alert: side-tasks — small tracked work outside any feature (issue #45) ---
# "ST: 2 open · 1 uncommitted": open/in-progress/blocked count as open, verified
# (Bagnik passed, Zlydni not yet) as uncommitted. Same rule as statusline.sh.
$stDir = Join-Path $tlkDir "side-tasks"
if (Test-Path $stDir) {
    $stOpen = 0; $stUncommitted = 0
    foreach ($d in Get-ChildItem $stDir -Directory) {
        $brief = Join-Path $d.FullName "brief.md"
        if (-not (Test-Path $brief)) { continue }
        $line = Get-Content $brief | Where-Object { $_.StartsWith('- **Status:** ') } | Select-Object -First 1
        if (-not $line) { continue }
        $st = $line.Substring('- **Status:** '.Length).Trim()
        if ($st -in @('open', 'in-progress', 'blocked')) { $stOpen++ }
        elseif ($st -eq 'verified') { $stUncommitted++ }
    }
    if ($stOpen -gt 0 -or $stUncommitted -gt 0) {
        $stBadge = "ST: $stOpen open"
        if ($stUncommitted -gt 0) { $stBadge += " $([char]0x00B7) $stUncommitted uncommitted" }
        $alerts += "${cyan}${stBadge}${reset}"
    }
}

# --- Alert: Autoresearch ratchet status ---
$ratchetLog = Join-Path $tlkDir "autoresearch/runs/ratchet.jsonl"
$rejectedLog = Join-Path $tlkDir "autoresearch/runs/rejected.jsonl"
if (Test-Path $ratchetLog) {
    $accepted = (Get-Content $ratchetLog | Measure-Object -Line).Lines
    $rejected = 0
    if (Test-Path $rejectedLog) {
        $rejected = (Get-Content $rejectedLog | Measure-Object -Line).Lines
    }
    $gen = $accepted + $rejected
    $lastLine = Get-Content $ratchetLog | Select-Object -Last 1
    if ($lastLine) {
        try {
            $entry = $lastLine | ConvertFrom-Json
            $score = $entry.proposal_composite
            if ($null -ne $score) {
                $scoreFmt = ([double]$score).ToString("F2")
                $alerts += "${green}ratchet:gen${gen} `u{2191}${scoreFmt}${reset}"
            }
        } catch {}
    }
}

# --- Alert: Multiple active features ---
if ($featCount -gt 1) {
    $alerts += "${dim}${featCount} feats${reset}"
}

# Output line 2 only if alerts exist
Write-Alerts $alerts
