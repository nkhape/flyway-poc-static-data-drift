# Multi-Version Drift Detection Demo - Quick Start

## Overview

This demo showcases Flyway's ability to detect static data drift across multiple database versions. Each schema is compared against its own version in git, proving intelligent version matching and version-specific data comparison.

## Infrastructure: 3 Pre-Built Target Schemas

After running setup, you'll have 3 Oracle schemas with intentional drift:

| Schema | Git Version | Drift Scenario | Expected Result |
|--------|-------------|-----------------|-----------------|
| `TARGET_V3_9_0` | v3.9.0 | Extra country (XX/Testland) | ✅ Drift detected |
| `TARGET_V4_0_0` | v4.0.0 | Missing config setting | ✅ Drift detected |
| `TARGET_V4_1_0` | v4.1.0 | Changed premium value | ✅ Drift detected |

## Usage for Tomorrow

### Step 1: One-Time Setup (Run First)

```powershell
.\Setup-DriftDemo.ps1
```

This creates 3 Oracle target schemas with baseline data and intentional drift.

**Output:** Shows schemas created with drift scenarios

```
  [OK] target_v3_9_0  - v3.9.0 with DRIFT (extra country XX/Testland)
  [OK] target_v4_0_0  - v4.0.0 with DRIFT (missing ENVIRONMENT_BANNER setting)
  [OK] target_v4_1_0  - v4.1.0 with DRIFT (HOME_BLDG premium 360 instead of 350)
```

### Step 2: Run Drift Detection (Repeatable)

**Single version:**
```powershell
.\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0
```

**All three versions (for comprehensive demo):**
```powershell
.\Test-DriftDetection.ps1 -Schema TARGET_V3_9_0
.\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0
.\Test-DriftDetection.ps1 -Schema TARGET_V4_1_0
```

### How It Works

1. **Schema name → Git version:** `TARGET_V4_0_0` automatically maps to git tag `v4.0.0`
2. **Git checkout:** Script checks out that specific version via git worktree
3. **Drift comparison:** Flyway compares schema model (from git) vs actual database
4. **Report generation:** Timestamped reports saved in `drift-reports/` directory
5. **Exit codes:** 0 = clean, 1 = drift detected, 2 = error

### Expected Demonstration Flow

```
Setup-DriftDemo.ps1
  ↓
Infrastructure ready (3 schemas with drift)
  ↓
Test-DriftDetection.ps1 -Schema TARGET_V3_9_0
  ↓
  [DRIFT] Schema TARGET_V3_9_0 differs from schema model for version v3.9.0
  Report saved: drift-reports/drift-TARGET_V3_9_0-*.txt
  ↓
Test-DriftDetection.ps1 -Schema TARGET_V4_0_0
  ↓
  [DRIFT] Schema TARGET_V4_0_0 differs from schema model for version v4.0.0
  Report saved: drift-reports/drift-TARGET_V4_0_0-*.txt
  ↓
Test-DriftDetection.ps1 -Schema TARGET_V4_1_0
  ↓
  [DRIFT] Schema TARGET_V4_1_0 differs from schema model for version v4.1.0
  Report saved: drift-reports/drift-TARGET_V4_1_0-*.txt
  ↓
"All 3 versions correctly detect their own drift!"
```

## Key Innovation: Intelligent Version Matching

The demo showcases:
- ✅ **Not comparing to a golden standard** - Each schema compares to its own version
- ✅ **Automatic version detection** - No manual version parameter needed
- ✅ **Version-specific data** - Each git version has different baseline data
- ✅ **Repeatable testing** - Run against any schema, get correct version comparison

## Reports Generated

Each test run generates reports in `drift-reports/`:

- `drift-TARGET_V4_0_0-20261215-143025.txt` - Human-readable report
- `drift-TARGET_V4_0_0-20261215-143025.diff` - Raw diff output
- `drift-TARGET_V4_0_0-20261215-143025.artifact` - Flyway artifact file

## Customization Options

```powershell
# Use different database connection
.\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0 -DatabaseConnectString "//prod-db:1521/PROD"

# Use different password
.\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0 -Password "MyPassword123"

# Use different repo location
.\Test-DriftDetection.ps1 -Schema TARGET_V4_0_0 -RepoPath "C:\repos\flyway-project"
```

## Troubleshooting

| Issue | Solution |
|-------|----------|
| "Failed to create git worktree" | Verify git tags exist: `git tag \| grep v[34]` |
| "FLYWAY_DATASOURCE_USER not found in dictionary" | Schema names must match exactly (case-sensitive) |
| Oracle connection fails | Verify connection: `sqlplus system/password@//localhost:1521/DEV1` |
| No reports generated | Check `drift-reports/` directory exists |

## For Tomorrow's Client Demo

**Talking Points:**
1. "We're testing 3 different database versions simultaneously"
2. "Each schema is compared against its own version in git - no golden standard"
3. "Flyway automatically detects the version and finds the correct baseline"
4. "All 3 schemas correctly identify their drift scenarios"
5. "Generated reports show exactly what changed"

**Demo Time:** ~5 minutes (setup) + ~2 minutes per test = ~11 minutes total

---

**Created:** 2026-12-15
**For:** Client demonstration of multi-version static data drift detection
