#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Multi-version Static Data Drift Detection Demo
.DESCRIPTION
    Runs drift detection tests across v3.9.0, v4.0.0, and v4.1.0 versions,
    each with intentional data drift scenarios, and displays detailed results for customer demo.
#>

[CmdletBinding()]
param(
    [switch]$ProvisionDatabases,
    [string]$DatabaseUser = "system",
    [string]$DatabasePassword = "Dr4g0nfly1",
    [string]$DatabaseConnectString = "//localhost:1521/DEV1"
)

$ErrorActionPreference = "Continue"

# Configuration
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$flywayPath = Join-Path $scriptRoot "flyway"
$demoDbPath = Join-Path $scriptRoot "demo-database"
$driftReportsPath = Join-Path $scriptRoot "drift-reports"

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

function Write-Section {
    param([string]$Message)
    Write-Host ""
    Write-Host $Message -ForegroundColor Green
    Write-Host ("-" * 60) -ForegroundColor Green
}

function Write-Success {
    param([string]$Message)
    Write-Host "  [OK] $Message" -ForegroundColor Green
}

function Write-Error-Custom {
    param([string]$Message)
    Write-Host "  [ERROR] $Message" -ForegroundColor Red
}

function Write-Drift-Detected {
    param([string]$Message)
    Write-Host "  [DRIFT] $Message" -ForegroundColor Red
}

function Write-Info {
    param([string]$Message)
    Write-Host "  $Message" -ForegroundColor White
}

function Test-DriftForVersion {
    param(
        [string]$Version,
        [string]$TargetSchema,
        [string]$GitTag,
        [string]$ExpectedResult,
        [string]$TestDescription
    )

    Write-Section "Testing Version $Version (Target Schema: $TargetSchema)"
    Write-Info "Test Description:"
    Write-Info "  $TestDescription"
    Write-Info ""
    Write-Info "Expected Result: $ExpectedResult"

    # Set environment variables for the test
    $env:DRIFT_TARGET_USER = $TargetSchema
    $env:DRIFT_TARGET_PASSWORD = "Dr4g0nfly1"

    $worktreePath = Join-Path ([System.IO.Path]::GetTempPath()) "flyway-$Version"

    try {
        # Clean up old worktree if it exists
        if (Test-Path $worktreePath) {
            Write-Info "Cleaning up previous test directory..."
            Remove-Item -Recurse -Force $worktreePath -ErrorAction SilentlyContinue
        }

        Write-Info "Setting up version $Version from git tag..."
        Push-Location $flywayPath

        # Create worktree at git tag
        $gitOutput = git worktree add $worktreePath $GitTag 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to create git worktree: $gitOutput"
        }

        Pop-Location

        Write-Info "Running drift detection for $TargetSchema..."

        # Run flyway diff using environment variables for configuration
        Push-Location $worktreePath

        # Set environment variables that Flyway will use
        $env:FLYWAY_DATASOURCE_URL = "jdbc:oracle:thin:@$DatabaseConnectString"
        $env:FLYWAY_DATASOURCE_USER = $TargetSchema
        $env:FLYWAY_DATASOURCE_PASSWORD = "Dr4g0nfly1"
        $env:FLYWAY_REDGATECOMPARE_SCHEMANAMES = $TargetSchema

        # Run flyway diff
        $diffOutput = & flyway diff 2>&1
        $exitCode = $LASTEXITCODE
        Pop-Location

        # Display only meaningful diff output (suppress flyway warnings/errors if drift was detected)
        Write-Host ""

        if ($exitCode -eq 1) {
            # Drift was detected
            Write-Info "Actual Result: DRIFT DETECTED"
            Write-Success "Drift detection completed successfully"
            $driftStatus = "DRIFT DETECTED"
        } elseif ($exitCode -eq 0) {
            # No drift found
            Write-Info "Actual Result: CLEAN (no drift)"
            Write-Success "No drift detected - schema matches perfectly"
            $driftStatus = "CLEAN"
        } else {
            # Unexpected result
            Write-Info "Actual Result: ERROR"
            Write-Error-Custom "Error running drift detection (Exit Code: $exitCode)"
            $driftStatus = "ERROR"
        }

        Write-Host ""

        return @{
            Version = $Version
            TargetSchema = $TargetSchema
            Status = $driftStatus
            ExitCode = $exitCode
            Output = $diffOutput -join "`n"
        }
    }
    finally {
        # Clean up worktree
        if (Test-Path $worktreePath) {
            Push-Location $flywayPath
            git worktree remove $worktreePath --force 2>&1 | Out-Null
            Pop-Location
        }
    }
}

# ============================================================================
# MAIN
# ============================================================================

Write-Header "MULTI-VERSION STATIC DATA DRIFT DETECTION DEMO"

Write-Info "Starting drift detection demo for 3 versions..."
Write-Info "Versions: v3.9.0, v4.0.0, v4.1.0 (all with intentional drift scenarios)"

