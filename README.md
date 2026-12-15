# Flyway Static Data Drift Detection

A PowerShell demonstration of **Flyway Enterprise's** ability to detect static data drift in multi-version Oracle database schemas.

## What is Data Drift?

Data drift occurs when reference/lookup data (like configuration settings, status codes, or country lists) in your database differs from what's defined in your version control system. This script detects those differences automatically.

## Quick Start

### Prerequisites
- **Flyway Enterprise** 13.12.0+ (installed and in PATH)
- **Oracle Database** 11g+ running and accessible on `//localhost:1521/DEV1`
- **PowerShell** 7.0+
- **Git** (for cloning and tag support)
- **SQLPlus** for database administration

### How It Works with Git
This project uses **git tags** to represent different schema versions:
- **v3.9.0** - First version with drift scenario (extra country, missing status)
- **v4.0.0** - Second version with drift scenario (missing config setting)
- **v4.1.0** - Third version with drift scenario (changed premium value)

**Key Feature**: The drift detection script automatically fetches tags from GitHub on each run. No manual git operations needed!

### Step 1: Set Up Demo Schemas (One-Time)
First, run the initialization script to create the demo schemas with intentional drift scenarios:

```powershell
.\Initialize-DriftEnvironment.ps1
```

This will:
- Create 3 Oracle schemas: `TARGET_V3_9_0`, `TARGET_V4_0_0`, `TARGET_V4_1_0`
- Populate each with baseline data plus intentional drift
- Display provisioning results

### Step 2: Run Drift Detection

**Option A: Full Demo (All Versions)**
```powershell
.\Demo-DataDriftDetection.ps1
```
Runs drift detection across all 3 schema versions and displays comprehensive results.

**Option B: Individual Schema Testing**
```powershell
# Test v3.9.0 schema
.\Detect-DataDrift.ps1 -Schema TARGET_V3_9_0

# Test v4.1.0 schema (more verbose)
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0 -VerboseOutput
```
Test drift detection for a single schema and inspect detailed results.

### View Results
Check the `drift-reports/` folder for:
1. **Summary report** (`.txt`) - Quick overview with extraction instructions
2. **Artifact file** (`.artifact`) - Detailed comparison data
3. **Raw output** (`.diff`) - Flyway console output for debugging

## How It Works

```
Schema Name (TARGET_V3_9_0)
         ↓
   Extract Version (v3.9.0)
         ↓
  Checkout Git Tag
         ↓
  Prepare Flyway Config
         ↓
  Run flyway diff
         ↓
  Filter Data-Only Changes
         ↓
  Generate Reports
         ↓
  Clean Up & Exit
```

## Understanding the Output

### Console Output
Shows only **data-related changes** (not schema structure):
```
| Id                          | Change | Object Type | Schema        | Name              |
|-------|--------|-----------|-----------|-----------|
| kl... | Add    | Data      | TARGET... | REF_CLAIM_STATUS  |
| fy... | Delete | Data      | TARGET... | REF_COUNTRY       |
```

### Report Files

**Example: drift-TARGET_V4_1_0-20261215-172446.txt**
- Data drift summary table
- Instructions for viewing detailed changes
- Three extraction methods

**Example: drift-TARGET_V4_1_0-20261215-172446.artifact**
- Zip archive (30-35 KB)
- Contains detailed per-table comparison data
- Open in Flyway Desktop or extract with 7-Zip

## Viewing Detailed Changes

The `.artifact` file contains full comparison details. You have three options:

### Option 1: Flyway Desktop (Recommended) 🌟
1. Open Flyway Desktop
2. Open the `.artifact` file
3. See interactive visual diff

### Option 2: 7-Zip / WinRAR
1. Right-click the `.artifact` file
2. Select "Extract Here"
3. Browse the `StaticData` folder

### Option 3: Linux/Mac/WSL
```bash
unzip filename.artifact -d extracted/
```

## Exit Codes
- **0** - Success, no drift detected
- **1** - Success, drift detected (see reports)
- **2** - Error occurred (check output)

## Examples

### Detect drift with default settings
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V3_9_0
```
Output: Clean summary showing only data changes

### See all validation messages
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V3_9_0 -VerboseOutput
```
Output: Includes JSON validation and schema info messages

