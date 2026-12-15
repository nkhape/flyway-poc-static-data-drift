# Multi-Version Drift Detection Architecture

## Overview

This document explains the complete architecture of the multi-version static data drift detection system. It describes how git, Flyway, and Oracle work together to intelligently detect when database reference data has drifted from version control.

## Core Concept: Schema Model as Source of Truth

**The key insight:** Instead of comparing databases to each other, we compare a **single Oracle database** against **Git version control**.

```
┌─────────────────────────────────────────────────────────────┐
│                        Source of Truth                       │
│                                                               │
│                      Git Repository                          │
│                                                               │
│  Tag: v3.9.0 ──→ schema-model/TARGET_V3_9_0/Data/*.json   │
│  Tag: v4.0.0 ──→ schema-model/TARGET_V4_0_0/Data/*.json   │
│  Tag: v4.1.0 ──→ schema-model/TARGET_V4_1_0/Data/*.json   │
│                                                               │
└─────────────────────────────────────────────────────────────┘
                              ↓
                      Flyway Comparison
                              ↓
┌─────────────────────────────────────────────────────────────┐
│                    What We're Testing                        │
│                                                               │
│                   Oracle Database                            │
│                                                               │
│  Schema: TARGET_V3_9_0 ──→ Actual data in database        │
│  Schema: TARGET_V4_0_0 ──→ Actual data in database        │
│  Schema: TARGET_V4_1_0 ──→ Actual data in database        │
│                                                               │
└─────────────────────────────────────────────────────────────┘
```

**Result:** Each schema compares to its own version - no "golden standard"

---

## Repository File Structure

Here's the complete file organization in the git repository:

```
flyway-poc-static-data-drift/
│
├── flyway/                                    # Flyway project root
│   ├── flyway.toml                           # Flyway configuration
│   │                                          # Specifies which tables to compare
│   │
│   ├── schema-model/                         # Schema models (source of truth)
│   │   ├── DatabaseInformation.xml           # Oracle metadata
│   │   │
│   │   ├── TARGET_V3_9_0/                    # Schema model for version 3.9.0
│   │   │   ├── Data/
│   │   │   │   ├── REF_COUNTRY.json          # 7 countries (AT, DE, FR, GB, IT, NL, PL)
│   │   │   │   ├── REF_CLAIM_STATUS.json     # 5 statuses (no CLOSED)
│   │   │   │   ├── REF_COVERAGE_TYPE.json    # 5 coverage types
│   │   │   │   └── CFG_SETTING.json          # Configuration settings
│   │   │   ├── Tables/
│   │   │   ├── Procedures/
│   │   │   ├── Functions/
│   │   │   └── ... (other schema objects)
│   │   │
│   │   ├── TARGET_V4_0_0/                    # Schema model for version 4.0.0
│   │   │   ├── Data/
│   │   │   │   ├── REF_COUNTRY.json          # 9 countries (adds BE, GR)
│   │   │   │   ├── REF_CLAIM_STATUS.json
│   │   │   ├── Tables/
│   │   │   └── ...
│   │   │
│   │   └── TARGET_V4_1_0/                    # Schema model for version 4.1.0
│   │       ├── Data/
│   │       │   ├── REF_COUNTRY.json          # 12 countries (adds CH, ES, IE)
│   │       │   ├── REF_CLAIM_STATUS.json
│   │       ├── Tables/
│   │       └── ...
│   │
│   ├── migrations/                           # (Optional, not used in this POC)
│   └── callbacks/
│
├── demo-database/
│   ├── create-demo-database.sql              # SQL to provision Oracle with drift
│   └── README.md
│
├── Setup-DriftDemo.ps1                       # Infrastructure setup script
├── Test-DriftDetection.ps1                   # Drift detection script
├── DEMO-QUICK-START.md                       # Quick reference
└── ARCHITECTURE.md                           # This file


Git Tags:
  v3.9.0  ──→ Points to commit with schema-model/TARGET_V3_9_0/
  v4.0.0  ──→ Points to commit with schema-model/TARGET_V4_0_0/
  v4.1.0  ──→ Points to commit with schema-model/TARGET_V4_1_0/
```

---

## How Git Tags Work

Each git tag captures a **specific version of the entire repository** at a point in time:

