# Static data drift detection with Flyway Enterprise (Oracle proof of concept)

This repository shows how to find out whether the **reference data (static data)** in an Oracle database still matches what is in version control, using Flyway Enterprise.

- **Git is the golden source.** There is no golden database. The static data of every release lives in the Flyway project, under a git tag.
- **The tag is the version.** A database sits at a specific release, so it is compared with the data from that release's tag, not with the latest version.
- **Detection only.** Nothing is deployed or changed in any database.
- **Result:** a pass/fail exit code, a report that names the exact rows that differ, and Flyway's raw JSON for other tools.

Everything here runs against a fictional demo database. It has been tested with Flyway Enterprise 13.12 on Oracle 19c, on Windows. It is a proof of concept: it has not been tried on real databases or real data volumes.

## How it works

```
 git tag (for example poc-v4.1.0)
        |  temporary checkout (your working copy is not touched)
        v
 schema model: flyway/schema-model/DEMO_INSURANCE      Oracle schema (for example TARGET_V4_1_0)
        |                                                          |
        +----------------------> flyway diff <---------------------+
                                       |
                  flyway diffText -outputType=json   (which rows differ)
                                       |
                                       v
        report (.txt) + raw JSON + exit code: 0 = no drift, 1 = drift, 2 = error
```

The schema model has one schema folder. `-schemaModelSchemas` maps it onto whichever Oracle schema is being checked, so no files are rewritten.

## What you need

- Flyway Enterprise CLI (on `PATH`, or Flyway Desktop installed) and a Flyway Enterprise license
- Oracle 19c or later with a pluggable database, and `sqlplus`
- Windows with PowerShell 5.1 or later, and git. The setup script uses `cmd.exe`, and the scripts were only tested on Windows

## Quick start

Run these in a PowerShell window from the repository root.

```powershell
# 1. Build the demo Oracle schemas (safe to repeat: it resets them)
.\Initialize-DriftEnvironment.ps1

# 2. Run every scenario (about 2 minutes: roughly 15 seconds per check)
.\Run-AllScenarios.ps1

# Or check one schema against one tag
.\Check-StaticDataDrift.ps1 -Tag poc-v4.1.0 -TargetSchema TARGET_V4_1_0
```

Use a normal `git clone` (not "Download ZIP"): the check needs git and the tags. The release tags (`poc-v3.9.0` to `poc-v4.2.0`) come with the clone, and the check fetches them again on every run, so there is nothing to do for them.

## Configuration

Everything defaults to the demo setup (database `//localhost:1521/DEV1`). To point it elsewhere:

