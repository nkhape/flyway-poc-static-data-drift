<#
.SYNOPSIS
    EXPERIMENT: finds out how to get ROW-LEVEL detail (which rows differ) out of Flyway.

.DESCRIPTION
    For each planted drift (extra row, missing row, changed value) it runs, in a temporary
    worktree of the tag:
        1. flyway diff      (with a known artifact file)
        2. flyway diffText  (text output)
        3. flyway diffText  (-outputType=json)
        4. flyway generate  (writes the SQL that would make the database match git,
                             into the results folder only, NOT into the project)
    Every step is saved with its exit code, so we can see what works. Nothing is changed in
    the database or in the project. A step failing is normal and is part of the finding.

    Output: results\rowdetail-<timestamp>\...   and   EXPLORATION-SUMMARY.md
#>
[CmdletBinding()]
param(
    [string] $RepoPath      = (Get-Location).Path,
    [string] $TagPrefix     = 'poc-',
    [string] $ConnectString = '//localhost:1521/DEV1',
    [string] $ModelSchema   = 'DEMO_INSURANCE'
)
$ErrorActionPreference = 'Continue'
function Say($m, $c = 'White') { Write-Host $m -ForegroundColor $c }

$flyway = $null
if ($env:DRIFT_FLYWAY_EXE -and (Test-Path $env:DRIFT_FLYWAY_EXE)) { $flyway = $env:DRIFT_FLYWAY_EXE }
elseif (Get-Command flyway -ErrorAction SilentlyContinue) { $flyway = (Get-Command flyway).Source }
elseif (Test-Path 'C:\Program Files\Red Gate\Flyway Desktop\flyway\flyway.cmd') { $flyway = 'C:\Program Files\Red Gate\Flyway Desktop\flyway\flyway.cmd' }
if (-not $flyway) { Say "Flyway not found." Red; exit 2 }
$pw = if ($env:DRIFT_TARGET_PASSWORD) { $env:DRIFT_TARGET_PASSWORD } else { 'ChangeMe_Demo_123' }

$scenarios = @(
    @{ Rel='v3.9.0'; Schema='TARGET_V3_9_0'; Note='extra row XX in the database' },
    @{ Rel='v4.0.0'; Schema='TARGET_V4_0_0'; Note='row ENVIRONMENT_BANNER missing in the database' },
    @{ Rel='v4.1.0'; Schema='TARGET_V4_1_0'; Note='value changed: HOME_BLDG premium 360 instead of 350' }
)

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out   = Join-Path $RepoPath "results\rowdetail-$stamp"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$summary = @("# Row-level detail exploration", "", "Run: $stamp", "", "| Scenario | Step | Exit code | Output file | Output size (bytes) |", "|---|---|---|---|---|")

function Run-Step($name, $file, [string[]]$stepArgs, $workDir, $sc) {
    Push-Location $workDir
    try { $o = & $flyway @stepArgs 2>&1 | ForEach-Object { "$_" }; $code = $LASTEXITCODE } finally { Pop-Location }
    Set-Content -Path $file -Value $o -Encoding UTF8
    $size = (Get-Item $file).Length
    $script:summary += "| $($sc.Schema) | $name | $code | $(Split-Path $file -Leaf) | $size |"
    Say ("   {0,-22} exit {1}  ({2} bytes)" -f $name, $code, $size) $(if ($code -eq 0) { 'Green' } else { 'Yellow' })
    return $code
}

foreach ($sc in $scenarios) {
    $tag = "$TagPrefix$($sc.Rel)"
    Say "`n#### $tag vs $($sc.Schema): $($sc.Note)" Cyan
    $dir = Join-Path $out $sc.Schema
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $gen = Join-Path $dir 'generated'
    New-Item -ItemType Directory -Force -Path $gen | Out-Null
    $artifact = Join-Path $dir 'diff.artifact'

    & git -C $RepoPath worktree prune 2>&1 | Out-Null
    $wt = Join-Path ([IO.Path]::GetTempPath()) ("rowdetail-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    & git -C $RepoPath worktree add --detach $wt "refs/tags/$tag" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Say "   could not check out tag $tag" Red; $summary += "| $($sc.Schema) | checkout | FAILED | | |"; continue }

    try {
        $cfg = '-configFiles=flyway/flyway.toml'
        $envArgs = @("-environments.drifttarget.url=jdbc:oracle:thin:@$ConnectString",
                     "-environments.drifttarget.user=$($sc.Schema)", "-environments.drifttarget.password=$pw",
                     "-environments.drifttarget.schemas=$($sc.Schema)")
        $d = Run-Step 'diff' (Join-Path $dir '01-diff.txt') (@('diff', $cfg) + $envArgs + @('-diff.source=schemaModel','-diff.target=drifttarget',"-schemaModelSchemas=$ModelSchema","-diff.artifactFilename=$artifact")) $wt $sc
        if (-not (Test-Path $artifact)) { Say "   (no artifact at the requested path, later steps may fail)" Yellow }

        [void](Run-Step 'diffText (text)'  (Join-Path $dir '02-diffText.txt')  @('diffText', $cfg, "-diffText.artifactFilename=$artifact") $wt $sc)
        [void](Run-Step 'diffText (json)'  (Join-Path $dir '03-diffText.json') @('diffText', $cfg, "-diffText.artifactFilename=$artifact",'-outputType=json') $wt $sc)
        [void](Run-Step 'generate (sql)'   (Join-Path $dir '04-generate.txt')  @('generate', $cfg, "-generate.artifactFilename=$artifact",'-generate.types=versioned','-generate.version=999','-generate.description=drift_detail',"-generate.location=$gen",'-generate.force=true') $wt $sc)
        $files = Get-ChildItem $gen -File -ErrorAction SilentlyContinue
        $summary += "| $($sc.Schema) | generated files | $($files.Count) | $(($files.Name) -join ', ') | |"
        Say "   generated files: $($files.Count)"
    }
    finally { & git -C $RepoPath worktree remove --force $wt 2>&1 | Out-Null }
}

Set-Content -Path (Join-Path $out 'EXPLORATION-SUMMARY.md') -Value $summary -Encoding UTF8
Say "`nSaved to: $out" Green
Say "To share (only when told to):  git add results; git commit -m 'Add row detail exploration $stamp'; git push origin poc/real-history"
exit 0
