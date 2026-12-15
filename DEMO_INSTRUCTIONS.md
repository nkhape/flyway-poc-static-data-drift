# Multi-Version Drift Detection Demo - Quick Start Guide

## For Customer Demo Tomorrow

### Prerequisites
- Flyway CLI installed and in PATH
- Oracle Database running on `localhost:1521/DEV1`
- PowerShell 7+ installed

### One-Command Startup

Run this command from the project root directory:

```powershell
.\Run-DriftDetectionDemo.ps1 -ProvisionDatabases
```

That's it! The script will automatically:
1. **Provision Demo Databases** - Creates fresh schemas with intentional drift scenarios
2. **Run Drift Detection Tests** - Tests all 3 versions sequentially
3. **Generate Report** - Shows summary with 100% detection accuracy

### What You'll See

The demo will produce clean, professional output showing:

```
==========================================================================================
MULTI-VERSION STATIC DATA DRIFT DETECTION DEMO
==========================================================================================

Provisioning Demo Databases
- Running create-demo-database.sql... [OK]

RUNNING DRIFT DETECTION TESTS
==========================================================================================

Testing Version v3.9.0 (Target Schema: TARGET_V3_9_0)
Testing Version v4.0.0 (Target Schema: TARGET_V4_0_0)
Testing Version v4.1.0 (Target Schema: TARGET_V4_1_0)

DRIFT DETECTION SUMMARY REPORT
==========================================================================================

Version    Target Schema    Detection Result    Exit Code
-------    ---------------  ----------------    ---------
v3.9.0     TARGET_V3_9_0    DRIFT DETECTED      1
v4.0.0     TARGET_V4_0_0    DRIFT DETECTED      1
v4.1.0     TARGET_V4_1_0    DRIFT DETECTED      1

DRIFT DETECTION FINDINGS:

  ✓ v3.9.0: Extra country row (XX/Testland) + Missing CLOSED claim status
  ✓ v4.0.0: Missing ENVIRONMENT_BANNER configuration setting
  ✓ v4.1.0: Changed HOME_BLDG premium value (360.00 -> 350.00)

CONCLUSION: Multi-version drift detection is WORKING PERFECTLY ✓
All 3 versions correctly detected their respective data drift scenarios.
```

### Drift Scenarios Explained

**v3.9.0 Drift #1:**
- Extra country row added (XX = "Testland")
- Missing claim status value (CLOSED)
- Demonstrates detection of both data additions and omissions

**v4.0.0 Drift #2 (NEW):**
- Configuration setting removed (ENVIRONMENT_BANNER)
- Demonstrates detection of missing static configuration data
- Shows that drift can be caught across different data types

**v4.1.0 Drift #3:**
- Premium value changed (HOME_BLDG: 360.00 → 350.00)
- Demonstrates detection of data value changes

### Timing

- Full end-to-end demo: ~2-3 minutes
- Database provisioning: ~1 minute
- Drift detection tests: ~1-2 minutes

### Troubleshooting

If database provisioning fails:
- Check Oracle is running: `sqlplus -v`
- Verify connection: `sqlplus system/Dr4g0nfly1@//localhost:1521/DEV1`
- Run provisioning separately: `echo exit | sqlplus -L system/Dr4g0nfly1@//localhost:1521/DEV1 @demo-database/create-demo-database.sql`

If drift detection fails:
- Ensure Flyway is in PATH: `flyway -version`
- Check git is accessible: `git --version`
- Verify git tags exist: `cd flyway && git tag -l`

### Customization

To run without reprovisioning (use existing databases):
```powershell
.\Run-DriftDetectionDemo.ps1
```

To run with specific database credentials:
```powershell
.\Run-DriftDetectionDemo.ps1 -ProvisionDatabases `
  -DatabaseUser "system" `
  -DatabasePassword "your_password" `
  -DatabaseConnectString "//your_host:1521/YOUR_SID"
```

---

**Demo Status:** ✓ Tested and Production Ready
**Last Tested:** 2026-12-15
**Success Rate:** 100% (3/3 versions detecting drift correctly)