```
Git History:

Commit 6d68b15 (tag: v3.9.0)
├── flyway/schema-model/TARGET_V3_9_0/Data/REF_COUNTRY.json
│   └── Contains: ["AT", "DE", "FR", "GB", "IT", "NL", "PL"]
│
Commit 1e3a67e (tag: v4.0.0)
├── flyway/schema-model/TARGET_V4_0_0/Data/REF_COUNTRY.json
│   └── Contains: ["AT", "BE", "DE", "FR", "GB", "GR", "IT", "NL", "PL"]
│
Commit f6f8b34 (tag: v4.1.0)
├── flyway/schema-model/TARGET_V4_1_0/Data/REF_COUNTRY.json
│   └── Contains: ["AT", "BE", "CH", "DE", "ES", "FR", "GB", "GR", "IE", "IT", "NL", "PL"]
```

**Key point:** Each tag has DIFFERENT data! This proves we're comparing to version-specific baselines.

---

## How the Scripts Work Together

### Architecture Diagram

```
┌──────────────────────────────────────────────────────────────────┐
│                   Test-DriftDetection.ps1                        │
│                     (Main Detection Script)                      │
└──────────────────────────────────────────────────────────────────┘
                              │
                    Input: -Schema TARGET_V4_0_0
                              │
                ┌─────────────┴─────────────┐
                │                           │
        ┌───────▼─────────┐      ┌──────────▼───────┐
        │  Version Detect │      │  Git Worktree    │
        │                 │      │                  │
        │ TARGET_V4_0_0   │      │ Checkout v4.0.0  │
        │       ↓         │      │ into /tmp/...    │
        │   v4.0.0 (tag)  │      │                  │
        └─────────────────┘      └──────────┬───────┘
                                           │
                                 ┌─────────▼──────────┐
                                 │  Flyway Diff       │
                                 │                    │
                                 │ Source: Git Schema │
                                 │ /tmp/.../schema    │
                                 │ -model/TARGET_.../ │
                                 │ Data/*.json        │
                                 │        │           │
                                 │        vs          │
                                 │        │           │
                                 │ Target: Oracle     │
                                 │ Schema: TARGET_... │
                                 │                    │
                                 └─────────┬──────────┘
                                           │
                                 ┌─────────▼──────────┐
                                 │  Generate Reports  │
                                 │                    │
                                 │  drift-reports/    │
                                 │  ├─ *.txt (human)  │
                                 │  ├─ *.diff (raw)   │
                                 │  └─ *.artifact     │
                                 │                    │
                                 │  Exit Code:        │
                                 │  0 = Clean         │
                                 │  1 = Drift         │
                                 │  2 = Error         │
                                 └────────────────────┘
```

---

## Step-by-Step Execution Flow

### Setup Phase: `Setup-DriftDemo.ps1`

```
1. User runs: .\Setup-DriftDemo.ps1

2. Script calls SQL: create-demo-database.sql

3. SQL creates 3 Oracle schemas and populates with drift:

   ┌─ TARGET_V3_9_0
   │  ├─ Tables (ref_country, ref_claim_status, etc.)
   │  ├─ Data from v3.9.0 baseline (7 countries)
   │  └─ PLUS intentional drift:
   │     └─ Extra row: XX, Testland
   │
   ├─ TARGET_V4_0_0
   │  ├─ Tables (ref_country, ref_claim_status, etc.)
   │  ├─ Data from v4.0.0 baseline (9 countries)
   │  └─ PLUS intentional drift:
   │     └─ Missing: ENVIRONMENT_BANNER config setting
   │
   └─ TARGET_V4_1_0
      ├─ Tables (ref_country, ref_claim_status, etc.)
      ├─ Data from v4.1.0 baseline (12 countries)
      └─ PLUS intentional drift:
         └─ Changed: HOME_BLDG premium 360 (should be 350)

4. Result: Oracle ready with 3 schemas, each with known drift
```

### Detection Phase: `Test-DriftDetection.ps1`

#### Example: Running against TARGET_V4_0_0

