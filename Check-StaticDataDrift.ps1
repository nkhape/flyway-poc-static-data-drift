<#
.SYNOPSIS
    Checks one Oracle schema for static data drift against a tagged version in git.

.DESCRIPTION
    1. Checks out the given git TAG into a temporary worktree (your working copy is not touched).
    2. Runs 'flyway diff' with that tag's schema model as the source and the Oracle schema as the target.
    3. Reports data differences and sets the exit code.

    The tag is the version. There is no fallback: if the tag does not exist the script stops.
    The schema model has ONE schema folder (DEMO_INSURANCE). It is mapped onto the target
    schema (for example TARGET_V3_9_0) with -schemaModelSchemas, so no files are rewritten.

    Only differences of Object Type "Data" count as drift. Other differences (for example views
    that exist in the model but not in the target schema) are counted but ignored.

    Exit codes:  0 = no drift   1 = drift found   2 = error (this is NOT drift)

    The last line printed is machine readable:
    RESULT=<CLEAN|DRIFT|ERROR>;TAG=..;COMMIT=..;SCHEMA=..;DATAROWS=n;ROWS=Table:Change|Table:Change

.PARAMETER Tag
    Git tag to compare against, for example poc-v4.0.0

.PARAMETER TargetSchema
    Oracle schema to check, for example TARGET_V4_0_0

.PARAMETER ConnectString
    Oracle connect string. Default //localhost:1521/DEV1

.PARAMETER ModelSchema
    The schema folder name inside flyway/schema-model. Default DEMO_INSURANCE

.PARAMETER RepoPath
    Path to the git repository. Default: current folder

.PARAMETER ReportFolder
    Where reports go. Default: <RepoPath>\drift-reports

.NOTES
    Optional environment variables:
        DRIFT_TARGET_PASSWORD   password of the target schema user (default: the demo default of the old script)
        DRIFT_TARGET_USER       defaults to the target schema name
        DRIFT_FLYWAY_EXE        path to a specific flyway executable

.EXAMPLE
    .\Check-StaticDataDrift.ps1 -Tag poc-v4.0.0 -TargetSchema TARGET_V4_0_0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $TargetSchema,
    [string] $ConnectString = '//localhost:1521/DEV1',
    [string] $ModelSchema   = 'DEMO_INSURANCE',
    [string] $RepoPath      = (Get-Location).Path,
    [string] $ReportFolder
)

# 'Continue' on purpose: in Windows PowerShell 5.1 native stderr text would otherwise abort the script.
$ErrorActionPreference = 'Continue'
$worktree = $null
$state = @{ Result = 'ERROR'; Commit = '-'; DataRows = 0; Rows = '' }

function Say($m, $c = 'White') { Write-Host $m -ForegroundColor $c }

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

function Resolve-Flyway {
    if ($env:DRIFT_FLYWAY_EXE -and (Test-Path $env:DRIFT_FLYWAY_EXE)) { return $env:DRIFT_FLYWAY_EXE }
    $cmd = Get-Command flyway -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $desktop = 'C:\Program Files\Red Gate\Flyway Desktop\flyway\flyway.cmd'
    if (Test-Path $desktop) { return $desktop }
    throw "Flyway was not found. Put flyway on PATH or set DRIFT_FLYWAY_EXE."
}