| What | How |
|---|---|
| Database address | `-ConnectString` on `Check-StaticDataDrift.ps1` and `Run-AllScenarios.ps1`; `-DatabaseConnectString` on `Initialize-DriftEnvironment.ps1` |
| Admin login for the setup script | `-DatabaseUser` and `-DatabasePassword` on `Initialize-DriftEnvironment.ps1` |
| Login of the schema being checked | environment variables `DRIFT_TARGET_USER` (defaults to the schema name) and `DRIFT_TARGET_PASSWORD` |
| Where Flyway is | environment variable `DRIFT_FLYWAY_EXE` (otherwise `flyway` on `PATH`, then Flyway Desktop's copy) |
| Where reports go | `-ReportFolder` on `Check-StaticDataDrift.ps1` (default `drift-reports\`) |
| Tag names and schema model | `-TagPrefix` (default `poc-`) and `-ModelSchema` (default `DEMO_INSURANCE`) |

The six scenarios are listed at the top of `Run-AllScenarios.ps1`.

## Expected results

Flyway's change types: **Add** = the row is in git but missing in the database, **Delete** = the row is in the database but not in git, **Edit** = a value differs.

| Tag | Schema | Expected | Why |
|---|---|---|---|
| poc-v3.9.0 | TARGET_V3_9_0 | drift (exit 1) | extra row `XX, Testland` in `REF_COUNTRY` |
| poc-v4.0.0 | TARGET_V4_0_0 | drift (exit 1) | `ENVIRONMENT_BANNER` missing from `CFG_SETTING` |
| poc-v4.1.0 | TARGET_V4_1_0 | drift (exit 1) | `HOME_BLDG` premium 360 instead of 350 |
| poc-v4.2.0 | TARGET_V4_2_0 | no drift (exit 0) | clean baseline |
| poc-v4.0.0 | TARGET_V3_9_0 | drift (exit 1) | wrong tag on purpose: proves the tag decides the version |
| poc-v3.9.0 | TARGET_V4_2_0 | drift (exit 1) | wrong tag on purpose |

## What you get

| Output | Where | Content |
|---|---|---|
| Console | the window | colour-coded result, changed tables, and the rows that differ |
| Report `.txt` | `drift-reports\` (single check) or `results\<timestamp>\` (full run) | summary, table-level differences, row-level detail, raw Flyway output |
| Raw JSON `.diffText.json` | next to the report, only when drift is found | Flyway's own output: every difference with the table as it is in git (`from`) and in the database (`to`). It also contains code objects with their definitions, so treat it as sensitive in real environments |
| `SUMMARY.md` | `results\<timestamp>\` | expected against actual for every scenario, plus the row-level detail |
| `.artifact` | next to the report | Flyway's own comparison file. It is read by Flyway commands such as `diffText`. It is not human readable and cannot be opened in Flyway Desktop |
| Exit code | `$LASTEXITCODE` | 0 = no drift, 1 = drift, 2 = error. An error is never reported as drift |

`drift-reports\` and `results\` are git-ignored. To share one file anyway: `git add -f results\<timestamp>\SUMMARY.md`.

Example of the row-level detail:

```
Table REF_COVERAGE_TYPE   columns: COVERAGE_CODE, COVERAGE_NAME, DESCRIPTION, BASE_ANNUAL_PREMIUM, IS_ACTIVE
  VALUE DIFFERS (HOME_BLDG)
      git      : HOME_BLDG, Home buildings, Structure of the property, 350, Y
      database : HOME_BLDG, Home buildings, Structure of the property, 360, Y
```
The other two cases are `MISSING in database` and `EXTRA in database`. Rows are matched by their first column.

## Findings and limitations

1. **Row filters do not work on Oracle.** Flyway's `whereClause` for static data is SQL Server only and is ignored on Oracle. A table that mixes shared and environment-specific rows (`CFG_SETTING` here) is compared with all its rows, so environment differences count as drift. Data Compare for Oracle, which comes with Flyway Enterprise, supports a WHERE clause.
2. **Tables without a primary key are not compared** by Flyway (`REF_PREMIUM_BAND` here). Data Compare for Oracle can use a custom comparison key.
3. **Column filters work.** The audit columns of `REF_COVERAGE_TYPE` are excluded and never show up as drift.
4. **`flyway check -drift` is not used.** Flyway's documentation says it only checks schema objects, not static data, and it compares against a snapshot or a build database, not against git. It has not been run yet.
5. **`flyway diff` also reports code objects** (functions, views, procedures). The demo target schemas only contain tables, so those show up as differences. The check ignores everything that is not static data.
6. **`flyway generate` was tried** and writes schema objects only, not data statements, so it is not used.
7. **The tag really is the version.** The two wrong-tag scenarios show different differences from the correct pairing.
8. **Data Compare for Oracle has not been tried yet.** It is the likely answer to limitations 1 and 2.

## Repository layout

| Path | Purpose |
|---|---|
| `Check-StaticDataDrift.ps1` | the check: one tag against one schema |
| `Run-AllScenarios.ps1` | runs all scenarios and writes `results\` |
| `Initialize-DriftEnvironment.ps1` | builds the demo Oracle schemas using `demo-database\` |
| `tools\Build-ReleaseHistory.ps1` | recreates the release commits and tags from `release-data\`. Only needed to rebuild the tags; it runs on a `poc/` branch, never on `main` |
| `release-data\` | the static data of each release (v3.9.0 to v4.2.0) |
| `flyway\` | the Flyway project: `flyway.toml` and the schema model |
| `demo-database\` | SQL that creates the demo schemas, and a description of the demo data |
| `CLAUDE.md` | rules for running this with Claude Code on the VM |

## Troubleshooting

| Message | Likely cause and fix |
|---|---|
| `Tag 'poc-...' does not exist` | The tags are missing locally. Run `git fetch --tags --force origin`. If they are not on the remote either, rebuild them on a `poc/` branch with `.\tools\Build-ReleaseHistory.ps1` (add `-Force` to move existing tags). |
| `Flyway was not found` | Put `flyway` on `PATH`, or install Flyway Desktop, or set `DRIFT_FLYWAY_EXE`. |
| `ORA-01017` (invalid username/password) | During setup: the admin login is wrong, so pass `-DatabaseUser` and `-DatabasePassword` to `Initialize-DriftEnvironment.ps1`. During a check: the schema login is wrong, so set `DRIFT_TARGET_PASSWORD`, or rebuild the schemas with `Initialize-DriftEnvironment.ps1`. |
| `running scripts is disabled on this system` | PowerShell's execution policy. For the current window only: `Set-ExecutionPolicy -Scope Process Bypass`. |
| `git worktree add failed` | A leftover temporary checkout. Run `git worktree prune` and try again. |
| `Build-ReleaseHistory.ps1` says you are not on a `poc/` branch or the tree is not clean | Switch to a `poc/` branch and commit your changes first. It never runs on `main`. |
| Result is ERROR (exit 2) | Flyway itself failed. Read the `ERROR` line in the console or the `.log` file. |
