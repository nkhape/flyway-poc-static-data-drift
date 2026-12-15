#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Test-DriftDetection.ps1

.DESCRIPTION
    Detects static data drift in an Oracle target schema by comparing it against
    the corresponding git version.

    The script automatically detects the git version from the target schema name:
    - TARGET_V3_9_0 → compares against git tag v3.9.0
    - TARGET_V4_0_0 → compares against git tag v4.0.0
    - TARGET_V4_1_0 → compares against git tag v4.1.0

.PARAMETER Schema
    Target schema name in Oracle (required, must match pattern TARGET_V*_*_*)
    Example: TARGET_V4_0_0

.PARAMETER DatabaseConnectString
    Oracle JDBC connection string (default: //localhost:1521/DEV1)

.PARAMETER Password
    Password for target schema (default: ChangeMe_Demo_123)

.PARAMETER RepoPath
    Path to Flyway project root (default: current directory)

.OUTPUTS
    Exit Codes:
      0 = No drift detected (target matches schema model)
      1 = Drift detected (differences found)
      2 = Error (script failed)

.EXAMPLE
    .\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0
    # Automatically compares against git tag v4.0.0

.EXAMPLE
    .\Test-DriftDetection.ps1 -Schema TARGET_V3_9_0 -RepoPath "C:\repos\flyway-project"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [string]$Schema,

    [string]$DatabaseConnectString = "//localhost:1521/DEV1",
    [string]$Password = "ChangeMe_Demo_123",
    [string]$RepoPath = (Get-Location).Path
)

$ErrorActionPreference = "Continue"

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================

function Write-Header {
    param([string]$Message)
    Write-Host ""
    Write-Host ("=" * 90) -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host ("=" * 90) -ForegroundColor Cyan
}

function Write-Success {
    param([string]$Message)
    Write-Host "  [OK] $Message" -ForegroundColor Green
}

function Write-Error-Custom {
    param([string]$Message)
    Write-Host "  [ERROR] $Message" -ForegroundColor Red
}

function Write-Info {
    param([string]$Message)
    Write-Host "  $Message" -ForegroundColor White
}

function Write-Drift {
    param([string]$Message)
    Write-Host "  [DRIFT] $Message" -ForegroundColor Yellow
}

# ============================================================================
# VERSION DETECTION FROM SCHEMA NAME
# ============================================================================

function Get-VersionFromSchema {
    param([string]$SchemaName)

    # Pattern: TARGET_V3_9_0 or TARGET_V4_0_0 or TARGET_V4_1_0
    if ($SchemaName -match "TARGET_V(\d+)_(\d+)_(\d+)") {
        $major = $matches[1]
        $minor = $matches[2]
        $patch = $matches[3]
        return "v$major.$minor.$patch"
    }
    else {
        return $null
    }
}

# ============================================================================
# MAIN
# ============================================================================

Write-Header "STATIC DATA DRIFT DETECTION"

# Detect version from schema name
$version = Get-VersionFromSchema -SchemaName $Schema

if (-not $version) {
    Write-Error-Custom "Invalid schema name: $Schema"
    Write-Info "Schema name must match pattern: TARGET_V*_*_* (e.g., TARGET_V4_0_0)"
    exit 2
}

Write-Info "Schema:  $Schema"
Write-Info "Version: $version"
Write-Info "Target:  $DatabaseConnectString"
Write-Info ""

# Verify repository path exists
$flywayPath = Join-Path $RepoPath "flyway"
if (-not (Test-Path $flywayPath)) {
    Write-Error-Custom "Flyway project not found at: $flywayPath"
    exit 2
}

# Create temporary worktree for git checkout
$tempDir = [System.IO.Path]::GetTempPath()
$worktreePath = Join-Path $tempDir "flyway-drift-$version"

