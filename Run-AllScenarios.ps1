<#
.SYNOPSIS
    Runs every drift scenario in one go and writes a results folder you can commit and push.

.DESCRIPTION
    For each scenario it runs Check-StaticDataDrift.ps1, compares the real exit code with the
    expected one, and saves the raw output. It makes NO decisions and changes NO data.

    Output:  results\<timestamp>\SUMMARY.md       (table: expected vs actual)
             results\<timestamp>\NN-<schema>-<tag>.log   (full output per run)
             results\<timestamp>\NN-...\ (copy of the report and extracted artifact)

    Prerequisites: the databases were (re)built with demo-database\create-demo-database.sql,
    and the release history was built with tools\Build-ReleaseHistory.ps1.

.PARAMETER TagPrefix
    Prefix of the release tags. Default 'poc-' (tags poc-v3.9.0 ...)
#>
[CmdletBinding()]
param(
    [string] $RepoPath  = (Get-Location).Path,
    [string] $TagPrefix = 'poc-',
    [string] $ConnectString = '//localhost:1521/DEV1'
)

$ErrorActionPreference = 'Continue'

function Get-LineColor([string]$line) {
    # One place that decides the colour of an output line (also used by the runner).
    switch -Regex ($line) {
        '^\s*DRIFT'              { return 'Red' }
        '^\s*CLEAN'              { return 'Green' }
        '^\s*ERROR'              { return 'Red' }
        'MISSING in database'    { return 'Yellow' }
        'EXTRA in database'      { return 'Magenta' }
        'VALUE DIFFERS'          { return 'Cyan' }
        '^\s+(git|database)\s+:' { return 'Cyan' }
        '^\s*(Add|Edit|Delete)\s' { return 'Red' }
        '^\s*Table '            { return 'White' }
        '^=='                    { return 'Cyan' }
        '^RESULT='               { return 'DarkGray' }
        default                  { return 'Gray' }
    }
}

$check = Join-Path $RepoPath 'Check-StaticDataDrift.ps1'
if (-not (Test-Path $check)) { Write-Host "Check-StaticDataDrift.ps1 not found in $RepoPath" -ForegroundColor Red; exit 2 }

$ps = (Get-Command powershell.exe -ErrorAction SilentlyContinue)
if (-not $ps) { $ps = Get-Command pwsh -ErrorAction SilentlyContinue }
if (-not $ps) { Write-Host "No PowerShell executable found." -ForegroundColor Red; exit 2 }

# Expect: 0 = clean, 1 = drift.   WRONG PAIRING rows prove that the tag decides the version.
# Change direction in Flyway's table: Add = row in git but missing in the database, Delete = row in the database but not in git.
$scenarios = @(
    @{ Rel='v3.9.0'; Schema='TARGET_V3_9_0'; Expect=1; Note='Planted drift: extra row XX in the database (expect REF_COUNTRY:Delete)' },
    @{ Rel='v4.0.0'; Schema='TARGET_V4_0_0'; Expect=1; Note='Planted drift: ENVIRONMENT_BANNER missing in the database (expect CFG_SETTING:Add)' },
    @{ Rel='v4.1.0'; Schema='TARGET_V4_1_0'; Expect=1; Note='Planted drift: HOME_BLDG premium 360 instead of 350 (expect REF_COVERAGE_TYPE:Edit)' },
    @{ Rel='v4.2.0'; Schema='TARGET_V4_2_0'; Expect=0; Note='Clean baseline: must report no drift' },
    @{ Rel='v4.0.0'; Schema='TARGET_V3_9_0'; Expect=1; Note='WRONG PAIRING on purpose: 3.9.0 database against the 4.0.0 tag, must show drift' },
    @{ Rel='v3.9.0'; Schema='TARGET_V4_2_0'; Expect=1; Note='WRONG PAIRING on purpose: 4.2.0 database against the 3.9.0 tag, must show drift' }
)

$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$outDir = Join-Path $RepoPath "results\$stamp"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$gitHead = (& git -C $RepoPath rev-parse --short HEAD 2>$null)
$gitBranch = (& git -C $RepoPath rev-parse --abbrev-ref HEAD 2>$null)

$lines = @()
$detailSections = @()
$n = 0
foreach ($s in $scenarios) {
    $n++
    $tag = "$TagPrefix$($s.Rel)"
    $name = '{0:00}-{1}-{2}' -f $n, $s.Schema, $tag
    Write-Host "`n#### [$n/$($scenarios.Count)] $tag vs $($s.Schema)  (expect exit $($s.Expect))" -ForegroundColor Cyan

    $runReports = Join-Path $outDir $name
    $out = & $ps.Source -NoProfile -ExecutionPolicy Bypass -File $check -Tag $tag -TargetSchema $s.Schema `
            -ConnectString $ConnectString -RepoPath $RepoPath -ReportFolder $runReports 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    Set-Content -Path (Join-Path $outDir "$name.log") -Value $out -Encoding UTF8
    # The child process output is captured (so it can be saved), so colours are applied again here.
    $out | ForEach-Object { Write-Host "   $_" -ForegroundColor (Get-LineColor $_) }

    $res = ($out | Where-Object { $_ -like 'RESULT=*' } | Select-Object -Last 1)
    $rows = ''; $result = 'ERROR'
    if ($res -match 'RESULT=(\w+)') { $result = $Matches[1] }
    if ($res -match ';ROWS=(.*)$') { $rows = $Matches[1] }
    $blk = @(); $inBlk = $false
    foreach ($l in $out) { if ($l -like '*--- END ROW DETAIL ---*') { $inBlk = $false } elseif ($inBlk) { $blk += $l } elseif ($l -like '*--- ROW DETAIL ---*') { $inBlk = $true } }
    if ($blk.Count -gt 0) { $detailSections += @("", "### $n. $tag vs $($s.Schema)", "", '```') + $blk + @('```') }
    $ok = if ($code -eq $s.Expect) { 'MATCH' } else { 'MISMATCH' }
    $resultColour = if ($ok -eq 'MATCH') { 'Green' } else { 'Red' }
    Write-Host ("   => expected exit {0}, got {1}: {2}" -f $s.Expect, $code, $ok) -ForegroundColor $resultColour
    $lines += "| $n | $tag | $($s.Schema) | $($s.Expect) | $code | $result | $ok | $rows | $($s.Note) |"
}

$matches_ = ($lines | Where-Object { $_ -match '\| MATCH \|' }).Count
$summary = @(
    "# Drift scenario results", "",
    "- Run: $stamp", "- Repo commit: $gitHead on branch $gitBranch", "- Result: $matches_ of $($scenarios.Count) scenarios matched the expectation", "",
    "Exit codes: 0 = no drift, 1 = drift, 2 = error.", "",
    "| # | Tag | Schema | Expected | Actual | Result | Check | Data rows (Table:Change) | Scenario |",
    "|---|-----|--------|----------|--------|--------|-------|--------------------------|----------|"
) + $lines + @("", "## Row-level detail of the drift found") + $detailSections
Set-Content -Path (Join-Path $outDir 'SUMMARY.md') -Value $summary -Encoding UTF8

Write-Host "`n$matches_ of $($scenarios.Count) scenarios matched." -ForegroundColor $(if ($matches_ -eq $scenarios.Count) { 'Green' } else { 'Yellow' })
Write-Host "Results folder: $outDir"
Write-Host "To share the results (only when told to):"
Write-Host "  git add results; git commit -m 'Add scenario results $stamp'; git push origin $gitBranch"
exit 0
