# Drift scenario results

- Run: 20261217-113921
- Repo commit: 95a4f8c on branch poc/real-history
- Result: 6 of 6 scenarios matched the expectation

Exit codes: 0 = no drift, 1 = drift, 2 = error.

| # | Tag | Schema | Expected | Actual | Result | Check | Data rows (Table:Change) | Scenario |
|---|-----|--------|----------|--------|--------|-------|--------------------------|----------|
| 1 | poc-v3.9.0 | TARGET_V3_9_0 | 1 | 1 | DRIFT | MATCH | REF_COUNTRY:Delete | Planted drift: extra row XX in the database (expect REF_COUNTRY:Delete) |
| 2 | poc-v4.0.0 | TARGET_V4_0_0 | 1 | 1 | DRIFT | MATCH | CFG_SETTING:Add | Planted drift: ENVIRONMENT_BANNER missing in the database (expect CFG_SETTING:Add) |
| 3 | poc-v4.1.0 | TARGET_V4_1_0 | 1 | 1 | DRIFT | MATCH | REF_COVERAGE_TYPE:Edit | Planted drift: HOME_BLDG premium 360 instead of 350 (expect REF_COVERAGE_TYPE:Edit) |
| 4 | poc-v4.2.0 | TARGET_V4_2_0 | 0 | 0 | CLEAN | MATCH |  | Clean baseline: must report no drift |
| 5 | poc-v4.0.0 | TARGET_V3_9_0 | 1 | 1 | DRIFT | MATCH | REF_CLAIM_STATUS:Add|REF_COVERAGE_TYPE:Add|REF_COUNTRY:Edit | WRONG PAIRING on purpose: 3.9.0 database against the 4.0.0 tag, must show drift |
| 6 | poc-v3.9.0 | TARGET_V4_2_0 | 1 | 1 | DRIFT | MATCH | CFG_SETTING:Delete|REF_CLAIM_STATUS:Delete|REF_COUNTRY:Delete|REF_COVERAGE_TYPE:Delete | WRONG PAIRING on purpose: 4.2.0 database against the 3.9.0 tag, must show drift |
