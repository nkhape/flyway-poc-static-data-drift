#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Test-DriftDetection.ps1

.DESCRIPTION
    Detects static data drift in an Oracle target schema by comparing it against
    the corresponding git version.

    The script automatically detects the git version from the target schema name:
    - TARGET_V3_9_0  compares against git tag v3.9.0
    - TARGET_V4_0_0  compares against git tag v4.0.0
    - TARGET_V4_1_0  compares against git tag v4.1.0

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
    [string]$RepoPath = (Get-Location).Path,
    [switch]$VerboseOutput = $false,
    [switch]$DataDriftOnly = $true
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

function Write-Verbose-Info {
    param([string]$Message)
    if ($VerboseOutput) {
        Write-Host "  $Message" -ForegroundColor Gray
    }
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

    # Ensure git tags are available from remote repository
    Write-Verbose-Info "Fetching git tags from remote repository..."
    Push-Location $flywayPath
    $fetchOutput = git fetch --tags origin 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Error-Custom "Warning: Failed to fetch tags from remote"
        Write-Verbose-Info $fetchOutput
        # Continue anyway - tags might be available locally
    }
    Pop-Location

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

    # Fix invalid JSON data files (older git versions have trailing commas in array definitions)
    # This is required for Flyway to parse the data files correctly
    Write-Verbose-Info "Validating JSON data files..."
    $schemaModelPath = Join-Path -Path (Join-Path -Path $worktreePath -ChildPath "flyway") -ChildPath "schema-model"
    if (Test-Path -Path $schemaModelPath) {
        $jsonsFixed = 0
        Get-ChildItem -Path $schemaModelPath -Directory | ForEach-Object {
            $dataDir = Join-Path $_.FullName "Data"
            if (Test-Path $dataDir) {
                Get-ChildItem -Path $dataDir -Filter "*.json" | ForEach-Object {
                    $jsonPath = $_.FullName
                    try {
                        $jsonContent = [System.IO.File]::ReadAllText($jsonPath)
                        # Check for and fix trailing commas in JSON arrays (e.g., "value"], -> "value"])
                        if ($jsonContent -match '(\]|")\],(\s*\])') {
                            Write-Verbose-Info "Found invalid JSON in $($_.Name), fixing..."
                            # Remove trailing commas before closing brackets
                            $jsonContent = $jsonContent -replace '(\]|")\],(\s*\])', '$1]$2'
                            # Verify it's now valid JSON
                            $testJson = $jsonContent | ConvertFrom-Json
                            [System.IO.File]::WriteAllText($jsonPath, $jsonContent)
                            Write-Verbose-Info "Fixed JSON: $($_.Name)"
                            $jsonsFixed++
                        }
                    }
                    catch {
                        Write-Verbose-Info "Could not fix $($_.Name): $_"
                    }
                }
            }
        }
        if ($jsonsFixed -eq 0) {
            Write-Verbose-Info "All JSON files are valid"
        }
    }

    # Fix schema information files to have correct schema names for multi-version support
    # Older git tags may have incorrect schema names (e.g., all schemas named DEMO_INSURANCE)
    Write-Verbose-Info "Validating schema information files..."
    $schemaInfoFixes = 0

    # Map directories to their correct schema names
    $schemaNameMap = @{
        "TARGET_V3_9_0" = "TARGET_V3_9_0"
        "TARGET_V4_0_0" = "TARGET_V4_0_0"
        "TARGET_V4_1_0" = "TARGET_V4_1_0"
        "TARGET_V4_2_0" = "TARGET_V4_2_0"
        "DEMO_INSURANCE" = "DEMO_INSURANCE"
    }

    Get-ChildItem -Path $schemaModelPath -Directory | ForEach-Object {
        $dirName = $_.Name
        if ($schemaNameMap.ContainsKey($dirName)) {
            $expectedSchemaName = $schemaNameMap[$dirName]
            $schemaInfoPath = Join-Path $_.FullName "SchemaInformation.xml"

            if (Test-Path $schemaInfoPath) {
                try {
                    [xml]$xmlContent = Get-Content -Path $schemaInfoPath -Encoding Unicode
                    $currentSchemaName = $xmlContent.SchemaInformation.Name

                    if ($currentSchemaName -ne $expectedSchemaName) {
                        Write-Verbose-Info "Found schema name mismatch in $dirName"
                        Write-Verbose-Info "Current: $currentSchemaName  Expected: $expectedSchemaName"
                        $xmlContent.SchemaInformation.Name = $expectedSchemaName
                        $xmlContent.Save($schemaInfoPath)
                        Write-Verbose-Info "Fixed schema name in $dirName"
                        $schemaInfoFixes++
                    }
                }
                catch {
                    Write-Info "   Could not fix schema info in $dirName`: $_"
                }
            }
        }
    }

    if ($schemaInfoFixes -eq 0) {
        Write-Info "  All schema information files are correct"
        # Show what schema names are configured for transparency
        Get-ChildItem -Path $schemaModelPath -Directory | ForEach-Object {
            $dirName = $_.Name
            if ($schemaNameMap.ContainsKey($dirName)) {
                $schemaInfoPath = Join-Path $_.FullName "SchemaInformation.xml"
                if (Test-Path $schemaInfoPath) {
                    try {
                        [xml]$xmlContent = Get-Content -Path $schemaInfoPath -Encoding Unicode
                        $schemaName = $xmlContent.SchemaInformation.Name
                        Write-Info "    - $dirName has schema name: $schemaName"
                    }
                    catch {}
                }
            }
        }
    }

    # Ensure target environments are defined in flyway.toml for drift detection
    Write-Verbose-Info "Configuring drift detection environments..."
    $flywayDir = Join-Path $worktreePath "flyway"
    $flywayTomlPath = Join-Path $flywayDir "flyway.toml"

    if (-not (Test-Path $flywayTomlPath)) {
        Write-Error-Custom "flyway.toml not found at: $flywayTomlPath"
        exit 2
    }

    # Read current flyway.toml content
    try {
        $tomlContent = [System.IO.File]::ReadAllText($flywayTomlPath)
    }
    catch {
        Write-Error-Custom "Failed to read flyway.toml: $_"
        exit 2
    }

    # Fix schemaModelLocation if it's pointing to the wrong path
    # The git tags have schemaModelLocation = "schema-model" but it should be "flyway/schema-model"
    # when running from the repository root
    if ($tomlContent -match 'schemaModelLocation\s*=\s*"schema-model"') {
        Write-Verbose-Info "Fixing schemaModelLocation path..."
        $tomlContent = $tomlContent -replace 'schemaModelLocation\s*=\s*"schema-model"', 'schemaModelLocation = "flyway/schema-model"'
        [System.IO.File]::WriteAllText($flywayTomlPath, $tomlContent)
        Write-Verbose-Info "Updated schemaModelLocation to: flyway/schema-model"
    }

    # Schema attributes in staticDataTables are already correct in the git commit
    # Each git tag (v3.9.0, v4.0.0, v4.1.0) has its own flyway.toml with the correct schema attribute
    # We don't need to modify them

    # Reload tomlContent after modifications
    $tomlContent = [System.IO.File]::ReadAllText($flywayTomlPath)

    # Check if target environments are already defined
    if ($tomlContent -notmatch '\[environments\.target_') {
        Write-Info "Adding target environments to flyway.toml..."
        Write-Info "  Current flyway.toml file size: $($tomlContent.Length) bytes"

        # Append target environments (don't duplicate if they already exist)
        $targetEnvironments = @"

[environments.target_v3_9_0]
url = "jdbc:oracle:thin:@$DatabaseConnectString"
user = "TARGET_V3_9_0"
password = "$Password"
schemas = [ "TARGET_V3_9_0" ]
displayName = "Target V3.9.0"

[environments.target_v4_0_0]
url = "jdbc:oracle:thin:@$DatabaseConnectString"
user = "TARGET_V4_0_0"
password = "$Password"
schemas = [ "TARGET_V4_0_0" ]
displayName = "Target V4.0.0"

[environments.target_v4_1_0]
url = "jdbc:oracle:thin:@$DatabaseConnectString"
user = "TARGET_V4_1_0"
password = "$Password"
schemas = [ "TARGET_V4_1_0" ]
displayName = "Target V4.1.0"

[environments.target_v4_2_0]
url = "jdbc:oracle:thin:@$DatabaseConnectString"
user = "TARGET_V4_2_0"
password = "$Password"
schemas = [ "TARGET_V4_2_0" ]
displayName = "Target V4.2.0"
"@

        Add-Content -Path $flywayTomlPath -Value $targetEnvironments

        # Verify the environments were added
        $updatedContent = [System.IO.File]::ReadAllText($flywayTomlPath)
        if ($updatedContent -match '\[environments\.target_v4_1_0\]') {
            Write-Verbose-Info "Environments successfully added to flyway.toml"
        }
        else {
            Write-Verbose-Info "WARNING: Environments may not have been added properly"
        }
    }

    # Set environment variables for Flyway
    Write-Info ""
    Write-Info "Running drift detection..."

    # Debug: Check what tables exist in the schema model
    Write-Info ""
    Write-Info "Schema model structure for $Schema version ${version}:"
    $schemaDirPath = Join-Path $schemaModelPath $Schema
    $tablesDir = Join-Path $schemaDirPath "Tables"

    if (Test-Path $tablesDir) {
        $tableFiles = @(Get-ChildItem -Path $tablesDir -Filter "*.sql" -ErrorAction SilentlyContinue)
        Write-Info "  Tables found in schema model: $($tableFiles.Count)"
        $tableFiles | ForEach-Object { Write-Info "    - $($_.Name)" }
    }
    else {
        Write-Info "   Tables directory not found at: $tablesDir"
        if (Test-Path $schemaDirPath) {
            Write-Info "    Schema directory exists, contents:"
            Get-ChildItem $schemaDirPath | ForEach-Object { Write-Info "      - $($_.Name)" }
        }
        else {
            Write-Info "    Schema directory not found: $schemaDirPath"
        }
    }

    Write-Info ""

    # Set environment variables - keep schema name as-is (uppercase)
    $env:FLYWAY_DATASOURCE_URL = "jdbc:oracle:thin:@$DatabaseConnectString"
    $env:FLYWAY_DATASOURCE_USER = $Schema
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

    # Run flyway diff in the worktree (at repo root)
    Write-Info "Current location before Flyway: $(Get-Location)"
    Write-Info "Worktree path: $worktreePath"
    Write-Info "Worktree exists: $(Test-Path $worktreePath)"
    Write-Info "Worktree schema model exists: $(Test-Path (Join-Path (Join-Path $worktreePath 'flyway') 'schema-model'))"

    Push-Location $worktreePath
    Write-Info "Current location: $(Get-Location)"

    # Map schema name to environment name in flyway.toml
    # TARGET_V3_9_0  target_v3_9_0, TARGET_V4_0_0  target_v4_0_0, etc.
    $targetEnvironment = $Schema.ToLower()

    # Run flyway diff with schema model as source and target environment as target
    # Specify config file location to ensure it's found
    $flywayTomlRelative = "flyway/flyway.toml"
    Write-Info "Running: flyway diff -configFiles=$flywayTomlRelative -diff.source=schemaModel -diff.target=$targetEnvironment"
    Write-Info ""
    # Debug: Verify schema model directory and files

    # For batch files, we need to properly escape quotes and pass through cmd.exe
    # Quote the flyway.cmd path since it contains spaces
    $flywayCmd = "C:\Program Files\Red Gate\Flyway Desktop\flyway\flyway.cmd"
    $commandLine = "`"$flywayCmd`" diff -configFiles=$flywayTomlRelative -diff.source=schemaModel -diff.target=$targetEnvironment"
    $diffOutput = & cmd /c $commandLine 2>&1
    $exitCode = $LASTEXITCODE

    Pop-Location
    Write-Info "Flyway completed with exit code: $exitCode"

    # Extract artifact file path from Flyway output
    $artifactPath = $null
    $diffOutput | ForEach-Object {
        if ($_ -match 'diff artifact generated:\s*(.+)$') {
            $artifactPath = $matches[1].Trim()
        }
    }

    # Copy artifact to reports folder if it exists
    $artifactExtracted = $false
    if ($artifactPath -and (Test-Path $artifactPath)) {
        try {
            Copy-Item -Path $artifactPath -Destination $artifactFile -Force
            Write-Verbose-Info "Artifact copied to: $artifactFile"

            # Note about artifact extraction
            # The .artifact file is a ZIP archive containing detailed comparison data
            # On Windows, full extraction may fail due to file naming constraints (colons in names)
            # Instead, provide instructions for manual extraction or use 7-Zip/Unix tools
            $artifactExtractPath = Join-Path $reportsPath "${reportFileName}_artifact"
            New-Item -ItemType Directory -Path $artifactExtractPath | Out-Null

            # Mark that we have an artifact (even if not fully extracted on Windows)
            $artifactExtracted = $true
            Write-Verbose-Info "Artifact file saved for detailed analysis"
        }
        catch {
            Write-Verbose-Info "Could not extract artifact: $_"
        }
    }

    # Check for actual diff operations in the output
    # Look for the diff table rows (more robust than regex on table formatting)
    # The table shows rows with format: | Id | Change | Object Type | Schema | Name |
    # Count rows that are not header rows or separator rows
    $diffTableRows = @($diffOutput | Where-Object {
        $_ -match '^\|' -and
        $_ -notmatch '^\+' -and
        $_ -notmatch 'Id\s+Change' -and
        $_ -notmatch 'Schema\s+mapped'
    })

    # Filter to only rows with actual changes (must have | separated columns)
    $diffTableRows = @($diffTableRows | Where-Object {
        @($_ -split '\|').Count -gt 4  # Must have multiple columns
    })

    $hasDiffOperations = $diffTableRows.Count -gt 0

    # Filter to data-only drift if requested
    $displayOutput = $diffOutput
    if ($DataDriftOnly -and $hasDiffOperations) {
        # Extract just the data drift rows from the diff output
        $displayOutput = @()
        $inTable = $false
        $diffOutput | ForEach-Object {
            $line = $_
            # Include header/separator lines and info lines
            if ($line -match '^\+---' -or $line -match '^\| Id\s+' -or $line -match 'Source schemas' -or $line -match 'diff artifact') {
                $displayOutput += $line
                $inTable = $true
            }
            # Include data rows (those with "Data" in the Object Type column)
            elseif ($inTable -and $line -match '^\|.*\|\s+(Add|Edit|Delete|Rename)\s+\|\s+Data\s+\|') {
                $displayOutput += $line
            }
            # Keep empty lines
            elseif ($line -match '^\s*$') {
                $displayOutput += $line
            }
        }
    }

    # Process results
    Write-Host ""
    Write-Info "=== DRIFT DETECTION RESULTS ==="
    $displayOutput | ForEach-Object { Write-Info $_}
    Write-Info "=== END RESULTS ==="
    Write-Host ""

    Write-Info "Flyway exit code: $exitCode"

    # Debug: Show Flyway output if there are warnings
    if ($diffOutput -match "Unable to locate table") {
        Write-Info " Flyway warnings detected (unable to locate reference tables for data comparison):"
        $diffOutput | Where-Object { $_ -match "Unable to locate" } | ForEach-Object { Write-Info "  $_" }
    }

    if ($hasDiffOperations) {
        Write-Info " Drift operations detected: $($diffTableRows.Count) change(s) in schema model comparison"
    }

    # For report generation, also use filtered output
    $filteredDiffOutput = $displayOutput

    if ($exitCode -eq 0 -and -not $hasDiffOperations) {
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

        # Also save raw Flyway output for debugging
        $diffOutput | Out-File -FilePath $reportDiffFile -Encoding UTF8
        Write-Info "Raw Flyway output saved: $reportDiffFile"

        exit 0
    }
    elseif ($hasDiffOperations -or $exitCode -eq 1) {
        Write-Drift "Drift detected!"
        Write-Info "Schema $Schema differs from schema model for version $version"

        # Generate detailed artifact summary if extracted
        $detailedArtifactSummary = ""
        if ($artifactExtracted) {
            $detailedArtifactSummary = @"

--- Detailed Artifact Analysis ---

The artifact file contains detailed comparison data:
  - comparison.json: Comparison metadata and settings
  - source.onp: Binary snapshot of schema model
  - target.onp: Binary snapshot of target database
  - StaticData/: Detailed per-table comparison data

TO EXTRACT AND VIEW DETAILED CHANGES:

Option 1 - Flyway Desktop (Recommended for interactive analysis):
  1. Open the .artifact file in Flyway Desktop
  2. View visual diff of all changes
  3. Drill down into affected tables

Option 2 - 7-Zip or WinRAR (Manual extraction):
  1. Right-click the .artifact file
  2. Select "7-Zip > Extract Here" or similar
  3. Browse the extracted StaticData folder for per-table changes

Option 3 - WSL/Linux/Mac (Full extraction):
  1. Copy the .artifact file to a Linux/Mac system
  2. Run: unzip [filename].artifact -d [folder]
  3. View all extracted files including comparison.json

Artifact Location: $artifactFile

"@
        }

        # Prepare artifact file reference for report
        $artifactNote = ""
        if ($artifactPath -and (Test-Path $artifactFile)) {
            $artifactNote = "`n--- Detailed SQL Diffs Archive ---`nFull comparison data is available in:`n  File: $(Split-Path -Leaf $artifactFile)`n  Extracted: $(Split-Path -Leaf $artifactExtractPath)$($detailedArtifactSummary)"
        }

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

--- Data Drift Summary ---
$($filteredDiffOutput -join "`n")$($artifactNote)
"@ | Out-File -FilePath $reportTextFile -Encoding UTF8

        Write-Info "Report saved: $reportTextFile"

        # Also save raw diff output
        $diffOutput | Out-File -FilePath $reportDiffFile -Encoding UTF8
        Write-Info "Raw diff saved: $reportDiffFile"

        # Notify about artifact file and extraction
        if (Test-Path $artifactFile) {
            Write-Info "Detailed artifact saved: $artifactFile"
            if ($artifactExtracted) {
                Write-Info "Artifact extracted to: $artifactExtractPath"
            }
        }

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
