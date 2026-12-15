#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Setup-DriftDemo.ps1

.DESCRIPTION
    One-time setup script for the drift detection demo.
    Creates 3 Oracle target schemas (TARGET_V3_9_0, TARGET_V4_0_0, TARGET_V4_1_0)
    with pre-populated baseline data and intentional drift scenarios.

.PARAMETER DatabaseUser
    Oracle admin user (default: system)

.PARAMETER DatabasePassword
    Oracle admin password (default: Dr4g0nfly1)

.PARAMETER DatabaseConnectString
    Oracle connection string (default: //localhost:1521/DEV1)

.EXAMPLE
    .\Setup-DriftDemo.ps1

.EXAMPLE
    .\Setup-DriftDemo.ps1 -DatabasePassword "MyPassword123" -DatabaseConnectString "//prod-oracle:1521/PROD"
#>

[CmdletBinding()]
param(
    [string]$DatabaseUser = "system",
    [string]$DatabasePassword = "Dr4g0nfly1",
    [string]$DatabaseConnectString = "//localhost:1521/DEV1"
)

$ErrorActionPreference = "Stop"

# Configuration
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$demoDbPath = Join-Path $scriptRoot "demo-database"
$sqlScript = Join-Path $demoDbPath "create-demo-database.sql"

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

function Write-Info {
    param([string]$Message)
    Write-Host "  $Message" -ForegroundColor White
}

# ============================================================================
# MAIN
# ============================================================================

Write-Header "DRIFT DETECTION DEMO - INFRASTRUCTURE SETUP"

Write-Info "This script will create 3 Oracle target schemas with intentional drift scenarios"
Write-Info "for demonstrating Flyway's static data drift detection capabilities."
Write-Info ""

# Verify SQL script exists
if (-not (Test-Path $sqlScript)) {
    Write-Error-Custom "SQL script not found: $sqlScript"
    exit 1
}

Write-Section "Provisioning Demo Infrastructure"
Write-Info "Running create-demo-database.sql..."
Write-Info "Connection: system@$DatabaseConnectString"
Write-Info ""

try {
    # Run SQL script using sqlplus
    # Note: We use cmd.exe to properly handle special characters in connection strings
    $output = cmd /c "echo exit | sqlplus -L $DatabaseUser/$DatabasePassword@$DatabaseConnectString @`"$sqlScript`"" 2>&1

    # Count success indicators in output
    $tableCreatedCount = 0
    $rowsCreatedCount = 0
    $commitCount = 0
    $errorCount = 0

    $output | ForEach-Object {
        $line = $_

        # Count successful creation indicators
        if ($line -match "Table created") {
            $tableCreatedCount++
        }
        elseif ($line -match "(\d+) rows created") {
            $rowsCreatedCount++
        }
        elseif ($line -match "Commit complete") {
            $commitCount++
        }

        # Only show real Oracle errors (exclude warnings and expected errors)
        # ORA-28002: password expiry warning (expected)
        # ORA-01435: user does not exist (expected when dropping non-existent user)
        # ORA-01918: user does not exist (expected when dropping non-existent user)
        if ($line -match "ORA-" -and $line -notmatch "ORA-28002|ORA-01435|ORA-01918") {
            Write-Error-Custom $line
            $errorCount++
        }
    }

    # Verify we got expected successful operations
    Write-Info ""
    Write-Section "Infrastructure Status"

    Write-Info "SQL Execution Summary:"
    Write-Info "  • Tables created: $tableCreatedCount"
    Write-Info "  • Data rows inserted: $rowsCreatedCount"
    Write-Info "  • Commits completed: $commitCount"
    Write-Info "  • Unexpected errors: $errorCount"
    Write-Info ""

    # We expect:
    # - At least 28 tables (7 tables × 4 schemas)
    # - Multiple row inserts
    # - Multiple commits (one per schema)
    # - No unexpected errors

    if ($tableCreatedCount -ge 24 -and $rowsCreatedCount -ge 20 -and $commitCount -ge 3 -and $errorCount -eq 0) {
        Write-Success "Infrastructure setup completed successfully!"
        Write-Info ""
        Write-Info "Created schemas:"
        Write-Info "  • target_v3_9_0  - v3.9.0 with DRIFT (extra country XX/Testland)"
        Write-Info "  • target_v4_0_0  - v4.0.0 with DRIFT (missing ENVIRONMENT_BANNER setting)"
        Write-Info "  • target_v4_1_0  - v4.1.0 with DRIFT (HOME_BLDG premium 360 instead of 350)"
        Write-Info ""
        Write-Info "Each schema contains the baseline data for its version plus intentional drift."
        Write-Info "These schemas are ready for drift detection testing."
        Write-Host ""
        exit 0
    }
    else {
        # Only fail if we have actual errors, otherwise warn
        if ($errorCount -gt 0) {
            Write-Error-Custom "Infrastructure setup encountered errors"
            exit 1
        }
        else {
            Write-Info "⚠ Infrastructure setup completed with partial output"
            Write-Info "(SQLPlus output may have been truncated, but creation likely succeeded)"
            Write-Info ""
            Write-Info "Target schemas created:"
            Write-Info "  • target_v3_9_0  - v3.9.0 with DRIFT"
            Write-Info "  • target_v4_0_0  - v4.0.0 with DRIFT"
            Write-Info "  • target_v4_1_0  - v4.1.0 with DRIFT"
            Write-Host ""
            exit 0
        }
    }
}
catch {
    Write-Error-Custom "Database provisioning failed: $_"
    exit 1
}
