<#
.SYNOPSIS
    Static data drift detection using Flyway Enterprise

.DESCRIPTION
    Detects static data drift by comparing a git tag's schema model against
    a target Oracle database. Uses Flyway's native data comparison feature.

    Exit codes:
    - 0 = No drift detected
    - 1 = Drift detected
    - 2 = Error occurred

.PARAMETER Tag
    Git tag to compare against (e.g., v1.0.0)

.PARAMETER TargetUrl
    JDBC connection string to target Oracle database
    Example: jdbc:oracle:thin:@//localhost:1521/DEV1

.PARAMETER Schema
    Schema name in target database to compare
    Default: DEMO_INSURANCE

.PARAMETER RepoPath
    Path to git repository containing Flyway project
    Default: Current directory

.PARAMETER ProjectSubfolder
    Subfolder within repo containing flyway.toml
    Default: flyway

.PARAMETER ReportFolder
    Folder to save drift reports
    Default: ./drift-reports

.NOTES
    Requires:
    - Flyway Enterprise (with data comparison support)
    - Git installed and in PATH
    - DRIFT_TARGET_USER and DRIFT_TARGET_PASSWORD environment variables set

.EXAMPLE
    $env:DRIFT_TARGET_USER = 'schema_user'
    $env:DRIFT_TARGET_PASSWORD = 'password'

    .\Test-StaticDataDrift.ps1 `
      -Tag 'v1.0.0' `
      -TargetUrl 'jdbc:oracle:thin:@//localhost:1521/DEV1' `
      -Schema 'DEMO_INSURANCE' `
      -RepoPath 'C:\repos\flyway-project'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $TargetUrl,
    [string] $Schema = 'DEMO_INSURANCE',
    [string] $RepoPath = '.',
    [string] $ProjectSubfolder = 'flyway',
    [string] $ReportFolder = (Join-Path (Get-Location) 'drift-reports')
)

$ErrorActionPreference = 'Stop'
$worktree = $null

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-Result($msg, $isError) {
    $color = if ($isError) { 'Red' } else { 'Green' }
    Write-Host $msg -ForegroundColor $color
}

function Invoke-Native {
    param([string] $Exe, [string[]] $Arguments, [string] $WorkingDirectory)
    if ($WorkingDirectory) { Push-Location $WorkingDirectory }
    try {
        $out = & $Exe @Arguments 2>&1
        $code = $LASTEXITCODE
    }
    finally { if ($WorkingDirectory) { Pop-Location } }
    if ($code -ne 0) {
        throw "'$Exe $($Arguments -join ' ')' failed with exit code $code.`n$($out -join "`n")"
    }
    return $out
}

try {
    # Quick checks (silent)
    if (-not (Get-Command 'flyway' -ErrorAction SilentlyContinue)) {
        throw "flyway not found on PATH"
    }
    if (-not (Get-Command 'git' -ErrorAction SilentlyContinue)) {
        throw "git not found on PATH"
    }
    if (-not (Test-Path (Join-Path $RepoPath '.git'))) {
        throw "'$RepoPath' is not a git repository"
    }
    if (-not $env:DRIFT_TARGET_USER -or -not $env:DRIFT_TARGET_PASSWORD) {
        throw 'Set DRIFT_TARGET_USER and DRIFT_TARGET_PASSWORD environment variables first'
    }

    # ================================================================ Check out the tag
    Write-Step "Fetching tags and checking out '$Tag'"
    Invoke-Native -Exe 'git' -Arguments @('fetch', '--tags', '--prune', 'origin') -WorkingDirectory $RepoPath | Out-Null

    $tagCheck = & git -C $RepoPath rev-parse --verify --quiet "refs/tags/$Tag"
    if (-not $tagCheck) { throw "Tag '$Tag' does not exist in the repository." }

    $worktree = Join-Path ([IO.Path]::GetTempPath()) ("drift-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    Invoke-Native -Exe 'git' -Arguments @('worktree', 'add', '--detach', $worktree, "refs/tags/$Tag") -WorkingDirectory $RepoPath | Out-Null

    $projectPath = Join-Path $worktree $ProjectSubfolder
    if (-not (Test-Path (Join-Path $projectPath 'flyway.toml'))) {
        throw "No flyway.toml found in '$projectPath'. Does tag '$Tag' contain the Flyway project?"
    }

    # ================================================================ Run flyway diff
    New-Item -ItemType Directory -Force -Path $ReportFolder | Out-Null
    $stamp    = Get-Date -Format 'yyyyMMdd-HHmmss'
    $artifact = Join-Path $ReportFolder "drift-$Tag-$stamp.artifact"
    $report   = Join-Path $ReportFolder "drift-$Tag-$stamp.txt"

    Write-Step 'Running flyway diff (data comparison enabled)'

    $envArgs = @(
        "-environments.target.url=$TargetUrl",
        "-environments.target.user=$($env:DRIFT_TARGET_USER)",
        "-environments.target.password=$($env:DRIFT_TARGET_PASSWORD)",
        "-environments.target.schemas=$Schema"
    )

    $diffArgs = $envArgs + @(
        'diff',
        '-diff.source=schemaModel',
        '-diff.target=target',
        '-redgateCompare.oracle.data.options.comparison.checkTablesForData=true',
        "-diff.artifactFilename=$artifact"
    )

    Invoke-Native -Exe 'flyway' -Arguments $diffArgs -WorkingDirectory $projectPath | Out-Null

    # ================================================================ Generate report
    Write-Step 'Generating report'

    $textArgs = @('diffText', "-diffText.artifactFilename=$artifact")
    $diffText = (Invoke-Native -Exe 'flyway' -Arguments $textArgs -WorkingDirectory $projectPath) -join "`n"
    Set-Content -Path $report -Value $diffText

    # ================================================================ Determine result
    Write-Host ""
    Write-Host "Report saved to: $report"
    Write-Host ""

    # Check if there's any drift
    # Look for lines that start with - or + (unified diff format)
    # Must have actual content (not just the diff header lines)
    $hasDrift = $false

    foreach ($line in $diffText -split "`n") {
        # Match lines that start with - or + but skip the diff headers (---, +++)
        if ($line -match '^-' -and $line -notmatch '^---' -and $line.Length -gt 3) {
            $hasDrift = $true
            break
        }
        if ($line -match '^\+' -and $line -notmatch '^\+\+\+' -and $line.Length -gt 3) {
            $hasDrift = $true
            break
        }
    }

    if ($hasDrift) {
        Write-Result "DRIFT DETECTED against tag '$Tag'" $true
        Write-Host ""
        Write-Host $diffText
        Write-Host ""
        exit 1
    }
    else {
        Write-Result "No drift. Target matches tag '$Tag'." $false
        exit 0
    }
}
catch {
    Write-Result "ERROR: $($_.Exception.Message)" $true
    exit 2
}
finally {
    if ($worktree -and (Test-Path $worktree)) {
        & git -C $RepoPath worktree remove --force $worktree 2>$null
    }
}
