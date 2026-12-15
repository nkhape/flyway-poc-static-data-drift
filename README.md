# Flyway Static Data Drift Detection

A PowerShell demonstration of **Flyway Enterprise's** ability to detect static data drift in multi-version Oracle database schemas.

## What is Data Drift?

Data drift occurs when reference/lookup data (like configuration settings, status codes, or country lists) in your database differs from what's defined in your version control system. This script detects those differences automatically.

## Quick Start

### Prerequisites
- Flyway Desktop/Enterprise 13.12.0+
- Oracle database with prepared schemas (TARGET_V3_9_0, TARGET_V4_1_0, etc.)
- PowerShell 7.0+
- Git with worktree support

### Run a Drift Detection
```powershell
# Detect drift in v3.9.0 schema
.\Detect-DataDrift.ps1 -Schema TARGET_V3_9_0

# Detect drift in v4.1.0 schema (more verbose)
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0 -VerboseOutput
```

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

## Project Structure

```
flyway-poc-static-data-drift/
├── Detect-DataDrift.ps1        ← Main script (detect drift in one schema)
├── Demo-DataDriftDetection.ps1 ← Demo script (run across all versions)
├── Initialize-DriftEnvironment.ps1 ← Setup script (one-time initialization)
├── drift-reports/              ← Generated reports folder
├── flyway/                      ← Flyway project configuration
├── README.md                    ← This file (user guide)
├── SESSION_SUMMARY.md           ← Full technical context
└── ARCHITECTURE.md              ← Implementation details
```

## Troubleshooting

### "Git tag not found"
- Ensure git tags exist: `git tag -l`
- Tags should be named: v3.9.0, v4.0.0, v4.1.0, v4.2.0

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

### "I want to see what changed in v4.1.0"
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0
# Check drift-reports/ folder
# Open the .txt file for quick overview
# Open .artifact file in Flyway Desktop for details
```

### "I need to present this to stakeholders"
```powershell
.\Demo-DataDriftDetection.ps1
# Runs all versions automatically
# Shows clean, professional output for each
# Open .artifact files in Flyway Desktop for interactive exploration
```

### "I want to debug what happened"
```powershell
.\Detect-DataDrift.ps1 -Schema TARGET_V4_1_0 -VerboseOutput
# Check .diff file for raw Flyway output
# Check .txt file for detailed report
```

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

**Last Updated**: 2026-12-15
**Status**: Production Ready
**Tested Versions**: v3.9.0, v4.0.0, v4.1.0, v4.2.0
