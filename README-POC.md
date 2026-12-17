# POC: static data drift with real release history

This branch replaces the "one schema folder per version" layout with real git history:
one schema model (`flyway/schema-model/DEMO_INSURANCE`), one commit and one tag per release.
Checking out a tag now really gives that release's static data.

## What changed compared with `main`
| Before | Now |
|---|---|
| Folders TARGET_V3_9_0, TARGET_V4_0_0, ... each with a copy of the data | One folder DEMO_INSURANCE; versions are commits + tags (`poc-v3.9.0` ...) |
| Data files were almost identical in every version (copied from 4.1.0) | Each release has its own data, taken from what the Oracle build script creates |
| ~600 line script that rewrote flyway.toml, deleted folders, fixed XML | ~150 line script: check out tag, run `flyway diff`, read result |
| A Flyway error was reported as "DRIFT DETECTED" | Errors are reported as ERROR (exit code 2) |
| Schema names hardcoded via folders | The model schema is mapped to the target schema with `-schemaModelSchemas` (confirmed working with real Flyway) |

## Expected results
Change direction in Flyway's output: **Add** = row is in git but missing in the database; **Delete** = row is in the database but not in git; **Edit** = a value differs.

| Tag | Target schema | Expected | Why |
|---|---|---|---|
| poc-v3.9.0 | TARGET_V3_9_0 | drift (exit 1), REF_COUNTRY:Delete | extra row XX in the database |
| poc-v4.0.0 | TARGET_V4_0_0 | drift (exit 1), CFG_SETTING:Add | ENVIRONMENT_BANNER missing in the database |
| poc-v4.1.0 | TARGET_V4_1_0 | drift (exit 1), REF_COVERAGE_TYPE:Edit | HOME_BLDG premium 360 instead of 350 |
| poc-v4.2.0 | TARGET_V4_2_0 | no drift (exit 0) | clean baseline |
| poc-v4.0.0 | TARGET_V3_9_0 | drift (exit 1) | wrong pairing on purpose: proves the tag matters |
| poc-v3.9.0 | TARGET_V4_2_0 | drift (exit 1) | wrong pairing on purpose |

## What the first real run taught us
- Real Flyway accepts the setup: schema mapping with `-schemaModelSchemas`, the environment given on the command line, and tags as versions all work.
- The audit columns of REF_COVERAGE_TYPE are correctly ignored (the column filter works on Oracle).
- **The row filter does not work on Oracle.** Flyway's `whereClause` for static data tables is SQL Server only, so `SETTING_SCOPE = 'GLOBAL'` is silently ignored. CFG_SETTING is therefore compared with ALL of its rows, including ENVIRONMENT settings that are meant to differ per environment. The baseline files now contain all rows, so the demo is consistent. For real use, tables that mix global and environment-specific rows need another approach (separate tables, or Data Compare for Oracle, which supports WHERE clauses).

## Row-level detail (found with the exploration run)
`flyway diffText -outputType=json` returns, for every changed static data table, the whole table as it is in git (`from`) and as it is in the database (`to`). `Check-StaticDataDrift.ps1` compares the two by the first column and prints exactly which rows differ:

    Table REF_COVERAGE_TYPE   columns: COVERAGE_CODE, COVERAGE_NAME, DESCRIPTION, BASE_ANNUAL_PREMIUM, IS_ACTIVE
      VALUE DIFFERS (HOME_BLDG)
          git      : HOME_BLDG, Home buildings, Structure of the property, 350, Y
          database : HOME_BLDG, Home buildings, Structure of the property, 360, Y

The same detail goes into each report file and into the "Row-level detail" section of `results/<timestamp>/SUMMARY.md`.
Notes: the first column is treated as the key (fine for the demo tables). `flyway generate` was also tried, but on this version it writes schema objects only, not data statements, so it is not used. The diff also reports differences in code objects (functions, views, procedures) because the target schemas only contain tables. The check ignores everything that is not static data.

## Steps on the VM
1. Get the branch:
       git fetch origin
       git checkout poc/real-history
       git pull
2. Rebuild the databases (resets them to the known state):
       echo exit | sqlplus -L system/<password>@//localhost:1521/DEV1 @demo-database/create-demo-database.sql
3. Build the release history (once). It only works on a branch called poc/...:
       .\tools\Build-ReleaseHistory.ps1
4. Run everything:
       .\Run-AllScenarios.ps1
5. Look at `results\<timestamp>\SUMMARY.md`. Share it (commit and push the `results` folder) only after checking nothing sensitive is in it.
