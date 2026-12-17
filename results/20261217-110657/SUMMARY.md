# Drift scenario results

- Run: 20261217-110657
- Repo commit: 9c2cd7a on branch poc/real-history
- Result: 0 of 6 scenarios matched the expectation

Exit codes: 0 = no drift, 1 = drift, 2 = error.

| # | Tag | Schema | Expected | Actual | Result | Check | Data rows (Table:Change) | Scenario |
|---|-----|--------|----------|--------|--------|-------|--------------------------|----------|
| 1 | poc-v3.9.0 | TARGET_V3_9_0 | 1 | 2 | ERROR | MISMATCH | CFG_SETTING:Delete|REF_COUNTRY:Delete | Planted drift: one extra row XX in REF_COUNTRY |
| 2 | poc-v4.0.0 | TARGET_V4_0_0 | 0 | 2 | ERROR | MISMATCH | CFG_SETTING:Delete | Only ENVIRONMENT_BANNER is missing. It is filtered out by the GLOBAL row filter, so NO drift is expected |
| 3 | poc-v4.1.0 | TARGET_V4_1_0 | 1 | 2 | ERROR | MISMATCH | REF_COVERAGE_TYPE:Edit|CFG_SETTING:Delete | Planted drift: HOME_BLDG premium 360 instead of 350 in REF_COVERAGE_TYPE |
| 4 | poc-v4.2.0 | TARGET_V4_2_0 | 0 | 2 | ERROR | MISMATCH | CFG_SETTING:Delete | Clean baseline: must report no drift |
| 5 | poc-v4.0.0 | TARGET_V3_9_0 | 1 | 2 | ERROR | MISMATCH | REF_CLAIM_STATUS:Add|REF_COVERAGE_TYPE:Add|REF_COUNTRY:Edit|CFG_SETTING:Delete | WRONG PAIRING on purpose: 3.9.0 database against the 4.0.0 tag, must show drift |
| 6 | poc-v3.9.0 | TARGET_V4_2_0 | 1 | 2 | ERROR | MISMATCH | CFG_SETTING:Delete|REF_CLAIM_STATUS:Delete|REF_COUNTRY:Delete|REF_COVERAGE_TYPE:Delete | WRONG PAIRING on purpose: 4.2.0 database against the 3.9.0 tag, must show drift |
