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
| Schema names hardcoded via folders | The model schema is mapped to the target schema with `-schemaModelSchemas` |

## Expected results
| Tag | Target schema | Expected | Why |
|---|---|---|---|
| poc-v3.9.0 | TARGET_V3_9_0 | drift (exit 1) | extra row XX in REF_COUNTRY |
| poc-v4.0.0 | TARGET_V4_0_0 | no drift (exit 0) | only ENVIRONMENT_BANNER missing, and ENVIRONMENT rows are filtered out |
| poc-v4.1.0 | TARGET_V4_1_0 | drift (exit 1) | HOME_BLDG premium 360 instead of 350 |
| poc-v4.2.0 | TARGET_V4_2_0 | no drift (exit 0) | clean baseline |
| poc-v4.0.0 | TARGET_V3_9_0 | drift (exit 1) | wrong pairing on purpose: proves the tag matters |
| poc-v3.9.0 | TARGET_V4_2_0 | drift (exit 1) | wrong pairing on purpose |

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

## Known unknowns (to confirm on the first real run)
- That `flyway diff` accepts `-schemaModelSchemas=DEMO_INSURANCE` together with an environment defined on the command line.
- What Flyway prints when there is NO difference (the script treats "no Data rows" as clean).
- Whether the row filter (`SETTING_SCOPE = 'GLOBAL'`) is applied to both sides. The data files contain only GLOBAL rows, so it should not matter.