function Get-DataRowDetail {
    # Which rows differ? Uses 'flyway diffText -outputType=json': for every changed static data table Flyway
    # returns the table as it is in git (from) and as it is in the database (to). We compare them by first column.
    param([string]$Flyway, [string]$WorkDir, [string]$Artifact, [string]$JsonPath)
    Push-Location $WorkDir
    try { $o = & $Flyway diffText '-configFiles=flyway/flyway.toml' "-diffText.artifactFilename=$Artifact" '-outputType=json' 2>&1 | ForEach-Object { "$_" } }
    finally { Pop-Location }
    $raw = $o -join "`n"
    $a = $raw.IndexOf('{'); $b = $raw.LastIndexOf('}')
    if ($a -lt 0 -or $b -le $a) { return @('(row detail unavailable: diffText did not return JSON)') }
    $jsonText = $raw.Substring($a, $b - $a + 1)
    # Keep Flyway's own JSON exactly as returned, so it can be used by other tools.
    if ($JsonPath) { Set-Content -Path $JsonPath -Value $jsonText -Encoding UTF8 }
    $json = $jsonText | ConvertFrom-Json
    $out = @()
    foreach ($d in @($json.differences | Where-Object { $_.objectType -eq 'Data' })) {
        $gitLines = @(); $dbLines = @()
        if ($d.from) { $gitLines = @($d.from.definition -split "`r?`n" | Where-Object { $_.Trim() -ne '' }) }
        if ($d.to)   { $dbLines  = @($d.to.definition   -split "`r?`n" | Where-Object { $_.Trim() -ne '' }) }
        $table = if ($d.from) { $d.from.name } else { $d.to.name }
        $header = if ($gitLines.Count) { $gitLines[0] } elseif ($dbLines.Count) { $dbLines[0] } else { '' }
        $out += "Table $table   columns: $header"
        $git = [ordered]@{}; foreach ($l in ($gitLines | Select-Object -Skip 1)) { $git[($l -split ',', 2)[0].Trim()] = $l }
        $db  = [ordered]@{}; foreach ($l in ($dbLines  | Select-Object -Skip 1)) { $db[($l -split ',', 2)[0].Trim()] = $l }
        foreach ($k in $git.Keys) {
            if (-not $db.Contains($k))     { $out += "  MISSING in database : $($git[$k])" }
            elseif ($git[$k] -ne $db[$k])  { $out += "  VALUE DIFFERS ($k)"; $out += "      git      : $($git[$k])"; $out += "      database : $($db[$k])" }
        }
        foreach ($k in $db.Keys) { if (-not $git.Contains($k)) { $out += "  EXTRA in database   : $($db[$k])" } }
    }
    return $out
}