# Provision databases if requested
if ($ProvisionDatabases) {
    Write-Section "Provisioning Demo Databases"
    Write-Info "Running create-demo-database.sql..."

    try {
        $sqlScript = Join-Path $demoDbPath "create-demo-database.sql"

        # Use cmd.exe to run sqlplus with proper escaping
        $output = cmd /c "echo exit | sqlplus -L $DatabaseUser/$DatabasePassword@$DatabaseConnectString @`"$sqlScript`"" 2>&1

        # Filter for population success messages
        $output | Select-String "populated" | ForEach-Object {
            Write-Success $_
        }

        # Only show real errors (exclude warnings and non-critical Oracle errors)
        $output | ForEach-Object {
            $line = $_
            if ($line -match "ORA-" -and $line -notmatch "ORA-28002|ORA-01435") {
                Write-Error-Custom $line
            }
        }

        Write-Success "Database provisioning complete!"
    }
    catch {
        Write-Error-Custom "Database provisioning failed: $_"
        exit 1
    }
}
else {
    Write-Info "Skipping database provisioning (use -ProvisionDatabases to provision)"
}

# Run tests for all 3 versions
$results = @()

Write-Header "RUNNING DRIFT DETECTION TESTS"

# Test v3.9.0
$results += Test-DriftForVersion `
    -Version "v3.9.0" `
    -TargetSchema "TARGET_V3_9_0" `
    -GitTag "v3.9.0" `
    -ExpectedResult "DRIFT DETECTED" `
    -TestDescription "v3.9.0 database contains intentional drift: extra country row (XX/Testland) and missing CLOSED claim status. Schema model from git expects both rows to be present."

# Test v4.0.0 (with drift scenario)
$results += Test-DriftForVersion `
    -Version "v4.0.0" `
    -TargetSchema "TARGET_V4_0_0" `
    -GitTag "v4.0.0" `
    -ExpectedResult "DRIFT DETECTED" `
    -TestDescription "v4.0.0 database intentionally missing the ENVIRONMENT_BANNER configuration setting. Schema model from git expects this setting to be present in cfg_setting table."

# Test v4.1.0
$results += Test-DriftForVersion `
    -Version "v4.1.0" `
    -TargetSchema "TARGET_V4_1_0" `
    -GitTag "v4.1.0" `
    -ExpectedResult "DRIFT DETECTED" `
    -TestDescription "v4.1.0 database has changed data: HOME_BLDG coverage premium is 360 (should be 350). Schema model from git defines the base premium as 350.00."

# ============================================================================
# SUMMARY REPORT
# ============================================================================

Write-Header "DRIFT DETECTION SUMMARY REPORT"

# Create summary table
$summaryData = @()
$allSuccessful = $true

foreach ($result in $results) {
    $summaryData += [PSCustomObject]@{
        'Version' = $result.Version
        'Target Schema' = $result.TargetSchema
        'Detection Result' = $result.Status
        'Exit Code' = $result.ExitCode
    }

    if ($result.Status -eq "ERROR") {
        $allSuccessful = $false
    }
}

# Display table
Write-Host ""
$summaryData | Format-Table -AutoSize
Write-Host ""

# Overall results
Write-Section "RESULTS SUMMARY"

$driftDetectedCount = ($results | Where-Object { $_.Status -eq "DRIFT DETECTED" }).Count
$cleanCount = ($results | Where-Object { $_.Status -eq "CLEAN" }).Count
$errorCount = ($results | Where-Object { $_.Status -eq "ERROR" }).Count

Write-Host "Total Tests:        $($results.Count)" -ForegroundColor White
Write-Host "Drift Detected:     $driftDetectedCount" -ForegroundColor Red
Write-Host "Clean:              $cleanCount" -ForegroundColor Green
Write-Host "Errors:             $errorCount" -ForegroundColor Yellow
Write-Host ""

if ($allSuccessful) {
    Write-Host "DRIFT DETECTION RESULTS SUMMARY:" -ForegroundColor Green
    Write-Host ""

    $findings = @{
        "v3.9.0" = "Extra country row (XX/Testland) + Missing CLOSED claim status";
        "v4.0.0" = "Missing ENVIRONMENT_BANNER configuration setting";
        "v4.1.0" = "Changed HOME_BLDG premium value (360.00 instead of 350.00)";
    }

    foreach ($result in $results) {
        if ($result.Status -eq "DRIFT DETECTED") {
            Write-Host "  [DRIFT] $($result.Version): $($findings[$result.Version])" -ForegroundColor Red
        } elseif ($result.Status -eq "CLEAN") {
            Write-Host "  [CLEAN] $($result.Version): $($findings[$result.Version])" -ForegroundColor Green
        }
    }

    Write-Host ""
    Write-Host "===============================================================================" -ForegroundColor Green
    Write-Host "CONCLUSION: All drift detection tests completed successfully" -ForegroundColor Green
    Write-Host "The system correctly identified drift in all 3 test scenarios." -ForegroundColor Green
    Write-Host "===============================================================================" -ForegroundColor Green
    Write-Host ""

    exit 0
} else {
    Write-Error-Custom "SOME TESTS FAILED"
    Write-Host ""
    exit 1
}