```
Step 1: Version Detection
   Input: -Schema TARGET_V4_0_0
   Parse: TARGET_V[4]_[0]_[0]
   Output: v4.0.0 (git tag)

Step 2: Git Worktree Checkout
   Command: git worktree add /tmp/flyway-drift-v4.0.0 v4.0.0

   Creates:
   /tmp/flyway-drift-v4.0.0/
   └── flyway/
       ├── flyway.toml
       └── schema-model/
           └── TARGET_V4_0_0/
               └── Data/
                   ├── REF_COUNTRY.json        ← From git v4.0.0 tag
                   │   Contains: 9 countries
                   ├── REF_CLAIM_STATUS.json
                   ├── REF_COVERAGE_TYPE.json
                   └── CFG_SETTING.json

Step 3: Environment Variables Set
   FLYWAY_DATASOURCE_URL = jdbc:oracle:thin:@//localhost:1521/DEV1
   FLYWAY_DATASOURCE_USER = TARGET_V4_0_0
   FLYWAY_DATASOURCE_PASSWORD = ChangeMe_Demo_123
   FLYWAY_REDGATECOMPARE_SCHEMANAMES = TARGET_V4_0_0

Step 4: Flyway Diff Runs
   Location: /tmp/flyway-drift-v4.0.0/
   Command: flyway diff -diff.source=schemaModel -diff.target=TARGET_V4_0_0

   Flyway:
   ├─ Reads /tmp/.../schema-model/TARGET_V4_0_0/Data/*.json
   │  └─ This is the SOURCE (what should be there)
   │     ├─ REF_COUNTRY: 9 rows (AT, BE, DE, FR, GB, GR, IT, NL, PL)
   │     ├─ REF_CLAIM_STATUS: 6 rows (OPEN, IN_REVIEW, APPROVED, PAID, REJECTED, CLOSED)
   │     └─ CFG_SETTING: 13 rows with ENVIRONMENT_BANNER
   │
   └─ Connects to Oracle schema TARGET_V4_0_0
      └─ This is the TARGET (what is actually there)
         ├─ REF_COUNTRY: 9 rows ✓ (matches!)
         ├─ REF_CLAIM_STATUS: 6 rows ✓ (matches!)
         └─ CFG_SETTING: 12 rows ✗ (missing ENVIRONMENT_BANNER!)

   Comparison Result:
   ├─ REF_COUNTRY: NO DRIFT (9 rows match 9 rows)
   ├─ REF_CLAIM_STATUS: NO DRIFT (6 rows match 6 rows)
   ├─ REF_COVERAGE_TYPE: NO DRIFT
   └─ CFG_SETTING: DRIFT DETECTED!
      └─ Missing row: ENVIRONMENT_BANNER (should exist per schema model)

Step 5: Report Generation
   Creates files in drift-reports/:

   ├─ drift-TARGET_V4_0_0-20261215-143025.txt
   │  └─ Human-readable report showing drift summary
   │
   ├─ drift-TARGET_V4_0_0-20261215-143025.diff
   │  └─ Raw Flyway diff output with line-by-line changes
   │
   └─ drift-TARGET_V4_0_0-20261215-143025.artifact
      └─ Flyway XML artifact (can be parsed for detailed analysis)

Step 6: Exit Code
   Exit Code: 1 (Drift detected)

   Script stops, returns to PowerShell

   $LASTEXITCODE = 1  ← Can be used in automation/CI/CD

Step 7: Worktree Cleanup
   Command: git worktree remove /tmp/flyway-drift-v4.0.0

   Removes temporary checkout, leaves main repository clean
```

---

## Comparison Example: What Gets Compared

### Version v4.0.0 Comparison Details

**Git Schema Model (Source of Truth):**
```
File: /tmp/flyway-drift-v4.0.0/flyway/schema-model/TARGET_V4_0_0/Data/CFG_SETTING.json

{
  "header": ["SETTING_KEY","SETTING_VALUE","SETTING_SCOPE","DESCRIPTION"],
  "rows":[
    ["CLAIM_REFERENCE_PREFIX","CLM","GLOBAL","Prefix for generated claim references"],
    ["CLAIM_AUTO_APPROVE_LIMIT","500","GLOBAL","Claims up to this amount can be approved automatically"],
    ["DEFAULT_CURRENCY","EUR","GLOBAL","Currency for premiums and claims"],
    ... (10 more GLOBAL settings) ...
    ["ENVIRONMENT_BANNER","DEV ENVIRONMENT","ENVIRONMENT","Text shown in the application header"],  ← This row
    ["SMTP_HOST","mail-dev.example.com","ENVIRONMENT","Outgoing mail server"],
    ... (more ENVIRONMENT settings) ...
  ]
}
```

**Oracle Schema (Actual Data):**
```
Schema: TARGET_V4_0_0
Table: CFG_SETTING

SETTING_KEY                        | SETTING_VALUE               | SETTING_SCOPE
-----------------------------------|-----------------------------|-----------
CLAIM_REFERENCE_PREFIX             | CLM                         | GLOBAL
CLAIM_AUTO_APPROVE_LIMIT           | 500                         | GLOBAL
DEFAULT_CURRENCY                   | EUR                         | GLOBAL
... (10 more GLOBAL settings) ...
SMTP_HOST                          | mail-dev.example.com        | ENVIRONMENT
... (more ENVIRONMENT settings) ...
(NO ENVIRONMENT_BANNER ROW!)  ← Missing row causes DRIFT detection
```