try {
    # ------------------------------------------------------------ checks
    Say "== Drift check: tag '$Tag' vs schema '$TargetSchema'" Cyan
    if (-not (Test-Path (Join-Path $RepoPath '.git'))) { throw "'$RepoPath' is not a git repository." }
    # Same demo default as the old script. Password handling is deliberately left as it was for now.
    $pw = if ($env:DRIFT_TARGET_PASSWORD) { $env:DRIFT_TARGET_PASSWORD } else { 'ChangeMe_Demo_123' }
    $user = if ($env:DRIFT_TARGET_USER) { $env:DRIFT_TARGET_USER } else { $TargetSchema }
    $flyway = Resolve-Flyway
    if (-not $ReportFolder) { $ReportFolder = Join-Path $RepoPath 'drift-reports' }
    New-Item -ItemType Directory -Force -Path $ReportFolder | Out-Null

    # ------------------------------------------------------------ tag -> worktree
    & git -C $RepoPath fetch --tags --force origin 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Say "  (could not fetch tags from origin, using local tags)" Yellow }

    $commit = (& git -C $RepoPath rev-parse --short "refs/tags/$Tag^{commit}" 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $commit) { throw "Tag '$Tag' does not exist. Stopping, not guessing another version." }
    $state.Commit = $commit
    Say "  Tag $Tag = commit $commit"

    & git -C $RepoPath worktree prune 2>&1 | Out-Null
    $worktree = Join-Path ([IO.Path]::GetTempPath()) ("drift-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    & git -C $RepoPath worktree add --detach $worktree "refs/tags/$Tag" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "git worktree add failed for tag '$Tag'." }

    $modelPath = Join-Path $worktree "flyway\schema-model\$ModelSchema"
    if (-not (Test-Path $modelPath)) { throw "Tag '$Tag' has no schema model folder 'flyway/schema-model/$ModelSchema'." }
    $others = Get-ChildItem (Join-Path $worktree 'flyway\schema-model') -Directory | Where-Object Name -ne $ModelSchema
    if ($others) { Say "  Warning: extra schema folders in this tag: $($others.Name -join ', ')" Yellow }

    # ------------------------------------------------------------ flyway diff
    $stamp        = Get-Date -Format 'yyyyMMdd-HHmmss'
    $base         = Join-Path $ReportFolder "$stamp-$TargetSchema-$Tag"
    $artifactPath = "$base.artifact"
    $flywayArgs = @(
        'diff',
        '-configFiles=flyway/flyway.toml',
        '-diff.source=schemaModel',
        '-diff.target=drifttarget',
        "-schemaModelSchemas=$ModelSchema",
        "-environments.drifttarget.url=jdbc:oracle:thin:@$ConnectString",
        "-environments.drifttarget.user=$user",
        "-environments.drifttarget.password=$pw",
        "-environments.drifttarget.schemas=$TargetSchema",
        "-diff.artifactFilename=$artifactPath"
    )
    Say "  Running: flyway diff (source = schema model @ $Tag, target = $TargetSchema)"
    Push-Location $worktree
    try { $output = & $flyway @flywayArgs 2>&1 | ForEach-Object { "$_" } ; $flywayExit = $LASTEXITCODE }
    finally { Pop-Location }
    $text = $output -join "`n"

    # ------------------------------------------------------------ interpret
    # ERROR if Flyway printed an error line, or failed without producing a table.
    $tableRows = @()
    foreach ($line in $output) {
        if ($line -match '^\|\s*(\S+)\s*\|\s*(\S+)\s*\|\s*(.+?)\s*\|\s*(\S+)\s*\|\s*(.+?)\s*\|\s*$') {
            if ($Matches[2] -ne 'Change') {
                $tableRows += [pscustomobject]@{ Id = $Matches[1]; Change = $Matches[2]; Type = $Matches[3]; Schema = $Matches[4]; Name = $Matches[5] }
            }
        }
    }
    $hasErrorLine = [bool]($output | Where-Object { $_ -match '^\s*ERROR' })
    if ($hasErrorLine -or ($flywayExit -ne 0 -and $tableRows.Count -eq 0)) {
        $errLines = ($output | Where-Object { $_ -match 'ERROR' } | Select-Object -First 3) -join ' / '
        throw "Flyway failed (exit $flywayExit). $errLines"
    }

    $dataRows  = @($tableRows | Where-Object { $_.Type -eq 'Data' })
    $otherRows = @($tableRows | Where-Object { $_.Type -ne 'Data' })
    $state.DataRows = $dataRows.Count
    $state.Rows = ($dataRows | ForEach-Object { "$($_.Name):$($_.Change)" }) -join '|'
    $state.Result = if ($dataRows.Count -gt 0) { 'DRIFT' } else { 'CLEAN' }

    # ------------------------------------------------------------ row-level detail (never changes the result)
    $detail = @()
    if ($state.Result -eq 'DRIFT') {
        try { $detail = @(Get-DataRowDetail -Flyway $flyway -WorkDir $worktree -Artifact $artifactPath -JsonPath "$base.diffText.json") }
        catch { $detail = @("(row detail failed: $($_.Exception.Message))") }
    }

    # ------------------------------------------------------------ report
    $report = @(
        "Static data drift report", "========================",
        "Tag:        $Tag (commit $commit)", "Schema:     $TargetSchema", "Result:     $($state.Result)",
        "Time:       $(Get-Date -Format 's')",
        "Data differences: $($dataRows.Count)   Other differences ignored: $($otherRows.Count)", "",
        "--- Data differences (table level) ---"
    ) + @($dataRows | ForEach-Object { "{0,-8} {1}" -f $_.Change, $_.Name }) +
        @("", "--- Row-level detail ---") + $detail +
        @("", "--- Raw Flyway output ---", $text)
    Set-Content -Path "$base.txt" -Value $report -Encoding UTF8
    if (Test-Path "$base.diffText.json") { Say "  Raw Flyway JSON saved: $base.diffText.json" DarkGray }
    if (Test-Path $artifactPath) { Say "  Flyway artifact kept: $artifactPath (Flyway's own file, read by 'flyway diffText'; not human readable)" DarkGray }

    Say ""
    if ($state.Result -eq 'DRIFT') {
        Say "DRIFT: $($dataRows.Count) data difference(s)" Red
        $dataRows | ForEach-Object { Say ("   {0,-8} {1}" -f $_.Change, $_.Name) Red }
        Say "--- ROW DETAIL ---" Cyan
        $detail | ForEach-Object { Say "   $_" (Get-LineColor $_) }
        Say "--- END ROW DETAIL ---" Cyan
    } else { Say "CLEAN: no data drift." Green }
    if ($otherRows.Count -gt 0) { Say "  ($($otherRows.Count) non-data difference(s) ignored)" DarkGray }
    Say "  Report: $base.txt"
}
catch {
    $state.Result = 'ERROR'
    Say "ERROR: $($_.Exception.Message)" Red
}
finally {
    if ($worktree -and (Test-Path $worktree)) {
        & git -C $RepoPath worktree remove --force $worktree 2>&1 | Out-Null
    }
    Write-Host ("RESULT={0};TAG={1};COMMIT={2};SCHEMA={3};DATAROWS={4};ROWS={5}" -f $state.Result, $Tag, $state.Commit, $TargetSchema, $state.DataRows, $state.Rows)
}

switch ($state.Result) { 'CLEAN' { exit 0 } 'DRIFT' { exit 1 } default { exit 2 } }