### Include schema structure changes too
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V3_9_0 -DataDriftOnly:$false
```
Output: Shows all changes including Functions, Triggers, Views, etc.

## Scripts Overview

| Script | Purpose | When to Use |
|--------|---------|-------------|
| **Initialize-DriftEnvironment.ps1** | Provision demo schemas in Oracle with drift scenarios | Once at the beginning; run when you need to reset the demo |
| **Demo-DataDriftDetection.ps1** | Run drift detection across all 3 schema versions | Full demonstration; shows all schemas at once |
| **Detect-DataDrift.ps1** | Test drift detection for a single schema | Debug/testing; inspect one version in detail |

## Project Structure

```
flyway-poc-static-data-drift/
├── Initialize-DriftEnvironment.ps1 ← Setup script (run first!)
├── Demo-DataDriftDetection.ps1     ← Full demo (all versions)
├── Detect-DataDrift.ps1            ← Individual schema testing
├── drift-reports/                  ← Generated reports (auto-created)
├── demo-database/                  ← SQL provisioning files
├── flyway/                          ← Flyway configuration
├── README.md                        ← This file
├── SESSION_SUMMARY.md               ← Full technical context
└── ARCHITECTURE.md                  ← Implementation details
```

## Troubleshooting

### "Git tag not found" or "fatal: invalid reference"
- **Automatic Fix**: The script automatically fetches tags from GitHub on each run
- **Manual Fix**: Run `git fetch --tags origin` from the flyway directory
- **Verify**: Check tags exist with `git tag -l` (should show v3.9.0, v4.0.0, v4.1.0)

### "Failed to locate reference tables"
- Flyway warning (non-fatal)
- Occurs when target schema uses different table names
- Script auto-corrects in flyway.toml

### "Cannot extract artifact on Windows"
- Artifact ZIP has files with colons (not allowed on Windows)
- **Workaround**: Use 7-Zip, WinRAR, or Linux/Mac for extraction
- Or open directly in Flyway Desktop

### Blank extraction folder
- PowerShell extraction skipped due to file naming issues
- Use 7-Zip or Flyway Desktop to view artifact contents

## Common Scenarios

### "I'm starting fresh and want to run the demo"
```powershell
# 1. Set up the demo schemas (one-time)
.\Initialize-DriftEnvironment.ps1

# 2. Run the full demo
.\Demo-DataDriftDetection.ps1
```

### "I want to see what changed in one specific version (v4.1.0)"
```powershell
# Assumes you've already run Initialize-DriftEnvironment.ps1
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0

# Check drift-reports/ folder
# Open the .txt file for quick overview
# Open .artifact file in Flyway Desktop for detailed analysis
```

### "I need to present this to stakeholders"
```powershell
# 1. Ensure schemas are provisioned
.\Initialize-DriftEnvironment.ps1

# 2. Run the full demo (shows all 3 versions with professional output)
.\Demo-DataDriftDetection.ps1

# 3. Show the reports
# - Open drift-reports/*.txt for summaries
# - Open drift-reports/*.artifact in Flyway Desktop for interactive exploration
```

### "I want to debug and see all the validation messages"
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0 -VerboseOutput
# Check .diff file for raw Flyway output
# Check .txt file for detailed report
```

### "I need to reset the demo (re-create the schemas)"
```powershell
.\Initialize-DriftEnvironment.ps1
# This recreates all 3 target schemas with fresh drift scenarios
```

## Setting Up on a New Computer

This project is designed to work seamlessly on any machine:

```powershell
# 1. Clone the repository
git clone https://github.com/nkhape/flyway-poc-static-data-drift.git
cd flyway-poc-static-data-drift

# 2. Install dependencies (if not already installed)
# - Flyway Enterprise 13.12.0+
# - Oracle Database (or connection to one)
# - PowerShell 7.0+
# - SQLPlus

# 3. Set up demo schemas (one-time)
.\Initialize-DriftEnvironment.ps1

# 4. Run drift detection
# Git tags are automatically fetched from GitHub on first run!
.\Demo-DataDriftDetection.ps1
```

The script will:
✅ Automatically fetch git tags (v3.9.0, v4.0.0, v4.1.0) from GitHub
✅ Check out each version using git worktrees
✅ Run drift detection
✅ Generate reports

**No manual git operations needed!**

## For Developers

For technical details, implementation notes, and architectural decisions, see:
- **SESSION_SUMMARY.md** - Full context and code sections
- **ARCHITECTURE.md** - Technical deep dive
- **PROJECT-STATUS.md** - Current issues and tracking

## Resources

For more information about Flyway's capabilities:
- [Flyway Documentation](https://flywaydb.org/)
- [Red Gate Flyway Desktop](https://www.red-gate.com/flyway/)
- [Flyway GitHub Repository](https://github.com/flyway/flyway)

---

**Last Updated**: 2026-12-15 (Auto-fetch and permanent git tags)
**Status**: Production Ready ✅
**Tested Versions**: v3.9.0, v4.0.0, v4.1.0
**Git Tags**: Available on GitHub - automatically fetched by script