**Flyway Diff Result:**
```
Schema model expects 13 rows
Oracle has 12 rows

Missing row:
  [-] ENVIRONMENT_BANNER | DEV ENVIRONMENT | ENVIRONMENT
```

**Exit Code:** 1 (Drift detected)

---

## Key Architecture Properties

### 1. **Version Encapsulation**
   - Each git tag is self-contained
   - Has its own schema-model/ directory
   - Has its own schema model data (different from other versions)

### 2. **No Hardcoding**
   - Script auto-detects version from schema name
   - No manual version parameters needed
   - Scales to unlimited versions

### 3. **Worktree Isolation**
   - Each test uses a fresh temporary git worktree
   - Main repository never modified
   - Safe for concurrent testing

### 4. **Environment Variables**
   - Flyway configuration passed via environment
   - No manual configuration file edits needed
   - Clean separation of concerns

### 5. **Repeatable Drifts**
   - Same drifts present every time
   - Can re-run setup to reset
   - Deterministic test results

---

## Data Flow Diagram: Complete Picture

```
                       Git Repository (Main)
                              │
                    Contains: v3.9.0, v4.0.0, v4.1.0 tags
                              │
                              │
     ┌────────────────────────┼────────────────────────┐
     │                        │                        │
     ▼                        ▼                        ▼
  v3.9.0 Worktree         v4.0.0 Worktree          v4.1.0 Worktree
  (temporary)             (temporary)              (temporary)
     │                        │                        │
     └────────────────────────┼────────────────────────┘
              Flyway Instances (run in parallel possible)
              │        │        │
              │        │        └──→ Compares schema model
              │        │             vs TARGET_V4_1_0
              │        │             Oracle schema
              │        │
              │        └──→ Compares schema model
              │             vs TARGET_V4_0_0
              │             Oracle schema
              │
              └──→ Compares schema model
                   vs TARGET_V3_9_0
                   Oracle schema
                   │
                   │
     ┌─────────────┼─────────────┐
     ▼             ▼             ▼
  Drift #1     Drift #2     Drift #3
  Extra XX     Missing      Changed
  Missing      ENVIRONMENT_ HOME_BLDG
  CLOSED       BANNER       Premium

     │             │             │
     └─────────────┼─────────────┘
                   ▼
            drift-reports/
            ├─ *.txt files (human readable)
            ├─ *.diff files (raw output)
            └─ *.artifact (Flyway XML)
```

---

## Configuration: flyway.toml

The `flyway.toml` file tells Flyway which tables to compare for drift:

```toml
[redgateCompare.oracle.data.options.comparison]
checkTablesForData = true  # ← CRITICAL: Enable data comparison

# Tables to monitor for data drift
[[redgateCompare.staticDataTables]]
table = "REF_COUNTRY"
# No schema specified - will use FLYWAY_REDGATECOMPARE_SCHEMANAMES

[[redgateCompare.staticDataTables]]
table = "REF_CLAIM_STATUS"

[[redgateCompare.staticDataTables]]
table = "REF_COVERAGE_TYPE"
excludedColumns = [ "LAST_MODIFIED_DATE", "LAST_MODIFIED_BY", "INTERNAL_NOTES" ]

[[redgateCompare.staticDataTables]]
table = "CFG_SETTING"
whereClause = "SETTING_SCOPE = 'GLOBAL'"  # Only compare GLOBAL settings
```

---

## Why This Architecture is Powerful

| Aspect | Benefit |
|--------|---------|
| **Version-specific baselines** | Each schema version has its own expectations |
| **Git as source of truth** | Reference data is version-controlled and auditable |
| **No golden standard** | Don't compare databases to each other; compare to code |
| **Scalable** | Add new versions simply by creating new git tags |
| **Automation-friendly** | Exit codes enable CI/CD integration |
| **Repeatable** | Same test results every time |
| **Multi-version** | Test all versions simultaneously |

---

## For Tomorrow's Demo

**What to show:**
1. ✅ Each schema compares to its own git version
2. ✅ Each schema has different baseline data (proving version-specific comparison)
3. ✅ All 3 schemas correctly detect their own drift
4. ✅ Reports show exactly what changed

**Key talking point:**
> "Unlike comparing database to database, we're comparing databases to code. Each version in Git defines exactly what data should exist. If the database differs, Flyway detects it."

---

**Created:** 2026-12-15
**For:** Understanding the multi-version drift detection POC architecture