try {
    # Clean up any existing worktree
    if (Test-Path $worktreePath) {
        Write-Info "Cleaning up previous test directory..."
        Remove-Item -Recurse -Force $worktreePath -ErrorAction SilentlyContinue | Out-Null
    }

    Write-Info "Checking out git tag: $version..."
    Push-Location $flywayPath

    # Create worktree at git tag
    $gitOutput = git worktree add $worktreePath $version 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Error-Custom "Failed to create git worktree for tag $version"
        Write-Error-Custom $gitOutput
        Pop-Location
        exit 2
    }

    Write-Success "Git tag $version checked out successfully"
    Pop-Location

    # Set environment variables for Flyway
    Write-Info ""
    Write-Info "Running drift detection..."

    # Oracle user is lowercase, but schema name is uppercase
    $oracleUser = $Schema.ToLower()

    $env:FLYWAY_DATASOURCE_URL = "jdbc:oracle:thin:@$DatabaseConnectString"
    $env:FLYWAY_DATASOURCE_USER = $oracleUser
    $env:FLYWAY_DATASOURCE_PASSWORD = $Password
    $env:FLYWAY_REDGATECOMPARE_SCHEMANAMES = $Schema

    # Create reports directory
    $reportsPath = Join-Path $RepoPath "drift-reports"
    if (-not (Test-Path $reportsPath)) {
        New-Item -ItemType Directory -Path $reportsPath | Out-Null
    }

    # Generate report filenames with timestamp
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $reportFileName = "drift-${Schema}-${timestamp}"
    $artifactFile = Join-Path $reportsPath "${reportFileName}.artifact"
    $reportTextFile = Join-Path $reportsPath "${reportFileName}.txt"
    $reportDiffFile = Join-Path $reportsPath "${reportFileName}.diff"

    # Run flyway diff in the worktree
    Push-Location $worktreePath

    # Run flyway diff and capture both output and exit code
    # Note: Flyway diff needs explicit source and target:
    #   - -diff.source=schemaModel: compare against the schema model
    #   - -diff.target=development: compare against the development environment
    #   - Environment variables override the development environment's connection details
    $diffOutput = & flyway diff `
        "-diff.source=schemaModel" `
        "-diff.target=development" `
        "-diff.artifactFilename=$artifactFile" 2>&1

    $exitCode = $LASTEXITCODE
    Pop-Location

    # Process results
    Write-Host ""
    if ($exitCode -eq 0) {
        Write-Success "No drift detected"
        Write-Info "Schema $Schema matches schema model for version $version perfectly"

        # Save report
        @"
Drift Detection Report
======================
Schema:         $Schema
Version:        $version
Comparison:     Git schema model vs Oracle database
Result:         CLEAN (No drift detected)
Timestamp:      $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')

The target schema $Schema matches the schema model for version $version.
All reference data is consistent with version control.
"@ | Out-File -FilePath $reportTextFile -Encoding UTF8

        Write-Info "Report saved: $reportTextFile"
        exit 0
    }
    elseif ($exitCode -eq 1) {
        Write-Drift "Drift detected!"
        Write-Info "Schema $Schema differs from schema model for version $version"

        # Save report
        @"
Drift Detection Report
======================
Schema:         $Schema
Version:        $version
Comparison:     Git schema model vs Oracle database
Result:         DRIFT DETECTED
Timestamp:      $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')

The target schema $Schema contains data differences from the schema model for version $version.
Review the diff output below for details.

--- Flyway Diff Output ---
$($diffOutput -join "`n")
"@ | Out-File -FilePath $reportTextFile -Encoding UTF8

        Write-Info "Report saved: $reportTextFile"

        # Also save raw diff output
        $diffOutput | Out-File -FilePath $reportDiffFile -Encoding UTF8
        Write-Info "Raw diff saved: $reportDiffFile"

        exit 1
    }
    else {
        Write-Error-Custom "Error running drift detection (Exit Code: $exitCode)"

        # Save error report
        @"
Drift Detection Error Report
=============================
Schema:         $Schema
Version:        $version
Comparison:     Git schema model vs Oracle database
Result:         ERROR
Timestamp:      $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')

An error occurred while running drift detection.

--- Error Output ---
$($diffOutput -join "`n")
"@ | Out-File -FilePath $reportTextFile -Encoding UTF8

        Write-Info "Error report saved: $reportTextFile"

        exit 2
    }
}
catch {
    Write-Error-Custom "Exception: $_"
    exit 2
}
finally {
    # Clean up worktree
    if (Test-Path $worktreePath) {
        try {
            Push-Location $flywayPath
            git worktree remove $worktreePath --force 2>&1 | Out-Null
            Pop-Location
        }
        catch {
            Write-Info "Warning: Could not clean up worktree at $worktreePath"
        }
    }
}
